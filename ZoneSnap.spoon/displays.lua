-- displays.lua
-- Keeps track of your screens.
--
-- Each screen has a permanent ID (UUID) that macOS keeps the same even after
-- you unplug and replug it, so layouts are saved against that ID. The
-- screen's name (e.g. "DELL U4025QW") is saved next to it as a readable label.
--
-- The first time ZoneSnap sees a screen it gives it a starter layout in every
-- mode. After that it never adds one again, so if you delete a screen's
-- layout, ZoneSnap leaves that screen's windows alone in that mode.
-- Unplugged screens keep their layouts for when they come back.

local M = {}
local ctx
local watcher

function M.init(main) ctx = main end

-- Give any never-seen screen its starter layouts, and refresh name labels.
-- Returns true if the config changed.
function M.registerScreens()
  local cfg = ctx.cfg
  local changed = false
  for _, screen in ipairs(hs.screen.allScreens()) do
    local uuid, name = screen:getUUID(), screen:name() or "Display"
    local wide = ctx.geometry.isWide(screen)
    if not cfg.knownDisplays[uuid] then
      for _, mode in ipairs(cfg.modes) do
        if mode.id ~= "off" and not mode.displays[uuid] then
          mode.displays[uuid] = { label = name, zones = ctx.presets.starterFor(mode.id, wide) }
        end
      end
      ctx.log.i("New screen: " .. name .. " (" .. uuid .. ") - added starter layouts")
      changed = true
    end
    if cfg.knownDisplays[uuid] ~= name then
      cfg.knownDisplays[uuid] = name
      changed = true
    end
    for _, mode in ipairs(cfg.modes) do  -- keep labels readable
      local d = mode.displays and mode.displays[uuid]
      if d and d.label ~= name then d.label = name; changed = true end
    end
  end
  if changed then ctx.config.save(cfg, ctx.log) end
  return changed
end

-- Watch for screens being plugged in, unplugged or rearranged.
-- (Future: this is where automatic mode switching per screen setup will go.)
function M.start(onChange)
  if watcher then watcher:stop() end
  watcher = hs.screen.watcher.new(function()
    M.registerScreens()
    if onChange then onChange() end
  end)
  watcher:start()
end

function M.stop()
  if watcher then watcher:stop() end
  watcher = nil
end

return M
