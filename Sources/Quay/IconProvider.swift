import AppKit

// Resolves Dock tiles to real Finder icons for the preset cards' mini-dock.
@MainActor
enum IconProvider {
    private static var cache: [String: NSImage] = [:]

    /// nil for spacer tiles (rendered as a gap by the card).
    static func icon(forTile tile: [String: Any]) -> NSImage? {
        guard let path = path(forTile: tile) else { return nil }
        if let cached = cache[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 64, height: 64)
        cache[path] = image
        return image
    }

    nonisolated static func path(forTile tile: [String: Any]) -> String? {
        guard let data = tile["tile-data"] as? [String: Any],
              let fileData = data["file-data"] as? [String: Any],
              let urlString = fileData["_CFURLString"] as? String,
              let url = URL(string: urlString) else { return nil }
        return url.path
    }
}
