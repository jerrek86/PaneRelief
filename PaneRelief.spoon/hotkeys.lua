-- hotkeys.lua
-- Turns shortcut text from config.json (like "ctrl+alt+1") into real
-- keyboard shortcuts, and warns you about typos and clashes.
--
-- Shortcut format: modifiers and a key joined with "+".
--   Modifiers: ctrl (control), alt (option), cmd (command), shift
--   Keys: a-z, 0-9, f1-f20, left, right, up, down, space, return, tab, ...
--   Examples: "ctrl+alt+1", "cmd+shift+left", "ctrl+alt+cmd+f"
-- An empty string "" means "no shortcut".

local M = {}
local bound = {}   -- shortcuts currently active
local pending = {} -- shortcuts that failed to switch on; retried every few seconds
local log
local checker      -- timer that makes sure our shortcuts stay switched on

local MODIFIERS = {
  ctrl = "ctrl", control = "ctrl", ["⌃"] = "ctrl",
  alt = "alt", option = "alt", opt = "alt", ["⌥"] = "alt",
  cmd = "cmd", command = "cmd", ["⌘"] = "cmd",
  shift = "shift", ["⇧"] = "shift",
}
local SYMBOLS = { ctrl = "⌃", alt = "⌥", shift = "⇧", cmd = "⌘" }
local ORDER = { "ctrl", "alt", "shift", "cmd" }

-- "ctrl+alt+1" -> { mods = {"ctrl","alt"}, key = "1" }, or nil + error text
function M.parse(text)
  if type(text) ~= "string" or text:match("^%s*$") then return nil end
  local parts = {}
  for p in text:gmatch("[^+]+") do parts[#parts + 1] = p:match("^%s*(.-)%s*$") end
  if text:sub(-1) == "+" then parts[#parts + 1] = "+" end
  local key = table.remove(parts)
  if not key or key == "" then return nil, "no key in \"" .. text .. "\"" end
  local have = {}
  for _, p in ipairs(parts) do
    local m = MODIFIERS[p:lower()]
    if not m then return nil, "unknown modifier \"" .. p .. "\" in \"" .. text .. "\"" end
    have[m] = true
  end
  local mods = {}
  for _, m in ipairs(ORDER) do if have[m] then mods[#mods + 1] = m end end
  key = key:lower()
  return { mods = mods, key = key }
end

-- The same shortcut always gives the same id, however it's written
-- ("alt+ctrl+K" and "ctrl+option+k" -> "ctrl+alt+k"). nil if empty or invalid.
function M.id(text)
  local hk = M.parse(text)
  if not hk then return nil end
  return table.concat(hk.mods, "+") .. "+" .. hk.key
end

-- Nice display form, e.g. "⌃⌥1"
function M.pretty(text)
  local hk = M.parse(text)
  if not hk then return "" end
  local s = ""
  for _, m in ipairs(hk.mods) do s = s .. SYMBOLS[m] end
  return s .. hk.key:upper()
end

function M.unbindAll()
  for _, hk in ipairs(bound) do pcall(function() hk:delete() end) end
  bound, pending = {}, {}
end

local function tryBind(hk, item)
  local ok, result = pcall(hs.hotkey.bind, hk.mods, hk.key, function() item.fn(item) end)
  if ok and result then
    item._hk = result
    bound[#bound + 1] = result
    return true
  end
  return false
end

-- Every few seconds, switch back on any of our shortcuts that something
-- else switched off, and retry any that couldn't be switched on before.
local function keepEnabled()
  local still = {}
  for _, p in ipairs(pending) do
    if tryBind(p.hk, p.item) then
      if log then log.i("Shortcut " .. M.pretty(p.item.keys) .. " (" .. p.item.label .. ") is working now") end
    else
      still[#still + 1] = p
    end
  end
  pending = still
  local active = {}
  for _, h in ipairs(hs.hotkey.getHotkeys()) do active[h] = true end
  for _, hk in ipairs(bound) do
    if not active[hk] then
      if log then log.w("A shortcut was switched off by something else; switching it back on") end
      hk:enable()
    end
  end
end

-- Bind a list of { keys = "ctrl+alt+1", label = "Work mode", fn = function }.
-- fn is called with its own list entry; entry._hk is the live shortcut.
-- An entry with `problem` set is reported instead of switched on.
-- Problems (typos, two actions on the same keys, keys macOS refuses) are
-- reported in one alert and in the Hammerspoon console.
function M.bindAll(list, logger)
  log = logger or log
  M.unbindAll()
  local problems, used = {}, {}
  for _, item in ipairs(list) do
    if item.problem then
      problems[#problems + 1] = item.label .. ": " .. item.problem
    elseif item.keys and item.keys ~= "" then
      local hk, err = M.parse(item.keys)
      if not hk then
        problems[#problems + 1] = item.label .. ": " .. err
      else
        local id = table.concat(hk.mods, "+") .. "+" .. hk.key
        if used[id] then
          problems[#problems + 1] = item.label .. " and " .. used[id]
            .. " both use " .. M.pretty(item.keys)
        else
          used[id] = item.label
          if not tryBind(hk, item) then
            pending[#pending + 1] = { hk = hk, item = item }
            problems[#problems + 1] = item.label .. ": couldn't switch on " .. M.pretty(item.keys)
              .. " (will keep trying)"
          end
        end
      end
    end
  end
  if not checker then checker = hs.timer.doEvery(5, keepEnabled) end
  if #problems > 0 then
    local msg = "Pane Relief shortcut problems:\n" .. table.concat(problems, "\n")
    if log then log.w(msg) end
    hs.alert.show(msg, 6)
  end
  return problems
end

return M
