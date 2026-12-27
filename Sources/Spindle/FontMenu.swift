import AppKit
import SwiftUI

/// One choice in a `FontMenu`.
struct FontMenuItem: Equatable {
    /// How the item's own name is written in the menu, as a preview of the font.
    enum Face: Equatable {
        case design(NSFontDescriptor.SystemDesign)
        case family(String)
    }

    var id: String
    var title: String
    var face: Face
    /// Draw a separator above this item.
    var separatorBefore = false
}

/// A pop-up menu of fonts in which each name is written in its own font, so opening it
/// previews them all. Symbol fonts, and fonts that can't write their own name, fall back
/// to the menu's font. The fonts are only loaded when the menu first opens.
struct FontMenu: NSViewRepresentable {
    var items: [FontMenuItem]
    @Binding var selection: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.cell = PlainTitleCell(textCell: "", pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.picked(_:))
        button.menu?.delegate = context.coordinator
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.items != items {
            c.items = items
            c.styled = false
            button.removeAllItems()
            guard let menu = button.menu else { return }
            for item in items {
                if item.separatorBefore, !menu.items.isEmpty { menu.addItem(.separator()) }
                let m = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                m.representedObject = item.id
                menu.addItem(m)
            }
        }
        if let m = button.menu?.items.first(where: { $0.representedObject as? String == selection }),
           button.selectedItem !== m {
            button.select(m)
        }
    }

    final class Coordinator: NSObject, NSMenuDelegate {
        var parent: FontMenu
        var items: [FontMenuItem] = []
        /// Whether the items are written in their fonts yet.
        var styled = false

        init(_ parent: FontMenu) { self.parent = parent }

        @objc func picked(_ sender: NSPopUpButton) {
            guard let id = sender.selectedItem?.representedObject as? String else { return }
            parent.selection = id
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard !styled else { return }
            styled = true
            let size = NSFont.menuFont(ofSize: 0).pointSize
            let faces = Dictionary(items.map { ($0.id, $0.face) }, uniquingKeysWith: { a, _ in a })
            for m in menu.items {
                guard let id = m.representedObject as? String, let face = faces[id],
                      let font = FontMenu.font(face, size: size, writing: m.title) else { continue }
                m.attributedTitle = NSAttributedString(string: m.title, attributes: [.font: font])
            }
        }
    }

    /// Writes the chosen name on the closed button in the control's own font: the menu shows
    /// each font, but a tall one (Zapfino, say) would spill out of the button.
    final class PlainTitleCell: NSPopUpButtonCell {
        override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in view: NSView) -> NSRect {
            let plain = NSMutableAttributedString(attributedString: title)
            plain.addAttribute(.font, value: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                               range: NSRange(location: 0, length: plain.length))
            return super.drawTitle(plain, withFrame: frame, in: view)
        }
    }

    /// The font to write `title` in, or `nil` to leave it in the menu's own font.
    static func font(_ face: FontMenuItem.Face, size: CGFloat, writing title: String) -> NSFont? {
        switch face {
        case .design(let design):
            let d = NSFont.systemFont(ofSize: size).fontDescriptor
            return NSFont(descriptor: d.withDesign(design) ?? d, size: size)
        case .family(let name):
            guard let font = NSFontManager.shared.font(withFamily: name, traits: [], weight: 5, size: size) else { return nil }
            // Symbol fonts (Webdings, Zapf Dingbats …) would turn the name into pictures.
            let symbolic = NSFontDescriptor.SymbolicTraits(rawValue: 12 << 28)
            if font.fontDescriptor.symbolicTraits.rawValue & (0xF << 28) == symbolic.rawValue { return nil }
            // A font without letters for its own name (emoji, other scripts) can't preview it.
            let letters = title.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) }
            guard letters.allSatisfy(font.coveredCharacterSet.contains) else { return nil }
            return font
        }
    }
}
