import AppKit
import TurntableCore

/// One borderless window per chosen display, sitting at desktop level: above the wallpaper,
/// below desktop icons and every app window, and click-through.
///
/// With "hide desktop icons" on, the window sits just above the icons and widgets instead
/// (still below every app window) and catches clicks, so nobody clicks or drags a file they
/// can't see; a single click still reveals the desktop if the user has macOS do that. In wallpaper mode it then draws the wallpaper itself, so the icons stay covered.
///
/// With the rendered room, each window fills its screen. Animations freeze when the
/// record can't be seen: when macOS reports the window fully covered, when app windows
/// cover the record, when the displays sleep, and while the screen is locked.
///
/// "Covers the record" comes from a probe: a small, invisible, click-through window over
/// the record, just above the scene. macOS tells us when it becomes hidden or visible, from
/// what is really on screen, so it is right even when "show desktop" slides windows aside
/// (the window list keeps reporting their old positions), and nothing is polled.
@MainActor
final class DesktopWindows {
    private struct Entry {
        let window: NSWindow
        let probe: NSWindow        // over the record, to learn when it is covered
        let scene: any DesktopScene
        var covered: Bool          // macOS says the whole window is hidden
        var recordHidden = false   // app windows cover the record
    }

    private var entries: [Entry] = []
    private var displaysAsleep = false
    private var screenLocked = false
    private var observers: [NSObjectProtocol] = []
    private var windowObservers: [NSObjectProtocol] = []   // one per window, dropped on rebuild
    private let floating: Bool
    private let settings: Settings
    /// Change with `rebuild`.
    var assets: SceneAssets?
    var options = SceneOptions() {
        didSet { for e in entries { e.scene.options = options } }
    }
    private var lyric: String?

    init(floating: Bool = false, assets: SceneAssets?, settings: Settings) {
        self.floating = floating
        self.assets = assets
        self.settings = settings
        let ws = NSWorkspace.shared.notificationCenter
        observe(ws, NSWorkspace.screensDidSleepNotification) { $0.displaysAsleep = true }
        observe(ws, NSWorkspace.screensDidWakeNotification) { $0.displaysAsleep = false }
        let dist = DistributedNotificationCenter.default()
        observe(dist, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked = true }
        observe(dist, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenLocked = false }
        observe(NotificationCenter.default, .NSProcessInfoPowerStateDidChange) { me in
            let low = ProcessInfo.processInfo.isLowPowerModeEnabled
            for e in me.entries { e.scene.lowPower = low }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor (DesktopWindows) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                body(self)
                self.updateFrozen()
            }
        })
    }

    /// Makes the windows again: after the scene, the chosen displays or the screens change.
    func rebuild(model: DisplayModel) {
        for e in entries {
            e.window.removeChildWindow(e.probe)
            e.probe.orderOut(nil)
            e.window.orderOut(nil)
        }
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        let hidden = settings.hiddenDisplays
        entries = NSScreen.screens.filter { !hidden.contains($0.stableID) }.map(makeEntry)
        apply(model, animated: false)
        updateFrozen()
    }

    func showLyric(_ text: String?) {
        lyric = text
        for e in entries { e.scene.showLyric(text) }
    }

    /// Show the model in every window.
    func apply(_ model: DisplayModel, animated: Bool) {
        for e in entries { e.scene.show(model, animated: animated) }
    }

    private func makeEntry(for screen: NSScreen) -> Entry {
        let frame: CGRect
        let scene: any DesktopScene
        if let assets {
            frame = screen.frame
            scene = PlateSceneView(frame: CGRect(origin: .zero, size: frame.size), assets: assets)
        } else {
            let s = Self.turntableHeight(for: screen)
            let view = TurntableSceneView(height: s, scale: screen.backingScaleFactor)
            let margin: CGFloat = 40
            frame = CGRect(x: screen.visibleFrame.minX + margin, y: screen.visibleFrame.minY + margin,
                           width: view.frame.width, height: view.frame.height)
            scene = view
        }
        scene.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        scene.bottomInset = screen.visibleFrame.minY - screen.frame.minY   // the Dock, if it is at the bottom
        scene.options = options
        scene.showLyric(lyric)
        let coverIcons = settings.hideDesktopIcons && !floating
        var opaque = assets != nil && assets?.layout.plateRect == nil
        if coverIcons, assets?.layout.plateRect != nil, let plate = scene as? PlateSceneView,
           let backdrop = Wallpaper.image(for: screen) {
            plate.backdrop = backdrop
            opaque = true
        }

        // A panel that never activates the app, even when it catches a click.
        let window = DesktopPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false, screen: screen)
        window.hidesOnDeactivate = false
        if coverIcons { window.onDesktopClick = { DesktopReveal.toggle() } }
        window.level = floating ? .floating : Self.level(coveringIcons: coverIcons)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = !coverIcons
        window.isOpaque = opaque
        window.backgroundColor = opaque ? .black : .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.title = "Turntable"
        window.contentView = scene
        window.setFrame(frame, display: false)
        window.orderFrontRegardless()

        let probe = NSWindow(contentRect: window.convertToScreen(scene.convert(scene.recordRect, to: nil)),
                             styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        probe.isOpaque = false
        probe.backgroundColor = .clear
        probe.ignoresMouseEvents = true   // clicks fall through to the scene underneath
        probe.hasShadow = false
        probe.isReleasedWhenClosed = false
        probe.level = window.level
        probe.collectionBehavior = window.collectionBehavior
        window.addChildWindow(probe, ordered: .above)

        windowObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, let window,
                      let i = self.entries.firstIndex(where: { $0.window === window }) else { return }
                self.entries[i].covered = !window.occlusionState.contains(.visible)
                self.updateFrozen()
            }
        })
        windowObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: probe, queue: .main
        ) { [weak self, weak probe] _ in
            MainActor.assumeIsolated {
                guard let self, let probe,
                      let i = self.entries.firstIndex(where: { $0.probe === probe }) else { return }
                self.entries[i].recordHidden = !probe.occlusionState.contains(.visible)
                self.updateFrozen()
            }
        })
        return Entry(window: window, probe: probe, scene: scene, covered: !window.occlusionState.contains(.visible),
                     recordHidden: !probe.occlusionState.contains(.visible))
    }

    /// True when no display is drawing (all covered, asleep or locked), or there are none.
    var isFrozenEverywhere: Bool { entries.allSatisfy { $0.scene.isFrozen } }
    /// Called when a display starts or stops drawing.
    var onFrozenChange: (() -> Void)?

    private func updateFrozen() {
        for (i, e) in entries.enumerated() {
            let frozen = e.covered || e.recordHidden || displaysAsleep || screenLocked
            guard frozen != e.scene.isFrozen else { continue }
            e.scene.setFrozen(frozen)
            onFrozenChange?()
            log.notice("display \(i, privacy: .public): \(frozen ? "frozen" : "running", privacy: .public) (covered \(e.covered, privacy: .public), record hidden \(e.recordHidden, privacy: .public), asleep \(self.displaysAsleep, privacy: .public), locked \(self.screenLocked, privacy: .public))")
        }
    }

    /// Desktop level, or a little above the desktop icons (Finder) and widgets (two above
    /// them) when covering them. Either way far below every app window.
    static func level(coveringIcons: Bool) -> NSWindow.Level {
        let key: CGWindowLevelKey = coveringIcons ? .desktopIconWindow : .desktopWindow
        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(key)) + (coveringIcons ? 10 : 0))
    }

    /// The placeholder plinth is about a third of the screen's usable height, within limits.
    static func turntableHeight(for screen: NSScreen) -> CGFloat {
        min(max(screen.visibleFrame.height * 0.3, 180), 420)
    }
}
