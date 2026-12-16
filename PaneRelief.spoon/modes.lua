-- modes.lua
-- Modes are named setups (Work, Watch, Gaming, Auto Snap Off). Each has its
-- own zones per screen and its own app rules. Switching mode changes which
-- zones Shift-drag shows and which app rules apply.
--
-- "Auto Snap Off" (id "off") stops apps being placed automatically. Shift-drag
-- is something you do on purpose, so it keeps working there by default, using
-- the zones of the mode you were in before. Set "snapInOffMode" to false to
-- switch Shift-drag off too.

local M = {}
local ctx

function M.init(main) ctx = main end

function M.list() return ctx.cfg.modes end

function M.get(id)
  for _, m in ipairs(ctx.cfg.modes) do
    if m.id == id then return m end
  end
  return nil
end

-- The mode you're in right now.
function M.current()
  return M.get(ctx.cfg.activeMode) or ctx.cfg.modes[1]
end

function M.isOff() return M.current().id == "off" end

-- The mode whose zones Shift-drag should use, or nil if snapping is off.
function M.snappingMode()
  local cur = M.current()
  if cur.id ~= "off" then return cur end
  if not ctx:settings().snapInOffMode then return nil end
  local last = M.get(ctx.cfg.lastMode)
  if last and last.id ~= "off" then return last end
  for _, m in ipairs(ctx.cfg.modes) do
    if m.id ~= "off" then return m end
  end
  return nil
end

-- A screen's layout in a mode, or nil if it has none or its zones are
-- switched off there. Everything that needs zones asks this.
function M.layout(mode, uuid)
  local d = mode and mode.displays and mode.displays[uuid]
  if not d or d.off or not d.zones then return nil end
  return d
end

-- A short on-screen notice on the screen the mouse is on.
local function notice(mode)
  if not ctx:settings().showModeNotice then return end
  hs.alert.closeAll(0)
  local text = mode.name .. " mode"
  if mode.id == "off" then
    text = mode.name .. "\nApps won't be placed automatically"
    if not ctx:settings().snapInOffMode then text = mode.name .. "\nPane Relief is paused" end
  end
  hs.alert.show(text, { textSize = 22, radius = 12, fadeInDuration = 0.1,
                        fadeOutDuration = 0.3 }, hs.mouse.getCurrentScreen(), 1.0)
end

-- Switch to the mode with this id.
function M.switch(id)
  local target = M.get(id)
  if not target then
    ctx.log.w("No mode called " .. tostring(id))
    return
  end
  ctx.rules.cancelPlacements()   -- don't finish moves that belong to the old mode
  local cur = M.current()
  if cur.id ~= "off" then ctx.cfg.lastMode = cur.id end
  ctx.cfg.activeMode = target.id
  ctx.config.save(ctx.cfg, ctx.log)
  ctx.menu.update()
  notice(target)
  ctx.log.i("Mode: " .. target.name)
  -- Optional: arrange every app with a rule when switching to this mode
  if target.arrangeOnSwitch and target.id ~= "off" then
    ctx.rules.arrangeAll(true)
  end
end

-- The zones for a screen in the current mode.
--   nil  = snapping is switched off
--   {}   = no layout for this screen in this mode (only Full screen offered)
function M.zonesFor(screen)
  local mode = M.snappingMode()
  if not mode then return nil end
  local d = M.layout(mode, screen:getUUID())
  return d and d.zones or {}
end

return M
