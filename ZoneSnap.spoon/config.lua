-- config.lua
-- Loads and saves ZoneSnap's settings file (config.json).
--
-- The file lives at ~/.hammerspoon/ZoneSnap/config.json, OUTSIDE the Spoon
-- folder, so updating the Spoon never wipes out your layouts.
--
-- On first run the file is created with sensible defaults. If you edit it by
-- hand and save, ZoneSnap notices and reloads it automatically. If you make a
-- typo that breaks the JSON, ZoneSnap shows a warning, keeps running with the
-- last good settings, and does NOT overwrite your file.

local M = {}

M.dir = hs.configdir .. "/ZoneSnap"
M.path = M.dir .. "/config.json"

---------------------------------------------------------------------------
-- Defaults: what a brand-new config.json contains.
-- All zone numbers are PERCENTAGES of the screen's usable area (the part not
-- covered by the menu bar or the Dock). x/y = top-left corner, w/h = size.
---------------------------------------------------------------------------
M.defaults = {
  version = 1,
  settings = {
    gap = 8,                 -- space in points between windows and screen edges
    snapModifier = "shift",  -- hold this while dragging a window to show zones
    spanModifier = "cmd",    -- hold this too to stretch across several zones
    snapInOffMode = true,    -- (Stage 2) keep Shift-drag working in "Off" mode
    showModeNotice = true,   -- (Stage 2) brief on-screen notice on mode change
  },
  -- Apps ZoneSnap will never move. Use the name shown in the menu bar.
  ignoreApps = { "System Settings", "Alfred", "Raycast", "1Password",
                 "Archive Utility", "Installer", "Software Update" },
  -- Stage 1 test layout, used on every display until per-display layouts
  -- arrive. "wide" is used for ultrawide screens (at least 2x wider than tall),
  -- "standard" for everything else.
  testLayout = {
    wide = {
      { x = 0,  y = 0,  w = 25, h = 100 },
      { x = 25, y = 0,  w = 50, h = 100 },
      { x = 75, y = 0,  w = 25, h = 50 },
      { x = 75, y = 50, w = 25, h = 50 },
    },
    standard = {
      { x = 0,  y = 0, w = 50, h = 100 },
      { x = 50, y = 0, w = 50, h = 100 },
    },
  },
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
  "version", "settings", "ignoreApps", "activeMode", "modes", "testLayout",
  "gap", "snapModifier", "spanModifier", "snapInOffMode", "showModeNotice",
  "hotkeys", "id", "name", "hotkey", "arrangeOnSwitch", "displays", "label",
  "guides", "vertical", "horizontal", "zones", "rules", "app", "display",
  "zone", "x", "y", "w", "h", "wide", "standard",
}
local KEY_RANK = {}
for i, k in ipairs(KEY_ORDER) do KEY_RANK[k] = i end

-- Keys whose value is an object (not a list), so an empty one is written {}.
local OBJECT_KEYS = { settings = true, hotkeys = true, displays = true,
                      guides = true, testLayout = true }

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

-- Basic sanity checks so one bad value doesn't break everything.
local function sanitize(cfg)
  local s = cfg.settings
  if type(s.gap) ~= "number" or s.gap < 0 then s.gap = M.defaults.settings.gap end
  if type(cfg.ignoreApps) ~= "table" then cfg.ignoreApps = deepCopy(M.defaults.ignoreApps) end
end

-- Returns the config table. Never fails: falls back to defaults if needed.
-- `previous` is the config currently in use (kept if the file is broken).
function M.load(log, previous)
  local exists = hs.fs.attributes(M.path) ~= nil
  if not exists then
    local cfg = deepCopy(M.defaults)
    M.save(cfg, log)
    if log then log.i("Created default config at " .. M.path) end
    return cfg
  end

  local ok, cfg = pcall(hs.json.read, M.path)
  if not ok or type(cfg) ~= "table" then
    hs.alert.show("ZoneSnap: config.json has a mistake in it.\n"
      .. "Using the last good settings. Check the Hammerspoon console.", 6)
    if log then log.e("Could not read " .. M.path .. " - is the JSON valid? " .. tostring(cfg)) end
    return previous or deepCopy(M.defaults)
  end

  if type(cfg.settings) ~= "table" then cfg.settings = {} end
  local added = fillMissing(cfg, M.defaults)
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
