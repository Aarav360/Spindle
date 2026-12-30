import AppKit
import ServiceManagement
import SpindleCore

/// Which app Spindle reads the song from.
enum MusicSource: String, CaseIterable, Identifiable {
    case automatic, kaset, appleMusic, spotify
    /// One tab in Safari or Chrome, followed through Spindle's browser extension.
    case browser

    var id: String { rawValue }
    /// The one app this choice means; `nil` for Automatic and Browser.
    var app: MusicApp? { MusicApp(rawValue: rawValue) }
    /// The apps to read, in order. Automatic covers the apps only, never a browser.
    var apps: [MusicApp] {
        switch self {
        case .automatic: return MusicApp.allCases
        case .browser: return []
        default: return app.map { [$0] } ?? []
        }
    }

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .kaset: return "Kaset"
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        case .browser: return "Browser"
        }
    }

    var detail: String {
        switch self {
        case .automatic: return "Whichever of these is playing"
        case .kaset: return "YouTube Music"
        case .appleMusic: return "The Music app"
        case .spotify: return "The Spotify app"
        case .browser: return "A music tab in Chrome"
        }
    }
}

/// The scenes the menu offers. Each is a folder in `App/Scenes`.
enum SceneChoice: String, CaseIterable {
    case listeningRoom = "listening-room"
    case lateNight = "late-night"
    case closeUp = "close-up"
    case nightTrain = "night-train"
    case greenhouse

    var title: String {
        switch self {
        case .listeningRoom: return "Listening Room"
        case .lateNight: return "Late Night"
        case .closeUp: return "Close-Up"
        case .nightTrain: return "Night Train"
        case .greenhouse: return "Greenhouse"
        }
    }

    /// The Listening Room's three looks, which Settings offers together as one scene.
    static let roomLooks: [SceneChoice] = [.listeningRoom, .lateNight, .closeUp]
}

/// What the sky outside the Greenhouse does.
enum SkyMode: String, CaseIterable, Identifiable {
    case cycle, clock, fixed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cycle: return "A day every 10 minutes"
        case .clock: return "Match the time on my Mac"
        case .fixed: return "Stay at one time"
        }
    }

    var detail: String {
        switch self {
        case .cycle: return "The sky moves while the music plays, and stops when it pauses"
        case .clock: return "Daylight by day and stars at night, with sunrise about 6 am and sunset about 6 pm"
        case .fixed: return "You choose the time, and the sky stands still"
        }
    }

    /// For under its small picture.
    var shortTitle: String {
        switch self {
        case .cycle: return "10 Min"
        case .clock: return "Mac Time"
        case .fixed: return "One Time"
        }
    }
}

/// Settings that can also be shown as shortcuts in the menu bar menu.
enum MenuShortcut: String, CaseIterable, Identifiable {
    case musicApp, scene, lyrics, songCard, hideIcons, displays, openAtLogin

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .musicApp: return "music.note.list"
        case .scene: return "photo.on.rectangle"
        case .lyrics: return "quote.bubble"
        case .songCard: return "text.below.photo"
        case .hideIcons: return "eye.slash"
        case .displays: return "display.2"
        case .openAtLogin: return "power"
        }
    }

    var title: String {
        switch self {
        case .musicApp: return "Music app"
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
        set {
            defaults.set(newValue.rawValue, forKey: "scene")
            if SceneChoice.roomLooks.contains(newValue) { defaults.set(newValue.rawValue, forKey: "roomLook") }
        }
    }

    /// The look the Listening Room last had, so coming back from another scene brings it back.
    var roomLook: SceneChoice {
        if SceneChoice.roomLooks.contains(scene) { return scene }
        return defaults.string(forKey: "roomLook").flatMap(SceneChoice.init(rawValue:)) ?? .listeningRoom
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

    /// Scenes with curtains (the Night Train) draw them closed while the music is paused.
    var closeCurtains: Bool {
        get { defaults.object(forKey: "closeCurtains") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "closeCurtains") }
    }

    /// What the sky does in scenes with a moving day (the Greenhouse).
    var skyMode: SkyMode {
        get { defaults.string(forKey: "skyMode").flatMap(SkyMode.init(rawValue:)) ?? .cycle }
        set { defaults.set(newValue.rawValue, forKey: "skyMode") }
    }

    /// The hour, 0 to 24, the sky stays at when it is `.fixed`. Dusk until changed.
    var skyHour: Double {
        get { (defaults.object(forKey: "skyHour") as? Double).map { min(max($0, 0), 24) } ?? 18.75 }
        set { defaults.set(newValue, forKey: "skyHour") }
    }

    /// Cover the desktop icons and widgets with the scene. Only hides them from view:
    /// nothing on the desktop is moved, and Finder's own settings are left alone.
    var hideDesktopIcons: Bool {
        get { defaults.bool(forKey: "hideDesktopIcons") }
        set { defaults.set(newValue, forKey: "hideDesktopIcons") }
    }

    /// Which settings the menu bar menu shows as shortcuts. None by default: the menu is
    /// just the song, Settings… and Quit.
    /// Automatic until changed, so whichever app someone already uses just works.
    var musicSource: MusicSource {
        get { defaults.string(forKey: "musicSource").flatMap(MusicSource.init(rawValue:)) ?? .automatic }
        set {
            let old = musicSource
            if newValue == .browser, old != .browser { previousMusicSource = old }
            defaults.set(newValue.rawValue, forKey: "musicSource")
        }
    }

    /// The browser tab Spindle follows when the source is Browser; nil when none is.
    var followedTab: FollowedTab? {
        get { decoded("followedTab") }
        set { if let newValue { encode(newValue, "followedTab") } else { defaults.removeObject(forKey: "followedTab") } }
    }

    /// What to do when the followed tab closes.
    var tabClosedPolicy: TabClosedPolicy {
        get { defaults.string(forKey: "tabClosedPolicy").flatMap(TabClosedPolicy.init(rawValue:)) ?? .waitForMe }
        set { defaults.set(newValue.rawValue, forKey: "tabClosedPolicy") }
    }

    /// The music app chosen before Browser, for "Go back to my music app".
    var previousMusicSource: MusicSource {
        get { defaults.string(forKey: "previousMusicSource").flatMap(MusicSource.init(rawValue:)).flatMap { $0 == .browser ? nil : $0 } ?? .automatic }
        set { if newValue != .browser { defaults.set(newValue.rawValue, forKey: "previousMusicSource") } }
    }

    var menuShortcuts: Set<MenuShortcut> {
        get { Set((defaults.stringArray(forKey: "menuShortcuts") ?? []).compactMap(MenuShortcut.init(rawValue:))) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: "menuShortcuts") }
    }

    var lyrics: LyricsStyle {
        get { defaults.string(forKey: "lyrics").flatMap(LyricsStyle.init(rawValue:)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: "lyrics") }
    }

    /// How the lyric painted on the wall looks. Kept as JSON; anything unreadable is the default.
    var wallLyricStyle: WallLyricStyle {
        get { decoded("wallLyricStyle") ?? .default }
        set { encode(newValue, "wallLyricStyle") }
    }

    /// What lyrics do while the music is paused.
    var pausedLyrics: PausedLyrics {
        get { decoded("pausedLyrics") ?? PausedLyrics() }
        set { encode(newValue, "pausedLyrics") }
    }

    /// Seconds to show lyrics later (positive) or earlier (negative) than the player says.
    var lyricsOffset: Double {
        get { LyricsTiming.clamp(defaults.double(forKey: "lyricsOffset")) }
        set { defaults.set(LyricsTiming.clamp(newValue), forKey: "lyricsOffset") }
    }

    private func decoded<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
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
            return "Turn Spindle on under Login Items in System Settings."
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
