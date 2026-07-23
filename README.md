# Quay

Dock preset manager for macOS (a DockFlow-style app). Save named snapshots of
your Dock layout and switch between them from the menu bar, a hotkey, a URL,
or the command line — the Dock restarts with the new layout in about a second.

Pronounced "key" — a quay is where ships dock.

## How it works

The Dock's layout lives in the `com.apple.dock` preferences domain as two
arrays: `persistent-apps` and `persistent-others`. Quay snapshots those arrays
verbatim (bookmarks, spacers, folder display options and all), stores each
preset as a binary plist in `~/Library/Application Support/Quay/Presets/`, and
on apply writes the arrays back via `CFPreferences` and restarts the Dock.
No permissions, no private APIs.

## Features

1. **Presets** — save, apply, rename, overwrite, delete; spacers and folders included.
2. **Manage window** — preset cards with a mini-dock of the real app icons;
   reachable even without the menu bar icon (just launch Quay again).
3. **Global hotkeys** — assign ⌃⌥⌘1–9 to presets; fires from any app, no
   Accessibility permission needed.
4. **Launch apps on apply** (per-preset) — opens every app in the preset.
5. **Quit other apps on apply** (per-preset) — politely quits Dock-visible apps
   not in the preset (never Finder or Quay).
6. **Dock settings capture** (per-preset) — size, magnification, autohide,
   position, minimize effect, recents; restored on apply.
7. **Lock Dock** — macOS's own `contents/size/position-immutable` prefs: no
   accidental drag-outs, no Dock jumping between monitors.
8. **Shortcuts & Focus integration** — `quay://apply/PresetName` URL scheme;
   use Shortcuts' "Open URL" action or a Focus automation.
9. **CLI** — `Quay --list`, `--apply <name>`, `--save <name>` (the running app
   picks up changes via a distributed notification).
10. **Launch at login** + **import/export** presets as plist files.

### v0.3 — editor & automation

11. **Preset editor** — compose a Dock without touching the live one: the
    preset's tiles on the left, a searchable catalog of installed apps on the
    right (+ to add), reorder by drag, remove per-row.
12. **Drag & drop** — drop `.app` bundles from Finder into the editor or
    straight onto a preset card; folders drop in as folder tiles.
13. **Spacers & folders** — add either from the editor.
14. **New empty preset / duplicate preset** (header menu · card ⋯ menu).
15. **Launch items** — per-preset "also open on apply" entries with optional
    file/folder target and arguments: browser profiles
    (`--profile-directory=Work`) and IDE projects (open a folder with your
    editor) — DockFlow's two headline integrations.
16. **Restore Previous Dock** — the Dock is backed up before every apply;
    one click puts it back (menu bar + window footer).
17. **Preset cycling** — ⌃⌥⌘0 jumps to the next preset from anywhere.
18. **Scheduled auto-switch** — per-preset weekday/time (e.g. Work at 9:00
    on weekdays), checked every 20s while Quay runs.
19. **Emoji tags** — per-preset emoji shown on cards and in the menu.
20. **Back up / restore all presets** as a single file (window footer).

### v0.4 — polish + five features nothing else has

21. **Onboarding** — first-run walkthrough in the manage window.
22. **Recordable hotkeys** — press-to-record any modifier+key combo per preset
    (legacy ⌃⌥⌘n slots migrate automatically); ⌃⌥⌘0 still cycles.
23. **Hide menu bar icon** — footer toggle for Bartender/furl users; relaunch
    Quay to reach the window.
24. **Smart Switch** — a preset auto-applies when one of its trigger apps
    activates (open Xcode → Dev Dock). NSWorkspace notifications, no polling,
    no permissions, 15s cooldown.
25. **Dock Time Machine** — rolling 60-entry history of every Dock state
    (before applies, Doctor fixes, organic edits caught every ~5 min);
    browse the timeline, restore any moment.
26. **Dock Doctor** — tracks real app activations and flags dead weight
    (docked, never opened in 14 days) and missing apps (heavily used, not
    docked) with one-click Remove/Add on the live Dock.
27. **Scenes** — a preset can capture the desktop wallpaper; applying the
    preset sets the wallpaper on every screen.
28. **Presentation Dock** — "Apply Temporarily" for 10/30/60 min, then the
    previous Dock auto-restores; cancel from the menu bar ("Keep This Dock").
29. **Starter presets** — New Preset → Create Starter Presets (or
    `Quay --starters`): scans installed apps and builds a curated preset per
    workflow (💻 Dev, 🎨 Design, 🌐 Web, 💬 Chat, 🎵 Media, ✍️ Writing,
    ✅ Productivity) — only categories with 3+ matches, keeps your current
    folder tiles, never duplicates existing names.

### v0.5 — triggers everywhere + a Dock that talks back

30. **Editable name + emoji picker in the editor** — click the title to
    rename; the tag button opens a curated emoji grid (with free-form entry).
31. **Dock icon while the window is open** — Quay switches to a regular Dock
    app when the manage window shows (Cmd-Tab entry, reliable keyboard focus)
    and back to a menu-bar agent when it closes.
32. **Gap before running apps** (footer toggle) — applying a preset appends a
    spacer after its tiles so running-but-unpinned apps sit visually apart.
33. **Hide other apps on apply** (per-preset) — ⌘H for every regular app not
    in the preset; **Quit others on apply** is also available globally
    (footer) in addition to per-preset.
34. **Dock drift watcher** — edit the Dock by hand while a preset is active
    and Quay notices, offering Update Preset / Reapply Preset / Leave It.
35. **Display trigger** — auto-apply when an external display connects or
    disconnects (Desk preset when docked, Laptop when mobile).
36. **Wi-Fi trigger** — auto-apply on joining a network (office SSID → Work).
    Reading the network name needs one-time Location access (macOS 14+).
37. **Native Shortcuts action** — "Apply Dock Preset" App Intent with a preset
    picker; works in Focus/time/location automations and Raycast.
    (SwiftPM builds don't run Xcode's metadata pass — make-app.sh drives
    `appintentsmetadataprocessor` directly.)
38. **`.quaypreset` files** — exports use a registered file type;
    double-clicking one imports it.
39. **Preset from your most-used apps** — New Preset menu; built from real
    activation history (UsageTracker), no permissions.
40. **Folder tile options** — per-folder display as stack/folder, view as
    fan/grid/list, sort order — right in the editor.

### v0.5.1 — the Switcher + workspace scenes

41. **The Switcher (⌃⌥⌘Space)** — a Spotlight-style palette that fuzzy-searches
    presets, every open window (Accessibility), browser tabs (Safari/Chrome/
    Brave/Edge/Arc/Vivaldi via Automation), and Mission Control Spaces —
    with frecency ranking that learns what you pick.
42. **Spaces** — a preset can jump to a Mission Control Space on apply
    (synthesized ⌃n; Accessibility permission).
43. **Light/dark per preset** — the system appearance switches with the scene
    (one-time Automation permission).
44. **Apply preview** — hover Apply to see exactly which tiles get added or
    removed and which side effects run, before clicking.
45. **Time-of-day suggestions** — New Preset → From Your Schedule builds
    Morning/Afternoon/Evening presets from per-hour usage histograms.
46. **Wi-Fi network picker** — choose the trigger network from your saved
    networks instead of typing the SSID.
47. **Files in presets** — plain documents pin next to folders (drop or the
    Folder / File… button).
48. **Raycast extension** — `raycast/` ships Apply/Save commands driving the CLI.

## Build & install

```sh
./make-app.sh    # builds, runs selftest, signs, installs to /Applications
```

Headless checks: `swift build && .build/debug/Quay --selftest` (77 assertions;
never writes to com.apple.dock).

## Usage

- Menu bar → **Save Current Dock as Preset…**, click a preset to apply.
- **Manage Presets…** (or just launch Quay again) opens the window: rename
  inline, per-preset behaviors under the ⋯ menu, Lock Dock in the header,
  launch-at-login and import in the footer.
- CLI: `/Applications/Quay.app/Contents/MacOS/Quay --apply "Deep Work"`
- Shortcuts/Focus: use the native **Apply Dock Preset** action (or the legacy
  `quay://apply/Deep%20Work` URL).

## Not yet

- Notarized distribution (currently self-/ad-hoc signed, installed locally)
- Appcast hosting: SUFeedURL points at https://quay.shafer.llc/appcast.xml — goes live with the quay-site
