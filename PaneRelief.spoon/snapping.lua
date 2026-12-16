-- snapping.lua
-- Shift-drag snapping.
--
-- How it works, in plain terms:
--   1. Pane Relief quietly watches the mouse button and the modifier keys.
--      It never blocks or changes any click; it only looks.
--   2. When you drag with Shift held, it checks whether a WINDOW is actually
--      moving (not text being selected, not a file being dragged). Only then
--      do the zones fade in on the screen under the mouse.
--   3. The zone under the mouse lights up. Hold Cmd as well and every zone
--      you pass over joins one big zone (let go of Cmd to start over).
--      Move to the very top edge of the screen for the Full screen zone.
--   4. Let go of the mouse while still holding Shift: the window jumps into
--      the highlighted zone. Let go of Shift first and nothing happens.
--
-- The heavy lifting runs on a short timer (about 30 times a second) instead
-- of inside the mouse watcher, so the mouse never feels sluggish.

local M = {}

local TICK = 1 / 30
local FULL_STRIP = 12  -- points at the top of the screen that mean "Full screen"

local ctx            -- the main Pane Relief object (gives settings, zones, modules)
local tap            -- the mouse/keyboard watcher
local watchdog       -- restarts the watcher if macOS ever switches it off
local ticker         -- the timer that runs during a drag
local drag = nil     -- everything we know about the current drag
local overlay = nil  -- zones currently on screen

M.lastClick = nil    -- when and where you last pressed the mouse button

---------------------------------------------------------------------------
-- Modifier keys
---------------------------------------------------------------------------
local KEY_NAMES = {
  shift = "shift", cmd = "cmd", command = "cmd", alt = "alt", option = "alt",
  opt = "alt", ctrl = "ctrl", control = "ctrl",
}
local function keyName(name) return KEY_NAMES[tostring(name or ""):lower()] end

-- Is the snap key held (and nothing unexpected like Ctrl or Option)?
-- Returns: snapping (bool), spanning (bool)
local function readModifiers(flags)
  local s = ctx:settings()
  local snapKey = keyName(s.snapModifier) or "shift"
  local spanKey = keyName(s.spanModifier) or "cmd"
  if not flags[snapKey] then return false, false end
  for _, k in ipairs({ "shift", "cmd", "alt", "ctrl" }) do
    if flags[k] and k ~= snapKey and k ~= spanKey then return false, false end
  end
  return true, (flags[spanKey] and spanKey ~= snapKey) or false
end

---------------------------------------------------------------------------
-- Finding the window being dragged
---------------------------------------------------------------------------
-- Ask macOS which window is at a point on screen. (We can't just
-- use the focused window: Cmd-dragging moves a window without focusing it,
-- and a big focused window can sit behind the one being dragged.)
local function windowAt(pos)
  local ok, element = pcall(hs.axuielement.systemElementAtPosition, pos)
  if ok and element then
    local axWin = element:attributeValue("AXWindow")
    if not axWin and element:attributeValue("AXRole") == "AXWindow" then axWin = element end
    local app = axWin and hs.application.applicationForPID(axWin:pid())
    if app then
      local title = axWin:attributeValue("AXTitle")
      local point = hs.geometry.point(pos)
      local fallback
      for _, w in ipairs(app:allWindows()) do
        if point:inside(w:frame()) then
          if w:title() == title then return w end
          fallback = fallback or w
        end
      end
      if fallback then return fallback end
    end
  end
  -- Backup method: the frontmost window that contains the mouse.
  local point = hs.geometry.point(pos)
  for _, w in ipairs(hs.window.orderedWindows()) do
    if point:inside(w:frame()) then return w end
  end
  return nil
end

---------------------------------------------------------------------------
-- Overlay helpers
---------------------------------------------------------------------------
local function hideOverlay()
  if overlay then overlay:destroy() end
  overlay = nil
  if drag then drag.target, drag.span = nil, nil end
end

local function showOverlay(screen, zones)
  hideOverlay()
  overlay = ctx.overlay.new(ctx, screen, zones, ctx:settings().gap)
  overlay:show()
end

---------------------------------------------------------------------------
-- Which zone is the mouse pointing at?
---------------------------------------------------------------------------
local function screenAt(pos)
  for _, s in ipairs(hs.screen.allScreens()) do
    local f = s:fullFrame()
    if pos.x >= f.x and pos.x < f.x + f.w and pos.y >= f.y and pos.y < f.y + f.h then return s end
  end
  return hs.mouse.getCurrentScreen()
end

-- Work out drag `d`'s target for the mouse position `pos`, and store it in
-- d.target (nil = no zone there). Returns the zone numbers to light up, and
-- whether it's the Full screen zone.
local function aim(d, screen, zones, pos, spanning)
  -- Mouse at the very top of the screen (or on the menu bar): Full screen zone.
  if pos.y <= ctx.geometry.usableFrame(screen).y + FULL_STRIP then
    d.span = nil
    d.target = { screen = screen, zone = ctx.geometry.FULL }
    return {}, true
  end
  local index = ctx.geometry.zoneAt(screen, zones, pos)
  if not index then
    d.target = nil
    return {}, false
  end
  if spanning then
    -- Every zone you pass over while holding the span key joins the span.
    -- Let go of the span key to start over.
    if d.spanScreen ~= screen:id() then d.span = nil end
    d.span = d.span and ctx.geometry.union(d.span, zones[index]) or zones[index]
    d.spanScreen = screen:id()
    d.target = { screen = screen, zone = d.span }
    return ctx.geometry.zonesInside(zones, d.span), false
  end
  d.span = nil
  d.target = { screen = screen, zone = zones[index] }
  return { index }, false
end

---------------------------------------------------------------------------
-- The timer that runs while the mouse button is held down and moving
---------------------------------------------------------------------------
local function tick()
  if not drag then return end
  local snapping, spanning = readModifiers(drag.flags or {})

  if not snapping then
    hideOverlay()
    return
  end
  if drag.ignored then return end

  -- Step 1: check the window being dragged may be moved (once per drag).
  if not drag.win then return end  -- still being looked up
  if not drag.checked then
    drag.checked = true
    local allowed, why = ctx.guard.canTouch(drag.win, ctx.cfg)
    if not allowed then
      drag.ignored = true
      ctx.log.d("Not snapping: " .. tostring(why))
      return
    end
    ctx.log.d(string.format("Dragging %s - \"%s\"", drag.win:application():name(), drag.win:title()))
  end

  -- Step 2: confirm the window itself is moving (so we never react to
  -- selecting text, resizing a window, or dragging files with Shift).
  if not drag.moving then
    local f = drag.win:frame()
    local m = hs.mouse.absolutePosition()
    local last = drag.lastFrame
    if f.x ~= last.x or f.y ~= last.y then
      if math.abs(f.w - last.w) < 2 and math.abs(f.h - last.h) < 2 then
        drag.moving = true
      else
        drag.ignored = true  -- the window is being resized, not moved
        return
      end
    else
      local mouseMoved = math.abs(m.x - drag.lastMouse.x) + math.abs(m.y - drag.lastMouse.y) > 3
      if mouseMoved then drag.idleTicks = drag.idleTicks + 1 end
      if drag.idleTicks > 6 then drag.ignored = true end  -- mouse moves, window doesn't
    end
    ctx.log.v(string.format("move check: frame %s,%s last %s,%s idle=%d moving=%s ignored=%s",
      f.x, f.y, last.x, last.y, drag.idleTicks, tostring(drag.moving), tostring(drag.ignored)))
    drag.lastFrame, drag.lastMouse = f, m
    if not drag.moving then return end
  end

  -- Step 3: show the zones for the screen under the mouse and highlight.
  local screen = hs.mouse.getCurrentScreen()
  if not screen then return end
  local zones = ctx:zonesFor(screen)
  if zones == nil then   -- snapping is switched off (e.g. "Off" mode)
    hideOverlay()
    return
  end
  if not overlay or overlay.screen:id() ~= screen:id() then
    showOverlay(screen, zones)
  end

  overlay:highlight(aim(drag, screen, zones, hs.mouse.absolutePosition(), spanning))
end

local function stopTicker()
  if ticker then ticker:stop() end
  ticker = nil
end

-- A very quick drag can end before the timer has noticed the window moving.
-- Check once more at the end. Returns true if the window was really dragged.
local function reallyMoved(d)
  if d.moving then return true end
  if d.ignored or not d.win then return false end
  local ok, f = pcall(function() return d.win:frame() end)
  local last = d.lastFrame
  if not ok or not f or (f.x == last.x and f.y == last.y) then return false end
  if math.abs(f.w - last.w) >= 2 or math.abs(f.h - last.h) >= 2 then return false end
  return d.checked or (ctx.guard.canTouch(d.win, ctx.cfg))
end

-- Mouse released at `pos`: move the window if there's a zone right there and
-- the snap key is still held.
local function finish(d, flags, pos)
  local snapping, spanning = readModifiers(flags or {})
  if d then
    -- Use the exact spot the button was released. The timer's last look can
    -- be a moment old, which picked the wrong zone on fast drags.
    d.moving = snapping and reallyMoved(d)
    local screen = d.moving and screenAt(pos)
    local zones = screen and ctx:zonesFor(screen)
    if zones then aim(d, screen, zones, pos, spanning) else d.target = nil end
  end
  local target = d and d.target
  if d then
    ctx.log.d(string.format("Drop: moving=%s snapKey=%s target=%s", tostring(d.moving),
      tostring(snapping), target and hs.inspect(target.zone, { newline = "" }) or "none"))
  end
  hideOverlay()
  if not (d and d.moving and snapping and target) then return end

  local frame = ctx.geometry.windowFrame(target.screen, target.zone, ctx:settings().gap)
  -- Wait a moment so macOS finishes its own window move first.
  ctx.rules.release(d.win:id())   -- your drop beats any automatic placement
  ctx.timers.after(0.05, function()
    if not tap then return end    -- Pane Relief was stopped in the meantime
    ctx.windows.place(d.win, frame)
  end)
end

---------------------------------------------------------------------------
-- The mouse watcher. It always returns false = "let the event through".
---------------------------------------------------------------------------
local types = hs.eventtap.event.types

-- Work out which window a drag started on. Runs right after the drag
-- begins, using the spot where the mouse button was pressed, because a fast
-- drag can leave the pointer ahead of the window.
local function identifyWindow(d)
  if drag ~= d then return end  -- that drag already ended
  local win = windowAt(d.startPos)
  if not win then
    d.ignored = true
    return
  end
  d.win = win
  d.lastFrame = win:frame()
  d.lastMouse = hs.mouse.absolutePosition()
  d.idleTicks = 0
end

local function onEvent(e)
  local t = e:getType()
  if t == types.leftMouseDown then
    drag = { flags = e:getFlags(), startPos = e:location() }
    M.lastClick = { time = hs.timer.secondsSinceEpoch(), pos = e:location() }
  elseif t == types.leftMouseDragged then
    if not drag then drag = { startPos = e:location() } end
    drag.flags = e:getFlags()
    if not drag.lookupStarted then
      drag.lookupStarted = true
      local d = drag
      ctx.timers.after(0, function() identifyWindow(d) end)
    end
    if not ticker then ticker = hs.timer.doEvery(TICK, tick) end
  elseif t == types.flagsChanged then
    if drag then drag.flags = e:getFlags() end
  elseif t == types.leftMouseUp then
    if drag then
      local d, flags, pos = drag, e:getFlags(), e:location()
      drag = nil
      stopTicker()
      -- run outside the watcher so the click is never delayed
      ctx.timers.after(0, function() finish(d, flags, pos) end)
    end
  end
  return false
end

-- Hammerspoon loads some of its tools the first time they're used, which
-- causes a short pause. Use them once at start-up so the first real drag
-- isn't slowed down (and missed).
local function warmUp()
  pcall(function()
    windowAt(hs.mouse.absolutePosition())
    hs.window.focusedWindow()
    local c = hs.canvas.new({ x = 0, y = 0, w = 1, h = 1 })
    c:delete()
  end)
end

function M.start(main)
  ctx = main
  M.stop()
  warmUp()
  tap = hs.eventtap.new({ types.leftMouseDown, types.leftMouseDragged,
                          types.leftMouseUp, types.flagsChanged }, onEvent)
  tap:start()
  -- macOS can switch off a watcher if the computer is very busy; turn it back on.
  watchdog = hs.timer.doEvery(2, function()
    if tap and not tap:isEnabled() then
      ctx.log.w("Mouse watcher was switched off by macOS; restarting it")
      tap:start()
    end
  end)
end

function M.stop()
  if tap then tap:stop() end
  if watchdog then watchdog:stop() end
  stopTicker()
  hideOverlay()
  tap, watchdog, drag = nil, nil, nil
end

-- For testing from the console: is the watcher running?
function M.isRunning() return tap ~= nil and tap:isEnabled() end

return M
