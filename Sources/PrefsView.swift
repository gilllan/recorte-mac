import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class ShortcutRecorder: ObservableObject {
    @Published var label = Settings.shortcutLabel
    @Published var recording = false
    @Published var error: String?
    @Published var folder = Settings.saveFolder.path
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    private var monitor: Any?

    func start() {
        error = nil
        recording = true
        HotKey.shared.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode == 53 { self.stop(); return nil } // Esc cancela
            let mods = Settings.carbonFlags(from: e.modifierFlags)
            let isFKey = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113].contains(Int(e.keyCode))
            guard mods != 0 || isFKey else {
                self.error = "Usa al menos un modificador (⌘ ⌥ ⌃ ⇧)."
                return nil
            }
            Settings.keyCode = UInt32(e.keyCode)
            Settings.carbonModifiers = mods
            Settings.keyLabel = Settings.keyName(for: e)
            self.stop()
            return nil
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        recording = false
        if !HotKey.shared.register(keyCode: Settings.keyCode, modifiers: Settings.carbonModifiers) {
            error = "Ese atajo ya está en uso por otra app."
        }
        label = Settings.shortcutLabel
    }
}

struct PrefsView: View {
    @StateObject private var recorder = ShortcutRecorder()
    @AppStorage("downscaleRetina") private var downscale = false
    @AppStorage("quickSave") private var quickSave = false
    @AppStorage("imageFormat") private var format = "png"

    var body: some View {
        Form {
            Section("Atajo global") {
                HStack {
                    Text("Capturar región")
                    Spacer()
                    Button(recorder.recording ? "Pulsa el atajo… (Esc cancela)" : recorder.label) {
                        recorder.recording ? recorder.stop() : recorder.start()
                    }
                    .frame(minWidth: 140)
                }
                if let e = recorder.error { Text(e).foregroundStyle(.red).font(.caption) }
            }
            Section("Guardar") {
                Picker("Formato", selection: $format) {
                    Text("PNG").tag("png")
                    Text("JPEG").tag("jpg")
                }
                Toggle("Guardar directamente sin preguntar", isOn: $quickSave)
                HStack {
                    Text("Carpeta").foregroundStyle(.secondary)
                    Text(recorder.folder).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Cambiar…") { chooseFolder() }
                }
            }
            Section("General") {
                Toggle("Reducir capturas Retina a 1x", isOn: $downscale)
                Toggle("Abrir al iniciar sesión", isOn: $recorder.launchAtLogin)
                    .onChange(of: recorder.launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            recorder.launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize()
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = Settings.saveFolder
        if p.runModal() == .OK, let url = p.url {
            UserDefaults.standard.set(url.path, forKey: "saveFolder")
            recorder.folder = url.path
        }
    }
}
