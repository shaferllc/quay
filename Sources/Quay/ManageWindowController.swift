import AppKit
import SwiftUI

// Programmatic window (not a SwiftUI Window scene) so it can be opened from
// anywhere — the menu bar item, app reopen, or launch — even though the app
// is an LSUIElement with no Dock presence.
@MainActor
enum ManageWindowController {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let hosting = NSHostingController(
                rootView: ManageView().environmentObject(PresetStore.shared))
            let w = NSWindow(contentViewController: hosting)
            w.title = "Quay — Dock Presets"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 790, height: 520))
            w.isReleasedWhenClosed = false
            // Follow the user: appear on whatever Space they're currently on.
            w.collectionBehavior = [.moveToActiveSpace]
            w.center()
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    _ = NSApp.setActivationPolicy(.accessory)
                }
            }
            window = w
        }
        // Show a Dock icon while the window is open — the app is otherwise a
        // faceless menu-bar agent, which makes the window easy to lose behind
        // other apps (no Cmd-Tab entry). Reverted on window close above.
        NSApp.setActivationPolicy(.regular)
        // Cooperative activation (macOS 14+) often ignores menu-bar apps, and
        // a window stranded on another Space looks like "nothing happened" —
        // force the window front regardless of activation.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}
