-- presets.lua
-- Ready-made layouts. Used to give a newly seen screen a starting layout for
-- each mode, and as presets in the zone editor.
-- All numbers are percentages of the screen's usable area.

local M = {}

local function zone(x, y, w, h) return { x = x, y = y, w = w, h = h } end

-- Starter layouts per mode, for ultrawide ("wide"), normal ("standard") and
-- sideways ("portrait") screens.
M.starters = {
  work = {
    -- 25% | 50% | 25% with the right column split top/bottom
    wide = { zone(0, 0, 25, 100), zone(25, 0, 50, 100),
             zone(75, 0, 25, 50), zone(75, 50, 25, 50) },
    standard = { zone(0, 0, 50, 100), zone(50, 0, 50, 100) },
    portrait = { zone(0, 0, 100, 50), zone(0, 50, 100, 50) },        -- top / bottom
  },
  watch = {
    -- one big zone plus a side zone
    wide = { zone(0, 0, 75, 100), zone(75, 0, 25, 100) },
    standard = { zone(0, 0, 70, 100), zone(70, 0, 30, 100) },
    portrait = { zone(0, 0, 100, 70), zone(0, 70, 100, 30) },
  },
  gaming = {
    -- one zone (the built-in Full screen zone is always there too)
    wide = { zone(0, 0, 100, 100) },
    standard = { zone(0, 0, 100, 100) },
    portrait = { zone(0, 0, 100, 100) },
  },
}

-- Starter layouts in the zone editor. Each loads as editable guides, with
-- one zone per cell. Keys 1-6 in the editor load them in this order.
M.editor = {
  { id = "halves",   label = "Halves",   vertical = { 50 } },
  { id = "thirds",   label = "Thirds",   vertical = { 100 / 3, 200 / 3 } },
  { id = "quarters", label = "Quarters", vertical = { 25, 50, 75 } },
  { id = "focus",    label = "¼ · ½ · ¼", vertical = { 25, 75 } },
  { id = "main",     label = "¾ · ¼",    vertical = { 75 } },
  { id = "grid",     label = "2 × 2",    vertical = { 50 }, horizontal = { 50 } },
}

-- A copy of the starter layout for a mode on a screen shape
-- ("wide", "standard" or "portrait"). Modes you add yourself get the "work" starter.
function M.starterFor(modeId, shape)
  if shape == true then shape = "wide" elseif not shape then shape = "standard" end
  local set = M.starters[modeId] or M.starters.work
  local src = set[shape] or set.standard
  local out = {}
  for i, z in ipairs(src) do out[i] = zone(z.x, z.y, z.w, z.h) end
  return out
end

return M
