import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

extension UTType {
    /// Declared in Info.plist so Finder opens .quaypreset files with Quay.
    static let quayPreset = UTType(exportedAs: "com.tomshafer.quay.preset",
                                   conformingTo: .propertyList)
}

private extension Color {
    static let quayDeep = Color(red: 0.03, green: 0.15, blue: 0.30)
    static let quaySea  = Color(red: 0.05, green: 0.36, blue: 0.55)
    static let quayTeal = Color(red: 0.15, green: 0.65, blue: 0.72)
}

struct ManageView: View {
    @EnvironmentObject var store: PresetStore
    @State private var editing: Preset?
    @State private var showOnboarding = false
    @AppStorage("didOnboard") private var didOnboard = false

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(editing: $editing)
            if store.presets.isEmpty {
                EmptyState()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 290, maximum: 420),
                                                 spacing: 14)],
                              spacing: 14) {
                        ForEach(store.presets) { preset in
                            PresetCard(preset: preset, editing: $editing)
                        }
                    }
                    .padding(16)
                }
            }
            FooterBar()
        }
        .frame(minWidth: 790, minHeight: 440)
        .tint(.quayTeal)
        .sheet(item: $editing) { preset in
            EditorView(preset: preset).environmentObject(store)
        }
        .sheet(isPresented: $showOnboarding) { OnboardingView() }
        .onAppear { if !didOnboard { showOnboarding = true } }
    }
}

// MARK: - Header

private struct HeaderBar: View {
    @EnvironmentObject var store: PresetStore
    @Binding var editing: Preset?
    @State private var locked = DockController.isLocked

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "dock.rectangle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 1) {
                Text("Quay").font(.title2.bold()).foregroundStyle(.white)
                Text("One Dock per workflow. Switch in a second.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Toggle(isOn: $locked) {
                Label("Lock Dock", systemImage: locked ? "lock.fill" : "lock.open")
            }
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .foregroundStyle(.white)
            .help("Prevents dragging items in/out, resizing, and the Dock moving between screens.")
            .onChange(of: locked) { _, on in DockController.setLocked(on) }
            Menu {
                Button("Save Current Dock as Preset…") { promptAndSave(store) }
                Button("New Empty Preset…") {
                    let preset = store.newEmptyPreset(named: "Untitled")
                    editing = preset
                }
                Button("From Your Most-Used Apps…") { createFromUsage() }
                Menu("From Your Schedule") {
                    Button("Morning (6–12)") {
                        createFromUsage(hours: 6..<12, name: "Morning", emoji: "🌅")
                    }
                    Button("Afternoon (12–18)") {
                        createFromUsage(hours: 12..<18, name: "Afternoon", emoji: "☀️")
                    }
                    Button("Evening (18–24)") {
                        createFromUsage(hours: 18..<24, name: "Evening", emoji: "🌙")
                    }
                }
                Divider()
                Button("Create Starter Presets") { createStarters() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("New Preset").fontWeight(.semibold)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(.white)
            .fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.quayTeal, in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            LinearGradient(colors: [.quaySea, .quayDeep],
                           startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    // Builds a preset from the apps the user actually activates the most
    // (UsageTracker has been recording since first launch — no permissions).
    private func createFromUsage(hours: Range<Int>? = nil,
                                 name: String = "Most Used",
                                 emoji: String = "⭐️") {
        let skip = ["com.apple.finder", Bundle.main.bundleIdentifier]
        let ranked = hours.map { UsageTracker.shared.topUsed(inHours: $0) }
            ?? UsageTracker.shared.topUsed()
        let urls = ranked
            .filter { !skip.contains($0) }
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .prefix(10)
        guard urls.count >= 3 else {
            let alert = NSAlert()
            alert.messageText = "Not Enough Usage Data Yet"
            alert.informativeText = """
                Quay learns which apps you actually use as you work. \
                Check back after a day or two of normal use.
                """
            alert.window.level = .floating
            alert.runModal()
            return
        }
        let preset = store.newEmptyPreset(named: name)
        store.replaceContent(
            preset,
            apps: urls.map { DockController.makeAppTile(url: $0) },
            others: [], emoji: emoji, launchItems: [], schedule: nil)
        editing = store.preset(id: preset.id)
    }

    // Scans installed apps and builds a preset per workflow (Dev, Design, …).
    private func createStarters() {
        let catalog = AppCatalog()
        catalog.scan()
        let created = StarterPresets.create(in: store, installed: catalog.apps)
        let alert = NSAlert()
        if created.isEmpty {
            alert.messageText = "No New Starter Presets"
            alert.informativeText = "Starter presets already exist, or too few recognizable apps were found for each workflow."
        } else {
            alert.messageText = "Created \(created.count) Starter Presets"
            alert.informativeText = created.joined(separator: "\n")
                + "\n\nBuilt from apps installed on this Mac. Edit any of them to taste."
        }
        alert.window.level = .floating
        alert.runModal()
    }
}

// MARK: - Cards

private struct PresetCard: View {
    @EnvironmentObject var store: PresetStore
    let preset: Preset
    @Binding var editing: Preset?
    @State private var name: String = ""

    private var isActive: Bool { preset.id == store.lastAppliedID }
    @State private var showPreview = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let emoji = preset.emoji { Text(emoji) }
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .onSubmit { store.rename(preset, to: name) }
                Spacer()
                if isActive {
                    Text("ACTIVE")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.quayTeal, in: Capsule())
                }
            }

            MiniDock(preset: preset)

            HStack(spacing: 6) {
                Chip(icon: "app.badge", text: "\(preset.appCount)")
                if preset.otherCount > 0 {
                    Chip(icon: "folder", text: "\(preset.otherCount)")
                }
                if let hotkey = preset.hotkey {
                    Chip(icon: "keyboard", text: hotkey.display)
                }
                if !preset.triggerApps.isEmpty {
                    Chip(icon: "bolt.fill", text: "smart")
                }
                if let trigger = preset.displayTrigger {
                    Chip(icon: "display",
                         text: trigger == "connect" ? "on connect" : "on unplug")
                }
                if let ssid = preset.wifiTrigger {
                    Chip(icon: "wifi", text: ssid)
                }
                if preset.calendarTrigger {
                    Chip(icon: "calendar", text: "meetings")
                }
                if let power = preset.powerTrigger {
                    Chip(icon: power == "battery" ? "battery.50percent" : "powerplug",
                         text: power == "battery" ? "on battery" : "on AC")
                }
                if preset.wallpaper != nil {
                    Chip(icon: "photo", text: "scene")
                }
                if let appearance = preset.appearance {
                    Chip(icon: appearance == "dark" ? "moon.fill" : "sun.max",
                         text: appearance)
                }
                if let space = preset.space {
                    Chip(icon: "rectangle.on.rectangle", text: "space \(space)")
                }
                if let desktopIcons = preset.desktopIcons {
                    Chip(icon: desktopIcons == "hide" ? "eye.slash" : "eye",
                         text: "desktop \(desktopIcons)")
                }
                if preset.dockSettings != nil {
                    Chip(icon: "slider.horizontal.3", text: "Dock settings")
                }
                if preset.launchApps { Chip(icon: "play.fill", text: "launches") }
                if preset.quitOthers { Chip(icon: "xmark.circle", text: "quits others") }
                if preset.hideOthers { Chip(icon: "eye.slash", text: "hides others") }
                if preset.schedule != nil { Chip(icon: "clock", text: "scheduled") }
                if !preset.launchItems.isEmpty {
                    Chip(icon: "arrow.up.forward.app", text: "\(preset.launchItems.count)")
                }
                Spacer()
            }

            HStack {
                Button {
                    store.apply(preset)
                } label: {
                    Label(isActive ? "Applied" : "Apply", systemImage: "dock.arrow.down.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isActive)
                // Linger on Apply → preview of exactly what would change.
                .onHover { hovering in
                    hoverTask?.cancel()
                    if hovering, !isActive {
                        hoverTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 600_000_000)
                            if !Task.isCancelled { showPreview = true }
                        }
                    } else {
                        showPreview = false
                    }
                }
                .popover(isPresented: $showPreview, arrowEdge: .bottom) {
                    ApplyPreviewView(preset: preset)
                }

                Button {
                    editing = preset
                } label: {
                    Image(systemName: "slider.horizontal.2.square")
                }
                .help("Edit tiles, launch items, schedule")

                CardMenu(preset: preset)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isActive ? Color.quayTeal.opacity(0.8) : Color.primary.opacity(0.08),
                              lineWidth: isActive ? 1.5 : 1))
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { $0.pathExtension == "app" }
            for url in apps { store.addApp(url, to: preset) }
            return !apps.isEmpty
        }
        .onAppear { name = preset.name }
        .onChange(of: preset.name) { _, new in name = new }
    }
}

/// What clicking Apply would actually do: tiles added and removed compared
/// to the live Dock, plus the preset's side effects. Kills apply-anxiety.
struct ApplyPreviewView: View {
    let preset: Preset

    var body: some View {
        let snap = DockController.snapshot()
        let currentTiles = snap.apps + snap.others
        let presetTiles = preset.apps + preset.others
        let currentPaths = Set(currentTiles.compactMap { IconProvider.path(forTile: $0) })
        let presetPaths = Set(presetTiles.compactMap { IconProvider.path(forTile: $0) })
        let added = presetTiles.filter {
            guard let p = IconProvider.path(forTile: $0) else { return false }
            return !currentPaths.contains(p)
        }
        let removed = currentTiles.filter {
            guard let p = IconProvider.path(forTile: $0) else { return false }
            return !presetPaths.contains(p)
        }

        VStack(alignment: .leading, spacing: 8) {
            if added.isEmpty && removed.isEmpty {
                Label("Dock already matches this layout", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
            if !added.isEmpty { diffRow("plus.circle.fill", .green, added) }
            if !removed.isEmpty { diffRow("minus.circle.fill", .red, removed) }
            let notes = sideEffects
            if !notes.isEmpty {
                Divider()
                ForEach(notes, id: \.self) { note in
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(minWidth: 200, maxWidth: 340)
    }

    private func diffRow(_ symbol: String, _ color: Color,
                         _ tiles: [[String: Any]]) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            ForEach(Array(tiles.prefix(9).enumerated()), id: \.offset) { _, tile in
                if let icon = IconProvider.icon(forTile: tile) {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                }
            }
            if tiles.count > 9 {
                Text("+\(tiles.count - 9)")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }

    private var sideEffects: [String] {
        var notes: [String] = []
        if preset.launchApps { notes.append("Launches the preset's apps") }
        if preset.quitOthers || UserDefaults.standard.bool(forKey: "alwaysQuitOthers") {
            notes.append("Quits other running apps")
        }
        if preset.hideOthers { notes.append("Hides other apps' windows") }
        if preset.wallpaper != nil { notes.append("Sets the wallpaper") }
        if let appearance = preset.appearance {
            notes.append("Switches to \(appearance) appearance")
        }
        if preset.dockSettings != nil { notes.append("Restores Dock size/behavior settings") }
        if !preset.launchItems.isEmpty {
            notes.append("Opens \(preset.launchItems.count) launch item(s)")
        }
        return notes
    }
}

/// The preset's Dock, in miniature: real Finder icons on a shelf.
private struct MiniDock: View {
    let preset: Preset
    private static let maxIcons = 11

    var body: some View {
        let tiles = Array((preset.apps + preset.others).prefix(Self.maxIcons))
        let overflow = preset.apps.count + preset.others.count - tiles.count
        // Horizontal scroll keeps the shelf's width flexible: a preset with
        // many tiles must never force its card wider than the grid column
        // (that made card widths and gaps uneven across rows).
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                    if let icon = IconProvider.icon(forTile: tile) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 24, height: 24)
                    } else {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.primary.opacity(0.15))
                            .frame(width: 3, height: 20)
                            .padding(.horizontal, 3)
                    }
                }
                if overflow > 0 {
                    Text("+\(overflow)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 2)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct Chip: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 8.5))
            Text(text).font(.caption2.weight(.medium))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }
}

private struct CardMenu: View {
    @EnvironmentObject var store: PresetStore
    let preset: Preset

    var body: some View {
        Menu {
            Toggle("Launch Apps on Apply", isOn: Binding(
                get: { preset.launchApps },
                set: { store.setLaunchApps(preset, $0) }))
            Toggle("Quit Other Apps on Apply", isOn: Binding(
                get: { preset.quitOthers },
                set: { store.setQuitOthers(preset, $0) }))
            Toggle("Hide Other Apps on Apply", isOn: Binding(
                get: { preset.hideOthers },
                set: { store.setHideOthers(preset, $0) }))
            Menu("Apply Temporarily") {
                Button("For 10 minutes") { store.applyTemporarily(preset, minutes: 10) }
                Button("For 30 minutes") { store.applyTemporarily(preset, minutes: 30) }
                Button("For 1 hour") { store.applyTemporarily(preset, minutes: 60) }
            }
            .help("Presentation mode: reverts to your previous Dock automatically")
            Divider()
            if preset.dockSettings == nil {
                Button("Capture Dock Settings (size, autohide…)") {
                    store.captureDockSettings(preset)
                }
            } else {
                Button("Remove Dock Settings") { store.removeDockSettings(preset) }
            }
            Button("Overwrite with Current Dock") { store.update(preset) }
            Button("Duplicate") { store.duplicate(preset) }
            Button("Export…") { exportPreset() }
            Divider()
            Button("Delete", role: .destructive) { store.delete(preset) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .frame(width: 30)
    }

    private func exportPreset() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.quayPreset]
        panel.nameFieldStringValue = "\(preset.name).quaypreset"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? store.export(preset, to: url)
    }
}

// MARK: - Empty state

private struct EmptyState: View {
    @EnvironmentObject var store: PresetStore

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "dock.rectangle")
                .font(.system(size: 42))
                .foregroundStyle(Color.quayTeal)
            Text("No Dock presets yet").font(.title3.weight(.semibold))
            Text("Arrange your Dock for one workflow — say, deep work —\nthen save it. Switch back any time in about a second.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                promptAndSave(store)
            } label: {
                Label("Save Current Dock", systemImage: "plus").fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Footer

private struct FooterBar: View {
    @EnvironmentObject var store: PresetStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @AppStorage("separateRunningApps") private var separateRunningApps = false
    @AppStorage("alwaysQuitOthers") private var alwaysQuitOthers = false
    @State private var switcherCombo: KeyCombo? = KeyCombo.switcher
    @State private var showDoctor = false
    @State private var showHistory = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    showDoctor = true
                } label: {
                    Label("Dock Doctor", systemImage: "stethoscope")
                        .foregroundStyle(.primary)
                }
                .controlSize(.small)
                Button {
                    showHistory = true
                } label: {
                    Label("Time Machine", systemImage: "clock.arrow.circlepath")
                        .foregroundStyle(.primary)
                }
                .controlSize(.small)
                if store.hasPreviousDock {
                    Button {
                        store.restorePreviousDock()
                    } label: {
                        Label("Previous Dock", systemImage: "arrow.uturn.backward")
                            .foregroundStyle(.primary)
                    }
                    .controlSize(.small)
                    .help("Puts the Dock back the way it was before the last apply")
                }
                Button {
                    HelpWindowController.show()
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                        .foregroundStyle(.primary)
                }
                .controlSize(.small)
                Spacer()
                Text("Switcher:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HotkeyRecorder(combo: $switcherCombo)
                    .controlSize(.small)
                    .help("Global hotkey for the Switcher palette (Delete while recording resets to ⌃⌥⌘Space)")
                    .onChange(of: switcherCombo) { _, new in
                        if let new {
                            UserDefaults.standard.set(new.dict, forKey: "switcherHotkey")
                        } else {
                            UserDefaults.standard.removeObject(forKey: "switcherHotkey")
                            switcherCombo = KeyCombo.switcher   // back to default
                        }
                        HotKeyCenter.shared.sync(bindings: store.hotkeyBindings)
                    }
            }
            HStack(spacing: 10) {
                Group {
                    Toggle("Launch at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, on in
                            try? on ? SMAppService.mainApp.register()
                                    : SMAppService.mainApp.unregister()
                        }
                    Toggle("Menu bar icon", isOn: $showMenuBarIcon)
                        .help("Hide the icon if a menu bar manager fights over it — relaunch Quay to reach this window")
                    Toggle("Gap before running apps", isOn: $separateRunningApps)
                        .help("Applying a preset adds a spacer after its tiles, so apps that are merely running sit apart. Takes effect on the next apply.")
                    Toggle("Quit others on apply", isOn: $alwaysQuitOthers)
                        .help("Every apply quits regular apps that aren't in the preset (politely — unsaved work is never lost). Per-preset ⋯ menu can enable this for single presets instead.")
                }
                .toggleStyle(.checkbox)
                .font(.caption)
                .fixedSize()
                Spacer()
                Menu {
                    Button("Import…") { importPreset() }
                    Button("Back Up All…") { backupAll() }
                    Button("Restore Backup…") { restoreBackup() }
                    Divider()
                    Toggle("Sync Presets via iCloud Drive", isOn: Binding(
                        get: { store.isCloudSynced },
                        set: { on in
                            if on, !PresetStore.cloudAvailable {
                                let alert = NSAlert()
                                alert.messageText = "iCloud Drive Not Available"
                                alert.informativeText = "Sign in to iCloud and enable iCloud Drive in System Settings first."
                                alert.window.level = .floating
                                alert.runModal()
                                return
                            }
                            store.setCloudSync(on)
                        }))
                } label: {
                    Label("Backups", systemImage: "externaldrive")
                        .foregroundStyle(.primary)
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .sheet(isPresented: $showDoctor) { DoctorView() }
        .sheet(isPresented: $showHistory) {
            HistoryView().environmentObject(store)
        }
    }

    private func importPreset() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.quayPreset, .propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.importPreset(from: url)
    }

    private func backupAll() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.propertyList]
        panel.nameFieldStringValue = "Quay Presets Backup.plist"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? store.backupAll(to: url)
    }

    private func restoreBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.restoreAll(from: url)
    }
}
