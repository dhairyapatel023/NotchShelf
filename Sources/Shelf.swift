import AppKit

enum Mode {
    case closed, home, tray, preview, gallery, vault, clipboard, alerts
}

final class Shelf: NSObject, NSSearchFieldDelegate {
    let panel = ShelfPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
    let board = Board()
    let vault: Vault
    let clipboard: Clipboard
    let watcher = CaptureWatcher()
    let thumbnails = Thumbnails()
    let media = Media()
    let banners = Banners()
    var screen: NSScreen?
    var shots: [Capture] = []
    var shotIssue: String?
    var preview: Capture?
    var alertPreview: String?
    var unread = false
    var mode: Mode = .closed
    var page = 0
    var selection = Set<UUID>()
    let search = NSSearchField()
    var dragging = false
    var suspended = false
    var chooserOpen = false
    var settings: () -> Void = {}
    var playTimer: Timer?
    var note: String?
    var pendingNote: DispatchWorkItem?
    private var transition: DispatchWorkItem?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var firstHover = false
    private var redrawAfterDrag = false
    var captures: [Capture] {
        (shots + clipboard.entries.compactMap(\.capture)).sorted { $0.date > $1.date }
    }

    init(clipboard: Clipboard = Clipboard(), vault: Vault = Vault()) {
        self.clipboard = clipboard
        self.vault = vault
        super.init()
        board.owner = self
        board.registerForDraggedTypes([.fileURL])
        panel.contentView = board
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar + 1
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)
        search.delegate = self
        search.placeholderString = "Search clipboard"
        search.focusRingType = .none
        search.sendsSearchStringImmediately = true
    }

    func start() {
        screen = NSScreen.main
        vault.changed = { [weak self] error in
            guard let self else { return }
            self.selection.formIntersection(self.vault.items.map(\.id))
            if let error { self.feedback(error.localizedDescription) }
            else if [.home, .vault].contains(self.mode) { self.redraw() }
        }
        vault.load()
        watcher.update = { [weak self] shots, newest, issue in
            guard let self else { return }
            self.shots = shots
            self.shotIssue = issue
            if let newest { self.display(newest) }
            else if [.home, .tray, .gallery].contains(self.mode) { self.redraw() }
        }
        clipboard.changed = { [weak self] shot in
            guard let self else { return }
            if let shot { self.display(shot) }
            else if self.mode == .preview, let old = self.preview, !self.captures.contains(old) { self.close() }
            else if [.home,.tray,.gallery,.clipboard].contains(self.mode) { self.redraw() }
        }
        media.changed = { [weak self] in
            guard let self, [.home, .closed].contains(self.mode) else { return }
            self.redraw()
        }
        banners.changed = { [weak self] in
            guard let self else { return }
            self.unread = self.mode != .alerts
            if self.mode == .closed {
                self.alertPreview = self.banners.messages.first
                self.show(.preview)
            } else { self.redraw() }
        }
        resume()
    }

    func refreshFolder() {
        let enabled = prefs.bool(forKey: "watch")
        shots = []
        shotIssue = enabled ? nil : "Choose a folder in Settings"
        watcher.watch(enabled && !suspended ? CaptureWatcher.folder : nil)
    }

    func suspend() {
        suspended = true
        playTimer?.invalidate()
        playTimer = nil
        close()
        panel.orderOut(nil)
        watcher.watch(nil)
        clipboard.observe(active: false)
        media.active = false
        banners.configure(active: false)
        thumbnails.clear()
    }

    func resume() {
        suspended = false
        refreshFolder()
        clipboard.observe(active: true)
        media.active = true
        media.refresh()
        banners.configure(active: true)
        show(.closed)
    }

    func move(to screen: NSScreen?) {
        self.screen = screen ?? NSScreen.main
        show(mode)
    }

    func toggle() {
        if mode == .closed || mode == .preview {
            screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? screen
            show(.home)
        } else { close() }
    }

    func backgroundClick() {
        if mode == .preview, let preview { copy(.image(preview, 0)) }
        else if mode == .preview { show(.alerts) }
        else if mode == .closed { show(.home) }
        else if firstHover { firstHover = false }
        else { close() }
    }

    func entered() {
        transition?.cancel()
        if mode == .closed && prefs.bool(forKey: "hover") {
            schedule(0.24) {
                guard self.mode == .closed, self.panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.show(.home)
                self.firstHover = true
            }
        }
    }

    func exited() {
        if mode == .closed { transition?.cancel(); return }
        guard !dragging, !chooserOpen, mode != .clipboard else { return }
        schedule(mode == .preview ? 2.8 : 0.75) {
            if !self.panel.frame.contains(NSEvent.mouseLocation) && !self.dragging && !self.chooserOpen { self.close() }
        }
    }

    private func schedule(_ seconds: Double, _ action: @escaping () -> Void) {
        transition?.cancel()
        let job = DispatchWorkItem(block: action)
        transition = job
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: job)
    }

    func close() {
        show(.closed)
    }

    func display(_ shot: Capture) {
        guard [.closed, .preview].contains(mode), !dragging, prefs.bool(forKey: "preview") else {
            redraw()
            return
        }
        preview = shot
        alertPreview = nil
        show(.preview)
    }

    func show(_ next: Mode) {
        transition?.cancel()
        transition = nil
        firstHover = false
        if mode != next {
            page = 0
            selection.removeAll()
            search.stringValue = ""
            if mode == .clipboard { panel.resignKey() }
            note = nil
        }
        mode = next
        if mode == .alerts { unread = false }
        if mode != .preview { preview = nil; alertPreview = nil }
        if mode == .preview { schedule(5) { self.close() } }
        outsideClicks(enabled: mode != .closed)
        guard !suspended, let target = screen ?? NSScreen.main else { return }
        let size = dimensions(target)
        let frame = NSRect(x: round(target.frame.midX - size.width / 2), y: target.frame.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: false)
        redraw()
        panel.invalidateShadow()
        panel.orderFrontRegardless()
        if mode == .clipboard && clipboard.enabled {
            panel.makeKey()
            panel.makeFirstResponder(search)
        }
    }

    private func outsideClicks(enabled: Bool) {
        if enabled && globalMonitor == nil {
            let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask.union(.leftMouseUp)) { [weak self] event in
                guard let self, !self.chooserOpen else { return }
                // A Finder drag starts outside the Tray. Dismiss only on release outside it.
                if event.type == .leftMouseDown && self.mode == .tray { return }
                if event.type == .leftMouseUp &&
                    (self.mode != .tray || self.panel.frame.contains(NSEvent.mouseLocation)) { return }
                self.close()
            }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                if let self, let window = event.window, window != self.panel, !self.chooserOpen,
                   window.level == .normal { self.close() }
                return event
            }
        } else if !enabled {
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            globalMonitor = nil
            localMonitor = nil
        }
    }

    func dimensions(_ target: NSScreen) -> NSSize {
        let safe = ceil(target.safeAreaInsets.top)
        var camera: CGFloat = 0
        if let left = target.auxiliaryTopLeftArea, let right = target.auxiliaryTopRightArea {
            camera = ceil(right.minX - left.maxX)
        }
        switch mode {
        case .closed:
            return NSSize(width: max(262, camera + 84) + 16, height: max(35, safe + 3))
        case .preview:
            return NSSize(width: max(382, camera + 190) + 16, height: max(69, safe + 39))
        default:
            return NSSize(width: max(600, camera + 326) + 16, height: max(145, safe + 108))
        }
    }

    func redraw() {
        guard !suspended else { return }
        if dragging { redrawAfterDrag = true; return }
        playTimer?.invalidate()
        playTimer = nil
        for view in board.subviews where view !== search || mode != .clipboard { view.removeFromSuperview() }
        board.layerDraw = nil
        board.toolTip = nil
        board.radius = mode == .closed ? 12 : (mode == .preview ? 15 : 21)
        switch mode {
        case .closed: closedView()
        case .preview: previewView()
        default:
            header()
            switch mode {
            case .home: homeView()
            case .tray: trayView()
            case .gallery: collectionView(isVault: false)
            case .vault: collectionView(isVault: true)
            case .clipboard: clipboardView()
            case .alerts: alertView()
            default: break
            }
        }
        if let note, mode != .closed {
            tile(Box(x: 32, y: board.bounds.height - 36, width: board.bounds.width - 64, height: 30),
                 note, { [weak self] in self?.note = nil; self?.redraw() }) { view in
                rounded(view.bounds.insetBy(dx: 1, dy: 1), 12, pill, border: edge)
                label(note, view.bounds.insetBy(dx: 10, dy: 0), 12, .medium, white, .center)
            }
        }
        board.needsDisplay = true
    }

    func controlTextDidChange(_ obj: Notification) { page = 0; redraw() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { close(); return true }
        if selector == #selector(NSResponder.insertNewline(_:)), let top = filtered.dropFirst(page * 3).first {
            copy(top)
            return true
        }
        return false
    }

    func feedback(_ text: String) {
        if mode == .closed { show(.vault) }
        note = text
        redraw()
        pendingNote?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.note = nil; self?.redraw() }
        pendingNote = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func copy(_ item: Clip) {
        if clipboard.copy(item) {
            if mode == .clipboard { close() } else { feedback("Copied to clipboard") }
        } else { feedback("Couldn’t copy this item") }
    }

    func store(_ urls: [URL], copy: Bool) {
        if mode == .tray { show(.vault) }
        page = 0
        note = copy ? "Saving to File Vault…" : "Adding links to File Vault…"
        redraw()
        vault.add(urls, copy: copy) { [weak self] success in
            guard let self, success, self.mode != .closed else { return }
            self.feedback(copy ? "Saved to File Vault" : "Linked in File Vault")
        }
    }

    func choose(copy: Bool) {
        chooserOpen = true
        let open = NSOpenPanel()
        open.allowsMultipleSelection = true
        open.canChooseDirectories = true
        open.prompt = copy ? "Keep a copy" : "Link"
        NSApp.activate(ignoringOtherApps: true)
        if open.runModal() == .OK { store(open.urls, copy: copy) }
        chooserOpen = false
    }

    func drag(_ value: Bool) {
        dragging = value
        if !value {
            if redrawAfterDrag { redrawAfterDrag = false; redraw() }
            if !panel.frame.contains(NSEvent.mouseLocation) { close() }
        }
    }

    func populate(_ menu: NSMenu) {
        for (name, destination) in [("Home", Mode.home), ("Tray", .tray), ("File Vault", .vault),
                                     ("Screenshots", .gallery), ("Clipboard", .clipboard), ("Notifications", .alerts)] {
            menu.addItem(MenuAction(name) { [weak self] in self?.show(destination) })
        }
        menu.addItem(.separator())
        for screen in NSScreen.screens {
            let item = MenuAction("Show on " + screen.localizedName) { [weak self] in self?.move(to: screen) }
            item.state = screen == self.screen ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction("Settings…") { [weak self] in self?.settings() })
        menu.addItem(MenuAction("Quit NotchShelf") { NSApp.terminate(nil) })
    }
}
