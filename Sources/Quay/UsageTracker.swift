import AppKit

// Records app activations (no permissions — NSWorkspace notifications) so
// Dock Doctor can tell which Dock apps are dead weight and which heavily-used
// apps are missing. Persisted to Application Support/Quay/usage.plist.
@MainActor
final class UsageTracker: ObservableObject {
    static let shared = UsageTracker()

    struct Record {
        var count: Int
        var last: Date
        var hours = [Int](repeating: 0, count: 24)  // activations per hour-of-day
    }

    private(set) var records: [String: Record] = [:]  // bundle id → record
    let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Quay/usage.plist")
        loadFromDisk()
    }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication,
                      let bundleID = app.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.record(bundleID) }
            }
    }

    func record(_ bundleID: String, at date: Date = Date()) {
        var r = records[bundleID] ?? Record(count: 0, last: date)
        r.count += 1
        r.last = date
        r.hours[Calendar.current.component(.hour, from: date)] += 1
        records[bundleID] = r
        saveToDisk()
    }

    func usage(of bundleID: String, withinDays days: Int = 14) -> Int {
        guard let r = records[bundleID],
              let cutoff = Calendar.current.date(byAdding: .day, value: -days,
                                                 to: Date()),
              r.last >= cutoff else { return 0 }
        return r.count
    }

    /// Bundle ids sorted by activation count, most used first.
    func topUsed(withinDays days: Int = 14) -> [String] {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days,
                                                 to: Date()) else { return [] }
        return records
            .filter { $0.value.last >= cutoff }
            .sorted { $0.value.count > $1.value.count }
            .map(\.key)
    }

    /// Bundle ids ranked by activations inside an hour-of-day block
    /// (e.g. 6..<12 = mornings) — feeds time-of-day preset suggestions.
    func topUsed(inHours hourRange: Range<Int>, withinDays days: Int = 30) -> [String] {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days,
                                                 to: Date()) else { return [] }
        return records
            .filter { $0.value.last >= cutoff }
            .map { entry in
                (key: entry.key,
                 score: hourRange.reduce(0) { $0 + entry.value.hours[$1] })
            }
            .filter { $0.score > 0 }
            .sorted { $0.score > $1.score }
            .map(\.key)
    }

    var trackingSince: Date? { records.values.map(\.last).min() }

    // MARK: - Disk

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? PropertyListSerialization.propertyList(
                  from: data, format: nil) as? [String: [String: Any]] else { return }
        records = dict.compactMapValues { v in
            guard let count = v["count"] as? Int,
                  let last = v["last"] as? Date else { return nil }
            var hours = v["hours"] as? [Int] ?? []
            if hours.count != 24 { hours = [Int](repeating: 0, count: 24) }
            return Record(count: count, last: last, hours: hours)
        }
    }

    private func saveToDisk() {
        let dict = records.mapValues {
            ["count": $0.count, "last": $0.last, "hours": $0.hours] as [String: Any]
        }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
