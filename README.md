# ZoneSnap

A FancyZones-style window manager for macOS, built as a [Hammerspoon](https://www.hammerspoon.org) Spoon.

Hold **Shift** while dragging a window and your zones fade in. Drop the window on a zone and it snaps into place. Works on any display, resolution and arrangement.

> 🚧 Work in progress. Being built in stages; see the status list below.

![Demo](docs/demo.gif) <!-- placeholder: demo GIF coming soon -->

## Status

- [x] Stage 1: config file, test layout, Shift-drag snapping on all displays
- [ ] Stage 2: modes, menu bar icon, mode hotkeys, Full screen zone
- [ ] Stage 3: app rules, "Arrange all", ignore list
- [ ] Stage 4: per-display layouts
- [ ] Stage 5: visual zone editor
- [ ] Stage 6: keyboard zone shortcuts, custom shortcuts, polish

## Install

1. Install [Hammerspoon](https://www.hammerspoon.org) and open it.
2. Give it Accessibility permission: **System Settings → Privacy & Security → Accessibility → Hammerspoon** (turn it on).
3. Download `ZoneSnap.spoon` and double-click it. Hammerspoon installs it into `~/.hammerspoon/Spoons/`.
4. Add these two lines to `~/.hammerspoon/init.lua` (Hammerspoon menu bar icon → **Open Config**):

   ```lua
   hs.loadSpoon("ZoneSnap")
   spoon.ZoneSnap:start()
   ```

5. Hammerspoon menu bar icon → **Reload Config**.

**Recommended:** turn off macOS's own edge tiling so it doesn't compete: **System Settings → Desktop & Dock → "Drag windows to screen edges to tile"** → off.

## Using it

| Action | How |
| --- | --- |
| Snap a window | Hold **Shift**, drag the window by its title bar, release over a zone |
| Span several zones | Hold **Shift + Cmd** while dragging across zones |
| Cancel a snap | Let go of Shift before releasing the mouse |

## Configuration

Everything lives in one file: `~/.hammerspoon/ZoneSnap/config.json`. It's created with defaults on first run. Save it in any text editor and ZoneSnap reloads it automatically. If the JSON gets broken, ZoneSnap warns you and keeps your last good settings.

Zones are stored as **percentages** of a screen's usable area (the part not covered by the menu bar or Dock), so they work on any resolution.

| Setting | Meaning | Default |
| --- | --- | --- |
| `gap` | Space between windows and screen edges, in points | `8` |
| `snapModifier` | Key to hold while dragging to show zones | `"shift"` |
| `spanModifier` | Extra key to stretch across zones | `"cmd"` |
| `ignoreApps` | App names ZoneSnap never moves | System Settings, Alfred, … |

## License

[MIT](LICENSE)
