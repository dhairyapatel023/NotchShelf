import AppKit
import UniformTypeIdentifiers

extension Shelf {
    func captureTile(_ shot: Capture, _ rect: Box) {
        let view = tile(rect, "Copy \(shot.url.lastPathComponent) · Drag to share · Right-click to pin",
                        { [unowned self] in copy(.image(shot, 0)) }) { view in
            photo(view.image, in: view.bounds, radius: 6)
            if view.hovered { rounded(view.bounds.insetBy(dx: 1, dy: 1), 5, .clear, border: white, width: 1.5) }
        }
        view.files = [shot.url]
        thumbnails.fetch(shot.url, date: shot.date) { [weak view] in view?.image = $0 }
        view.context = { [unowned self] in
            let menu = NSMenu()
            menu.addItem(MenuAction("Pin a copy in File Vault") { [weak self] in self?.store([shot.url], copy: true) })
            menu.addItem(MenuAction("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([shot.url]) })
            return menu
        }
    }

    func vaultTile(_ item: VaultItem, _ rect: Box, compact: Bool) {
        let file = vault.url(item)
        let selected = selection.contains(item.id)
        let description = item.isCopy ? "Copy" : "Link"
        let hint = "\(description) · \(item.name)\nDrag to share · ⌘-click to select · Right-click for options"
        let view = tile(rect, hint, { [unowned self] in
            if NSEvent.modifierFlags.contains(.command) {
                if !selection.insert(item.id).inserted { selection.remove(item.id) }
                redraw()
            } else if fm.fileExists(atPath: file.path) {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } else { feedback("File unavailable. Right-click to remove its link.") }
        }) { view in
            let box = compact ? view.bounds.insetBy(dx: 0.5, dy: 2)
                : Box(x: view.bounds.midX - 22, y: 1, width: 44, height: 44)
            if let image = view.image {
                photo(image, in: box, radius: 6)
            } else {
                let type = UTType(filenameExtension: file.pathExtension) ?? .folder
                NSWorkspace.shared.icon(for: type).draw(in: box, from: .zero, operation: .sourceOver, fraction: 1,
                                                        respectFlipped: true, hints: nil)
            }
            if !item.isCopy {
                let badge = Box(x: box.minX, y: box.maxY - 13, width: 14, height: 14)
                rounded(badge, 7, pill)
                symbol("link", badge, 8, white, .bold)
            }
            if !compact {
                label(item.name, Box(x: 0, y: 46, width: rect.width, height: 17), 11, .regular, muted, .center)
            }
            if selected { rounded(view.bounds.insetBy(dx: 1, dy: 1), 7, .clear, border: blue, width: 1.5) }
        }
        view.files = selected ? vault.items.filter { selection.contains($0.id) }.map(vault.url) : [file]
        if UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true {
            thumbnails.fetch(file, date: nil) { [weak view] in view?.image = $0 }
        }
        view.context = { [unowned self] in
            let menu = NSMenu()
            menu.addItem(MenuAction("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) })
            menu.addItem(MenuAction("Copy file") { [weak self] in self?.copy(.files([file])) })
            let title = item.isCopy ? "Move Vault copy to Trash" : "Remove link"
            menu.addItem(MenuAction(title) { [weak self] in self?.vault.remove(item) })
            return menu
        }
    }

    func zone(_ copy: Bool) -> Box {
        Box(x: right - (copy ? 91 : 182), y: top + 20, width: copy ? 91 : 84, height: 51)
    }

    func dropTarget(_ point: NSPoint) -> Bool? {
        for copy in [false, true] where zone(copy).insetBy(dx: -2, dy: -9).contains(point) { return copy }
        return nil
    }

    func trayView() {
        let list = Array(captures.prefix(4))
        let y = top
        let end = right
        board.layerDraw = {
            label("Recent captures", Box(x: 30, y: y - 4, width: 200, height: 19), 13, .medium, muted)
            label("File Vault", Box(x: end - 179, y: y - 4, width: 160, height: 19), 13, .medium, muted)
            rounded(Box(x: end - 199, y: y + 1, width: 0.65, height: 81), 0, edge)
            if list.isEmpty {
                label("No recent captures", Box(x: 30, y: y + 30, width: 300, height: 28), 13, .regular, muted)
            }
            for (index, shot) in list.enumerated() {
                label(shot.age, Box(x: 30 + 88 * CGFloat(index), y: y + 74, width: 78, height: 16),
                      11.5, .regular, muted, .center)
            }
        }
        for (index, shot) in list.enumerated() {
            captureTile(shot, Box(x: 30 + 88 * CGFloat(index), y: y + 22, width: 78, height: 47))
        }
        for copy in [false, true] {
            let name = copy ? "Keep a copy" : "Link"
            let zone = zone(copy)
            tile(Box(x: zone.minX, y: zone.minY, width: zone.width, height: 72), name,
                 { [unowned self] in choose(copy: copy) }) { [weak board] _ in
                let active = board?.dropMode == copy
                let frame = Box(x: 1.5, y: 1.5, width: zone.width - 3, height: zone.height - 3)
                rounded(frame, 8, active ? NSColor(red: 0.06, green: 0.15, blue: 0.26, alpha: 1) :
                    NSColor(white: 0.105, alpha: 1), border: active ? blue : edge, width: active ? 1.5 : 0.8)
                symbol(copy ? "doc.on.doc" : "link", frame, 18, active ? blue : white, .medium)
                label(name, Box(x: 0, y: 53, width: zone.width, height: 17), 11.5, .medium, white, .center)
            }
        }
    }

    func paging(count: Int, perPage: Int, x: CGFloat, y: CGFloat) -> Int {
        let last = max(0, (count - 1) / perPage)
        page = max(0, min(page, last))
        if page > 0 {
            icon("chevron.left", "Previous page", Box(x: x, y: y, width: 24, height: 24),
                 { [unowned self] in page -= 1; redraw() }, size: 11)
        }
        if page < last {
            icon("chevron.right", "Next page", Box(x: x + 27, y: y, width: 24, height: 24),
                 { [unowned self] in page += 1; redraw() }, size: 11)
        }
        return page * perPage
    }

    func collectionView(isVault: Bool) {
        let y = top
        let list = captures
        let count = isVault ? vault.items.count : list.count
        let title = isVault ? "File Vault" : "Screenshots"
        let first = paging(count: count, perPage: 6, x: right - 51, y: y - 5)
        let empty = isVault ? "Add files from Tray" : (shotIssue ?? "No captures in this folder yet")
        let summary = selection.isEmpty ? "\(count)" : "\(selection.count) selected"
        board.layerDraw = {
            label(title, Box(x: 30, y: y - 5, width: 106, height: 23), 14, .semibold)
            label(summary, Box(x: 137, y: y - 5, width: 160, height: 23), 12, .medium, muted)
            if count == 0 { label(empty, Box(x: 30, y: y + 28, width: 420, height: 30), 13, .regular, muted) }
        }
        chip(isVault ? "Add files" : "Folder…", Box(x: right - 137, y: y - 6, width: 77, height: 25),
             { [unowned self] in isVault ? show(.tray) : settings() })
        for index in first..<min(count, first + 6) {
            let x = 30 + CGFloat(index - first) * 94
            if isVault {
                vaultTile(vault.items[index], Box(x: x, y: y + 23, width: 85, height: 64), compact: false)
            } else {
                let shot = list[index]
                captureTile(shot, Box(x: x, y: y + 24, width: 84, height: 49))
                let date = NSTextField(labelWithString: shot.age)
                date.font = .systemFont(ofSize: 11)
                date.textColor = muted
                date.alignment = .center
                date.frame = Box(x: x, y: y + 75, width: 84, height: 16)
                board.addSubview(date)
            }
        }
    }

    var filtered: [Clip] {
        let query = search.stringValue
        return clipboard.entries.filter { query.isEmpty || $0.label.localizedCaseInsensitiveContains(query) }
    }

    func clipboardView() {
        guard clipboard.enabled else {
            search.removeFromSuperview()
            invitation("Clipboard history is off", "Enable session history for text, links, files and images.")
            return
        }
        let y = top
        search.frame = Box(x: 30, y: y - 6, width: 331, height: 24)
        if search.superview == nil { board.addSubview(search) }
        chip(clipboard.paused ? "Resume" : "Pause", Box(x: right - 209, y: y - 7, width: 77, height: 25),
             { [unowned self] in
                prefs.set(!clipboard.paused, forKey: "paused")
                clipboard.observe(active: !suspended)
                redraw()
             })
        chip("Clear", Box(x: right - 126, y: y - 7, width: 61, height: 25),
             { [unowned self] in clipboard.clear(); thumbnails.clear() })
        let entries = filtered
        let start = paging(count: entries.count, perPage: 3, x: right - 52, y: y - 7)
        if entries.isEmpty {
            let message = search.stringValue.isEmpty ? "Copied items will appear here" : "No matches"
            board.layerDraw = { label(message, Box(x: 31, y: y + 32, width: 450, height: 23), 13, .regular, muted) }
        }
        for (index, entry) in entries.dropFirst(start).prefix(3).enumerated() {
            let title = entry.label
            let name = entry.symbol
            let view = tile(Box(x: 28, y: y + 20 + CGFloat(index * 24), width: 558, height: 24),
                            String(title.prefix(200)), { [unowned self] in copy(entry) }) { view in
                let leading = Box(x: 4, y: 3, width: 22, height: 18)
                if let image = view.image { photo(image, in: leading, radius: 3) }
                else { symbol(name, leading, 11, muted) }
                label(title, Box(x: 34, y: 0, width: 485, height: 24), 12.5)
                symbol("square.on.square", Box(x: 526, y: 0, width: 28, height: 24), 11, muted)
            }
            if case .files(let urls) = entry { view.files = urls }
            if let shot = entry.capture {
                view.files = [shot.url]
                thumbnails.fetch(shot.url, date: shot.date) { [weak view] in view?.image = $0 }
            }
        }
    }

    func invitation(_ title: String, _ detail: String) {
        let y = top
        board.layerDraw = {
            label(title, Box(x: 30, y: y + 7, width: 440, height: 24), 15, .semibold)
            label(detail, Box(x: 30, y: y + 35, width: 440, height: 24), 13, .regular, muted)
        }
        chip("Settings…", Box(x: right - 90, y: y + 20, width: 90, height: 28), settings)
    }

    func alertView() {
        let entries = banners.messages
        if entries.isEmpty {
            invitation("Notifications", banners.status)
            return
        }
        let y = top
        let start = paging(count: entries.count, perPage: 3, x: right - 51, y: y - 6)
        chip("Clear", Box(x: right - 130, y: y - 6, width: 64, height: 25),
             { [unowned self] in banners.clear(); redraw() })
        board.layerDraw = {
            label("Notifications", Box(x: 30, y: y - 4, width: 155, height: 20), 14, .semibold)
        }
        for (index, message) in entries.dropFirst(start).prefix(3).enumerated() {
            tile(Box(x: 30, y: y + 19 + CGFloat(index * 24), width: 550, height: 24), message,
                 { [unowned self] in copy(.text(message)) }) { view in
                symbol("bell", Box(x: 2, y: 0, width: 20, height: 24), 11, muted)
                label(message, Box(x: 29, y: 0, width: 518, height: 24), 12.5)
            }
        }
    }
}
