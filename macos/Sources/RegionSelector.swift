import AppKit

/// Full-screen crosshair selector over every display (fullscreen apps included). Drag a rectangle; Esc cancels.
final class RegionSelector {
    private var windows: [SelectorWindow] = []
    private var completion: ((NSScreen, CGRect)?) -> Void = { _ in }
    private var finished = false

    func begin(_ completion: @escaping ((NSScreen, CGRect)?) -> Void) {
        self.completion = completion
        NSApp.activate(ignoringOtherApps: true)  // so the crosshair cursor and Esc work
        for screen in NSScreen.screens {
            let w = SelectorWindow(screen: screen, owner: self)
            windows.append(w)
            w.orderFrontRegardless()
        }
        let under = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        (windows.first { $0.screen0 == under } ?? windows.first)?.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
    }

    /// For screenshots: show a finished-looking selection on the screen under the mouse.
    func uitestSelect(_ r: NSRect) { windows.first?.view.uitestSelect(r) }

    fileprivate func dragStarted(on w: SelectorWindow) {
        for other in windows where other !== w { other.view.clear() }
    }

    fileprivate func finish(_ result: (NSScreen, CGRect)?) {
        if finished { return }
        finished = true
        NSCursor.pop()
        for w in windows { w.orderOut(nil) }
        windows.removeAll()
        // let the window server drop the dimming before anything captures
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.completion(result) }
    }
}

private final class SelectorWindow: NSWindow {
    let screen0: NSScreen
    let view: SelectorView
    init(screen: NSScreen, owner: RegionSelector) {
        screen0 = screen
        view = SelectorView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        view.owner = owner
        view.window0 = self
        contentView = view
        setFrame(screen.frame, display: true)
    }
    override var canBecomeKey: Bool { true }
}

private final class SelectorView: NSView {
    weak var owner: RegionSelector?
    weak var window0: SelectorWindow?
    private var start: NSPoint?
    private var current: NSPoint?

    var selection: NSRect? {
        guard let s = start, let c = current else { return nil }
        return NSRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(s.x - c.x), height: abs(s.y - c.y))
    }

    func clear() { start = nil; current = nil; needsDisplay = true }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.36).setFill()
        bounds.fill()
        guard let r = selection?.integral, r.width > 0, r.height > 0 else {
            drawHint()
            return
        }
        NSColor.clear.setFill()
        r.fill(using: .copy)
        // a soft dark halo outside, then a crisp accent edge on the pixel grid (the overlay's one accent)
        let accent = Theme.accent
        NSGraphicsContext.saveGraphicsState()
        let halo = NSShadow()
        halo.shadowColor = NSColor.black.withAlphaComponent(0.45)
        halo.shadowBlurRadius = 3
        halo.set()
        accent.setStroke()
        let edge = NSBezierPath(rect: r.insetBy(dx: -0.75, dy: -0.75))
        edge.lineWidth = 1.5
        edge.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // handles on the corners and edge midpoints
        if r.width >= 24 && r.height >= 24 {
            let pts = [NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.midX, y: r.minY), NSPoint(x: r.maxX, y: r.minY),
                       NSPoint(x: r.minX, y: r.midY), NSPoint(x: r.maxX, y: r.midY),
                       NSPoint(x: r.minX, y: r.maxY), NSPoint(x: r.midX, y: r.maxY), NSPoint(x: r.maxX, y: r.maxY)]
            for p in pts {
                let h = NSBezierPath(ovalIn: NSRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                NSGraphicsContext.saveGraphicsState()
                let sh = NSShadow()
                sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
                sh.shadowBlurRadius = 2
                sh.shadowOffset = NSSize(width: 0, height: -0.5)
                sh.set()
                accent.setFill()
                h.fill()
                NSGraphicsContext.restoreGraphicsState()
                NSColor.white.setStroke()
                h.lineWidth = 1.25
                h.stroke()
            }
        }

        // size readout: a dark capsule centered under the selection (inside it when there's no room below)
        let text = NSAttributedString(string: "\(Int(r.width)) × \(Int(r.height))", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold), .foregroundColor: NSColor.white])
        let ts = text.size()
        var pill = NSRect(x: r.midX - (ts.width + 18) / 2, y: r.minY - 12 - 22, width: ts.width + 18, height: 22)
        if pill.minY < bounds.minY + 6 { pill.origin.y = r.minY + 10 }
        pill.origin.x = min(max(pill.minX, bounds.minX + 6), bounds.maxX - pill.width - 6)
        capsule(pill, alpha: 0.82)
        text.draw(at: NSPoint(x: pill.midX - ts.width / 2, y: pill.midY - ts.height / 2))
    }

    private func capsule(_ r: NSRect, alpha: CGFloat) {
        let p = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(0.25)
        sh.shadowBlurRadius = 8
        sh.shadowOffset = NSSize(width: 0, height: -2)
        sh.set()
        NSColor(white: 0.08, alpha: alpha).setFill()
        p.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.25, dy: 0.25), xRadius: r.height / 2, yRadius: r.height / 2)
        rim.lineWidth = 0.5
        rim.stroke()
    }

    /// "Drag to capture a region  esc" pill near the top of each screen.
    private func drawHint() {
        let main = NSAttributedString(string: "Drag to capture a region", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white])
        let key = NSAttributedString(string: "esc", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white.withAlphaComponent(0.85)])
        let ms = main.size(), ks = key.size()
        let keyW = ks.width + 12
        let w = 16 + ms.width + 10 + keyW + 8
        let pill = NSRect(x: bounds.midX - w / 2, y: bounds.maxY - 96, width: w, height: 32)
        capsule(pill, alpha: 0.88)
        main.draw(at: NSPoint(x: pill.minX + 16, y: pill.midY - ms.height / 2))
        let kr = NSRect(x: pill.maxX - 8 - keyW, y: pill.midY - 9, width: keyW, height: 18)
        NSColor.white.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: kr, xRadius: 5, yRadius: 5).fill()
        key.draw(at: NSPoint(x: kr.midX - ks.width / 2, y: kr.midY - ks.height / 2))
    }

    func uitestSelect(_ r: NSRect) {
        start = r.origin
        current = NSPoint(x: r.maxX, y: r.maxY)
        needsDisplay = true
    }

    override func mouseDown(with e: NSEvent) {
        if let w = window0 { owner?.dragStarted(on: w) }
        start = convert(e.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with e: NSEvent) {
        current = convert(e.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        current = convert(e.locationInWindow, from: nil)
        guard let r = selection, r.width >= 6, r.height >= 6, let s = window0?.screen0 else {
            clear()  // a click without a drag: keep selecting
            return
        }
        owner?.finish((s, r))
    }

    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53 { owner?.finish(nil) } else { super.keyDown(with: e) }
    }

    override func rightMouseDown(with event: NSEvent) { owner?.finish(nil) }
}
