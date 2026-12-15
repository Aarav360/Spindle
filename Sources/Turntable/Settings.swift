import AppKit
import ServiceManagement

/// The scenes the menu offers. Each is a folder in `App/Scenes`.
enum SceneChoice: String, CaseIterable {
    case listeningRoom = "listening-room"
    case lateNight = "late-night"
    case closeUp = "close-up"

    var title: String {
        switch self {
        case .listeningRoom: return "Listening Room"
        case .lateNight: return "Late Night"
        case .closeUp: return "Close-Up"
        }
    }
}

/// Settings that can also be shown as shortcuts in the menu bar menu.
enum MenuShortcut: String, CaseIterable, Identifiable {
    case scene, lyrics, songCard, hideIcons, displays, openAtLogin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scene: return "Scene"
        case .lyrics: return "Lyrics"
        case .songCard: return "Show song on the card"
        case .hideIcons: return "Hide desktop icons and widgets"
        case .displays: return "Displays"
        case .openAtLogin: return "Open at login"
        }
    }
}

enum LyricsStyle: String, CaseIterable {
    case off, subtitles, wall

    var title: String {
        switch self {
        case .off: return "Off"
        case .subtitles: return "Subtitles"
        case .wall: return "On the Wall"
        }
    }
}

/// Everything the menu can change, kept in UserDefaults.
@MainActor
final class Settings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var scene: SceneChoice {
        get { defaults.string(forKey: "scene").flatMap(SceneChoice.init(rawValue:)) ?? .listeningRoom }
        set { defaults.set(newValue.rawValue, forKey: "scene") }
    }

    /// Off: just the turntable, on the user's own wallpaper.
    var showRoom: Bool {
        get { defaults.object(forKey: "showRoom") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showRoom") }
    }

    var showSongCard: Bool {
        get { defaults.object(forKey: "showSongCard") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showSongCard") }
    }

    /// Cover the desktop icons and widgets with the scene. Only hides them from view:
    /// nothing on the desktop is moved, and Finder's own settings are left alone.
    var hideDesktopIcons: Bool {
        get { defaults.bool(forKey: "hideDesktopIcons") }
        set { defaults.set(newValue, forKey: "hideDesktopIcons") }
    }

    /// Which settings the menu bar menu shows as shortcuts. None by default: the menu is
    /// just the song, Settings… and Quit.
    var menuShortcuts: Set<MenuShortcut> {
        get { Set((defaults.stringArray(forKey: "menuShortcuts") ?? []).compactMap(MenuShortcut.init(rawValue:))) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: "menuShortcuts") }
    }

    var lyrics: LyricsStyle {
        get { defaults.string(forKey: "lyrics").flatMap(LyricsStyle.init(rawValue:)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: "lyrics") }
    }

    /// Displays the user turned off, by their stable UUID. New displays are on by default.
    var hiddenDisplays: Set<String> {
        get { Set(defaults.stringArray(forKey: "hiddenDisplays") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "hiddenDisplays") }
    }

    /// The scene folder to load: wallpaper mode has its own turntable-only render.
    var sceneFolder: String {
        showRoom ? scene.rawValue : "turntable-only"
    }

    // MARK: - Launch at login (stored by macOS, not here)

    var launchesAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns a message for the user if macOS needs them to approve it.
    func setLaunchesAtLogin(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log.error("launch at login: \(error.localizedDescription, privacy: .public)")
            return "macOS didn't allow it: \(error.localizedDescription)"
        }
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return "Turn Turntable on under Login Items in System Settings."
        }
        return nil
    }
}

extension NSScreen {
    /// Stays the same across restarts and reconnections, unlike the display number.
    var stableID: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) as String? else { return localizedName }
        return text
    }
}
