-- windows.lua
-- Moves and resizes a window to a target rectangle, reliably.
-- Shared by snapping, app rules and keyboard shortcuts.

local M = {}
local ctx

function M.init(main) ctx = main end

-- Put `win` exactly at `frame` (an hs.geometry rect in screen points).
-- Some apps (Electron apps, apps moving between screens of different sizes)
-- ignore the first resize, so we check again shortly after and retry once.
function M.place(win, frame)
  if not win then return end
  win:setFrame(frame, 0)  -- 0 = no animation
  ctx.timers.after(0.15, function()
    local ok, current = pcall(function() return win:frame() end)
    if ok and current and not ctx.geometry.sameFrame(current, frame) then
      win:setFrame(frame, 0)
    end
  end)
end

return M
