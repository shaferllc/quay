import AppKit

// Notices when the Dock is edited outside Quay (drag-out, drag-in, reorder)
// while a preset is active, and asks whether to keep the change, put the
// preset's layout back, or leave things as they are.
@MainActor
final class DockWatcher {
    static let shared = DockWatcher()
    private var timer: Timer?
    private var dismissedSignature: [String]?  // drift the user chose to keep

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in
            MainActor.assumeIsolated { DockWatcher.shared.check() }
        }
    }

    private func check() {
        let store = PresetStore.shared
        guard let id = store.lastAppliedID, let preset = store.preset(id: id)
        else { return }
        // Defeat CFPreferences' in-process cache — the Dock writes its domain
        // whenever the user drags tiles around.
        CFPreferencesAppSynchronize(DockController.domain as CFString)
        let snap = DockController.snapshot()
        let current = Self.signature(apps: snap.apps, others: snap.others)
        let expected = Self.signature(apps: preset.apps, others: preset.others)
        if current == expected {
            dismissedSignature = nil   // back in sync; arm future prompts
            return
        }
        if current == dismissedSignature { return }
        prompt(preset: preset, current: current)
    }

    private func prompt(preset: Preset, current: [String]) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Dock Changed Outside Quay"
        alert.informativeText = """
            The Dock no longer matches “\(preset.name)”. \
            Save the change into the preset, or put the preset back?
            """
        alert.addButton(withTitle: "Update Preset")
        alert.addButton(withTitle: "Reapply Preset")
        alert.addButton(withTitle: "Leave It")
        alert.window.level = .floating
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            PresetStore.shared.update(preset)
        case .alertSecondButtonReturn:
            PresetStore.shared.reapplyLayout(preset)
        default:
            dismissedSignature = current
        }
    }

    /// Order-sensitive layout fingerprint: tile paths with spacer markers,
    /// ignoring trailing spacers (the "gap before running apps" tile) and
    /// Dock-internal bookkeeping like GUIDs.
    static func signature(apps: [[String: Any]],
                          others: [[String: Any]]) -> [String] {
        var apps = apps
        while (apps.last?["tile-type"] as? String) == "spacer-tile" {
            apps.removeLast()
        }
        func key(_ tile: [String: Any]) -> String {
            if (tile["tile-type"] as? String) == "spacer-tile" { return "␣" }
            return IconProvider.path(forTile: tile) ?? "?"
        }
        return apps.map(key) + ["—"] + others.map(key)
    }
}
