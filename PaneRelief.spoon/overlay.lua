-- overlay.lua
-- Draws the see-through zone boxes on a screen while you Shift-drag a window.
-- Each zone shows its number in the middle; highlighted zones turn brighter.
-- A tab at the top centre marks the built-in Full screen zone.
-- The overlay ignores the mouse completely, so clicks go straight through it.

local M = {}
M.__index = M

-- Colours (red/green/blue/alpha from 0 to 1). Change these to restyle.
local STYLE = {
  fill        = { red = 0.20, green = 0.45, blue = 0.95, alpha = 0.18 },
  fillActive  = { red = 0.20, green = 0.50, blue = 1.00, alpha = 0.50 },
  stroke      = { red = 0.55, green = 0.75, blue = 1.00, alpha = 0.85 },
  strokeActive = { white = 1.0, alpha = 0.95 },
  text        = { white = 1.0, alpha = 0.90 },
  hidden      = { white = 0, alpha = 0 },
  tab         = { red = 0.10, green = 0.20, blue = 0.45, alpha = 0.75 },
  tabActive   = { red = 0.20, green = 0.50, blue = 1.00, alpha = 0.95 },
  radius      = 10,
  fade        = 0.12, -- seconds for fade in/out
}

-- Create (but don't show) an overlay for `zones` on `screen`.
-- `ctx` is the main Pane Relief object, `gap` the gap setting.
function M.new(ctx, screen, zones, gap)
  local geometry = ctx.geometry
  local self = setmetatable({}, M)
  self.ctx = ctx
  self.screen = screen
  self.zones = zones
  self.active = {}

  local area = geometry.usableFrame(screen)
  self.canvas = hs.canvas.new(area)
  self.canvas:level(hs.canvas.windowLevels.overlay)
  self.canvas:behaviorAsLabels({ "canJoinAllSpaces", "stationary" })

  -- The built-in Full screen zone: drawn underneath, invisible until you
  -- move the mouse to the top edge of the screen.
  local full = geometry.windowFrame(screen, geometry.FULL, gap)
  self.canvas:appendElements({
    type = "rectangle", action = "strokeAndFill",
    frame = { x = full.x - area.x, y = full.y - area.y, w = full.w, h = full.h },
    roundedRectRadii = { xRadius = STYLE.radius, yRadius = STYLE.radius },
    fillColor = STYLE.hidden, strokeColor = STYLE.hidden, strokeWidth = 3,
  })
  self.fullIndex = self.canvas:elementCount()

  -- element numbers inside the canvas for each zone's box
  self.boxIndex = {}
  for i, zone in ipairs(zones) do
    local r = geometry.windowFrame(screen, zone, gap)
    -- canvas coordinates are relative to the canvas's own top-left corner
    local frame = { x = r.x - area.x, y = r.y - area.y, w = r.w, h = r.h }
    self.canvas:appendElements({
      type = "rectangle", action = "strokeAndFill", frame = frame,
      roundedRectRadii = { xRadius = STYLE.radius, yRadius = STYLE.radius },
      fillColor = STYLE.fill, strokeColor = STYLE.stroke, strokeWidth = 2,
    })
    self.boxIndex[i] = self.canvas:elementCount()
    local size = math.max(18, math.min(56, math.min(r.w, r.h) / 4))
    self.canvas:appendElements({
      type = "text", text = tostring(i), textSize = size,
      textColor = STYLE.text, textAlignment = "center",
      frame = { x = frame.x, y = frame.y + frame.h / 2 - size * 0.65,
                w = frame.w, h = size * 1.4 },
    })
  end

  -- No zones on this screen in this mode: say so (Full screen still works).
  if #zones == 0 then
    self.canvas:appendElements({
      type = "text", text = "No zones on this screen in this mode\n(▦ menu → Screens to add some)",
      textSize = 22, textColor = STYLE.text, textAlignment = "center",
      frame = { x = 0, y = area.h / 2 - 30, w = area.w, h = 70 },
    })
  end

  -- A small tab at the top centre hinting "drag up here for Full screen".
  local tabW, tabH = 190, 26
  self.canvas:appendElements({
    type = "rectangle", action = "fill",
    frame = { x = area.w / 2 - tabW / 2, y = 2, w = tabW, h = tabH },
    roundedRectRadii = { xRadius = 13, yRadius = 13 },
    fillColor = STYLE.tab,
  })
  self.tabIndex = self.canvas:elementCount()
  self.canvas:appendElements({
    type = "text", text = "▲  Full screen", textSize = 13,
    textColor = STYLE.text, textAlignment = "center",
    frame = { x = area.w / 2 - tabW / 2, y = 6, w = tabW, h = tabH },
  })
  return self
end

function M:show()
  self.canvas:show(STYLE.fade)
  return self
end

-- Highlight the zones whose numbers are in the list `indexes` (e.g. {2, 3}).
-- Pass full = true to light up the Full screen zone instead.
function M:highlight(indexes, full)
  full = full or false
  if self.fullOn ~= full then
    local el = self.canvas[self.fullIndex]
    el.fillColor = full and STYLE.fillActive or STYLE.hidden
    el.strokeColor = full and STYLE.strokeActive or STYLE.hidden
    self.canvas[self.tabIndex].fillColor = full and STYLE.tabActive or STYLE.tab
    self.fullOn = full
  end
  local want = {}
  for _, i in ipairs(indexes or {}) do want[i] = true end
  for i, el in pairs(self.boxIndex) do
    local on = want[i] or false
    if (self.active[i] or false) ~= on then
      self.canvas[el].fillColor = on and STYLE.fillActive or STYLE.fill
      self.canvas[el].strokeColor = on and STYLE.strokeActive or STYLE.stroke
      self.canvas[el].strokeWidth = on and 3 or 2
    end
  end
  self.active = want
end

-- Fade out and then free the canvas.
function M:destroy()
  local canvas = self.canvas
  self.canvas = nil
  if not canvas then return end
  canvas:hide(STYLE.fade)
  self.ctx.timers.after(STYLE.fade + 0.05, function() canvas:delete() end)
end

return M
