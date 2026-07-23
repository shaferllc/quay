import SwiftUI
import AppKit

// In-app help: one scrollable page covering everything, opened from the
// Help menu (⌘?), the menu bar icon, or the window footer. Replaces the
// system "Help isn't available for Quay" stub — no Apple Help Book needed.

@MainActor
enum HelpWindowController {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: HelpView())
            let w = NSWindow(contentViewController: hosting)
            w.title = "Quay Help"
            w.styleMask = [.titled, .closable, .resizable]
            w.setContentSize(NSSize(width: 560, height: 620))
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.moveToActiveSpace]
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Quay Help")
                    .font(.title.bold())
                Text("One Dock per workflow. Save the Dock you have, switch to the one you need.")
                    .foregroundStyle(.secondary)

                section("dock.rectangle", "Save & switch", [
                    ("Save a preset", "Arrange the Dock, then menu bar icon → Save Current Dock as Preset (or New Preset in the window header)."),
                    ("Apply", "Click Apply on a card, click the preset in the menu bar menu, or press its hotkey. ⌃⌥⌘0 cycles to the next preset."),
                    ("Hotkeys", "Record any modifier+key combo in the editor's top-right recorder. No Accessibility permission needed."),
                    ("Undo an apply", "Previous Dock (footer or menu bar) restores the Dock from before the last apply."),
                ])

                section("slider.horizontal.2.square", "The editor", [
                    ("Compose without touching the live Dock", "Left: the preset's tiles — drag to reorder, − to remove. Right: every installed app, searchable, + to add."),
                    ("Name & tag", "Click the title to rename; the tag button picks an emoji shown on cards and in the menu."),
                    ("Folders", "Add with Folder…, then use the options menu on the row: stack/folder, fan/grid/list, sort order."),
                    ("Launch items", "\"Also open on apply\": browser profiles (--profile-directory=Work), IDE projects, files."),
                ])

                section("square.grid.2x2", "The Switcher", [
                    ("One palette for everything", "⌃⌥⌘Space by default (record your own in the window footer). Fuzzy-search Dock presets, open windows, browser tabs, and Mission Control Spaces. Arrows or Tab to move, Return to jump, Esc to close."),
                    ("Windows & Spaces", "Need Accessibility permission (one-time prompt). Tabs ask per browser the first time (Automation)."),
                    ("Menu bar icons too", "Every app's status icon is searchable and clickable from the palette — including ones hidden behind the notch."),
                    ("It learns", "Things you pick often rank higher over time."),
                ])

                section("bolt.fill", "Automation (Smart Switch)", [
                    ("Trigger apps", "Activating a listed app applies the preset — open Xcode, get the Dev Dock. 15-second cooldown."),
                    ("Display", "Apply when an external display connects (desk setup) or disconnects (laptop)."),
                    ("Wi-Fi", "Apply on joining a network — pick from your saved networks via the wifi dropdown. macOS asks for Location access to read names."),
                    ("Power", "Apply when switching to battery or plugging in."),
                    ("Calendar", "Apply while a calendar event runs; your previous Dock returns when it ends. Asks for Calendar access."),
                    ("Schedule", "Weekday/time auto-apply, e.g. Work at 9:00 Mon–Fri."),
                ])

                section("sparkles", "Shortcuts, Spotlight & CLI", [
                    ("Shortcuts", "The \"Apply Dock Preset\" action works in any Shortcut and in Focus/time/location automations."),
                    ("Spotlight", "Type \"Apply <preset> in Quay\" — preset names are indexed automatically."),
                    ("URL scheme", "quay://apply/Preset%20Name from anything that can open a URL."),
                    ("Terminal", "/Applications/Quay.app/Contents/MacOS/Quay --list · --apply <name> · --save <name> · --starters"),
                ])

                section("sparkles.rectangle.stack", "Scenes: beyond the Dock", [
                    ("Wallpaper", "Use Current Wallpaper stores the desktop picture with the preset."),
                    ("Light / dark", "The Appearance picker switches the whole system look on apply (one-time Automation permission)."),
                    ("Space", "The Space picker jumps to a Mission Control desktop on apply (Accessibility permission)."),
                    ("Preview first", "Hover any Apply button to see exactly which tiles change and what side effects run."),
                ])

                section("wand.and.stars", "Keep the Dock tidy", [
                    ("Dock changed outside Quay?", "Quay notices hand edits while a preset is active and offers: Update Preset, Reapply, or Leave It."),
                    ("Running apps", "macOS always shows running apps. \"Gap before running apps\" (footer) separates them with a spacer; per-preset \"Quit/Hide Other Apps on Apply\" (⋯ menu) clears them out."),
                    ("Lock Dock", "Header toggle — macOS's own immutability settings stop accidental drag-outs."),
                    ("Dock settings", "⋯ menu → Capture Dock Settings stores size, magnification, autohide… with the preset."),
                ])

                section("clock.arrow.circlepath", "Rescue & history", [
                    ("Dock Time Machine", "Every Dock state is kept (60 entries) — browse the timeline, restore any moment."),
                    ("Dock Doctor", "Flags docked apps you never open and heavily-used apps missing from the Dock, with one-click fixes."),
                    ("Presentation Dock", "⋯ menu → Apply Temporarily: auto-reverts after 10/30/60 minutes."),
                ])

                section("externaldrive", "Sharing & sync", [
                    ("Export / import", "⋯ menu → Export writes a .quaypreset file; double-click one to import."),
                    ("Back up everything", "Footer → Backups → Back Up All / Restore Backup."),
                    ("iCloud", "Backups → Sync Presets via iCloud Drive keeps presets identical across your Macs."),
                    ("Suggestions", "New Preset → From Your Most-Used Apps builds a preset from what you actually use; From Your Schedule builds Morning/Afternoon/Evening presets from your hour-by-hour habits."),
                    ("Raycast", "The repo ships a Raycast extension (raycast/) with Apply and Save commands."),
                ])
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 480, minHeight: 400)
    }

    private func section(_ icon: String, _ title: String,
                         _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(.teal)
            ForEach(rows, id: \.0) { row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.0).font(.body.weight(.semibold))
                    Text(row.1).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
