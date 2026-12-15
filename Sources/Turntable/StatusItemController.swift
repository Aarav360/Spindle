import AppKit
import TurntableCore

/// The menu bar icon and its menu: the song, any shortcuts picked in Settings, Settings… and
/// Quit. The menu is rebuilt each time it opens, so nothing updates in the background.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: DisplayModel
    private let settings: Settings
    /// Called after the menu changes a setting.
    private let changed: () -> Void
    private let openSettings: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: DisplayModel, settings: Settings, changed: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.model = model
        self.settings = settings
        self.changed = changed
        self.openSettings = openSettings
        super.init()
        let image = NSImage(systemSymbolName: "opticaldisc", accessibilityDescription: "Turntable")
        image?.isTemplate = true
        item.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: model.summary, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        switch model.status {
        case .notRunning:
            menu.addItem(action("Open Kaset", #selector(openKaset)))
        case .notPermitted:
            menu.addItem(action("Open Automation Settings…", #selector(openAutomationSettings)))
        case .connected, .failed:
            break
        }
        menu.addItem(.separator())

        // Whichever shortcuts the user picked in Settings, in a fixed order.
        let shortcuts = settings.menuShortcuts
        let shown = MenuShortcut.allCases.filter(shortcuts.contains)
        for shortcut in shown { menu.addItem(item(for: shortcut)) }
        if !shown.isEmpty { menu.addItem(.separator()) }

        menu.addItem(action("Settings…", #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(action("Quit Turntable", #selector(quit), key: "q"))
    }

    private func item(for shortcut: MenuShortcut) -> NSMenuItem {
        switch shortcut {
        case .scene:
            let scenes = NSMenu()
            for choice in SceneChoice.allCases {
                let i = action(choice.title, #selector(pickScene(_:)))
                i.representedObject = choice.rawValue
                i.state = settings.showRoom && settings.scene == choice ? .on : .off
                scenes.addItem(i)
            }
            scenes.addItem(.separator())
            let wallpaper = action("Turntable Only, on My Wallpaper", #selector(toggleRoom))
            wallpaper.state = settings.showRoom ? .off : .on
            scenes.addItem(wallpaper)
            return submenu("Scene", scenes)

        case .lyrics:
            let lyrics = NSMenu()
            for style in LyricsStyle.allCases {
                let i = action(style.title, #selector(pickLyrics(_:)))
                i.representedObject = style.rawValue
                i.state = settings.lyrics == style ? .on : .off
                if style == .wall && !settings.showRoom { i.title = "On the Wall (shows as subtitles here)" }
                lyrics.addItem(i)
            }
            lyrics.addItem(.separator())
            let credit = NSMenuItem(title: "Lyrics from LRCLIB (lrclib.net)", action: nil, keyEquivalent: "")
            credit.isEnabled = false
            lyrics.addItem(credit)
            return submenu("Lyrics", lyrics)

        case .songCard:
            let card = action("Show Song on the Card", #selector(toggleCard))
            card.state = settings.showSongCard ? .on : .off
            if !settings.showRoom { card.isEnabled = false }
            return card

        case .hideIcons:
            let icons = action("Hide Desktop Icons and Widgets", #selector(toggleIcons))
            icons.state = settings.hideDesktopIcons ? .on : .off
            return icons

        case .displays:
            let displays = NSMenu()
            let hidden = settings.hiddenDisplays
            for screen in NSScreen.screens {
                let i = action(screen.localizedName, #selector(toggleDisplay(_:)))
                i.representedObject = screen.stableID
                i.state = hidden.contains(screen.stableID) ? .off : .on
                displays.addItem(i)
            }
            return submenu("Displays", displays)

        case .openAtLogin:
            let login = action("Open at Login", #selector(toggleLogin))
            login.state = settings.launchesAtLogin ? .on : .off
            if Bundle.main.bundleURL.pathExtension != "app" {
                login.isEnabled = false
                login.toolTip = "Only for the built app (scripts/build-app.sh)."
            }
            return login
        }
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc private func showSettings() { openSettings() }

    @objc private func pickScene(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = SceneChoice(rawValue: raw) else { return }
        settings.scene = choice
        settings.showRoom = true
        changed()
    }

    @objc private func toggleRoom() {
        settings.showRoom.toggle()
        changed()
    }

    @objc private func pickLyrics(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = LyricsStyle(rawValue: raw) else { return }
        settings.lyrics = style
        changed()
    }

    @objc private func toggleIcons() {
        settings.hideDesktopIcons.toggle()
        changed()
    }

    @objc private func toggleCard() {
        settings.showSongCard.toggle()
        changed()
    }

    @objc private func toggleDisplay(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var hidden = settings.hiddenDisplays
        if hidden.contains(id) { hidden.remove(id) } else { hidden.insert(id) }
        settings.hiddenDisplays = hidden
        changed()
    }

    @objc private func toggleLogin() {
        guard let problem = settings.setLaunchesAtLogin(!settings.launchesAtLogin) else { return }
        let alert = NSAlert()
        alert.messageText = "Open at Login"
        alert.informativeText = problem
        NSApp.activate()
        alert.runModal()
    }

    @objc private func openKaset() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: KasetBridge.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    @objc private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
