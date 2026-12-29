import AppKit
import QuartzCore
import SpindleCore

/// The curtains over a scene's window (the Night Train): they draw closed when the music
/// pauses and open when it plays. Like the tonearm they always head for where they should be
/// from wherever they are, so a pause cut short turns them round part way.
///
/// The pictures are big, so they are decoded in the background just ahead of the curtains and
/// let go behind them. Drawn back, the curtains are part of the plate and cost nothing.
@MainActor
final class CurtainAnimator {
    /// In the scene's pixel coordinates.
    let layer = CALayer()
    /// Sweeps are timed to the display this view is on.
    weak var host: NSView?
    var lowPower = false {
        didSet { if lowPower != oldValue, link != nil { stopTicking(); startTicking() } }
    }

    private let frames: [URL]
    private let closedPicture: URL

    /// 0 drawn back, 1 closed, and how fast that is changing.
    private var position = 0.0
    private var velocity = 0.0
    private var closed = false
    private var frozen = false
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    /// The frame showing: 0 is none (drawn back), `frames.count` fully closed.
    private var shown = 0
    private var loaded: [Int: CGImage] = [:]
    private var loading: Set<Int> = []
    /// Counts sweeps and jumps, so a picture that arrives late isn't used.
    private var generation = 0

    /// How many frames are kept decoded in front of the curtains and behind them.
    private static let ahead = 9, behind = 4
    private static let decoders = 3

    init?(assets: SceneAssets) {
        guard let curtains = assets.layout.curtains, !curtains.frames.isEmpty else { return nil }
        frames = curtains.frames.map { assets.base.appending(path: $0) }
        closedPicture = assets.base.appending(path: curtains.closed)
        layer.frame = assets.layout.pixelRect(curtains.rect)
        layer.contentsGravity = .resize
    }

    private var target: Double { closed ? 1 : 0 }

    func setClosed(_ closed: Bool, animated: Bool) {
        self.closed = closed
        guard !frozen else { return }   // caught up on unfreezing
        if !animated {
            jump(fade: false)
        } else if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            if position != target { jump(fade: true) }
        } else if link == nil, position != target {
            startTicking()
        }
    }

    func setFrozen(_ frozen: Bool) {
        guard frozen != self.frozen else { return }
        self.frozen = frozen
        if frozen {
            stopTicking()
        } else if position != target || velocity != 0 {
            jump(fade: false)
        }
    }

    // MARK: Sweeping

    private func startTicking() {
        generation += 1
        lastTick = CACurrentMediaTime()
        load()
        guard let host else { return jump(fade: false) }
        let fps: Float = lowPower ? 30 : 60
        let l = host.displayLink(target: LinkTarget { [weak self] in self?.tick() }, selector: #selector(LinkTarget.tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopTicking() {
        link?.invalidate()
        link = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.05)
        lastTick = now
        let next = CurtainSweep.step(position: position, velocity: velocity, target: target, dt: dt)
        // If the pictures can't keep up, the curtains wait for them instead of skipping ahead.
        let i = index(at: next.position)
        guard i == 0 || loaded[i] != nil || abs(i - shown) <= 2 else { return load() }
        (position, velocity) = next
        if i == 0 { show(nil, as: 0) } else if let picture = loaded[i] { show(picture, as: i) }
        if position == target && velocity == 0 { settle() } else { load() }
    }

    private func index(at position: Double) -> Int {
        min(max(Int((position * Double(frames.count)).rounded()), 0), frames.count)
    }

    /// Arrived: the frames can go. Closed curtains stay up, so they get their sharp picture.
    private func settle() {
        stopTicking()
        loaded = [:]
        generation += 1
        guard closed else { return show(nil, as: 0) }
        let generation = self.generation, url = closedPicture
        Task { [weak self] in
            let picture = await Self.decode(url)
            guard let self, self.generation == generation, let picture else { return }
            self.show(picture, as: self.frames.count, fade: self.frozen ? 0 : 0.25)
        }
    }

    /// Straight to where the curtains should be.
    private func jump(fade: Bool) {
        stopTicking()
        generation += 1
        loaded = [:]
        position = target
        velocity = 0
        show(closed ? SceneAssets.image(closedPicture) : nil, as: closed ? frames.count : 0, fade: fade ? 0.4 : 0)
    }

    private func show(_ picture: CGImage?, as index: Int, fade: CFTimeInterval = 0) {
        shown = index
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "fade")
        if fade > 0 {
            let t = CATransition()
            t.type = .fade
            t.duration = fade
            layer.add(t, forKey: "fade")
        }
        layer.contents = picture
        CATransaction.commit()
    }

    // MARK: Pictures

    /// Decodes the frames the curtains reach next, nearest first, and lets go of the ones well behind.
    private func load() {
        let here = index(at: position)
        // While turning round they still run on a little: what's needed next is where they're going.
        let way = closed ? 1 : -1
        let wanted = (0...Self.ahead).map { here + $0 * way } + (1...Self.behind).map { here - $0 * way }
        loaded = loaded.filter { wanted.contains($0.key) }
        for i in wanted where loading.count < Self.decoders {
            guard (1...frames.count).contains(i), loaded[i] == nil, !loading.contains(i) else { continue }
            loading.insert(i)
            let url = frames[i - 1]
            Task { [weak self] in
                let picture = await Self.decode(url)
                guard let self else { return }
                self.loading.remove(i)
                guard self.link != nil else { return }   // arrived or frozen meanwhile
                if let picture { self.loaded[i] = picture }
                self.load()
            }
        }
    }

    private nonisolated static func decode(_ url: URL) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { SceneAssets.image(url) }.value
    }
}
