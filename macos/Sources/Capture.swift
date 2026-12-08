import AppKit
import ScreenCaptureKit

/// Screen captures through ScreenCaptureKit, with this app's own windows (icon, chat, selector) left out.
enum Capture {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system prompt the first time (and lists the app in System Settings); false until granted + relaunch.
    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    static func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    /// `rect` is in the screen's own points with a bottom-left origin (nil = the whole screen).
    static func capture(screen: NSScreen, rect: CGRect?) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let id = displayID(screen)
        guard let display = content.displays.first(where: { $0.displayID == id }) ?? content.displays.first else {
            throw BotError(message: "no display to capture")
        }
        let me = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let full = CGRect(origin: .zero, size: screen.frame.size)
        let r = (rect ?? full).intersection(full).integral
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = CGRect(x: r.minX, y: full.height - r.maxY, width: r.width, height: r.height)
        let scale = screen.backingScaleFactor
        cfg.width = max(1, Int(r.width * scale))
        cfg.height = max(1, Int(r.height * scale))
        cfg.showsCursor = false
        cfg.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }

    static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
