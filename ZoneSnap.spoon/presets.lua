-- presets.lua
-- Ready-made layouts. Used to give a newly seen screen a starting layout for
-- each mode (and, from Stage 5, as starter layouts in the editor).
-- All numbers are percentages of the screen's usable area.

local M = {}

local function zone(x, y, w, h) return { x = x, y = y, w = w, h = h } end

-- Starter layouts per mode, for ultrawide ("wide") and normal ("standard") screens.
M.starters = {
  work = {
    -- 25% | 50% | 25% with the right column split top/bottom
    wide = { zone(0, 0, 25, 100), zone(25, 0, 50, 100),
             zone(75, 0, 25, 50), zone(75, 50, 25, 50) },
    standard = { zone(0, 0, 50, 100), zone(50, 0, 50, 100) },
  },
  watch = {
    -- one big zone plus a side zone
    wide = { zone(0, 0, 75, 100), zone(75, 0, 25, 100) },
    standard = { zone(0, 0, 70, 100), zone(70, 0, 30, 100) },
  },
  gaming = {
    -- one zone (the built-in Full screen zone is always there too)
    wide = { zone(0, 0, 100, 100) },
    standard = { zone(0, 0, 100, 100) },
  },
}

-- A copy of the starter layout for a mode on a screen shape.
-- Modes you add yourself get the "work" starter.
function M.starterFor(modeId, wide)
  local set = M.starters[modeId] or M.starters.work
  local src = wide and set.wide or set.standard
  local out = {}
  for i, z in ipairs(src) do out[i] = zone(z.x, z.y, z.w, z.h) end
  return out
end

return M
