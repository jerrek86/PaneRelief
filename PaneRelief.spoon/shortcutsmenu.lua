-- shortcutsmenu.lua
-- ▦ → Keyboard shortcuts: change any shortcut by pressing the keys you
-- want, and add your own (send a window to a zone, or open an app in a zone).

local M = {}
local ctx
local chooser

function M.init(main) ctx = main end

local function lower(s) return tostring(s or ""):lower() end

local function keysText(keys)
  local p = ctx.hotkeys.pretty(keys)
  return p ~= "" and p or "none"
end

---------------------------------------------------------------------------
-- Saving a new key combination
---------------------------------------------------------------------------
local function setKeys(ref, keys)
  if ref.kind == "mode" then ref.mode.hotkey = keys
  elseif ref.kind == "setting" then ctx.cfg.settings.hotkeys[ref.id] = keys
  elseif ref.kind == "custom" then ref.shortcut.keys = keys end
end

local function sameRef(a, b)
  return a.kind == b.kind and a.mode == b.mode and a.id == b.id and a.shortcut == b.shortcut
end

local function saveAndRebind()
  ctx.config.save(ctx.cfg, ctx.log)
  ctx:bindHotkeys()
  ctx.menu.update()
end

-- Other Pane Relief shortcuts that already use `keys`. Two shortcuts limited
-- to different apps ("onlyWhen") can share keys, so those don't count.
local function clashes(keys, ref, onlyWhen)
  local id, out = ctx.hotkeys.id(keys), {}
  for _, item in ipairs(ctx.shortcuts.allItems()) do
    if not sameRef(item.ref, ref) and ctx.hotkeys.id(item.keys) == id then
      local bothLimited = onlyWhen and item.onlyWhen and lower(onlyWhen) ~= lower(item.onlyWhen)
      if not bothLimited then out[#out + 1] = item end
    end
  end
  return out
end

-- Check new keys against Pane Relief's other shortcuts and macOS's own.
-- Returns true if they should be used.
local function okToUse(keys, ref, onlyWhen)
  local pretty = ctx.hotkeys.pretty(keys)
  local others = clashes(keys, ref, onlyWhen)
  if #others > 0 then
    local names = {}
    for _, o in ipairs(others) do names[#names + 1] = "“" .. o.label .. "”" end
    local answer = hs.dialog.blockAlert(pretty .. " is already in use",
      "Pane Relief uses it for " .. table.concat(names, " and ") .. ".\n\n"
      .. "Use it here instead? The other shortcut will be switched off.",
      "Use it here", "Cancel")
    if answer ~= "Use it here" then return false end
  end
  local parsed = ctx.hotkeys.parse(keys)
  local ok, sys = pcall(hs.hotkey.systemAssigned, parsed.mods, parsed.key)
  if ok and type(sys) == "table" and sys.enabled then
    local answer = hs.dialog.blockAlert(pretty .. " is a macOS shortcut",
      "macOS already uses it (System Settings → Keyboard → Keyboard Shortcuts). "
      .. "If Pane Relief uses it too, one of them may stop working.",
      "Use it anyway", "Cancel")
    if answer ~= "Use it anyway" then return false end
  end
  -- Only now that every question is answered, switch the others off.
  for _, o in ipairs(others) do setKeys(o.ref, "") end
  return true
end

-- Record new keys for an existing shortcut.
local function change(item)
  ctx.recorder.record("Shortcut for “" .. item.label .. "”", item.keys, function(keys)
    if keys == nil then return end
    if keys == "" then
      setKeys(item.ref, "")
      saveAndRebind()
      hs.alert.show(item.label .. ": no shortcut", 1.5)
      return
    end
    if not okToUse(keys, item.ref, item.onlyWhen) then return end
    setKeys(item.ref, keys)
    saveAndRebind()
    hs.alert.show(item.label .. ":  " .. ctx.hotkeys.pretty(keys), 1.5)
  end)
end

local function removeCustom(sc)
  for i, s in ipairs(ctx.cfg.shortcuts) do
    if s == sc then table.remove(ctx.cfg.shortcuts, i); break end
  end
  saveAndRebind()
  hs.alert.show("Shortcut removed", 1.2)
end

---------------------------------------------------------------------------
-- Adding a shortcut: a few quick questions, then press the keys
---------------------------------------------------------------------------

-- Show a searchable list. `typed` lets you type an answer that isn't listed.
local function choose(placeholder, choices, callback, typed)
  if chooser then chooser:delete() end
  chooser = hs.chooser.new(function(choice)
    -- give the list a moment to close before the next step
    ctx.timers.after(0.15, function() callback(choice) end)
  end)
  if typed then
    chooser:queryChangedCallback(function(query)
      local list, q = {}, lower(query)
      for _, c in ipairs(choices) do
        if q == "" or lower(c.text):find(q, 1, true) then list[#list + 1] = c end
      end
      if query ~= "" then list[#list + 1] = typed(query) end
      chooser:choices(list)
    end)
  end
  chooser:placeholderText(placeholder)
  chooser:choices(choices)
  chooser:show()
end

local function runningApps(textFor, subText)
  local apps, seen = {}, {}
  for _, app in ipairs(hs.application.runningApplications()) do
    local name = app:name()
    if app:kind() == 1 and name and name ~= "" and not seen[name]
       and app:bundleID() ~= "org.hammerspoon.Hammerspoon" then
      seen[name] = true
      apps[#apps + 1] = { text = textFor(name), subText = subText, app = name, bundleID = app:bundleID(),
        image = app:bundleID() and hs.image.imageFromAppBundle(app:bundleID()) or nil }
    end
  end
  table.sort(apps, function(a, b) return a.app:lower() < b.app:lower() end)
  return apps
end

-- The mode whose zones are listed (Auto Snap Off lists the previous mode's).
local function listingMode()
  local m = ctx.modes.current()
  if m.id ~= "off" then return m end
  return ctx.modes.get(ctx.cfg.lastMode) or ctx.modes.list()[1]
end

local function zoneChoices(action)
  local mode = listingMode()
  local where = action == "app" and "on the screen under the mouse" or "on whichever screen the window is on"
  local screens = hs.screen.allScreens()
  local most = 0
  for _, s in ipairs(screens) do
    local d = ctx.modes.layout(mode, s:getUUID())
    if d then most = math.max(most, #d.zones) end
  end
  local list = {}
  for n = 1, most do list[#list + 1] = { text = "Zone " .. n, subText = where, zone = n } end
  list[#list + 1] = { text = "Full screen", subText = where, zone = "full" }
  if #screens > 1 then  -- or a particular screen
    for _, s in ipairs(screens) do
      local uuid, label = s:getUUID(), ctx.displays.labelFor(s)
      local d = ctx.modes.layout(mode, uuid)
      for i, z in ipairs((d and d.zones) or {}) do
        list[#list + 1] = { text = "Zone " .. i .. "  ·  " .. label, subText = "always this screen · "
          .. ctx.menu.describeZone(z), zone = i, display = uuid }
      end
      list[#list + 1] = { text = "Full screen  ·  " .. label, subText = "always this screen",
                          zone = "full", display = uuid }
    end
  end
  return list, mode
end

local function finishAdding(sc)
  local label = ctx.shortcuts.describe(sc)
  ctx.recorder.record("Shortcut for “" .. label .. "”", nil, function(keys)
    if not keys or keys == "" then return end
    if not okToUse(keys, { kind = "custom", shortcut = sc }, sc.onlyWhen) then return end
    sc.keys = keys
    table.insert(ctx.cfg.shortcuts, sc)
    saveAndRebind()
    hs.alert.show(ctx.hotkeys.pretty(keys) .. "  →  " .. label, 2)
  end)
end

local function askOnlyWhen(sc)
  local list = runningApps(function(name) return "Only when " .. name .. " is in front" end,
    "In other apps the keys work as normal")
  table.insert(list, 1, { text = "In every app", subText = "Works whatever app you're using", any = true })
  choose("Where should this shortcut work?", list, function(choice)
    if not choice then return end
    if not choice.any then sc.onlyWhen = choice.app end
    finishAdding(sc)
  end, function(query)
    return { text = "Only when “" .. query .. "” is in front", subText = "For an app that isn't open right now", app = query }
  end)
end

local function askZone(sc)
  local list, mode = zoneChoices(sc.action)
  local what = sc.action == "app" and sc.app or "the window"
  choose("Which zone should " .. what .. " go in? (zones of " .. mode.name .. " mode)", list, function(choice)
    if not choice then return end
    sc.zone, sc.display = choice.zone, choice.display
    askOnlyWhen(sc)
  end)
end

function M.add()
  choose("What should the new shortcut do?", {
    { text = "Move the window I'm using into a zone", subText = "Like Shift-drag, from the keyboard", action = "window" },
    { text = "Open an app and put it in a zone", subText = "Opens it if needed, or switches to it", action = "app" },
  }, function(choice)
    if not choice then return end
    local sc = { action = choice.action }
    if choice.action == "window" then askZone(sc); return end
    choose("Which app?", runningApps(function(name) return name end, "Open now"), function(app)
      if not app then return end
      sc.app, sc.bundleID = app.app, app.bundleID or ctx.shortcuts.bundleFor(app.app)
      askZone(sc)
    end, function(query)
      return { text = "Use “" .. query .. "”", subText = "For an app that isn't open right now", app = query }
    end)
  end)
end

---------------------------------------------------------------------------
-- The submenu
---------------------------------------------------------------------------
function M.submenu()
  local items = { { title = "Click a shortcut to change it", disabled = true } }
  local custom = {}
  for _, item in ipairs(ctx.shortcuts.allItems()) do
    if item.ref.kind == "custom" then
      custom[#custom + 1] = item
    else
      items[#items + 1] = { title = item.label .. "   " .. keysText(item.keys), fn = function() change(item) end }
    end
  end
  items[#items + 1] = { title = "-" }
  items[#items + 1] = { title = "Your shortcuts", disabled = true }
  for _, item in ipairs(custom) do
    local sc = item.ref.shortcut
    items[#items + 1] = {
      title = item.label .. "   " .. keysText(item.keys) .. (item.problem and "   ⚠︎" or ""),
      menu = {
        { title = item.problem and ("Problem: " .. item.problem) or ("Keys: " .. keysText(item.keys)), disabled = true },
        { title = "Change keys…", fn = function() change(item) end },
        { title = "Remove", fn = function() removeCustom(sc) end },
      },
    }
  end
  if #custom == 0 then items[#items + 1] = { title = "None yet", disabled = true } end
  items[#items + 1] = { title = "Add a shortcut…", fn = function() M.add() end }
  return items
end

return M
