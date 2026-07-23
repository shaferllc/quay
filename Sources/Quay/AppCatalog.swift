import AppKit

// Installed applications, for the preset editor's picker.
@MainActor
final class AppCatalog: ObservableObject {
    @Published private(set) var apps: [URL] = []

    private static let roots: [URL] = {
        let fm = FileManager.default
        var roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/Applications/Setapp"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
        ]
        roots.append(fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
        return roots
    }()

    func scan() {
        var seen = Set<String>()
        var found: [URL] = []
        for root in Self.roots {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil,
                options: .skipsHiddenFiles)) ?? []
            for item in items where item.pathExtension == "app" {
                let path = item.standardizedFileURL.path
                if seen.insert(path).inserted { found.append(item) }
            }
        }
        apps = found.sorted {
            $0.deletingPathExtension().lastPathComponent
                .localizedCaseInsensitiveCompare(
                    $1.deletingPathExtension().lastPathComponent) == .orderedAscending
        }
    }

    func filtered(_ query: String) -> [URL] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        return apps.filter {
            $0.deletingPathExtension().lastPathComponent
                .localizedCaseInsensitiveContains(q)
        }
    }
}
