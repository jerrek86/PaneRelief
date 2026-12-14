-- recorder.lua
-- The "Press the new shortcut" box used by ▦ → Keyboard shortcuts.
-- While it's open, Pane Relief's own shortcuts are switched off, so pressing
-- keys Pane Relief already uses records them instead of running them.

local M = {}
local ctx
local canvas, tap, timeout

function M.init(main) ctx = main end

local SYMBOLS = { ctrl = "⌃", alt = "⌥", shift = "⇧", cmd = "⌘" }
local ORDER = { "ctrl", "alt", "shift", "cmd" }
local types = hs.eventtap.event.types

local function modsFrom(flags)
  local out = {}
  for _, m in ipairs(ORDER) do if flags[m] then out[#out + 1] = m end end
  return out
end

local function draw(title, big, note)
  local w, h = 540, 180
  if not canvas then
    local screen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
    local f = screen:frame()
    canvas = hs.canvas.new({ x = f.x + (f.w - w) / 2, y = f.y + f.h * 0.3, w = w, h = h })
    canvas:level(hs.canvas.windowLevels.modalPanel)
    canvas:show(0.1)
  end
  canvas:replaceElements({
    { type = "rectangle", action = "strokeAndFill",
      fillColor = { red = 0.11, green = 0.12, blue = 0.15, alpha = 0.97 },
      strokeColor = { white = 1, alpha = 0.15 }, strokeWidth = 1,
      roundedRectRadii = { xRadius = 14, yRadius = 14 } },
    { type = "text", text = title, frame = { x = 20, y = 16, w = w - 40, h = 24 },
      textSize = 15, textColor = { white = 1, alpha = 0.75 }, textAlignment = "center" },
    { type = "text", text = big, frame = { x = 20, y = 50, w = w - 40, h = 52 },
      textSize = 34, textColor = { white = 1, alpha = 1 }, textAlignment = "center" },
    { type = "text", text = note, frame = { x = 20, y = 114, w = w - 40, h = 56 },
      textSize = 13, textColor = { white = 1, alpha = 0.6 }, textAlignment = "center" },
  })
end

function M.cancel()
  if tap then tap:stop() end
  if timeout then timeout:stop() end
  if canvas then canvas:delete() end
  tap, timeout, canvas = nil, nil, nil
end

function M.isOpen() return tap ~= nil end

-- Show the box and wait for a key combination.
-- done(result) gets "ctrl+alt+k" style text, "" if you pressed Delete
-- (remove the shortcut), or nil if you cancelled.
function M.record(title, current, done)
  M.cancel()
  ctx.hotkeys.unbindAll()
  local hint = "Esc cancels  ·  Delete removes the shortcut"
  local note = hint
  if current and current ~= "" then note = "Now: " .. ctx.hotkeys.pretty(current) .. "\n" .. hint end
  local waitingText = "Press the new shortcut…"
  draw(title, waitingText, note)

  local finished = false
  local function finish(result)
    if finished then return end
    finished = true
    M.cancel()
    ctx:bindHotkeys()
    ctx.timers.after(0.05, function() done(result) end)
  end

  tap = hs.eventtap.new({ types.keyDown, types.flagsChanged }, function(e)
    local flags = e:getFlags()
    if e:getType() == types.flagsChanged then
      local s = ""
      for _, m in ipairs(modsFrom(flags)) do s = s .. SYMBOLS[m] end
      draw(title, s ~= "" and (s .. " …") or waitingText, note)
      return false
    end
    local key = hs.keycodes.map[e:getKeyCode()]
    local mods = modsFrom(flags)
    if #mods == 0 and key == "escape" then finish(nil); return true end
    if #mods == 0 and (key == "delete" or key == "forwarddelete") then finish(""); return true end
    local fkey = key and key:match("^f%d+$")
    if not key or not (flags.ctrl or flags.alt or flags.cmd or fkey) then
      draw(title, "Add ⌃, ⌥ or ⌘",
        "Shortcuts need Control, Option or Command\n(F1–F20 also work on their own)\n" .. hint)
      return true
    end
    local text = (#mods > 0 and (table.concat(mods, "+") .. "+") or "") .. key
    finish(text)
    return true
  end)
  tap:start()
  timeout = hs.timer.doAfter(30, function() finish(nil) end)   -- don't hang around forever
end

return M
