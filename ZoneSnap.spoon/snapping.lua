-- snapping.lua
-- Shift-drag snapping.
--
-- How it works, in plain terms:
--   1. ZoneSnap quietly watches the mouse button and the modifier keys.
--      It never blocks or changes any click; it only looks.
--   2. When you drag with Shift held, it checks whether a WINDOW is actually
--      moving (not text being selected, not a file being dragged). Only then
--      do the zones fade in on the screen under the mouse.
--   3. The zone under the mouse lights up. Hold Cmd as well to stretch the
--      highlight from the zone where you pressed Cmd to the current zone.
--   4. Let go of the mouse while still holding Shift: the window jumps into
--      the highlighted zone. Let go of Shift first and nothing happens.
--
-- The heavy lifting runs on a short timer (about 30 times a second) instead
-- of inside the mouse watcher, so the mouse never feels sluggish.

local M = {}

local TICK = 1 / 30

local ctx            -- the main ZoneSnap object (gives settings, zones, modules)
local tap            -- the mouse/keyboard watcher
local watchdog       -- restarts the watcher if macOS ever switches it off
local ticker         -- the timer that runs during a drag
local drag = nil     -- everything we know about the current drag
local overlay = nil  -- zones currently on screen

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
local function windowUnderMouse()
  local pos = hs.geometry.point(hs.mouse.absolutePosition())
  local focused = hs.window.focusedWindow()
  if focused and pos:inside(focused:frame()) then return focused end
  for _, w in ipairs(hs.window.orderedWindows()) do
    if pos:inside(w:frame()) then return w end
  end
  return nil
end

---------------------------------------------------------------------------
-- Overlay helpers
---------------------------------------------------------------------------
local function hideOverlay()
  if overlay then overlay:destroy() end
  overlay = nil
  if drag then drag.target, drag.anchor = nil, nil end
end

local function showOverlay(screen, zones)
  hideOverlay()
  overlay = ctx.overlay.new(ctx.geometry, screen, zones, ctx:settings().gap)
  overlay:show()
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

  -- Step 1: work out which window is under the mouse (once per drag).
  if not drag.win then
    local win = windowUnderMouse()
    local allowed, why = ctx.guard.canTouch(win, ctx.cfg)
    if not allowed then
      drag.ignored = true
      ctx.log.d("Not snapping: " .. tostring(why))
      return
    end
    drag.win = win
    drag.lastFrame = win:frame()
    drag.lastMouse = hs.mouse.absolutePosition()
    drag.idleTicks = 0
    return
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
    drag.lastFrame, drag.lastMouse = f, m
    if not drag.moving then return end
  end

  -- Step 3: show the zones for the screen under the mouse and highlight.
  local screen = hs.mouse.getCurrentScreen()
  if not screen then return end
  local zones = ctx:zonesFor(screen)
  if not zones or #zones == 0 then
    hideOverlay()
    return
  end
  if not overlay or overlay.screen:id() ~= screen:id() then
    showOverlay(screen, zones)
  end

  local mouse = hs.mouse.absolutePosition()
  local index = ctx.geometry.zoneAt(screen, zones, mouse)
  if not index then
    overlay:highlight({})
    drag.target = nil
    return
  end

  if spanning then
    drag.anchor = drag.anchor or index
    local box = ctx.geometry.union(zones[drag.anchor], zones[index])
    overlay:highlight(ctx.geometry.zonesInside(zones, box))
    drag.target = { screen = screen, zone = box }
  else
    drag.anchor = nil
    overlay:highlight({ index })
    drag.target = { screen = screen, zone = zones[index] }
  end
end

local function stopTicker()
  if ticker then ticker:stop() end
  ticker = nil
end

-- Mouse released: move the window if a zone was highlighted and the snap
-- key is still held.
local function finish(d, flags)
  local snapping = readModifiers(flags or {})
  local target = d and d.target
  hideOverlay()
  if not (d and d.moving and snapping and target) then return end

  local frame = ctx.geometry.windowFrame(target.screen, target.zone, ctx:settings().gap)
  -- Wait a moment so macOS finishes its own window move first.
  hs.timer.doAfter(0.05, function()
    ctx.windows.place(d.win, frame, ctx.geometry)
  end)
end

---------------------------------------------------------------------------
-- The mouse watcher. It always returns false = "let the event through".
---------------------------------------------------------------------------
local types = hs.eventtap.event.types

local function onEvent(e)
  local t = e:getType()
  if t == types.leftMouseDown then
    drag = { flags = e:getFlags() }
  elseif t == types.leftMouseDragged then
    if not drag then drag = {} end
    drag.flags = e:getFlags()
    if not ticker then ticker = hs.timer.doEvery(TICK, tick) end
  elseif t == types.flagsChanged then
    if drag then drag.flags = e:getFlags() end
  elseif t == types.leftMouseUp then
    if drag then
      local d, flags = drag, e:getFlags()
      drag = nil
      stopTicker()
      -- run outside the watcher so the click is never delayed
      hs.timer.doAfter(0, function() finish(d, flags) end)
    end
  end
  return false
end

function M.start(main)
  ctx = main
  M.stop()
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
