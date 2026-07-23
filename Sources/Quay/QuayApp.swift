import SwiftUI

// Principal class (Info.plist NSPrincipalClass). The Help menu item sends
// showHelp: up the responder chain to NSApplication, which asks NSHelpManager
// for a Help Book we don't ship ("Help isn't available for Quay"). Overriding
// here catches it no matter how often SwiftUI rebuilds the main menu.
@objc(QuayApplication)
final class QuayApplication: NSApplication {
    override func showHelp(_ sender: Any?) {
        HelpWindowController.show()
    }
}

@main
struct QuayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true

    init() {
        CLI.runIfRequested()   // --selftest / --list / --apply / --save exit here
    }

    var body: some Scene {
        MenuBarExtra("Quay", systemImage: "dock.rectangle",
                     isInserted: $showMenuBarIcon) {
            MenuContent()
                .environmentObject(PresetStore.shared)
        }
        // SwiftUI's default Help item calls NSHelpManager directly (we ship
        // no Help Book → "Help isn't available for Quay"); replace it.
        .commands {
            CommandGroup(replacing: .help) {
                Button("Quay Help") { HelpWindowController.show() }
                    .keyboardShortcut("?", modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // The menu bar icon can be hidden by menu bar managers (furl), so the
    // window must be reachable without it: launching or relaunching the app
    // (Spotlight, Launchpad, `open -a Quay`) opens Manage Presets.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = PresetStore.shared
        store.startObservingReloads()
        store.hotkeySync = {   // runs on every store reload
            HotKeyCenter.shared.sync(bindings: $0)
            QuayShortcuts.updateAppShortcutParameters()   // keep Spotlight fresh
        }
        HotKeyCenter.shared.onTrigger = { id in
            if id == "cycle" {
                if let next = store.nextPreset() { store.apply(next) }
            } else if id == "switcher" {
                SwitcherController.shared.toggle()
            } else if let preset = store.preset(id: id) {
                store.apply(preset)
            }
        }
        HotKeyCenter.shared.sync(bindings: store.hotkeyBindings)
        Scheduler.shared.start()
        UsageTracker.shared.start()
        SmartSwitch.shared.start()
        DockWatcher.shared.start()
        CalendarWatch.shared.start()
        store.recordHistory(reason: "Quay launched")
        UpdaterController.shared.scheduleStart()
        QuayShortcuts.updateAppShortcutParameters()   // Spotlight preset names
        ManageWindowController.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        ManageWindowController.show()
        return false
    }

    // quay://apply/Deep%20Work  or  quay://apply?name=Deep%20Work
    // Wire it to Apple Shortcuts ("Open URL") or a Focus automation.
    // Also: double-clicked .quaypreset files land here — import them.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL {
                if Self.isPresetFile(url),
                   let imported = PresetStore.shared.importPreset(from: url) {
                    ManageWindowController.show()
                    let alert = NSAlert()
                    alert.messageText = "Imported “\(imported.name)”"
                    alert.informativeText =
                        "The preset was added to your library. Apply it from the card."
                    alert.window.level = .floating
                    alert.runModal()
                }
                continue
            }
            guard let name = Self.presetName(fromURL: url) else { continue }
            if let preset = PresetStore.shared.preset(named: name) {
                PresetStore.shared.apply(preset)
            }
        }
    }

    nonisolated static func isPresetFile(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "quaypreset"
            || url.lastPathComponent.lowercased().hasSuffix(".quaypreset.plist")
    }

    nonisolated static func presetName(fromURL url: URL) -> String? {
        guard url.scheme?.lowercased() == "quay",
              url.host()?.lowercased() == "apply" else { return nil }
        if let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "name" })?.value,
           !query.isEmpty { return query }
        let path = url.path().removingPercentEncoding ?? url.path()
        let name = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return name.isEmpty ? nil : name
    }
}

// Headless command-line entry points; each exits without starting the UI.
@MainActor
enum CLI {
    static func runIfRequested() {
        let args = CommandLine.arguments
        if args.contains("--selftest") { SelfTest.run() }

        if args.contains("--list") {
            for p in PresetStore.shared.presets {
                let slot = p.hotkey.map { "  \($0.display)" } ?? ""
                print("\(p.name)  (\(p.appCount) apps, \(p.otherCount) folders)\(slot)")
            }
            exit(0)
        }
        if let name = value(after: "--apply", in: args) {
            guard let preset = PresetStore.shared.preset(named: name) else {
                FileHandle.standardError.write(Data("No preset named '\(name)'\n".utf8))
                exit(1)
            }
            PresetStore.shared.apply(preset)
            PresetStore.postReloadNotification()
            print("Applied '\(preset.name)'")
            exit(0)
        }
        if let name = value(after: "--save", in: args) {
            PresetStore.shared.saveCurrent(named: name)
            PresetStore.postReloadNotification()
            print("Saved '\(name)'")
            exit(0)
        }
        if args.contains("--starters") {
            let catalog = AppCatalog()
            catalog.scan()
            let created = StarterPresets.create(in: PresetStore.shared,
                                                installed: catalog.apps)
            PresetStore.postReloadNotification()
            print(created.isEmpty ? "No new starter presets."
                                  : "Created: \(created.joined(separator: ", "))")
            exit(0)
        }
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1)
        else { return nil }
        return args[i + 1]
    }
}

struct MenuContent: View {
    @EnvironmentObject var store: PresetStore

    /// First few app icons drawn side by side, sized for an NSMenuItem.
    @MainActor
    static func iconStrip(for preset: Preset) -> NSImage? {
        let icons = preset.apps.prefix(5).compactMap { IconProvider.icon(forTile: $0) }
        guard !icons.isEmpty else { return nil }
        let side: CGFloat = 16, gap: CGFloat = 2
        let size = NSSize(width: CGFloat(icons.count) * (side + gap) - gap,
                          height: side)
        let strip = NSImage(size: size)
        strip.lockFocus()
        for (i, icon) in icons.enumerated() {
            icon.draw(in: NSRect(x: CGFloat(i) * (side + gap), y: 0,
                                 width: side, height: side))
        }
        strip.unlockFocus()
        return strip
    }

    var body: some View {
        if store.presets.isEmpty {
            Text("No presets yet — save one below.")
        }
        ForEach(store.presets) { preset in
            Button {
                store.apply(preset)
            } label: {
                let key = preset.hotkey.map { "   \($0.display)" } ?? ""
                let active = preset.id == store.lastAppliedID ? "✓ " : ""
                // Mini-preview: the preset's first few app icons as the
                // menu item image, so you see what you're switching to.
                if let strip = Self.iconStrip(for: preset) {
                    Label {
                        Text(active + preset.displayName + key)
                    } icon: {
                        Image(nsImage: strip)
                    }
                } else if active.isEmpty {
                    Text(preset.displayName + key)
                } else {
                    Label(preset.displayName + key, systemImage: "checkmark")
                }
            }
        }
        if store.presets.count > 1 {
            Button("Next Preset   ⌃⌥⌘0") {
                if let next = store.nextPreset() { store.apply(next) }
            }
        }
        if let revertAt = store.timedRevertAt {
            let minutes = max(1, Int(revertAt.timeIntervalSinceNow / 60))
            Button("Reverting in \(minutes) min — Keep This Dock") {
                store.cancelTimedRevert()
            }
        }
        Divider()
        Button("Save Current Dock as Preset…") { promptAndSave(PresetStore.shared) }
        if store.hasPreviousDock {
            Button("Restore Previous Dock") { store.restorePreviousDock() }
        }
        Button("Manage Presets…") { ManageWindowController.show() }
        Divider()
        Button("Switcher   \(KeyCombo.switcher.display)") { SwitcherController.shared.show() }
        Button("Quay Help") { HelpWindowController.show() }
        Button("Check for Updates…") { UpdaterController.shared.checkForUpdates() }
        Button("Quit Quay") { NSApp.terminate(nil) }
    }
}

// NSAlert with a text field — lightweight enough for a menu bar app.
@MainActor
func promptAndSave(_ store: PresetStore) {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Save Dock Preset"
    alert.informativeText = "Snapshots the current Dock layout (apps, folders, spacers)."
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    field.placeholderString = "e.g. Deep Work, Design, Demo"
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    alert.window.level = .floating   // menu-bar apps may not win activation
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let name = field.stringValue.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return }
    store.saveCurrent(named: name)
}
