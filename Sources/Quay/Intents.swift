import AppIntents

// Shortcuts integration: "Apply Dock Preset" as a native action, so Focus
// automations, time/location automations, Raycast, and Spotlight can switch
// Docks without the quay:// URL scheme.
//
// SwiftPM doesn't run Xcode's App Intents metadata pass — make-app.sh invokes
// appintentsmetadataprocessor to generate Metadata.appintents in the bundle.

struct PresetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dock Preset"
    static let defaultQuery = PresetQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct PresetQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [PresetEntity] {
        identifiers.compactMap { id in
            PresetStore.shared.preset(id: id)
                .map { PresetEntity(id: $0.id, name: $0.name) }
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [PresetEntity] {
        PresetStore.shared.presets.map { PresetEntity(id: $0.id, name: $0.name) }
    }
}

struct ApplyPresetIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Dock Preset"
    static let description = IntentDescription(
        "Switches the Dock to one of your Quay presets.")

    @Parameter(title: "Preset")
    var preset: PresetEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let match = PresetStore.shared.preset(id: preset.id) else {
            throw ApplyError.presetNotFound(preset.name)
        }
        PresetStore.shared.apply(match)
        return .result()
    }
}

// Surfaces "Apply <preset>" in Spotlight and Siri without opening Shortcuts.
// Spotlight learns the preset names via updateAppShortcutParameters(), called
// at launch and whenever the store reloads.
struct QuayShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ApplyPresetIntent(),
            phrases: [
                "Apply \(\.$preset) in \(.applicationName)",
                "Apply \(.applicationName) preset \(\.$preset)",
                "Switch \(.applicationName) Dock to \(\.$preset)",
            ],
            shortTitle: "Apply Dock Preset",
            systemImageName: "dock.rectangle")
    }
}

enum ApplyError: Error, CustomLocalizedStringResourceConvertible {
    case presetNotFound(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .presetNotFound(let name):
            return "No preset named “\(name)” — it may have been renamed or deleted."
        }
    }
}
