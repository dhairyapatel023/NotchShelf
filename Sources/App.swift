import AppKit
import Carbon.HIToolbox

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let shelf = Shelf()
    private var status: NSStatusItem!
    private lazy var settings = Settings(shelf, shortcut: hotkey != nil)
    private var hotkey: EventHotKeyRef?
    private var sleeping = false
    private var locked = false
    private var away = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs.register(defaults: ["hover": true, "preview": true])
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "square.3.layers.3d", accessibilityDescription: "NotchShelf")
        status.button?.toolTip = "NotchShelf"
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        registerShortcut()
        shelf.settings = { [weak self] in self?.settings.present() }
        observeSystem()
        shelf.start()
        if !prefs.bool(forKey: "welcomed") {
            prefs.set(true, forKey: "welcomed")
            settings.present()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        shelf.populate(menu)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.present()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        shelf.suspend()
        shelf.vault.afterPendingWrites { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        shelf.clipboard.clear()
        if let hotkey { UnregisterEventHotKey(hotkey) }
    }

    private func registerShortcut() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handler = InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data else { return OSStatus(eventNotHandledErr) }
            Unmanaged<App>.fromOpaque(data).takeUnretainedValue().shelf.toggle()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        guard handler == noErr else { return }
        let id = EventHotKeyID(signature: 0x4e534846, id: 1)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id,
                            GetApplicationEventTarget(), 0, &hotkey)
    }

    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(system(_:)), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(system(_:)),
                name: .init(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displays),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func system(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: away = true
        case NSWorkspace.sessionDidBecomeActiveNotification: away = false
        case .init("com.apple.screenIsLocked"): locked = true
        case .init("com.apple.screenIsUnlocked"): locked = false
        default:
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = app.bundleIdentifier, !shelf.suspended else { return }
            if Player(rawValue: id) != nil { shelf.media.refresh() }
            if id == Banners.identifier { shelf.banners.configure(active: true) }
            return
        }
        let inactive = sleeping || locked || away
        guard inactive != shelf.suspended else { return }
        if inactive { shelf.suspend() } else { shelf.resume() }
    }

    @objc private func displays() {
        let number = NSDeviceDescriptionKey("NSScreenNumber")
        let id = shelf.screen?.deviceDescription[number] as? NSNumber
        shelf.move(to: NSScreen.screens.first { $0.deviceDescription[number] as? NSNumber == id })
    }
}
