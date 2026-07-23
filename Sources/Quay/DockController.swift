import AppKit

// Reads and writes the native Dock's layout via its preferences domain.
// Tiles are kept as raw plist dictionaries — full fidelity (bookmarks,
// spacers, folder display options) with zero re-interpretation on our side.
enum DockController {
    static let domain = "com.apple.dock"

    struct Snapshot {
        var apps: [[String: Any]]
        var others: [[String: Any]]
    }

    // MARK: - Layout

    static func snapshot() -> Snapshot {
        Snapshot(apps: readTiles("persistent-apps"),
                 others: readTiles("persistent-others"))
    }

    private static func readTiles(_ key: String) -> [[String: Any]] {
        CFPreferencesCopyAppValue(key as CFString, domain as CFString)
            as? [[String: Any]] ?? []
    }

    static func apply(_ snapshot: Snapshot,
                      settings: [String: Any]? = nil,
                      restart: Bool = true) {
        CFPreferencesSetAppValue("persistent-apps" as CFString,
                                 snapshot.apps as CFArray, domain as CFString)
        CFPreferencesSetAppValue("persistent-others" as CFString,
                                 snapshot.others as CFArray, domain as CFString)
        if let settings {
            for (key, value) in settings {
                CFPreferencesSetAppValue(key as CFString,
                                         value as CFPropertyList, domain as CFString)
            }
        }
        CFPreferencesAppSynchronize(domain as CFString)
        if restart { restartDock() }
    }

    static func restartDock() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        try? p.run()
    }

    // MARK: - Desktop icons (Finder's CreateDesktop pref)

    static var desktopIconsVisible: Bool {
        (CFPreferencesCopyAppValue("CreateDesktop" as CFString,
                                   "com.apple.finder" as CFString) as? Bool) ?? true
    }

    /// Hides/shows every icon on the Desktop (the files stay in ~/Desktop).
    /// Restarts Finder, so callers should skip when nothing changes.
    static func setDesktopIconsVisible(_ visible: Bool) {
        CFPreferencesSetAppValue("CreateDesktop" as CFString,
                                 visible as CFBoolean,
                                 "com.apple.finder" as CFString)
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Finder"]
        try? p.run()
    }

    // MARK: - Dock appearance settings (per-preset, optional)

    static let settingsKeys = [
        "tilesize", "magnification", "largesize", "autohide",
        "orientation", "mineffect", "show-recents", "minimize-to-application",
    ]

    /// Captures only keys the user has actually customized (present in the domain).
    static func captureSettings() -> [String: Any] {
        var out: [String: Any] = [:]
        for key in settingsKeys {
            if let v = CFPreferencesCopyAppValue(key as CFString, domain as CFString) {
                out[key] = v
            }
        }
        return out
    }

    // MARK: - Lock Dock

    /// macOS's own immutability prefs: stops accidental drag-out, resizing,
    /// and the Dock jumping between monitors.
    static var isLocked: Bool {
        (CFPreferencesCopyAppValue("contents-immutable" as CFString,
                                   domain as CFString) as? Bool) ?? false
    }

    static func setLocked(_ locked: Bool, restart: Bool = true) {
        for key in ["contents-immutable", "size-immutable", "position-immutable"] {
            CFPreferencesSetAppValue(key as CFString,
                                     locked as CFBoolean, domain as CFString)
        }
        CFPreferencesAppSynchronize(domain as CFString)
        if restart { restartDock() }
    }

    // MARK: - App launching / quitting on preset switch

    static func appURLs(in tiles: [[String: Any]]) -> [URL] {
        tiles.compactMap { tile in
            guard (tile["tile-type"] as? String) == "file-tile",
                  let path = IconProvider.path(forTile: tile),
                  path.hasSuffix(".app") || path.contains(".app/")
            else { return nil }
            return URL(fileURLWithPath: path).standardizedFileURL
        }
    }

    static func launchApps(_ urls: [URL]) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    /// Quits regular (Dock-visible) apps that aren't in the preset.
    /// Never touches Finder or Quay itself; uses polite terminate().
    static func quitApps(notIn urls: [URL]) {
        let keep = Set(urls.map(\.path))
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.bundleIdentifier != "com.apple.finder",
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  let url = app.bundleURL else { continue }
            if !keep.contains(url.standardizedFileURL.path) {
                app.terminate()
            }
        }
    }

    /// Hides windows of regular apps that aren't in the preset (they stay
    /// running — macOS keeps their Dock tile — but get out of the way).
    static func hideApps(notIn urls: [URL]) {
        let keep = Set(urls.map(\.path))
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.bundleIdentifier != "com.apple.finder",
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  let url = app.bundleURL else { continue }
            if !keep.contains(url.standardizedFileURL.path) {
                app.hide()
            }
        }
    }

    // MARK: - Tile construction (for the preset editor)

    static func makeAppTile(url: URL) -> [String: Any] {
        let dirURL = URL(fileURLWithPath: url.path, isDirectory: true)
        return [
            "tile-type": "file-tile",
            "tile-data": [
                "file-data": ["_CFURLString": dirURL.absoluteString,
                              "_CFURLStringType": 15],
                "file-label": url.deletingPathExtension().lastPathComponent,
                "file-type": 41,
            ],
        ]
    }

    static func makeFolderTile(url: URL) -> [String: Any] {
        let dirURL = URL(fileURLWithPath: url.path, isDirectory: true)
        return [
            "tile-type": "directory-tile",
            "tile-data": [
                "file-data": ["_CFURLString": dirURL.absoluteString,
                              "_CFURLStringType": 15],
                "file-label": url.lastPathComponent,
                "file-type": 2,
                "arrangement": 1,   // sort by name
                "displayas": 0,     // stack
                "showas": 0,        // automatic
            ],
        ]
    }

    /// A plain document/file pinned in the Dock's right-hand section.
    static func makeFileTile(url: URL) -> [String: Any] {
        [
            "tile-type": "file-tile",
            "tile-data": [
                "file-data": ["_CFURLString": url.absoluteString,
                              "_CFURLStringType": 15],
                "file-label": url.deletingPathExtension().lastPathComponent,
                "file-type": 32,
            ],
        ]
    }

    static func makeSpacerTile() -> [String: Any] {
        ["tile-type": "spacer-tile", "tile-data": ["file-label": ""]]
    }

    // MARK: - Launch items (browser profiles, IDE projects, …)

    /// Each item: {"app": "/Applications/X.app", "target": path-or-empty,
    ///             "args": space-separated-or-empty}.
    static func runLaunchItems(_ items: [[String: Any]]) {
        for item in items {
            guard let appPath = item["app"] as? String, !appPath.isEmpty else { continue }
            let appURL = URL(fileURLWithPath: appPath)
            guard FileManager.default.fileExists(atPath: appURL.path) else { continue }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            let args = ((item["args"] as? String) ?? "")
                .split(separator: " ").map(String.init)
            if !args.isEmpty { config.arguments = args }
            let target = (item["target"] as? String) ?? ""
            if target.isEmpty {
                NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            } else {
                NSWorkspace.shared.open([URL(fileURLWithPath: target)],
                                        withApplicationAt: appURL,
                                        configuration: config)
            }
        }
    }

    // MARK: - Labels

    static func label(for tile: [String: Any]) -> String {
        guard let data = tile["tile-data"] as? [String: Any] else { return "?" }
        let label = data["file-label"] as? String ?? ""
        if (tile["tile-type"] as? String) == "spacer-tile" { return "(spacer)" }
        return label.isEmpty ? "?" : label
    }
}
