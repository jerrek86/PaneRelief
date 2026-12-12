# ZoneSnap

A FancyZones-style window manager for macOS, built as a [Hammerspoon](https://www.hammerspoon.org) Spoon.

Hold **Shift** while dragging a window and your zones fade in. Drop the window on a zone and it snaps into place. Works on any display, resolution and arrangement.

> 🚧 Work in progress. Being built in stages; see the status list below.

![Demo](docs/demo.gif) <!-- placeholder: demo GIF coming soon -->

## Status

- [x] Stage 1: config file, test layout, Shift-drag snapping on all displays
- [x] Stage 2: modes, menu bar icon, mode hotkeys, Full screen zone
- [x] Stage 3: app rules, "Arrange all", ignore list
- [x] Stage 4: per-display layouts
- [x] Stage 5: visual zone editor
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
| Full screen | Shift-drag to the very top edge of the screen (the "▲ Full screen" tab) |
| Span several zones | Hold **Shift + Cmd** and pass over every zone you want; let go of Cmd to start over |
| Cancel a snap | Let go of Shift before releasing the mouse |
| Work / Watch / Gaming mode | **Ctrl + Option + 1 / 2 / 3** |
| Auto Snap Off | **Ctrl + Option + 0** |
| Arrange all | **Ctrl + Option + A**: moves every open app that has a rule into its zone |
| Edit zones | **Ctrl + Option + E**: opens the zone editor on the screen under the mouse |

The menu bar shows **▦ and the current mode**. Click it to switch modes, run Arrange all, set up app rules, open the settings file or reload it.

### App rules

Tell ZoneSnap where an app belongs and it puts it there:

1. Click the app you want so it's in front.
2. Click **▦** in the menu bar → **Put _App_ in a zone…** and pick a zone.

The rule belongs to the current mode, so the same app can go to different places in Work and Watch. See or remove rules under **▦ → App rules in _Mode_**.

Rules are applied only at these moments, so ZoneSnap never fights you after you move a window:

- **When the app launches:** ZoneSnap waits for its first window, places it, and re-checks for about 1.5 seconds in case the app restores its own saved position. Only the first window is placed.
- **Arrange all** (Ctrl + Option + A).
- **Switching to a mode** that has `arrangeOnSwitch` turned on.

Nothing is placed automatically in **Auto Snap Off**.

### Editing zones

Press **Ctrl + Option + E** (or **▦ → Edit _Mode_ zones…**). The screen under the mouse dims and shows its zones for the current mode. In Auto Snap Off it edits the mode you were in before.

- **Orange guides** split the screen into cells. Drag a guide to move it; near 25%, 33.3%, 50%, 66.6% or 75% it clicks into place (hold **Option** to place it freely). Zones that touch a guide move with it. To remove a guide, **right-click** it, hover over it and press **Delete**, or drag it onto the screen edge. Your zones stay where they are. Add guides with the toolbar buttons, or press **V** / **H** to add one where the mouse is.
- **Cells** (press **C**): click a cell to make it a zone, or drag across several cells to merge them into one.
- **Draw** (press **D**): drag on an empty spot to draw any rectangle. Its edges snap to guides, other zones and the screen edges. Zones may overlap; the smaller one wins when you snap.
- **Presets** load as guides you can then adjust: Halves, Thirds, Quarters, ¼ · ½ · ¼, ¾ · ¼ and 2 × 2 (keys **1–6**).
- **Click a zone** to select it. Drag its edges or corners to resize it, or in Draw mode drag it to move it. **Delete** removes it. Zones are numbered left to right.
- **Assign app…** (or double-click a zone) picks an app from the ones running, or type any name. That's the app's rule in this mode. App rules follow their zone when zones are renumbered or merged.
- **Undo** with **Cmd + Z**. **T** moves the toolbar to the top or bottom.
- **Save** (or **Return**) writes the layout. **Cancel** (or **Esc**) throws your changes away.

Zones are saved as percentages of the screen's usable area (below the menu bar, beside the Dock), so a layout fits any resolution.

### Screens

Every screen has its own layout in every mode, so your laptop and an external monitor can be set up completely differently in Work. Screens are recognised by a permanent ID, so layouts survive unplugging, and they're waiting for you when the screen comes back.

Manage them under **▦ → Screens in _Mode_**:

- **Reset to the starter layout**
- **Copy layout from** another screen. Zones are percentages, so they fit any size.
- **Leave this screen alone in _Mode_**: no zones and no automatic placement on that screen in that mode. Shift-drag there offers only Full screen.
- **Forget this screen…** (unplugged screens only) deletes its layouts and rules.

Two identical monitors are labelled "(left)" and "(right)".

### Apps ZoneSnap never touches

- System Settings, system dialogs, sheets, popups, password and Touch ID prompts, and other non-standard windows
- Windows in macOS full screen, minimized windows and hidden apps
- Mission Control, Stage Manager, Spotlight, Control Center
- Anything on your ignore list. Add the front app with **▦ → Never move _App_**, or edit `ignoreApps` in the settings file.

### Modes

Each mode has its own zones on each screen and its own app rules.

| Mode | Starter layout |
| --- | --- |
| Work | Ultrawide: 25% · 50% · 25% (right column split). Others: halves |
| Watch | One big zone plus a side zone |
| Gaming | One zone covering the screen |
| Auto Snap Off | Apps are never placed automatically. Shift-drag keeps working with the previous mode's zones unless `snapInOffMode` is `false` |

Every mode also has a built-in **Full screen** zone.

The first time ZoneSnap sees a screen it gives it these starter layouts. After that it never adds them again, so you stay in control.

## Configuration

Everything lives in one file: `~/.hammerspoon/ZoneSnap/config.json`. It's created with defaults on first run. Save it in any text editor and ZoneSnap reloads it automatically. If the JSON gets broken, ZoneSnap warns you and keeps your last good settings.

Zones are stored as **percentages** of a screen's usable area (the part not covered by the menu bar or Dock), so they work on any resolution.

| Setting | Meaning | Default |
| --- | --- | --- |
| `gap` | Space between windows and screen edges, in points. Neighbouring windows split it, so the space between them matches the edges | `2` |
| `snapModifier` | Key to hold while dragging to show zones | `"shift"` |
| `spanModifier` | Extra key to stretch across zones | `"cmd"` |
| `snapInOffMode` | Keep Shift-drag working in Auto Snap Off mode | `true` |
| `showModeNotice` | Show a brief notice when the mode changes | `true` |
| `ignoreApps` | App names ZoneSnap never moves | System Settings, Alfred, … |
| `modes[].hotkey` | Shortcut for that mode, e.g. `"ctrl+alt+1"`. Modifiers: `ctrl`, `alt` (option), `cmd`, `shift`. `""` = none | `ctrl+alt+1/2/3/0` |
| `hotkeys.arrangeAll` | Shortcut for Arrange all | `"ctrl+alt+a"` |
| `hotkeys.editor` | Shortcut for the zone editor | `"ctrl+alt+e"` |
| `modes[].arrangeOnSwitch` | Run "Arrange all" when switching to that mode | `false` |
| `modes[].rules` | App rules: `{ "app": "Slack", "display": "<screen ID>", "zone": 3 }`. `zone` can be `"full"`. Leave out `display` to mean your main screen. Several rules for one app place its 1st, 2nd, … windows | none |
| `modes[].displays` | Zones per screen, keyed by the screen's ID, with its name as `label` | starter layouts |

If two shortcuts clash, or one is mistyped, ZoneSnap shows a warning listing the problem.

## License

[MIT](LICENSE)
