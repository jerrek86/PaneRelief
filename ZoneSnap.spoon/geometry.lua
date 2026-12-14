-- geometry.lua
-- Turns zones (stored as percentages) into real rectangles on a screen, and
-- answers questions like "which zone is the mouse over?".
--
-- A zone looks like { x = 25, y = 0, w = 50, h = 100 }: it starts 25% from
-- the left of the screen's usable area and is 50% wide and full height.
-- "Usable area" means the screen minus the menu bar and the Dock, so zones
-- automatically adapt when the Dock moves or a different monitor is used.

local M = {}

local EDGE = 0.5  -- within half a percent of an edge counts as "on the edge"

-- The built-in "Full screen" zone every mode has: the whole usable area.
M.FULL = { x = 0, y = 0, w = 100, h = 100 }

-- The usable area of a screen (excludes the menu bar and the Dock).
function M.usableFrame(screen)
  return screen:frame()
end

-- A zone's rectangle on screen, in points, with no gaps.
function M.zoneRect(screen, zone)
  local f = screen:frame()
  return hs.geometry.rect(
    f.x + zone.x / 100 * f.w,
    f.y + zone.y / 100 * f.h,
    zone.w / 100 * f.w,
    zone.h / 100 * f.h)
end

-- Where a window should go for this zone: the zone rectangle shrunk by the
-- gap. Edges touching the screen border get the full gap; edges shared with
-- a neighbouring zone get half, so two windows side by side end up exactly
-- one gap apart.
function M.windowFrame(screen, zone, gap)
  local r = M.zoneRect(screen, zone)
  local half = gap / 2
  local left   = (zone.x <= EDGE) and gap or half
  local top    = (zone.y <= EDGE) and gap or half
  local right  = (zone.x + zone.w >= 100 - EDGE) and gap or half
  local bottom = (zone.y + zone.h >= 100 - EDGE) and gap or half
  local x = math.floor(r.x + left + 0.5)
  local y = math.floor(r.y + top + 0.5)
  return hs.geometry.rect(x, y,
    math.floor(r.x + r.w - right + 0.5) - x,
    math.floor(r.y + r.h - bottom + 0.5) - y)
end

-- Convert a point on screen into percentages of the usable area,
-- clamped to 0-100 (so the menu bar counts as "the top of the screen").
function M.pointToPercent(screen, point)
  local f = screen:frame()
  local px = (point.x - f.x) / f.w * 100
  local py = (point.y - f.y) / f.h * 100
  return math.max(0, math.min(100, px)), math.max(0, math.min(100, py))
end

-- Which zone is under this point? If zones overlap, the smallest one wins,
-- so a small zone sitting on top of a big one can still be picked.
-- Returns the zone's index (its number), or nil.
function M.zoneAt(screen, zones, point)
  local px, py = M.pointToPercent(screen, point)
  local best, bestArea
  for i, z in ipairs(zones) do
    if px >= z.x and px <= z.x + z.w and py >= z.y and py <= z.y + z.h then
      local area = z.w * z.h
      if not bestArea or area < bestArea then best, bestArea = i, area end
    end
  end
  return best
end

-- The smallest box (in percentages) that contains both zones.
function M.union(a, b)
  local x1 = math.min(a.x, b.x)
  local y1 = math.min(a.y, b.y)
  local x2 = math.max(a.x + a.w, b.x + b.w)
  local y2 = math.max(a.y + a.h, b.y + b.h)
  return { x = x1, y = y1, w = x2 - x1, h = y2 - y1 }
end

-- Indexes of all zones that sit entirely inside the box.
function M.zonesInside(zones, box)
  local out = {}
  for i, z in ipairs(zones) do
    if z.x >= box.x - EDGE and z.y >= box.y - EDGE
       and z.x + z.w <= box.x + box.w + EDGE
       and z.y + z.h <= box.y + box.h + EDGE then
      out[#out + 1] = i
    end
  end
  return out
end

-- The screen's shape: "wide" (ultrawide), "portrait" (turned on its side)
-- or "standard". Used to pick starter layouts.
function M.shape(screen)
  local f = screen:fullFrame()
  if f.w / f.h >= 2 then return "wide" end
  if f.h > f.w then return "portrait" end
  return "standard"
end

-- Are two rectangles the same, give or take a couple of points?
function M.sameFrame(a, b, tolerance)
  tolerance = tolerance or 2
  return math.abs(a.x - b.x) <= tolerance and math.abs(a.y - b.y) <= tolerance
     and math.abs(a.w - b.w) <= tolerance and math.abs(a.h - b.h) <= tolerance
end

return M
