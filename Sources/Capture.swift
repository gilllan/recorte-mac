import AppKit
import ScreenCaptureKit

struct ScreenShot {
    let screen: NSScreen
    let image: CGImage
}

enum CaptureError: Error { case noPermission, noDisplays }

/// Congela todas las pantallas al pulsar el atajo (como la app original), usando ScreenCaptureKit.
enum Capture {
    static func captureAll() async throws -> [ScreenShot] {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.noPermission
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }

        var shots: [ScreenShot] = []
        for screen in NSScreen.screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let display = content.displays.first(where: { $0.displayID == num.uint32Value })
            else { continue }

            let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            let scale = screen.backingScaleFactor
            cfg.width = Int(screen.frame.width * scale)
            cfg.height = Int(screen.frame.height * scale)
            cfg.showsCursor = false
            cfg.captureResolution = .best
            let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            shots.append(ScreenShot(screen: screen, image: img))
        }
        if shots.isEmpty { throw CaptureError.noDisplays }
        return shots
    }
}
