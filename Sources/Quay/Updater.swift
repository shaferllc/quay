import SwiftUI
import Sparkle

/// Wraps Sparkle's standard updater (same pattern as Capstan's Updater.swift).
/// Reads SUFeedURL / SUPublicEDKey from Info.plist (set in make-app.sh).
///
/// The updater stays dormant at launch and starts after an idle delay, or
/// immediately when the user asks.
@MainActor
final class UpdaterController: ObservableObject {
    static let shared = UpdaterController()

    private let controller: SPUStandardUpdaterController
    private var started = false

    private init() {
        controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func scheduleStart() {
        guard !started else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(45))
            self.startIfNeeded()
        }
    }

    func checkForUpdates() {
        startIfNeeded()
        controller.updater.checkForUpdates()
    }

    private func startIfNeeded() {
        guard !started else { return }
        started = true
        controller.startUpdater()
    }
}
