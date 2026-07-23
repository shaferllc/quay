import WidgetKit
import SwiftUI

// Desktop/Notification Center widget: one tap applies a preset. Buttons are
// Links firing quay://apply/… — the main app does the applying, so nothing
// privileged runs inside the sandboxed widget. Preset names are read from
// the app's presets folder via a read-only sandbox exception (see the
// entitlements in make-app.sh).

struct WidgetPreset: Identifiable {
    let id: String
    let name: String
    let emoji: String?
    var display: String { emoji.map { "\($0) \(name)" } ?? name }
    var url: URL {
        URL(string: "quay://apply?name="
            + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name))!
    }
}

/// The sandboxed home is a container; the entitlement exception is relative
/// to the real home, which getpwuid still reports.
func realHome() -> URL {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
        return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser
}

func loadPresets() -> [WidgetPreset] {
    let dir = realHome()
        .appendingPathComponent("Library/Application Support/Quay/Presets",
                                isDirectory: true)
    let files = (try? FileManager.default.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: nil)) ?? []
    return files
        .filter { $0.pathExtension == "plist" }
        .compactMap { url -> WidgetPreset? in
            guard let data = try? Data(contentsOf: url),
                  let dict = try? PropertyListSerialization.propertyList(
                      from: data, format: nil) as? [String: Any],
                  let name = dict["name"] as? String else { return nil }
            return WidgetPreset(id: url.deletingPathExtension().lastPathComponent,
                                name: name, emoji: dict["emoji"] as? String)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

struct PresetEntry: TimelineEntry {
    let date: Date
    let presets: [WidgetPreset]
}

struct PresetProvider: TimelineProvider {
    func placeholder(in context: Context) -> PresetEntry {
        PresetEntry(date: .now, presets: [
            WidgetPreset(id: "1", name: "Deep Work", emoji: "🧑‍💻"),
            WidgetPreset(id: "2", name: "Design", emoji: "🎨"),
            WidgetPreset(id: "3", name: "Personal", emoji: "🏠"),
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (PresetEntry) -> Void) {
        let presets = loadPresets()
        completion(PresetEntry(date: .now,
                               presets: presets.isEmpty
                                   ? placeholder(in: context).presets : presets))
    }

    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<PresetEntry>) -> Void) {
        let entry = PresetEntry(date: .now, presets: loadPresets())
        // Refresh every 30 minutes to pick up renamed/added presets.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: .now)!
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct QuayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PresetEntry

    private var limit: Int { family == .systemSmall ? 4 : 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Dock Presets")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            if entry.presets.isEmpty {
                Text("No presets yet —\nopen Quay to save one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(entry.presets.prefix(limit)) { preset in
                    Link(destination: preset.url) {
                        HStack {
                            Text(preset.display)
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.fill.tertiary,
                                    in: RoundedRectangle(cornerRadius: 7))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(.background, for: .widget)
    }
}

struct QuayPresetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuayPresets", provider: PresetProvider()) { entry in
            QuayWidgetView(entry: entry)
        }
        .configurationDisplayName("Dock Presets")
        .description("Apply a Quay Dock preset with one click.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct QuayWidgets: WidgetBundle {
    var body: some Widget {
        QuayPresetWidget()
    }
}
