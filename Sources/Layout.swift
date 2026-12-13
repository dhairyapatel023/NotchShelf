import AppKit

extension Shelf {
    var top: CGFloat { board.bounds.height - 103 }
    var right: CGFloat { board.bounds.width - 30 }

    @discardableResult
    func tile(_ frame: Box, _ hint: String, _ action: @escaping () -> Void,
              _ draw: @escaping (Tile) -> Void) -> Tile {
        let button = Tile(frame, hint)
        button.perform = action
        button.render = draw
        button.dragState = { [weak self] in self?.drag($0) }
        board.addSubview(button)
        return button
    }

    func icon(_ name: String, _ hint: String, _ frame: Box, _ action: @escaping () -> Void,
              size: CGFloat = 13, circle: Bool = false, tint: NSColor = white) {
        tile(frame, hint, action) { view in
            if circle {
                rounded(view.bounds.insetBy(dx: 1, dy: 1), view.bounds.height / 2 - 1,
                        view.hovered ? edge : pill, border: edge)
            }
            symbol(name, view.bounds, size, tint)
        }
    }

    func chip(_ text: String, _ frame: Box, _ action: @escaping () -> Void) {
        tile(frame, text, action) { view in
            rounded(view.bounds.insetBy(dx: 1, dy: 1), 10, view.hovered ? edge : pill, border: edge)
            label(text, view.bounds, 12, .medium, white, .center)
        }
    }

    func header() {
        let tray = mode == .tray
        for (x, title, name, active, destination) in [
            (27, "Home", "square.3.layers.3d", !tray && mode == .home, Mode.home),
            (101, "Tray", "tray", tray, .tray)] {
            let rect = Box(x: x, y: 5, width: title == "Home" ? 71 : 63, height: 24)
            tile(rect, title, { [unowned self] in show(destination) }) { view in
                if active { rounded(view.bounds.insetBy(dx: 0.5, dy: 1), 11, pill, border: edge) }
                let tint = active ? white : muted
                symbol(name, Box(x: 6, y: 0, width: 18, height: 24), 11, tint)
                label(title, Box(x: 26, y: 0, width: 44, height: 24), 12.5, .medium, tint)
            }
        }
        let end = right
        icon("clipboard", "Clipboard history", Box(x: end - 95, y: 3, width: 28, height: 28),
             { [unowned self] in show(.clipboard) }, tint: mode == .clipboard ? peach : white)
        let dot = unread
        let selected = mode == .alerts
        tile(Box(x: end - 58, y: 3, width: 28, height: 28), "Notifications",
             { [unowned self] in show(.alerts) }) { view in
            symbol("bell", view.bounds, 13, selected ? peach : white)
            if dot { rounded(Box(x: 19, y: 5, width: 5, height: 5), 2.5, blue) }
        }
        icon("slider.horizontal.3", "Settings", Box(x: end - 21, y: 3, width: 28, height: 28), settings)
    }

    func closedView(_ board: Board) {
        board.needsDisplay = true
        let chevron = mode == .closed ? "chevron.down" : "chevron.up"
        let track = media.current
        let dot = unread
        let w = board.bounds.width
        let h = board.bounds.height
        board.layerDraw = {
            let left = Box(x: 18, y: (h - 23) / 2, width: 23, height: 23)
            let right = Box(x: w - 33, y: 0, width: 22, height: h)
            if let track {
                photo(track.artwork, in: left, radius: 4, fallback: "music.note")
                symbol(track.playing ? "pause.fill" : "play.fill", right, 10, peach)
            } else {
                symbol("square.3.layers.3d", left, 13)
                symbol(chevron, right, 10, muted)
            }
            if dot { rounded(Box(x: w - 16, y: 6, width: 5, height: 5), 2.5, blue) }
        }
        board.toolTip = track.map { "\($0.title) — \($0.artist)" } ?? "Open NotchShelf"
    }

    func previewView() {
        let w = board.bounds.width
        let y = board.bounds.height - 40
        if let shot = preview {
            captureTile(shot, Box(x: 21, y: y - 20, width: 78, height: 49))
            board.layerDraw = {
                label("Screenshot", Box(x: 113, y: y + 2, width: w - 211, height: 20), 14, .semibold)
                label("Just now", Box(x: 113, y: y + 20, width: 100, height: 15), 11, .regular, muted)
            }
            icon("square.on.square", "Copy screenshot", Box(x: w - 86, y: y - 11, width: 31, height: 31),
                 { [unowned self] in copy(.image(shot, 0)) }, size: 14, circle: true)
            icon("pin", "Pin a copy in File Vault", Box(x: w - 50, y: y - 11, width: 31, height: 31),
                 { [unowned self] in store([shot.url], copy: true) }, size: 14, circle: true)
        } else if let alert = alertPreview {
            board.layerDraw = {
                symbol("bell.fill", Box(x: 24, y: 3, width: 24, height: 26), 12, blue)
                label(alert, Box(x: 28, y: y + 5, width: w - 56, height: 28), 13, .medium)
            }
        }
    }

    func section(_ title: String, _ frame: Box, _ destination: Mode) {
        tile(frame, title, { [unowned self] in show(destination) }) { view in
            label(title, view.bounds, 14, .semibold)
            symbol("chevron.right", Box(x: view.bounds.width - 12, y: 0, width: 12, height: 23), 9, muted)
        }
    }

    func homeView() {
        let y = top
        let shift = board.bounds.width - 616
        let x = 279 + shift
        board.layerDraw = {
            for left in [x - 20, x + 163] {
                rounded(Box(x: left, y: y + 3, width: 0.65, height: 77), 0, edge)
            }
        }
        playerView(extra: shift)
        section("Screenshots", Box(x: x, y: y - 2, width: 144, height: 23), .gallery)
        let recent = captures
        for (index, shot) in recent.prefix(2).enumerated() {
            captureTile(shot, Box(x: x + CGFloat(index * 76), y: y + 28, width: 68, height: 44))
        }
        if recent.isEmpty {
            let text = shotIssue == nil ? "No captures yet" : "Choose folder"
            tile(Box(x: x, y: y + 28, width: 144, height: 44), text, settings) { view in
                rounded(view.bounds, 7, NSColor(white: 0.09, alpha: 1))
                symbol("camera", Box(x: 4, y: 0, width: 30, height: 44), 13, muted)
                label(text, Box(x: 36, y: 0, width: 105, height: 44), 12, .medium, muted)
            }
        }
        section("File Vault", Box(x: x + 182, y: y - 2, width: 120, height: 23), .vault)
        for (index, item) in vault.items.prefix(2).enumerated() {
            vaultTile(item, Box(x: x + 182 + CGFloat(index * 43), y: y + 30, width: 37, height: 40), compact: true)
        }
        if vault.items.isEmpty {
            tile(Box(x: x + 182, y: y + 30, width: 86, height: 40), "Open Tray",
                 { [unowned self] in show(.tray) }) { view in
                label("Add files", view.bounds, 12, .medium, muted)
            }
        }
        icon("plus", "Add files in Tray", Box(x: x + 273, y: y + 33, width: 34, height: 34),
             { [unowned self] in show(.tray) }, size: 14, circle: true)
    }

    func playerView(extra: CGFloat) {
        let y = top
        let track = media.current
        let cover = Box(x: 28, y: y, width: 86, height: 86)
        let source = track?.player
        tile(cover, "Music and Spotify", { [unowned self] in playerMenu() }) { view in
            let box = Box(x: 0, y: 0, width: 81, height: 81)
            photo(track?.artwork, in: box, radius: 11, fallback: "music.note")
            let badge = Box(x: 65, y: 65, width: 20, height: 20)
            let tint = source == .spotify ? NSColor.systemGreen : NSColor.systemPink
            rounded(badge, 6, tint)
            symbol("music.note", badge, 12, white, .bold)
        }
        let width = 115 + extra
        let issue = media.problem
        let title = track?.title ?? "Now Playing"
        let subtitle = issue ?? track?.artist ?? "Music or Spotify"
        tile(Box(x: 125, y: y, width: width, height: 42), title + " — " + subtitle,
             { [unowned self] in playerMenu() }) { _ in
            label(title, Box(x: 0, y: 0, width: width, height: 20), 15.5, .semibold)
            label(subtitle, Box(x: 0, y: 21, width: width, height: 17), 13.5, .regular, issue == nil ? muted : peach)
        }
        guard let track else {
            chip("Choose player", Box(x: 124, y: y + 50, width: width + 2, height: 28),
                 { [unowned self] in playerMenu() })
            return
        }
        if track.progress != nil {
            let progress = ProgressLine(frame: Box(x: 125, y: y + 46, width: width, height: 6))
            progress.track = track
            board.addSubview(progress)
            if track.playing {
                let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak progress] timer in
                    progress?.needsDisplay = true
                    if progress?.track?.progress == 1 { timer.invalidate() }
                }
                timer.tolerance = 0.25
                playTimer = timer
            }
        } else {
            tile(Box(x: 125, y: y + 40, width: width, height: 14), "Connect for playback position",
                 { [unowned self] in playerMenu() }) { view in
                label(track.player.name, view.bounds, 10, .medium, peach)
            }
        }
        for (index, command) in [Playback.previous, .toggle, .next].enumerated() {
            let name = ["backward.end.fill", track.playing ? "pause.fill" : "play.fill", "forward.end.fill"][index]
            let frame = Box(x: 121 + CGFloat(index) * (width - 26) / 2, y: y + 55, width: 29, height: 29)
            icon(name, command.rawValue, frame, { [unowned self] in
                prefs.set(true, forKey: "connect-" + track.player.rawValue)
                media.request(track.player, command: command)
            }, size: index == 1 ? 14 : 12)
        }
    }

    func playerMenu() {
        let menu = NSMenu()
        for player in Player.allCases {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.rawValue) else { continue }
            let name = player.running ? "Connect to " : "Open "
            menu.addItem(MenuAction(name + player.name) { [weak self] in
                prefs.set(true, forKey: "connect-" + player.rawValue)
                if player.running { self?.media.request(player) }
                else { NSWorkspace.shared.open(url) }
            })
        }
        menu.addItem(MenuAction("Playback settings…") { [weak self] in self?.settings() })
        menu.popUp(positioning: nil, at: NSPoint(x: 125, y: top + 54), in: board)
    }
}

final class ProgressLine: FlipView {
    var track: Track?
    override func draw(_ dirtyRect: NSRect) {
        rounded(Box(x: 0, y: 1, width: bounds.width, height: 3), 1.5, edge)
        if let ratio = track?.progress, ratio > 0 {
            rounded(Box(x: 0, y: 1, width: bounds.width * ratio, height: 3), 1.5, peach)
        }
    }
}
