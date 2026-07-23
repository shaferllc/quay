# Quay for Raycast

Apply and save [Quay](https://quay.shafer.llc) Dock presets from Raycast.

## Commands

- **Apply Dock Preset** — lists your presets, Enter applies.
- **Save Current Dock as Preset** — snapshots the current Dock under a new name.

Both drive the Quay CLI (`/Applications/Quay.app/Contents/MacOS/Quay`), so Quay
must be installed in /Applications.

## Development

```sh
npm install
npm run dev     # opens the extension in Raycast's developer mode
```

Requires the [Raycast CLI](https://developers.raycast.com/basics/getting-started)
(`ray`), which `npm run dev` uses under the hood.
