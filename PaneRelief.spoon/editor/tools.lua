-- editor/tools.lua
-- The maths behind the zone editor: guides, cells, snapping and hit-testing.
-- Everything here works in PERCENTAGES of the screen's usable area
-- (0 = left/top edge, 100 = right/bottom edge).

local T = {}

-- Spots that guides and zone edges are pulled towards when close.
T.SNAPS = { 25, 100 / 3, 50, 200 / 3, 75 }

T.MIN_SIZE = 2      -- smallest zone, in percent of the screen
local SAME = 0.05   -- values closer than this count as equal

-- Sorted list with near-duplicates removed.
local function sortedUnique(list)
  local copy = {}
  for _, v in ipairs(list) do copy[#copy + 1] = v end
  table.sort(copy)
  local out = {}
  for _, v in ipairs(copy) do
    if #out == 0 or math.abs(out[#out] - v) > SAME then out[#out + 1] = v end
  end
  return out
end
T.sortedUnique = sortedUnique

-- Cell boundaries: the screen edges plus every guide, left to right / top to bottom.
function T.edges(guides)
  local xs, ys = { 0, 100 }, { 0, 100 }
  for _, v in ipairs(guides.vertical) do
    if v > SAME and v < 100 - SAME then xs[#xs + 1] = v end
  end
  for _, v in ipairs(guides.horizontal) do
    if v > SAME and v < 100 - SAME then ys[#ys + 1] = v end
  end
  return sortedUnique(xs), sortedUnique(ys)
end

-- Which cell (column i, row j) contains the point?
function T.cellAt(xs, ys, px, py)
  local i, j = #xs - 1, #ys - 1
  for k = 1, #xs - 1 do if px < xs[k + 1] then i = k; break end end
  for k = 1, #ys - 1 do if py < ys[k + 1] then j = k; break end end
  return math.max(1, i), math.max(1, j)
end

-- The rectangle covering every cell between two cells (inclusive).
function T.cellBox(xs, ys, i1, j1, i2, j2)
  local a, b = math.min(i1, i2), math.max(i1, i2)
  local c, d = math.min(j1, j2), math.max(j1, j2)
  return { x = xs[a], y = ys[c], w = xs[b + 1] - xs[a], h = ys[d + 1] - ys[c] }
end

-- Every single cell as a zone (used when loading a preset).
function T.allCells(guides)
  local xs, ys = T.edges(guides)
  local out = {}
  for j = 1, #ys - 1 do
    for i = 1, #xs - 1 do
      out[#out + 1] = T.cellBox(xs, ys, i, j, i, j)
    end
  end
  return out
end

-- The smallest zone containing the point (so small zones on top of big
-- ones can still be picked). Returns its index or nil.
function T.zoneAt(zones, px, py)
  local best, bestArea
  for i, z in ipairs(zones) do
    if px >= z.x and px <= z.x + z.w and py >= z.y and py <= z.y + z.h then
      local area = z.w * z.h
      if not bestArea or area < bestArea then best, bestArea = i, area end
    end
  end
  return best
end

-- Indexes of zones that sit entirely inside the box.
function T.zonesInside(zones, box)
  local out = {}
  for i, z in ipairs(zones) do
    if z.x >= box.x - SAME and z.y >= box.y - SAME
       and z.x + z.w <= box.x + box.w + SAME
       and z.y + z.h <= box.y + box.h + SAME then
      out[#out + 1] = i
    end
  end
  return out
end

-- Pull a value onto the nearest candidate if it's within `threshold`.
-- Returns the (maybe snapped) value and whether it snapped.
function T.snapTo(value, candidates, threshold)
  local best, bestDist
  for _, c in ipairs(candidates) do
    local d = math.abs(value - c)
    if d <= threshold and (not bestDist or d < bestDist) then best, bestDist = c, d end
  end
  if best then return best, true end
  return value, false
end

-- Places a zone edge can snap to on one axis: screen edges, guides, the
-- preset spots, and the edges of other zones.
function T.edgeCandidates(axis, guides, zones, skipIndex)
  local list = { 0, 100 }
  for _, s in ipairs(T.SNAPS) do list[#list + 1] = s end
  for _, g in ipairs(axis == "x" and guides.vertical or guides.horizontal) do list[#list + 1] = g end
  for i, z in ipairs(zones) do
    if i ~= skipIndex then
      if axis == "x" then
        list[#list + 1] = z.x; list[#list + 1] = z.x + z.w
      else
        list[#list + 1] = z.y; list[#list + 1] = z.y + z.h
      end
    end
  end
  return list
end

-- Guess guides from existing zones (for layouts saved without guides).
function T.guidesFromZones(zones)
  local v, h = {}, {}
  for _, z in ipairs(zones) do
    v[#v + 1] = z.x; v[#v + 1] = z.x + z.w
    h[#h + 1] = z.y; h[#h + 1] = z.y + z.h
  end
  local function inner(list)
    local out = {}
    for _, x in ipairs(sortedUnique(list)) do
      if x > SAME and x < 100 - SAME then out[#out + 1] = x end
    end
    return out
  end
  return { vertical = inner(v), horizontal = inner(h) }
end

-- The order zones should be numbered in: left to right, then top to bottom.
-- Returns a list of old indexes in their new order.
function T.positionOrder(zones)
  local order = {}
  for i = 1, #zones do order[i] = i end
  table.sort(order, function(a, b)
    local za, zb = zones[a], zones[b]
    if math.abs(za.x - zb.x) > 0.5 then return za.x < zb.x end
    if math.abs(za.y - zb.y) > 0.5 then return za.y < zb.y end
    return a < b
  end)
  return order
end

-- Round a zone to two decimal places for saving.
function T.rounded(z)
  local function r(v) return math.floor(v * 100 + 0.5) / 100 end
  return { x = r(z.x), y = r(z.y), w = r(z.w), h = r(z.h) }
end

-- Keep a zone inside the screen and at least MIN_SIZE big.
function T.clampZone(z)
  z.w = math.max(T.MIN_SIZE, math.min(100, z.w))
  z.h = math.max(T.MIN_SIZE, math.min(100, z.h))
  z.x = math.max(0, math.min(100 - z.w, z.x))
  z.y = math.max(0, math.min(100 - z.h, z.y))
  return z
end

return T
