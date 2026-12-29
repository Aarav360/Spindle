import AppKit
import SwiftUI
import SpindleCore

/// The Settings… window: a sidebar of sections, each a page of settings. Made when opened
/// and let go when closed, so it costs nothing the rest of the time.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let settings: Settings
    private let display: DisplayModel
    private let changed: () -> Void
    private let clearPile: () -> Void
    private let clearSleeves: () -> Void
    private let styleChanged: () -> Void
    private let currentLyric: () -> String?
    /// Set by the app once the link to the browser extension exists.
    var browser: BrowserPanel?
    private var window: NSWindow?
    private var model: SettingsModel?

    /// `styleChanged` is the light path for lyric looks, which change many times a second
    /// while a slider moves; `currentLyric` is the line showing now, for the preview.
    init(settings: Settings, display: DisplayModel, changed: @escaping () -> Void,
         styleChanged: @escaping () -> Void, currentLyric: @escaping () -> String?,
         clearPile: @escaping () -> Void, clearSleeves: @escaping () -> Void) {
        self.settings = settings
        self.display = display
        self.changed = changed
        self.styleChanged = styleChanged
        self.currentLyric = currentLyric
        self.clearPile = clearPile
        self.clearSleeves = clearSleeves
    }

    func show(page: SettingsPage? = nil) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: true)
            w.title = "Spindle Settings"
            w.titlebarAppearsTransparent = true
            w.toolbarStyle = .unified
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 720, height: 460)
            w.delegate = self
            window = w
            refresh()
            w.setContentSize(NSSize(width: 820, height: 620))
            w.center()
        }
        if let page { model?.page = page }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Shows the settings as they are now (after the menu changes one, say), on the same page.
    func refresh() {
        guard let window else { return }
        let page = model?.page ?? .scene
        let m = SettingsModel(settings: settings, changed: changed, styleChanged: styleChanged, currentLyric: currentLyric)
        m.page = page
        model = m
        let host = NSHostingController(rootView: SettingsView(model: m, display: display,
                                                                  browser: browser, clearPile: clearPile, clearSleeves: clearSleeves))
        host.sizingOptions = []   // the window sets the size, not the content
        window.contentViewController = host
    }

    func windowWillClose(_ notification: Notification) {
        model?.flushStyle()
        window?.contentViewController = nil
        window = nil
        model = nil
    }
}

/// The sections in the sidebar.
enum SettingsPage: String, CaseIterable, Identifiable {
    case scene, music, nowPlaying, lyrics, desktop, displays, menuBar, general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scene: return "Scene"
        case .music: return "Music App"
        case .nowPlaying: return "Now Playing"
        case .lyrics: return "Lyrics"
        case .desktop: return "Desktop"
        case .displays: return "Displays"
        case .menuBar: return "Menu Bar"
        case .general: return "General"
        }
    }

    var symbol: String {
        switch self {
        case .scene: return "photo.on.rectangle"
        case .music: return "music.note.list"
        case .nowPlaying: return "music.note"
        case .lyrics: return "quote.bubble"
        case .desktop: return "menubar.dock.rectangle"
        case .displays: return "display.2"
        case .menuBar: return "menubar.rectangle"
        case .general: return "gearshape"
        }
    }

    var tint: Color {
        switch self {
        case .scene: return .orange
        case .music: return .red
        case .nowPlaying: return .pink
        case .lyrics: return .purple
        case .desktop: return .teal
        case .displays: return .blue
        case .menuBar: return .indigo
        case .general: return .gray
        }
    }

    /// Extra words the search matches.
    var keywords: [String] {
        switch self {
        case .scene: return ["room", "late night", "close-up", "night train", "curtains", "wallpaper", "background"]
        case .music: return ["kaset", "youtube", "apple music", "spotify", "player", "source", "app"]
        case .nowPlaying: return ["song", "card", "pile", "sleeves", "recently played"]
        case .lyrics: return ["lyrics", "subtitles", "wall", "font", "size", "colour", "color", "shadow", "glow",
                              "timing", "offset", "sync", "paused"]
        case .desktop: return ["icons", "widgets", "hide", "files", "reveal"]
        case .displays: return ["monitor", "screen", "external"]
        case .menuBar: return ["shortcuts", "menu", "quick"]
        case .general: return ["login", "startup", "about"]
        }
    }

    /// Sidebar groups.
    static let groups: [(String, [SettingsPage])] = [
        ("Look", [.scene]),
        ("Listen", [.music, .nowPlaying, .lyrics]),
        ("Mac", [.desktop, .displays, .menuBar]),
        ("App", [.general]),
    ]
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
    var page: SettingsPage = .scene { didSet { if page != oldValue { loadPreview() } } }
    /// A wide picture of the current scene, for the banner header.
    var banner: NSImage?

    var sceneFolder: String {
        didSet {
            if sceneFolder == "turntable-only" {
                settings.showRoom = false
            } else if let c = SceneChoice(rawValue: sceneFolder) {
                settings.scene = c
                settings.showRoom = true
            }
            banner = Self.bannerImage(sceneFolder)
            changed()
            preview = nil
            loadPreview()
        }
    }
    /// The Listening Room is showing, in any of its looks.
    var inRoom: Bool { SettingsView.roomLooks.contains { $0.folder == sceneFolder } }
    /// The look the Listening Room has, or had when it was last showing.
    var roomFolder: String { inRoom ? sceneFolder : settings.roomLook.rawValue }
    var onWallpaper: Bool {
        get { sceneFolder == "turntable-only" }
        set { sceneFolder = newValue ? "turntable-only" : settings.scene.rawValue }
    }
    var lyrics: LyricsStyle { didSet { settings.lyrics = lyrics; changed() } }
    /// Seconds later (or earlier, below 0) than the player says.
    var lyricsOffset: Double { didSet { settings.lyricsOffset = lyricsOffset; changed() } }
    var paused: PausedLyrics { didSet { settings.pausedLyrics = paused; styleChanged() } }
    /// The wall lyric's look. Saved and sent to the desktop at most ten times a second while
    /// a slider moves, and once more when it stops.
    var wallStyle: WallLyricStyle { didSet { if wallStyle != oldValue { styleEdited() } } }
    /// The scene's wall, while the Lyrics page is open (let go when leaving it).
    var preview: WallPreview?
    /// Previewing on another scene's wall, because this one has none.
    var previewElsewhere = false
    @ObservationIgnored let currentLyric: () -> String?
    @ObservationIgnored private let styleChanged: () -> Void
    @ObservationIgnored private var styleTimer: Timer?
    @ObservationIgnored private var styleSent = 0.0
    var songCard: Bool { didSet { settings.showSongCard = songCard; changed() } }
    var closeCurtains: Bool { didSet { settings.closeCurtains = closeCurtains; changed() } }
    var musicSource: MusicSource { didSet { settings.musicSource = musicSource; changed() } }
    /// Each app's own icon, for the ones installed.
    let appIcons: [MusicApp: NSImage]
    var hidden: Set<String> { didSet { settings.hiddenDisplays = hidden; changed() } }
    var hideIcons: Bool { didSet { settings.hideDesktopIcons = hideIcons; changed() } }
    var shortcuts: Set<MenuShortcut> { didSet { settings.menuShortcuts = shortcuts } }   // read when the menu opens
    var openAtLogin: Bool
    let canOpenAtLogin = Bundle.main.bundleURL.pathExtension == "app"

    init(settings: Settings, changed: @escaping () -> Void, styleChanged: @escaping () -> Void = {},
         currentLyric: @escaping () -> String? = { nil }) {
        self.settings = settings
        self.changed = changed
        self.styleChanged = styleChanged
        self.currentLyric = currentLyric
        sceneFolder = settings.sceneFolder
        lyrics = settings.lyrics
        lyricsOffset = settings.lyricsOffset
        paused = settings.pausedLyrics
        wallStyle = settings.wallLyricStyle
        songCard = settings.showSongCard
        closeCurtains = settings.closeCurtains
        musicSource = settings.musicSource
        var icons: [MusicApp: NSImage] = [:]
        for app in MusicApp.allCases {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
                icons[app] = NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        appIcons = icons
        hidden = settings.hiddenDisplays
        hideIcons = settings.hideDesktopIcons
        shortcuts = settings.menuShortcuts
        openAtLogin = settings.launchesAtLogin
        displays = NSScreen.screens.map { Display(id: $0.stableID, name: $0.localizedName) }
        var thumbs: [String: NSImage] = [:]
        for name in SceneChoice.allCases.map(\.rawValue) + ["turntable-only"] {
            if let cg = SceneAssets.thumbnail(named: name) {
                thumbs[name] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        thumbnails = thumbs
        banner = Self.bannerImage(sceneFolder)
    }

    private static func bannerImage(_ folder: String) -> NSImage? {
        SceneAssets.thumbnail(named: folder, maxPixels: 1400).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// Loads the wall to preview lyrics on while the Lyrics page is open, and lets it go after.
    private func loadPreview() {
        guard page == .lyrics else { preview = nil; return }
        guard preview == nil else { return }
        if let p = SceneAssets.wallPreview(named: sceneFolder) {
            preview = p
            previewElsewhere = false
        } else {
            preview = SceneAssets.wallPreview(named: SceneChoice.listeningRoom.rawValue)
            previewElsewhere = true
        }
    }

    private func styleEdited() {
        let now = CACurrentMediaTime()
        if now - styleSent >= 0.1 {
            flushStyle()
        } else if styleTimer == nil {
            let t = Timer(timeInterval: 0.1 - (now - styleSent), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.flushStyle() }
            }
            RunLoop.main.add(t, forMode: .common)
            styleTimer = t
        }
    }

    /// Saves the wall style and shows it on the desktop now.
    func flushStyle() {
        styleTimer?.invalidate()
        styleTimer = nil
        styleSent = CACurrentMediaTime()
        guard settings.wallLyricStyle != wallStyle else { return }
        settings.wallLyricStyle = wallStyle
        styleChanged()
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
    var display: DisplayModel
    var browser: BrowserPanel?
    var clearPile: () -> Void = {}
    var clearSleeves: () -> Void = {}
    @State private var search = ""
    @State private var confirmClear = false
    @State private var confirmClearSleeves = false

    /// The Listening Room's looks: `SceneChoice.roomLooks`.
    static let roomLooks: [(folder: String, title: String)] = [
        ("listening-room", "Evening"), ("late-night", "Late Night"), ("close-up", "Close-Up"),
    ]

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.page }, set: { if let p = $0 { model.page = p } })) {
                ForEach(SettingsPage.groups, id: \.0) { group in
                    let pages = group.1.filter(matchesSearch)
                    if !pages.isEmpty {
                        Section(group.0) {
                            ForEach(pages) { page in
                                Label {
                                    Text(page.title)
                                } icon: {
                                    IconTile(symbol: page.symbol, tint: page.tint, size: 22)
                                }
                                .tag(page)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if !SettingsPage.allCases.contains(where: matchesSearch) {
                    Text("No settings match \u{201C}\(search)\u{201D}")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding()
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 270)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SceneBanner(image: model.banner, info: NowPlayingInfo(display))
                    Text(model.page.title)
                        .font(.title2.weight(.semibold))
                        .padding(.bottom, -6)
                    page(model.page)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("")
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search settings")
        .onChange(of: search) {
            // Jump to the first section that matches, so results show straight away.
            if !matchesSearch(model.page), let first = SettingsPage.allCases.first(where: matchesSearch) {
                model.page = first
            }
        }
    }

    private func matchesSearch(_ page: SettingsPage) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || page.title.lowercased().contains(q) || page.keywords.contains { $0.contains(q) }
    }

    @ViewBuilder
    private func page(_ page: SettingsPage) -> some View {
        switch page {
        case .scene: scenePage
        case .music: musicPage
        case .nowPlaying: nowPlayingPage
        case .lyrics: LyricsPage(model: model)
        case .desktop: desktopPage
        case .displays: displaysPage
        case .menuBar: menuBarPage
        case .general: generalPage
        }
    }

    // MARK: - Pages

    private var scenePage: some View {
        VStack(spacing: 22) {
            Card(title: "Choose a scene", footer: "The scene fills your desktop behind every window. It switches as soon as you pick one.") {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 10) {
                        sceneCard(model.roomFolder, "Listening Room", "A cozy room, in three looks", selected: model.inRoom)
                        if model.inRoom {
                            roomLookPictures.transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .clipped()
                    sceneCard("night-train", "Night Train", "A sleeper cabin, mountains going by",
                              selected: model.sceneFolder == "night-train")
                }
                .animation(.easeOut(duration: 0.2), value: model.inRoom)
                .padding(.vertical, 4)
            }
            Card(title: "Your own wallpaper") {
                Row(symbol: "macwindow", tint: .teal, title: "Just the turntable, on my wallpaper",
                    detail: "Leaves the room out. Turn it off, or pick a scene above, to bring one back.") {
                    Toggle("", isOn: $model.onWallpaper).labelsHidden().toggleStyle(.switch)
                }
                .disabled(model.thumbnails["turntable-only"] == nil)
            }
            Card(title: "Night Train") {
                Row(symbol: "curtains.closed", tint: .indigo, title: "Close the curtains when paused",
                    detail: "They open again when the music plays. Turn this off to keep the view.") {
                    Toggle("", isOn: $model.closeCurtains).labelsHidden().toggleStyle(.switch)
                }
                .disabled(model.sceneFolder != "night-train")
                if model.sceneFolder != "night-train" {
                    Note("Only the Night Train has curtains.")
                }
            }
        }
    }

    private var musicPage: some View {
        VStack(spacing: 22) {
            Card(title: "Read the song from",
                 footer: "The first time Spindle reads an app, macOS asks whether it may. You can change that later in System Settings › Privacy & Security › Automation.") {
                ForEach(Array(MusicSource.allCases.enumerated()), id: \.element) { index, source in
                    if index > 0 { Divider() }
                    musicRow(source)
                }
            }
            if model.musicSource == .browser, let browser { BrowserCard(panel: browser) }
            Card(title: "Other apps") {
                Row(symbol: "questionmark.app", tint: .gray, title: "Something else",
                    detail: "Spindle can read apps that let other apps ask what's playing (through AppleScript). For a player in Chrome, pick Browser above.") {
                    EmptyView()
                }
            }
        }
    }

    private func musicRow(_ source: MusicSource) -> some View {
        let selected = model.musicSource == source
        let installed = source.app.map { model.appIcons[$0] != nil } ?? true
        let chrome = source == .browser ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: BrowserKind.chrome.bundleID) : nil
        return Button {
            model.musicSource = source
        } label: {
            HStack(spacing: 12) {
                if let app = source.app, let icon = model.appIcons[app] {
                    Image(nsImage: icon).resizable().frame(width: 34, height: 34).padding(-3)
                } else if let chrome {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: chrome.path)).resizable().frame(width: 34, height: 34).padding(-3)
                } else {
                    IconTile(symbol: source == .automatic ? "wand.and.stars" : "music.note",
                             tint: source == .automatic ? .purple : source == .spotify ? .green : .gray, size: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title)
                    Text(installed ? source.detail : "\(source.detail) · not installed on this Mac")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var nowPlayingPage: some View {
        VStack(spacing: 22) {
            Card(title: "Song card") {
                Row(symbol: "text.below.photo", tint: .orange, title: "Show the song on the card",
                    detail: "Prints the title and artist on the little card in front of the sleeves.") {
                    Toggle("", isOn: $model.songCard).labelsHidden().toggleStyle(.switch)
                }
                .disabled(model.sceneFolder == "turntable-only")
                if model.sceneFolder == "turntable-only" {
                    Note("There's no card on your own wallpaper.")
                }
                Divider()
                Row(symbol: "rectangle.stack", tint: .brown, title: "Card pile", detail: pileDetail) {
                    Button("Clear…") { confirmClear = true }
                        .disabled(display.pile.cards.isEmpty)
                        .confirmationDialog("Clear the card pile?", isPresented: $confirmClear) {
                            Button("Clear the Pile", role: .destructive) { clearPile() }
                        } message: {
                            Text("The \(pileCount) on the console will be taken away. New ones pile up again as songs change.")
                        }
                }
            }
            Card(title: "Recently played") {
                Row(symbol: "square.stack", tint: .purple, title: "Stack of sleeves", detail: sleevesDetail) {
                    Button("Clear…") { confirmClearSleeves = true }
                        .disabled(display.recent.isEmpty || model.sceneFolder == "turntable-only")
                        .confirmationDialog("Clear the stack of sleeves?", isPresented: $confirmClearSleeves) {
                            Button("Clear the Stack", role: .destructive) { clearSleeves() }
                        } message: {
                            Text("The covers of the songs played before this one are taken off the stack, and it goes back to the stand-in covers. Songs you play next go on it again.")
                        }
                }
                if model.sceneFolder == "turntable-only" {
                    Note("There are no sleeves on your own wallpaper.")
                }
            }
        }
    }

    private var pileCount: String {
        display.pile.cards.count == 1 ? "card" : "\(display.pile.cards.count) cards"
    }

    private var pileDetail: String {
        let n = display.pile.cards.count
        let now = n == 0 ? "Empty right now." : n == 1 ? "1 card on it now." : "\(n) cards on it now."
        return "As songs change, the old card is tossed onto a pile beside the stand. It keeps the last \(CardPile.limit). " + now
    }

    private var sleevesDetail: String {
        let n = display.recent.count
        let now = n == 0 ? "Showing the stand-in covers right now." : n == 1 ? "1 cover on it now." : "\(n) covers on it now."
        return "The covers of the last \(DisplayModel.recentLimit) songs, newest at the front. " + now
    }

    private var desktopPage: some View {
        Card(title: "Desktop icons and widgets",
             footer: "Only hides them from view, for an uninterrupted scene. Your files and widgets stay exactly where they are, and turning this off brings them back.") {
            Row(symbol: "eye.slash", tint: .teal, title: "Hide desktop icons and widgets",
                detail: "Clicking the desktop still reveals it (if that's on in Desktop & Dock), but can't select or open files.") {
                Toggle("", isOn: $model.hideIcons).labelsHidden().toggleStyle(.switch)
            }
            if model.hideIcons && model.sceneFolder == "turntable-only" {
                Note("On your own wallpaper, Spindle draws the wallpaper itself to cover the icons. Some moving wallpapers can't be drawn, and then the icons stay visible.")
            }
        }
    }

    private var displaysPage: some View {
        Card(title: "Show the scene on", footer: "New displays show the scene until you turn them off here. Each display is remembered, even after it's unplugged.") {
            ForEach(Array(model.displays.enumerated()), id: \.element.id) { index, d in
                if index > 0 { Divider() }
                Row(symbol: index == 0 ? "laptopcomputer" : "display", tint: .blue, title: d.name,
                    detail: index == 0 ? "Main display" : "Extra display") {
                    Toggle("", isOn: Binding(get: { model.shows(d) }, set: { model.setShows(d, $0) }))
                        .labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }

    private var menuBarPage: some View {
        Card(title: "Shortcuts in the menu bar menu",
             footer: "The menu always has the song playing, Settings… and Quit. Anything turned on here is added to it, so you can change it in one click.") {
            ForEach(Array(MenuShortcut.allCases.enumerated()), id: \.element) { index, shortcut in
                if index > 0 { Divider() }
                Row(symbol: shortcut.symbol, tint: .indigo, title: shortcut.title, detail: nil) {
                    Toggle("", isOn: Binding(
                        get: { model.shortcuts.contains(shortcut) },
                        set: { on in
                            if on { model.shortcuts.insert(shortcut) } else { model.shortcuts.remove(shortcut) }
                        }))
                    .labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }

    private var generalPage: some View {
        VStack(spacing: 22) {
            Card(title: "Startup") {
                Row(symbol: "power", tint: .green, title: "Open at login",
                    detail: model.canOpenAtLogin ? "Opens by itself every time you log in."
                                                 : "Only for the built app (scripts/build-app.sh).") {
                    Toggle("", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                        .labelsHidden().toggleStyle(.switch)
                }
                .disabled(!model.canOpenAtLogin)
                if let message = model.loginMessage { Note(message) }
            }
            Card(title: "About") {
                Row(symbol: "opticaldisc", tint: .gray, title: "Spindle",
                    detail: "A desktop turntable for Kaset (YouTube Music), Apple Music and Spotify. All artwork is original.") {
                    EmptyView()
                }
            }
        }
    }

    // MARK: - Pieces

    /// Drops down under the Listening Room while it is the scene: a little picture of each look.
    private var roomLookPictures: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(Self.roomLooks, id: \.folder) { look in
                let selected = model.sceneFolder == look.folder
                Button {
                    model.sceneFolder = look.folder
                } label: {
                    VStack(spacing: 4) {
                        Color.secondary.opacity(0.2)
                            .overlay {
                                if let image = model.thumbnails[look.folder] {
                                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                }
                            }
                            .frame(height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1))
                        Text(look.title).font(.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.thumbnails[look.folder] == nil)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func sceneCard(_ folder: String, _ title: String, _ detail: String, selected: Bool) -> some View {
        Button {
            model.sceneFolder = folder
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let image = model.thumbnails[folder] {
                        Image(nsImage: image).resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Color.secondary.opacity(0.2)
                    }
                }
                .frame(height: 118)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 3 : 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.accentColor : .primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.thumbnails[folder] == nil)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A rounded group of rows with a heading, like System Settings.
struct Card<Content: View>: View {
    var title: String
    var footer: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .quaternarySystemFill)))
            if let footer { Note(footer).padding(.horizontal, 4) }
        }
    }
}

/// A setting: a tinted icon, a title and a line of explanation, and its control on the right.
struct Row<Control: View>: View {
    var symbol: String
    var tint: Color
    var title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            IconTile(symbol: symbol, tint: tint, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
    }
}

/// A white symbol on a rounded square of colour.
struct IconTile: View {
    var symbol: String
    var tint: Color
    var size: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.24).fill(tint.gradient))
    }
}

struct Note: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
