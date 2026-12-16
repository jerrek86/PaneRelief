-- displays.lua
-- Keeps track of your screens.
--
-- Each screen has a permanent ID (UUID) that macOS keeps the same even after
-- you unplug and replug it, so layouts are saved against that ID. The
-- screen's name (e.g. "DELL U4025QW") is saved next to it as a readable label.
--
-- The first time Pane Relief sees a screen it gives it a starter layout in every
-- mode. The same happens for a new mode you add to config.json. If you turn a
-- screen's zones off in a mode, its layout is kept but marked "off", and
-- Pane Relief leaves that screen's windows alone in that mode.
-- Unplugged screens keep their layouts for when they come back.

local M = {}
local ctx
local watcher
local settleTimer   -- waits for screens to settle after a change

function M.init(main) ctx = main end

-- A readable name for a screen. If two connected screens have the same name
-- (e.g. two identical monitors), add "left"/"right"/"#2" so you can tell
-- them apart.
function M.labelFor(screen)
  local name = screen:name()
  if not name or name == "" then name = "Display" end
  local twins = {}
  for _, s in ipairs(hs.screen.allScreens()) do
    if (s:name() or "") == screen:name() then twins[#twins + 1] = s end
  end
  if #twins < 2 then return name end
  table.sort(twins, function(a, b) return a:fullFrame().x < b:fullFrame().x end)
  for i, s in ipairs(twins) do
    if s:getUUID() == screen:getUUID() then
      if #twins == 2 then return name .. (i == 1 and " (left)" or " (right)") end
      return name .. " #" .. i
    end
  end
  return name
end

-- The connected screen with this ID, or nil if it's unplugged.
function M.screenFor(uuid)
  for _, s in ipairs(hs.screen.allScreens()) do
    if s:getUUID() == uuid then return s end
  end
  return nil
end

-- Give any never-seen screen its starter layouts, and refresh name labels.
-- Returns true if the config changed.
function M.registerScreens()
  local cfg = ctx.cfg
  local changed = false

  -- Tidy up: forget unplugged placeholder screens that never had a name.
  for uuid, label in pairs(cfg.knownDisplays) do
    if (label == "" or label == nil) and not M.screenFor(uuid) then
      for _, mode in ipairs(cfg.modes) do
        if mode.displays then mode.displays[uuid] = nil end
      end
      cfg.knownDisplays[uuid] = nil
      changed = true
    end
  end

  for _, screen in ipairs(hs.screen.allScreens()) do
    local uuid, name = screen:getUUID(), M.labelFor(screen)
    -- macOS briefly creates nameless placeholder screens (e.g. while
    -- monitors reconnect after sleep). Don't save those.
    if (screen:name() or "") == "" or not uuid then goto continue end
    local shape = ctx.geometry.shape(screen)
    for _, mode in ipairs(cfg.modes) do
      if mode.id ~= "off" and not mode.displays[uuid] then
        mode.displays[uuid] = { label = name, zones = ctx.presets.starterFor(mode.id, shape) }
        ctx.log.i("Added a starter layout for " .. name .. " (" .. uuid .. ") in " .. mode.name)
        changed = true
      end
    end
    if cfg.knownDisplays[uuid] ~= name then
      cfg.knownDisplays[uuid] = name
      changed = true
    end
    for _, mode in ipairs(cfg.modes) do  -- keep labels readable
      local d = mode.displays and mode.displays[uuid]
      if d and d.label ~= name then d.label = name; changed = true end
    end
    ::continue::
  end
  if changed then ctx.config.save(cfg, ctx.log) end
  return changed
end

---------------------------------------------------------------------------
-- Changing a screen's layout (used by the Screens menu)
---------------------------------------------------------------------------
local function save() ctx.config.save(ctx.cfg, ctx.log) end

-- How many zones a screen has in a mode (nil = none, or switched off).
function M.zoneCount(mode, uuid)
  local d = ctx.modes.layout(mode, uuid)
  return d and #d.zones or nil
end

-- Give a screen the starter layout for this mode.
function M.resetLayout(mode, uuid)
  local screen = M.screenFor(uuid)
  local shape = screen and ctx.geometry.shape(screen) or "standard"
  mode.displays[uuid] = { label = ctx.cfg.knownDisplays[uuid] or "Display",
                          zones = ctx.presets.starterFor(mode.id, shape) }
  save()
end

-- Copy one screen's zones onto another screen (same mode). Zones are
-- percentages, so they fit any screen size.
function M.copyLayout(mode, fromUuid, toUuid)
  local src = mode.displays[fromUuid]
  if not src then return end
  mode.displays[toUuid] = { label = ctx.cfg.knownDisplays[toUuid] or "Display",
                            zones = ctx.config.deepCopy(src.zones) }
  save()
end

-- Switch a screen's zones off (or back on) in this mode. The layout is kept.
function M.setOff(mode, uuid, off)
  local d = mode.displays[uuid]
  if not d then return end
  d.off = off or nil
  save()
end

-- Are there zones waiting to be switched back on?
function M.canTurnOn(mode, uuid)
  local d = mode.displays[uuid]
  return d ~= nil and d.off == true and #(d.zones or {}) > 0
end

-- Forget an unplugged screen completely (all modes). If it's plugged in
-- again later it's treated as new and gets starter layouts.
function M.forget(uuid)
  for _, mode in ipairs(ctx.cfg.modes) do
    if mode.displays then mode.displays[uuid] = nil end
    if mode.rules then
      for i = #mode.rules, 1, -1 do
        if mode.rules[i].display == uuid then table.remove(mode.rules, i) end
      end
    end
  end
  ctx.cfg.knownDisplays[uuid] = nil
  save()
end

-- Rules pointing at zones that no longer exist on a screen (after a reset
-- or copy). Returns a list of { mode, rule }.
function M.brokenRules(uuid)
  local out = {}
  for _, mode in ipairs(ctx.cfg.modes) do
    for _, rule in ipairs(mode.rules or {}) do
      if rule.display == uuid and tostring(rule.zone) ~= "full" then
        local count = M.zoneCount(mode, uuid) or 0
        if (tonumber(rule.zone) or 0) > count then out[#out + 1] = { mode = mode, rule = rule } end
      end
    end
  end
  return out
end

-- Watch for screens being plugged in, unplugged or rearranged.
-- (Future: this is where automatic mode switching per screen setup will go.)
function M.start(onChange)
  if watcher then watcher:stop() end
  watcher = hs.screen.watcher.new(function()
    -- Screens often flicker on and off while reconnecting, so wait until
    -- things have been quiet for 2 seconds before acting.
    if settleTimer then settleTimer:stop() end
    settleTimer = hs.timer.doAfter(2, function()
      settleTimer = nil
      M.registerScreens()
      if onChange then onChange() end
    end)
  end)
  watcher:start()
end

function M.stop()
  if watcher then watcher:stop() end
  if settleTimer then settleTimer:stop() end
  watcher, settleTimer = nil, nil
end

return M
