import AppKit

let app = NSApplication.shared
if let id = Bundle.main.bundleIdentifier,
   let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
    .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    other.activate(options: [])
    exit(0)
}
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()
