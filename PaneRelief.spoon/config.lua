-- config.lua
-- Loads and saves Pane Relief's settings file (config.json).
--
-- The file lives at ~/.hammerspoon/PaneRelief/config.json, OUTSIDE the Spoon
-- folder, so updating the Spoon never wipes out your layouts.
--
-- On first run the file is created with sensible defaults. If you edit it by
-- hand and save, Pane Relief notices and reloads it automatically.
--
-- Copies of your settings are kept in the "backups" folder next to it. If you
-- make a typo that breaks the file, Pane Relief warns you, carries on with your
-- last good settings, and keeps the broken version in "backups" so nothing
-- you typed is lost.

local M = {}

M.dir = hs.configdir .. "/PaneRelief"
M.path = M.dir .. "/config.json"
M.backupDir = M.dir .. "/backups"
local KEEP_BACKUPS = 20        -- how many older copies to keep
local BACKUP_EVERY = 60 * 60   -- at most one routine backup an hour (seconds)
-- Before 1.0.1 the app was called ZoneSnap and kept its settings here.
M.oldPath = hs.configdir .. "/ZoneSnap/config.json"

---------------------------------------------------------------------------
-- Defaults: what a brand-new config.json contains.
-- All zone numbers are PERCENTAGES of the screen's usable area (the part not
-- covered by the menu bar or the Dock). x/y = top-left corner, w/h = size.
---------------------------------------------------------------------------
M.defaults = {
  version = 3,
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
  "hotkeys", "arrangeAll", "editor", "fullScreen", "keys", "action", "id", "name", "hotkey", "arrangeOnSwitch", "displays", "label", "off",
  "guides", "vertical", "horizontal", "zones", "rules", "app", "bundleID", "display",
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
-- What config.json contained the last time we read or wrote it. If the file
-- says something else, somebody edited it outside Pane Relief.
M.knownText = nil

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

-- Write a file and make sure it really arrived on disk. Returns true, or
-- false plus the reason. The new file is swapped in as one step, so a failure
-- can never leave a half-written file behind.
local function writeFile(path, text)
  local tmp = path .. ".tmp"
  local f, err = io.open(tmp, "w")
  if not f then return false, err end
  local ok, werr = f:write(text)
  local closed, cerr = f:close()
  if not ok or not closed or readFile(tmp) ~= text then
    os.remove(tmp)
    return false, werr or cerr or "the file came out incomplete"
  end
  local renamed, rerr = os.rename(tmp, path)
  if not renamed then os.remove(tmp); return false, rerr end
  return true
end

-- Names of the backups whose names match `pattern`, oldest first.
local function listBackups(pattern)
  local names = {}
  if hs.fs.attributes(M.backupDir) then
    for name in hs.fs.dir(M.backupDir) do
      if name:match(pattern) then names[#names + 1] = name end
    end
  end
  table.sort(names)
  return names
end

local GOOD, BROKEN = "^config%-%d.*%.json$", "^broken%-%d.*%.json$"

local function addBackup(prefix, pattern, text, log)
  hs.fs.mkdir(M.dir)
  hs.fs.mkdir(M.backupDir)
  local names = listBackups(pattern)
  if #names > 0 and readFile(M.backupDir .. "/" .. names[#names]) == text then
    return names[#names]   -- the newest backup is already identical
  end
  local base = prefix .. os.date("%Y-%m-%d-%H%M%S")
  local name, n = base .. ".json", 1
  while hs.fs.attributes(M.backupDir .. "/" .. name) do
    n = n + 1
    name = base .. "_" .. n .. ".json"
  end
  local ok, err = writeFile(M.backupDir .. "/" .. name, text)
  if not ok then
    if log then log.e("Could not write a settings backup: " .. tostring(err)) end
    return nil
  end
  for i = 1, #names + 1 - KEEP_BACKUPS do os.remove(M.backupDir .. "/" .. names[i]) end
  return name
end

local function newestBackupAge()
  local names = listBackups(GOOD)
  local when = #names > 0 and hs.fs.attributes(M.backupDir .. "/" .. names[#names], "modification")
  return when and (os.time() - when) or math.huge
end

local function decode(text)
  local ok, cfg = pcall(hs.json.decode, text)
  if not ok or type(cfg) ~= "table" then return nil end
  -- Hammerspoon hands back the SAME empty list for every [] in the file, so
  -- adding to one would add to all of them. Copying gives each its own list.
  return deepCopy(cfg)
end

-- Save the settings. Returns true only if they are safely on disk; otherwise
-- shows a warning and returns false.
function M.save(cfg, log)
  hs.fs.mkdir(M.dir)
  local onDisk = readFile(M.path)
  if onDisk and onDisk ~= M.knownText then
    -- Edited outside Pane Relief a moment ago: keep that version too.
    local kept
    if decode(onDisk) then kept = addBackup("config-", GOOD, onDisk, log)
    else kept = addBackup("broken-", BROKEN, onDisk, log) end
    if not kept then   -- never overwrite something we couldn't keep a copy of
      hs.alert.show("Pane Relief couldn't save your settings:\nno room to back up the current file.", 5)
      return false
    end
    if log then log.w("config.json was changed by something else; kept that version in " .. M.backupDir) end
  elseif onDisk and newestBackupAge() > BACKUP_EVERY then
    addBackup("config-", GOOD, onDisk, log)
  end

  local text = M.encode(cfg) .. "\n"
  local ok, err = writeFile(M.path, text)
  if not ok then
    if log then log.e("Could not save settings: " .. tostring(err)) end
    hs.alert.show("Pane Relief couldn't save your settings.\n" .. tostring(err), 5)
    return false
  end
  M.knownText = text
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
    if type(mode) == "table" and mode.id == "off" and mode.name == "Off" then   -- renamed in 0.2.1
      mode.name = "Auto Snap Off"
      changed = true
    end
  end
  local version = tonumber(cfg.version) or 1
  if version < 3 then
    -- A screen switched off in a mode used to be simply missing. Now it's
    -- marked "off", so a missing one means "new, needs a starter layout".
    for _, mode in ipairs(type(cfg.modes) == "table" and cfg.modes or {}) do
      if type(mode) == "table" and type(mode.displays) == "table" and next(mode.displays) then
        for uuid, label in pairs(type(cfg.knownDisplays) == "table" and cfg.knownDisplays or {}) do
          if not mode.displays[uuid] then
            mode.displays[uuid] = { label = label, off = true, zones = {} }
          end
        end
      end
    end
  end
  if version < M.defaults.version or type(cfg.version) ~= "number" then
    cfg.version = M.defaults.version
    changed = true
  end
  return changed
end

-- Remove entries that don't belong in a list. Returns true if any were removed.
local function keepOnly(list, belongs)
  local removed = false
  for i = #list, 1, -1 do
    if not belongs(list[i]) then table.remove(list, i); removed = true end
  end
  return removed
end

-- Version 1.0.1 and earlier could write a new shortcut into every empty list
-- in the file (see the note in M.load). That put shortcuts among the zone
-- editor's guides, which crashed it, and among the app rules. Take them out.
-- Returns true if anything was repaired.
local function repairLists(cfg)
  local repaired = false
  local function isNumber(v) return type(v) == "number" end
  local function isZone(v)
    return type(v) == "table" and isNumber(v.x) and isNumber(v.y) and isNumber(v.w) and isNumber(v.h)
  end
  local function isRule(v) return type(v) == "table" and not (v.keys and v.action) end
  for _, mode in ipairs(cfg.modes) do
    if mode.rules and keepOnly(mode.rules, isRule) then repaired = true end
    for _, d in pairs(mode.displays or {}) do
      if type(d) == "table" then
        if type(d.zones) == "table" and keepOnly(d.zones, isZone) then repaired = true end
        if type(d.guides) == "table" then
          for _, axis in ipairs({ "vertical", "horizontal" }) do
            local list = d.guides[axis]
            if type(list) == "table" and keepOnly(list, isNumber) then repaired = true end
          end
        end
      end
    end
  end
  if keepOnly(cfg.ignoreApps, function(v) return type(v) == "string" end) then repaired = true end
  return repaired
end

-- Basic sanity checks so one bad value doesn't break everything.
local function sanitize(cfg)
  local s = cfg.settings
  if type(s.gap) ~= "number" or s.gap < 0 then s.gap = M.defaults.settings.gap end
  if type(cfg.ignoreApps) ~= "table" then cfg.ignoreApps = deepCopy(M.defaults.ignoreApps) end
  if type(cfg.modes) ~= "table" or #cfg.modes == 0 then cfg.modes = deepCopy(M.defaults.modes) end
  keepOnly(cfg.modes, function(v) return type(v) == "table" end)
  if #cfg.modes == 0 then cfg.modes = deepCopy(M.defaults.modes) end
  for _, mode in ipairs(cfg.modes) do
    mode.id = tostring(mode.id or mode.name or "mode"):lower()
    mode.name = mode.name or mode.id
    if mode.id ~= "off" then
      if type(mode.displays) ~= "table" then mode.displays = {} end
      if type(mode.rules) ~= "table" then mode.rules = {} end
      for uuid, d in pairs(mode.displays) do
        if type(d) ~= "table" then mode.displays[uuid] = nil
        elseif type(d.zones) ~= "table" then d.zones = {} end
      end
    end
  end
  if type(cfg.knownDisplays) ~= "table" then cfg.knownDisplays = {} end
  if type(cfg.shortcuts) ~= "table" then cfg.shortcuts = {} end
  if type(s.hotkeys) ~= "table" then s.hotkeys = deepCopy(M.defaults.settings.hotkeys) end
end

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

-- Turn the file's text into usable settings. Returns the settings and
-- whether anything had to be added or repaired, or nil if it's unusable.
local function understand(text, log)
  local cfg = decode(text or "")
  if not cfg or type(cfg.modes) ~= "table" or #cfg.modes == 0 then return nil end
  local ok, changed = pcall(function()
    if type(cfg.settings) ~= "table" then cfg.settings = {} end
    local migrated = migrate(cfg)
    local added = fillMissing(cfg, M.defaults)
    sanitize(cfg)
    local repaired = repairLists(cfg)
    if repaired and log then
      log.i("Repaired config.json: removed entries that had been saved in the wrong lists")
    end
    return migrated or added or repaired
  end)
  if not ok then
    if log then log.e("Could not use the settings: " .. tostring(changed)) end
    return nil
  end
  return cfg, changed
end

-- Returns the config table. Never fails.
-- `previous` is the config currently in use (kept if the file is broken).
-- With no previous one (at start-up) a broken file is replaced by your newest
-- good backup, or by the defaults if there isn't one.
function M.load(log, previous)
  moveOldSettings(log)
  local text = readFile(M.path)
  if not text and not hs.fs.attributes(M.path) then
    local cfg = deepCopy(M.defaults)
    M.knownText = nil
    M.save(cfg, log)
    if log then log.i("Created default config at " .. M.path) end
    return cfg
  end

  M.knownText = text
  local cfg, changed = understand(text, log)
  if cfg then
    addBackup("config-", GOOD, text, log)
    if changed then M.save(cfg, log) end   -- write new options so you can see them
    return cfg
  end

  -- The file is broken. Keep a copy of it before anything else happens.
  local kept = text and addBackup("broken-", BROKEN, text, log)
  if not kept then M.knownText = nil end   -- makes M.save refuse to overwrite it
  local note = kept and ("\nYour version is kept in backups/" .. kept) or ""
  if log then log.e("Could not read " .. M.path .. " - is the JSON valid?" .. note) end
  if previous then
    hs.alert.show("Pane Relief: config.json has a mistake in it.\nStill using your last good settings." .. note, 7)
    return previous
  end
  local names = listBackups(GOOD)
  for i = #names, 1, -1 do
    local restored = understand(readFile(M.backupDir .. "/" .. names[i]), log)
    if restored then
      if kept then M.save(restored, log) end
      if log then log.w("Restored settings from backups/" .. names[i]) end
      hs.alert.show("Pane Relief: config.json was damaged.\nRestored your last good settings." .. note, 8)
      return restored
    end
  end
  hs.alert.show("Pane Relief: config.json was damaged and there's no backup yet.\nStarting with the default settings." .. note, 8)
  return deepCopy(M.defaults)
end

-- Watch config.json and call onChange() when you save it in an editor.
function M.watch(onChange)
  hs.fs.mkdir(M.dir)
  local watcher = hs.pathwatcher.new(M.dir, function(paths)
    for _, p in ipairs(paths) do
      if p:sub(-#"/config.json") == "/config.json" then
        -- Ignore our own saves: only react if the contents are news to us.
        local text = readFile(M.path)
        if text and text ~= M.knownText then onChange() end
        return
      end
    end
  end)
  watcher:start()
  return watcher
end

return M
