import AppKit

/// "Click wallpaper to reveal desktop" for when the scene covers the desktop icons, and so
/// catches the clicks macOS would otherwise see.
///
/// Uses the Dock's own show-desktop toggle (`CoreDockSendNotification`, a private call in
/// ApplicationServices that needs no permission): the first click slides the windows away,
/// the next brings them back, as macOS does. If the call ever disappears, clicks just do nothing.
@MainActor
enum DesktopReveal {
    private typealias Send = @convention(c) (CFString, Int32) -> Void

    private static let send: Send? = {
        guard let lib = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let sym = dlsym(lib, "CoreDockSendNotification") else {
            log.notice("reveal desktop: the Dock call isn't available on this macOS")
            return nil
        }
        return unsafeBitCast(sym, to: Send.self)
    }()

    /// Whether the user has macOS reveal the desktop on a wallpaper click: System Settings ›
    /// Desktop & Dock › "Click wallpaper to reveal desktop" is Always (the default), or it is
    /// "Only in Stage Manager" and Stage Manager is on.
    static var enabledByUser: Bool {
        let wm = UserDefaults(suiteName: "com.apple.WindowManager")
        let always = wm?.object(forKey: "EnableStandardClickToShowDesktop") as? Bool ?? true
        let stageManager = wm?.bool(forKey: "GloballyEnabled") ?? false
        return always || stageManager
    }

    /// Show the desktop, or bring the windows back if it is showing.
    static func toggle() {
        guard enabledByUser, let send else {
            log.notice("desktop click: reveal is off in Desktop & Dock, or unavailable")
            return
        }
        log.notice("desktop click: toggling show desktop")
        send("com.apple.showdesktop.awake" as CFString, 0)
    }
}

/// The scene's window: a panel that never activates the app. When it covers the desktop
/// icons it catches clicks, and a plain single click toggles the desktop like a click on
/// the wallpaper would.
final class DesktopPanel: NSPanel {
    var onDesktopClick: (() -> Void)?
    private var downAt: NSPoint?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            downAt = event.locationInWindow
        case .leftMouseUp:
            // A click, not a drag or the second half of a double-click.
            if let start = downAt, event.clickCount == 1,
               hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) < 5 {
                MainActor.assumeIsolated { onDesktopClick?() }
            }
            downAt = nil
        default:
            break
        }
        super.sendEvent(event)
    }
}
