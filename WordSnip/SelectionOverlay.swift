import AppKit

enum SelectionMode {
    case rectangle
    case freehand
}

enum SelectionArea {
    case rectangle(CGRect)
    case freehand([CGPoint])

    var bounds: CGRect {
        switch self {
        case .rectangle(let rect): return rect
        case .freehand(let points):
            guard let first = points.first else { return .null }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for point in points.dropFirst() {
                if point.x < minX { minX = point.x }
                if point.x > maxX { maxX = point.x }
                if point.y < minY { minY = point.y }
                if point.y > maxY { maxY = point.y }
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }
}

@MainActor
final class SelectionOverlay {
    var onSelection: ((NSScreen, SelectionArea) -> Void)?
    var onCancel: (() -> Void)?
    private var windows: [NSWindow] = []
    private var finished = false
    private var didPushCursor = false
    private let mode: SelectionMode
    private let translate: Bool

    init(mode: SelectionMode, translate: Bool) {
        self.mode = mode
        self.translate = translate
    }

    func show() {
        close()
        finished = false
        NSApp.activate(ignoringOtherApps: true)
        let mouseLocation = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let window = SelectionWindow(contentRect: CGRect(origin: .zero, size: screen.frame.size),
                                         styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            window.setFrame(screen.frame, display: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = false
            window.acceptsMouseMovedEvents = true
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size),
                                     mode: mode, translate: translate)
            view.onSelection = { [weak self, weak window] area in
                guard let self, let window, !self.finished else { return }
                self.finished = true
                let screenArea: SelectionArea
                switch area {
                case .rectangle(let rect):
                    screenArea = .rectangle(window.convertToScreen(rect))
                case .freehand(let points):
                    screenArea = .freehand(points.map {
                        window.convertToScreen(CGRect(origin: $0, size: .zero)).origin
                    })
                }
                self.close()
                self.onSelection?(screen, screenArea)
            }
            view.onCancel = { [weak self] in
                guard let self, !self.finished else { return }
                self.finished = true
                self.close()
                self.onCancel?()
            }
            window.contentView = view
            window.makeFirstResponder(view)
            let mousePoint = view.convert(window.convertPoint(fromScreen: mouseLocation), from: nil)
            if view.bounds.contains(mousePoint) { view.pointerLocation = mousePoint }
            view.needsDisplay = true
            windows.append(window)
            window.orderFrontRegardless()
        }
        if let activeWindow = windows.first(where: { $0.frame.contains(mouseLocation) }) ?? windows.first {
            activeWindow.makeKeyAndOrderFront(nil)
            if let view = activeWindow.contentView { activeWindow.makeFirstResponder(view) }
        }
        if !windows.isEmpty, !didPushCursor {
            NSCursor.crosshair.push()
            NSCursor.crosshair.set()
            didPushCursor = true
        }
    }

    func close() {
        if !windows.isEmpty {
            windows.forEach { $0.orderOut(nil) }
            windows.removeAll()
        }
        if didPushCursor {
            NSCursor.pop()
            didPushCursor = false
        }
    }
}

private final class SelectionWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class SelectionView: NSView {
    var onSelection: ((SelectionArea) -> Void)?
    var onCancel: (() -> Void)?
    var pointerLocation: CGPoint? {
        didSet {
            if let oldValue { setNeedsDisplay(hintRect(near: oldValue).insetBy(dx: -2, dy: -2)) }
            if let pointerLocation { setNeedsDisplay(hintRect(near: pointerLocation).insetBy(dx: -2, dy: -2)) }
        }
    }
    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?
    private var freehandPoints: [CGPoint] = []
    private var lastSelectionDirtyRect: CGRect?
    private var pointerTrackingArea: NSTrackingArea?
    private let mode: SelectionMode
    private let hintText: NSAttributedString
    private let hintSize: CGSize

    init(frame: CGRect, mode: SelectionMode, translate: Bool) {
        self.mode = mode
        let instruction: String
        if translate {
            instruction = "Drag over text to translate"
        } else if mode == .freehand {
            instruction = "Draw around text or a QR code"
        } else {
            instruction = "Drag to select text or a QR code"
        }
        let hint = NSMutableAttributedString()
        if translate, let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.white])) {
            let icon = NSTextAttachment()
            icon.image = globe
            icon.bounds = CGRect(x: 0, y: -2, width: 13, height: 13)
            hint.append(NSAttributedString(attachment: icon))
        }
        let leadingSpace = hint.length > 0 ? "  " : ""
        hint.append(NSAttributedString(
            string: "\(leadingSpace)\(instruction)  ·  Esc to cancel",
            attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
        ))
        hintText = hint
        hintSize = hint.size()
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea { removeTrackingArea(pointerTrackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape: NSBezierPath?
        if mode == .freehand {
            guard let first = freehandPoints.first else { drawIdleHint(); return }
            let path = NSBezierPath()
            path.windingRule = .evenOdd
            path.move(to: first)
            freehandPoints.dropFirst().forEach { path.line(to: $0) }
            if freehandPoints.count > 2 { path.close() }
            shape = path
        } else if let selection = selectionRect, selection.width > 0, selection.height > 0 {
            shape = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
        } else {
            shape = nil
        }
        if let shape {
            NSColor.controlAccentColor.withAlphaComponent(0.10).setFill()
            shape.fill()
            NSColor.black.withAlphaComponent(0.55).setStroke()
            shape.lineWidth = 3
            shape.stroke()
            NSColor.white.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
        drawIdleHint()
    }

    private func drawIdleHint() {
        guard startPoint == nil, let pointerLocation else { return }
        drawHint(near: pointerLocation)
    }

    private func drawHint(near point: CGPoint) {
        let pillRect = hintRect(near: point)
        let pill = NSBezierPath(roundedRect: pillRect, xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.82).setFill()
        pill.fill()
        NSColor.white.withAlphaComponent(0.20).setStroke()
        pill.lineWidth = 1
        pill.stroke()
        hintText.draw(at: CGPoint(x: pillRect.minX + 10, y: pillRect.minY + (pillRect.height - hintSize.height) / 2))
    }

    private func hintRect(near point: CGPoint) -> CGRect {
        let width = hintSize.width + 20
        let height: CGFloat = 28
        let preferredX = point.x + 18 + width + 12 <= bounds.maxX ? point.x + 18 : point.x - width - 18
        let x = min(max(12, preferredX), max(12, bounds.maxX - width - 12))
        let preferredY = point.y >= height + 22 ? point.y - height - 14 : point.y + 18
        let y = min(max(12, preferredY), max(12, bounds.maxY - height - 12))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    override func mouseEntered(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        pointerLocation = convert(event.locationInWindow, from: nil)
    }

    override func mouseExited(with event: NSEvent) {
        pointerLocation = nil
    }

    override func mouseMoved(with event: NSEvent) {
        pointerLocation = convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        let point = clampedToBounds(convert(event.locationInWindow, from: nil))
        if let pointerLocation {
            setNeedsDisplay(hintRect(near: pointerLocation).insetBy(dx: -3, dy: -3))
        }
        startPoint = point
        currentPoint = point
        freehandPoints = mode == .freehand ? [point] : []
        lastSelectionDirtyRect = CGRect(origin: point, size: .zero).insetBy(dx: -4, dy: -4)
        if let dirty = lastSelectionDirtyRect { setNeedsDisplay(dirty) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard startPoint != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        currentPoint = point
        if mode == .freehand {
            let clamped = clampedToBounds(point)
            if let last = freehandPoints.last, hypot(clamped.x - last.x, clamped.y - last.y) >= 2 {
                freehandPoints.append(clamped)
            }
        }
        invalidateSelectionRect()
    }

    override func mouseUp(with event: NSEvent) {
        guard startPoint != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        currentPoint = point
        if mode == .freehand {
            let clamped = clampedToBounds(point)
            if let last = freehandPoints.last, last != clamped {
                freehandPoints.append(clamped)
            }
            let area = SelectionArea.freehand(freehandPoints)
            guard freehandPoints.count >= 3, area.bounds.width >= 4, area.bounds.height >= 4 else {
                resetSelection(pointerAt: point)
                return
            }
            onSelection?(area)
            return
        }
        guard let rect = selectionRect, rect.width >= 4, rect.height >= 4 else {
            resetSelection(pointerAt: point)
            return
        }
        onSelection?(.rectangle(rect))
    }

    private func clampedToBounds(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(bounds.minX, point.x), bounds.maxX),
                y: min(max(bounds.minY, point.y), bounds.maxY))
    }

    private func invalidateSelectionRect() {
        let currentRect: CGRect?
        if mode == .freehand {
            let areaBounds = SelectionArea.freehand(freehandPoints).bounds
            currentRect = areaBounds.isNull ? nil : areaBounds.insetBy(dx: -4, dy: -4)
        } else {
            currentRect = selectionRect?.insetBy(dx: -4, dy: -4)
        }
        let dirty: CGRect?
        switch (lastSelectionDirtyRect, currentRect) {
        case let (prev?, curr?): dirty = prev.union(curr)
        case let (prev?, nil): dirty = prev
        case let (nil, curr?): dirty = curr
        case (nil, nil): dirty = nil
        }
        lastSelectionDirtyRect = currentRect
        if let dirty { setNeedsDisplay(dirty) }
    }

    private func resetSelection(pointerAt point: CGPoint? = nil) {
        let oldDirty = lastSelectionDirtyRect
        startPoint = nil
        currentPoint = nil
        freehandPoints = []
        lastSelectionDirtyRect = nil
        if let oldDirty { setNeedsDisplay(oldDirty) }
        if let point {
            pointerLocation = bounds.contains(point) ? point : nil
        } else if let pointerLocation {
            setNeedsDisplay(hintRect(near: pointerLocation).insetBy(dx: -3, dy: -3))
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
        }
        else { super.keyDown(with: event) }
    }

    private var selectionRect: CGRect? {
        guard let startPoint, let currentPoint else { return nil }
        return CGRect(x: min(startPoint.x, currentPoint.x),
                      y: min(startPoint.y, currentPoint.y),
                      width: abs(startPoint.x - currentPoint.x),
                      height: abs(startPoint.y - currentPoint.y)).intersection(bounds)
    }
}
