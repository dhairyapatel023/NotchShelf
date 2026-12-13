import AppKit

let white = NSColor.white
let muted = NSColor(srgbRed: 0.71, green: 0.71, blue: 0.75, alpha: 1)
let peach = NSColor(srgbRed: 1, green: 0.69, blue: 0.56, alpha: 1)
let blue = NSColor(srgbRed: 0.32, green: 0.69, blue: 1, alpha: 1)
let pill = NSColor(white: 0.145, alpha: 1)
let edge = NSColor(white: 0.23, alpha: 1)
typealias Box = NSRect

func rounded(_ rect: Box, _ radius: CGFloat, _ color: NSColor, border: NSColor? = nil, width: CGFloat = 0.6) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    color.setFill()
    path.fill()
    if let border {
        border.setStroke()
        path.lineWidth = width
        path.stroke()
    }
}

func label(_ string: String, _ rect: Box, _ size: CGFloat = 14, _ weight: NSFont.Weight = .regular,
           _ color: NSColor = white, _ align: NSTextAlignment = .left) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    style.alignment = align
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let height = ceil(font.ascender - font.descender + font.leading)
    let line = Box(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height + 1)
    (String(string.prefix(180)).replacingOccurrences(of: "\n", with: " ") as NSString).draw(
        in: line, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
}

func symbol(_ name: String, _ rect: Box, _ size: CGFloat = 13, _ color: NSColor = white,
            _ weight: NSFont.Weight = .regular) {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        .applying(.init(paletteColors: [color]))
    guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(config) else { return }
    let bounds = Box(x: rect.midX - icon.size.width / 2, y: rect.midY - icon.size.height / 2,
                     width: icon.size.width, height: icon.size.height)
    icon.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

func photo(_ image: NSImage?, in rect: Box, radius: CGFloat, fallback: String = "photo") {
    guard let image, image.size.width > 0, image.size.height > 0 else {
        rounded(rect, radius, pill)
        symbol(fallback, rect, min(22, rect.height * 0.51), muted)
        return
    }
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
    let ratio = max(rect.width / image.size.width, rect.height / image.size.height)
    let w = image.size.width * ratio
    let h = image.size.height * ratio
    image.draw(in: Box(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h),
               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

final class ShelfPanel: NSPanel {
    let board = Board()

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        board.registerForDraggedTypes([.fileURL])
        self.contentView = board
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        // isFloatingPanel would reset the level to .floating, behind the menu bar.
        self.level = .statusBar + 1
        self.acceptsMouseMovedEvents = true
        self.isMovable = false
        self.isReleasedWhenClosed = false
        self.isRestorable = false
        self.animationBehavior = .none
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.appearance = NSAppearance(named: .darkAqua)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let editor = firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "x": editor.cut(nil)
            case "v": editor.pasteAsPlainText(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override func cancelOperation(_ sender: Any?) { (contentView as? Board)?.owner?.close() }
}

class FlipView: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Tile: NSButton, NSDraggingSource {
    override var isFlipped: Bool { true }
    var render: ((Tile) -> Void)?
    var perform: (() -> Void)?
    var files: [URL] = []
    var context: (() -> NSMenu)?
    var hovered = false
    var dragState: ((Bool) -> Void)?
    private var origin: NSPoint?

    init(_ rect: Box, _ hint: String) {
        super.init(frame: rect)
        isBordered = false
        title = ""
        toolTip = hint
        setAccessibilityLabel(hint)
        target = self
        action = #selector(invoke)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                       owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { perform?() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        if hovered { rounded(bounds.insetBy(dx: 0.5, dy: 0.5), min(10, bounds.height / 2), white.withAlphaComponent(0.10)) }
        render?(self)
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    override func menu(for event: NSEvent) -> NSMenu? { context?() }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let menu = context?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else { origin = event.locationInWindow }
    }
    override func mouseUp(with event: NSEvent) {
        if origin != nil, bounds.contains(convert(event.locationInWindow, from: nil)) { perform?() }
        origin = nil
    }
    override func mouseDragged(with event: NSEvent) {
        guard !files.isEmpty, let start = origin,
              hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        origin = nil
        let point = convert(event.locationInWindow, from: nil)
        let items = files.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = image ?? NSWorkspace.shared.icon(forFile: url.path)
            item.setDraggingFrame(Box(x: point.x - 20 + CGFloat(index % 4) * 3, y: point.y - 20,
                                      width: 40, height: 40), contents: icon)
            return item
        }
        dragState?(true)
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .stack
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragState?(false)
    }
}

final class Board: FlipView {
    weak var owner: Shelf?
    var layerDraw: (() -> Void)?
    var radius: CGFloat = 20
    var dropMode: Bool?
    private var tracking: NSTrackingArea?
    private var internalDrag = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath()
        let w = bounds.width, h = bounds.height
        path.move(to: .zero)
        path.line(to: NSPoint(x: w, y: 0))
        path.curve(to: NSPoint(x: w - 8, y: 8), controlPoint1: NSPoint(x: w - 5, y: 0),
                   controlPoint2: NSPoint(x: w - 8, y: 3))
        path.line(to: NSPoint(x: w - 8, y: h - radius))
        path.curve(to: NSPoint(x: w - 8 - radius, y: h),
                   controlPoint1: NSPoint(x: w - 8, y: h - radius * 0.4),
                   controlPoint2: NSPoint(x: w - 8 - radius * 0.4, y: h))
        path.line(to: NSPoint(x: 8 + radius, y: h))
        path.curve(to: NSPoint(x: 8, y: h - radius),
                   controlPoint1: NSPoint(x: 8 + radius * 0.4, y: h),
                   controlPoint2: NSPoint(x: 8, y: h - radius * 0.4))
        path.line(to: NSPoint(x: 8, y: 8))
        path.curve(to: .zero, controlPoint1: NSPoint(x: 8, y: 3), controlPoint2: NSPoint(x: 5, y: 0))
        path.close()
        NSColor.black.setFill()
        path.fill()
        layerDraw?()
    }
    override func mouseDown(with event: NSEvent) { owner?.backgroundClick() }
    override func mouseEntered(with event: NSEvent) { owner?.entered() }
    override func mouseExited(with event: NSEvent) {
        if owner?.mode != .tray { owner?.exited() }
    }
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        owner?.populate(menu)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        internalDrag = sender.draggingSource is Tile
        guard sender.draggingPasteboard.types?.contains(.fileURL) == true else { return [] }
        if !internalDrag { owner?.show(.tray) }
        return draggingUpdated(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let owner, owner.mode == .tray else { return [] }
        let location = convert(sender.draggingLocation, from: nil)
        let mode = owner.dropTarget(location)
        if dropMode != mode {
            dropMode = mode
            subviews.forEach { $0.needsDisplay = true }
        }
        return mode == nil ? [] : .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropMode = nil
        subviews.forEach { $0.needsDisplay = true }
        if !internalDrag { owner?.exited() }
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let copy = dropMode, let owner else { return false }
        let urls = Clipboard.files(sender.draggingPasteboard)
        dropMode = nil
        guard !urls.isEmpty else { return false }
        owner.store(urls, copy: copy)
        return true
    }
}

final class MenuAction: NSMenuItem {
    let work: () -> Void
    init(_ name: String, _ work: @escaping () -> Void) {
        self.work = work
        super.init(title: name, action: #selector(invoke), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func invoke() { work() }
}
