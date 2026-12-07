import AppKit
import Carbon

/// Preferencias persistentes (UserDefaults).
enum Settings {
    private static let d = UserDefaults.standard

    // Atajo global. Por defecto ⌘⇧9 (el mismo que usaba la app original).
    static var keyCode: UInt32 {
        get { UInt32(d.object(forKey: "hkKeyCode") as? Int ?? kVK_ANSI_9) }
        set { d.set(Int(newValue), forKey: "hkKeyCode") }
    }
    static var carbonModifiers: UInt32 {
        get { UInt32(d.object(forKey: "hkModifiers") as? Int ?? (cmdKey | shiftKey)) }
        set { d.set(Int(newValue), forKey: "hkModifiers") }
    }
    static var keyLabel: String {
        get { d.string(forKey: "hkLabel") ?? "9" }
        set { d.set(newValue, forKey: "hkLabel") }
    }
    static var shortcutLabel: String { modifierSymbols(carbonModifiers) + keyLabel }

    /// Exportar a 1x en pantallas Retina.
    static var downscaleRetina: Bool { d.bool(forKey: "downscaleRetina") }
    /// Guardar directamente en una carpeta sin mostrar el diálogo.
    static var quickSave: Bool { d.bool(forKey: "quickSave") }
    static var saveFolder: URL {
        if let p = d.string(forKey: "saveFolder"), !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }
    static var imageFormat: String { d.string(forKey: "imageFormat") ?? "png" }

    static func modifierSymbols(_ m: UInt32) -> String {
        var s = ""
        if m & UInt32(controlKey) != 0 { s += "⌃" }
        if m & UInt32(optionKey) != 0 { s += "⌥" }
        if m & UInt32(shiftKey) != 0 { s += "⇧" }
        if m & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }

    static func carbonFlags(from f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    static func keyName(for e: NSEvent) -> String {
        let special: [UInt16: String] = [
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
            49: "Espacio", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        if let s = special[e.keyCode] { return s }
        return (e.characters(byApplyingModifiers: []) ?? "?").uppercased()
    }

    static func applyHotKey() {
        HotKey.shared.register(keyCode: keyCode, modifiers: carbonModifiers)
    }
}
