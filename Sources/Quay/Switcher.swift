import AppKit
import SwiftUI

// The Switcher: a Spotlight-style palette (⌃⌥⌘Space) that fuzzy-searches
// Quay presets, Mission Control Spaces, every open window, and browser tabs.
// Presets apply, windows raise (Accessibility), tabs select (Automation),
// Spaces switch. Frecency nudges things you pick often toward the top.

struct SwitcherItem: Identifiable {
    enum Kind: String { case preset, space, window, tab, menubar }
    let id: String                     // stable key, also used for frecency
    let kind: Kind
    let title: String
    let subtitle: String
    let icon: NSImage?
    let perform: @MainActor () -> Void
}

// MARK: - Model

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var query = "" { didSet { refilter() } }
    @Published var results: [SwitcherItem] = []
    @Published var selection = 0

    private var all: [SwitcherItem] = []
    var includeTabs = true   // selftest turns this off: no Automation prompts
    private var uses: [String: Int] =
        (UserDefaults.standard.dictionary(forKey: "switcherUses") as? [String: Int]) ?? [:]
    private var tabLoadGeneration = 0

    func reload() {
        all = presetItems() + spaceItems() + windowItems() + menuBarItems()
        refilter()
        guard includeTabs else { return }
        tabLoadGeneration += 1
        let generation = tabLoadGeneration
        Task { [weak self] in
            let tabs = await Self.tabItems()
            guard let self, self.tabLoadGeneration == generation else { return }
            self.all += tabs
            self.refilter()
        }
    }

    /// Deterministic corpus for the selftest.
    func setItemsForTesting(_ items: [SwitcherItem]) {
        all = items
        refilter()
    }

    func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + delta + results.count) % results.count
    }

    func performSelected() {
        guard results.indices.contains(selection) else { return }
        let item = results[selection]
        uses[item.id, default: 0] += 1
        UserDefaults.standard.set(uses, forKey: "switcherUses")
        item.perform()
    }

    private func refilter() {
        let scored: [(SwitcherItem, Int)] = all.compactMap { item in
            let haystack = item.title + " " + item.subtitle
            guard let score = Self.fuzzyScore(query, haystack) else { return nil }
            return (item, score * 10 + min(uses[item.id] ?? 0, 30))
        }
        results = scored.sorted { $0.1 > $1.1 }.prefix(30).map(\.0)
        selection = 0
    }

    /// Subsequence match with streak and word-start bonuses; nil = no match.
    nonisolated static func fuzzyScore(_ query: String, _ candidate: String) -> Int? {
        let q = Array(query.lowercased().filter { !$0.isWhitespace })
        if q.isEmpty { return 0 }
        let c = Array(candidate.lowercased())
        var qi = 0, score = 0, streak = 0
        for (i, ch) in c.enumerated() where qi < q.count {
            if ch == q[qi] {
                qi += 1
                streak += 1
                let wordStart = i == 0 || !(c[i - 1].isLetter || c[i - 1].isNumber)
                score += 1 + streak * 2 + (wordStart ? 6 : 0)
            } else {
                streak = 0
            }
        }
        return qi == q.count ? score : nil
    }

    // MARK: Sources

    private func presetItems() -> [SwitcherItem] {
        PresetStore.shared.presets.map { preset in
            SwitcherItem(
                id: "preset:\(preset.id)",
                kind: .preset,
                title: preset.displayName,
                subtitle: "Dock preset · \(preset.appCount) apps",
                icon: MenuContent.iconStrip(for: preset)
            ) {
                PresetStore.shared.apply(preset)
            }
        }
    }

    private func spaceItems() -> [SwitcherItem] {
        guard Spaces.trusted else { return [] }
        return (1...9).map { n in
            SwitcherItem(
                id: "space:\(n)",
                kind: .space,
                title: "Space \(n)",
                subtitle: "Mission Control",
                icon: NSImage(systemSymbolName: "rectangle.on.rectangle",
                              accessibilityDescription: nil)
            ) {
                Spaces.switchTo(n)
            }
        }
    }

    private func windowItems() -> [SwitcherItem] {
        guard Spaces.trusted else {
            return [SwitcherItem(
                id: "hint:ax", kind: .window,
                title: "Grant Accessibility to search windows",
                subtitle: "System Settings → Privacy & Security → Accessibility",
                icon: NSImage(systemSymbolName: "macwindow",
                              accessibilityDescription: nil)
            ) {
                Spaces.ensureAccess()
            }]
        }
        var items: [SwitcherItem] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular
            && app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, "AXWindows" as CFString,
                                                &value) == .success,
                  let windows = value as? [AXUIElement] else { continue }
            let appName = app.localizedName ?? "App"
            for (index, window) in windows.enumerated() {
                var titleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(window, "AXTitle" as CFString, &titleRef)
                guard let title = titleRef as? String, !title.isEmpty else { continue }
                items.append(SwitcherItem(
                    id: "win:\(app.bundleIdentifier ?? appName):\(index):\(title)",
                    kind: .window,
                    title: title,
                    subtitle: appName,
                    icon: app.icon
                ) {
                    AXUIElementPerformAction(window, "AXRaise" as CFString)
                    app.activate()
                })
            }
        }
        return items
    }

    /// Every app's status-bar icon, clickable from the keyboard — including
    /// ones the notch swallowed.
    private func menuBarItems() -> [SwitcherItem] {
        guard Spaces.trusted else { return [] }
        var items: [SwitcherItem] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy != .prohibited
            && app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            var extras: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, "AXExtrasMenuBar" as CFString,
                                                &extras) == .success,
                  let bar = extras else { continue }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(bar as! AXUIElement,
                                          "AXChildren" as CFString, &children)
            let appName = app.localizedName ?? "App"
            for (index, item) in ((children as? [AXUIElement]) ?? []).enumerated() {
                var titleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(item, "AXTitle" as CFString, &titleRef)
                var descRef: CFTypeRef?
                AXUIElementCopyAttributeValue(item, "AXDescription" as CFString, &descRef)
                let label = (titleRef as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? (descRef as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? appName
                items.append(SwitcherItem(
                    id: "status:\(app.bundleIdentifier ?? appName):\(index)",
                    kind: .menubar,
                    title: label,
                    subtitle: "Menu bar · \(appName)",
                    icon: app.icon
                ) {
                    AXUIElementPerformAction(item, "AXPress" as CFString)
                })
            }
        }
        return items
    }

    /// Browser tabs via osascript (runs off-main; Automation prompt per
    /// browser on first use). Only queries browsers that are running.
    nonisolated private static func tabItems() async -> [SwitcherItem] {
        let browsers: [(bundleID: String, style: String)] = [
            ("com.apple.Safari", "safari"),
            ("com.google.Chrome", "chrome"),
            ("com.brave.Browser", "chrome"),
            ("com.microsoft.edgemac", "chrome"),
            ("company.thebrowser.Browser", "chrome"),
            ("com.vivaldi.Vivaldi", "chrome"),
        ]
        let running = await MainActor.run {
            Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
        var items: [SwitcherItem] = []
        for browser in browsers where running.contains(browser.bundleID) {
            let nameExpr = browser.style == "safari" ? "name" : "title"
            let script = """
                set out to ""
                tell application id "\(browser.bundleID)"
                  repeat with w from 1 to count of windows
                    repeat with t from 1 to count of tabs of window w
                      set out to out & w & tab & t & tab \
                & (\(nameExpr) of tab t of window w) & linefeed
                    end repeat
                  end repeat
                end tell
                return out
                """
            guard let output = runOSAScript(script) else { continue }
            let appIcon = await MainActor.run {
                NSWorkspace.shared.runningApplications
                    .first { $0.bundleIdentifier == browser.bundleID }?.icon
            }
            for line in output.split(separator: "\n") {
                let parts = line.split(separator: "\t", maxSplits: 2)
                guard parts.count == 3, let w = Int(parts[0]), let t = Int(parts[1])
                else { continue }
                let title = String(parts[2])
                let bundleID = browser.bundleID
                let select = browser.style == "safari"
                    ? "tell application id \"\(bundleID)\"\n  tell window \(w) to set current tab to tab \(t)\n  activate\nend tell"
                    : "tell application id \"\(bundleID)\"\n  set active tab index of window \(w) to \(t)\n  activate\nend tell"
                items.append(SwitcherItem(
                    id: "tab:\(bundleID):\(title)",
                    kind: .tab,
                    title: title,
                    subtitle: "Tab · \(bundleID.split(separator: ".").last.map(String.init) ?? "browser")",
                    icon: appIcon
                ) {
                    Task.detached { _ = runOSAScript(select) }
                })
            }
        }
        return items
    }
}

/// Runs a script through /usr/bin/osascript (safe off the main thread,
/// unlike NSAppleScript). Returns stdout, or nil on error.
private func runOSAScript(_ script: String) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", script]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = Pipe()
    do {
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    } catch {
        return nil
    }
}

// MARK: - Panel

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class SwitcherController {
    static let shared = SwitcherController()
    private var panel: NSPanel?
    let model = SwitcherModel()
    private var monitor: Any?

    func toggle() {
        if panel?.isVisible == true { close() } else { show() }
    }

    func show() {
        if panel == nil {
            let p = KeyablePanel(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 420),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .floating
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: SwitcherView(model: model))
            panel = p
        }
        model.query = ""
        model.reload()
        if let screen = NSScreen.main, let panel {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: f.midX - panel.frame.width / 2,
                y: f.midY - panel.frame.height / 2 + f.height * 0.12))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let code = event.keyCode
                let shift = event.modifierFlags.contains(.shift)
                let handled = MainActor.assumeIsolated {
                    SwitcherController.shared.handleKey(code: code, shift: shift)
                }
                return handled ? nil : event
            }
        }
    }

    func close() {
        panel?.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// True = the key was consumed by the palette.
    private func handleKey(code: UInt16, shift: Bool) -> Bool {
        guard panel?.isVisible == true, panel?.isKeyWindow == true else { return false }
        switch code {
        case 53:   // esc
            close()
            return true
        case 125:  // down
            model.moveSelection(1)
            return true
        case 126:  // up
            model.moveSelection(-1)
            return true
        case 48:   // tab
            model.moveSelection(shift ? -1 : 1)
            return true
        case 36, 76:  // return / keypad enter
            model.performSelected()
            close()
            return true
        default:
            return false
        }
    }
}

// MARK: - View

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search presets, windows, tabs, spaces…", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
            }
            .padding(14)
            Divider()
            if model.results.isEmpty {
                Text("No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) {
                                index, item in
                                row(item, selected: index == model.selection)
                                    .id(index)
                                    .onTapGesture {
                                        model.selection = index
                                        model.performSelected()
                                        SwitcherController.shared.close()
                                    }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: model.selection) { _, new in
                        proxy.scrollTo(new)
                    }
                }
            }
        }
        .frame(width: 580, height: 420)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(Color.primary.opacity(0.12)))
        .onAppear { searchFocused = true }
    }

    private func row(_ item: SwitcherItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            if let icon = item.icon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: item.kind == .preset ? 90 : 24, maxHeight: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(item.kind.rawValue)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(selected ? Color.accentColor.opacity(0.22) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
}
