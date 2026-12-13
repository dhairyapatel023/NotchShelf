import AppKit
import ImageIO

func spin(until ready: () -> Bool, _ why: String) {
    let end = Date().addingTimeInterval(5)
    while !ready(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    precondition(ready(), why)
}

func save(_ view: NSView, _ name: String) {
    view.displayIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    let output = URL(fileURLWithPath: "build/\(name).png")
    try! rep.representation(using: .png, properties: [:])!.write(to: output)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
prefs.register(defaults: ["preview": true, "history": true, "hover": false])
let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let base = temp.appendingPathComponent("Data")
let watched = temp.appendingPathComponent("Shots")
let session = temp.appendingPathComponent("Session")
try privateDirectory(watched)
let board = NSPasteboard.withUniqueName()
defer {
    board.releaseGlobally()
    try? fm.removeItem(at: temp)
}

let a = watched.appendingPathComponent("First.png")
let b = watched.appendingPathComponent("Second.png")
let image = NSImage(size: NSSize(width: 1024, height: 768))
image.lockFocus()
NSGradient(starting: .systemPink, ending: .systemOrange)!.draw(in: NSRect(origin: .zero, size: image.size), angle: 40)
image.unlockFocus()
let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
try png.write(to: a)
let thumb = Thumbnails.decode(CGImageSourceCreateWithURL(a as CFURL, nil))!
precondition(thumb.size.width <= 224)
let watcher = CaptureWatcher()
var seen = 0
var fresh: Capture?
watcher.update = { shots, item, error in
    precondition(error == nil)
    seen = shots.count
    fresh = item
}
watcher.watch(watched)
spin(until: { seen == 1 }, "Initial capture scan")
precondition(fresh == nil)
try png.write(to: b, options: .atomic)
spin(until: { fresh?.url.lastPathComponent == b.lastPathComponent }, "New file event")
watcher.watch(nil)
print("PASS initial scan, atomic screenshot arrival, bounded thumbnail")

let thumbnails = Thumbnails()
var firstImage: NSImage?
thumbnails.fetch(a) { firstImage = $0 }
spin(until: { firstImage != nil }, "Initial Vault thumbnail")
try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -120)], ofItemAtPath: a.path)
var updated: NSImage?
thumbnails.fetch(a) { updated = $0 }
spin(until: { updated != nil }, "Updated Vault thumbnail")
precondition(updated !== firstImage)

let vault = Vault(root: base, session: session)
var callbacks = 0
var error: Error?
vault.changed = { failure in callbacks += 1; error = failure }
vault.load()
vault.add([a, b], copy: false)
vault.add([a, b], copy: false)
vault.add([a, b], copy: true)
var saved = false
vault.afterPendingWrites {
    let index = try! Data(contentsOf: base.appendingPathComponent("Vault.json"))
    saved = try! JSONDecoder().decode([VaultItem].self, from: index).count == 4
}
spin(until: { saved }, "Finish pending Vault writes before quitting")
spin(until: { callbacks == 4 }, "Vault insertion")
precondition(vault.items.count == 4 && error == nil)
let copy = vault.items.first!
let copyData = try Data(contentsOf: vault.url(copy))
precondition(copyData == png && vault.url(copy).path != b.path)
let reopened = Vault(root: base, session: session)
reopened.load()
spin(until: { reopened.items == vault.items }, "Vault restart")
vault.remove(vault.items.last!)
spin(until: { callbacks == 5 }, "Link removal")
precondition(fm.fileExists(atPath: a.path))
vault.add([temp], copy: true)
spin(until: { callbacks == 6 }, "Recursive copy")
precondition(error != nil && vault.items.count == 3)
print("PASS multi-link, deduplication, multi-copy, restart, unlink, recursion guard")

let clipboard = Clipboard(board: board, folder: session)
func write(_ string: String, type: String? = nil) {
    board.clearContents()
    board.setString(string, forType: .string)
    if let type { board.setData(Data(), forType: .init(type)) }
    clipboard.sample()
}
write("private", type: "org.nspasteboard.ConcealedType")
write("private", type: "org.nspasteboard.TransientType")
precondition(clipboard.entries.isEmpty)
for i in 0...64 { write("entry \(i)") }
precondition(clipboard.entries.count == 60)
write("https://example.org")
precondition(clipboard.entries.first?.symbol == "link")
board.clearContents()
board.writeObjects([a as NSURL, b as NSURL])
clipboard.sample()
precondition(clipboard.entries.first == .files([a, b]))
board.clearContents()
board.setData(png, forType: .png)
clipboard.sample()
let clip = clipboard.entries.first!
let shot = clip.capture!
precondition(fm.fileExists(atPath: shot.url.path))
precondition(clipboard.copy(clip) && board.data(forType: .png) == png)
vault.add([shot.url], copy: false)
spin(until: { callbacks == 7 }, "Temporary file guard")
precondition(error != nil)
print("PASS private types, text bounds, links, multi-file clipboard, image capture, copy-back")

for command: Playback? in [nil, .next, .previous, .toggle] {
    let script = NSAppleScript(source: Media.script(.music, command: command))!
    var failure: NSDictionary?
    if !script.compileAndReturnError(&failure) { fatalError("Music script failed: \(String(describing: failure))") }
}
print("PASS Music scripts compile against installed dictionary")

let shelf = Shelf(clipboard: clipboard, vault: reopened)
shelf.screen = NSScreen.main
shelf.shots = [Capture(url: a, date: Date())]
shelf.media.accept(Track(player: .music, title: "Audio", artist: "Artist", playing: true, duration: 100,
                         position: 45, artwork: thumb))
for mode in [Mode.closed, .home, .tray, .gallery, .vault, .clipboard, .alerts, .preview] {
    if mode == .preview { shelf.close(); shelf.display(shot) }
    else { shelf.show(mode) }
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    precondition(shelf.mode == mode, "Wrong mode for \(mode)")
    let handle = mode == .closed ? shelf.panel : shelf.cap
    precondition(handle.frame.maxY == shelf.screen!.frame.maxY && handle.isVisible)
    if mode != .closed {
        precondition(shelf.panel.frame.maxY == handle.frame.minY)
        precondition(shelf.panel.frame.maxY <= shelf.screen!.visibleFrame.maxY)
    }
    precondition(shelf.panel.level > .statusBar, "Menu bar would intercept clicks")
    precondition(shelf.board.bounds.size == shelf.panel.frame.size)
    save(shelf.board, String(describing: mode))
    if mode == .tray {
        precondition(shelf.dropTarget(NSPoint(x: 440, y: 88)) == false)
        precondition(shelf.dropTarget(NSPoint(x: 530, y: 88)) == true)
    }
    if mode == .clipboard {
        shelf.search.stringValue = "example"
        precondition(shelf.filtered == [.text("https://example.org")])
    }
}
shelf.show(.home)
precondition(shelf.playTimer?.isValid == true)
shelf.suspend()
precondition(shelf.playTimer == nil)
precondition(!shelf.panel.isVisible)
clipboard.clear()
precondition(clipboard.entries.isEmpty && !fm.fileExists(atPath: shot.url.path))
print("PASS AppKit modes, top alignment, drop zones, search, suspension, cleanup")
