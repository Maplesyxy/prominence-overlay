import AppKit

/// The bot's avatar: fetched from the bot (GET /avatar on its endpoint), cached locally, refreshed in the background
/// when the cache is over a week old.
enum Avatar {
    static func load(_ done: @escaping (NSImage) -> Void) {
        let file = Config.avatarFile
        if let img = NSImage(contentsOf: file) {
            done(img)
            let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                .map { Date().timeIntervalSince($0) } ?? .infinity
            if age < 7 * 86400 { return }
        }
        Task {  // the bot may not be up yet: keep trying now and then
            while true {
                if let img = await fetch() { await MainActor.run { done(img) }; return }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    static func fetch() async -> NSImage? {
        guard let png = await BotClient().avatar(), let img = NSImage(data: png) else { return nil }
        try? png.write(to: Config.avatarFile, options: .atomic)
        return img
    }

    /// Stand-in until the real one loads.
    static func placeholder() -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
            NSColor.systemIndigo.setFill()
            NSBezierPath(ovalIn: r).fill()
            let s = NSAttributedString(string: "p", attributes: [.font: NSFont.boldSystemFont(ofSize: 34),
                                                                 .foregroundColor: NSColor.white])
            let sz = s.size()
            s.draw(at: NSPoint(x: (r.width - sz.width) / 2, y: (r.height - sz.height) / 2))
            return true
        }
    }
}
