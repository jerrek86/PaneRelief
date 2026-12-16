-- windows.lua
-- Moves and resizes a window to a target rectangle, reliably.
-- Shared by snapping, app rules and keyboard shortcuts.

local M = {}
local ctx
local checks = {}   -- window ID -> the follow-up check still to come

function M.init(main) ctx = main end

-- Forget the follow-up check for one window, or for all of them.
function M.cancel(id)
  if id and checks[id] then ctx.timers.cancel(checks[id]); checks[id] = nil end
end
function M.cancelAll()
  for id in pairs(checks) do ctx.timers.cancel(checks[id]); checks[id] = nil end
end

-- Put `win` exactly at `frame` (an hs.geometry rect in screen points).
-- Some apps (Electron apps, apps moving between screens of different sizes)
-- ignore the first resize, so we check again shortly after and retry once.
function M.place(win, frame)
  if not win then return end
  local id = win:id()
  M.cancel(id)
  win:setFrame(frame, 0)  -- 0 = no animation
  if not id then return end
  checks[id] = ctx.timers.after(0.15, function()
    checks[id] = nil
    local ok, current = pcall(function() return win:frame() end)
    if ok and current and not ctx.geometry.sameFrame(current, frame) then
      win:setFrame(frame, 0)
    end
  end)
end

return M
