import AppKit

/// Something a tool hands back to the chat box.
struct Attachment {
    let image: NSImage
    let png: Data
    let label: String
}

enum ToolResult {
    case image(Attachment)
    case text(String)
    case error(String)
    case permission  // Screen Recording isn't granted yet
    case cancelled
}

/// A tool in the "+" menu (and as a slash command). To add one: append to `ToolBox.all`.
struct OverlayTool {
    let id: String
    let title: String
    let symbol: String        // SF Symbol for the menu
    let slash: String         // "/region"
    let run: (@escaping (ToolResult) -> Void) -> Void
}

enum ToolBox {
    static let all: [OverlayTool] = [
        OverlayTool(id: "region", title: "Region screenshot", symbol: "viewfinder", slash: "/region", run: region),
        OverlayTool(id: "screen", title: "Full screenshot", symbol: "macwindow", slash: "/screen", run: fullScreen),
        OverlayTool(id: "clipboard", title: "Paste clipboard", symbol: "doc.on.clipboard", slash: "/clip", run: clipboard),
        OverlayTool(id: "app", title: "Current app + window title", symbol: "app.badge", slash: "/app", run: frontApp),
    ]

    static func named(_ slash: String) -> OverlayTool? {
        all.first { $0.slash == slash.lowercased() }
    }

    private static var selector: RegionSelector?
    /// The last app other than this one that was in front (set by the app delegate).
    static var lastOtherApp: NSRunningApplication?

    static func region(_ done: @escaping (ToolResult) -> Void) {
        guard Capture.hasPermission else { Capture.requestPermission(); done(.permission); return }
        let sel = RegionSelector()
        selector = sel
        sel.begin { result in
            selector = nil
            guard let picked = result else { done(.cancelled); return }
            let (screen, rect) = picked
            grab(screen: screen, rect: rect, label: "region \(Int(rect.width))×\(Int(rect.height))", done)
        }
    }

    static func fullScreen(_ done: @escaping (ToolResult) -> Void) {
        guard Capture.hasPermission else { Capture.requestPermission(); done(.permission); return }
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main!
        grab(screen: screen, rect: nil, label: "screen", done)
    }

    private static func grab(screen: NSScreen, rect: CGRect?, label: String, _ done: @escaping (ToolResult) -> Void) {
        Task {
            do {
                let cg = try await Capture.capture(screen: screen, rect: rect)
                guard let png = Capture.png(cg) else { throw BotError(message: "couldnt encode the capture") }
                let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                await MainActor.run { done(.image(Attachment(image: img, png: png, label: label))) }
            } catch {
                await MainActor.run {
                    done(Capture.hasPermission ? .error("capture failed: \(error.localizedDescription)") : .permission)
                }
            }
        }
    }

    static func clipboard(_ done: @escaping (ToolResult) -> Void) {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            done(.image(Attachment(image: img, png: png, label: "clipboard")))
        } else if let s = pb.string(forType: .string), !s.isEmpty {
            done(.text(s))
        } else {
            done(.error("clipboard is empty"))
        }
    }

    /// Frontmost app's name + its focused window title (title from the window list; needs no Accessibility).
    static func frontApp(_ done: @escaping (ToolResult) -> Void) {
        guard let app = lastOtherApp ?? NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else {
            done(.error("no other app in front")); return
        }
        let infos = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                     as? [[String: Any]]) ?? []
        let title = infos.first {
            ($0[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0
        }?[kCGWindowName as String] as? String
        done(.text("[in \(app.localizedName ?? "?")\(title.map { ": \"\($0)\"" } ?? "")] "))
    }
}
