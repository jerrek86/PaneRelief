-- config.lua
-- Loads and saves Pane Relief's settings file (config.json).
--
-- The file lives at ~/.hammerspoon/PaneRelief/config.json, OUTSIDE the Spoon
-- folder, so updating the Spoon never wipes out your layouts.
--
-- On first run the file is created with sensible defaults. If you edit it by
-- hand and save, Pane Relief notices and reloads it automatically. If you make a
-- typo that breaks the JSON, Pane Relief shows a warning, keeps running with the
-- last good settings, and does NOT overwrite your file.

local M = {}

M.dir = hs.configdir .. "/PaneRelief"
M.path = M.dir .. "/config.json"
-- Before 1.0.1 the app was called ZoneSnap and kept its settings here.
M.oldPath = hs.configdir .. "/ZoneSnap/config.json"

---------------------------------------------------------------------------
-- Defaults: what a brand-new config.json contains.
-- All zone numbers are PERCENTAGES of the screen's usable area (the part not
-- covered by the menu bar or the Dock). x/y = top-left corner, w/h = size.
---------------------------------------------------------------------------
M.defaults = {
  version = 2,
  settings = {
    gap = 2,                 -- space in points between windows and screen edges
    snapModifier = "shift",  -- hold this while dragging a window to show zones
    spanModifier = "cmd",    -- hold this too to stretch across several zones
    snapInOffMode = true,    -- keep Shift-drag working in "Auto Snap Off" mode
    showModeNotice = true,   -- brief on-screen notice when the mode changes
    -- Keyboard shortcuts for actions ("" = no shortcut). Mode shortcuts are
    -- set on each mode below.
    hotkeys = {
      arrangeAll = "ctrl+alt+a",  -- move every app with a rule into its zone
      editor = "ctrl+alt+e",      -- open the zone editor on the screen under the mouse
      fullScreen = "ctrl+alt+f",  -- make the window you're using fill the screen (with the gap)
    },
  },
  -- Apps Pane Relief will never move. Use the name shown in the menu bar.
  ignoreApps = { "System Settings", "Alfred", "Raycast", "1Password",
                 "Archive Utility", "Installer", "Software Update" },
  -- Your own keyboard shortcuts. Easiest to add from the menu bar:
  -- ▦ → Keyboard shortcuts → Add a shortcut… (details in shortcuts.lua)
  shortcuts = {},
  activeMode = "work",       -- the mode you're in right now
  lastMode = "work",         -- the mode before "Auto Snap Off" (its zones are used there)
  -- Each mode has its own keyboard shortcut, zones and app rules.
  --   hotkey: e.g. "ctrl+alt+1". Modifiers: ctrl, alt (option), cmd, shift.
  --           Set to "" to have no shortcut.
  --   arrangeOnSwitch: true = run "Arrange all" when you switch to this mode
  --   displays: zones for each screen, keyed by the screen's ID
  --   rules: which apps go into which zone
  modes = {
    { id = "work",   name = "Work",   hotkey = "ctrl+alt+1", arrangeOnSwitch = false, displays = {}, rules = {} },
    { id = "watch",  name = "Watch",  hotkey = "ctrl+alt+2", arrangeOnSwitch = false, displays = {}, rules = {} },
    { id = "gaming", name = "Gaming", hotkey = "ctrl+alt+3", arrangeOnSwitch = false, displays = {}, rules = {} },
    { id = "off",    name = "Auto Snap Off", hotkey = "ctrl+alt+0" },
  },
  -- Screens Pane Relief has seen before (ID -> name). A new screen gets starter
  -- layouts once; after that Pane Relief respects whatever you set up for it.
  knownDisplays = {},
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = deepCopy(x) end
  return out
end
M.deepCopy = deepCopy

-- true if the table is a list like {a, b, c}; nil if it's empty
local function isList(t)
  if next(t) == nil then return nil end
  local count = 0
  for k in pairs(t) do
    if type(k) ~= "number" then return false end
    count = count + 1
  end
  return count == #t
end

-- Add any settings that are missing from the user's file (for example a new
-- option added in a later version) without touching what they already have.
local function fillMissing(target, defaults)
  local changed = false
  for k, v in pairs(defaults) do
    if target[k] == nil then
      target[k] = deepCopy(v)
      changed = true
    elseif type(v) == "table" and type(target[k]) == "table" and isList(v) == false then
      if fillMissing(target[k], v) then changed = true end
    end
  end
  return changed
end

---------------------------------------------------------------------------
-- JSON writer that keeps keys in a sensible, readable order
-- (Hammerspoon's built-in encoder shuffles them randomly.)
---------------------------------------------------------------------------
local KEY_ORDER = {
  "version", "settings", "ignoreApps", "shortcuts", "activeMode", "lastMode", "modes",
  "knownDisplays",
  "gap", "snapModifier", "spanModifier", "snapInOffMode", "showModeNotice",
  "hotkeys", "arrangeAll", "editor", "fullScreen", "keys", "action", "id", "name", "hotkey", "arrangeOnSwitch", "displays", "label",
  "guides", "vertical", "horizontal", "zones", "rules", "app", "display",
  "zone", "onlyWhen", "x", "y", "w", "h", "wide", "standard",
}
local KEY_RANK = {}
for i, k in ipairs(KEY_ORDER) do KEY_RANK[k] = i end

-- Keys whose value is an object (not a list), so an empty one is written {}.
local OBJECT_KEYS = { settings = true, hotkeys = true, displays = true,
                      guides = true, knownDisplays = true }

local function encodeString(s)
  s = s:gsub('[%c"\\]', function(c)
    local map = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n',
                  ['\t'] = '\\t', ['\r'] = '\\r' }
    return map[c] or string.format("\\u%04x", c:byte())
  end)
  return '"' .. s .. '"'
end

local function encodeNumber(n)
  if n == math.floor(n) and math.abs(n) < 1e15 then
    return string.format("%d", n)
  end
  local s = string.format("%.4f", n):gsub("0+$", ""):gsub("%.$", "")
  return s
end

local function encode(v, indent, parentKey)
  local t = type(v)
  if t == "string" then return encodeString(v) end
  if t == "number" then return encodeNumber(v) end
  if t == "boolean" then return tostring(v) end
  if t ~= "table" then return "null" end

  local pad, inner = string.rep("  ", indent), string.rep("  ", indent + 1)
  local list = isList(v)
  if list == nil then
    return OBJECT_KEYS[parentKey] and "{}" or "[]"
  end
  if list then
    -- Lists of plain numbers or words (like guide positions) go on one line.
    local plain = true
    for _, x in ipairs(v) do
      if type(x) == "table" or type(x) == "string" then plain = false end
    end
    if plain then
      local parts = {}
      for _, x in ipairs(v) do parts[#parts + 1] = encode(x, 0, parentKey) end
      return "[" .. table.concat(parts, ", ") .. "]"
    end
    -- Short lists of plain values (like zone rectangles) stay on one line.
    local simple = true
    for _, x in ipairs(v) do
      if type(x) == "table" then
        for _, y in pairs(x) do if type(y) == "table" then simple = false end end
      end
    end
    local parts = {}
    for _, x in ipairs(v) do
      if type(x) == "table" and simple then
        local fields = {}
        local keys = {}
        for k in pairs(x) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b)
          local ra, rb = KEY_RANK[a] or 999, KEY_RANK[b] or 999
          if ra ~= rb then return ra < rb end
          return tostring(a) < tostring(b)
        end)
        for _, k in ipairs(keys) do
          fields[#fields + 1] = encodeString(tostring(k)) .. ": " .. encode(x[k], 0, k)
        end
        parts[#parts + 1] = inner .. "{ " .. table.concat(fields, ", ") .. " }"
      else
        parts[#parts + 1] = inner .. encode(x, indent + 1, parentKey)
      end
    end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "]"
  end

  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local ra, rb = KEY_RANK[a] or 999, KEY_RANK[b] or 999
    if ra ~= rb then return ra < rb end
    return tostring(a) < tostring(b)
  end)
  local parts = {}
  for _, k in ipairs(keys) do
    parts[#parts + 1] = inner .. encodeString(tostring(k)) .. ": " .. encode(v[k], indent + 1, k)
  end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
end
M.encode = function(v) return encode(v, 0, nil) end

---------------------------------------------------------------------------
-- Load / save
---------------------------------------------------------------------------
M.lastSaveTime = 0

function M.save(cfg, log)
  hs.fs.mkdir(M.dir)
  local tmp = M.path .. ".tmp"
  local f, err = io.open(tmp, "w")
  if not f then
    if log then log.e("Could not write config: " .. tostring(err)) end
    return false
  end
  f:write(M.encode(cfg), "\n")
  f:close()
  os.rename(tmp, M.path)          -- swap in the new file in one step
  M.lastSaveTime = hs.timer.secondsSinceEpoch()
  return true
end

-- Upgrade a config file written by an older version. Returns true if changed.
local function migrate(cfg)
  local changed = false
  if cfg.testLayout then        -- Stage 1 test layout, replaced by modes
    cfg.testLayout = nil
    changed = true
  end
  for _, mode in ipairs(type(cfg.modes) == "table" and cfg.modes or {}) do
    if mode.id == "off" and mode.name == "Off" then   -- renamed in 0.2.1
      mode.name = "Auto Snap Off"
      changed = true
    end
  end
  if (cfg.version or 1) < M.defaults.version then
    cfg.version = M.defaults.version
    changed = true
  end
  return changed
end

-- Basic sanity checks so one bad value doesn't break everything.
local function sanitize(cfg)
  local s = cfg.settings
  if type(s.gap) ~= "number" or s.gap < 0 then s.gap = M.defaults.settings.gap end
  if type(cfg.ignoreApps) ~= "table" then cfg.ignoreApps = deepCopy(M.defaults.ignoreApps) end
  if type(cfg.modes) ~= "table" or #cfg.modes == 0 then cfg.modes = deepCopy(M.defaults.modes) end
  for _, mode in ipairs(cfg.modes) do
    mode.id = tostring(mode.id or mode.name or "mode"):lower()
    mode.name = mode.name or mode.id
    if mode.id ~= "off" then
      if type(mode.displays) ~= "table" then mode.displays = {} end
      if type(mode.rules) ~= "table" then mode.rules = {} end
    end
  end
  if type(cfg.knownDisplays) ~= "table" then cfg.knownDisplays = {} end
  if type(cfg.shortcuts) ~= "table" then cfg.shortcuts = {} end
  if type(s.hotkeys) ~= "table" then s.hotkeys = deepCopy(M.defaults.settings.hotkeys) end
end

-- Returns the config table. Never fails: falls back to defaults if needed.
-- `previous` is the config currently in use (kept if the file is broken).
-- Bring settings over from the old ZoneSnap folder (once). The old file
-- is copied, not moved, so it stays behind as a backup.
local function moveOldSettings(log)
  if hs.fs.attributes(M.path) or not hs.fs.attributes(M.oldPath) then return end
  local src = io.open(M.oldPath, "r")
  if not src then return end
  local text = src:read("*a")
  src:close()
  hs.fs.mkdir(M.dir)
  local dst = io.open(M.path, "w")
  if not dst then return end
  dst:write(text)
  dst:close()
  if log then log.i("Copied your settings from " .. M.oldPath .. " (the old file is kept as a backup)") end
end

function M.load(log, previous)
  moveOldSettings(log)
  local exists = hs.fs.attributes(M.path) ~= nil
  if not exists then
    local cfg = deepCopy(M.defaults)
    M.save(cfg, log)
    if log then log.i("Created default config at " .. M.path) end
    return cfg
  end

  local ok, cfg = pcall(hs.json.read, M.path)
  if not ok or type(cfg) ~= "table" then
    hs.alert.show("Pane Relief: config.json has a mistake in it.\n"
      .. "Using the last good settings. Check the Hammerspoon console.", 6)
    if log then log.e("Could not read " .. M.path .. " - is the JSON valid? " .. tostring(cfg)) end
    return previous or deepCopy(M.defaults)
  end

  if type(cfg.settings) ~= "table" then cfg.settings = {} end
  local migrated = migrate(cfg)
  local added = fillMissing(cfg, M.defaults) or migrated
  sanitize(cfg)
  if added then M.save(cfg, log) end   -- write new options so you can see them
  return cfg
end

-- Watch config.json and call onChange() when you save it in an editor.
function M.watch(onChange)
  hs.fs.mkdir(M.dir)
  local watcher = hs.pathwatcher.new(M.dir, function(paths)
    -- ignore the change we just made ourselves
    if hs.timer.secondsSinceEpoch() - M.lastSaveTime < 1.5 then return end
    for _, p in ipairs(paths) do
      if p:sub(-#"config.json") == "config.json" then
        onChange()
        return
      end
    end
  end)
  watcher:start()
  return watcher
end

return M
