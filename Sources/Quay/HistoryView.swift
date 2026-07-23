import SwiftUI

// Dock Time Machine: rolling snapshots of every Dock state — before applies,
// Doctor fixes, and organic edits. Restore any point.
struct HistoryView: View {
    @EnvironmentObject var store: PresetStore
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [PresetStore.HistoryEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title2).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dock Time Machine").font(.title3.bold())
                    Text("Every Dock state Quay has seen. Restore any moment.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if entries.isEmpty {
                Text("No history yet — it builds up as you apply presets and edit your Dock.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            } else {
                List(entries) { entry in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.date.formatted(
                                date: .abbreviated, time: .shortened))
                                .font(.body.weight(.medium))
                            Text("\(entry.reason) · \(entry.appCount) apps")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore") {
                            store.restoreHistory(entry)
                            entries = store.historyEntries()
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 440, height: 420)
        .onAppear { entries = store.historyEntries() }
    }
}
