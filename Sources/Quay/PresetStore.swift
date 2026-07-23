import Foundation
import SwiftUI

struct Preset: Identifiable {
    let id: String            // filename stem (UUID string)
    var name: String
    var savedAt: Date
    var apps: [[String: Any]]
    var others: [[String: Any]]
    var launchApps = false    // open the preset's apps on apply
    var quitOthers = false    // quit regular apps not in the preset on apply
    var hideOthers = false    // hide windows of apps not in the preset on apply
    var calendarTrigger = false  // apply during calendar events, revert after
    var hotkey: KeyCombo?     // recorded global hotkey
    var dockSettings: [String: Any]?  // size/magnification/autohide… if captured
    var emoji: String?        // card/menu tag
    var launchItems: [[String: Any]] = []  // extra apps/files opened on apply
    var schedule: [String: Any]?  // {"hour": Int, "minute": Int, "weekdays": [Int]}
    var triggerApps: [String] = []  // bundle ids that Smart Switch listens for
    var wallpaper: String?    // desktop image path, restored on apply (Scenes)
    var displayTrigger: String?  // "connect"/"disconnect": auto-apply on external display change
    var wifiTrigger: String?     // SSID: auto-apply when joining this Wi-Fi network
    var powerTrigger: String?    // "battery"/"ac": auto-apply when the power source flips
    var appearance: String?      // "light"/"dark": system appearance set on apply (Scenes)
    var space: Int?              // 1-9: Mission Control Space switched to on apply
    var desktopIcons: String?    // "show"/"hide": Desktop icon visibility on apply

    var appCount: Int { apps.filter { ($0["tile-type"] as? String) == "file-tile" }.count }
    var otherCount: Int { others.count }
    var displayName: String { emoji.map { "\($0) \(name)" } ?? name }
}

// One plist file per preset in ~/Library/Application Support/Quay/Presets.
@MainActor
final class PresetStore: ObservableObject {
    static let shared = PresetStore()

    @Published private(set) var presets: [Preset] = []
    @Published private(set) var lastAppliedID: String?

    /// Set by the app at startup to keep global hotkeys in sync; selftest
    /// and CLI invocations leave it nil so they never touch Carbon.
    var hotkeySync: (([(id: String, combo: KeyCombo)]) -> Void)?

    private(set) var directory: URL
    private let defaults: UserDefaults
    private var directoryWatcher: DispatchSourceFileSystemObject?

    static var localPresetsDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Quay/Presets", isDirectory: true)
    }

    /// Plain folder in iCloud Drive — syncs across Macs with no entitlements.
    static var cloudRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs",
                                    isDirectory: true)
    }

    static var cloudPresetsDirectory: URL {
        cloudRoot.appendingPathComponent("Quay/Presets", isDirectory: true)
    }

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.directory = directory
            ?? (defaults.bool(forKey: "iCloudPresets")
                    && FileManager.default.fileExists(atPath: Self.cloudRoot.path)
                ? Self.cloudPresetsDirectory
                : Self.localPresetsDirectory)
        try? FileManager.default.createDirectory(at: self.directory,
                                                 withIntermediateDirectories: true)
        lastAppliedID = defaults.string(forKey: "lastAppliedPreset")
        load()
    }

    /// Observe reloads posted by CLI invocations (`Quay --save/--apply`)
    /// and — when presets live in iCloud Drive — remote sync arrivals.
    func startObservingReloads() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.tomshafer.quay.reload"),
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.load() }
            }
        watchDirectory()
    }

    // MARK: - iCloud sync

    var isCloudSynced: Bool { directory == Self.cloudPresetsDirectory }

    static var cloudAvailable: Bool {
        FileManager.default.fileExists(atPath: cloudRoot.path)
    }

    /// Moves the preset library between local and iCloud Drive storage.
    func setCloudSync(_ on: Bool) {
        defaults.set(on, forKey: "iCloudPresets")
        migrate(to: on ? Self.cloudPresetsDirectory : Self.localPresetsDirectory)
    }

    /// Newest-wins merge into `target` (nothing deleted), which then becomes
    /// the live presets directory.
    func migrate(to target: URL) {
        guard target != directory else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: target, withIntermediateDirectories: true)
        let files = (try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "plist" {
            let dest = target.appendingPathComponent(file.lastPathComponent)
            if Self.modificationDate(file) > Self.modificationDate(dest) {
                try? fm.removeItem(at: dest)
                try? fm.copyItem(at: file, to: dest)
            }
        }
        directory = target
        watchDirectory()
        load()
    }

    private static func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
    }

    /// Reload whenever the presets folder changes on disk (iCloud sync
    /// pulling in edits from another Mac, or anything else touching it).
    private func watchDirectory() {
        directoryWatcher?.cancel()
        directoryWatcher = nil
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.load() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        directoryWatcher = source
    }

    static func postReloadNotification() {
        DistributedNotificationCenter.default()
            .postNotificationName(Notification.Name("com.tomshafer.quay.reload"),
                                  object: nil, userInfo: nil,
                                  deliverImmediately: true)
    }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        // iCloud placeholders (".Name.plist.icloud") — request the download;
        // the directory watcher reloads when the real file lands.
        for file in files where file.pathExtension == "icloud" {
            try? FileManager.default.startDownloadingUbiquitousItem(at: file)
        }
        presets = files
            .filter { $0.pathExtension == "plist" }
            .compactMap { Self.read($0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        hotkeySync?(hotkeyBindings)
    }

    var hotkeyBindings: [(id: String, combo: KeyCombo)] {
        presets.compactMap { p in p.hotkey.map { (id: p.id, combo: $0) } }
    }

    func preset(named name: String) -> Preset? {
        presets.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    func preset(id: String) -> Preset? {
        presets.first { $0.id == id }
    }

    @discardableResult
    func saveCurrent(named name: String) -> Preset {
        let snap = DockController.snapshot()
        let preset = Preset(id: UUID().uuidString, name: name, savedAt: Date(),
                            apps: snap.apps, others: snap.others)
        write(preset)
        load()
        return preset
    }

    func apply(_ preset: Preset) {
        recordHistory(reason: "Before applying \(preset.name)")
        backUpCurrentDock()
        cancelTimedRevert()
        DockController.apply(.init(apps: layoutApps(for: preset),
                                   others: preset.others),
                             settings: preset.dockSettings)
        let quitOthers = preset.quitOthers || defaults.bool(forKey: "alwaysQuitOthers")
        if preset.launchApps || quitOthers || preset.hideOthers {
            let urls = DockController.appURLs(in: preset.apps)
            if preset.launchApps { DockController.launchApps(urls) }
            if quitOthers { DockController.quitApps(notIn: urls) }
            // Hide as well: quit is polite and skips apps with unsaved work.
            if preset.hideOthers { DockController.hideApps(notIn: urls) }
        }
        DockController.runLaunchItems(preset.launchItems)
        if let wallpaper = preset.wallpaper {
            Self.setWallpaper(path: wallpaper)
        }
        if let appearance = preset.appearance {
            Self.setSystemAppearance(dark: appearance == "dark")
        }
        if let space = preset.space {
            Spaces.switchTo(space)
        }
        if let desktopIcons = preset.desktopIcons {
            let show = desktopIcons == "show"
            if show != DockController.desktopIconsVisible {
                DockController.setDesktopIconsVisible(show)
            }
        }
        lastAppliedID = preset.id
        defaults.set(preset.id, forKey: "lastAppliedPreset")
    }

    /// macOS appends running-but-unpinned apps right after the pinned
    /// section; an extra trailing spacer keeps them visually apart.
    private func layoutApps(for preset: Preset) -> [[String: Any]] {
        var apps = preset.apps
        if defaults.bool(forKey: "separateRunningApps") {
            while (apps.last?["tile-type"] as? String) == "spacer-tile" {
                apps.removeLast()
            }
            apps.append(DockController.makeSpacerTile())
        }
        return apps
    }

    /// Puts the Dock back to the preset's layout without launch items,
    /// quit/hide side effects, or history — for reverting outside edits.
    func reapplyLayout(_ preset: Preset) {
        DockController.apply(.init(apps: layoutApps(for: preset),
                                   others: preset.others),
                             settings: preset.dockSettings)
    }

    // MARK: - Scenes (wallpaper per preset)

    static func currentWallpaperPath() -> String? {
        guard let screen = NSScreen.main else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)?.path
    }

    static func setWallpaper(path: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return }
        for screen in NSScreen.screens {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen)
        }
    }

    /// One-time Automation permission prompt on first use ("Quay wants to
    /// control System Events") — the only way to flip appearance live.
    static func setSystemAppearance(dark: Bool) {
        let source = """
            tell application "System Events" to tell appearance preferences \
            to set dark mode to \(dark)
            """
        NSAppleScript(source: source)?.executeAndReturnError(nil)
    }

    // MARK: - Presentation Dock (timed apply, auto-revert)

    @Published private(set) var timedRevertAt: Date?
    private var revertTimer: Timer?

    func applyTemporarily(_ preset: Preset, minutes: Int) {
        apply(preset)   // backs up the previous Dock first (and cancels any timer)
        let deadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
        timedRevertAt = deadline
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.timedRevertAt = nil
                self?.revertTimer = nil
                self?.restorePreviousDock()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        revertTimer = timer
    }

    /// Keeps the applied preset; just stops the pending revert.
    func cancelTimedRevert() {
        revertTimer?.invalidate()
        revertTimer = nil
        timedRevertAt = nil
    }

    // MARK: - Previous-Dock backup (undo for apply)

    /// Lives OUTSIDE the Presets dir — anything *.plist in there loads as a preset.
    private var previousDockURL: URL {
        directory.deletingLastPathComponent().appendingPathComponent("PreviousDock.plist")
    }

    private func backUpCurrentDock() {
        let snap = DockController.snapshot()
        let dict: [String: Any] = ["persistent-apps": snap.apps,
                                   "persistent-others": snap.others,
                                   "savedAt": Date()]
        if let data = try? PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0) {
            try? data.write(to: previousDockURL, options: .atomic)
        }
    }

    var hasPreviousDock: Bool {
        FileManager.default.fileExists(atPath: previousDockURL.path)
    }

    func restorePreviousDock() {
        guard let data = try? Data(contentsOf: previousDockURL),
              let dict = try? PropertyListSerialization.propertyList(
                  from: data, format: nil) as? [String: Any] else { return }
        DockController.apply(.init(
            apps: dict["persistent-apps"] as? [[String: Any]] ?? [],
            others: dict["persistent-others"] as? [[String: Any]] ?? []))
        lastAppliedID = nil
        defaults.removeObject(forKey: "lastAppliedPreset")
    }

    // MARK: - Dock Time Machine (rolling history)

    struct HistoryEntry: Identifiable {
        let id: String       // filename stem
        let date: Date
        let reason: String
        let appCount: Int
        let url: URL
    }

    /// Also OUTSIDE the Presets dir, sibling History/ folder.
    private var historyDir: URL {
        directory.deletingLastPathComponent().appendingPathComponent("History")
    }

    private static let historyLimit = 60

    /// Snapshots the current Dock into history — skipped if identical to the
    /// newest entry so the timeline only shows real changes.
    func recordHistory(reason: String) {
        let snap = DockController.snapshot()
        if let newest = historyEntries().first,
           let newestDict = Self.readHistoryDict(newest.url),
           NSArray(array: newestDict["persistent-apps"] as? [[String: Any]] ?? [])
               .isEqual(to: snap.apps),
           NSArray(array: newestDict["persistent-others"] as? [[String: Any]] ?? [])
               .isEqual(to: snap.others) {
            return
        }
        try? FileManager.default.createDirectory(at: historyDir,
                                                 withIntermediateDirectories: true)
        let dict: [String: Any] = ["persistent-apps": snap.apps,
                                   "persistent-others": snap.others,
                                   "savedAt": Date(), "reason": reason]
        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0) else { return }
        let name = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8))"
        try? data.write(to: historyDir.appendingPathComponent("\(name).plist"),
                        options: .atomic)
        pruneHistory()
    }

    func historyEntries() -> [HistoryEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: historyDir, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "plist" }
            .compactMap { url -> HistoryEntry? in
                guard let dict = Self.readHistoryDict(url),
                      let date = dict["savedAt"] as? Date else { return nil }
                let apps = dict["persistent-apps"] as? [[String: Any]] ?? []
                return HistoryEntry(
                    id: url.deletingPathExtension().lastPathComponent,
                    date: date,
                    reason: dict["reason"] as? String ?? "Dock changed",
                    appCount: apps.filter {
                        ($0["tile-type"] as? String) == "file-tile" }.count,
                    url: url)
            }
            .sorted { $0.date > $1.date }
    }

    func restoreHistory(_ entry: HistoryEntry) {
        guard let dict = Self.readHistoryDict(entry.url) else { return }
        recordHistory(reason: "Before restoring \(entry.date.formatted(date: .omitted, time: .shortened))")
        DockController.apply(.init(
            apps: dict["persistent-apps"] as? [[String: Any]] ?? [],
            others: dict["persistent-others"] as? [[String: Any]] ?? []))
        lastAppliedID = nil
        defaults.removeObject(forKey: "lastAppliedPreset")
    }

    private func pruneHistory() {
        let entries = historyEntries()
        for stale in entries.dropFirst(Self.historyLimit) {
            try? FileManager.default.removeItem(at: stale.url)
        }
    }

    private static func readHistoryDict(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(
            from: data, format: nil)) as? [String: Any]
    }

    /// Called periodically: records organic Dock edits (drags, removals) that
    /// happen outside Quay.
    func recordOrganicChangeIfAny() {
        recordHistory(reason: "Dock edited")
    }

    // MARK: - Cycling (⌃⌥⌘0 / menu)

    func nextPreset() -> Preset? {
        guard !presets.isEmpty else { return nil }
        guard let currentIndex = presets.firstIndex(where: { $0.id == lastAppliedID })
        else { return presets.first }
        return presets[(currentIndex + 1) % presets.count]
    }

    @discardableResult
    func newEmptyPreset(named name: String) -> Preset {
        let preset = Preset(id: UUID().uuidString, name: name, savedAt: Date(),
                            apps: [], others: [])
        write(preset)
        load()
        return preset
    }

    @discardableResult
    func duplicate(_ preset: Preset) -> Preset {
        let copy = Preset(id: UUID().uuidString, name: preset.name + " Copy",
                          savedAt: Date(), apps: preset.apps, others: preset.others,
                          launchApps: preset.launchApps, quitOthers: preset.quitOthers,
                          hideOthers: preset.hideOthers,
                          calendarTrigger: preset.calendarTrigger,
                          hotkey: nil, dockSettings: preset.dockSettings,
                          emoji: preset.emoji, launchItems: preset.launchItems,
                          schedule: nil, triggerApps: preset.triggerApps,
                          wallpaper: preset.wallpaper,
                          displayTrigger: preset.displayTrigger,
                          wifiTrigger: preset.wifiTrigger,
                          powerTrigger: preset.powerTrigger,
                          appearance: preset.appearance,
                          space: preset.space,
                          desktopIcons: preset.desktopIcons)
        write(copy)
        load()
        return copy
    }

    // MARK: - Mutations

    /// Re-snapshot the current Dock into an existing preset (keeps behaviors).
    func update(_ preset: Preset) {
        mutate(preset) { p in
            let snap = DockController.snapshot()
            p.apps = snap.apps
            p.others = snap.others
            if p.dockSettings != nil { p.dockSettings = DockController.captureSettings() }
            p.savedAt = Date()
        }
    }

    func rename(_ preset: Preset, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != preset.name else { return }
        mutate(preset) { $0.name = trimmed }
    }

    func setLaunchApps(_ preset: Preset, _ on: Bool) {
        mutate(preset) { $0.launchApps = on }
    }

    func setQuitOthers(_ preset: Preset, _ on: Bool) {
        mutate(preset) { $0.quitOthers = on }
    }

    func setHideOthers(_ preset: Preset, _ on: Bool) {
        mutate(preset) { $0.hideOthers = on }
    }

    /// Assigns a recorded hotkey, stealing it from any other preset using it.
    func setHotkey(_ preset: Preset, _ combo: KeyCombo?) {
        if let combo,
           let holder = presets.first(where: { $0.hotkey == combo }),
           holder.id != preset.id {
            var h = holder
            h.hotkey = nil
            write(h)
        }
        mutate(preset) { $0.hotkey = combo }
    }

    /// Editor save: replaces the tile arrays (and editor-owned metadata).
    func replaceContent(_ preset: Preset,
                        apps: [[String: Any]], others: [[String: Any]],
                        emoji: String?, launchItems: [[String: Any]],
                        schedule: [String: Any]?,
                        triggerApps: [String] = [],
                        wallpaper: String? = nil,
                        displayTrigger: String? = nil,
                        wifiTrigger: String? = nil,
                        powerTrigger: String? = nil,
                        appearance: String? = nil,
                        space: Int? = nil,
                        desktopIcons: String? = nil,
                        calendarTrigger: Bool = false) {
        mutate(preset) { p in
            p.apps = apps
            p.others = others
            p.emoji = emoji
            p.launchItems = launchItems
            p.schedule = schedule
            p.triggerApps = triggerApps
            p.wallpaper = wallpaper
            p.displayTrigger = displayTrigger
            p.wifiTrigger = wifiTrigger
            p.powerTrigger = powerTrigger
            p.appearance = appearance
            p.space = space
            p.desktopIcons = desktopIcons
            p.calendarTrigger = calendarTrigger
            p.savedAt = Date()
        }
    }

    /// Finder drop on a card: append an app tile if it isn't already there.
    func addApp(_ url: URL, to preset: Preset) {
        let path = url.standardizedFileURL.path
        let existing = DockController.appURLs(in: preset.apps).map(\.path)
        guard !existing.contains(path) else { return }
        mutate(preset) { $0.apps.append(DockController.makeAppTile(url: url)) }
    }

    func captureDockSettings(_ preset: Preset) {
        mutate(preset) { $0.dockSettings = DockController.captureSettings() }
    }

    func removeDockSettings(_ preset: Preset) {
        mutate(preset) { $0.dockSettings = nil }
    }

    func delete(_ preset: Preset) {
        try? FileManager.default.removeItem(at: fileURL(preset.id))
        if lastAppliedID == preset.id {
            lastAppliedID = nil
            defaults.removeObject(forKey: "lastAppliedPreset")
        }
        load()
    }

    // MARK: - Import / export

    func export(_ preset: Preset, to url: URL) throws {
        try Self.serialize(preset).write(to: url, options: .atomic)
    }

    @discardableResult
    func importPreset(from url: URL) -> Preset? {
        guard var preset = Self.read(url) else { return nil }
        // New identity; hotkey and schedule are machine-local, so strip them.
        preset = Preset(id: UUID().uuidString, name: preset.name,
                        savedAt: preset.savedAt, apps: preset.apps,
                        others: preset.others, launchApps: preset.launchApps,
                        quitOthers: preset.quitOthers, hotkey: nil,
                        dockSettings: preset.dockSettings, emoji: preset.emoji,
                        launchItems: preset.launchItems, schedule: nil,
                        triggerApps: preset.triggerApps, wallpaper: preset.wallpaper)
        write(preset)
        load()
        return preset
    }

    // MARK: - Backup all / restore all

    func backupAll(to url: URL) throws {
        let dicts = try presets.map { preset -> [String: Any] in
            try PropertyListSerialization.propertyList(
                from: Self.serialize(preset), format: nil) as? [String: Any] ?? [:]
        }
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["quayBackup": 1, "presets": dicts],
            format: .binary, options: 0)
        try data.write(to: url, options: .atomic)
    }

    /// Merges backed-up presets in as new presets (never overwrites existing).
    @discardableResult
    func restoreAll(from url: URL) -> Int {
        guard let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(
                  from: data, format: nil) as? [String: Any],
              let dicts = dict["presets"] as? [[String: Any]] else { return 0 }
        var restored = 0
        for d in dicts {
            guard let plist = try? PropertyListSerialization.data(
                fromPropertyList: d, format: .binary, options: 0) else { continue }
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(UUID().uuidString).plist")
            defer { try? FileManager.default.removeItem(at: tempURL) }
            guard (try? plist.write(to: tempURL)) != nil else { continue }
            if importPreset(from: tempURL) != nil { restored += 1 }
        }
        return restored
    }

    // MARK: - Disk

    private func mutate(_ preset: Preset, _ change: (inout Preset) -> Void) {
        var p = preset
        change(&p)
        write(p)
        load()
    }

    private func fileURL(_ id: String) -> URL {
        directory.appendingPathComponent(id).appendingPathExtension("plist")
    }

    private static func serialize(_ preset: Preset) throws -> Data {
        var dict: [String: Any] = [
            "name": preset.name,
            "savedAt": preset.savedAt,
            "persistent-apps": preset.apps,
            "persistent-others": preset.others,
            "launchApps": preset.launchApps,
            "quitOthers": preset.quitOthers,
            "hideOthers": preset.hideOthers,
            "calendarTrigger": preset.calendarTrigger,
        ]
        if let hotkey = preset.hotkey { dict["hotkey"] = hotkey.dict }
        if let settings = preset.dockSettings { dict["dockSettings"] = settings }
        if let emoji = preset.emoji { dict["emoji"] = emoji }
        if !preset.launchItems.isEmpty { dict["launchItems"] = preset.launchItems }
        if let schedule = preset.schedule { dict["schedule"] = schedule }
        if !preset.triggerApps.isEmpty { dict["triggerApps"] = preset.triggerApps }
        if let wallpaper = preset.wallpaper { dict["wallpaper"] = wallpaper }
        if let displayTrigger = preset.displayTrigger {
            dict["displayTrigger"] = displayTrigger
        }
        if let wifiTrigger = preset.wifiTrigger {
            dict["wifiTrigger"] = wifiTrigger
        }
        if let powerTrigger = preset.powerTrigger {
            dict["powerTrigger"] = powerTrigger
        }
        if let appearance = preset.appearance {
            dict["appearance"] = appearance
        }
        if let space = preset.space {
            dict["space"] = space
        }
        if let desktopIcons = preset.desktopIcons {
            dict["desktopIcons"] = desktopIcons
        }
        return try PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0)
    }

    private func write(_ preset: Preset) {
        guard let data = try? Self.serialize(preset) else { return }
        try? data.write(to: fileURL(preset.id), options: .atomic)
    }

    private static func read(_ url: URL) -> Preset? {
        guard let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(
                  from: data, format: nil) as? [String: Any],
              let name = dict["name"] as? String else { return nil }
        return Preset(
            id: url.deletingPathExtension().lastPathComponent,
            name: name,
            savedAt: dict["savedAt"] as? Date ?? .distantPast,
            apps: dict["persistent-apps"] as? [[String: Any]] ?? [],
            others: dict["persistent-others"] as? [[String: Any]] ?? [],
            launchApps: dict["launchApps"] as? Bool ?? false,
            quitOthers: dict["quitOthers"] as? Bool ?? false,
            hideOthers: dict["hideOthers"] as? Bool ?? false,
            calendarTrigger: dict["calendarTrigger"] as? Bool ?? false,
            // Legacy presets stored a slot number; migrate to a recorded combo.
            hotkey: (dict["hotkey"] as? [String: Int]).flatMap(KeyCombo.init(dict:))
                ?? (dict["hotkeySlot"] as? Int).flatMap(KeyCombo.fromLegacySlot),
            dockSettings: dict["dockSettings"] as? [String: Any],
            emoji: dict["emoji"] as? String,
            launchItems: dict["launchItems"] as? [[String: Any]] ?? [],
            schedule: dict["schedule"] as? [String: Any],
            triggerApps: dict["triggerApps"] as? [String] ?? [],
            wallpaper: dict["wallpaper"] as? String,
            displayTrigger: dict["displayTrigger"] as? String,
            wifiTrigger: dict["wifiTrigger"] as? String,
            powerTrigger: dict["powerTrigger"] as? String,
            appearance: dict["appearance"] as? String,
            space: dict["space"] as? Int,
            desktopIcons: dict["desktopIcons"] as? String)
    }
}
