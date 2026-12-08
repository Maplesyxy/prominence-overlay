import AppKit
import QuartzCore

/// Visual tokens shared by the icon, the chat panel and the region selector: one glass shape (vibrancy, hairline,
/// lit rim, shadow), one corner language (the icon's circle; the panel is the same circle stretched into a capsule)
/// and one accent sampled from the avatar. Colors are dynamic (light/dark); anything that lands in a CALayer goes
/// through `cg(_:in:)` so it resolves against the view's appearance.
enum Theme {
    /// Diameter of the icon's glass circle, which is also the input row's height: the collapsed panel is that circle
    /// stretched sideways.
    static let orb: CGFloat = 48
    static let panelRadius: CGFloat = orb / 2
    static let bubbleRadius: CGFloat = 14   // concentric with the panel edge at 10pt of padding
    static let chipRadius: CGFloat = 13     // chips are circles inside the capsule, same as send
    static let material: NSVisualEffectView.Material = .menu

    static func dynamic(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
    static func white(_ a: CGFloat) -> NSColor { NSColor.white.withAlphaComponent(a) }
    static func black(_ a: CGFloat) -> NSColor { NSColor.black.withAlphaComponent(a) }

    // MARK: accent (sampled from the avatar, see `Accent`)

    /// The one accent: ring, working glow, status dot, send, chips, user bubbles, caret, selection rectangle.
    static let accent = NSColor(name: nil) { a in Accent.tone(dark: isDark(a)) }
    /// Ink on top of an accent fill (whichever of near-black/white reads better on it).
    static let onAccent = NSColor(name: nil) { a in Accent.ink(on: Accent.tone(dark: isDark(a))) }
    /// Accent for text and glyphs on the glass (a touch deeper in light mode so it holds contrast).
    static let accentText = NSColor(name: nil) { a in Accent.tone(dark: isDark(a), text: true) }
    static let accentSoft = NSColor(name: nil) { a in Accent.tone(dark: isDark(a)).withAlphaComponent(isDark(a) ? 0.22 : 0.20) }
    static let accentSofter = NSColor(name: nil) { a in Accent.tone(dark: isDark(a)).withAlphaComponent(isDark(a) ? 0.32 : 0.30) }

    // MARK: glass

    /// The glass edge. Light: a faint dark hairline just outside the shape (contrast on pale backgrounds) and a
    /// low-alpha white highlight right on the edge, brighter at the top, so the rim reads as lit glass rather than a
    /// drawn line. Dark: a white hairline on the edge and a dimmer inner rim.
    static let hairline = dynamic(black(0.08), white(0.14))
    static let rimTop = dynamic(white(0.62), white(0.20))
    static let rimMid = dynamic(white(0.16), white(0.04))
    static let rimBottom = dynamic(white(0.30), white(0.08))
    /// Approximates the glass fill, for borders that have to "cut" into it (the status dot).
    static let glassSolid = dynamic(NSColor(white: 0.96, alpha: 1), NSColor(white: 0.17, alpha: 1))
    static let separator = dynamic(black(0.07), white(0.08))
    static let botBubble = dynamic(black(0.055), white(0.085))
    static let codeFill = dynamic(black(0.065), white(0.11))
    static let text = NSColor.labelColor
    static let secondary = NSColor.secondaryLabelColor
    static let placeholder = dynamic(black(0.32), white(0.32))
    static let userBubble = accent
    /// Send with nothing to send: a faint accent disc, so the accent reads in the panel even when it's empty.
    static let sendIdle = NSColor(name: nil) { a in Accent.tone(dark: isDark(a)).withAlphaComponent(isDark(a) ? 0.16 : 0.18) }
    static let sendIdleGlyph = NSColor(name: nil) { a in Accent.tone(dark: isDark(a), text: true).withAlphaComponent(0.75) }

    /// The shared drop shadow: a soft key shadow plus a tight contact shadow. `lift` 0 is at rest; the icon raises
    /// it on hover/drag.
    struct Shadow {
        var radius: CGFloat, offset: CGFloat, opacity: Float
        static func key(dark: Bool, lift: CGFloat = 0) -> Shadow {
            Shadow(radius: 12 + 6 * lift, offset: -(4 + 3 * lift), opacity: (dark ? 0.42 : 0.16) + Float(lift) * 0.06)
        }
        static func contact(dark: Bool) -> Shadow { Shadow(radius: 1.5, offset: -0.5, opacity: dark ? 0.40 : 0.09) }
    }
    /// Transparent room around a glass shape so its shadow fades out completely inside the window instead of being
    /// clipped at the window edge. A Core Animation shadow reaches about 2 × radius past the shape, plus its offset on
    /// the low side: the deepest one is the icon mid-drag (2 × 15.6 + 5.8, scaled 1.035, ≈ 38pt). The padding never
    /// takes clicks (see `FloatingPanel.hitShape`).
    static let shadowMargin: CGFloat = 44

    static func isDark(_ v: NSView) -> Bool { isDark(v.effectiveAppearance) }
    static func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    static func cg(_ c: NSColor, in v: NSView) -> CGColor {
        var out = c.cgColor
        v.effectiveAppearance.performAsCurrentDrawingAppearance { out = c.cgColor }
        return out
    }

    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .medium) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }

    /// Text attributes for bubble copy: SF Pro with a little air between lines.
    static func paragraph(_ size: CGFloat) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = size * 0.22
        p.lineBreakMode = .byWordWrapping
        return p
    }
}

/// The accent color, sampled from the avatar: the most prominent saturated hue (for prominence-chan, the gold of
/// her hair clips and tie pin), then toned per appearance. Views that bake colors into layers listen for
/// `.accentChanged`.
enum Accent {
    /// Hue/saturation of the sampled color; the fallback is the avatar's gold.
    private(set) static var hue: CGFloat = 0.106
    private(set) static var sat: CGFloat = 0.58

    static func update(from img: NSImage) {
        guard let (h, s) = sample(img) else { return }
        if abs(h - hue) < 0.002 && abs(s - sat) < 0.01 { return }
        hue = h; sat = s
        NotificationCenter.default.post(name: .accentChanged, object: nil)
    }

    static func tone(dark: Bool, text: Bool = false) -> NSColor {
        let s = min(max(sat, 0.5), 0.72)
        if dark { return NSColor(hue: hue, saturation: s * 0.9, brightness: 0.87, alpha: 1) }
        return NSColor(hue: hue, saturation: min(s * 1.12, 0.8), brightness: text ? 0.55 : 0.79, alpha: 1)
    }

    static func ink(on c: NSColor) -> NSColor {
        let l = luminance(c)
        let dark = NSColor(white: 0.08, alpha: 1)
        // contrast against near-black ink vs white
        return (l + 0.05) / (0.0074 + 0.05) >= 1.05 / (l + 0.05) ? dark : .white
    }

    static func luminance(_ c: NSColor) -> CGFloat {
        guard let s = c.usingColorSpace(.sRGB) else { return 0.5 }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
    }

    /// Hue histogram over the saturated, reasonably bright pixels, weighted by saturation × brightness; returns the
    /// winning bin's mean hue and saturation.
    static func sample(_ img: NSImage) -> (CGFloat, CGFloat)? {
        let n = 64
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: n * n * 4)
        let bins = 36
        var weight = [CGFloat](repeating: 0, count: bins)
        var hx = [CGFloat](repeating: 0, count: bins), hy = [CGFloat](repeating: 0, count: bins)
        var sw = [CGFloat](repeating: 0, count: bins)
        for i in 0..<(n * n) {
            let a = CGFloat(px[i * 4 + 3]) / 255
            if a < 0.5 { continue }
            let r = CGFloat(px[i * 4]) / 255 / a, g = CGFloat(px[i * 4 + 1]) / 255 / a, b = CGFloat(px[i * 4 + 2]) / 255 / a
            let mx = max(r, g, b), mn = min(r, g, b)
            let v = mx, s = mx > 0 ? (mx - mn) / mx : 0
            if s < 0.28 || v < 0.35 { continue }
            var h: CGFloat
            let d = mx - mn
            if mx == r { h = (g - b) / d } else if mx == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
            h /= 6; if h < 0 { h += 1 }
            let w = s * v * v
            let bin = min(bins - 1, Int(h * CGFloat(bins)))
            weight[bin] += w
            hx[bin] += cos(h * 2 * .pi) * w; hy[bin] += sin(h * 2 * .pi) * w
            sw[bin] += s * w
        }
        // smooth across neighbours so a hue split over two bins still wins
        var best = -1, bestW: CGFloat = 0
        for i in 0..<bins {
            let w = weight[i] + 0.5 * (weight[(i + bins - 1) % bins] + weight[(i + 1) % bins])
            if w > bestW { bestW = w; best = i }
        }
        guard best >= 0, weight[best] > 0.5 else { return nil }
        var h = atan2(hy[best], hx[best]) / (2 * .pi)
        if h < 0 { h += 1 }
        return (h, sw[best] / weight[best])
    }
}

extension Notification.Name {
    static let accentChanged = Notification.Name("ProminenceAccentChanged")
}

/// Springs used everywhere so motion feels like one system.
enum Motion {
    static func spring(_ key: String, from: Any?, to: Any?, stiffness: CGFloat = 300, damping: CGFloat = 24,
                       mass: CGFloat = 1) -> CASpringAnimation {
        let a = CASpringAnimation(keyPath: key)
        a.fromValue = from
        a.toValue = to
        a.stiffness = stiffness
        a.damping = damping
        a.mass = mass
        a.duration = a.settlingDuration
        a.fillMode = .both
        a.isRemovedOnCompletion = true
        return a
    }

    /// A scale about `p` (in the layer's bounds) for layers whose anchorPoint AppKit put at a corner.
    static func scale(_ s: CGFloat, about p: CGPoint, in l: CALayer) -> CATransform3D {
        let ref = CGPoint(x: l.anchorPoint.x * l.bounds.width, y: l.anchorPoint.y * l.bounds.height)
        let dx = p.x - ref.x, dy = p.y - ref.y
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0),
                                                       CATransform3DMakeScale(s, s, 1)),
                                   CATransform3DMakeTranslation(dx, dy, 0))
    }

    /// The short, settle-free curve for small state changes (icon hover/press): a soft ease-out, no overshoot.
    static let ease = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1)

    /// Animate `layer.keyPath` from its current presentation value to `to` along `ease`, and set the model value.
    static func easeTo(_ layer: CALayer, _ key: String, _ to: Any, duration: CFTimeInterval = 0.16) {
        let from = layer.presentation()?.value(forKeyPath: key) ?? layer.value(forKeyPath: key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(to, forKeyPath: key)
        CATransaction.commit()
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.timingFunction = ease
        a.fillMode = .both
        layer.add(a, forKey: key)
    }

    /// Animate `layer.keyPath` from its current presentation value to `to` with a spring, and set the model value.
    static func springTo(_ layer: CALayer, _ key: String, _ to: Any, stiffness: CGFloat = 300, damping: CGFloat = 24) {
        let from = layer.presentation()?.value(forKeyPath: key) ?? layer.value(forKeyPath: key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(to, forKeyPath: key)
        CATransaction.commit()
        layer.add(spring(key, from: from, to: to, stiffness: stiffness, damping: damping), forKey: key)
    }
}

/// The one glass shape every floating piece is made of: behind-window vibrancy clipped to a rounded rect, a hairline
/// edge, a lit inner rim (brighter at the top) and the shared two-part shadow. The view itself can be bigger than the
/// shape (the window leaves room for the shadow and, for the chat panel, for the morph out of the icon), so the
/// shape is set explicitly and can be animated with `setShape`. `content` keeps its own frame (`contentFrame`), so
/// an animating shape reveals it rather than reflowing it.
final class GlassView: NSView {
    let effect = NSVisualEffectView()
    let content = NSView()
    private let keyShadow = CALayer()
    private let contactShadow = CALayer()
    private let shadowMask = CAShapeLayer()   // cuts the shape out so the shadow never darkens the glass itself
    private let edge = CALayer()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private(set) var shape: CGRect = .zero
    private(set) var radius: CGFloat
    /// 0 at rest; the icon raises it on hover and drag.
    private(set) var lift: CGFloat = 0
    /// Light mode puts the hairline just outside the glass and the highlight right on its edge; dark mode keeps the
    /// hairline on the edge with the rim inside it.
    private var edgeOutside = false
    var contentFrame: CGRect = .zero { didSet { placeContent() } }

    init(radius: CGFloat = Theme.panelRadius, material: NSVisualEffectView.Material = Theme.material) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        for l in [keyShadow, contactShadow] {
            l.shadowColor = NSColor.black.cgColor
            l.zPosition = -10
            layer?.addSublayer(l)
        }
        shadowMask.fillRule = .evenOdd
        effect.material = ProcessInfo.processInfo.environment["OV_MATERIAL"].flatMap { Int($0) }
            .flatMap(NSVisualEffectView.Material.init(rawValue:)) ?? material
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerCurve = .circular
        effect.layer?.masksToBounds = true
        addSubview(effect)
        effect.addSubview(content)
        edge.cornerCurve = .circular
        edge.zPosition = 100
        layer?.addSublayer(edge)
        rimMask.fillColor = nil
        rimMask.strokeColor = NSColor.black.cgColor
        rimMask.lineWidth = 1
        rim.mask = rimMask
        rim.locations = [0, 0.5, 1]
        rim.startPoint = CGPoint(x: 0.5, y: 1)
        rim.endPoint = CGPoint(x: 0.5, y: 0)
        rim.zPosition = 99
        layer?.addSublayer(rim)
        updateColors()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Move/resize the glass shape (in this view's coordinates). Cheap enough to call every frame.
    func setShape(_ r: CGRect, radius rad: CGFloat? = nil) {
        if let rad { radius = rad }
        shape = r
        let rr = min(radius, r.width / 2, r.height / 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effect.frame = r
        effect.layer?.cornerRadius = rr
        placeContent()
        let hw = edge.borderWidth, out = edgeOutside ? hw : 0
        edge.frame = r.insetBy(dx: -out, dy: -out)
        edge.cornerRadius = rr + out
        rim.frame = r
        let inset: CGFloat = edgeOutside ? 0.5 : 1   // the rim stroke is 1pt wide, centered on this inset
        let local = CGRect(origin: .zero, size: r.size).insetBy(dx: inset, dy: inset)
        let ri = max(0, rr - inset)
        rimMask.path = CGPath(roundedRect: local, cornerWidth: min(ri, local.width / 2), cornerHeight: min(ri, local.height / 2),
                              transform: nil)
        let path = CGPath(roundedRect: r, cornerWidth: rr, cornerHeight: rr, transform: nil)
        for l in [keyShadow, contactShadow] {
            l.frame = bounds
            l.shadowPath = path
        }
        let cut = CGMutablePath()
        cut.addRect(bounds.insetBy(dx: -80, dy: -80))
        cut.addPath(path)
        shadowMask.path = cut
        if keyShadow.mask == nil {
            keyShadow.mask = shadowMask
            let m2 = CAShapeLayer(); m2.fillRule = .evenOdd
            contactShadow.mask = m2
        }
        (contactShadow.mask as? CAShapeLayer)?.path = cut
        CATransaction.commit()
    }

    private func placeContent() {
        let cf = contentFrame == .zero ? CGRect(origin: shape.origin, size: shape.size) : contentFrame
        content.frame = CGRect(x: cf.minX - shape.minX, y: cf.minY - shape.minY, width: cf.width, height: cf.height)
    }

    /// Raise/lower the shadow (icon hover/press/drag), easing from where it is now.
    func setLift(_ v: CGFloat, animated: Bool, duration: CFTimeInterval = 0.16) {
        lift = v
        let s = Theme.Shadow.key(dark: Theme.isDark(self), lift: v)
        if animated {
            Motion.easeTo(keyShadow, "shadowRadius", s.radius, duration: duration)
            Motion.easeTo(keyShadow, "shadowOffset", NSValue(size: CGSize(width: 0, height: s.offset)), duration: duration)
            Motion.easeTo(keyShadow, "shadowOpacity", s.opacity, duration: duration)
        } else {
            applyShadow()
        }
    }

    /// Whether `p` (superview coordinates) is on the glass shape, rounded corners included.
    func contains(_ p: NSPoint) -> Bool {
        let q = convert(p, from: superview)
        guard shape.contains(q) else { return false }
        let rr = min(radius, shape.width / 2, shape.height / 2)
        return CGPath(roundedRect: shape, cornerWidth: rr, cornerHeight: rr, transform: nil).contains(q)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        contains(point) ? super.hitTest(point) : nil
    }

    override func layout() {
        super.layout()
        if shape == .zero || shape.size == .zero { setShape(bounds) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateColors()
    }

    private func applyShadow() {
        let dark = Theme.isDark(self)
        let k = Theme.Shadow.key(dark: dark, lift: lift), c = Theme.Shadow.contact(dark: dark)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        keyShadow.shadowRadius = k.radius
        keyShadow.shadowOffset = CGSize(width: 0, height: k.offset)
        keyShadow.shadowOpacity = k.opacity
        contactShadow.shadowRadius = c.radius
        contactShadow.shadowOffset = CGSize(width: 0, height: c.offset)
        contactShadow.shadowOpacity = c.opacity
        CATransaction.commit()
    }

    private func updateColors() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.borderColor = Theme.cg(Theme.hairline, in: self)
        edge.borderWidth = (window?.backingScaleFactor ?? 2) > 1 ? 0.5 : 1
        rim.colors = [Theme.cg(Theme.rimTop, in: self), Theme.cg(Theme.rimMid, in: self), Theme.cg(Theme.rimBottom, in: self)]
        CATransaction.commit()
        let outside = !Theme.isDark(self)
        if outside != edgeOutside || edge.frame == .zero {
            edgeOutside = outside
            if shape != .zero { setShape(shape) }
        }
        applyShadow()
    }
}

/// Drives a value from 0 to 1 (or back) frame by frame with a critically-ish damped spring, for things Core Animation
/// can't interpolate together (a glass shape plus its shadow path, rim and content offset).
final class SpringDriver {
    private var timer: Timer?
    private var t0: CFTimeInterval = 0
    private var from: CGFloat = 0, to: CGFloat = 1
    private(set) var value: CGFloat = 1
    var isRunning: Bool { timer != nil }

    /// `stiffness`/`damping` as for CASpringAnimation (mass 1). With `easeIn` set it runs a plain ease-in of that
    /// duration instead (for collapsing, which should feel quick and settle-free).
    func run(from f: CGFloat, to t: CGFloat, stiffness: CGFloat = 300, damping: CGFloat = 30, easeIn: Double? = nil,
             step: @escaping (CGFloat) -> Void, done: (() -> Void)? = nil) {
        timer?.invalidate()
        from = f; to = t; value = f
        t0 = CACurrentMediaTime()
        let w0 = sqrt(stiffness), zeta = damping / (2 * sqrt(stiffness))
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] tm in
            guard let self else { tm.invalidate(); return }
            let el = CACurrentMediaTime() - self.t0
            var p: CGFloat, finished = false
            if let d = easeIn {
                let x = min(1, el / d)
                p = CGFloat(x * x * x)
                finished = x >= 1
            } else {
                let tt = CGFloat(el)
                if zeta < 1 {
                    let wd = w0 * sqrt(1 - zeta * zeta)
                    p = 1 - exp(-zeta * w0 * tt) * (cos(wd * tt) + zeta * w0 / wd * sin(wd * tt))
                } else {
                    p = 1 - exp(-w0 * tt) * (1 + w0 * tt)
                }
                finished = tt > 0.15 && abs(1 - p) < 0.002
                if finished { p = 1 }
            }
            self.value = self.from + (self.to - self.from) * p
            step(self.value)
            if finished { tm.invalidate(); self.timer = nil; done?() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        step(f)
    }

    func stop() { timer?.invalidate(); timer = nil }
}

extension CGRect {
    static func lerp(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
               width: max(1, a.width + (b.width - a.width) * t), height: max(1, a.height + (b.height - a.height) * t))
    }
}

/// Small round icon button inside the capsule: transparent until hovered, then a soft accent disc with an accent
/// glyph (same circle language as send and the icon).
final class ChipButton: NSView {
    var action: () -> Void = {}
    private let iconView = NSImageView()
    private var hovering = false
    private var pressed = false
    var tint: NSColor = Theme.secondary { didSet { iconView.contentTintColor = tint } }

    init(symbol: String, size: CGFloat = 13, tip: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 26, height: 26))
        wantsLayer = true
        layer?.cornerRadius = Theme.chipRadius
        layer?.cornerCurve = .continuous
        iconView.image = Theme.symbol(symbol, size: size, weight: .medium)
        iconView.contentTintColor = tint
        iconView.imageScaling = .scaleNone
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 26), heightAnchor.constraint(equalToConstant: 26),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        toolTip = tip
        setAccessibilityRole(.button)
        setAccessibilityLabel(tip)
        NotificationCenter.default.addObserver(forName: .accentChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true; refresh() }
    override func mouseExited(with e: NSEvent) { hovering = false; refresh() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { pressed = true; refresh() }
    override func mouseUp(with e: NSEvent) {
        pressed = false
        refresh()
        if bounds.contains(convert(e.locationInWindow, from: nil)) { action() }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }
    private func refresh() {
        let c: NSColor = pressed ? Theme.accentSofter : (hovering ? Theme.accentSoft : .clear)
        layer?.backgroundColor = Theme.cg(c, in: self)
        iconView.contentTintColor = hovering || pressed ? Theme.accentText : tint
    }
}

/// Round send button: accent disc when there's something to send, quiet otherwise.
final class SendButton: NSView {
    var action: () -> Void = {}
    private let iconView = NSImageView()
    var enabled = false { didSet { if enabled != oldValue { refresh(animated: true) } } }

    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        wantsLayer = true
        layer?.cornerRadius = 12
        iconView.image = Theme.symbol("arrow.up", size: 11.5, weight: .bold)
        iconView.imageScaling = .scaleNone
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 24), heightAnchor.constraint(equalToConstant: 24),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        toolTip = "Send (Return)"
        setAccessibilityRole(.button)
        setAccessibilityLabel("Send")
        refresh(animated: false)
        NotificationCenter.default.addObserver(forName: .accentChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refresh(animated: false)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { if enabled { layer?.opacity = 0.75 } }
    override func mouseUp(with e: NSEvent) {
        layer?.opacity = 1
        if enabled && bounds.contains(convert(e.locationInWindow, from: nil)) { action() }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh(animated: false) }

    private func refresh(animated: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.18 : 0)
        layer?.backgroundColor = Theme.cg(enabled ? Theme.accent : Theme.sendIdle, in: self)
        CATransaction.commit()
        iconView.contentTintColor = enabled ? Theme.onAccent : Theme.sendIdleGlyph
        if animated && enabled, let l = layer {
            // a small pop as it lights up
            let from = NSValue(caTransform3D: Motion.scale(0.8, about: CGPoint(x: bounds.midX, y: bounds.midY), in: l))
            l.add(Motion.spring("transform", from: from, to: NSValue(caTransform3D: CATransform3DIdentity),
                                stiffness: 420, damping: 15), forKey: "pop")
        }
    }
}

extension NSView {
    /// Pin to all four edges of `v` with insets.
    func pin(to v: NSView, _ i: NSEdgeInsets = NSEdgeInsetsZero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: v.topAnchor, constant: i.top),
            leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: i.left),
            trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -i.right),
            bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -i.bottom),
        ])
    }
}
