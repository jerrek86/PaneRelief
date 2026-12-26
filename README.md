<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.png">
    <img src="docs/logo-light.png" alt="Pane Relief" width="420">
  </picture>
</h1>

**Fast-acting relief for messy screens.**

A FancyZones-style window manager for macOS, built as a [Hammerspoon](https://www.hammerspoon.org) Spoon.

Hold **Shift** while dragging a window and your zones fade in. Drop the window on a zone and it snaps into place. Works on any display, resolution and arrangement.

![Dragging windows with Shift held: zones fade in and each window snaps into place](docs/demo.gif)

**Features**

- Shift-drag snapping, with spanning across several zones and a Full screen zone on every screen
- A visual zone editor: guides that click into place, cells you can merge, free drawing, presets
- Modes (Work, Watch, Gaming, Auto Snap Off), each with its own zones and app rules
- App rules: apps open straight into their zone; **Arrange all** tidies everything at once
- Every screen has its own layout, remembered even while it's unplugged
- Keyboard shortcuts you can change by pressing the keys, plus your own custom shortcuts
- Leaves system windows, dialogs and full-screen apps alone

**Requirements:** macOS 13 or later and the current version of [Hammerspoon](https://www.hammerspoon.org) (free). Tested on macOS 26 with Hammerspoon 1.1.1.

**Privacy:** Pane Relief itself makes no network connections and collects no data. Your settings stay on your Mac.

**No hidden binary:** Pane Relief is a Hammerspoon add-on, so it's all plain code you can read here. Hammerspoon is the app you install, and it's notarized by Apple.

## Install

**1. Get Hammerspoon**, the free app Pane Relief runs on. If you have [Homebrew](https://brew.sh), paste this into Terminal:

```bash
brew install --cask hammerspoon
```

No Homebrew? [Download Hammerspoon](https://www.hammerspoon.org) and drag it to your Applications folder.

**2. Install Pane Relief.** Copy this whole block, paste it into Terminal and press Return:

```bash
PR_TMP="$(mktemp -d)" &&
curl -fL -o "$PR_TMP/PaneRelief.zip" https://github.com/jerrek86/PaneRelief/releases/latest/download/PaneRelief.spoon.zip &&
mkdir -p ~/.hammerspoon/Spoons &&
rm -rf ~/.hammerspoon/Spoons/PaneRelief.spoon &&
ditto -xk "$PR_TMP/PaneRelief.zip" ~/.hammerspoon/Spoons &&
rm -rf "$PR_TMP" &&
{ grep -qs '^[^-]*PaneRelief:start' ~/.hammerspoon/init.lua || printf '\nhs.loadSpoon("PaneRelief")\nspoon.PaneRelief:start()\n' >> ~/.hammerspoon/init.lua; } &&
{ killall Hammerspoon 2>/dev/null; sleep 2; open -a Hammerspoon; }
```

It downloads the latest release, puts it in `~/.hammerspoon/Spoons/`, adds two lines to `~/.hammerspoon/init.lua` to start it (anything already in that file is kept), and restarts Hammerspoon.

**3. Allow it to move windows.** Turn on Hammerspoon in **System Settings → Privacy & Security → Accessibility**, then choose **Reload Config** from the Hammerspoon menu bar icon. macOS requires you to do this step yourself.

**▦ Work** appears in your menu bar. Hold **Shift** and drag a window to try it.

**To update,** paste the block from step 2 again. Your zones, rules and settings are kept: they live in a separate file.

<details>
<summary>Install without Terminal</summary>

1. Install [Hammerspoon](https://www.hammerspoon.org) and open it.
2. Give it Accessibility permission: **System Settings → Privacy & Security → Accessibility → Hammerspoon** (turn it on).
3. Download **PaneRelief.spoon.zip** from the [latest release](https://github.com/jerrek86/PaneRelief/releases/latest), unzip it, and double-click **PaneRelief.spoon**. Hammerspoon installs it into `~/.hammerspoon/Spoons/`.
4. Add these two lines to `~/.hammerspoon/init.lua` (Hammerspoon menu bar icon → **Open Config**):

   ```lua
   hs.loadSpoon("PaneRelief")
   spoon.PaneRelief:start()
   ```

5. Hammerspoon menu bar icon → **Reload Config**. **▦ Work** appears in your menu bar.

To update, download the new release and double-click it again.

</details>

**Recommended:** turn off macOS's own edge tiling so it doesn't compete: **System Settings → Desktop & Dock → "Drag windows to screen edges to tile"** → off.

**Turn off Stage Manager too:** **System Settings → Desktop & Dock → Stage Manager** → off. Pane Relief still puts each app in its zone with it on, but Stage Manager splits your apps into separate stages, so you won't see them side by side unless you group them yourself.

## Cheat sheet

| Do this | To |
| --- | --- |
| Hold **Shift** while dragging a window | Show the zones; drop the window on one to snap it |
| Shift-drag to the **top edge** of the screen | Full screen (the "▲ Full screen" tab) |
| Hold **Shift + Cmd** while dragging | Span every zone you pass over; let go of Cmd to start over |
| Let go of **Shift** before the mouse | Cancel the snap |
| **⌃⌥1 / ⌃⌥2 / ⌃⌥3** (Ctrl + Option + number) | Work / Watch / Gaming mode |
| **⌃⌥0** | Auto Snap Off |
| **⌃⌥F** | Make the window you're using fill the screen |
| **⌃⌥A** | Arrange all: move every open app that has a rule into its zone |
| **⌃⌥E** | Edit zones on the screen under the mouse |

Every shortcut can be changed (see [Keyboard shortcuts](#keyboard-shortcuts)).

The menu bar shows **▦ and the current mode**. Click it to switch modes, run Arrange all, set up app rules and shortcuts, edit zones, or open the settings file.

### App rules

Tell Pane Relief where an app belongs and it puts it there:

1. Click the app you want so it's in front.
2. Click **▦** in the menu bar → **Put _App_ in a zone…** and pick a zone.

The rule belongs to the current mode, so the same app can go to different places in Work and Watch. See or remove rules under **▦ → App rules in _Mode_**.

Rules are applied only at these moments, so Pane Relief never fights you after you move a window:

- **When the app launches:** Pane Relief waits for its first window, places it, and re-checks for about 1.5 seconds in case the app restores its own saved position. It stops as soon as you click or move the window yourself. Only the first window is placed.
- **Arrange all** (Ctrl + Option + A).
- **Switching to a mode** that has `arrangeOnSwitch` turned on.

Nothing is placed automatically in **Auto Snap Off**.

### Editing zones

Press **Ctrl + Option + E** (or **▦ → Edit _Mode_ zones…**). The screen under the mouse dims and shows its zones for the current mode. In Auto Snap Off it edits the mode you were in before.

![Editing zones: moving guides, drawing a zone, saving, then snapping windows into the new layout](docs/editor.gif)

- **Orange guides** split the screen into cells. Drag a guide to move it; near 25%, 33.3%, 50%, 66.6% or 75% it clicks into place (hold **Option** to place it freely). Zones that touch a guide move with it. To remove a guide, **right-click** it, hover over it and press **Delete**, or drag it onto the screen edge. Your zones stay where they are. Add guides with the toolbar buttons, or press **V** / **H** to add one where the mouse is.
- **Cells** (press **C**): click a cell to make it a zone, or drag across several cells to merge them into one.
- **Draw** (press **D**): drag on an empty spot to draw any rectangle. Its edges snap to guides, other zones and the screen edges. Zones may overlap; the smaller one wins when you snap.
- **Presets** load as guides you can then adjust: Halves, Thirds, Quarters, ¼ · ½ · ¼, ¾ · ¼ and 2 × 2 (keys **1–6**).
- **Click a zone** to select it. Drag its edges or corners to resize it, or in Draw mode drag it to move it. **Delete** removes it. Zones are numbered left to right.
- **Assign app…** (or double-click a zone) picks an app from the ones running, or type any name. That's the app's rule in this mode. App rules follow their zone when zones are renumbered or merged. Custom shortcuts go by zone number, so Pane Relief tells you if saving a layout changes where one of them points.
- **Undo** with **Cmd + Z**. **T** moves the toolbar to the top or bottom.
- **Save** (or **Return**) writes the layout. **Cancel** (or **Esc**) throws your changes away.
- **Typing elsewhere:** click another screen and the keyboard goes to your apps again. Click the screen you're editing to carry on.

Zones are saved as percentages of the screen's usable area (below the menu bar, beside the Dock), so a layout fits any resolution.

### Keyboard shortcuts

**▦ → Keyboard shortcuts** lists every shortcut.

- **Change one:** click it, then press the keys you want. **Delete** removes the shortcut, **Esc** cancels. A shortcut needs Control, Option or Command (F1–F20 work on their own).
- **Clashes:** if the keys are already used by another Pane Relief shortcut, Pane Relief asks before taking them over. It also warns if macOS itself uses them. Other apps' shortcuts can't be detected, so if one stops working, pick different keys.
- **Add your own:** **Add a shortcut…** asks a few quick questions:
  1. **What it does:** move the window you're using into a zone, or open an app (or switch to it) and put it in a zone.
  2. **Which zone:** a zone number on whichever screen you're using, or always a particular screen. Zone numbers follow the current mode, so "zone 2" means Work's zone 2 in Work and Watch's in Watch.
  3. **Where it works:** in every app, or only while a particular app is in front. In any other app the keys behave as they normally would, so the same keys can do different things in different apps.
  4. **The keys:** press them.

Your shortcuts appear under **Your shortcuts**, where you can change their keys or remove them.

### Screens

Every screen has its own layout in every mode, so your laptop and an external monitor can be set up completely differently in Work. Screens are recognised by a permanent ID, so layouts survive unplugging, and they're waiting for you when the screen comes back.

Manage them under **▦ → Screens in _Mode_**:

- **Reset to the starter layout**
- **Copy layout from** another screen. Zones are percentages, so they fit any size.
- **Turn off zones on this screen in _Mode_**: no zones and no automatic placement on that screen in that mode. Shift-drag there offers only Full screen. Your layout is kept; **Turn zones back on** brings it back.
- **Forget this screen…** (unplugged screens only) deletes its layouts and rules.

Two identical monitors are labelled "(left)" and "(right)".

### Apps Pane Relief never touches

- System Settings, system dialogs, sheets, popups, password and Touch ID prompts, and other non-standard windows
- Windows in macOS full screen, minimized windows and hidden apps
- Mission Control, Stage Manager, Spotlight, Control Center
- Anything on your ignore list. Add the front app with **▦ → Never move _App_**, or edit `ignoreApps` in the settings file.

### Modes

Each mode has its own zones on each screen and its own app rules.

| Mode | Starter layout |
| --- | --- |
| Work | Ultrawide: 25% · 50% · 25% (right column split). Standard: halves side by side. Portrait: top and bottom halves |
| Watch | One big zone plus a side zone (below it on a portrait screen) |
| Gaming | One zone covering the screen |
| Auto Snap Off | Apps are never placed automatically. Shift-drag keeps working with the previous mode's zones unless `snapInOffMode` is `false` |

Every mode also has a built-in **Full screen** zone.

A screen counts as **ultrawide** when it's at least twice as wide as it is tall, and **portrait** when it's taller than it is wide. The first time Pane Relief sees a screen it gives it these starter layouts. After that it leaves your layouts alone. A mode you add to the settings file yourself starts with the Work layouts.

## Configuration

Everything lives in one file: `~/.hammerspoon/PaneRelief/config.json`. It's created with defaults on first run. Save it in any text editor and Pane Relief reloads it automatically.

**Backups:** Pane Relief keeps your last 20 versions in `~/.hammerspoon/PaneRelief/backups/` (**▦ → Show settings backups**). If the file gets damaged, Pane Relief warns you, goes back to your last good settings, and keeps the damaged version there too. To go back to an older version yourself, copy its contents into `config.json`.

Zones are stored as **percentages** of a screen's usable area (the part not covered by the menu bar or Dock), so they work on any resolution.

| Setting | Meaning | Default |
| --- | --- | --- |
| `gap` | Space between windows and screen edges, in points. Neighbouring windows split it, so the space between them matches the edges | `2` |
| `snapModifier` | Key to hold while dragging to show zones | `"shift"` |
| `spanModifier` | Extra key to stretch across zones | `"cmd"` |
| `snapInOffMode` | Keep Shift-drag working in Auto Snap Off mode | `true` |
| `showModeNotice` | Show a brief notice when the mode changes | `true` |
| `ignoreApps` | App names Pane Relief never moves | System Settings, Alfred, … |
| `modes[].hotkey` | Shortcut for that mode, e.g. `"ctrl+alt+1"`. Modifiers: `ctrl`, `alt` (option), `cmd`, `shift`. `""` = none | `ctrl+alt+1/2/3/0` |
| `hotkeys.arrangeAll` | Shortcut for Arrange all | `"ctrl+alt+a"` |
| `hotkeys.editor` | Shortcut for the zone editor | `"ctrl+alt+e"` |
| `hotkeys.fullScreen` | Shortcut that makes the window you're using fill the screen | `"ctrl+alt+f"` |
| `shortcuts` | Your own shortcuts, e.g. `{ "keys": "ctrl+alt+s", "action": "app", "app": "Slack", "zone": 2 }`. `action` is `"window"` (the window you're using) or `"app"`. Optional: `"display"` (a screen ID), `"onlyWhen"` (an app name) and `"bundleID"` (the app's permanent ID, filled in for you by the menu). Easiest to make from the menu | none |
| `modes[].arrangeOnSwitch` | Run "Arrange all" when switching to that mode | `false` |
| `modes[].rules` | App rules: `{ "app": "Slack", "display": "<screen ID>", "zone": 3 }`. `zone` can be `"full"`. Leave out `display` to mean your main screen. Several rules for one app place its 1st, 2nd, … windows, in the order they were opened | none |
| `modes[].displays` | Zones per screen, keyed by the screen's ID, with its name as `label` | starter layouts |

If two shortcuts clash, or one is mistyped, Pane Relief shows a warning listing the problem.

## Troubleshooting

- **Nothing happens when I Shift-drag.** Check Hammerspoon has Accessibility permission (Install step 3), and that you're not in Auto Snap Off with `snapInOffMode` set to `false`.
- **A window snaps but ends up the wrong size.** Some apps have a minimum size, or resize in steps (Terminal sizes itself in whole lines). Pane Relief places them as closely as the app allows.
- **Another window manager is also snapping.** Turn off its drag snapping (in Rectangle: "Snap windows by dragging"), and macOS's own edge tiling (see Install).
- **I only see one app at a time.** Stage Manager is probably on. Turn it off (see Install).
- **Something else looks wrong.** **▦ → Open Hammerspoon console** shows Pane Relief's messages. For more detail, change `"info"` to `"debug"` near the top of `PaneRelief.spoon/init.lua`.

## Support

Pane Relief is free. If it fixed your messy screen, you can [buy me a coffee](https://buymeacoffee.com/victorau).

## License

[MIT](LICENSE)
