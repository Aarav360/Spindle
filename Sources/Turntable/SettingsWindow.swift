import AppKit
import SwiftUI

/// The Settings… window: every option in one place. Made when opened and let go when
/// closed, so it costs nothing the rest of the time.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let settings: Settings
    private let changed: () -> Void
    private var window: NSWindow?

    init(settings: Settings, changed: @escaping () -> Void) {
        self.settings = settings
        self.changed = changed
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
            w.title = "Turntable Settings"
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
            refresh()
            w.center()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Shows the settings as they are now (after the menu changes one, say).
    func refresh() {
        guard let window else { return }
        let model = SettingsModel(settings: settings, changed: changed)
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
    }
}

/// What the window shows, written straight through to `Settings`.
@MainActor
@Observable
final class SettingsModel {
    struct Display: Identifiable {
        let id: String
        let name: String
    }

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let changed: () -> Void
    let thumbnails: [String: NSImage]
    let displays: [Display]
    var loginMessage: String?

    var sceneFolder: String {
        didSet {
            if sceneFolder == "turntable-only" {
                settings.showRoom = false
            } else if let c = SceneChoice(rawValue: sceneFolder) {
                settings.scene = c
                settings.showRoom = true
            }
            changed()
        }
    }
    var lyrics: LyricsStyle { didSet { settings.lyrics = lyrics; changed() } }
    var songCard: Bool { didSet { settings.showSongCard = songCard; changed() } }
    var hidden: Set<String> { didSet { settings.hiddenDisplays = hidden; changed() } }
    var hideIcons: Bool { didSet { settings.hideDesktopIcons = hideIcons; changed() } }
    var shortcuts: Set<MenuShortcut> { didSet { settings.menuShortcuts = shortcuts } }   // read when the menu opens
    var openAtLogin: Bool
    let canOpenAtLogin = Bundle.main.bundleURL.pathExtension == "app"

    init(settings: Settings, changed: @escaping () -> Void) {
        self.settings = settings
        self.changed = changed
        sceneFolder = settings.sceneFolder
        lyrics = settings.lyrics
        songCard = settings.showSongCard
        hidden = settings.hiddenDisplays
        hideIcons = settings.hideDesktopIcons
        shortcuts = settings.menuShortcuts
        openAtLogin = settings.launchesAtLogin
        displays = NSScreen.screens.map { Display(id: $0.stableID, name: $0.localizedName) }
        var thumbs: [String: NSImage] = [:]
        for name in SettingsView.scenes.map(\.folder) {
            if let cg = SceneAssets.thumbnail(named: name) {
                thumbs[name] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        thumbnails = thumbs
    }

    func setOpenAtLogin(_ on: Bool) {
        loginMessage = settings.setLaunchesAtLogin(on)
        openAtLogin = settings.launchesAtLogin
    }

    func shows(_ display: Display) -> Bool { !hidden.contains(display.id) }

    func setShows(_ display: Display, _ on: Bool) {
        if on { hidden.remove(display.id) } else { hidden.insert(display.id) }
    }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel

    /// Fits comfortably on a laptop screen.
    static var height: CGFloat {
        min(760, (NSScreen.main?.visibleFrame.height ?? 900) - 80)
    }

    static let scenes: [(folder: String, title: String)] =
        SceneChoice.allCases.map { ($0.rawValue, $0.title) } + [("turntable-only", "On My Wallpaper")]

    var body: some View {
        Form {
            Section("Scene") {
                HStack(spacing: 12) {
                    ForEach(Self.scenes, id: \.folder) { scene in
                        sceneCard(scene.folder, scene.title)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Now playing") {
                Toggle("Show the song on the card", isOn: $model.songCard)
                    .disabled(model.sceneFolder == "turntable-only")
                Picker("Lyrics", selection: $model.lyrics) {
                    ForEach(LyricsStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if model.lyrics == .wall && model.sceneFolder == "turntable-only" {
                    note("There's no wall on your own wallpaper, so lyrics show as subtitles.")
                }
                if model.lyrics != .off {
                    note("Lyrics come from LRCLIB (lrclib.net). Only the song's title, artist, album and length are sent, once per song.")
                }
            }

            Section("Desktop") {
                Toggle("Hide desktop icons and widgets", isOn: $model.hideIcons)
                note("Only hides them from view, for an uninterrupted scene. Your files and widgets stay exactly where they are, and turning this off brings them back. While hidden, clicking the desktop still reveals it (if that's on in Desktop & Dock), but can't select or open files.")
                if model.hideIcons && model.sceneFolder == "turntable-only" {
                    note("On your own wallpaper, Turntable draws the wallpaper itself to cover the icons. Some moving wallpapers can't be drawn, and then the icons stay visible.")
                }
            }

            Section("Displays") {
                ForEach(model.displays) { d in
                    Toggle(d.name, isOn: Binding(get: { model.shows(d) }, set: { model.setShows(d, $0) }))
                }
            }

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: 8) {
                    ForEach(MenuShortcut.allCases) { shortcut in
                        Toggle(shortcut.title, isOn: Binding(
                            get: { model.shortcuts.contains(shortcut) },
                            set: { on in
                                if on { model.shortcuts.insert(shortcut) } else { model.shortcuts.remove(shortcut) }
                            }))
                        .toggleStyle(.checkbox)
                    }
                }
                .padding(.vertical, 2)
                note("Also show these in the menu bar menu, to change them in one click. The menu always has the song playing, Settings… and Quit.")
            } header: {
                Text("Menu bar shortcuts")
            }

            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                    .disabled(!model.canOpenAtLogin)
                if !model.canOpenAtLogin {
                    note("Only for the built app (scripts/build-app.sh).")
                }
                if let message = model.loginMessage {
                    note(message)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: Self.height)   // scrolls when the content is taller
    }

    private func sceneCard(_ folder: String, _ title: String) -> some View {
        let selected = model.sceneFolder == folder
        return Button {
            model.sceneFolder = folder
        } label: {
            VStack(spacing: 6) {
                Group {
                    if let image = model.thumbnails[folder] {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Color.secondary.opacity(0.2)
                    }
                }
                .frame(width: 128, height: 83)
                .background(folder == "turntable-only" ? Color(red: 0.42, green: 0.50, blue: 0.58) : .clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 3 : 1))
                Text(title)
                    .font(.callout)
                    .foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(model.thumbnails[folder] == nil)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}
