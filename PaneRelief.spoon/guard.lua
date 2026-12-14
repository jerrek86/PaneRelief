-- guard.lua
-- The safety check: decides whether Pane Relief is allowed to touch a window.
-- Every feature that moves a window asks guard.canTouch(window) first.
--
-- Pane Relief leaves a window alone if it is:
--   * not a normal app window (dialogs, sheets, popups, floating panels,
--     password prompts, menus, tooltips...)
--   * in macOS native full screen (green button / Ctrl+Cmd+F)
--   * minimized, or its app is hidden
--   * owned by a macOS system component (System Settings, Dock / Mission
--     Control, Stage Manager, Spotlight, Control Center, login prompts...)
--   * owned by an app in your "ignoreApps" list in config.json

local M = {}

-- macOS system pieces that must never be moved, by their internal ID.
local SYSTEM_APPS = {
  ["com.apple.systempreferences"] = true,          -- System Settings
  ["com.apple.SecurityAgent"] = true,              -- password prompts
  ["com.apple.LocalAuthentication.UIAgent"] = true, -- Touch ID prompts
  ["com.apple.loginwindow"] = true,
  ["com.apple.dock"] = true,                       -- Dock, Mission Control, Launchpad
  ["com.apple.WindowManager"] = true,              -- Stage Manager
  ["com.apple.notificationcenterui"] = true,
  ["com.apple.controlcenter"] = true,
  ["com.apple.Spotlight"] = true,
  ["com.apple.screencaptureui"] = true,            -- screenshot toolbar
  ["com.apple.UserNotificationCenter"] = true,     -- system alerts
  ["com.apple.coreservices.uiagent"] = true,       -- "are you sure you want to open" prompts
  ["com.apple.CoreLocationAgent"] = true,
  ["com.apple.universalcontrol"] = true,
}

-- Returns true if the window may be moved, or false plus a short reason.
function M.canTouch(win, cfg)
  if not win then return false, "no window" end

  -- isStandard() is false for dialogs, sheets, popups and floating panels
  local ok, standard = pcall(function() return win:isStandard() end)
  if not ok or not standard then return false, "not a normal window" end

  if win:isFullScreen() then return false, "native full screen" end
  if win:isMinimized() then return false, "minimized" end

  local app = win:application()
  if not app then return false, "no app" end
  if app:isHidden() then return false, "app hidden" end

  local bundle = app:bundleID()
  if bundle and SYSTEM_APPS[bundle] then return false, "system window" end

  local name = (app:name() or ""):lower()
  for _, ignored in ipairs((cfg and cfg.ignoreApps) or {}) do
    if name == tostring(ignored):lower() then return false, "on ignore list" end
  end

  return true
end

return M
