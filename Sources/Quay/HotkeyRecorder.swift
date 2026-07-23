import SwiftUI
import AppKit

// Press-to-record hotkey field. Click, press any modifier+key combo, done.
// Esc cancels, Delete clears.
struct HotkeyRecorder: View {
    @Binding var combo: KeyCombo?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stopRecording() : startRecording()
        } label: {
            Text(recording ? "Press keys…" : (combo?.display ?? "Record Hotkey"))
                .font(.callout.monospaced())
                .frame(minWidth: 110)
        }
        .buttonStyle(.bordered)
        .tint(recording ? .orange : nil)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            defer { stopRecording() }
            if event.keyCode == 53 { return nil }          // Esc: cancel
            if event.keyCode == 51 || event.keyCode == 117 {  // Delete: clear
                combo = nil
                return nil
            }
            if let recorded = KeyCombo(event: event) {
                combo = recorded
            }
            return nil   // swallow the keystroke
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
