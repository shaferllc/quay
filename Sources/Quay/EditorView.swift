import SwiftUI
import UniformTypeIdentifiers

// The preset editor: compose a Dock without touching the live one.
// Left = the preset's tiles (reorder, remove, spacers, folders, Finder drops).
// Right = searchable catalog of installed apps.
// Bottom = emoji tag, launch items, schedule.

private struct DraftTile: Identifiable {
    let id = UUID()
    var tile: [String: Any]
    var isSpacer: Bool { (tile["tile-type"] as? String) == "spacer-tile" }
}

private struct DraftLaunchItem: Identifiable {
    let id = UUID()
    var app: String
    var target: String
    var args: String
}

struct EditorView: View {
    @EnvironmentObject var store: PresetStore
    @Environment(\.dismiss) private var dismiss
    let preset: Preset

    @StateObject private var catalog = AppCatalog()
    @State private var appTiles: [DraftTile] = []
    @State private var otherTiles: [DraftTile] = []
    @State private var launchItems: [DraftLaunchItem] = []
    @State private var emoji: String = ""
    @State private var name: String = ""
    @State private var search = ""
    @State private var scheduleOn = false
    @State private var scheduleTime = Calendar.current.date(
        bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var scheduleDays: Set<Int> = [2, 3, 4, 5, 6]  // weekdays
    @State private var hotkey: KeyCombo?
    @State private var triggerApps: [String] = []   // bundle ids
    @State private var displayTrigger: String?      // "connect"/"disconnect"
    @State private var wifiTrigger: String = ""     // SSID; empty = off
    @State private var powerTrigger: String?         // "battery"/"ac"
    @State private var calendarTrigger = false
    @State private var knownNetworks: [String] = []
    @State private var wallpaper: String?
    @State private var appearance: String?           // "light"/"dark"
    @State private var space: Int?                    // Mission Control Space 1-9
    @State private var desktopIcons: String?          // "show"/"hide"

    private var includedPaths: Set<String> {
        Set(appTiles.compactMap { IconProvider.path(forTile: $0.tile) })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                EmojiTagPicker(emoji: $emoji)
                    .help("Emoji tag shown on the card and in the menu")
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .help("Preset name — saved when you click Save")
                Spacer()
                HotkeyRecorder(combo: $hotkey)
                Text("\(appTiles.count) tiles")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)

            Divider()

            HSplitView {
                tilesPane
                    .frame(minWidth: 260, idealWidth: 300)
                catalogPane
                    .frame(minWidth: 240, idealWidth: 280)
            }

            Divider()
            launchItemsSection
            Divider()
            smartSwitchSection
            Divider()
            scheduleSection
            Divider()

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(12)
        }
        .frame(width: 640, height: 700)
        .onAppear { loadDraft() }
    }

    // MARK: - Panes

    private var tilesPane: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("IN THIS PRESET")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.top, 10)
            List {
                Section {
                    ForEach(appTiles) { draft in tileRow(draft, isApps: true) }
                        .onMove { appTiles.move(fromOffsets: $0, toOffset: $1) }
                } header: { Text("Apps") }
                Section {
                    ForEach(otherTiles) { draft in tileRow(draft, isApps: false) }
                        .onMove { otherTiles.move(fromOffsets: $0, toOffset: $1) }
                } header: { Text("Folders & Files") }
            }
            .listStyle(.inset)
            .dropDestination(for: URL.self) { urls, _ in
                addDropped(urls)
            }
            HStack(spacing: 8) {
                Button {
                    appTiles.append(DraftTile(tile: DockController.makeSpacerTile()))
                } label: { Label("Spacer", systemImage: "space") }
                Button {
                    addFolder()
                } label: { Label("Folder / File…", systemImage: "folder.badge.plus") }
                Spacer()
                Text("Drag apps here from Finder")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.bottom, 10)
        }
    }

    private func tileRow(_ draft: DraftTile, isApps: Bool) -> some View {
        HStack(spacing: 8) {
            if draft.isSpacer {
                Image(systemName: "space").foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                Text("Spacer").foregroundStyle(.secondary)
            } else {
                if let icon = IconProvider.icon(forTile: draft.tile) {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                }
                Text(DockController.label(for: draft.tile))
            }
            Spacer()
            if !isApps, (draft.tile["tile-type"] as? String) == "directory-tile" {
                folderOptionsMenu(draft)
            }
            Button {
                if isApps {
                    appTiles.removeAll { $0.id == draft.id }
                } else {
                    otherTiles.removeAll { $0.id == draft.id }
                }
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    // Dock folder tiles carry their own view settings; mirror the Dock's
    // right-click options so presets can pin e.g. Downloads as a grid.
    private func folderOptionsMenu(_ draft: DraftTile) -> some View {
        Menu {
            Picker("Display as", selection: folderOption(draft, "displayas", 0)) {
                Text("Stack").tag(0)
                Text("Folder").tag(1)
            }
            Picker("View content as", selection: folderOption(draft, "showas", 0)) {
                Text("Automatic").tag(0)
                Text("Fan").tag(1)
                Text("Grid").tag(2)
                Text("List").tag(3)
            }
            Picker("Sort by", selection: folderOption(draft, "arrangement", 1)) {
                Text("Name").tag(1)
                Text("Date Added").tag(2)
                Text("Date Modified").tag(3)
                Text("Date Created").tag(4)
                Text("Kind").tag(5)
            }
        } label: {
            Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Stack/folder display, view style, and sort order in the Dock")
    }

    private func folderOption(_ draft: DraftTile, _ key: String,
                              _ fallback: Int) -> Binding<Int> {
        Binding(
            get: {
                let data = draft.tile["tile-data"] as? [String: Any]
                return data?[key] as? Int ?? fallback
            },
            set: { value in
                guard let idx = otherTiles.firstIndex(where: { $0.id == draft.id })
                else { return }
                var data = otherTiles[idx].tile["tile-data"] as? [String: Any] ?? [:]
                data[key] = value
                otherTiles[idx].tile["tile-data"] = data
            })
    }

    private var catalogPane: some View {
        VStack(spacing: 6) {
            TextField("Search apps…", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 12).padding(.top, 10)
            List(catalog.filtered(search), id: \.self) { url in
                let included = includedPaths.contains(url.standardizedFileURL.path)
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable().frame(width: 20, height: 20)
                    Text(url.deletingPathExtension().lastPathComponent)
                    Spacer()
                    Button {
                        appTiles.append(DraftTile(
                            tile: DockController.makeAppTile(url: url)))
                    } label: {
                        Image(systemName: included ? "checkmark.circle" : "plus.circle")
                            .foregroundStyle(included ? .green : .accentColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(included)
                }
            }
            .listStyle(.inset)
        }
        .onAppear { catalog.scan() }
    }

    // MARK: - Launch items

    private var launchItemsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("ALSO OPEN ON APPLY")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text("— browser profiles, IDE projects…")
                    .font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Button {
                    addLaunchItem()
                } label: { Label("Add", systemImage: "plus") }
                .controlSize(.small)
            }
            ForEach($launchItems) { $item in
                HStack(spacing: 6) {
                    Text(URL(fileURLWithPath: item.app)
                        .deletingPathExtension().lastPathComponent)
                        .frame(width: 110, alignment: .leading)
                    TextField("Open file/folder (optional)", text: $item.target)
                        .textFieldStyle(.roundedBorder)
                    TextField("Arguments, e.g. --profile-directory=Work",
                              text: $item.args)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        launchItems.removeAll { $0.id == item.id }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .controlSize(.small)
                .font(.caption)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func addLaunchItem() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose the app to open when this preset is applied"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        launchItems.append(DraftLaunchItem(app: url.path, target: "", args: ""))
    }

    // MARK: - Smart Switch

    private var smartSwitchSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            smartSwitchAppsRow
            HStack(spacing: 8) {
                Picker("or when display:", selection: $displayTrigger) {
                    Text("—").tag(String?.none)
                    Text("connects").tag(String?.some("connect"))
                    Text("disconnects").tag(String?.some("disconnect"))
                }
                .fixedSize()
                .help("Auto-apply when an external display is plugged in or unplugged")
                Picker("or power:", selection: $powerTrigger) {
                    Text("—").tag(String?.none)
                    Text("battery").tag(String?.some("battery"))
                    Text("plugged in").tag(String?.some("ac"))
                }
                .fixedSize()
                .help("Auto-apply when the Mac switches to battery or AC power")
                Spacer()
            }
            .controlSize(.small)
            .font(.caption)
            HStack(spacing: 8) {
                Text("or on Wi-Fi:")
                TextField("network name", text: $wifiTrigger)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                    .help("Auto-apply when the Mac joins this network")
                Menu {
                    ForEach(knownNetworks, id: \.self) { ssid in
                        Button(ssid) { wifiTrigger = ssid }
                    }
                    if knownNetworks.isEmpty {
                        Text("No known networks — allow Location access")
                    }
                } label: {
                    Image(systemName: "wifi")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .onAppear { knownNetworks = SmartSwitch.knownNetworks() }
                .help("Pick from networks this Mac has joined")
                Button("Use Current") {
                    SmartSwitch.shared.ensureLocationAccess()
                    if let ssid = SmartSwitch.currentSSID {
                        wifiTrigger = ssid
                    }
                }
                .help("macOS requires Location access to read the network name — allow it if prompted, then click again")
                Toggle("or during calendar events", isOn: $calendarTrigger)
                    .toggleStyle(.checkbox)
                    .onChange(of: calendarTrigger) { _, on in
                        if on { CalendarWatch.shared.requestAccess() }
                    }
                    .help("Apply while a calendar event is running; the previous preset returns when it ends. Needs Calendar access.")
                Spacer()
            }
            .controlSize(.small)
            .font(.caption)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var smartSwitchAppsRow: some View {
        HStack(spacing: 8) {
            Text("SMART SWITCH")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text("auto-apply when one of these apps activates:")
                .font(.caption2).foregroundStyle(.tertiary)
            ForEach(triggerApps, id: \.self) { bundleID in
                HStack(spacing: 3) {
                    Text(appName(forBundleID: bundleID))
                    Button {
                        triggerApps.removeAll { $0 == bundleID }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .font(.caption)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.primary.opacity(0.07), in: Capsule())
            }
            Button {
                addTriggerApp()
            } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.plain)
            Spacer()
        }
    }

    private func appName(forBundleID bundleID: String) -> String {
        guard let url = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return url.deletingPathExtension().lastPathComponent
    }

    private func addTriggerApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Activating this app will apply the preset"
        guard panel.runModal() == .OK, let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier,
              !triggerApps.contains(bundleID) else { return }
        triggerApps.append(bundleID)
    }

    // MARK: - Schedule + wallpaper

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Toggle("Auto-apply", isOn: $scheduleOn)
                    .toggleStyle(.checkbox)
                    .fixedSize()
                DatePicker("at", selection: $scheduleTime,
                           displayedComponents: .hourAndMinute)
                    .disabled(!scheduleOn)
                ForEach(Array(zip(1...7, ["S", "M", "T", "W", "T", "F", "S"])),
                        id: \.0) { day, label in
                    Toggle(label, isOn: Binding(
                        get: { scheduleDays.contains(day) },
                        set: { on in
                            if on { scheduleDays.insert(day) }
                            else { scheduleDays.remove(day) }
                        }))
                    .toggleStyle(.button)
                    .controlSize(.mini)
                    .disabled(!scheduleOn)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                sceneRow
            }
        }
        .font(.caption)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    // Scenes: Space, appearance, and wallpaper carried by the preset.
    @ViewBuilder
    private var sceneRow: some View {
            Picker("Space:", selection: $space) {
                Text("—").tag(Int?.none)
                ForEach(1...9, id: \.self) { n in
                    Text("\(n)").tag(Int?.some(n))
                }
            }
            .fixedSize()
            .onChange(of: space) { _, new in
                if new != nil { Spaces.ensureAccess() }
            }
            .help("Applying this preset also jumps to this Mission Control Space (needs Accessibility permission)")
            Picker("Appearance:", selection: $appearance) {
                Text("—").tag(String?.none)
                Text("light").tag(String?.some("light"))
                Text("dark").tag(String?.some("dark"))
            }
            .fixedSize()
            .help("Applying this preset also switches the system light/dark appearance (one-time Automation permission)")
            Picker("Desktop icons:", selection: $desktopIcons) {
                Text("—").tag(String?.none)
                Text("show").tag(String?.some("show"))
                Text("hide").tag(String?.some("hide"))
            }
            .fixedSize()
            .help("Hide every Desktop icon for clean presentation/focus scenes (files stay in ~/Desktop; Finder restarts)")
            // Scenes: this preset can carry the desktop wallpaper too.
            if let wallpaper {
                HStack(spacing: 4) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: wallpaper))
                        .resizable().frame(width: 16, height: 16)
                    Text("Wallpaper")
                    Button {
                        self.wallpaper = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.primary.opacity(0.07), in: Capsule())
            } else {
                Button("Use Current Wallpaper") {
                    wallpaper = PresetStore.currentWallpaperPath()
                }
                .controlSize(.small)
                .help("Applying this preset will also set this desktop picture")
            }
            Spacer()
    }

    // MARK: - Draft I/O

    private func loadDraft() {
        name = preset.name
        appTiles = preset.apps.map { DraftTile(tile: $0) }
        otherTiles = preset.others.map { DraftTile(tile: $0) }
        emoji = preset.emoji ?? ""
        launchItems = preset.launchItems.map {
            DraftLaunchItem(app: $0["app"] as? String ?? "",
                            target: $0["target"] as? String ?? "",
                            args: $0["args"] as? String ?? "")
        }
        if let schedule = preset.schedule,
           let h = schedule["hour"] as? Int, let m = schedule["minute"] as? Int {
            scheduleOn = true
            scheduleTime = Calendar.current.date(
                bySettingHour: h, minute: m, second: 0, of: Date()) ?? scheduleTime
            scheduleDays = Set(schedule["weekdays"] as? [Int] ?? [])
        }
        hotkey = preset.hotkey
        triggerApps = preset.triggerApps
        wallpaper = preset.wallpaper
        appearance = preset.appearance
        space = preset.space
        desktopIcons = preset.desktopIcons
        displayTrigger = preset.displayTrigger
        wifiTrigger = preset.wifiTrigger ?? ""
        powerTrigger = preset.powerTrigger
        calendarTrigger = preset.calendarTrigger
    }

    @discardableResult
    private func addDropped(_ urls: [URL]) -> Bool {
        var added = false
        for url in urls {
            if url.pathExtension == "app" {
                guard !includedPaths.contains(url.standardizedFileURL.path) else { continue }
                appTiles.append(DraftTile(tile: DockController.makeAppTile(url: url)))
                added = true
            } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?
                        .isDirectory == true {
                otherTiles.append(DraftTile(tile: DockController.makeFolderTile(url: url)))
                added = true
            } else {
                // Plain documents pin in the Dock's right-hand section too.
                otherTiles.append(DraftTile(tile: DockController.makeFileTile(url: url)))
                added = true
            }
        }
        return added
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = "Choose a folder or file to pin next to the Trash"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            otherTiles.append(DraftTile(tile: DockController.makeFolderTile(url: url)))
        } else {
            otherTiles.append(DraftTile(tile: DockController.makeFileTile(url: url)))
        }
    }

    private func save() {
        let trimmedEmoji = emoji.trimmingCharacters(in: .whitespaces)
        let parts = Calendar.current.dateComponents(
            [.hour, .minute], from: scheduleTime)
        let schedule: [String: Any]? = scheduleOn && !scheduleDays.isEmpty
            ? ["hour": parts.hour ?? 9, "minute": parts.minute ?? 0,
               "weekdays": Array(scheduleDays).sorted()]
            : nil
        store.replaceContent(
            preset,
            apps: appTiles.map(\.tile),
            others: otherTiles.map(\.tile),
            emoji: trimmedEmoji.isEmpty ? nil : trimmedEmoji,
            launchItems: launchItems
                .filter { !$0.app.isEmpty }
                .map { ["app": $0.app, "target": $0.target, "args": $0.args] },
            schedule: schedule,
            triggerApps: triggerApps,
            wallpaper: wallpaper,
            displayTrigger: displayTrigger,
            wifiTrigger: wifiTrigger.trimmingCharacters(in: .whitespaces).isEmpty
                ? nil : wifiTrigger.trimmingCharacters(in: .whitespaces),
            powerTrigger: powerTrigger,
            appearance: appearance,
            space: space,
            desktopIcons: desktopIcons,
            calendarTrigger: calendarTrigger)
        if let saved = store.preset(id: preset.id) {
            store.rename(saved, to: name)    // no-op if empty or unchanged
            store.setHotkey(saved, hotkey)   // separate: enforces uniqueness
        }
        dismiss()
    }
}
