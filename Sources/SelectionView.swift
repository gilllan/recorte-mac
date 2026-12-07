import AppKit

/// Panel sin bordes que cubre una pantalla. Es "non-activating": recibe teclado (Esc, ⌘C…)
/// aunque macOS no deje activar la app al pulsar el atajo global.
final class OverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Barra flotante (vertical de dibujo u horizontal de acciones).
final class Toolbar: NSView {
    let stack = NSStackView()

    init(vertical: Bool) {
        super.init(frame: .zero)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.97, alpha: 1).cgColor
        layer?.cornerRadius = 7
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(white: 0, alpha: 0.2).cgColor
        shadow = NSShadow()
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func add(_ v: NSView) { stack.addArrangedSubview(v) }
    func addSeparator() {
        let s = NSBox()
        s.boxType = .separator
        stack.addArrangedSubview(s)
    }
}

@MainActor
final class SelectionView: NSView, NSTextFieldDelegate, NSMenuDelegate {
    private let frozen: NSImage
    let scale: CGFloat
    weak var session: CaptureSession?

    private(set) var selection: NSRect? { didSet { needsDisplay = true; layoutToolbars() } }
    private var annotations: [Annotation] = [] { didSet { needsDisplay = true } }
    private var current: Annotation? { didSet { needsDisplay = true } }
    private var tool: Tool? { didSet { refreshToolButtons(); window?.invalidateCursorRects(for: self) } }
    private var color: NSColor = .systemRed { didSet { colorButton.image = Self.swatch(color, size: 16) } }

    private enum Drag { case none, selecting(NSPoint), moving(NSPoint, NSRect), resizing(Int, NSRect), drawing }
    private var drag: Drag = .none { didSet { layoutToolbars() } }
    private var isDragging: Bool { if case .none = drag { return false }; return true }

    private var textField: NSTextField?
    private let drawBar = Toolbar(vertical: true)
    private let actionBar = Toolbar(vertical: false)
    private var toolButtons: [Tool: NSButton] = [:]
    private var colorButton: NSButton!
    private var shareButton: NSButton!

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame: NSRect, image: CGImage, scale: CGFloat, session: CaptureSession) {
        self.frozen = NSImage(cgImage: image, size: frame.size)
        self.scale = scale
        self.session = session
        super.init(frame: frame)
        buildToolbars()
        layoutToolbars()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Barras de herramientas

    private func button(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?.withSymbolConfiguration(cfg)
            ?? NSImage()
        let b = NSButton(image: img, target: self, action: action)
        b.isBordered = false
        b.toolTip = tip
        b.wantsLayer = true
        b.layer?.cornerRadius = 5
        b.contentTintColor = NSColor(white: 0.2, alpha: 1)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 30).isActive = true
        b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return b
    }

    private func buildToolbars() {
        for t in Tool.allCases {
            let b = button(t.symbol, t.tip, #selector(toolClicked(_:)))
            b.tag = t.rawValue
            toolButtons[t] = b
            drawBar.add(b)
        }
        colorButton = button("circle", "Color", #selector(colorClicked(_:)))
        colorButton.image = Self.swatch(color, size: 16)
        drawBar.add(colorButton)
        drawBar.addSeparator()
        drawBar.add(button("arrow.uturn.backward", "Deshacer (⌘Z)", #selector(undo(_:))))

        shareButton = button("square.and.arrow.up", "Compartir", #selector(shareClicked(_:)))
        actionBar.add(shareButton)
        actionBar.add(button("printer", "Imprimir (⌘P)", #selector(printImage(_:))))
        actionBar.addSeparator()
        actionBar.add(button("doc.on.doc", "Copiar (⌘C / ↩)", #selector(copyImage(_:))))
        actionBar.add(button("square.and.arrow.down", "Guardar (⌘S)", #selector(saveImage(_:))))
        actionBar.addSeparator()
        actionBar.add(button("xmark", "Cerrar (Esc)", #selector(cancel(_:))))

        addSubview(drawBar)
        addSubview(actionBar)
        refreshToolButtons()
    }

    private func refreshToolButtons() {
        for (t, b) in toolButtons {
            let on = t == tool
            b.layer?.backgroundColor = on ? NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor : nil
            b.contentTintColor = on ? .controlAccentColor : NSColor(white: 0.2, alpha: 1)
        }
    }

    private func layoutToolbars() {
        guard let s = selection, s.width >= 4, s.height >= 4, !isDragging else {
            drawBar.isHidden = true; actionBar.isHidden = true; return
        }
        drawBar.isHidden = false; actionBar.isHidden = false
        let ds = drawBar.fittingSize, asz = actionBar.fittingSize
        let m: CGFloat = 8

        var dx = s.maxX + m
        if dx + ds.width > bounds.maxX - 4 {
            dx = s.minX - m - ds.width
            if dx < 4 { dx = s.maxX - ds.width - m }
        }
        let dy = max(4, min(s.maxY - ds.height, bounds.height - ds.height - 4))
        drawBar.frame = NSRect(origin: NSPoint(x: dx, y: dy), size: ds)

        let ax = max(4, min(s.maxX - asz.width, bounds.width - asz.width - 4))
        var ay = s.maxY + m
        if ay + asz.height > bounds.height - 4 {
            ay = s.minY - m - asz.height
            if ay < 4 { ay = s.maxY - asz.height - m }
        }
        actionBar.frame = NSRect(origin: NSPoint(x: ax, y: ay), size: asz)
    }

    static func swatch(_ c: NSColor, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let p = NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1))
            c.setFill(); p.fill()
            NSColor(white: 0, alpha: 0.35).setStroke(); p.lineWidth = 1; p.stroke()
            return true
        }
    }

    // MARK: - Acciones de barras

    @objc private func toolClicked(_ sender: NSButton) {
        commitText()
        let t = Tool(rawValue: sender.tag)
        tool = (tool == t) ? nil : t
    }

    private static let palette: [(String, NSColor)] = [
        ("Rojo", .systemRed), ("Naranja", .systemOrange), ("Amarillo", .systemYellow),
        ("Verde", .systemGreen), ("Azul", .systemBlue), ("Morado", .systemPurple),
        ("Rosa", .systemPink), ("Negro", .black), ("Blanco", .white),
    ]

    @objc private func colorClicked(_ sender: NSButton) {
        let menu = NSMenu()
        for (name, c) in Self.palette {
            let it = NSMenuItem(title: name, action: #selector(pickColor(_:)), keyEquivalent: "")
            it.image = Self.swatch(c, size: 14)
            it.representedObject = c
            it.target = self
            menu.addItem(it)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.width + 4, y: 0), in: sender)
    }

    @objc private func pickColor(_ item: NSMenuItem) {
        if let c = item.representedObject as? NSColor { color = c }
    }

    @objc func undo(_ sender: Any?) {
        if let f = textField { textField = nil; f.removeFromSuperview(); window?.makeFirstResponder(self); return }
        if !annotations.isEmpty { annotations.removeLast() }
    }

    @objc private func copyImage(_ sender: Any?) { commitText(); session?.copy(from: self) }
    @objc private func saveImage(_ sender: Any?) { commitText(); session?.save(from: self) }
    @objc private func printImage(_ sender: Any?) { commitText(); session?.print(from: self) }
    @objc private func cancel(_ sender: Any?) { session?.end() }

    @objc private func shareClicked(_ sender: NSButton) {
        commitText()
        guard let url = session?.writeTempFile(from: self) else { return }
        let menu = NSMenu()
        let services = NSSharingService.sharingServices(forItems: [url])
        for s in services {
            let it = NSMenuItem(title: s.menuItemTitle, action: #selector(shareVia(_:)), keyEquivalent: "")
            it.image = s.image
            it.representedObject = (s, url)
            it.target = self
            menu.addItem(it)
        }
        if services.isEmpty { menu.addItem(withTitle: "Sin servicios disponibles", action: nil, keyEquivalent: "") }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func shareVia(_ item: NSMenuItem) {
        guard let (service, url) = item.representedObject as? (NSSharingService, URL) else { return }
        session?.end()
        NSApp.activate()
        service.perform(withItems: [url])
    }

    // MARK: - Exportar

    /// Renderiza la región seleccionada con sus anotaciones.
    func render() -> CGImage? {
        guard let sel = selection?.integral.intersection(bounds), sel.width >= 1, sel.height >= 1 else { return nil }
        let s = Settings.downscaleRetina ? 1 : scale
        let pw = Int((sel.width * s).rounded()), ph = Int((sel.height * s).rounded())
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let cg = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        cg.interpolationQuality = .high
        cg.scaleBy(x: s, y: s)
        cg.translateBy(x: 0, y: sel.height)
        cg.scaleBy(x: 1, y: -1)
        cg.translateBy(x: -sel.minX, y: -sel.minY)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        frozen.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        for a in annotations { a.draw() }
        NSGraphicsContext.restoreGraphicsState()
        return cg.makeImage()
    }

    var pointSize: NSSize { selection?.integral.size ?? .zero }

    // MARK: - Dibujo

    override func draw(_ dirtyRect: NSRect) {
        frozen.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)

        let dim = NSBezierPath(rect: bounds)
        if let s = selection { dim.appendRect(s); dim.windingRule = .evenOdd }
        NSColor(white: 0, alpha: 0.45).setFill()
        dim.fill()

        guard let s = selection else {
            drawHint()
            return
        }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: s).addClip()
        for a in annotations { a.draw() }
        current?.draw()
        NSGraphicsContext.restoreGraphicsState()

        // Borde de la selección
        let border = NSBezierPath(rect: s.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        NSColor.white.setStroke(); border.stroke()
        border.setLineDash([4, 4], count: 2, phase: 0)
        NSColor(white: 0, alpha: 0.6).setStroke(); border.stroke()

        // Tiradores para redimensionar
        if tool == nil && s.width > 0 && s.height > 0 {
            for r in handleRects(for: s) {
                let p = NSBezierPath(rect: r)
                NSColor.white.setFill(); p.fill()
                NSColor(white: 0.3, alpha: 1).setStroke(); p.lineWidth = 1; p.stroke()
            }
        }

        // Insignia de tamaño (en píxeles reales)
        let sc = Settings.downscaleRetina ? 1 : scale
        let label = "\(Int((s.width * sc).rounded())) × \(Int((s.height * sc).rounded()))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let ts = (label as NSString).size(withAttributes: attrs)
        var badge = NSRect(x: s.minX, y: s.minY - ts.height - 10, width: ts.width + 12, height: ts.height + 6)
        if badge.minY < 2 { badge.origin.y = s.minY + 4; badge.origin.x = s.minX + 4 }
        NSColor(white: 0, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4).fill()
        (label as NSString).draw(at: NSPoint(x: badge.minX + 6, y: badge.minY + 3), withAttributes: attrs)
    }

    private func drawHint() {
        guard session?.isPrimary(self) == true else { return }
        let text = "Arrastra para seleccionar · Esc para cancelar"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let ts = (text as NSString).size(withAttributes: attrs)
        let r = NSRect(x: bounds.midX - ts.width / 2 - 14, y: bounds.midY - ts.height / 2 - 8,
                       width: ts.width + 28, height: ts.height + 16)
        NSColor(white: 0, alpha: 0.6).setFill()
        NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
        (text as NSString).draw(at: NSPoint(x: r.minX + 14, y: r.minY + 8), withAttributes: attrs)
    }

    private func handleRects(for s: NSRect) -> [NSRect] {
        let pts = [
            NSPoint(x: s.minX, y: s.minY), NSPoint(x: s.midX, y: s.minY), NSPoint(x: s.maxX, y: s.minY),
            NSPoint(x: s.maxX, y: s.midY), NSPoint(x: s.maxX, y: s.maxY), NSPoint(x: s.midX, y: s.maxY),
            NSPoint(x: s.minX, y: s.maxY), NSPoint(x: s.minX, y: s.midY),
        ]
        return pts.map { NSRect(x: $0.x - 3.5, y: $0.y - 3.5, width: 7, height: 7) }
    }

    private func handleIndex(at p: NSPoint, in s: NSRect) -> Int? {
        handleRects(for: s).firstIndex { $0.insetBy(dx: -5, dy: -5).contains(p) }
    }

    private func resized(_ r: NSRect, handle i: Int, to p: NSPoint) -> NSRect {
        var x0 = r.minX, x1 = r.maxX, y0 = r.minY, y1 = r.maxY
        switch i {
        case 0: x0 = p.x; y0 = p.y
        case 1: y0 = p.y
        case 2: x1 = p.x; y0 = p.y
        case 3: x1 = p.x
        case 4: x1 = p.x; y1 = p.y
        case 5: y1 = p.y
        case 6: x0 = p.x; y1 = p.y
        case 7: x0 = p.x
        default: break
        }
        return NSRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: - Ratón

    private func point(_ e: NSEvent) -> NSPoint {
        let p = convert(e.locationInWindow, from: nil)
        return NSPoint(x: min(max(p.x, 0), bounds.maxX), y: min(max(p.y, 0), bounds.maxY))
    }

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        commitText()
        session?.activate(self)

        if let s = selection {
            if let t = tool, s.contains(p) {
                if t == .text { beginText(at: p); return }
                current = Annotation(tool: t, color: color, points: [p])
                drag = .drawing
                return
            }
            if event.clickCount == 2, s.contains(p) { session?.copy(from: self); return }
            if tool == nil, let i = handleIndex(at: p, in: s) { drag = .resizing(i, s); return }
            if s.contains(p) { drag = .moving(p, s); return }
            if !annotations.isEmpty { return } // no perder anotaciones por un clic fuera
            tool = nil
        }
        drag = .selecting(p)
        selection = NSRect(origin: p, size: .zero)
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        switch drag {
        case .selecting(let a):
            var r = NSRect(x: min(a.x, p.x), y: min(a.y, p.y), width: abs(p.x - a.x), height: abs(p.y - a.y))
            if event.modifierFlags.contains(.shift) { // cuadrado
                let side = max(r.width, r.height)
                r = NSRect(x: p.x < a.x ? a.x - side : a.x, y: p.y < a.y ? a.y - side : a.y, width: side, height: side)
                    .intersection(bounds)
            }
            selection = r
        case .moving(let a, let r):
            var n = r.offsetBy(dx: p.x - a.x, dy: p.y - a.y)
            n.origin.x = max(0, min(n.origin.x, bounds.width - n.width))
            n.origin.y = max(0, min(n.origin.y, bounds.height - n.height))
            selection = n
        case .resizing(let i, let r):
            selection = resized(r, handle: i, to: p)
        case .drawing:
            guard var c = current else { return }
            if c.tool == .pencil || c.tool == .marker {
                c.points.append(p)
            } else {
                var q = p
                if event.modifierFlags.contains(.shift) { q = constrained(from: c.start, to: p, tool: c.tool) }
                c.points = [c.start, q]
            }
            current = c
        case .none:
            break
        }
    }

    /// Shift: líneas a 45°, rectángulos/elipses proporcionales.
    private func constrained(from a: NSPoint, to p: NSPoint, tool: Tool) -> NSPoint {
        let dx = p.x - a.x, dy = p.y - a.y
        if tool == .rect || tool == .ellipse {
            let side = max(abs(dx), abs(dy))
            return NSPoint(x: a.x + (dx < 0 ? -side : side), y: a.y + (dy < 0 ? -side : side))
        }
        let ang = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        let len = hypot(dx, dy)
        return NSPoint(x: a.x + cos(ang) * len, y: a.y + sin(ang) * len)
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case .drawing:
            if let c = current { annotations.append(c) }
            current = nil
        case .selecting:
            if let s = selection, s.width < 4 || s.height < 4 { selection = nil }
        default:
            break
        }
        drag = .none
        if textField == nil { window?.makeFirstResponder(self) } // no cerrar un texto recién creado
    }

    // MARK: - Texto

    private func beginText(at p: NSPoint) {
        let f = NSTextField(frame: NSRect(x: p.x - 2, y: p.y, width: 60, height: 28))
        f.font = Annotation.font
        f.textColor = color
        f.backgroundColor = NSColor(white: 1, alpha: 0.15)
        f.drawsBackground = true
        f.isBordered = false
        f.isBezeled = false
        f.focusRingType = .none
        f.delegate = self
        f.cell?.isScrollable = true
        addSubview(f)
        textField = f
        window?.makeFirstResponder(f)
    }

    private func commitText() {
        guard let f = textField else { return }
        textField = nil
        let s = f.stringValue
        if !s.isEmpty {
            annotations.append(Annotation(tool: .text, color: f.textColor ?? color,
                                          points: [NSPoint(x: f.frame.minX + 2, y: f.frame.minY + 2)], text: s))
        }
        f.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let f = textField else { return }
        let w = (f.stringValue as NSString).size(withAttributes: [.font: Annotation.font]).width
        f.frame.size.width = max(60, w + 16)
    }

    func controlTextDidEndEditing(_ obj: Notification) { commitText() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            textField = nil
            control.removeFromSuperview()
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }

    // MARK: - Teclado

    override func keyDown(with event: NSEvent) {
        let cmd = event.modifierFlags.contains(.command)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch event.keyCode {
        case 53: session?.end(); return                       // Esc
        case 36, 76: if selection != nil { session?.copy(from: self) }; return // Enter
        case 123, 124, 125, 126:                              // flechas: mover selección
            guard var s = selection else { return }
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            switch event.keyCode {
            case 123: s.origin.x -= step
            case 124: s.origin.x += step
            case 125: s.origin.y += step
            default: s.origin.y -= step
            }
            s.origin.x = max(0, min(s.origin.x, bounds.width - s.width))
            s.origin.y = max(0, min(s.origin.y, bounds.height - s.height))
            selection = s
            return
        default: break
        }
        if cmd {
            switch chars {
            case "c": copyImage(nil)
            case "s": saveImage(nil)
            case "p": printImage(nil)
            case "z": undo(nil)
            case "a": selection = bounds
            default: super.keyDown(with: event)
            }
            return
        }
        if selection != nil, let t = Tool.allCases.first(where: { $0.key == chars }) {
            tool = (tool == t) ? nil : t
            return
        }
        super.keyDown(with: event)
    }

    func reset() {
        commitText()
        selection = nil
        annotations = []
        tool = nil
        needsDisplay = true
    }
}
