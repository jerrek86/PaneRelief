-- editor/render.lua
-- Draws the zone editor: dimmed screen, zones, guides, toolbar and messages.
-- It turns the editor's current state into a list of shapes for hs.canvas.
-- It also records where the toolbar buttons and zone handles are, so the
-- editor knows what you clicked.

local R = {}

-- Colours (red/green/blue/alpha, 0 to 1). Change these to restyle the editor.
local C = {
  dim          = { white = 0, alpha = 0.55 },
  area         = { white = 1, alpha = 0.05 },
  areaEdge     = { white = 1, alpha = 0.30 },
  zone         = { red = 0.20, green = 0.45, blue = 0.95, alpha = 0.30 },
  zoneEdge     = { red = 0.55, green = 0.75, blue = 1.00, alpha = 0.90 },
  zoneSel      = { red = 0.25, green = 0.55, blue = 1.00, alpha = 0.50 },
  zoneSelEdge  = { white = 1, alpha = 1 },
  preview      = { red = 0.30, green = 0.85, blue = 0.50, alpha = 0.35 },
  previewEdge  = { red = 0.45, green = 1.00, blue = 0.60, alpha = 1 },
  cellHover    = { white = 1, alpha = 0.08 },
  guide        = { red = 1.00, green = 0.62, blue = 0.20, alpha = 0.85 },
  guideHot     = { red = 1.00, green = 0.75, blue = 0.35, alpha = 1 },
  text         = { white = 1, alpha = 0.95 },
  textDim      = { white = 1, alpha = 0.60 },
  textOff      = { white = 1, alpha = 0.30 },
  panel        = { red = 0.11, green = 0.12, blue = 0.15, alpha = 0.97 },
  panelEdge    = { white = 1, alpha = 0.15 },
  button       = { white = 1, alpha = 0.08 },
  buttonHot    = { white = 1, alpha = 0.18 },
  buttonOn     = { red = 0.20, green = 0.50, blue = 1.00, alpha = 0.95 },
  save         = { red = 0.18, green = 0.62, blue = 0.34, alpha = 1 },
  handle       = { white = 1, alpha = 1 },
  toast        = { red = 0.08, green = 0.09, blue = 0.11, alpha = 0.95 },
}

local FONT = 13
local BUTTON_H, BUTTON_PAD, GAP, GROUP_GAP, ROW_GAP, PANEL_PAD = 28, 12, 6, 18, 8, 12
local HANDLE = 10

-- Width of a piece of text (cached, measuring is slow-ish).
local widthCache = {}
local function textWidth(s, size)
  local key = s .. "@" .. size
  if not widthCache[key] then
    local ok, sz = pcall(hs.drawing.getTextDrawingSize, s, { size = size })
    widthCache[key] = (ok and sz and sz.w) or (#s * size * 0.6)
  end
  return widthCache[key]
end

local function rect(frame, fill, stroke, width, radius)
  return {
    type = "rectangle", action = stroke and "strokeAndFill" or "fill", frame = frame,
    fillColor = fill or { alpha = 0 }, strokeColor = stroke, strokeWidth = width or 1,
    roundedRectRadii = radius and { xRadius = radius, yRadius = radius } or nil,
  }
end

local function text(s, frame, size, color, align)
  return { type = "text", text = s, frame = frame, textSize = size,
           textColor = color or C.text, textAlignment = align or "center" }
end

local function line(x1, y1, x2, y2, color, width)
  return { type = "segments", action = "stroke", strokeColor = color, strokeWidth = width,
           coordinates = { { x = x1, y = y1 }, { x = x2, y = y2 } } }
end

-- Percent -> canvas coordinates
local function toX(E, p) return E.area.x + p / 100 * E.area.w end
local function toY(E, p) return E.area.y + p / 100 * E.area.h end
local function zoneFrame(E, z)
  return { x = toX(E, z.x), y = toY(E, z.y), w = z.w / 100 * E.area.w, h = z.h / 100 * E.area.h }
end
R.zoneFrame = zoneFrame

-- Format a percentage like "33.3%"
local function pct(v)
  local s = string.format("%.1f", v):gsub("%.0$", "")
  return s .. "%"
end

---------------------------------------------------------------------------
-- Toolbar
---------------------------------------------------------------------------
-- Each row is a list of groups; each group a list of buttons.
local function toolbarRows(E, presets)
  local sel = E.selected ~= nil
  local presetGroup = {}
  for _, p in ipairs(presets) do
    presetGroup[#presetGroup + 1] = { id = "preset:" .. p.id, label = p.label }
  end
  return {
    {
      { { id = "tool:cells", label = "Cells", on = E.tool == "cells" },
        { id = "tool:draw", label = "Draw", on = E.tool == "draw" } },
      presetGroup,
      { { id = "guide:v", label = "+ Vertical guide" },
        { id = "guide:h", label = "+ Horizontal guide" },
        { id = "clear", label = "Clear all" } },
    },
    {
      { { id = "assign", label = "Assign app…", off = not sel },
        { id = "unassign", label = "Remove apps", off = not sel },
        { id = "delete", label = "Delete zone", off = not sel } },
      { { id = "undo", label = "Undo", off = #E.undo == 0 },
        { id = "toolbar", label = E.toolbarTop and "Toolbar ↓" or "Toolbar ↑" } },
      { { id = "cancel", label = "Cancel" },
        { id = "save", label = "Save", save = true } },
    },
  }
end

local function hintText(E)
  if E.selected then
    return "Zone " .. E.selected .. " selected  ·  drag its edges to resize"
      .. (E.tool == "draw" and ", drag it to move" or "")
      .. "  ·  Delete removes it  ·  double-click or Assign app… to send an app here"
  end
  if E.tool == "cells" then
    return "Click a cell to make it a zone  ·  drag across cells to merge them  ·  "
      .. "drag the orange guides to move them  ·  right-click a guide to remove it"
  end
  return "Drag on an empty spot to draw a zone (edges snap to guides and other zones)  ·  "
    .. "click a zone to select it"
end

local function drawToolbar(E, els, presets)
  local rows = toolbarRows(E, presets)
  -- measure
  local rowWidths = {}
  for r, row in ipairs(rows) do
    local w = 0
    for g, group in ipairs(row) do
      for b, btn in ipairs(group) do
        btn.w = textWidth(btn.label, FONT) + BUTTON_PAD * 2
        w = w + btn.w + (b > 1 and GAP or 0)
      end
      w = w + (g > 1 and GROUP_GAP or 0)
    end
    rowWidths[r] = w
  end
  local title = "Editing " .. E.mode.name .. "  ·  " .. E.label
  local hint = hintText(E)
  local panelW = math.max(rowWidths[1], rowWidths[2], textWidth(title, 15), textWidth(hint, 12)) + PANEL_PAD * 2
  panelW = math.min(panelW, E.area.w - 20)
  local panelH = PANEL_PAD + 20 + 18 + ROW_GAP + BUTTON_H * 2 + ROW_GAP + PANEL_PAD
  local px = E.area.x + (E.area.w - panelW) / 2
  local py = E.toolbarTop and (E.area.y + 14) or (E.area.y + E.area.h - panelH - 14)
  E.panel = { x = px, y = py, w = panelW, h = panelH }

  els[#els + 1] = rect(E.panel, C.panel, C.panelEdge, 1, 12)
  els[#els + 1] = text(title, { x = px, y = py + PANEL_PAD - 2, w = panelW, h = 22 }, 15, C.text)
  els[#els + 1] = text(hint, { x = px + 8, y = py + PANEL_PAD + 20, w = panelW - 16, h = 18 }, 12, C.textDim)

  E.buttons = {}
  local y = py + PANEL_PAD + 20 + 18 + ROW_GAP
  for r, row in ipairs(rows) do
    local x = px + (panelW - rowWidths[r]) / 2
    for g, group in ipairs(row) do
      if g > 1 then x = x + GROUP_GAP end
      for b, btn in ipairs(group) do
        if b > 1 then x = x + GAP end
        local frame = { x = x, y = y, w = btn.w, h = BUTTON_H }
        local hot = E.hover and E.hover.kind == "button" and E.hover.id == btn.id and not btn.off
        local fill = btn.on and C.buttonOn or (btn.save and C.save) or (hot and C.buttonHot) or C.button
        els[#els + 1] = rect(frame, fill, nil, nil, 7)
        els[#els + 1] = text(btn.label, { x = x, y = y + 5, w = btn.w, h = BUTTON_H - 6 },
          FONT, btn.off and C.textOff or C.text)
        if not btn.off then E.buttons[#E.buttons + 1] = { id = btn.id, frame = frame } end
        x = x + btn.w
      end
    end
    y = y + BUTTON_H + ROW_GAP
  end
end

---------------------------------------------------------------------------
-- Main drawing
---------------------------------------------------------------------------
function R.elements(E, presets)
  local els = {}
  local a = E.area

  -- dimmed screen with the usable area outlined
  els[#els + 1] = rect({ x = 0, y = 0, w = E.full.w, h = E.full.h }, C.dim)
  els[#els + 1] = rect(a, C.area, C.areaEdge, 1)

  -- in Cells mode, lightly show the cell under the mouse
  if E.tool == "cells" and E.hover and E.hover.kind == "cell" and not E.drag then
    els[#els + 1] = rect(zoneFrame(E, E.hover.box), C.cellHover)
  end

  -- zones
  E.handles = {}
  for i, z in ipairs(E.zones) do
    local f = zoneFrame(E, z)
    local selected = (i == E.selected)
    els[#els + 1] = rect({ x = f.x + 2, y = f.y + 2, w = f.w - 4, h = f.h - 4 },
      selected and C.zoneSel or C.zone, selected and C.zoneSelEdge or C.zoneEdge, selected and 3 or 2, 8)
    local size = math.max(16, math.min(56, math.min(f.w, f.h) / 3))
    els[#els + 1] = text(tostring(i), { x = f.x, y = f.y + f.h / 2 - size * 0.75, w = f.w, h = size * 1.4 }, size, C.text)
    local apps = E.appsInZone(i)
    if #apps > 0 then
      els[#els + 1] = text(table.concat(apps, ", "),
        { x = f.x + 8, y = f.y + f.h / 2 + size * 0.6, w = f.w - 16, h = 36 }, 13, C.textDim)
    end
  end

  -- resize handles on the selected zone
  if E.selected and E.zones[E.selected] then
    local f = zoneFrame(E, E.zones[E.selected])
    local spots = {
      { edge = "tl", x = f.x, y = f.y }, { edge = "t", x = f.x + f.w / 2, y = f.y },
      { edge = "tr", x = f.x + f.w, y = f.y }, { edge = "r", x = f.x + f.w, y = f.y + f.h / 2 },
      { edge = "br", x = f.x + f.w, y = f.y + f.h }, { edge = "b", x = f.x + f.w / 2, y = f.y + f.h },
      { edge = "bl", x = f.x, y = f.y + f.h }, { edge = "l", x = f.x, y = f.y + f.h / 2 },
    }
    for _, s in ipairs(spots) do
      els[#els + 1] = rect({ x = s.x - HANDLE / 2, y = s.y - HANDLE / 2, w = HANDLE, h = HANDLE }, C.handle, nil, nil, 2)
    end
  end

  -- what you're creating right now (cell merge or drawn rectangle)
  if E.preview then
    local f = zoneFrame(E, E.preview)
    els[#els + 1] = rect(f, C.preview, C.previewEdge, 2, 8)
    els[#els + 1] = text(pct(E.preview.w) .. " × " .. pct(E.preview.h),
      { x = f.x, y = f.y + f.h / 2 - 10, w = f.w, h = 22 }, 14, C.text)
  end

  -- guides (drawn on top so you can always grab them)
  for _, axis in ipairs({ "vertical", "horizontal" }) do
    for i, g in ipairs(E.guides[axis]) do
      local hot = (E.hover and E.hover.kind == "guide" and E.hover.axis == axis and E.hover.i == i)
        or (E.drag and E.drag.kind == "guide" and E.drag.axis == axis and E.drag.i == i)
      local color, width = hot and C.guideHot or C.guide, hot and 3 or 2
      if axis == "vertical" then
        local x = toX(E, g)
        els[#els + 1] = line(x, a.y, x, a.y + a.h, color, width)
        els[#els + 1] = { type = "circle", action = "fill", fillColor = color,
                          center = { x = x, y = a.y + 10 }, radius = hot and 7 or 5 }
        if hot then
          els[#els + 1] = rect({ x = x - 32, y = a.y + 22, w = 64, h = 22 }, C.panel, color, 1, 6)
          els[#els + 1] = text((E.removingGuide and E.drag and E.drag.axis == axis and E.drag.i == i) and "Remove" or pct(g), { x = x - 32, y = a.y + 25, w = 64, h = 20 }, 12, C.text)
        end
      else
        local y = toY(E, g)
        els[#els + 1] = line(a.x, y, a.x + a.w, y, color, width)
        els[#els + 1] = { type = "circle", action = "fill", fillColor = color,
                          center = { x = a.x + 10, y = y }, radius = hot and 7 or 5 }
        if hot then
          els[#els + 1] = rect({ x = a.x + 22, y = y - 11, w = 64, h = 22 }, C.panel, color, 1, 6)
          els[#els + 1] = text((E.removingGuide and E.drag and E.drag.axis == axis and E.drag.i == i) and "Remove" or pct(g), { x = a.x + 22, y = y - 8, w = 64, h = 20 }, 12, C.text)
        end
      end
    end
  end

  drawToolbar(E, els, presets)

  -- a short message (e.g. "Saved", "Slack → zone 2")
  if E.toast then
    local w = textWidth(E.toast.text, 15) + 40
    local y = E.toolbarTop and (a.y + a.h - 60) or (a.y + 20)
    local f = { x = a.x + (a.w - w) / 2, y = y, w = w, h = 36 }
    els[#els + 1] = rect(f, C.toast, C.panelEdge, 1, 10)
    els[#els + 1] = text(E.toast.text, { x = f.x, y = f.y + 8, w = f.w, h = 24 }, 15, C.text)
  end

  return els
end

R.HANDLE = HANDLE
return R
