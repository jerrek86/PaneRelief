-- editor/editor.lua
-- The zone editor: a full-screen overlay where you draw and adjust zones.
--
-- Open it with Ctrl+Option+E (on the screen the mouse is on) or from the
-- menu bar. It edits the CURRENT mode's layout for that screen.
--
-- Two ways to make zones:
--   Cells  The orange guide lines split the screen into cells. Click a cell
--          to make it a zone, or drag across several cells to merge them
--          into one zone.
--   Draw   Drag anywhere to draw a rectangle. Its edges snap to guides,
--          other zones and the screen edges. Zones may overlap.
--
-- Guides can be dragged anywhere. Near 25%, 33.3%, 50%, 66.6% or 75% they
-- snap into place (hold Option while dragging to stop that). Drop a guide
-- at the screen edge, or right-click it, to remove it (zones stay put).
--
-- Keyboard: Esc cancel · Return save · Delete removes the guide under the
-- mouse, or else the selected zone ·
-- Cmd+Z undo · C cells · D draw · V / H add a guide at the mouse ·
-- T moves the toolbar · 1-6 load a preset.
--
-- Nothing is saved until you press Save. While the editor is open it
-- catches mouse clicks on its screen (so apps underneath aren't clicked);
-- other screens work normally. Click another screen and the keyboard goes to
-- your apps again; click the editor's screen to give it back to the editor.

local M = {}
local ctx, tools, render
local E            -- everything about the open editor; nil when closed
local tap, ticker, chooser, watchdog

local types = hs.eventtap.event.types
local GRAB = 7     -- how close (in points) the mouse must be to grab a line
local SNAP = 16    -- how close (in points) a zone edge must be to snap to something

function M.init(main)
  ctx = main
  tools = dofile(main.spoonPath .. "editor/tools.lua")
  render = dofile(main.spoonPath .. "editor/render.lua")
end

function M.isOpen() return E ~= nil end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function lower(s) return tostring(s or ""):lower() end
local function copy(v) return ctx.config.deepCopy(v) end
local function now() return hs.timer.secondsSinceEpoch() end

local function redraw() if E then E.needsRender = true end end

local function toast(msg, seconds)
  E.toast = { text = msg, untilTime = now() + (seconds or 1.8) }
  redraw()
end

local function indexOf(zone)
  if not zone then return nil end
  for i, z in ipairs(E.zones) do if z == zone then return i end end
  return nil
end

-- Keep E.selected (a number, used for drawing) in step with E.selZone.
local function sync()
  E.selected = indexOf(E.selZone)
  if not E.selected then E.selZone = nil end
end

-- Canvas coordinates -> percentages of the usable area
local function toPct(cx, cy)
  return (cx - E.area.x) / E.area.w * 100, (cy - E.area.y) / E.area.h * 100
end
local function insideArea(cx, cy)
  local a = E.area
  return cx >= a.x and cx <= a.x + a.w and cy >= a.y and cy <= a.y + a.h
end
local function inRect(cx, cy, f)
  return f and cx >= f.x and cx <= f.x + f.w and cy >= f.y and cy <= f.y + f.h
end

-- How many percent a few points is (for snapping distances)
local function pctX(points) return points / E.area.w * 100 end
local function pctY(points) return points / E.area.h * 100 end

---------------------------------------------------------------------------
-- App rules while editing
-- Rules for this screen point straight at zone objects (r._zone), so they
-- follow their zone when zones are renumbered, merged or deleted.
---------------------------------------------------------------------------

-- Is this rule for the screen being edited? (No screen given = main screen.)
local function ruleIsHere(r)
  if r.display and r.display ~= "" then return r.display == E.uuid end
  return hs.screen.primaryScreen():getUUID() == E.uuid
end

local function linkRules()
  for _, r in ipairs(E.rules) do
    r._zone = nil
    local n = tonumber(r.zone)
    if ruleIsHere(r) and n and E.zones[n] then r._zone = E.zones[n] end
  end
end

-- A rule as it should be saved (zone number worked out from its zone).
-- Returns nil if its zone was deleted.
local function plainRule(r)
  local out = {}
  for k, v in pairs(r) do if k ~= "_zone" then out[k] = v end end
  if r._zone then
    local i = indexOf(r._zone)
    if not i then return nil end
    out.zone = i
  end
  return out
end

local function appsInZone(i)
  local zone, names = E.zones[i], {}
  for _, r in ipairs(E.rules) do
    if r._zone == zone then names[#names + 1] = tostring(r.app) end
  end
  return names
end

---------------------------------------------------------------------------
-- Undo
---------------------------------------------------------------------------
local function snapshot()
  local rules = {}
  for _, r in ipairs(E.rules) do
    local p = plainRule(r)
    if p then rules[#rules + 1] = p end
  end
  return { zones = copy(E.zones), guides = copy(E.guides), rules = rules, selected = indexOf(E.selZone) }
end

local function pushUndo()
  E.undo[#E.undo + 1] = snapshot()
  if #E.undo > 60 then table.remove(E.undo, 1) end
end

local function undo()
  local s = table.remove(E.undo)
  if not s then return end
  E.zones, E.guides, E.rules = copy(s.zones), copy(s.guides), copy(s.rules)
  linkRules()
  E.selZone = s.selected and E.zones[s.selected] or nil
  sync()
  toast("Undone", 1)
end

---------------------------------------------------------------------------
-- Changing zones
---------------------------------------------------------------------------

-- Number zones by position: left to right, then top to bottom.
local function renumber()
  local order = tools.positionOrder(E.zones)
  local sorted = {}
  for i, old in ipairs(order) do sorted[i] = E.zones[old] end
  E.zones = sorted
  sync()
end

local function sameRect(a, b)
  return math.abs(a.x - b.x) < 0.1 and math.abs(a.y - b.y) < 0.1
     and math.abs(a.w - b.w) < 0.1 and math.abs(a.h - b.h) < 0.1
end

-- Add a zone. With `merge`, zones it completely covers are replaced by it
-- (and their app rules move to the new zone).
local function addZone(z, merge)
  z = tools.clampZone(z)
  for _, existing in ipairs(E.zones) do
    if sameRect(existing, z) then  -- already there: just select it
      E.selZone = existing
      sync(); redraw()
      return existing
    end
  end
  pushUndo()
  if merge then
    local covered = {}
    for _, i in ipairs(tools.zonesInside(E.zones, z)) do covered[E.zones[i]] = true end
    for _, r in ipairs(E.rules) do
      if r._zone and covered[r._zone] then r._zone = z end
    end
    local kept = {}
    for _, existing in ipairs(E.zones) do
      if not covered[existing] then kept[#kept + 1] = existing end
    end
    E.zones = kept
  end
  E.zones[#E.zones + 1] = z
  E.selZone = z
  renumber()
  redraw()
  return z
end

local function deleteSelected()
  if not E.selZone then return end
  pushUndo()
  local zone, removed = E.selZone, {}
  local keptRules = {}
  for _, r in ipairs(E.rules) do
    if r._zone == zone then removed[#removed + 1] = tostring(r.app) else keptRules[#keptRules + 1] = r end
  end
  E.rules = keptRules
  local kept = {}
  for _, z in ipairs(E.zones) do if z ~= zone then kept[#kept + 1] = z end end
  E.zones = kept
  E.selZone = nil
  renumber()
  if #removed > 0 then
    toast("Zone deleted, along with the rule for " .. table.concat(removed, ", "))
  else
    toast("Zone deleted", 1)
  end
end

local function clearAll()
  pushUndo()
  local count = 0
  local kept = {}
  for _, r in ipairs(E.rules) do
    if ruleIsHere(r) then count = count + 1 else kept[#kept + 1] = r end
  end
  E.rules = kept
  E.zones = {}
  E.guides = { vertical = {}, horizontal = {} }
  E.selZone = nil
  sync()
  toast(count > 0 and ("Cleared, including " .. count .. " app rule" .. (count == 1 and "" or "s")) or "Cleared", 1.5)
end

-- Replace everything with a preset: its guides, and one zone per cell.
-- App rules move to whichever new zone covers the middle of their old one.
local function applyPreset(p)
  pushUndo()
  E.guides = { vertical = copy(p.vertical or {}), horizontal = copy(p.horizontal or {}) }
  local newZones = tools.allCells(E.guides)
  local kept = {}
  for _, r in ipairs(E.rules) do
    if r._zone then
      local old = r._zone
      local i = tools.zoneAt(newZones, old.x + old.w / 2, old.y + old.h / 2)
      r._zone = i and newZones[i] or nil
      if r._zone then kept[#kept + 1] = r end
    else
      kept[#kept + 1] = r
    end
  end
  E.rules = kept
  E.zones = newZones
  E.selZone = nil
  renumber()
  toast("Loaded " .. p.label, 1.2)
end

-- Middle of the biggest gap between guides (where a new guide fits best).
local function biggestGapMiddle(list)
  local edges = tools.sortedUnique((function()
    local t = { 0, 100 }
    for _, v in ipairs(list) do t[#t + 1] = v end
    return t
  end)())
  local best, at = -1, 50
  for i = 1, #edges - 1 do
    local gap = edges[i + 1] - edges[i]
    if gap > best then best, at = gap, (edges[i] + edges[i + 1]) / 2 end
  end
  return at
end

-- Remove one guide. Zones stay exactly where they are.
local function removeGuide(axis, i)
  local list = axis == "vertical" and E.guides.vertical or E.guides.horizontal
  if not list[i] then return end
  pushUndo()
  table.remove(list, i)
  E.hover = nil
  toast("Guide removed", 1)
end

local function addGuide(axis, atPct)
  pushUndo()
  local list = axis == "v" and E.guides.vertical or E.guides.horizontal
  local value = atPct or biggestGapMiddle(list)
  value = tools.snapTo(value, tools.SNAPS, 1.0)
  list[#list + 1] = math.max(1, math.min(99, value))
  toast((axis == "v" and "Vertical" or "Horizontal") .. " guide added. Drag it where you want it", 1.6)
end

---------------------------------------------------------------------------
-- App assignment
---------------------------------------------------------------------------
local function setRule(appName)
  local zone = E.selZone
  if not zone or appName == "" then return end
  pushUndo()
  -- an app has one rule per mode: replace any it already had
  local kept = {}
  for _, r in ipairs(E.rules) do
    if lower(r.app) ~= lower(appName) then kept[#kept + 1] = r end
  end
  kept[#kept + 1] = { app = appName, display = E.uuid, zone = indexOf(zone), _zone = zone }
  E.rules = kept
  toast(appName .. " → zone " .. indexOf(zone), 1.5)
end

local function removeAppsFromSelected()
  if not E.selZone then return end
  pushUndo()
  local kept, n = {}, 0
  for _, r in ipairs(E.rules) do
    if r._zone == E.selZone then n = n + 1 else kept[#kept + 1] = r end
  end
  E.rules = kept
  toast(n > 0 and ("Removed " .. n .. " app rule" .. (n == 1 and "" or "s")) or "No apps in this zone", 1.2)
end

-- Pick an app from the running apps, or type any name.
local function chooseApp()
  if not E.selZone then
    toast("Select a zone first", 1.2)
    return
  end
  local apps, seen = {}, {}
  for _, app in ipairs(hs.application.runningApplications()) do
    local name = app:name()
    if app:kind() == 1 and name and name ~= "" and not seen[name]
       and app:bundleID() ~= "org.hammerspoon.Hammerspoon" then
      seen[name] = true
      apps[#apps + 1] = { text = name, subText = "Running now", app = name,
                          image = app:bundleID() and hs.image.imageFromAppBundle(app:bundleID()) or nil }
    end
  end
  table.sort(apps, function(a, b) return a.text:lower() < b.text:lower() end)

  E.paused = true   -- let the keyboard and mouse reach the picker
  if chooser then chooser:delete() end
  chooser = hs.chooser.new(function(choice)
    if E then
      E.paused = false
      if choice then setRule(choice.app) end
      redraw()
    end
  end)
  chooser:queryChangedCallback(function(query)
    local list = {}
    local q = lower(query)
    for _, c in ipairs(apps) do
      if q == "" or c.text:lower():find(q, 1, true) then list[#list + 1] = c end
    end
    if query ~= "" and not seen[query] then
      list[#list + 1] = { text = "Use “" .. query .. "”", subText = "For an app that isn't running right now", app = query }
    end
    chooser:choices(list)
  end)
  chooser:choices(apps)
  chooser:placeholderText("Which app goes in zone " .. indexOf(E.selZone) .. "? Pick one or type its name")
  chooser:show()
end

---------------------------------------------------------------------------
-- Saving and closing
---------------------------------------------------------------------------
function M.close()
  if not E then return end
  if tap then tap:stop() end
  if ticker then ticker:stop() end
  if watchdog then watchdog:stop() end
  if chooser then chooser:delete() end
  tap, ticker, chooser, watchdog = nil, nil, nil, nil
  local canvas = E.canvas
  E = nil
  canvas:hide(0.15)
  ctx.timers.after(0.25, function() canvas:delete() end)
  ctx.snapping.start(ctx)   -- Shift-drag snapping back on
end


-- App rules can also change while the editor is open (from the menu, or by
-- editing config.json). For any app whose rules changed that way, keep the
-- newer ones; for every other app use the editor's.
-- `current` = the rules in the settings now, `ours` = the editor's.
local function mergeRules(current, ours, oldZones, newZones)
  local encode = ctx.config.encode
  if encode(current) == encode(E.rulesAtOpen) then return ours end
  local function group(list)
    local by, order = {}, {}
    for _, r in ipairs(list) do
      local key = lower(r.app)
      if not by[key] then by[key] = {}; order[#order + 1] = key end
      table.insert(by[key], r)
    end
    return by, order
  end
  local before = group(E.rulesAtOpen)
  local theirs, theirOrder = group(current)
  local mine, order = group(ours)
  for _, key in ipairs(theirOrder) do
    if not mine[key] then order[#order + 1] = key end
  end
  local out = {}
  for _, key in ipairs(order) do
    local changedElsewhere = encode(theirs[key] or {}) ~= encode(before[key] or {})
    for _, r in ipairs((changedElsewhere and theirs[key] or (not changedElsewhere and mine[key])) or {}) do
      r = copy(r)
      local z = changedElsewhere and ruleIsHere(r) and oldZones[tonumber(r.zone) or -1]
      if z then   -- its zone may have a new number now
        r.zone = tools.zoneAt(newZones, z.x + z.w / 2, z.y + z.h / 2)
      end
      if r.zone then out[#out + 1] = r end
    end
  end
  return out
end

-- Custom shortcuts use zone NUMBERS. Describe any whose number now means a
-- different place on this screen (or nothing), so it isn't a surprise.
local function movedShortcuts(oldZones, newZones)
  local out = {}
  for _, sc in ipairs(ctx.cfg.shortcuts) do
    if type(sc) == "table" then
      local n = tonumber(sc.zone)
      local here = not sc.display or sc.display == "" or sc.display == E.uuid
      local old, new = n and oldZones[n], n and newZones[n]
      if here and old then
        local x, y = old.x + old.w / 2, old.y + old.h / 2
        local same = new and x >= new.x and x <= new.x + new.w and y >= new.y and y <= new.y + new.h
        if not same then
          out[#out + 1] = ctx.hotkeys.pretty(sc.keys) .. (new and " now goes to a different zone " or ": there's no longer a zone ") .. n
        end
      end
    end
  end
  return out
end

local function save()
  -- Look the mode up again: if the settings were reloaded while you were
  -- editing, the one we opened with is out of date.
  local mode = ctx.modes.get(E.mode.id)
  if not mode or mode.id == "off" then
    toast("Can't save: the " .. E.mode.name .. " mode no longer exists", 4)
    return
  end
  E.mode = mode
  sync()
  local zones = {}
  for i, z in ipairs(E.zones) do zones[i] = tools.rounded(z) end
  local function cleanGuides(list)
    local out = {}
    for _, v in ipairs(tools.sortedUnique(list)) do
      if v > 0.5 and v < 99.5 then out[#out + 1] = math.floor(v * 100 + 0.5) / 100 end
    end
    return out
  end
  local rules = {}
  for _, r in ipairs(E.rules) do
    local p = plainRule(r)
    if p then rules[#rules + 1] = p end
  end
  local oldLayout, oldRules = mode.displays[E.uuid], mode.rules
  local oldZones = oldLayout and oldLayout.zones or {}
  ctx.cfg.knownDisplays[E.uuid] = ctx.cfg.knownDisplays[E.uuid] or E.label
  mode.displays[E.uuid] = {
    label = ctx.cfg.knownDisplays[E.uuid],
    guides = { vertical = cleanGuides(E.guides.vertical), horizontal = cleanGuides(E.guides.horizontal) },
    zones = zones,
  }
  mode.rules = mergeRules(oldRules, rules, oldZones, zones)
  if not ctx.config.save(ctx.cfg, ctx.log) then
    -- Put things back and stay open, so your work isn't lost.
    mode.displays[E.uuid], mode.rules = oldLayout, oldRules
    toast("Not saved. Your changes are still here: try again, or Esc to give up", 5)
    return
  end
  local moved = movedShortcuts(oldZones, zones)
  local msg = string.format("Saved %s layout for %s: %d zone%s", E.mode.name, E.label,
    #zones, #zones == 1 and "" or "s")
  ctx.log.i(msg)
  M.close()
  if #moved > 0 then
    hs.alert.show(msg .. "\n" .. table.concat(moved, "\n"), 5)
  else
    hs.alert.show(msg, 1.6)
  end
end

---------------------------------------------------------------------------
-- What's under the mouse?
---------------------------------------------------------------------------
local function buttonAt(cx, cy)
  for _, b in ipairs(E.buttons or {}) do
    if inRect(cx, cy, b.frame) then return b.id end
  end
  return nil
end

-- Which edge(s) of the selected zone the mouse is on, e.g. "l", "tr".
local function handleAt(cx, cy)
  if not E.selZone then return nil end
  local f = render.zoneFrame(E, E.selZone)
  local inX = cx >= f.x - GRAB and cx <= f.x + f.w + GRAB
  local inY = cy >= f.y - GRAB and cy <= f.y + f.h + GRAB
  if not (inX and inY) then return nil end
  local v = (math.abs(cy - f.y) <= GRAB and "t") or (math.abs(cy - (f.y + f.h)) <= GRAB and "b") or ""
  local h = (math.abs(cx - f.x) <= GRAB and "l") or (math.abs(cx - (f.x + f.w)) <= GRAB and "r") or ""
  local edge = v .. h
  return edge ~= "" and edge or nil
end

local function guideAt(cx, cy)
  if not insideArea(cx, cy) then return nil end
  local best, bestDist
  for i, g in ipairs(E.guides.vertical) do
    local d = math.abs(cx - (E.area.x + g / 100 * E.area.w))
    if d <= GRAB and (not bestDist or d < bestDist) then best, bestDist = { axis = "vertical", i = i }, d end
  end
  for i, g in ipairs(E.guides.horizontal) do
    local d = math.abs(cy - (E.area.y + g / 100 * E.area.h))
    if d <= GRAB and (not bestDist or d < bestDist) then best, bestDist = { axis = "horizontal", i = i }, d end
  end
  return best
end

local function updateHover(cx, cy)
  local h
  local b = buttonAt(cx, cy)
  if b then
    h = { kind = "button", id = b }
  elseif inRect(cx, cy, E.panel) then
    h = nil
  else
    local edge = handleAt(cx, cy)
    local g = not edge and guideAt(cx, cy)
    if edge then
      h = { kind = "handle", edge = edge }
    elseif g then
      h = { kind = "guide", axis = g.axis, i = g.i }
    elseif E.tool == "cells" and insideArea(cx, cy) then
      local xs, ys = tools.edges(E.guides)
      local px, py = toPct(cx, cy)
      local i, j = tools.cellAt(xs, ys, px, py)
      h = { kind = "cell", i = i, j = j, box = tools.cellBox(xs, ys, i, j, i, j) }
    end
  end
  local function key(x)
    if not x then return "" end
    return table.concat({ x.kind, tostring(x.id), tostring(x.edge), tostring(x.axis), tostring(x.i), tostring(x.j) }, ":")
  end
  if key(h) ~= key(E.hover) then
    E.hover = h
    redraw()
  end
end

---------------------------------------------------------------------------
-- Toolbar buttons and keys
---------------------------------------------------------------------------
local function runAction(id)
  if id == "tool:cells" then E.tool = "cells"
  elseif id == "tool:draw" then E.tool = "draw"
  elseif id == "guide:v" then addGuide("v")
  elseif id == "guide:h" then addGuide("h")
  elseif id == "clear" then clearAll()
  elseif id == "assign" then chooseApp()
  elseif id == "unassign" then removeAppsFromSelected()
  elseif id == "delete" then deleteSelected()
  elseif id == "undo" then undo()
  elseif id == "toolbar" then E.toolbarTop = not E.toolbarTop
  elseif id == "cancel" then M.close(); return
  elseif id == "save" then save(); return
  elseif id:sub(1, 7) == "preset:" then
    local pid = id:sub(8)
    for _, p in ipairs(ctx.presets.editor) do
      if p.id == pid then applyPreset(p) end
    end
  end
  redraw()
end

local function onKey(e)
  local key = hs.keycodes.map[e:getKeyCode()]
  local flags = e:getFlags()
  if flags.ctrl or flags.alt then return true end   -- e.g. a mode shortcut: not now
  if flags.cmd then
    if key == "z" then undo(); return true end
    if key == "s" then save(); return true end
    return false   -- other Cmd shortcuts (Cmd+Tab etc.) work as usual
  end
  if key == "escape" then
    if E.drag then E.drag, E.preview = nil, nil; redraw() else M.close() end
  elseif key == "return" or key == "padenter" then save()
  elseif key == "delete" or key == "forwarddelete" then
    if E.hover and E.hover.kind == "guide" then removeGuide(E.hover.axis, E.hover.i)
    else deleteSelected() end
  elseif key == "c" then E.tool = "cells"; redraw()
  elseif key == "d" then E.tool = "draw"; redraw()
  elseif key == "t" then E.toolbarTop = not E.toolbarTop; redraw()
  elseif key == "v" or key == "h" then
    local m = hs.mouse.absolutePosition()
    local cx, cy = m.x - E.full.x, m.y - E.full.y
    local px, py = toPct(cx, cy)
    local inside = insideArea(cx, cy)
    addGuide(key, inside and (key == "v" and px or py) or nil)
  elseif key and key:match("^[1-9]$") then
    local p = ctx.presets.editor[tonumber(key)]
    if p then applyPreset(p) end
  end
  return true   -- don't let the key reach the app underneath
end

---------------------------------------------------------------------------
-- Mouse
---------------------------------------------------------------------------
local function onMouseDown(cx, cy, clicks)
  local b = buttonAt(cx, cy)
  if b then runAction(b); return end
  if inRect(cx, cy, E.panel) then return end

  local edge = handleAt(cx, cy)
  if edge then
    pushUndo()
    E.drag = { kind = "resize", edge = edge, zone = E.selZone, orig = copy(E.selZone) }
    return
  end

  local g = guideAt(cx, cy)
  if g then
    -- Zones with an edge on this guide move with it.
    local list = g.axis == "vertical" and E.guides.vertical or E.guides.horizontal
    local value, attached = list[g.i], {}
    for _, z in ipairs(E.zones) do
      local a1 = g.axis == "vertical" and z.x or z.y
      local a2 = a1 + (g.axis == "vertical" and z.w or z.h)
      if math.abs(a1 - value) < 0.1 then attached[#attached + 1] = { zone = z, side = "start", far = a2, orig = copy(z) } end
      if math.abs(a2 - value) < 0.1 then attached[#attached + 1] = { zone = z, side = "end", far = a1, orig = copy(z) } end
    end
    E.drag = { kind = "guide", axis = g.axis, i = g.i, startedUndo = false, attached = attached }
    return
  end

  if not insideArea(cx, cy) then
    E.selZone = nil; sync(); redraw()
    return
  end

  local px, py = toPct(cx, cy)
  local zi = tools.zoneAt(E.zones, px, py)

  if clicks >= 2 and zi then
    E.selZone = E.zones[zi]; sync(); redraw()
    chooseApp()
    return
  end

  if E.tool == "cells" then
    local xs, ys = tools.edges(E.guides)
    local i, j = tools.cellAt(xs, ys, px, py)
    E.drag = { kind = "cells", i1 = i, j1 = j, i2 = i, j2 = j, zone = zi and E.zones[zi],
               x0 = cx, y0 = cy, moved = false }
  else
    if zi then
      E.selZone = E.zones[zi]; sync()
      E.drag = { kind = "move", zone = E.zones[zi], orig = copy(E.zones[zi]),
                 px0 = px, py0 = py, x0 = cx, y0 = cy, moved = false }
    else
      E.selZone = nil; sync()
      local sx = tools.snapTo(px, tools.edgeCandidates("x", E.guides, E.zones), pctX(SNAP))
      local sy = tools.snapTo(py, tools.edgeCandidates("y", E.guides, E.zones), pctY(SNAP))
      E.drag = { kind = "draw", sx = sx, sy = sy, x0 = cx, y0 = cy, moved = false }
    end
  end
  redraw()
end

local function onMouseDragged(cx, cy, flags)
  local d = E.drag
  if not d then return end
  if d.x0 and (math.abs(cx - d.x0) + math.abs(cy - d.y0)) > 5 then d.moved = true end
  local px, py = toPct(cx, cy)

  if d.kind == "guide" then
    if not d.startedUndo then pushUndo(); d.startedUndo = true end
    local list = d.axis == "vertical" and E.guides.vertical or E.guides.horizontal
    local p = d.axis == "vertical" and px or py
    p = math.max(0, math.min(100, p))
    if not flags.alt then   -- Option = no magnetic snapping
      p = tools.snapTo(p, tools.SNAPS, math.max(0.8, d.axis == "vertical" and pctX(12) or pctY(12)))
    end
    -- Dragged onto the screen edge: the guide will be removed when you let
    -- go, and zones that were following it go back to where they started.
    d.removing = (p <= 1 or p >= 99)
    E.removingGuide = d.removing
    if d.removing then
      list[d.i] = p
      for _, a in ipairs(d.attached) do
        local z, o = a.zone, a.orig
        z.x, z.y, z.w, z.h = o.x, o.y, o.w, o.h
      end
      redraw()
      return
    end
    -- keep attached zones at least MIN_SIZE big
    for _, a in ipairs(d.attached) do
      if a.side == "start" then p = math.min(p, a.far - tools.MIN_SIZE)
      else p = math.max(p, a.far + tools.MIN_SIZE) end
    end
    list[d.i] = p
    for _, a in ipairs(d.attached) do
      local z = a.zone
      if d.axis == "vertical" then
        if a.side == "start" then z.x, z.w = p, a.far - p else z.w = p - z.x end
      else
        if a.side == "start" then z.y, z.h = p, a.far - p else z.h = p - z.y end
      end
    end

  elseif d.kind == "cells" then
    local xs, ys = tools.edges(E.guides)
    d.i2, d.j2 = tools.cellAt(xs, ys, px, py)
    if d.i2 ~= d.i1 or d.j2 ~= d.j1 then d.moved = true end
    E.preview = d.moved and tools.cellBox(xs, ys, d.i1, d.j1, d.i2, d.j2) or nil

  elseif d.kind == "draw" then
    local ex = tools.snapTo(px, tools.edgeCandidates("x", E.guides, E.zones), pctX(SNAP))
    local ey = tools.snapTo(py, tools.edgeCandidates("y", E.guides, E.zones), pctY(SNAP))
    ex, ey = math.max(0, math.min(100, ex)), math.max(0, math.min(100, ey))
    E.preview = d.moved and { x = math.min(d.sx, ex), y = math.min(d.sy, ey),
                              w = math.abs(ex - d.sx), h = math.abs(ey - d.sy) } or nil

  elseif d.kind == "move" then
    if not d.moved then return end
    if not d.startedUndo then pushUndo(); d.startedUndo = true end
    local skip = indexOf(d.zone)
    local z, o = d.zone, d.orig
    local nx, ny = o.x + (px - d.px0), o.y + (py - d.py0)
    -- snap whichever edge (left/right, top/bottom) is closest to something
    local cxs = tools.edgeCandidates("x", E.guides, E.zones, skip)
    local cys = tools.edgeCandidates("y", E.guides, E.zones, skip)
    local l, lOk = tools.snapTo(nx, cxs, pctX(SNAP))
    local r, rOk = tools.snapTo(nx + o.w, cxs, pctX(SNAP))
    if lOk then nx = l elseif rOk then nx = r - o.w end
    local t, tOk = tools.snapTo(ny, cys, pctY(SNAP))
    local b, bOk = tools.snapTo(ny + o.h, cys, pctY(SNAP))
    if tOk then ny = t elseif bOk then ny = b - o.h end
    z.x, z.y = math.max(0, math.min(100 - o.w, nx)), math.max(0, math.min(100 - o.h, ny))

  elseif d.kind == "resize" then
    local z, o, e = d.zone, d.orig, d.edge
    local skip = indexOf(z)
    local x1, y1, x2, y2 = o.x, o.y, o.x + o.w, o.y + o.h
    local cxs = tools.edgeCandidates("x", E.guides, E.zones, skip)
    local cys = tools.edgeCandidates("y", E.guides, E.zones, skip)
    local min = tools.MIN_SIZE
    if e:find("l") then x1 = math.min(tools.snapTo(math.max(0, px), cxs, pctX(SNAP)), x2 - min) end
    if e:find("r") then x2 = math.max(tools.snapTo(math.min(100, px), cxs, pctX(SNAP)), x1 + min) end
    if e:sub(1, 1) == "t" then y1 = math.min(tools.snapTo(math.max(0, py), cys, pctY(SNAP)), y2 - min) end
    if e:sub(1, 1) == "b" then y2 = math.max(tools.snapTo(math.min(100, py), cys, pctY(SNAP)), y1 + min) end
    z.x, z.y, z.w, z.h = x1, y1, x2 - x1, y2 - y1
  end
  redraw()
end

local function onMouseUp(cx, cy)
  local d = E.drag
  E.drag, E.preview = nil, nil
  if not d then return end

  if d.kind == "guide" then
    local list = d.axis == "vertical" and E.guides.vertical or E.guides.horizontal
    E.removingGuide = nil
    if d.removing then
      table.remove(list, d.i)
      toast("Guide removed", 1)
    end
    renumber()

  elseif d.kind == "cells" then
    local xs, ys = tools.edges(E.guides)
    if not d.moved then
      if d.zone then
        E.selZone = d.zone; sync()
      else
        addZone(tools.cellBox(xs, ys, d.i1, d.j1, d.i1, d.j1), false)
      end
    else
      addZone(tools.cellBox(xs, ys, d.i1, d.j1, d.i2, d.j2), true)
    end

  elseif d.kind == "draw" then
    local px, py = toPct(cx, cy)
    local ex = tools.snapTo(px, tools.edgeCandidates("x", E.guides, E.zones), pctX(SNAP))
    local ey = tools.snapTo(py, tools.edgeCandidates("y", E.guides, E.zones), pctY(SNAP))
    ex, ey = math.max(0, math.min(100, ex)), math.max(0, math.min(100, ey))
    local z = { x = math.min(d.sx, ex), y = math.min(d.sy, ey), w = math.abs(ex - d.sx), h = math.abs(ey - d.sy) }
    if d.moved and z.w >= tools.MIN_SIZE and z.h >= tools.MIN_SIZE then
      addZone(z, false)
    end

  elseif d.kind == "move" or d.kind == "resize" then
    renumber()
  end
  redraw()
end

---------------------------------------------------------------------------
-- The event watcher: only acts on the editor's screen
---------------------------------------------------------------------------
local function handle(e)
  local t = e:getType()
  if t == types.keyDown then return E.hasKeys and onKey(e) end
  if t == types.keyUp then return E.hasKeys and not e:getFlags().cmd end

  local loc = e:location()
  local cx, cy = loc.x - E.full.x, loc.y - E.full.y
  local onOurScreen = cx >= 0 and cy >= 0 and cx <= E.full.w and cy <= E.full.h
  if t == types.leftMouseDown or t == types.rightMouseDown then
    if onOurScreen then E.hasKeys = true
    elseif E.hasKeys then
      E.hasKeys = false
      toast("Keys now go to your other apps  ·  click here to carry on editing", 4)
    end
  end
  if not onOurScreen and not E.drag then return false end

  if t == types.rightMouseDown then
    local g = not E.drag and guideAt(cx, cy)
    if g then removeGuide(g.axis, g.i); updateHover(cx, cy) end
  elseif t == types.leftMouseDown then
    local clicks = e:getProperty(hs.eventtap.event.properties.mouseEventClickState)
    onMouseDown(cx, cy, clicks)
  elseif t == types.leftMouseDragged then
    onMouseDragged(cx, cy, e:getFlags())
  elseif t == types.leftMouseUp then
    onMouseUp(cx, cy)
    updateHover(cx, cy)
  elseif t == types.mouseMoved then
    updateHover(cx, cy)
    return false
  end
  return true   -- clicks on the editor's screen don't reach apps underneath
end

local function onEvent(e)
  if not E or E.paused then return false end
  local ok, result = pcall(handle, e)
  if ok then return result end
  -- Never leave you stuck behind a broken editor.
  ctx.log.e("Zone editor error: " .. tostring(result))
  hs.alert.show("The zone editor hit a problem and closed without saving.\n"
    .. "Details are in the Hammerspoon console.", 4)
  ctx.timers.after(0, function() M.close() end)
  return false
end

-- Redraw at most 60 times a second, only when something changed.
local function tick()
  if not E then return end
  if not ctx.displays.screenFor(E.uuid) then M.close(); return end  -- screen unplugged
  if E.toast and now() > E.toast.untilTime then E.toast = nil; redraw() end
  if E.needsRender then
    E.needsRender = false
    sync()
    local ok, err = pcall(function()
      E.canvas:replaceElements(render.elements(E, ctx.presets.editor))
    end)
    if not ok then
      ctx.log.e("Zone editor drawing error: " .. tostring(err))
      hs.alert.show("The zone editor hit a problem and closed without saving.", 3)
      M.close()
    end
  end
end

---------------------------------------------------------------------------
-- Opening
---------------------------------------------------------------------------
-- Open the editor on `screen` (default: the screen the mouse is on).
function M.open(screen)
  if E then
    if #E.undo > 0 then   -- don't throw away unsaved work
      toast("You're still editing here. Save or cancel first", 3)
      return
    end
    M.close()
  end
  screen = screen or hs.mouse.getCurrentScreen() or hs.screen.mainScreen()

  -- In Auto Snap Off, edit the mode you were in before.
  local mode = ctx.modes.current()
  if mode.id == "off" then
    mode = ctx.modes.get(ctx.cfg.lastMode)
    if not mode or mode.id == "off" then
      for _, m in ipairs(ctx.modes.list()) do if m.id ~= "off" then mode = m; break end end
    end
  end
  if not mode then return end

  local uuid = screen:getUUID()
  local saved = mode.displays[uuid]
  local full, usable = screen:fullFrame(), screen:frame()
  E = {
    screen = screen, uuid = uuid, mode = mode, label = ctx.displays.labelFor(screen),
    full = { x = full.x, y = full.y, w = full.w, h = full.h },
    area = { x = usable.x - full.x, y = usable.y - full.y, w = usable.w, h = usable.h },
    zones = copy((saved and saved.zones) or {}),
    tool = "cells", undo = {}, toolbarTop = false, needsRender = true,
    hasKeys = true,                      -- key presses go to the editor
    rulesAtOpen = copy(mode.rules or {}),
  }
  local g = saved and saved.guides
  if g and type(g.vertical) == "table" and type(g.horizontal) == "table" then
    E.guides = copy(g)
  else
    E.guides = tools.guidesFromZones(E.zones)
  end
  E.rules = {}
  for _, r in ipairs(mode.rules or {}) do E.rules[#E.rules + 1] = copy(r) end
  linkRules()
  E.appsInZone = appsInZone

  E.canvas = hs.canvas.new(full)
  E.canvas:level(hs.canvas.windowLevels.floating)
  E.canvas:show(0.15)

  ctx.snapping.stop()   -- no Shift-drag snapping while editing

  tap = hs.eventtap.new({ types.leftMouseDown, types.leftMouseDragged, types.leftMouseUp,
                          types.mouseMoved, types.rightMouseDown, types.rightMouseUp,
                          types.keyDown, types.keyUp }, onEvent)
  tap:start()
  ticker = hs.timer.doEvery(1 / 60, tick)
  watchdog = hs.timer.doEvery(2, function()   -- macOS can switch watchers off
    if tap and not tap:isEnabled() then tap:start() end
  end)
  toast("Editing " .. mode.name .. " on " .. E.label .. "  ·  Esc to cancel, Return to save", 2.5)
end

-- For testing from the console
M._state = function() return E end
M._test = { setRule = function(name) setRule(name) end, save = function() save() end,
            event = function(e) return onEvent(e) end }

return M
