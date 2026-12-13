import AppKit
import ImageIO

enum Player: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String { self == .music ? "Music" : "Spotify" }
    var connected: Bool { prefs.bool(forKey: "connect-" + rawValue) }
    var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    var event: Notification.Name {
        .init(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged")
    }
}

struct Track {
    let player: Player
    let title: String
    let artist: String
    let playing: Bool
    let duration: Double
    let position: Double?
    let artwork: NSImage?
    let stamp = ProcessInfo.processInfo.systemUptime

    var progress: Double? {
        guard let position, duration > 0 else { return nil }
        let elapsed = playing ? ProcessInfo.processInfo.systemUptime - stamp : 0
        return min(1, max(0, (position + elapsed) / duration))
    }
}

enum Playback: String { case previous = "previous track", toggle = "playpause", next = "next track" }

final class Media {
    private let queue = DispatchQueue(label: "NotchShelf.music", qos: .utility)
    private var pending: [Player: DispatchWorkItem] = [:]
    private var revisions: [Player: Int] = [:]
    private(set) var current: Track?
    private(set) var problem: String?
    var changed: (() -> Void)?
    var active = false

    init() {
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(event(_:)),
                name: player.event, object: nil, suspensionBehavior: .coalesce)
        }
    }

    @objc private func event(_ notification: Notification) {
        guard active, let player = Player.allCases.first(where: { $0.event == notification.name }),
              let info = notification.userInfo else { return }
        let state = info["Player State"] as? String
        if state == "Stopped" {
            if current?.player == player { current = nil; changed?() }
        } else if let title = info["Name"] as? String, player.running {
            let track = Track(player: player, title: title, artist: info["Artist"] as? String ?? "",
                              playing: state == "Playing", duration: 0, position: nil, artwork: nil)
            accept(track)
        }
        schedule(player)
    }

    func accept(_ track: Track) {
        if current?.playing == true && current?.player != track.player && !track.playing { return }
        current = track
        problem = nil
        changed?()
    }

    func refresh() {
        if let player = current?.player, !player.running { current = nil; changed?() }
        for player in Player.allCases { schedule(player) }
    }

    func schedule(_ player: Player) {
        pending[player]?.cancel()
        revisions[player, default: 0] += 1
        guard active, player.connected, player.running else { return }
        let item = DispatchWorkItem { [weak self] in self?.request(player) }
        pending[player] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: item)
    }

    func request(_ player: Player, command: Playback? = nil) {
        guard active, player.running else { return }
        revisions[player, default: 0] += 1
        let revision = revisions[player]
        queue.async {
            let result = Self.query(player, command: command)
            DispatchQueue.main.async {
                guard self.active, player.running, self.revisions[player] == revision else { return }
                switch result {
                case .success(let track?):
                    self.accept(track)
                    return
                case .success(nil):
                    self.problem = nil
                    if self.current?.player == player { self.current = nil }
                case .failure:
                    self.problem = "Check Automation access for \(player.name)"
                }
                self.changed?()
            }
        }
    }

    // A separate process keeps a slow player or an Automation prompt off the UI thread.
    static func script(_ player: Player, command: Playback?) -> String {
        let art = player == .music ? """
            try
                set artBytes to raw data of artwork 1 of currentSongRef
                set artFile to open for access (POSIX file artPath) with write permission
                try
                    write artBytes to artFile
                end try
                close access artFile
            end try
            """ : ""
        return """
        on run argv
            set artPath to item 1 of argv
            set sep to ASCII character 31
            if application id "\(player.rawValue)" is not running then return ""
            with timeout of 5 seconds
                tell application id "\(player.rawValue)"
                    \(command?.rawValue ?? "")
                    if player state is stopped then return ""
                    set currentSongRef to current track
                    set playingNow to (player state is playing)
                    set progressNow to player position
                    set songLength to duration of currentSongRef
                    set songName to name of currentSongRef
                    set artistName to ""
                    try
                        set artistName to artist of currentSongRef
                    end try
                    \(art)
                    return songName & sep & artistName & sep & (playingNow as string) & sep & (songLength as string) & sep & (progressNow as string)
                end tell
            end timeout
        end run
        """
    }

    private static func query(_ player: Player, command: Playback?) -> Result<Track?, Error> {
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let art = temp.appendingPathComponent("cover")
        defer { try? fm.removeItem(at: temp) }
        let output = Pipe()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", script(player, command: command), art.path]
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        do {
            try privateDirectory(temp)
            try task.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return .failure(ShelfError.busy) }
            let fields = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
                .components(separatedBy: "\u{1F}")
            guard fields.count == 5 else { return .success(nil) }
            var artwork: NSImage?
            if fm.fileExists(atPath: art.path) {
                artwork = Thumbnails.decode(CGImageSourceCreateWithURL(art as CFURL, nil))
            }
            let length = Double(fields[3].replacingOccurrences(of: ",", with: ".")) ?? 0
            return .success(Track(player: player, title: fields[0], artist: fields[1],
                playing: fields[2] == "true", duration: player == .spotify ? length / 1000 : length,
                position: Double(fields[4].replacingOccurrences(of: ",", with: ".")), artwork: artwork))
        } catch { return .failure(error) }
    }
}
