import AppKit
import TurntableCore

/// One borderless, click-through window per display, sitting at desktop level:
/// above the wallpaper, below desktop icons and every app window.
///
/// With the rendered room, each window fills its screen. Animations freeze when the
/// record can't be seen: when macOS reports the window fully covered, when app windows
/// cover the record (checked every two seconds, only while music plays), when the
/// displays sleep, and while the screen is locked.
@MainActor
final class DesktopWindows {
    private struct Entry {
        let window: NSWindow
        let scene: any DesktopScene
        var covered: Bool          // macOS says the whole window is hidden
        var recordHidden = false   // app windows cover the record
    }

    private var entries: [Entry] = []
    private var displaysAsleep = false
    private var screenLocked = false
    private var playing = false
    private var coverTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let floating: Bool
    private let assets: SceneAssets?

    init(floating: Bool = false, assets: SceneAssets?) {
        self.floating = floating
        self.assets = assets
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
                self.updateCoverChecks()
                self.updateFrozen()
            }
        })
    }

    func rebuild(model: DisplayModel) {
        entries.forEach { $0.window.orderOut(nil) }
        entries = NSScreen.screens.map(makeEntry)
        apply(model, animated: false)
        updateFrozen()
    }

    /// Show the model in every window.
    func apply(_ model: DisplayModel, animated: Bool) {
        for e in entries { e.scene.show(model, animated: animated) }
        playing = model.nowPlaying?.state == .playing
        updateCoverChecks()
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

        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        window.level = floating ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = true
        window.isOpaque = assets != nil
        window.backgroundColor = assets != nil ? .black : .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.title = "Turntable"
        window.contentView = scene
        window.setFrame(frame, display: false)
        window.orderFrontRegardless()

        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, let window,
                      let i = self.entries.firstIndex(where: { $0.window === window }) else { return }
                self.entries[i].covered = !window.occlusionState.contains(.visible)
                self.updateFrozen()
            }
        })
        return Entry(window: window, scene: scene, covered: !window.occlusionState.contains(.visible))
    }

    // MARK: - Is the record covered?

    /// Only worth checking while the record spins and someone could see it.
    private func updateCoverChecks() {
        let wanted = playing && !displaysAsleep && !screenLocked
        if wanted, coverTimer != nil { return checkCovered() }
        if wanted {
            let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkCovered() }
            }
            t.tolerance = 0.5
            RunLoop.main.add(t, forMode: .common)
            coverTimer = t
            checkCovered()
        } else if coverTimer != nil {
            coverTimer?.invalidate()
            coverTimer = nil
            for i in entries.indices { entries[i].recordHidden = false }
            updateFrozen()
        }
    }

    private func checkCovered() {
        let above = Self.windowRectsAbove()
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        for i in entries.indices {
            let e = entries[i]
            let inWindow = e.scene.convert(e.scene.recordRect, to: nil)
            let onScreen = e.window.convertToScreen(inWindow)
            let quartz = CGRect(x: onScreen.minX, y: primaryHeight - onScreen.maxY, width: onScreen.width, height: onScreen.height)
            entries[i].recordHidden = Coverage.isCovered(quartz, by: above[e.window.windowNumber] ?? [])
        }
        updateFrozen()
    }

    /// For each of our windows, the frames of other apps' windows in front of it
    /// (origin top left, as the window server reports them). No permission needed:
    /// window positions are public; only titles and contents are protected.
    private static func windowRectsAbove() -> [Int: [CGRect]] {
        let me = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [:] }
        // The list runs front to back, so every window before ours is in front of it.
        var result: [Int: [CGRect]] = [:]
        var inFront: [CGRect] = []
        for info in list {
            let number = info[kCGWindowNumber as String] as? Int ?? 0
            if (info[kCGWindowOwnerPID as String] as? Int32) == me {
                result[number] = inFront
                continue
            }
            guard (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  rect.width > 40, rect.height > 40 else { continue }
            inFront.append(rect)
        }
        return result
    }

    private func updateFrozen() {
        for (i, e) in entries.enumerated() {
            let frozen = e.covered || e.recordHidden || displaysAsleep || screenLocked
            guard frozen != e.scene.isFrozen else { continue }
            e.scene.setFrozen(frozen)
            log.notice("display \(i, privacy: .public): \(frozen ? "frozen" : "running", privacy: .public) (covered \(e.covered, privacy: .public), record hidden \(e.recordHidden, privacy: .public), asleep \(self.displaysAsleep, privacy: .public), locked \(self.screenLocked, privacy: .public))")
        }
    }

    /// The placeholder plinth is about a third of the screen's usable height, within limits.
    static func turntableHeight(for screen: NSScreen) -> CGFloat {
        min(max(screen.visibleFrame.height * 0.3, 180), 420)
    }
}
