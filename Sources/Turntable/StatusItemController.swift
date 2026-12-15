import AppKit
import TurntableCore

/// The menu bar icon and its menu. The menu is rebuilt each time it opens,
/// so nothing updates in the background.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: DisplayModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: DisplayModel) {
        self.model = model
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
        menu.addItem(.separator())

        switch model.status {
        case .notRunning:
            menu.addItem(action("Open Kaset", #selector(openKaset)))
        case .notPermitted:
            menu.addItem(action("Open Automation Settings…", #selector(openAutomationSettings)))
        case .connected, .failed:
            break
        }
        menu.addItem(action("Quit Turntable", #selector(quit), key: "q"))
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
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
