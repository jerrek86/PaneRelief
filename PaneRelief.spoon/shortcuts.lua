-- shortcuts.lua
-- What Pane Relief's keyboard shortcuts DO: the built-in ones (modes, Arrange
-- all, Edit zones, Full screen) and your own custom shortcuts.
--
-- Custom shortcuts live in config.json under "shortcuts". The easiest way to
-- make them is ▦ → Keyboard shortcuts → Add a shortcut…, but you can also
-- write them by hand:
--
--   { "keys": "ctrl+alt+s", "action": "window", "zone": 3 }
--   { "keys": "ctrl+alt+m", "action": "app", "app": "Spotify", "zone": "full" }
--   { "keys": "ctrl+alt+d", "action": "window", "zone": 2, "onlyWhen": "Figma" }
--
--   keys      the key combination (see hotkeys.lua for the format)
--   action    "window" = move the window you're using right now
--             "app"    = open (or switch to) an app and put its window in the zone
--   app       for "app": the app's name as shown in the menu bar (or its bundle ID)
--   bundleID  optional, for "app": the app's permanent ID. Filled in for you
--             when you pick the app from the list; opens it more reliably.
--   zone      a zone number in the current mode, or "full" for Full screen
--   display   optional screen ID. Without it, "window" uses the screen the
--             window is on and "app" uses the screen under the mouse.
--   onlyWhen  optional app name: the shortcut only works while that app is
--             in front. In any other app the keys work as they normally would,
--             so the same keys can do different things in different apps.

local M = {}
local ctx
local waiting = {}   -- apps we're waiting on to open a window

function M.init(main) ctx = main end

local function lower(s) return tostring(s or ""):lower() end
local function say(msg) hs.alert.show(msg, 1.8) end

---------------------------------------------------------------------------
-- Working out where a window should go
---------------------------------------------------------------------------

-- Window frame for `zone` ("full" or a number) on `screen` in the current
-- mode, or nil plus a message saying why not.
function M.frameFor(screen, zone)
  local mode = ctx.modes.snappingMode()
  if not mode then return nil, "Pane Relief is paused (Auto Snap Off)" end
  local label = ctx.displays.labelFor(screen)
  local z
  if lower(zone) == "full" then
    z = ctx.geometry.FULL
  else
    local d = ctx.modes.layout(mode, screen:getUUID())
    if not d then return nil, label .. " has no zones in " .. mode.name end
    z = d.zones[tonumber(zone) or -1]
    if not z then
      return nil, "There's no zone " .. tostring(zone) .. " on " .. label .. " in " .. mode.name
    end
  end
  return ctx.geometry.windowFrame(screen, z, ctx:settings().gap)
end

-- The screen a shortcut asks for, or `fallback` if it doesn't name one.
local function screenFrom(display, fallback)
  if display and display ~= "" then
    local s = ctx.displays.screenFor(display)
    if not s then return nil, (ctx.cfg.knownDisplays[display] or "That screen") .. " isn't connected" end
    return s
  end
  return fallback
end

---------------------------------------------------------------------------
-- The two kinds of action
---------------------------------------------------------------------------

-- Move the window you're using into a zone.
function M.sendWindow(zone, display)
  local win = hs.window.focusedWindow()
  if not win then say("No window to move"); return end
  local ok, why = ctx.guard.canTouch(win, ctx.cfg)
  if not ok then say("Pane Relief doesn't move this window (" .. tostring(why) .. ")"); return end
  local screen, err = screenFrom(display, win:screen())
  if not screen then say(err); return end
  local frame, err2 = M.frameFor(screen, zone)
  if not frame then say(err2); return end
  ctx.rules.release(win:id())   -- your shortcut beats any automatic placement
  ctx.windows.place(win, frame)
end

local function findApp(name, bundleID)
  local want, wantID = lower(name), lower(bundleID)
  for _, app in ipairs(hs.application.runningApplications()) do
    local id = lower(app:bundleID())
    if (wantID ~= "" and id == wantID) or lower(app:name()) == want or id == want then return app end
  end
  return nil
end

-- An app's permanent ID, from its name. The name an app shows in the menu bar
-- isn't always its file name ("Code" is Visual Studio Code.app), so an ID is
-- the only sure way to open it. Returns nil if it can't be found.
local APP_FOLDERS = { "/Applications/", "/System/Applications/", "/Applications/Utilities/",
                      "/System/Applications/Utilities/", os.getenv("HOME") .. "/Applications/" }
function M.bundleFor(name)
  local running = findApp(name)
  if running and running:bundleID() then return running:bundleID() end
  for _, folder in ipairs(APP_FOLDERS) do
    local path = folder .. name .. ".app"
    if hs.fs.attributes(path) then
      local info = hs.application.infoForBundlePath(path)
      if info and info.CFBundleIdentifier then return info.CFBundleIdentifier end
    end
  end
  if name:find("%.") and not name:find(" ") and hs.application.pathForBundleID(name) then return name end
  return nil
end

-- Open an app (or switch to it if it's already open) and put its window in a zone.
function M.openApp(name, zone, display, bundleID)
  local screen, err = screenFrom(display, hs.mouse.getCurrentScreen())
  if not screen then say(err); return end
  local frame, err2 = M.frameFor(screen, zone)
  if not frame then say(err2); return end

  -- This shortcut decides where the app goes, so its app rule (if it has
  -- one) shouldn't move it somewhere else as it opens.
  if not bundleID or bundleID == "" then bundleID = M.bundleFor(name) end
  ctx.rules.holdOffLaunch(name, 5)
  if bundleID then ctx.rules.holdOffLaunch(bundleID, 5) end

  local opened
  if bundleID then opened = hs.application.launchOrFocusByBundleID(bundleID) end
  if not opened then opened = hs.application.launchOrFocus(name) end
  if not opened then say("Couldn't open " .. name); return end

  -- Wait (up to 10 seconds) for a window we're allowed to move.
  if waiting[name] then waiting[name]:stop() end
  local started = hs.timer.secondsSinceEpoch()
  waiting[name] = hs.timer.doEvery(0.1, function()
    local app = findApp(name, bundleID)
    local win = app and (app:focusedWindow() or app:mainWindow())
    if win and ctx.guard.canTouch(win, ctx.cfg) then
      waiting[name]:stop(); waiting[name] = nil
      -- Work the spot out again: the mode may have changed while it opened.
      local spot = M.frameFor(screen, zone)
      if spot then ctx.rules.placeAndHold(win, spot) end
      win:focus()
    elseif hs.timer.secondsSinceEpoch() - started > 10 then
      waiting[name]:stop(); waiting[name] = nil
    end
  end)
end

-- Stop waiting for apps to open (Pane Relief is stopping).
function M.stop()
  for name, t in pairs(waiting) do t:stop(); waiting[name] = nil end
end

function M.run(sc)
  if sc.action == "app" then M.openApp(sc.app, sc.zone, sc.display, sc.bundleID)
  else M.sendWindow(sc.zone, sc.display) end
end

---------------------------------------------------------------------------
-- Describing and checking custom shortcuts
---------------------------------------------------------------------------

-- Plain-language description, e.g. "Open Slack in zone 2 (only in Figma)"
function M.describe(sc)
  local where = lower(sc.zone) == "full" and "Full screen" or ("zone " .. tostring(sc.zone))
  local screen = ""
  if sc.display and sc.display ~= "" then
    screen = " on " .. (ctx.cfg.knownDisplays[sc.display] or "another screen")
  end
  local text
  if sc.action == "app" then
    text = "Open " .. tostring(sc.app) .. " in " .. where .. screen
  else
    text = "Front window → " .. where .. screen
  end
  if sc.onlyWhen and sc.onlyWhen ~= "" then text = text .. "  (only in " .. sc.onlyWhen .. ")" end
  return text
end

-- What's wrong with a hand-written shortcut, or nil if it's fine.
function M.problem(sc)
  if type(sc) ~= "table" then return "not a shortcut" end
  if sc.action ~= "window" and sc.action ~= "app" then
    return "\"action\" must be \"window\" or \"app\""
  end
  if sc.action == "app" and (type(sc.app) ~= "string" or sc.app == "") then
    return "no \"app\" given"
  end
  local n = tonumber(sc.zone)
  if lower(sc.zone) ~= "full" and not (n and n >= 1 and n == math.floor(n)) then
    return "\"zone\" must be a zone number or \"full\""
  end
  return nil
end

---------------------------------------------------------------------------
-- The full list of shortcuts
---------------------------------------------------------------------------

-- Built-in actions with a shortcut in settings.hotkeys
M.BUILT_IN = {
  { id = "arrangeAll", label = "Arrange all", fn = function() ctx.rules.arrangeAll() end },
  { id = "editor",     label = "Edit zones",  fn = function() ctx.editor.open() end },
  { id = "fullScreen", label = "Front window → Full screen", fn = function() M.sendWindow("full") end },
}

-- Every Pane Relief shortcut as { keys, label, fn, onlyWhen, problem, ref }.
-- `ref` says where it's stored, so the recorder can change it.
function M.allItems()
  local list = {}
  for _, mode in ipairs(ctx.modes.list()) do
    list[#list + 1] = {
      keys = mode.hotkey, label = mode.id == "off" and mode.name or (mode.name .. " mode"),
      fn = function() ctx.modes.switch(mode.id) end,
      ref = { kind = "mode", mode = mode },
    }
  end
  local hk = ctx:settings().hotkeys or {}
  for _, b in ipairs(M.BUILT_IN) do
    list[#list + 1] = { keys = hk[b.id], label = b.label, fn = b.fn, ref = { kind = "setting", id = b.id } }
  end
  for _, sc in ipairs(ctx.cfg.shortcuts or {}) do
    if type(sc) == "table" then
      local onlyWhen = (type(sc.onlyWhen) == "string" and sc.onlyWhen ~= "") and sc.onlyWhen or nil
      list[#list + 1] = {
        keys = sc.keys, label = M.describe(sc), onlyWhen = onlyWhen, problem = M.problem(sc),
        fn = function() M.run(sc) end,
        ref = { kind = "custom", shortcut = sc },
      }
    end
  end
  return list
end

-- Let a key press through to the app in front, as if Pane Relief wasn't there.
local function passThrough(item)
  local hk, parsed = item._hk, ctx.hotkeys.parse(item.keys)
  if not hk or not parsed then return end
  hk:disable()
  hs.eventtap.keyStroke(parsed.mods, parsed.key, 0)
  ctx.timers.after(0.1, function() hk:enable() end)
end

local function frontIs(name)
  local app = hs.application.frontmostApplication()
  return app and (lower(app:name()) == lower(name) or lower(app:bundleID()) == lower(name))
end

-- The list handed to hotkeys.bindAll. Shortcuts limited to certain apps
-- ("onlyWhen") that share the same keys are joined into one, which picks
-- the right action for the app in front (or lets the keys through).
function M.bindingList()
  local out, conditional, order, plainIds = {}, {}, {}, {}
  local items = M.allItems()
  for _, item in ipairs(items) do
    local id = ctx.hotkeys.id(item.keys)
    if id and not item.onlyWhen and not item.problem then plainIds[id] = true end
  end
  for _, item in ipairs(items) do
    local id = ctx.hotkeys.id(item.keys)
    if item.onlyWhen and id and not item.problem and not plainIds[id] then
      if not conditional[id] then conditional[id] = {}; order[#order + 1] = id end
      table.insert(conditional[id], item)
    else
      out[#out + 1] = item   -- clashes here get reported by bindAll
    end
  end
  for _, id in ipairs(order) do
    local group = conditional[id]
    local labels = {}
    for _, g in ipairs(group) do labels[#labels + 1] = g.label end
    out[#out + 1] = {
      keys = group[1].keys, label = table.concat(labels, " / "),
      fn = function(self)
        for _, g in ipairs(group) do
          if frontIs(g.onlyWhen) then g.fn(); return end
        end
        passThrough(self)
      end,
    }
  end
  return out
end

return M
