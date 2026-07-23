import AppKit
import ApplicationServices

// Spaces (virtual desktops) have no public API; switching works by
// synthesizing the Mission Control shortcut ⌃<n>. Requires Accessibility
// permission and the "Switch to Desktop n" shortcuts enabled in
// System Settings → Keyboard → Shortcuts → Mission Control (macOS enables
// them automatically for Spaces that exist).
enum Spaces {
    /// Key codes for the number row, 1 through 9.
    private static let digitKeyCodes: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    static var trusted: Bool { AXIsProcessTrusted() }

    /// Prompts for Accessibility permission if not yet granted.
    static func ensureAccess() {
        guard !trusted else { return }
        // Literal spelling of kAXTrustedCheckOptionPrompt — the CF global is
        // not concurrency-safe to reference under Swift 6.
        AXIsProcessTrustedWithOptions(
            ["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func switchTo(_ space: Int) {
        guard (1...9).contains(space), trusted else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        let code = digitKeyCodes[space - 1]
        let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
        down?.flags = .maskControl
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        up?.flags = .maskControl
        up?.post(tap: .cghidEventTap)
    }
}
