import EventKit

// Meeting mode: applies a preset while a (non-all-day) calendar event is
// running and puts the previous preset back when the event ends. Checked
// once a minute; needs Calendar full access (prompted when the trigger is
// first enabled in the editor).
@MainActor
final class CalendarWatch {
    static let shared = CalendarWatch()
    private let events = EKEventStore()
    private var timer: Timer?
    private var revertToID: String?   // preset that was active before the event
    private var appliedID: String?    // calendar preset we auto-applied

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { CalendarWatch.shared.check() }
        }
    }

    func requestAccess() {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            events.requestFullAccessToEvents { _, _ in }
        }
    }

    private var inEvent: Bool {
        let now = Date()
        let predicate = events.predicateForEvents(
            withStart: now, end: now.addingTimeInterval(1), calendars: nil)
        return events.events(matching: predicate).contains { !$0.isAllDay }
    }

    private func check() {
        let store = PresetStore.shared
        guard let preset = store.presets.first(where: { $0.calendarTrigger }),
              EKEventStore.authorizationStatus(for: .event) == .fullAccess
        else { return }
        let running = inEvent
        if running, store.lastAppliedID != preset.id {
            revertToID = store.lastAppliedID
            appliedID = preset.id
            store.apply(preset)
        } else if !running, let applied = appliedID {
            appliedID = nil
            // Revert only if the user hasn't switched away themselves.
            if store.lastAppliedID == applied,
               let prev = revertToID, let previous = store.preset(id: prev) {
                store.apply(previous)
            }
            revertToID = nil
        }
    }
}
