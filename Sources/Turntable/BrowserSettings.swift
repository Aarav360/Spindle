import AppKit
import SwiftUI
import TurntableCore

/// What Settings › Music App shows about the browser. The app owns it and calls `update()`
/// when the link to the extension changes. Tabs are only listed while the card is on screen.
@MainActor
@Observable
final class BrowserPanel {
    private(set) var connected: Set<BrowserKind> = []
    private(set) var followed: FollowedTab?
    private(set) var needsAccess = false
    private(set) var tabs: [BrowserTab] = []
    var tabClosedPolicy: TabClosedPolicy { didSet { settings.tabClosedPolicy = tabClosedPolicy } }
    /// The music app "Go back" returns to.
    private(set) var previousSource: String = ""

    @ObservationIgnored private let settings: Settings
    /// Nil in the demos, which don't open the link.
    @ObservationIgnored private let bridge: BrowserBridge?
    @ObservationIgnored private let follow: (BrowserTab) -> Void

    init(settings: Settings, bridge: BrowserBridge?, follow: @escaping (BrowserTab) -> Void) {
        self.settings = settings
        self.bridge = bridge
        self.follow = follow
        tabClosedPolicy = settings.tabClosedPolicy
        update()
    }

    func update() {
        connected = bridge?.connected ?? []
        followed = bridge?.followed
        needsAccess = bridge?.needsAccess ?? false
        previousSource = settings.previousMusicSource.title
    }

    func refreshTabs() async {
        tabs = await bridge?.listTabs() ?? []
    }

    func pick(_ tab: BrowserTab) {
        follow(tab)
        update()
    }

    func isFollowed(_ tab: BrowserTab) -> Bool {
        followed?.browser == tab.browser && followed?.tabId == tab.tabId
    }

    var chromeStatus: String {
        if connected.contains(.chrome) { return "Connected" }
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: BrowserKind.chrome.bundleID).isEmpty
        return running ? "Not connected: set it up, or check the extension is on" : "Chrome isn't running"
    }

    /// Puts the extension's folder in place and shows it, ready for "Load unpacked".
    func showExtensionFolder() {
        guard let folder = bridge?.installChromeExtension() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    func copyExtensionsAddress() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("chrome://extensions", forType: .string)
    }
}

/// The "Browser music" card, shown when Browser is picked.
struct BrowserCard: View {
    @Bindable var panel: BrowserPanel
    @State private var choosing = false
    @State private var showSteps = false

    private var musicTabs: [BrowserTab] { panel.tabs.filter { $0.service != nil } }

    var body: some View {
        Card(title: "Browser music",
             footer: "You can also click the Turntable button in Chrome on any tab to follow it.") {
            Row(symbol: "globe", tint: .blue, title: "Chrome", detail: panel.chromeStatus) {
                Button("Set up Chrome…") { showSteps.toggle() }
            }
            if showSteps { steps }
            if panel.needsAccess {
                Note("Click the Turntable button on the followed tab, so it may read that site.")
            }
            Divider()
            HStack {
                Text("Music tabs").font(.headline)
                Spacer()
                Button("Refresh") { Task { await panel.refreshTabs() } }
                Button("Choose Tab…") { choosing = true }
            }
            .disabled(panel.connected.isEmpty)
            if musicTabs.isEmpty {
                Note("No music tabs open.")
            } else {
                ForEach(musicTabs) { TabRow(tab: $0, panel: panel) }
            }
            Divider()
            Picker("When the tab closes", selection: $panel.tabClosedPolicy) {
                ForEach(TabClosedPolicy.allCases, id: \.self) { policy in
                    Text(policy == .goBack ? "Go back to \(panel.previousSource)" : policy.title).tag(policy)
                }
            }
        }
        // Lists again when a browser connects.
        .task(id: panel.connected) { await panel.refreshTabs() }
        .sheet(isPresented: $choosing) { TabChooser(panel: panel) }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Note("1. Open chrome://extensions in Chrome and turn on Developer mode.\n2. Click Load unpacked and choose the extension folder.")
            HStack {
                Button("Show Extension Folder") { panel.showExtensionFolder() }
                Button("Copy chrome://extensions") { panel.copyExtensionsAddress() }
            }
        }
    }
}

/// One tab to follow: its title, where it is, and whether it's playing.
private struct TabRow: View {
    var tab: BrowserTab
    var panel: BrowserPanel
    var picked: () -> Void = {}

    var body: some View {
        Button {
            panel.pick(tab)
            picked()
        } label: {
            HStack(spacing: 10) {
                Circle().fill(tab.playing ? Color.green : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(tab.playing ? "Playing" : "Not playing")
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.cleanTitle).lineLimit(1)
                    Text("\(tab.service?.name ?? URL(string: tab.url)?.host() ?? "Web page") · \(tab.browser.name)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if panel.isFollowed(tab) {
                    Text("Following").font(.caption).foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Every open tab, grouped by browser and window.
private struct TabChooser: View {
    var panel: BrowserPanel
    @Environment(\.dismiss) private var dismiss

    private struct Window: Identifiable {
        let id: String
        let title: String
        let tabs: [BrowserTab]
    }

    private var windows: [Window] {
        Dictionary(grouping: panel.tabs) { "\($0.browser.rawValue):\($0.windowIndex)" }
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { key, tabs in
                let first = tabs[0]
                let count = tabs.count == 1 ? "1 tab" : "\(tabs.count) tabs"
                return Window(id: key, title: "\(first.browser.name) window \(first.windowIndex) · \(count)", tabs: tabs)
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a tab").font(.title3.weight(.semibold))
            List {
                ForEach(windows) { window in
                    Section(window.title) {
                        ForEach(window.tabs) { tab in TabRow(tab: tab, panel: panel) { dismiss() } }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 460, height: 420)
        .task { await panel.refreshTabs() }
    }
}
