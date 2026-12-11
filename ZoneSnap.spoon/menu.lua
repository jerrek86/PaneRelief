-- menu.lua
-- The ZoneSnap icon in the menu bar. It shows the current mode's name and
-- opens a menu to switch modes and reach ZoneSnap's other tools.

local M = {}
local ctx
local bar

function M.init(main) ctx = main end

local function buildMenu()
  local items = {}
  local current = ctx.modes.current()
  for _, mode in ipairs(ctx.modes.list()) do
    local keys = ctx.hotkeys.pretty(mode.hotkey)
    items[#items + 1] = {
      title = mode.name .. (keys ~= "" and ("   " .. keys) or ""),
      checked = mode.id == current.id,
      fn = function() ctx.modes.switch(mode.id) end,
    }
  end
  if current.id == "off" then
    items[#items + 1] = {
      title = ctx:settings().snapInOffMode and "   Apps aren't placed automatically; Shift-drag still works"
        or "   ZoneSnap is paused", disabled = true }
  end
  items[#items + 1] = { title = "-" }
  items[#items + 1] = {
    title = "Arrange all",
    disabled = (ctx.rules == nil) or ctx.modes.isOff(),
    fn = function() if ctx.rules then ctx.rules.arrangeAll() end end,
  }
  items[#items + 1] = { title = "Edit zones…  (coming in Stage 5)", disabled = true }
  items[#items + 1] = { title = "-" }
  items[#items + 1] = {
    title = "Open settings file",
    fn = function() hs.execute("open -t " .. string.format("%q", ctx.config.path)) end,
  }
  items[#items + 1] = { title = "Reload settings", fn = function() ctx:reloadConfig() end }
  items[#items + 1] = { title = "Open Hammerspoon console", fn = function() hs.openConsole() end }
  return items
end

-- Refresh the menu bar title (call after the mode changes).
function M.update()
  if not bar then return end
  local mode = ctx.modes.current()
  bar:setTitle("▦ " .. mode.name)
  bar:setTooltip("ZoneSnap: " .. mode.name .. " mode")
end

function M.start()
  if bar then bar:delete() end
  bar = hs.menubar.new(true, "ZoneSnap")
  bar:setMenu(buildMenu)
  M.update()
end

function M.stop()
  if bar then bar:delete() end
  bar = nil
end

return M
