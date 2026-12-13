import AppKit
import ApplicationServices

final class Settings: NSObject, NSWindowDelegate {
    let shelf: Shelf
    let window = NSWindow(contentRect: Box(x: 0, y: 0, width: 558, height: 631),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
    private let content = FlipView()
    private var actions: [Int: (NSButton) -> Void] = [:]
    private let folderLabel = NSTextField(labelWithString: "")
    private let bannerLabel = NSTextField(labelWithString: "")
    private let shortcut: String
    private var options: [String: NSButton] = [:]

    init(_ shelf: Shelf, shortcut: Bool) {
        self.shelf = shelf
        self.shortcut = shortcut ? "Click the shelf or press ⌃⌥Space to open it." : "Click the shelf to open it. ⌃⌥Space is in use."
        super.init()
        window.title = "NotchShelf Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(white: 0.095, alpha: 1)
        window.contentView = content
        window.delegate = self
        window.center()
        build()
    }

    func present() {
        shelf.close()
        sync()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if shelf.banners.enabled && !shelf.suspended { shelf.banners.configure(active: true) }
        sync()
    }

    private func sync() {
        for (key, control) in options { control.state = prefs.bool(forKey: key) ? .on : .off }
        let path = CaptureWatcher.folder.path
        folderLabel.stringValue = prefs.bool(forKey: "watch") ? (shelf.shotIssue ?? path) : "Choose the folder where macOS saves screenshots."
        folderLabel.toolTip = path
        bannerLabel.stringValue = shelf.banners.status
    }

    @objc private func clicked(_ sender: NSButton) { actions[sender.tag]?(sender); sync() }

    private func place(_ field: NSTextField, _ rect: Box, size: CGFloat = 12, bold: Bool = false) {
        field.frame = rect
        field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        field.textColor = bold ? white : muted
        field.lineBreakMode = .byTruncatingMiddle
        content.addSubview(field)
    }

    private func line(_ text: String, _ y: CGFloat, _ height: CGFloat = 18) {
        let field = NSTextField(wrappingLabelWithString: text)
        place(field, Box(x: 31, y: y, width: 498, height: height))
        field.lineBreakMode = .byWordWrapping
    }

    private func section(_ name: String, _ glyph: String, _ y: CGFloat) {
        let image = NSImageView(frame: Box(x: 32, y: y, width: 20, height: 22))
        image.image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)
        image.contentTintColor = peach
        content.addSubview(image)
        place(NSTextField(labelWithString: name), Box(x: 57, y: y + 1, width: 350, height: 21), size: 15, bold: true)
    }

    private func button(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat,
                        key: String? = nil, action: @escaping (Bool) -> Void) {
        let button: NSButton
        if let key {
            button = NSButton(checkboxWithTitle: text, target: self, action: #selector(clicked(_:)))
            options[key] = button
        } else {
            button = NSButton(title: text, target: self, action: #selector(clicked(_:)))
            button.bezelStyle = .rounded
        }
        button.frame = Box(x: x, y: y, width: w, height: 26)
        button.tag = actions.count
        actions[button.tag] = { sender in
            let on = sender.state == .on
            if let key { prefs.set(on, forKey: key) }
            action(on)
        }
        content.addSubview(button)
    }

    private func build() {
        let logo = NSImageView(frame: Box(x: 29, y: 34, width: 61, height: 61))
        logo.image = NSApp.applicationIconImage
        content.addSubview(logo)
        place(NSTextField(labelWithString: "NotchShelf"), Box(x: 98, y: 38, width: 400, height: 32), size: 24, bold: true)
        place(NSTextField(labelWithString: shortcut), Box(x: 99, y: 71, width: 422, height: 21), size: 13)
        button("Open on hover", 30, 102, 170, key: "hover") { _ in }
        button("Preview new captures", 223, 102, 240, key: "preview") { _ in }
        section("Screenshots", "camera", 143)
        button("Watch folder", 30, 168, 180, key: "watch") { [unowned self] _ in shelf.refreshFolder() }
        button("Choose folder…", 380, 166, 149) { [unowned self] _ in chooseFolder() }
        place(folderLabel, Box(x: 31, y: 196, width: 500, height: 20))
        line("All new images appear here. Click to copy, drag to share or pin to File Vault.", 216)

        section("Clipboard", "clipboard", 248)
        button("Keep session history", 30, 272, 185, key: "history") { [unowned self] enabled in
            shelf.clipboard.observe(active: !shelf.suspended)
            if !enabled { shelf.clipboard.clear(); shelf.thumbnails.clear() }
        }
        button("Pause", 235, 272, 100, key: "paused") { [unowned self] _ in
            shelf.clipboard.observe(active: !shelf.suspended)
        }
        button("Clear history", 380, 271, 149) { [unowned self] _ in shelf.clipboard.clear(); shelf.thumbnails.clear() }
        line("Up to 60 items. Images use local temporary files. Private clipboard flags are honored. Unmarked sensitive text can appear in history.", 301, 36)

        section("Playback", "music.note", 345)
        for (index, player) in Player.allCases.enumerated() {
            button(player.name, 30 + CGFloat(index * 192), 370, 172, key: "connect-" + player.rawValue) { [unowned self] _ in
                shelf.media.schedule(player)
            }
        }
        line("Allow Automation when asked for controls and timing. Open your player first.", 399)

        section("Notifications", "bell", 431)
        button("Mirror visible banners", 30, 455, 219, key: "banners") { [unowned self] enabled in
            if !enabled {
                shelf.banners.clear()
                shelf.unread = false
                shelf.close()
            }
            shelf.banners.configure(active: !shelf.suspended)
            if enabled && !AXIsProcessTrusted() {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
        }
        button("Reconnect", 380, 455, 149) { [unowned self] _ in
            shelf.banners.configure(active: !shelf.suspended)
        }
        place(bannerLabel, Box(x: 31, y: 486, width: 500, height: 19))
        line("Optional Accessibility access. Only banners that macOS exposes can appear, including Mail and WhatsApp. Keeps up to 20 in memory. Previews may be private.", 508, 49)
        button("Quit NotchShelf", 27, 578, 147) { _ in NSApp.terminate(nil) }
        button("Open shelf", 386, 578, 148) { [unowned self] _ in
            window.close()
            shelf.show(.home)
        }
    }

    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.directoryURL = CaptureWatcher.folder
        picker.prompt = "Watch folder"
        if picker.runModal() == .OK, let folder = picker.url {
            prefs.set(folder, forKey: "folder")
            prefs.set(true, forKey: "watch")
            shelf.refreshFolder()
        }
    }
}
