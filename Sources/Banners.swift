import AppKit
import ApplicationServices

final class Banners {
    private var observer: AXObserver?
    private var target: AXUIElement?
    private var pending: DispatchWorkItem?
    private var baseline: Set<String> = []
    private(set) var messages: [String] = []
    private(set) var status = "Mirroring off"
    var changed: (() -> Void)?
    var enabled: Bool { prefs.bool(forKey: "banners") }
    static let identifier = "com.apple.notificationcenterui"

    func clear() { messages = [] }

    func configure(active: Bool) {
        pending?.cancel()
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        target = nil
        baseline = []
        status = "Mirroring off"
        guard active, enabled else { return }
        status = "Allow Accessibility, then reconnect"
        guard AXIsProcessTrusted() else { return }
        status = "Waiting for Notification Center"
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.identifier).first
        else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.15)
        var handle: AXObserver?
        let result = AXObserverCreate(app.processIdentifier, { _, _, _, context in
            guard let context else { return }
            Unmanaged<Banners>.fromOpaque(context).takeUnretainedValue().schedule()
        }, &handle)
        status = "Banner events unavailable on this Mac"
        guard result == .success, let handle else { return }
        let events = [kAXWindowCreatedNotification, kAXCreatedNotification,
                      kAXLayoutChangedNotification, kAXUIElementDestroyedNotification]
        let context = Unmanaged.passUnretained(self).toOpaque()
        let registered = events.filter {
            AXObserverAddNotification(handle, element, $0 as CFString, context) == .success
        }
        guard !registered.isEmpty else { return }
        target = element
        observer = handle
        baseline = Set(visible())
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(handle), .commonModes)
        status = "Listening for accessible banners"
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.observer != nil else { return }
            let visible = self.visible()
            let added = visible.filter { !self.baseline.contains($0) }
            self.baseline = Set(visible)
            guard !added.isEmpty else { return }
            self.messages = Array((added + self.messages).prefix(20))
            self.changed?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, key as CFString, &value)
        return value
    }

    // Read only the visible static text of small, banner-sized Notification Center windows.
    private func visible() -> [String] {
        guard let target, let windows = attribute(target, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return windows.prefix(6).compactMap { window in
            var size = CGSize.zero
            guard let value = attribute(window, kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
                  AXValueGetValue(value as! AXValue, .cgSize, &size),
                  (200...560).contains(size.width), (42...250).contains(size.height) else { return nil }
            var nodes = [window]
            var parts: [String] = []
            var budget = 60
            while let node = nodes.popLast(), budget > 0 {
                budget -= 1
                if attribute(node, kAXRoleAttribute) as? String == kAXStaticTextRole,
                   let text = attribute(node, kAXValueAttribute) as? String, !text.isEmpty {
                    parts.append(String(text.prefix(300)))
                } else if let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] {
                    nodes.append(contentsOf: children.prefix(budget).reversed())
                }
            }
            return parts.isEmpty ? nil : parts.prefix(5).joined(separator: "  ·  ")
        }
    }
}
