import SwiftUI

// Dock Doctor: compares your CURRENT Dock against real app usage (tracked
// via activation notifications) and offers one-click fixes.
struct DoctorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var deadWeight: [(path: String, name: String)] = []
    @State private var missing: [(bundleID: String, path: String, name: String, count: Int)] = []
    @State private var scanned = false

    private static let windowDays = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "stethoscope")
                    .font(.title2).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dock Doctor").font(.title3.bold())
                    Text("Your current Dock vs. what you actually use (last \(Self.windowDays) days).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !scanned {
                ProgressView().frame(maxWidth: .infinity)
            } else if deadWeight.isEmpty && missing.isEmpty {
                Label("Clean bill of health — your Dock matches how you work.",
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !deadWeight.isEmpty {
                            Text("DEAD WEIGHT — in your Dock, never opened")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(deadWeight, id: \.path) { app in
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                        .resizable().frame(width: 22, height: 22)
                                    Text(app.name)
                                    Spacer()
                                    Button("Remove from Dock") { remove(app.path) }
                                        .controlSize(.small)
                                }
                            }
                        }
                        if !missing.isEmpty {
                            Text("MISSING — heavily used, but not in your Dock")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, deadWeight.isEmpty ? 0 : 6)
                            ForEach(missing, id: \.bundleID) { app in
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                        .resizable().frame(width: 22, height: 22)
                                    Text(app.name)
                                    Text("\(app.count) opens")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Add to Dock") { add(app.path) }
                                        .controlSize(.small)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if let since = UsageTracker.shared.trackingSince {
                Text("Tracking app usage since \(since.formatted(date: .abbreviated, time: .omitted)). The longer Quay runs, the smarter this gets.")
                    .font(.caption2).foregroundStyle(.tertiary)
            } else {
                Text("Quay just started tracking usage — check back in a day or two.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 460, height: 420)
        .onAppear { scan() }
    }

    // MARK: - Analysis

    private func scan() {
        let tracker = UsageTracker.shared
        let snap = DockController.snapshot()
        let dockPaths = DockController.appURLs(in: snap.apps).map(\.path)
        let dockBundleIDs = Set(dockPaths.compactMap {
            Bundle(path: $0)?.bundleIdentifier
        })

        deadWeight = dockPaths.compactMap { path in
            guard let bundleID = Bundle(path: path)?.bundleIdentifier,
                  bundleID != "com.apple.finder",
                  tracker.usage(of: bundleID, withinDays: Self.windowDays) == 0,
                  tracker.trackingSince != nil
            else { return nil }
            return (path, URL(fileURLWithPath: path)
                .deletingPathExtension().lastPathComponent)
        }

        missing = tracker.topUsed(withinDays: Self.windowDays)
            .filter { !dockBundleIDs.contains($0) }
            .compactMap { bundleID in
                guard let url = NSWorkspace.shared
                    .urlForApplication(withBundleIdentifier: bundleID),
                      bundleID != Bundle.main.bundleIdentifier,
                      bundleID != "com.apple.finder" else { return nil }
                let count = tracker.usage(of: bundleID, withinDays: Self.windowDays)
                guard count >= 3 else { return nil }
                return (bundleID, url.path,
                        url.deletingPathExtension().lastPathComponent, count)
            }
            .prefix(6).map { $0 }
        scanned = true
    }

    // MARK: - One-click fixes (operate on the LIVE Dock)

    private func remove(_ path: String) {
        var snap = DockController.snapshot()
        snap.apps.removeAll { IconProvider.path(forTile: $0) == path }
        PresetStore.shared.recordHistory(reason: "Dock Doctor removal")
        DockController.apply(snap)
        scan()
    }

    private func add(_ path: String) {
        var snap = DockController.snapshot()
        snap.apps.append(DockController.makeAppTile(url: URL(fileURLWithPath: path)))
        PresetStore.shared.recordHistory(reason: "Dock Doctor addition")
        DockController.apply(snap)
        scan()
    }
}
