import AppKit

/// The one window the app ever opens: once, on the first launch. Every button closes it, and the cat stays in the menu bar.
final class Welcome: NSObject, NSWindowDelegate {
    struct Choice { let title: String, act: () -> Void }
    let win: NSWindow; private(set) var buttons: [NSButton] = []; private let choices: [Choice], done: () -> Void; private var picked = false
    init(title: String, text: String, choices: [Choice], done: @escaping () -> Void) { // the first choice is the main one
        self.choices = choices; self.done = done; win = NSWindow(contentRect: .init(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false); super.init()
        win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden; win.title = "Cat Cursor"; win.isReleasedWhenClosed = false; win.isMovableByWindowBackground = true; win.delegate = self
        let icon = NSImageView(image: NSApp.applicationIconImage); icon.setAccessibilityElement(false); icon.widthAnchor.constraint(equalToConstant: 96).isActive = true; icon.heightAnchor.constraint(equalToConstant: 96).isActive = true
        let head = NSTextField(labelWithString: title); head.font = .systemFont(ofSize: 19, weight: .semibold)
        let body = NSTextField(wrappingLabelWithString: text); body.alignment = .center; body.textColor = .secondaryLabelColor; body.isSelectable = false; body.preferredMaxLayoutWidth = 320; body.widthAnchor.constraint(equalToConstant: 320).isActive = true
        for (i, c) in choices.enumerated() { let b = NSButton(title: c.title, target: self, action: #selector(pick)); b.tag = i; b.controlSize = .large; b.bezelStyle = .rounded; b.keyEquivalent = i == 0 ? "\r" : i == 1 ? "\u{1b}" : ""; b.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true; buttons.append(b) }
        let row = NSStackView(views: buttons.reversed()); row.spacing = 12
        let all = NSStackView(views: [icon, head, body, row]); all.orientation = .vertical; all.spacing = 10; all.setCustomSpacing(20, after: body); all.edgeInsets = .init(top: 34, left: 40, bottom: 26, right: 40); all.widthAnchor.constraint(equalToConstant: 410).isActive = true; win.contentView = all; win.setContentSize(all.fittingSize)
    }
    func show() { win.center(); NSApp.activate(ignoringOtherApps: true); win.makeKeyAndOrderFront(nil) }
    @objc private func pick(_ b: NSButton) { picked = true; win.close(); choices[b.tag].act(); done() }
    func windowWillClose(_ n: Notification) { if !picked { picked = true; done() } }
}
