-- rules.lua
-- App rules: "this app goes in that zone".
--
-- A rule in config.json looks like:
--   { "app": "Slack", "display": "<screen ID>", "zone": 3 }
--     app      the app's name as shown in the menu bar (or its bundle ID)
--     display  which screen (leave it out to mean your main screen)
--     zone     the zone number, or "full" for the Full screen zone
--
-- Rules are applied ONLY at these moments, never continuously:
--   * when the app launches: Pane Relief waits for its first window, places it,
--     then re-checks for about 1.5 seconds in case the app restores its own
--     saved position. Only the FIRST window is placed; later windows are
--     left alone.
--   * when you run "Arrange all" (Ctrl+Option+A)
--   * when you switch to a mode that has "arrangeOnSwitch": true
-- Nothing happens in "Auto Snap Off" mode.
--
-- If an app has several rules in the same mode, "Arrange all" puts its
-- first window in the first rule's zone, its second window in the second
-- rule's zone, and so on.

local M = {}
local ctx
local appWatcher
local waiting = {}   -- apps we're waiting on for a first window (by process ID)
local retries = {}   -- re-check timers for recently placed windows

local holdOff = {}   -- app name -> time until which its launch rule is skipped
local RETRY_TIMES = { 0.3, 0.6, 1.0, 1.5 }  -- seconds after placing
local FIRST_WINDOW_TIMEOUT = 10              -- give up waiting after this long

function M.init(main) ctx = main end

local function lower(s) return tostring(s or ""):lower() end

---------------------------------------------------------------------------
-- Looking things up
---------------------------------------------------------------------------

-- Does this rule belong to this app (by name or bundle ID)?
local function ruleMatches(rule, app)
  local want = lower(rule.app)
  return want ~= "" and (want == lower(app:name()) or want == lower(app:bundleID()))
end

-- All rules in `mode` for `app`, in the order they're written.
function M.rulesFor(mode, app)
  local out = {}
  for _, rule in ipairs(mode.rules or {}) do
    if ruleMatches(rule, app) then out[#out + 1] = rule end
  end
  return out
end

local function screenFor(rule)
  if not rule.display or rule.display == "" then return hs.screen.primaryScreen() end
  for _, s in ipairs(hs.screen.allScreens()) do
    if s:getUUID() == rule.display then return s end
  end
  return nil
end

-- Where a rule wants its window, or nil plus the reason it can't be done.
function M.targetFrame(mode, rule)
  local screen = screenFor(rule)
  if not screen then return nil, "its screen isn't connected" end
  -- A screen whose zones are off in this mode is left alone completely.
  local d = ctx.modes.layout(mode, screen:getUUID())
  if not d then
    return nil, "zones are off for that screen in " .. mode.name
  end
  local zone
  if lower(rule.zone) == "full" then
    zone = ctx.geometry.FULL
  else
    zone = d.zones[tonumber(rule.zone) or -1]
    if not zone then return nil, "zone " .. tostring(rule.zone) .. " doesn't exist" end
  end
  return ctx.geometry.windowFrame(screen, zone, ctx:settings().gap)
end

-- The app's windows that Pane Relief is allowed to move, oldest first.
local function movableWindows(app)
  local out = {}
  for _, w in ipairs(app:allWindows()) do
    if ctx.guard.canTouch(w, ctx.cfg) then out[#out + 1] = w end
  end
  -- macOS lists windows in a changing order. Window IDs count up as windows
  -- are opened, so sorting by ID means the same window always comes first.
  table.sort(out, function(a, b) return (a:id() or 0) < (b:id() or 0) end)
  return out
end

---------------------------------------------------------------------------
-- Placing windows
---------------------------------------------------------------------------

-- Stop re-checking a window, so it stays wherever it is now.
function M.release(id)
  if not id then return end
  for _, t in ipairs(retries[id] or {}) do t:stop() end
  retries[id] = nil
  ctx.windows.cancel(id)
end

-- Stop re-checking every window (mode switched, or Pane Relief stopped).
function M.cancelPlacements()
  for id in pairs(retries) do M.release(id) end
  ctx.windows.cancelAll()
end

-- Have you clicked inside any of these areas since `since`?
local function clickedSince(since, ...)
  local click = ctx.snapping.lastClick
  if not click or click.time < since then return false end
  for _, f in ipairs({ ... }) do
    if click.pos.x >= f.x and click.pos.x <= f.x + f.w
       and click.pos.y >= f.y and click.pos.y <= f.y + f.h then return true end
  end
  return false
end

-- Place a window, then re-check a few times over ~1.5 seconds and put it
-- back if the app moved it (many apps restore their last position just
-- after opening). Stops for good if you click or drag the window yourself,
-- switch mode, or snap it somewhere else.
function M.placeAndHold(win, frame)
  local id = win:id()
  if not id then return end
  M.release(id)
  ctx.windows.place(win, frame)
  local placedAt = hs.timer.secondsSinceEpoch()
  local timers = {}
  for _, delay in ipairs(RETRY_TIMES) do
    timers[#timers + 1] = hs.timer.doAfter(delay, function()
      local ok, current = pcall(function() return win:frame() end)
      ok = ok and current ~= nil
      if hs.eventtap.checkMouseButtons().left
         or clickedSince(placedAt, frame, ok and current or frame) then
        M.release(id)   -- you're moving it: hands off
        return
      end
      if ok and not ctx.geometry.sameFrame(current, frame) then
        win:setFrame(frame, 0)
      end
      if delay == RETRY_TIMES[#RETRY_TIMES] then retries[id] = nil end
    end)
  end
  retries[id] = timers
end

-- Move the app's windows into the zones its rules ask for.
-- `firstOnly` = only the first window (used when an app launches).
-- Returns how many windows were placed.
local function applyRules(mode, app, rules, firstOnly)
  local wins = movableWindows(app)
  if firstOnly then
    local main = app:mainWindow()
    if main and ctx.guard.canTouch(main, ctx.cfg) then wins = { main } else wins = { wins[1] } end
  end
  local placed = 0
  for i, rule in ipairs(rules) do
    local win = wins[i]
    if not win then break end
    local frame, why = M.targetFrame(mode, rule)
    if frame then
      M.placeAndHold(win, frame)
      placed = placed + 1
    else
      ctx.log.i(string.format("Rule for %s skipped: %s", app:name(), why))
    end
    if firstOnly then break end
  end
  return placed
end

---------------------------------------------------------------------------
-- App launches
---------------------------------------------------------------------------
-- Don't apply `name`'s launch rule for the next few seconds (a keyboard
-- shortcut is opening it and decides where it goes).
function M.holdOffLaunch(name, seconds)
  holdOff[lower(name)] = hs.timer.secondsSinceEpoch() + (seconds or 5)
end

local function heldOff(app)
  local now = hs.timer.secondsSinceEpoch()
  for _, key in ipairs({ lower(app:name()), lower(app:bundleID()) }) do
    if holdOff[key] and holdOff[key] > now then return true end
  end
  return false
end

local function onLaunch(app)
  if not app or M.isIgnored(app) or heldOff(app) then return end
  -- You might switch mode while a slow app is loading, so wait for it if ANY
  -- mode has a rule for it, and look up the right one when its window appears.
  local wanted = false
  for _, mode in ipairs(ctx.modes.list()) do
    if #M.rulesFor(mode, app) > 0 then wanted = true end
  end
  if not wanted then return end

  local pid = app:pid()
  if waiting[pid] then waiting[pid]:stop() end
  local started = hs.timer.secondsSinceEpoch()
  -- Check every 0.1s until the app's first window appears.
  waiting[pid] = hs.timer.doEvery(0.1, function()
    local giveUp = hs.timer.secondsSinceEpoch() - started > FIRST_WINDOW_TIMEOUT
    if giveUp or not app:isRunning() then
      waiting[pid]:stop(); waiting[pid] = nil
      return
    end
    if #movableWindows(app) > 0 then
      waiting[pid]:stop(); waiting[pid] = nil
      if ctx.modes.isOff() then return end
      local mode = ctx.modes.current()
      local placed = applyRules(mode, app, M.rulesFor(mode, app), true)
      if placed > 0 then ctx.log.i("Placed " .. app:name() .. " on launch") end
    end
  end)
end

---------------------------------------------------------------------------
-- Arrange all
---------------------------------------------------------------------------
function M.arrangeAll(quiet)
  local mode = ctx.modes.current()
  if mode.id == "off" then
    if not quiet then hs.alert.show(mode.name .. ": nothing arranged", 1.2) end
    return 0
  end
  local placed = 0
  for _, app in ipairs(hs.application.runningApplications()) do
    local rules = M.rulesFor(mode, app)
    if #rules > 0 then placed = placed + applyRules(mode, app, rules, false) end
  end
  if not quiet then
    hs.alert.show(string.format("Arranged %d window%s", placed, placed == 1 and "" or "s"), 1.2)
  end
  return placed
end

---------------------------------------------------------------------------
-- Adding / removing rules and ignored apps (used by the menu)
---------------------------------------------------------------------------

-- Make `app` always go to `zone` ("full" or a number) on `screen` in the
-- current mode, replacing any rules it already had in this mode.
function M.setRule(app, screen, zone)
  local mode = ctx.modes.current()
  if mode.id == "off" then return end
  local kept = {}
  for _, rule in ipairs(mode.rules) do
    if not ruleMatches(rule, app) then kept[#kept + 1] = rule end
  end
  kept[#kept + 1] = { app = app:name(), display = screen:getUUID(), zone = zone }
  mode.rules = kept
  ctx.config.save(ctx.cfg, ctx.log)
  applyRules(mode, app, M.rulesFor(mode, app), true)
end

function M.removeRule(mode, rule)
  for i, r in ipairs(mode.rules) do
    if r == rule then table.remove(mode.rules, i); break end
  end
  ctx.config.save(ctx.cfg, ctx.log)
end

function M.isIgnored(app)
  for _, name in ipairs(ctx.cfg.ignoreApps) do
    if lower(name) == lower(app:name()) then return true end
  end
  return false
end

function M.setIgnored(app, ignored)
  local list = {}
  for _, name in ipairs(ctx.cfg.ignoreApps) do
    if lower(name) ~= lower(app:name()) then list[#list + 1] = name end
  end
  if ignored then list[#list + 1] = app:name() end
  ctx.cfg.ignoreApps = list
  ctx.config.save(ctx.cfg, ctx.log)
end

---------------------------------------------------------------------------
-- Start / stop
---------------------------------------------------------------------------
function M.start()
  M.stop()
  appWatcher = hs.application.watcher.new(function(_, event, app)
    if event == hs.application.watcher.launched then onLaunch(app) end
  end)
  appWatcher:start()
end

function M.stop()
  if appWatcher then appWatcher:stop() end
  appWatcher = nil
  for pid, t in pairs(waiting) do t:stop(); waiting[pid] = nil end
  M.cancelPlacements()
end

return M
