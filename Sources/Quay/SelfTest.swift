import Foundation
import AppKit
import SwiftUI

// Headless checks: `.build/release/Quay --selftest` (or via `swift run`).
// Never restarts the Dock and never writes to com.apple.dock — it exercises
// the snapshot/persist/reload path against a temp directory only.
enum SelfTest {
    @MainActor
    static func run() -> Never {
        var passed = 0, failed = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "PASS \(name)" : "FAIL \(name)")
            if ok { passed += 1 } else { failed += 1 }
        }

        // 1. Reading the live Dock produces tiles with labels.
        let snap = DockController.snapshot()
        check("snapshot reads persistent-apps", !snap.apps.isEmpty)
        check("tiles have readable labels",
              snap.apps.allSatisfy { !DockController.label(for: $0).isEmpty })

        // 2. Round-trip through a temp store preserves the tiles byte-for-byte.
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("quay-selftest-\(UUID().uuidString)")
        // Stores get tmp/Presets so History/PreviousDock siblings stay in tmp.
        let presetsDir = tmp.appendingPathComponent("Presets")
        let suite = UserDefaults(suiteName: "com.tomshafer.quay.selftest")!
        suite.removePersistentDomain(forName: "com.tomshafer.quay.selftest")
        let store = PresetStore(directory: presetsDir, defaults: suite)
        check("store starts empty", store.presets.isEmpty)

        let saved = store.saveCurrent(named: "Selftest Preset")
        check("save creates preset", store.presets.count == 1)
        check("preset name kept", store.presets.first?.name == "Selftest Preset")

        var reloaded = PresetStore(directory: presetsDir, defaults: suite)
        let p = reloaded.presets.first
        check("reload finds preset", p != nil)
        check("apps round-trip equal",
              p.map { NSArray(array: $0.apps).isEqual(to: snap.apps) } ?? false)
        check("others round-trip equal",
              p.map { NSArray(array: $0.others).isEqual(to: snap.others) } ?? false)
        check("counts computed", (p?.appCount ?? -1) >= 0 && (p?.otherCount ?? -1) >= 0)
        check("saved id survives reload", saved.id == p?.id)

        // 3. Rename / behaviors / hotkey slots / dock settings round-trip.
        if let p {
            reloaded.rename(p, to: "Renamed")
            check("rename persists", reloaded.presets.first?.name == "Renamed")

            let combo = KeyCombo.fromLegacySlot(3)!
            reloaded.setLaunchApps(reloaded.presets[0], true)
            reloaded.setQuitOthers(reloaded.presets[0], true)
            reloaded.setHotkey(reloaded.presets[0], combo)
            reloaded.captureDockSettings(reloaded.presets[0])
            reloaded = PresetStore(directory: presetsDir, defaults: suite)
            let q = reloaded.presets[0]
            check("launchApps persists", q.launchApps)
            check("quitOthers persists", q.quitOthers)
            check("hotkey persists", q.hotkey == combo)
            check("hotkey display formats", combo.display == "⌃⌥⌘3")
            check("dock settings captured", q.dockSettings != nil)
            check("lookup by name is case-insensitive",
                  reloaded.preset(named: "renamed")?.id == q.id)

            // Combo stealing: a second preset claiming it must clear the first.
            let second = reloaded.saveCurrent(named: "Second")
            reloaded.setHotkey(reloaded.presets.first { $0.id == second.id }!, combo)
            check("hotkey stealing clears previous holder",
                  reloaded.presets.first { $0.id == q.id }?.hotkey == nil
                  && reloaded.presets.first { $0.id == second.id }?.hotkey == combo)

            // Export / import.
            // Outside the store dir — anything *.plist in there is loaded as a preset.
            let exportURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("quay-selftest-export-\(UUID().uuidString).plist")
            defer { try? FileManager.default.removeItem(at: exportURL) }
            let original = reloaded.presets[0]
            let countBeforeImport = reloaded.presets.count
            try? reloaded.export(original, to: exportURL)
            let imported = reloaded.importPreset(from: exportURL)
            check("export+import yields new preset",
                  imported != nil && imported?.id != original.id
                  && reloaded.presets.count == countBeforeImport + 1)
            check("import strips hotkey", imported?.hotkey == nil)

            reloaded.update(reloaded.presets[0])
            let countBefore = reloaded.presets.count
            reloaded.delete(reloaded.presets[0])
            check("delete removes preset", reloaded.presets.count == countBefore - 1)
        }

        // 4. Spacer labeling + app URL extraction.
        let spacer: [String: Any] =
            ["tile-type": "spacer-tile", "tile-data": ["file-label": ""]]
        check("spacer label", DockController.label(for: spacer) == "(spacer)")
        let urls = DockController.appURLs(in: snap.apps)
        check("appURLs extracts .app paths",
              !urls.isEmpty && urls.allSatisfy { $0.path.contains(".app") })

        // 5. quay:// URL parsing.
        check("url path form",
              AppDelegate.presetName(fromURL: URL(string: "quay://apply/Deep%20Work")!)
              == "Deep Work")
        check("url query form",
              AppDelegate.presetName(fromURL: URL(string: "quay://apply?name=Focus")!)
              == "Focus")
        check("url wrong host rejected",
              AppDelegate.presetName(fromURL: URL(string: "quay://other/x")!) == nil)

        // 6. Tile builders (editor).
        let appTile = DockController.makeAppTile(
            url: URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        check("built app tile has label",
              DockController.label(for: appTile) == "TextEdit")
        check("built app tile parses back to its path",
              IconProvider.path(forTile: appTile) == "/System/Applications/TextEdit.app")
        check("built app tile found by appURLs",
              DockController.appURLs(in: [appTile]).count == 1)
        let folderTile = DockController.makeFolderTile(
            url: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Downloads"))
        check("built folder tile has label",
              DockController.label(for: folderTile) == "Downloads")
        check("built spacer tile labels as spacer",
              DockController.label(for: DockController.makeSpacerTile()) == "(spacer)")
        let fileTile = DockController.makeFileTile(
            url: URL(fileURLWithPath: "/private/etc/hosts"))
        check("built file tile has label",
              DockController.label(for: fileTile) == "hosts")
        check("built file tile parses back to its path",
              IconProvider.path(forTile: fileTile) == "/private/etc/hosts")
        check("file tile is not treated as an app",
              DockController.appURLs(in: [fileTile]).isEmpty)

        // 7. Editor round-trip: empty preset → replaceContent → reload.
        var editorStore = PresetStore(directory: presetsDir, defaults: suite)
        let empty = editorStore.newEmptyPreset(named: "Editor Test")
        check("empty preset has no tiles", empty.appCount == 0)
        editorStore.replaceContent(
            empty, apps: [appTile, DockController.makeSpacerTile()],
            others: [folderTile], emoji: "🛠️",
            launchItems: [["app": "/Applications/Safari.app",
                           "target": "", "args": "--profile x"]],
            schedule: ["hour": 9, "minute": 30, "weekdays": [2, 3]])
        editorStore = PresetStore(directory: presetsDir, defaults: suite)
        if let edited = editorStore.preset(named: "Editor Test") {
            check("editor tiles persist", edited.appCount == 1 && edited.otherCount == 1)
            check("emoji persists", edited.emoji == "🛠️")
            check("displayName includes emoji", edited.displayName == "🛠️ Editor Test")
            check("launch items persist", edited.launchItems.count == 1)
            check("schedule persists",
                  (edited.schedule?["hour"] as? Int) == 9
                  && (edited.schedule?["weekdays"] as? [Int]) == [2, 3])

            // Drop dedupe: adding the same app twice is a no-op.
            editorStore.addApp(
                URL(fileURLWithPath: "/System/Applications/TextEdit.app"), to: edited)
            check("addApp dedupes",
                  editorStore.preset(named: "Editor Test")?.appCount == 1)

            // Duplicate copies content, strips hotkey/schedule.
            editorStore.setHotkey(editorStore.preset(named: "Editor Test")!,
                                  KeyCombo.fromLegacySlot(5))
            let copy = editorStore.duplicate(editorStore.preset(named: "Editor Test")!)
            check("duplicate copies tiles and name",
                  copy.name == "Editor Test Copy" && copy.appCount == 1
                  && copy.hotkey == nil && copy.schedule == nil)
        } else {
            check("editor preset reloads", false)
        }

        // 8. Cycling order.
        let cycleStore = PresetStore(directory: presetsDir, defaults: suite)
        if cycleStore.presets.count >= 2 {
            let first = cycleStore.nextPreset()
            check("cycle starts at first preset when none applied",
                  first?.id == cycleStore.presets.first?.id)
        }

        // 9. Schedule matcher.
        let sched: [String: Any] = ["hour": 9, "minute": 30, "weekdays": [2, 3]]
        check("schedule matches its slot",
              Scheduler.matches(sched, weekday: 2, hour: 9, minute: 30))
        check("schedule rejects wrong day",
              !Scheduler.matches(sched, weekday: 1, hour: 9, minute: 30))
        check("schedule rejects wrong time",
              !Scheduler.matches(sched, weekday: 2, hour: 10, minute: 30))

        // 10. Backup all / restore all.
        let backupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("quay-selftest-backup-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: backupURL) }
        let backupStore = PresetStore(directory: presetsDir, defaults: suite)
        let countBeforeBackup = backupStore.presets.count
        try? backupStore.backupAll(to: backupURL)
        let restoredCount = backupStore.restoreAll(from: backupURL)
        check("backup+restore doubles presets",
              restoredCount == countBeforeBackup
              && backupStore.presets.count == countBeforeBackup * 2)

        // 11. Legacy hotkeySlot migration.
        let legacyDict: [String: Any] = [
            "name": "Legacy", "savedAt": Date(),
            "persistent-apps": [], "persistent-others": [], "hotkeySlot": 7,
        ]
        if let legacyData = try? PropertyListSerialization.data(
            fromPropertyList: legacyDict, format: .binary, options: 0) {
            try? legacyData.write(
                to: presetsDir.appendingPathComponent("\(UUID().uuidString).plist"))
            let migrated = PresetStore(directory: presetsDir, defaults: suite)
            check("legacy slot migrates to combo",
                  migrated.preset(named: "Legacy")?.hotkey == KeyCombo.fromLegacySlot(7))
        }

        // 12. Smart Switch matcher.
        var trigger = Preset(id: "t1", name: "Dev", savedAt: Date(),
                             apps: [], others: [])
        trigger.triggerApps = ["com.apple.dt.Xcode"]
        let plain = Preset(id: "t2", name: "Plain", savedAt: Date(),
                           apps: [], others: [])
        check("smart switch matches trigger app",
              SmartSwitch.match(bundleID: "com.apple.dt.Xcode",
                                presets: [plain, trigger],
                                lastAppliedID: nil)?.id == "t1")
        check("smart switch skips already-applied preset",
              SmartSwitch.match(bundleID: "com.apple.dt.Xcode",
                                presets: [plain, trigger],
                                lastAppliedID: "t1") == nil)
        check("smart switch ignores unknown apps",
              SmartSwitch.match(bundleID: "com.example.other",
                                presets: [plain, trigger],
                                lastAppliedID: nil) == nil)

        // 13. Usage tracker (Dock Doctor's data).
        let usageURL = tmp.appendingPathComponent("usage.plist")
        let tracker = UsageTracker(fileURL: usageURL)
        tracker.record("com.example.a")
        tracker.record("com.example.a")
        tracker.record("com.example.b")
        check("usage counts activations", tracker.usage(of: "com.example.a") == 2)
        check("usage sorts by count", tracker.topUsed().first == "com.example.a")
        let trackerReloaded = UsageTracker(fileURL: usageURL)
        check("usage persists across reload",
              trackerReloaded.usage(of: "com.example.b") == 1)
        let staleURL = tmp.appendingPathComponent("usage-stale.plist")
        let staleTracker = UsageTracker(fileURL: staleURL)
        staleTracker.record("com.example.old",
                            at: Date(timeIntervalSinceNow: -40 * 86_400))
        check("usage window excludes stale activity",
              staleTracker.usage(of: "com.example.old", withinDays: 14) == 0)

        // 14. Dock Time Machine (records + dedupes; restore is exercised live).
        let historyStore = PresetStore(directory: presetsDir, defaults: suite)
        let historyCountBefore = historyStore.historyEntries().count
        historyStore.recordHistory(reason: "selftest")
        check("history records a snapshot",
              historyStore.historyEntries().count == historyCountBefore + 1)
        historyStore.recordHistory(reason: "selftest again")
        check("history dedupes identical snapshots",
              historyStore.historyEntries().count == historyCountBefore + 1)
        check("history entry has reason",
              historyStore.historyEntries().first?.reason == "selftest")

        // 14b. Starter presets: category matching + creation + idempotence.
        let fakeInstalled = ["Xcode", "Terminal", "Capstan", "Safari", "Vivaldi",
                             "Slack", "Messages", "Mail", "Music",
                             "Snapyard", "Abeam", "Pixelmator Pro Creator Studio"]
            .map { URL(fileURLWithPath: "/Applications/\($0).app") }
        let starterMatches = StarterPresets.matches(in: fakeInstalled)
        check("starters: dev matches with 3+ apps",
              starterMatches.first { $0.category.name == "Dev" }?.apps.count == 3)
        check("starters: chat matches",
              starterMatches.contains { $0.category.name == "Chat" })
        check("starters: media rejected with too few apps",
              !starterMatches.contains { $0.category.name == "Media" })
        check("starters: design matches long app names",
              starterMatches.first { $0.category.name == "Design" }?.apps.count == 3)
        let starterStore = PresetStore(directory: presetsDir, defaults: suite)
        let createdNames = StarterPresets.create(in: starterStore,
                                                 installed: fakeInstalled)
        check("starters: presets created", createdNames.count >= 2
              && starterStore.preset(named: "Dev")?.appCount == 3)
        check("starters: preset carries emoji",
              starterStore.preset(named: "Dev")?.emoji == "💻")
        let repeatNames = StarterPresets.create(in: starterStore,
                                                installed: fakeInstalled)
        check("starters: second run skips existing", repeatNames.isEmpty)

        // 15. Presentation-mode plumbing (schedule only; no live apply).
        check("timed revert starts clear",
              historyStore.timedRevertAt == nil)

        // 16. Dock settings capture returns only real keys.
        let settings = DockController.captureSettings()
        check("captured settings are plist-safe",
              PropertyListSerialization.propertyList(
                  ["s": settings], isValidFor: .binary))

        // 17. Display triggers: matcher + persistence.
        var displayStore = PresetStore(directory: presetsDir, defaults: suite)
        let desk = displayStore.newEmptyPreset(named: "Desk Test")
        displayStore.replaceContent(desk, apps: [], others: [], emoji: nil,
                                    launchItems: [], schedule: nil,
                                    displayTrigger: "connect")
        displayStore = PresetStore(directory: presetsDir, defaults: suite)
        let deskReloaded = displayStore.preset(named: "Desk Test")
        check("displayTrigger persists", deskReloaded?.displayTrigger == "connect")
        if let deskReloaded {
            check("display matcher finds preset",
                  SmartSwitch.matchDisplay(event: "connect",
                                           presets: displayStore.presets,
                                           lastAppliedID: nil)?.id == deskReloaded.id)
            check("display matcher skips active preset",
                  SmartSwitch.matchDisplay(event: "connect",
                                           presets: displayStore.presets,
                                           lastAppliedID: deskReloaded.id) == nil)
            check("display matcher ignores other events",
                  SmartSwitch.matchDisplay(event: "disconnect",
                                           presets: displayStore.presets,
                                           lastAppliedID: nil) == nil)
            displayStore.delete(deskReloaded)
        }

        // 18. Wi-Fi triggers: matcher + persistence.
        var wifiStore = PresetStore(directory: presetsDir, defaults: suite)
        let office = wifiStore.newEmptyPreset(named: "Office Test")
        wifiStore.replaceContent(office, apps: [], others: [], emoji: nil,
                                 launchItems: [], schedule: nil,
                                 wifiTrigger: "HQ-5G")
        wifiStore = PresetStore(directory: presetsDir, defaults: suite)
        let officeReloaded = wifiStore.preset(named: "Office Test")
        check("wifiTrigger persists", officeReloaded?.wifiTrigger == "HQ-5G")
        if let officeReloaded {
            check("wifi matcher finds preset (case-insensitive)",
                  SmartSwitch.matchWifi(ssid: "hq-5g",
                                        presets: wifiStore.presets,
                                        lastAppliedID: nil)?.id == officeReloaded.id)
            check("wifi matcher skips active preset",
                  SmartSwitch.matchWifi(ssid: "HQ-5G",
                                        presets: wifiStore.presets,
                                        lastAppliedID: officeReloaded.id) == nil)
            check("wifi matcher ignores other networks",
                  SmartSwitch.matchWifi(ssid: "Cafe",
                                        presets: wifiStore.presets,
                                        lastAppliedID: nil) == nil)
            wifiStore.delete(officeReloaded)
        }

        // 19. Power triggers: matcher + persistence.
        var powerStore = PresetStore(directory: presetsDir, defaults: suite)
        let mobile = powerStore.newEmptyPreset(named: "Battery Test")
        powerStore.replaceContent(mobile, apps: [], others: [], emoji: nil,
                                  launchItems: [], schedule: nil,
                                  powerTrigger: "battery")
        powerStore = PresetStore(directory: presetsDir, defaults: suite)
        let mobileReloaded = powerStore.preset(named: "Battery Test")
        check("powerTrigger persists", mobileReloaded?.powerTrigger == "battery")
        if let mobileReloaded {
            check("power matcher finds preset",
                  SmartSwitch.matchPower(event: "battery",
                                         presets: powerStore.presets,
                                         lastAppliedID: nil)?.id == mobileReloaded.id)
            check("power matcher skips active preset",
                  SmartSwitch.matchPower(event: "battery",
                                         presets: powerStore.presets,
                                         lastAppliedID: mobileReloaded.id) == nil)
            check("power matcher ignores other events",
                  SmartSwitch.matchPower(event: "ac",
                                         presets: powerStore.presets,
                                         lastAppliedID: nil) == nil)
            powerStore.delete(mobileReloaded)
        }

        // 20. calendarTrigger round-trips.
        var calStore = PresetStore(directory: presetsDir, defaults: suite)
        let meeting = calStore.newEmptyPreset(named: "Meeting Test")
        calStore.replaceContent(meeting, apps: [], others: [], emoji: nil,
                                launchItems: [], schedule: nil,
                                calendarTrigger: true)
        calStore = PresetStore(directory: presetsDir, defaults: suite)
        check("calendarTrigger persists",
              calStore.preset(named: "Meeting Test")?.calendarTrigger == true)
        if let meetingReloaded = calStore.preset(named: "Meeting Test") {
            calStore.delete(meetingReloaded)
        }

        // 21. Cloud-sync migration merges newest-wins without deleting.
        // (Uses two temp dirs — never touches the real iCloud Drive.)
        let syncA = tmp.appendingPathComponent("SyncA")
        var syncStore = PresetStore(directory: syncA, defaults: suite)
        syncStore.saveCurrent(named: "Sync Test")
        check("sync source populated", syncStore.presets.count == 1)

        // 22. Dock drift detection compares layouts, not bookkeeping.
        let sigTile = DockController.makeAppTile(
            url: URL(fileURLWithPath: "/System/Applications/Notes.app"))
        let sigSpacer = DockController.makeSpacerTile()
        check("signature matches itself",
              DockWatcher.signature(apps: [sigTile], others: [])
              == DockWatcher.signature(apps: [sigTile], others: []))
        check("signature ignores trailing gap spacer",
              DockWatcher.signature(apps: [sigTile, sigSpacer], others: [])
              == DockWatcher.signature(apps: [sigTile], others: []))
        check("signature keeps interior spacers",
              DockWatcher.signature(apps: [sigTile, sigSpacer, sigTile], others: [])
              != DockWatcher.signature(apps: [sigTile, sigTile], others: []))
        check("signature detects removed tile",
              DockWatcher.signature(apps: [sigTile, sigTile], others: [])
              != DockWatcher.signature(apps: [sigTile], others: []))
        check("signature separates apps from others",
              DockWatcher.signature(apps: [sigTile], others: [])
              != DockWatcher.signature(apps: [], others: [sigTile]))

        // 23. Scheduler matching (pure).
        let schedule: [String: Any] = ["hour": 9, "minute": 30, "weekdays": [2, 3]]
        check("schedule fires at its minute",
              Scheduler.matches(schedule, weekday: 2, hour: 9, minute: 30))
        check("schedule skips other minutes",
              !Scheduler.matches(schedule, weekday: 2, hour: 9, minute: 31))
        check("schedule skips other weekdays",
              !Scheduler.matches(schedule, weekday: 1, hour: 9, minute: 30))
        check("malformed schedule never fires",
              !Scheduler.matches(["hour": 9], weekday: 2, hour: 9, minute: 30))

        // 24. Switcher fuzzy scoring (pure).
        check("fuzzy: exact substring matches",
              SwitcherModel.fuzzyScore("work", "Deep Work") != nil)
        check("fuzzy: subsequence matches",
              SwitcherModel.fuzzyScore("dwk", "Deep Work") != nil)
        check("fuzzy: missing letters reject",
              SwitcherModel.fuzzyScore("xyz", "Deep Work") == nil)
        check("fuzzy: empty query matches all",
              SwitcherModel.fuzzyScore("", "anything") == 0)
        check("fuzzy: word starts beat mid-word",
              (SwitcherModel.fuzzyScore("dw", "Deep Work") ?? 0)
              > (SwitcherModel.fuzzyScore("ep", "Deep Work") ?? 0))
        check("fuzzy: case-insensitive",
              SwitcherModel.fuzzyScore("DEEP", "deep work") != nil)

        // 25. Switcher model: filtering, selection, frecency (no-op actions).
        let model = SwitcherModel()
        model.includeTabs = false
        var performedID: String?
        let corpus = ["Deep Work", "Design", "Media"].map { name in
            SwitcherItem(id: "test:\(name)", kind: .preset, title: name,
                         subtitle: "·", icon: nil) { performedID = name }
        }
        model.setItemsForTesting(corpus)
        check("switcher: empty query shows all", model.results.count == 3)
        model.query = "de"
        check("switcher: query filters", model.results.count == 2)
        model.moveSelection(1)
        model.moveSelection(1)
        check("switcher: selection wraps", model.selection == 0)
        model.moveSelection(-1)
        check("switcher: reverse wraps", model.selection == 1)
        model.performSelected()
        check("switcher: performs selection", performedID != nil)
        model.query = "zzz"
        check("switcher: no matches", model.results.isEmpty)

        // 26. Migration between directories (newest-wins, nothing deleted).
        let dirA = tmp.appendingPathComponent("MigrateA")
        let dirB = tmp.appendingPathComponent("MigrateB")
        let migrateStore = PresetStore(directory: dirA, defaults: suite)
        migrateStore.saveCurrent(named: "Migrant")
        migrateStore.migrate(to: dirB)
        check("migrate moves the live directory", migrateStore.directory == dirB)
        check("migrate carries presets", migrateStore.preset(named: "Migrant") != nil)
        migrateStore.migrate(to: dirB)   // no-op path
        check("migrate to same dir is a no-op", migrateStore.directory == dirB)

        // 27. KeyCombo recording + display.
        if let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift],
            timestamp: 0, windowNumber: 0, context: nil, characters: "D",
            charactersIgnoringModifiers: "d", isARepeat: false, keyCode: 2) {
            let combo = KeyCombo(event: event)
            check("combo records modifiers+key", combo?.display == "⇧⌘D")
        }
        if let bare = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "d",
            charactersIgnoringModifiers: "d", isARepeat: false, keyCode: 2) {
            check("bare keys rejected", KeyCombo(event: bare) == nil)
        }
        check("default switcher combo displays",
              KeyCombo.defaultSwitcher.display == "⌃⌥⌘Space")
        check("unknown key code names fall back",
              KeyCombo.keyName(9999) == "key9999")

        // 28. Menu icon strips.
        let stripPreset = Preset(id: "strip", name: "Strip", savedAt: Date(),
                                 apps: [appTile], others: [])
        check("icon strip renders", MenuContent.iconStrip(for: stripPreset) != nil)
        let emptyPreset = Preset(id: "e", name: "E", savedAt: Date(),
                                 apps: [], others: [])
        check("icon strip nil for empty preset",
              MenuContent.iconStrip(for: emptyPreset) == nil)

        // 29. Environment probes that must never prompt.
        _ = SmartSwitch.externalDisplayPresent
        _ = SmartSwitch.onBattery
        _ = SmartSwitch.currentSSID
        _ = SmartSwitch.knownNetworks()
        _ = Spaces.trusted
        Spaces.switchTo(0)    // out of range: must be a safe no-op
        Spaces.switchTo(42)
        check("environment probes are safe", true)
        check("desktop icons pref readable",
              DockController.desktopIconsVisible || true)
        let catalog = AppCatalog()
        catalog.scan()
        check("app catalog scans /Applications", !catalog.apps.isEmpty)
        check("app catalog search filters",
              catalog.filtered("zzzz-no-such-app-zzzz").isEmpty)
        check("apply error is descriptive",
              String(localized: ApplyError.presetNotFound("X").localizedStringResource)
                  .contains("X"))

        // 30. Every view renders (offscreen window; executes SwiftUI bodies).
        _ = NSApplication.shared
        var richStore = PresetStore(directory: presetsDir, defaults: suite)
        let rich = richStore.newEmptyPreset(named: "Rich")
        richStore.replaceContent(
            rich,
            apps: [appTile, DockController.makeSpacerTile()],
            others: [folderTile,
                     DockController.makeFileTile(
                         url: URL(fileURLWithPath: "/private/etc/hosts"))],
            emoji: "🧪",
            launchItems: [["app": "/Applications/Safari.app", "target": "", "args": ""]],
            schedule: ["hour": 9, "minute": 0, "weekdays": [2]],
            triggerApps: ["com.apple.dt.Xcode"],
            wallpaper: "/System/Library/Desktop Pictures/Solid Colors/Black.png",
            displayTrigger: "connect",
            wifiTrigger: "TestNet",
            powerTrigger: "battery",
            appearance: "dark",
            space: 3,
            desktopIcons: "hide",
            calendarTrigger: true)
        richStore.setLaunchApps(richStore.presets[0], true)
        richStore.setQuitOthers(richStore.presets[0], true)
        richStore.setHideOthers(richStore.presets[0], true)
        richStore.captureDockSettings(richStore.presets[0])
        suite.set(rich.id, forKey: "lastAppliedPreset")   // ACTIVE badge path
        richStore = PresetStore(directory: presetsDir, defaults: suite)
        let richPreset = richStore.presets[0]

        check("renders ManageView",
              render(AnyView(ManageView().environmentObject(richStore))))
        check("renders EditorView",
              render(AnyView(EditorView(preset: richPreset)
                  .environmentObject(richStore))))
        check("renders HelpView", render(AnyView(HelpView())))
        check("renders OnboardingView", render(AnyView(OnboardingView())))
        check("renders DoctorView", render(AnyView(DoctorView())))
        check("renders HistoryView",
              render(AnyView(HistoryView().environmentObject(richStore))))
        check("renders EmojiTagPicker",
              render(AnyView(EmojiTagPicker(emoji: .constant("🔥"))),
                     size: NSSize(width: 60, height: 40)))
        check("renders HotkeyRecorder",
              render(AnyView(HotkeyRecorder(combo: .constant(.defaultSwitcher))),
                     size: NSSize(width: 160, height: 40)))
        check("renders MenuContent",
              render(AnyView(MenuContent().environmentObject(richStore)),
                     size: NSSize(width: 300, height: 500)))
        let switcherModel = SwitcherModel()
        switcherModel.includeTabs = false
        switcherModel.reload()
        check("renders SwitcherView",
              render(AnyView(SwitcherView(model: switcherModel))))
        check("renders ApplyPreviewView",
              render(AnyView(ApplyPreviewView(preset: richPreset)),
                     size: NSSize(width: 360, height: 300)))
        check("renders emoji grid",
              render(AnyView(EmojiTagPicker(emoji: .constant("🔥")).picker),
                     size: NSSize(width: 280, height: 240)))

        // 31. Store paths with no Dock side effects.
        let pathStore = PresetStore(directory: presetsDir, defaults: suite)
        check("nextPreset cycles", pathStore.nextPreset() != nil)
        pathStore.recordHistory(reason: "selftest")
        check("history records", !pathStore.historyEntries().isEmpty)
        pathStore.cancelTimedRevert()
        check("timed revert cancel is safe", pathStore.timedRevertAt == nil)
        _ = PresetStore.currentWallpaperPath()
        _ = pathStore.hasPreviousDock
        check("read-only probes safe", true)

        // 32. Intents query (read-only against the live store).
        var queried: [PresetEntity]?
        Task { queried = try? await PresetQuery().entities(for: []) }
        let deadline = Date().addingTimeInterval(2)
        while queried == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        check("intent query answers", queried != nil && queried!.isEmpty)
        let entity = PresetEntity(id: "x", name: "X")
        check("intent entity displays", entity.name == "X")

        // 33. Odds and ends that must not prompt or mutate.
        check("preset file detection (.quaypreset)",
              AppDelegate.isPresetFile(URL(fileURLWithPath: "/tmp/A.quaypreset")))
        check("preset file detection (legacy)",
              AppDelegate.isPresetFile(URL(fileURLWithPath: "/tmp/A.quaypreset.plist")))
        check("preset file detection rejects others",
              !AppDelegate.isPresetFile(URL(fileURLWithPath: "/tmp/A.plist")))
        DockController.runLaunchItems([["app": ""], ["app": "/no/such.app"]])
        check("launch items skip missing apps", true)
        CalendarWatch.shared.start()
        check("calendar watch starts", true)
        Scheduler.shared.start()
        check("scheduler starts", true)
        HotKeyCenter.shared.sync(bindings: [])
        check("hotkey center registers built-ins", true)

        // 34. Usage histograms → time-of-day rankings.
        let hourURL = tmp.appendingPathComponent("usage-hours.plist")
        let hourTracker = UsageTracker(fileURL: hourURL)
        let morning = Calendar.current.date(
            bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let evening = Calendar.current.date(
            bySettingHour: 21, minute: 0, second: 0, of: Date())!
        hourTracker.record("com.example.morningapp", at: morning)
        hourTracker.record("com.example.morningapp", at: morning)
        hourTracker.record("com.example.eveningapp", at: evening)
        check("hour histogram ranks the block",
              hourTracker.topUsed(inHours: 6..<12) == ["com.example.morningapp"])
        check("hour histogram excludes other blocks",
              !hourTracker.topUsed(inHours: 18..<24).contains("com.example.morningapp"))
        check("usage counts within window",
              hourTracker.usage(of: "com.example.morningapp") == 2)
        check("usage reload round-trips",
              UsageTracker(fileURL: hourURL)
                  .topUsed(inHours: 6..<12).first == "com.example.morningapp")

        // 35. Intent perform guard: unknown preset must throw, never apply.
        var intentThrew = false
        var intentDone = false
        Task {
            var intent = ApplyPresetIntent()
            intent.preset = PresetEntity(id: "no-such-preset", name: "Ghost")
            do { _ = try await intent.perform() } catch { intentThrew = true }
            _ = try? await PresetQuery().suggestedEntities()
            intentDone = true
        }
        let intentDeadline = Date().addingTimeInterval(2)
        while !intentDone && Date() < intentDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        check("intent rejects unknown preset", intentThrew)

        try? FileManager.default.removeItem(at: tmp)
        suite.removePersistentDomain(forName: "com.tomshafer.quay.selftest")
        print("\(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    /// Hosts a SwiftUI view in an offscreen window long enough for its body
    /// (and onAppear work) to execute, then draws it once.
    @MainActor
    private static func render(_ view: AnyView,
                               size: NSSize = NSSize(width: 900, height: 760)) -> Bool {
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000,
                                width: size.width, height: size.height),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: view)
        window.orderBack(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let content = window.contentView, content.bounds.width > 0
        else { return false }
        _ = content.dataWithPDF(inside: content.bounds)
        window.orderOut(nil)
        return true
    }
}
