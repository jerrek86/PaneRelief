--- === ZoneSnap ===
---
--- A FancyZones-style window manager for macOS.
--- Hold Shift while dragging a window to see zones; drop it in one to snap.
---
--- Setup (in ~/.hammerspoon/init.lua):
---   hs.loadSpoon("ZoneSnap")
---   spoon.ZoneSnap:start()
---
--- Settings, zones and rules live in ~/.hammerspoon/ZoneSnap/config.json

local obj = {}
obj.__index = obj

-- Spoon details (shown by Hammerspoon's Spoon tools)
obj.name = "ZoneSnap"
obj.version = "0.1.0"
obj.author = "Victor"
obj.license = "MIT - https://opensource.org/licenses/MIT"
obj.homepage = "https://github.com/"  -- filled in once the repo name is final

-- Messages in the Hammerspoon console are tagged "ZoneSnap".
-- Change "info" to "debug" to see why a window was or wasn't snapped.
obj.log = hs.logger.new("ZoneSnap", "info")

-- Load the other files in this folder.
local spoonPath = hs.spoons.scriptPath()
local function load(name) return dofile(spoonPath .. name .. ".lua") end

function obj:init()
  self.config   = load("config")
  self.geometry = load("geometry")
  self.guard    = load("guard")
  self.overlay  = load("overlay")
  self.windows  = load("windows")
  self.snapping = load("snapping")
  return self
end

---------------------------------------------------------------------------
-- Things the modules ask the main object for
---------------------------------------------------------------------------

-- Current settings table (gap, modifier keys, ...)
function obj:settings() return self.cfg.settings end

-- The zones to use on a given screen.
-- Stage 1: the same test layout on every screen ("wide" for ultrawides).
-- Later stages replace this with per-mode, per-display layouts.
function obj:zonesFor(screen)
  local layouts = self.cfg.testLayout or {}
  if self.geometry.isWide(screen) then return layouts.wide end
  return layouts.standard
end

-- Re-read config.json (called automatically when you save the file).
function obj:reloadConfig()
  self.cfg = self.config.load(self.log, self.cfg)
  self.log.i("Config reloaded")
  hs.alert.show("ZoneSnap: settings reloaded", 1.2)
end

---------------------------------------------------------------------------
-- Start / stop
---------------------------------------------------------------------------
function obj:start()
  if not hs.accessibilityState() then
    hs.alert.show("ZoneSnap needs Accessibility permission.\n"
      .. "System Settings → Privacy & Security → Accessibility → Hammerspoon", 8)
  end
  self.cfg = self.config.load(self.log)
  self.configWatcher = self.config.watch(function() self:reloadConfig() end)
  self.snapping.start(self)
  self.log.i("Started. Config: " .. self.config.path)
  return self
end

function obj:stop()
  self.snapping.stop()
  if self.configWatcher then self.configWatcher:stop() end
  self.configWatcher = nil
  return self
end

return obj
