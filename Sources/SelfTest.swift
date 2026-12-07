import AppKit

/// Autoprueba de extremo a extremo (solo si se lanza con RECORTE_SELFTEST=<carpeta>).
/// Simula ratón y teclado reales sobre la vista de selección y escribe resultados en la carpeta.
@MainActor
enum SelfTest {
    private static var log: [String] = []
    private static func say(_ s: String) { log.append(s); NSLog("SELFTEST %@", s) }

    static func run(outDir: URL) {
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        Task { @MainActor in
            await body(outDir)
            try? log.joined(separator: "\n").write(to: outDir.appendingPathComponent("log.txt"),
                                                    atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    private static func pause(_ s: Double = 0.25) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    private static func body(_ out: URL) async {
        say("preflight permiso pantalla = \(CGPreflightScreenCaptureAccess())")
        var shots: [ScreenShot]
        do {
            shots = try await Capture.captureAll()
            say("captura REAL ok: \(shots.map { "\($0.image.width)x\($0.image.height)" })")
        } catch {
            say("captura real falló (\(error)); uso imagen sintética")
            shots = NSScreen.screens.map { ScreenShot(screen: $0, image: synthetic($0)) }
        }

        let session = CaptureSession()
        CaptureSession.adopt(session)
        session.show(shots)
        await pause(0.5)
        guard let v = session.primaryView, let w = v.window else { say("FALLO: sin vista"); return }
        say("overlay: ventanas visibles, vista \(Int(v.bounds.width))x\(Int(v.bounds.height)) escala \(v.scale), key=\(w.isKeyWindow)")
        snapshot(v, out.appendingPathComponent("1-vacio.png"))

        // Selección
        drag(v, from: NSPoint(x: 200, y: 150), to: NSPoint(x: 760, y: 520))
        say("selección: \(String(describing: v.selection))")
        await pause()

        // Herramientas: flecha, rectángulo, elipse, lápiz, marcador, línea, texto
        key(v, "a"); drag(v, from: NSPoint(x: 240, y: 480), to: NSPoint(x: 420, y: 300))
        key(v, "r"); drag(v, from: NSPoint(x: 430, y: 200), to: NSPoint(x: 620, y: 300))
        key(v, "e"); drag(v, from: NSPoint(x: 600, y: 380), to: NSPoint(x: 740, y: 500))
        key(v, "p"); drag(v, from: NSPoint(x: 230, y: 190), to: NSPoint(x: 380, y: 260), steps: 12, wave: true)
        key(v, "m"); drag(v, from: NSPoint(x: 230, y: 330), to: NSPoint(x: 560, y: 330))
        key(v, "l"); drag(v, from: NSPoint(x: 230, y: 360), to: NSPoint(x: 560, y: 360))
        key(v, "t"); click(v, NSPoint(x: 450, y: 420))
        await pause()
        if let fe = w.firstResponder as? NSTextView {
            fe.insertText("Hola Recorte ✓", replacementRange: NSRange(location: NSNotFound, length: 0))
            say("texto escrito en el editor")
        } else { say("FALLO: el campo de texto no tomó el foco (\(String(describing: w.firstResponder)))") }
        key(v, "\r", code: 36, toWindow: true) // Enter confirma el texto
        await pause()
        click(v, NSPoint(x: 300, y: 450)) // otro clic con la herramienta texto -> cierra campo
        await pause()
        // Deshacer la última (texto vacío no cuenta) y comprobar
        key(v, "t") // apaga la herramienta texto
        snapshot(v, out.appendingPathComponent("2-anotado.png"))

        // Mover la selección con flechas
        let before = v.selection
        key(v, "", code: 124); key(v, "", code: 125)
        say("flechas: \(String(describing: before)) -> \(String(describing: v.selection))")
        key(v, "", code: 123); key(v, "", code: 126)

        // Render y copiar
        if let img = v.render() {
            say("render: \(img.width)x\(img.height) px")
            write(img, out.appendingPathComponent("3-render.png"))
        } else { say("FALLO: render nil") }

        NSPasteboard.general.clearContents()
        key(v, "c", mods: .command)
        await pause()
        let pb = NSPasteboard.general
        if let d = pb.data(forType: .png), let rep = NSBitmapImageRep(data: d) {
            say("portapapeles: PNG \(rep.pixelsWide)x\(rep.pixelsHigh), tipos \(pb.types?.map { $0.rawValue } ?? [])")
            try? d.write(to: out.appendingPathComponent("4-portapapeles.png"))
        } else { say("FALLO: sin PNG en portapapeles") }
        say("sesión cerrada tras copiar: \(CaptureSession.current == nil)")

        // Guardado rápido
        let d = UserDefaults.standard
        let oldQ = d.object(forKey: "quickSave"), oldF = d.object(forKey: "saveFolder")
        d.set(true, forKey: "quickSave"); d.set(out.path, forKey: "saveFolder")
        let s2 = CaptureSession(); CaptureSession.adopt(s2); s2.show(shots)
        await pause(0.4)
        if let v2 = s2.primaryView {
            drag(v2, from: NSPoint(x: 100, y: 100), to: NSPoint(x: 400, y: 300))
            key(v2, "s", mods: .command)
            await pause(0.4)
            let saved = (try? FileManager.default.contentsOfDirectory(atPath: out.path))?.filter { $0.hasPrefix("Captura") } ?? []
            say("guardado rápido: \(saved)")
        }
        d.set(oldQ, forKey: "quickSave"); d.set(oldF, forKey: "saveFolder")

        // Esc cancela
        let s3 = CaptureSession(); CaptureSession.adopt(s3); s3.show(shots)
        await pause(0.3)
        if let v3 = s3.primaryView { key(v3, "\u{1b}", code: 53) }
        say("Esc cierra: \(CaptureSession.current == nil)")
        say("FIN")
    }

    // MARK: - Eventos sintéticos

    private static func mouse(_ v: NSView, _ type: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1) {
        guard let w = v.window,
              let e = NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
        else { return }
        switch type {
        case .leftMouseDown: v.mouseDown(with: e)
        case .leftMouseDragged: v.mouseDragged(with: e)
        default: v.mouseUp(with: e)
        }
    }

    private static func drag(_ v: NSView, from a: NSPoint, to b: NSPoint, steps: Int = 6, wave: Bool = false) {
        mouse(v, .leftMouseDown, a)
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            var p = NSPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            if wave { p.y += sin(t * .pi * 3) * 20 }
            mouse(v, .leftMouseDragged, p)
        }
        mouse(v, .leftMouseUp, b)
    }

    private static func click(_ v: NSView, _ p: NSPoint) {
        mouse(v, .leftMouseDown, p); mouse(v, .leftMouseUp, p)
    }

    private static func key(_ v: NSView, _ ch: String, code: UInt16 = 0, mods: NSEvent.ModifierFlags = [],
                            toWindow: Bool = false) {
        guard let w = v.window,
              let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods,
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                       context: nil, characters: ch, charactersIgnoringModifiers: ch,
                                       isARepeat: false, keyCode: code)
        else { return }
        if toWindow { w.sendEvent(e) } else { v.keyDown(with: e) }
    }

    // MARK: - Utilidades

    private static func snapshot(_ v: NSView, _ url: URL) {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func write(_ img: CGImage, _ url: URL) {
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func synthetic(_ s: NSScreen) -> CGImage {
        let sc = s.backingScaleFactor
        let w = Int(s.frame.width * sc), h = Int(s.frame.height * sc)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors = [CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1), CGColor(red: 0.9, green: 0.6, blue: 0.3, alpha: 1)]
        let g = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: [])
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.6))
        for i in 0..<20 { ctx.fill(CGRect(x: i * 120 * Int(sc), y: 0, width: 4, height: h)) }
        return ctx.makeImage()!
    }
}
