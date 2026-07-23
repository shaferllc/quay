import Foundation

// Applies presets on their per-preset weekday/time schedules. A 20s timer is
// plenty: fire once within the scheduled minute, guarded so it fires once.
@MainActor
final class Scheduler {
    static let shared = Scheduler()

    private var timer: Timer?
    private var lastFiredKey: String?

    private init() {}

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { Scheduler.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var ticksSinceHistory = 0

    private func tick() {
        // Dock Time Machine: catch organic Dock edits every ~5 minutes.
        ticksSinceHistory += 1
        if ticksSinceHistory >= 15 {
            ticksSinceHistory = 0
            PresetStore.shared.recordOrganicChangeIfAny()
        }

        let now = Date()
        let parts = Calendar.current.dateComponents(
            [.weekday, .hour, .minute], from: now)
        guard let weekday = parts.weekday, let hour = parts.hour,
              let minute = parts.minute else { return }
        for preset in PresetStore.shared.presets {
            guard let schedule = preset.schedule,
                  Self.matches(schedule, weekday: weekday, hour: hour, minute: minute)
            else { continue }
            let key = "\(preset.id)-\(hour):\(minute)"
            guard key != lastFiredKey else { continue }
            lastFiredKey = key
            PresetStore.shared.apply(preset)
        }
    }

    /// weekday is Calendar's 1=Sunday…7=Saturday.
    nonisolated static func matches(_ schedule: [String: Any],
                                    weekday: Int, hour: Int, minute: Int) -> Bool {
        guard let h = schedule["hour"] as? Int,
              let m = schedule["minute"] as? Int,
              let days = schedule["weekdays"] as? [Int] else { return false }
        return h == hour && m == minute && days.contains(weekday)
    }
}
