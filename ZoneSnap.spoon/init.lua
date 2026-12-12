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
obj.version = "0.5.0"
obj.author = "Victor"
obj.license = "MIT - https://opensource.org/licenses/MIT"
obj.homepage = "https://github.com/"  -- filled in once the repo name is final

-- Messages in the Hammerspoon console are tagged "ZoneSnap".
-- Change "info" to "debug" to see why a window was or wasn't snapped.
obj.log = hs.logger.new("ZoneSnap", "info")

-- Load the other files in this folder.
local spoonPath = hs.spoons.scriptPath()
obj.spoonPath = spoonPath
local function load(name) return dofile(spoonPath .. name .. ".lua") end

function obj:init()
  self.timers   = load("timers")
  self.config   = load("config")
  self.geometry = load("geometry")
  self.guard    = load("guard")
  self.overlay  = load("overlay")
  self.windows  = load("windows")
  self.presets  = load("presets")
  self.displays = load("displays")
  self.modes    = load("modes")
  self.hotkeys  = load("hotkeys")
  self.menu     = load("menu")
  self.rules    = load("rules")
  self.snapping = load("snapping")
  self.editor   = load("editor/editor")
  for _, m in ipairs({ self.windows, self.displays, self.modes, self.menu, self.rules, self.editor }) do
    m.init(self)
  end
  return self
end

---------------------------------------------------------------------------
-- Things the modules ask the main object for
---------------------------------------------------------------------------

-- Current settings table (gap, modifier keys, ...)
function obj:settings() return self.cfg.settings end

-- The zones to use on a given screen in the current mode (nil = snapping off).
function obj:zonesFor(screen)
  return self.modes.zonesFor(screen)
end

-- Turn on every keyboard shortcut listed in config.json.
function obj:bindHotkeys()
  local list = {}
  for _, mode in ipairs(self.modes.list()) do
    list[#list + 1] = {
      keys = mode.hotkey, label = mode.name .. " mode",
      fn = function() self.modes.switch(mode.id) end,
    }
  end
  local keys = self:settings().hotkeys or {}
  list[#list + 1] = { keys = keys.arrangeAll, label = "Arrange all",
                      fn = function() self.rules.arrangeAll() end }
  list[#list + 1] = { keys = keys.editor, label = "Zone editor",
                      fn = function() self.editor.open() end }
  self.hotkeys.bindAll(list, self.log)
end

-- Apply the current config to everything (after loading or reloading it).
function obj:applyConfig()
  self.displays.registerScreens()
  self:bindHotkeys()
  self.menu.update()
end

-- Re-read config.json (called automatically when you save the file).
function obj:reloadConfig()
  self.cfg = self.config.load(self.log, self.cfg)
  self:applyConfig()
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
  self.menu.start()
  self:applyConfig()
  self.displays.start()
  self.rules.start()
  self.configWatcher = self.config.watch(function() self:reloadConfig() end)
  self.snapping.start(self)
  self.log.i("Started. Config: " .. self.config.path)
  return self
end

function obj:stop()
  self.editor.close()
  self.snapping.stop()
  self.hotkeys.unbindAll()
  self.menu.stop()
  self.displays.stop()
  self.rules.stop()
  if self.configWatcher then self.configWatcher:stop() end
  self.configWatcher = nil
  return self
end

return obj
