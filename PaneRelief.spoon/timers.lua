-- timers.lua
-- "Do this after a short delay", done safely.
--
-- Hammerspoon can throw away a delayed action if nothing is holding on to
-- it, which would make Pane Relief occasionally skip a snap. Every delayed
-- action goes through here, and is kept until it has run.

local M = {}
local live = {}

-- Run `fn` after `delay` seconds. Returns the timer (call :stop() to cancel).
function M.after(delay, fn)
  local timer
  timer = hs.timer.doAfter(delay, function()
    live[timer] = nil
    fn()
  end)
  live[timer] = true
  return timer
end

-- Cancel a timer made with M.after.
function M.cancel(timer)
  if timer then
    timer:stop()
    live[timer] = nil
  end
end

return M
