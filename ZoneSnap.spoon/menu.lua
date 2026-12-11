-- menu.lua
-- The ZoneSnap icon in the menu bar. It shows the current mode's name and
-- opens a menu to switch modes, set up app rules and reach other tools.

local M = {}
local ctx
local bar
local chooser

function M.init(main) ctx = main end

-- Short description of a zone, e.g. "left 25%, full height"
local function describe(zone)
  local function span(start, size, a, b, c)
    if size >= 99.5 then return "full " .. c end
    if start <= 0.5 then return a .. " " .. math.floor(size + 0.5) .. "%" end
    if start + size >= 99.5 then return b .. " " .. math.floor(size + 0.5) .. "%" end
    return "middle " .. math.floor(size + 0.5) .. "%"
  end
  local w = span(zone.x, zone.w, "left", "right", "width")
  local h = span(zone.y, zone.h, "top", "bottom", "height")
  return w .. ", " .. h
end

local function screenName(uuid)
  return ctx.cfg.knownDisplays[uuid] or "unknown screen"
end

-- Pop up a searchable list of zones; picking one makes `app` always open there.
local function chooseZoneFor(app)
  local mode = ctx.modes.current()
  local choices = {}
  for _, screen in ipairs(hs.screen.allScreens()) do
    local uuid = screen:getUUID()
    local d = mode.displays[uuid]
    for i, zone in ipairs((d and d.zones) or {}) do
      choices[#choices + 1] = {
        text = "Zone " .. i .. "  ·  " .. screen:name(),
        subText = describe(zone), uuid = uuid, zone = i,
      }
    end
    choices[#choices + 1] = {
      text = "Full screen  ·  " .. screen:name(),
      subText = "the whole usable area", uuid = uuid, zone = "full",
    }
  end
  if chooser then chooser:delete() end
  chooser = hs.chooser.new(function(choice)
    if not choice then return end
    local screen = hs.screen.find(choice.uuid)
    if screen then
      ctx.rules.setRule(app, screen, choice.zone)
      hs.alert.show(app:name() .. " → " .. choice.text .. "  (" .. mode.name .. ")", 1.5)
    end
  end)
  chooser:placeholderText("Where should " .. app:name() .. " open in " .. mode.name .. "?")
  chooser:choices(choices)
  chooser:show()
end

-- Submenu listing the current mode's app rules, each with a Remove option.
local function rulesSubmenu(mode)
  local items = {}
  for _, rule in ipairs(mode.rules or {}) do
    local where = tostring(rule.zone) == "full" and "Full screen" or ("Zone " .. tostring(rule.zone))
    local screen = rule.display and screenName(rule.display) or "main screen"
    items[#items + 1] = {
      title = tostring(rule.app) .. "  →  " .. where .. "  ·  " .. screen,
      menu = { { title = "Remove this rule", fn = function() ctx.rules.removeRule(mode, rule) end } },
    }
  end
  if #items == 0 then
    items[1] = { title = "No app rules yet", disabled = true }
  end
  return items
end

local function buildMenu()
  local items = {}
  local current = ctx.modes.current()
  local off = current.id == "off"

  -- Modes
  for _, mode in ipairs(ctx.modes.list()) do
    local keys = ctx.hotkeys.pretty(mode.hotkey)
    items[#items + 1] = {
      title = mode.name .. (keys ~= "" and ("   " .. keys) or ""),
      checked = mode.id == current.id,
      fn = function() ctx.modes.switch(mode.id) end,
    }
  end
  if off then
    items[#items + 1] = {
      title = ctx:settings().snapInOffMode and "   Apps aren't placed automatically; Shift-drag still works"
        or "   ZoneSnap is paused", disabled = true }
  end

  -- Arranging and app rules
  items[#items + 1] = { title = "-" }
  local arrangeKeys = ctx.hotkeys.pretty(ctx:settings().hotkeys.arrangeAll)
  items[#items + 1] = {
    title = "Arrange all" .. (arrangeKeys ~= "" and ("   " .. arrangeKeys) or ""),
    disabled = off,
    fn = function() ctx.rules.arrangeAll() end,
  }

  -- The app you were using before opening this menu
  local app = hs.application.frontmostApplication()
  if app and app:bundleID() ~= "org.hammerspoon.Hammerspoon" then
    local name = app:name()
    local ignored = ctx.rules.isIgnored(app)
    items[#items + 1] = {
      title = "Put " .. name .. " in a zone…",
      disabled = off or ignored,
      fn = function() chooseZoneFor(app) end,
    }
    items[#items + 1] = {
      title = ignored and ("Allow ZoneSnap to move " .. name .. " again") or ("Never move " .. name),
      fn = function() ctx.rules.setIgnored(app, not ignored) end,
    }
  end
  if not off then
    items[#items + 1] = { title = "App rules in " .. current.name, menu = rulesSubmenu(current) }
  end
  items[#items + 1] = { title = "Edit zones…  (coming in Stage 5)", disabled = true }

  -- Housekeeping
  items[#items + 1] = { title = "-" }
  items[#items + 1] = {
    title = "Open settings file",
    fn = function() hs.execute("open -t " .. string.format("%q", ctx.config.path)) end,
  }
  items[#items + 1] = { title = "Reload settings", fn = function() ctx:reloadConfig() end }
  items[#items + 1] = { title = "Open Hammerspoon console", fn = function() hs.openConsole() end }
  return items
end

-- Refresh the menu bar title (call after the mode changes).
function M.update()
  if not bar then return end
  local mode = ctx.modes.current()
  bar:setTitle("▦ " .. mode.name)
  bar:setTooltip("ZoneSnap: " .. mode.name .. " mode")
end

function M.start()
  if bar then bar:delete() end
  bar = hs.menubar.new(true, "ZoneSnap")
  bar:setMenu(buildMenu)
  M.update()
end

function M.stop()
  if bar then bar:delete() end
  bar = nil
end

return M
