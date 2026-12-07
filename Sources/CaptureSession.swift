import AppKit
import UniformTypeIdentifiers

/// Una sesión de captura: ventanas superpuestas (una por pantalla) con la imagen congelada.
@MainActor
final class CaptureSession {
    private(set) static var current: CaptureSession?

    private var windows: [OverlayWindow] = []
    private var views: [SelectionView] = []
    private weak var primary: SelectionView?

    static func start() {
        guard current == nil else { return }
        let s = CaptureSession()
        current = s
        Task { @MainActor in
            do {
                let shots = try await Capture.captureAll()
                s.show(shots)
            } catch {
                current = nil
                showPermissionAlert()
            }
        }
    }

    func show(_ shots: [ScreenShot]) {
        let mouse = NSEvent.mouseLocation
        let level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        for shot in shots {
            let frame = shot.screen.frame
            let w = OverlayWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false, screen: shot.screen)
            w.hidesOnDeactivate = false
            w.becomesKeyOnlyIfNeeded = false
            w.isFloatingPanel = true
            w.setFrame(frame, display: false)
            w.level = level
            w.isOpaque = true
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            w.acceptsMouseMovedEvents = true
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let v = SelectionView(frame: NSRect(origin: .zero, size: frame.size), image: shot.image,
                                  scale: shot.screen.backingScaleFactor, session: self)
            w.contentView = v
            windows.append(w)
            views.append(v)
            if frame.contains(mouse) { primary = v }
        }
        if primary == nil { primary = views.first }
        windows.forEach { $0.orderFrontRegardless() }
        NSApp.activate()
        if let p = primary, let w = p.window {
            w.makeKey()
            w.makeFirstResponder(p)
        }
        views.forEach { $0.needsDisplay = true }
    }

    func isPrimary(_ v: SelectionView) -> Bool { primary === v }
    var primaryView: SelectionView? { primary }
    static func adopt(_ s: CaptureSession) { current = s }

    /// Al empezar a seleccionar en una pantalla, se limpian las demás.
    func activate(_ v: SelectionView) {
        guard primary !== v else { return }
        let old = primary
        primary = v
        old?.reset()
        v.window?.makeKey()
    }

    func end() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        views.removeAll()
        if CaptureSession.current === self { CaptureSession.current = nil }
    }

    // MARK: - Acciones

    private func imageData(_ img: CGImage, size: NSSize, format: String) -> Data? {
        let rep = NSBitmapImageRep(cgImage: img)
        rep.size = size // conserva los DPI (144 en Retina)
        if format == "jpg" {
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        }
        return rep.representation(using: .png, properties: [:])
    }

    private func fileName(ext: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'a las' HH.mm.ss"
        return "Captura \(f.string(from: Date())).\(ext)"
    }

    func copy(from v: SelectionView) {
        guard let img = v.render(), let png = imageData(img, size: v.pointSize, format: "png") else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.png, .tiff], owner: nil)
        pb.setData(png, forType: .png)
        let rep = NSBitmapImageRep(cgImage: img)
        rep.size = v.pointSize
        if let tiff = rep.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        end()
        NSSound(named: "Pop")?.play()
    }

    func save(from v: SelectionView) {
        guard let img = v.render() else { return }
        let size = v.pointSize
        let ext = Settings.imageFormat
        end()

        if Settings.quickSave {
            let url = Settings.saveFolder.appendingPathComponent(fileName(ext: ext))
            do {
                try imageData(img, size: size, format: ext)?.write(to: url)
                NSSound(named: "Glass")?.play()
            } catch {
                NSAlert(error: error).runModal()
            }
            return
        }

        NSApp.activate()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.nameFieldStringValue = fileName(ext: ext)
        panel.directoryURL = Settings.saveFolder
        panel.isExtensionHidden = false
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let fmt = ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) ? "jpg" : "png"
        do {
            try imageData(img, size: size, format: fmt)?.write(to: url)
            UserDefaults.standard.set(url.deletingLastPathComponent().path, forKey: "saveFolder")
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func print(from v: SelectionView) {
        guard let img = v.render() else { return }
        let size = v.pointSize
        end()
        NSApp.activate()
        let iv = NSImageView(frame: NSRect(origin: .zero, size: size))
        iv.image = NSImage(cgImage: img, size: size)
        iv.imageScaling = .scaleProportionallyUpOrDown
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        info.orientation = size.width > size.height ? .landscape : .portrait
        let op = NSPrintOperation(view: iv, printInfo: info)
        op.showsPrintPanel = true
        op.run()
    }

    /// Escribe la captura a un archivo temporal (para Compartir).
    func writeTempFile(from v: SelectionView) -> URL? {
        guard let img = v.render(), let data = imageData(img, size: v.pointSize, format: "png") else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Recorte", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName(ext: "png"))
        do { try data.write(to: url) } catch { return nil }
        return url
    }

    static func showPermissionAlert() {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = "Recorte necesita permiso de Grabación de pantalla"
        a.informativeText = "Abre Ajustes del Sistema › Privacidad y seguridad › Grabación de pantalla y audio del sistema, activa «Recorte» y vuelve a abrir la app."
        a.addButton(withTitle: "Abrir Ajustes")
        a.addButton(withTitle: "Cancelar")
        if a.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
