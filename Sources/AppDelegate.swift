import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var captureItem: NSMenuItem!
    private var prefsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let img = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Recorte")
        img?.isTemplate = true
        statusItem.button?.image = img

        let menu = NSMenu()
        menu.delegate = self
        captureItem = NSMenuItem(title: "Capturar región", action: #selector(capture), keyEquivalent: "")
        captureItem.target = self
        menu.addItem(captureItem)
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "Preferencias…", action: #selector(showPrefs), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let about = NSMenuItem(title: "Acerca de Recorte", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Salir", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        HotKey.shared.action = { MainActor.assumeIsolated { CaptureSession.start() } }
        Settings.applyHotKey()

        if let out = ProcessInfo.processInfo.environment["RECORTE_SELFTEST"] {
            SelfTest.run(outDir: URL(fileURLWithPath: out))
            return
        }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        captureItem.title = "Capturar región    \(Settings.shortcutLabel)"
    }

    @objc private func capture() {
        // Deja que el menú se cierre antes de congelar la pantalla.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { CaptureSession.start() }
    }

    @objc private func showPrefs() {
        if prefsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: PrefsView()))
            w.title = "Preferencias de Recorte"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            prefsWindow = w
        }
        NSApp.activate()
        prefsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Capturas de pantalla con anotación, nativo para Apple Silicon."),
        ])
    }
}
