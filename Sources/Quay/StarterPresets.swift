import Foundation

// Generates workflow presets from apps actually installed on this Mac.
// A category becomes a preset only when enough of its apps exist here.
enum StarterPresets {
    struct Category {
        let name: String
        let emoji: String
        let apps: [String]   // lowercased app file names, no ".app"
    }

    static let minimumMatches = 3

    static let categories: [Category] = [
        Category(name: "Dev", emoji: "💻", apps: [
            "xcode", "visual studio code", "code", "cursor", "zed", "nova",
            "sublime text", "bbedit", "terminal", "iterm", "iterm2", "warp",
            "ghostty", "github desktop", "tower", "fork", "sourcetree",
            "capstan", "helm", "tableplus", "sequel ace", "dbngin", "postman",
            "insomnia", "rapidapi", "proxyman", "docker", "docker desktop",
            "orbstack", "utm", "parallels desktop",
        ]),
        Category(name: "Design", emoji: "🎨", apps: [
            "figma", "sketch", "adobe photoshop", "photoshop",
            "adobe illustrator", "illustrator", "affinity photo",
            "affinity designer", "affinity publisher", "pixelmator pro",
            "pixelmator pro creator studio", "canva", "framer", "principle",
            "zeplin", "blender", "snapyard", "abeam",
        ]),
        Category(name: "Web", emoji: "🌐", apps: [
            "safari", "google chrome", "chrome", "vivaldi", "arc", "firefox",
            "microsoft edge", "brave browser", "orion", "opera", "zen",
        ]),
        Category(name: "Chat", emoji: "💬", apps: [
            "mail", "messages", "slack", "discord", "zoom", "zoom.us",
            "microsoft teams", "telegram", "whatsapp", "signal", "spark",
            "spark desktop", "mimestream", "facetime",
        ]),
        Category(name: "Media", emoji: "🎵", apps: [
            "music", "spotify", "vlc", "iina", "photos", "podcasts", "tv",
            "final cut pro", "logic pro", "garageband", "screenflow", "obs",
            "audacity", "handbrake", "plex", "plexamp",
        ]),
        Category(name: "Writing", emoji: "✍️", apps: [
            "notes", "pages", "microsoft word", "obsidian", "notion", "bear",
            "ulysses", "ia writer", "craft", "drafts", "typora", "day one",
            "stow", "texts", "scrivener",
        ]),
        Category(name: "Productivity", emoji: "✅", apps: [
            "calendar", "reminders", "things", "things3", "todoist",
            "omnifocus", "fantastical", "numbers", "keynote",
            "microsoft excel", "microsoft powerpoint", "linear", "clickup",
            "trello", "asana", "notion calendar",
        ]),
    ]

    /// Which categories are viable given the installed apps, with their
    /// matched app URLs (in category order, so docks feel curated).
    static func matches(in installed: [URL]) -> [(category: Category, apps: [URL])] {
        let byName = Dictionary(grouping: installed) {
            $0.deletingPathExtension().lastPathComponent.lowercased()
        }
        return categories.compactMap { category in
            let found = category.apps.compactMap { byName[$0]?.first }
            guard found.count >= minimumMatches else { return nil }
            return (category, found)
        }
    }

    /// Creates the viable presets, skipping names that already exist.
    /// Keeps the user's current folder tiles (Downloads etc.) in each.
    @MainActor
    @discardableResult
    static func create(in store: PresetStore, installed: [URL]) -> [String] {
        let others = DockController.snapshot().others
        var created: [String] = []
        for (category, apps) in matches(in: installed) {
            guard store.preset(named: category.name) == nil else { continue }
            let preset = store.newEmptyPreset(named: category.name)
            store.replaceContent(
                preset,
                apps: apps.map { DockController.makeAppTile(url: $0) },
                others: others,
                emoji: category.emoji,
                launchItems: [], schedule: nil)
            created.append("\(category.emoji) \(category.name)")
        }
        return created
    }
}
