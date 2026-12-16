-- menu.lua
-- The Pane Relief icon in the menu bar. It shows the current mode's name and
-- opens a menu to switch modes, set up app rules and reach other tools.

local M = {}
local ctx
local bar
local chooser

-- Open a file or folder with macOS's "open" tool. The path is handed over
-- directly (no shell), so unusual folder names can't be misread as commands.
local function openWithMac(args)
  local task = hs.task.new("/usr/bin/open", nil, args)
  if not task or not task:start() then hs.alert.show("Pane Relief: could not open that") end
end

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
    local d = ctx.modes.layout(mode, uuid)
    for i, zone in ipairs((d and d.zones) or {}) do
      choices[#choices + 1] = {
        text = "Zone " .. i .. "  ·  " .. ctx.displays.labelFor(screen),
        subText = describe(zone), uuid = uuid, zone = i,
      }
    end
    choices[#choices + 1] = {
      text = "Full screen  ·  " .. ctx.displays.labelFor(screen),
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

-- After changing a screen's layout, warn about rules whose zone is gone.
local function warnBrokenRules(uuid)
  local broken = ctx.displays.brokenRules(uuid)
  if #broken == 0 then return end
  local lines = {}
  for _, b in ipairs(broken) do
    lines[#lines + 1] = string.format("%s → zone %s (%s)", tostring(b.rule.app), tostring(b.rule.zone), b.mode.name)
  end
  hs.alert.show("These app rules point at zones that no longer exist:\n"
    .. table.concat(lines, "\n") .. "\nThey'll be skipped until you change them.", 6)
end

-- Submenu for managing each screen's layout in the current mode.
local function screensSubmenu(mode)
  local items = {}
  local uuids = {}
  for uuid in pairs(ctx.cfg.knownDisplays) do uuids[#uuids + 1] = uuid end
  table.sort(uuids, function(a, b)   -- connected screens first
    local ca, cb = ctx.displays.screenFor(a) ~= nil, ctx.displays.screenFor(b) ~= nil
    if ca ~= cb then return ca end
    return ctx.cfg.knownDisplays[a] < ctx.cfg.knownDisplays[b]
  end)

  for _, uuid in ipairs(uuids) do
    local name = ctx.cfg.knownDisplays[uuid]
    local connected = ctx.displays.screenFor(uuid) ~= nil
    local count = ctx.displays.zoneCount(mode, uuid)
    local sub = {}

    -- Summary across all modes
    local parts = {}
    for _, m in ipairs(ctx.modes.list()) do
      if m.id ~= "off" then
        local c = ctx.displays.zoneCount(m, uuid)
        parts[#parts + 1] = m.name .. ": " .. (c and (c .. (c == 1 and " zone" or " zones")) or "off")
      end
    end
    sub[#sub + 1] = { title = table.concat(parts, "  ·  "), disabled = true }
    sub[#sub + 1] = { title = "-" }
    sub[#sub + 1] = { title = "In " .. mode.name .. ":", disabled = true }

    sub[#sub + 1] = {
      title = count and "Reset to the starter layout" or "Give it the starter layout",
      fn = function()
        ctx.displays.resetLayout(mode, uuid)
        hs.alert.show(name .. ": starter layout (" .. mode.name .. ")", 1.5)
        warnBrokenRules(uuid)
      end,
    }
    for _, other in ipairs(uuids) do
      if other ~= uuid and ctx.displays.zoneCount(mode, other) then
        sub[#sub + 1] = {
          title = "Copy layout from " .. ctx.cfg.knownDisplays[other],
          fn = function()
            ctx.displays.copyLayout(mode, other, uuid)
            hs.alert.show(name .. ": copied layout from " .. ctx.cfg.knownDisplays[other], 1.5)
            warnBrokenRules(uuid)
          end,
        }
      end
    end
    if count then
      sub[#sub + 1] = {
        title = "Turn off zones on this screen in " .. mode.name,
        fn = function()
          ctx.displays.setOff(mode, uuid, true)
          hs.alert.show(name .. ": zones off in " .. mode.name .. "\nYour layout is kept", 2)
        end,
      }
    elseif ctx.displays.canTurnOn(mode, uuid) then
      table.insert(sub, 4, {
        title = "Turn zones back on in " .. mode.name,
        fn = function()
          ctx.displays.setOff(mode, uuid, false)
          hs.alert.show(name .. ": zones back on in " .. mode.name, 1.5)
        end,
      })
    end
    if not connected then
      sub[#sub + 1] = { title = "-" }
      sub[#sub + 1] = {
        title = "Forget this screen…",
        fn = function()
          local answer = hs.dialog.blockAlert("Forget " .. name .. "?",
            "Its layouts and app rules in every mode will be deleted. "
            .. "If you plug it in again it gets the starter layouts.", "Forget", "Cancel")
          if answer == "Forget" then ctx.displays.forget(uuid) end
        end,
      }
    end

    items[#items + 1] = {
      title = name .. (connected and "" or "  (not connected)")
        .. "  —  " .. (count and (count .. (count == 1 and " zone" or " zones")) or "zones off"),
      menu = sub,
    }
  end
  if #items == 0 then items[1] = { title = "No screens yet", disabled = true } end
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
        or "   Pane Relief is paused", disabled = true }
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
      title = ignored and ("Allow Pane Relief to move " .. name .. " again") or ("Never move " .. name),
      fn = function() ctx.rules.setIgnored(app, not ignored) end,
    }
  end
  if not off then
    items[#items + 1] = { title = "App rules in " .. current.name, menu = rulesSubmenu(current) }
    items[#items + 1] = { title = "Screens in " .. current.name, menu = screensSubmenu(current) }
  end
  -- Zone editor: one entry per connected screen
  local editKeys = ctx.hotkeys.pretty(ctx:settings().hotkeys.editor)
  local screens = hs.screen.allScreens()
  local editMode = off and (ctx.modes.get(ctx.cfg.lastMode) or current) or current
  if #screens == 1 then
    items[#items + 1] = {
      title = "Edit " .. editMode.name .. " zones…" .. (editKeys ~= "" and ("   " .. editKeys) or ""),
      fn = function() ctx.editor.open(screens[1]) end,
    }
  else
    local sub = {}
    for _, screen in ipairs(screens) do
      sub[#sub + 1] = { title = ctx.displays.labelFor(screen), fn = function() ctx.editor.open(screen) end }
    end
    sub[#sub + 1] = { title = "-" }
    sub[#sub + 1] = { title = (editKeys ~= "" and (editKeys .. " opens it on the screen under the mouse") or ""), disabled = true }
    items[#items + 1] = { title = "Edit " .. editMode.name .. " zones on…", menu = sub }
  end

  -- Keyboard shortcuts
  items[#items + 1] = { title = "Keyboard shortcuts", menu = ctx.shortcutsMenu.submenu() }

  -- Housekeeping
  items[#items + 1] = { title = "-" }
  items[#items + 1] = {
    title = "Open settings file",
    fn = function() openWithMac({ "-t", ctx.config.path }) end,
  }
  items[#items + 1] = {
    title = "Show settings backups",
    disabled = not hs.fs.attributes(ctx.config.backupDir),
    fn = function() openWithMac({ ctx.config.backupDir }) end,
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
  bar:setTooltip("Pane Relief: " .. mode.name .. " mode")
end

M._buildMenu = function() return buildMenu() end  -- for testing
M.describeZone = describe

function M.start()
  if bar then bar:delete() end
  bar = hs.menubar.new(true, "PaneRelief")
  bar:setMenu(buildMenu)
  M.update()
end

function M.stop()
  if bar then bar:delete() end
  bar = nil
end

return M
