--[[

  The init file is
~/.hammerspoon/init.lua

  Install
$ brew install hammerspoon --cask
$ md ~/.hammerspoon-macbook2
$ ln -s ~/.hammerspoon-macbook2 .hammerspoon
$ giho add ~/.hammerspoon-macbook2/init.lua

  Then in Launchpad click on the yellow Hammersmith icon to get to the console window
2025-11-02 10:12:15: Welcome to the Hammerspoon Console!
2025-11-02 10:12:16: -- Loading extension: fnutils
2025-11-02 10:12:16: -- Can't find ~/.hammerspoon/init.lua; create it and reload your config.

  In the grey edit box at the bottom type
hs.reload() (RETURN)
  and the ini.lua file should be reloaded.

  Lua language refresher:
https://learnxinyminutes.com/lua/

--]]

---------------------------------------------------------------
-- Startup toast + reload hotkey (Cmd–Alt–Ctrl–H)
-- Optional but goot to know the config actually got re/loaded
---------------------------------------------------------------
hs.alert.show("Hammerspoon config ~/.hammerspoon/init.lua loaded", 2.0)

--Now ⌘⌥⌃H will reload. NB alt==option ⌥ key. NB using R instead of H doesn't work, there is some conflict with existing ⌘⌥⌃R
hs.hotkey.bind({"cmd","alt","ctrl"}, "H", function()
  hs.alert.closeAll()
  hs.alert.show("Reloading Hammerspoon…")
  hs.timer.doAfter(0.25, hs.reload)
end)

--Cmd-1..9 = focus the Nth window of the *frontmost* app, but only for Chrome. Everywhere else, pass the keys through.

--Check that Cmd-9 is captured by Hammerspoon or not
--[[
hs.hotkey.bind({"cmd"}, "9", function()
  hs.alert.show("Cmd-9 captured by Hammerspoon")
  local handled = focusNthWindow(9)
  if not handled then
    hs.eventtap.keyStroke({"cmd"}, "9", 0)
  end
end)
--]]

----------------------------------------------------------------
-- Chrome:
--   Cmd-1..9 → focus Nth window (9 = last)
--   Cmd-0    → chooser of all Chrome windows (arrow keys + Return)
-- Hotkeys are active ONLY while Chrome is frontmost.
----------------------------------------------------------------

---------------------------------------------------------------
-- Helpers: title cleanup
---------------------------------------------------------------

-- Remove any leading "[n] " you might add during renumbering
-- Keep as no-op unless you use renumbering prefixes like "[n] "
local function stripIndexPrefix(s)
  -- Do not actually strip in your current setup
  return (s or "")
  -- If you decide to strip, use:
  -- return (s or ""):gsub("^%s*%[%d+%]%s*", "")
end

-- Trim verbose "Google Chrome" branding from window titles.
-- Remove trailing "Google Chrome" branding from titles to save space.
local function stripChromeBranding(s)
  s = (s or "")
  -- Replace any separator + Google Chrome + separator with a single "Chrome"
  -- Handles -, – (en dash), — (em dash), and a few other separators.
  s = s:gsub("%s*[%-%–—|:·•]+%s*Google Chrome%s*[%-%–—|:·•]+%s*", " ")
  -- Handle trailing "- Google Chrome" or "— Google Chrome" at end
  s = s:gsub("%s*[%-%–—|:·•]+%s*Google Chrome%s*$", " ")
  -- Handle leading "Google Chrome -" or "Google Chrome —" at start
  s = s:gsub("^%s*Google Chrome%s*[%-%–—|:·•]+%s*", "")
  -- Bare branding anywhere
  s = s:gsub("Google Chrome", "")
  -- Collapse duplicate whitespace and trim
  s = s:gsub("%s%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

-- Prefer the “Name Window” (AXTitle) set via Chrome's right-click → Name Window; fall back to normal title
local function chromeWindowDisplayName(win)
  if not win then return nil end
  local okAX, ax = pcall(hs.axuielement.windowElement, win)
  if okAX and ax then
    local okT, axTitle = pcall(ax.attributeValue, ax, "AXTitle")
    if okT and axTitle and #axTitle > 0 then
      return stripChromeBranding(stripIndexPrefix(axTitle))
    end
  end
  -- Fallback to standard window title
  local t = win:title()
  if t and #t > 0 then return stripChromeBranding(stripIndexPrefix(t)) end
  return "Chrome window"
end

---------------------------------------------------------------
-- Persistent custom order for Chrome windows (by display name)
---------------------------------------------------------------
local ORDER_KEY = "chrome.customOrder.v1"

local function loadCustomOrder()
  return hs.settings.get(ORDER_KEY) or {}
end

local function saveCustomOrder(orderTitles)
  hs.settings.set(ORDER_KEY, orderTitles or {})
  hs.alert.show("Saved Chrome window order (" .. tostring(#(orderTitles or {})) .. ")", 1)
end

local function orderRanks()
  local ranks = {}
  for i, title in ipairs(loadCustomOrder()) do
    ranks[title] = i
  end
  return ranks
end

-- Apply saved order (by display name). Unknown titles fall back after known ones.
local function applyCustomOrder(wins)
  local ranks = orderRanks()
  if next(ranks) == nil then return wins end -- no saved order, keep default

  local createdIndex = {}
  for i, w in ipairs(wins) do createdIndex[w:id() or i] = i end

  table.sort(wins, function(a, b)
    local ta, tb = chromeWindowDisplayName(a), chromeWindowDisplayName(b)
    local ra, rb = ranks[ta] or math.huge, ranks[tb] or math.huge
    if ra ~= rb then return ra < rb end
    local ia = createdIndex[a:id() or 0] or math.huge
    local ib = createdIndex[b:id() or 0] or math.huge
    return ia < ib
  end)
  return wins
end

---------------------------------------------------------------
-- Get Chrome windows (current Space, visible, standard), ordered
---------------------------------------------------------------
local function getChromeWindows()
  local app = hs.application.get("Google Chrome")
  if not app then return {}, nil end

  -- Collect only standard, visible windows on current Space
  local wf = hs.window.filter.new(false)
  wf:setAppFilter("Google Chrome", {
    allowRoles   = "AXStandardWindow",
    currentSpace = true,
    visible      = true,
  })

  -- Choose order: created (stable). Change to sortByFocusedLast for MRU.
  local wins = wf:getWindows(hs.window.filter.sortByCreated) -- base order
  wins = applyCustomOrder(wins)
  return wins, app
end

---------------------------------------------------------------
-- Cmd–1…9 → focus Nth Chrome window (9 = last)
---------------------------------------------------------------
local function focusChromeWindow(n)
  local wins, app = getChromeWindows()
  local count = #wins
  if count == 0 or not app then return end

  -- Make 9 = last; clamp if n > count
  if n == 9 then n = count end
  if n > count then n = count end

  -- The chosen window name
  local chosen = wins[n]
  if not chosen then return end

  local name = chromeWindowDisplayName(chosen)
  -- Ensure Chrome is active, then focus
  app:activate(true)
  chosen:focus()

  -- Brief toast with the window's name (adjust size/duration to taste)
  hs.alert.show(name or "Chrome window", { textSize = 16 }, 1.0)
end

---------------------------------------------------------------
-- Cmd–0 → chooser with live reordering & save/reset
--  ↑/↓     arrow keys select
--  ⌥↑/⌥↓   option (Alt) arrow keys move the selection change the ordering
--  ⌘S      save order (persists)
--  ⌘R      reset to default (created-time) order
--  Return   focus (no save)
--  ⌘Return  save + focus
--  If no arrow key is pressed within 3s → chooser auto-hides
---------------------------------------------------------------
local chromeWindowChooser    = nil
local chromeChooserArrowTap  = nil
local chromeChooserKeyTap    = nil
local chromeChooserMouseTap  = nil
local chromeChooserIdleTimer = nil
local chromeChooserToastBg   = nil
local chromeChooserToastText = nil
local chromeChooserToastTimer = nil

local function stopChooserIdleTimer()
  if chromeChooserIdleTimer then chromeChooserIdleTimer:stop(); chromeChooserIdleTimer = nil end
end

local function clearChooserToast()
  if chromeChooserToastTimer then chromeChooserToastTimer:stop(); chromeChooserToastTimer = nil end
  if chromeChooserToastText then chromeChooserToastText:delete(); chromeChooserToastText = nil end
  if chromeChooserToastBg then chromeChooserToastBg:delete(); chromeChooserToastBg = nil end
end

local function getChooserWindowFrame()
  if chromeWindowChooser and chromeWindowChooser.isVisible and chromeWindowChooser:isVisible() then
    local ok, win = pcall(function() return chromeWindowChooser:hswindow() end)
    if ok and win then
      local okf, frame = pcall(function() return win:frame() end)
      if okf and frame then return frame end
    end
  end

  -- Fallback: find a visible Hammerspoon window that's not the console
  local console = hs.console and hs.console.hswindow and hs.console.hswindow()
  for _, w in ipairs(hs.window.allWindows() or {}) do
    local app = w:application()
    if app and app:name() == "Hammerspoon" and w:isVisible() then
      if not console or w:id() ~= console:id() then
        return w:frame()
      end
    end
  end
  return nil
end

local function showChooserToast(message)
  clearChooserToast()

  local frame = getChooserWindowFrame()
  if not frame then return end

  local padding = 6
  local textSize = 12
  local height = 18
  local screenFrame = hs.screen.mainScreen():frame()
  if chromeWindowChooser and chromeWindowChooser.isVisible and chromeWindowChooser:isVisible() then
    local ok, win = pcall(function() return chromeWindowChooser:hswindow() end)
    if ok and win and win:screen() then screenFrame = win:screen():frame() end
  end

  local aboveY = frame.y + padding
  local y = aboveY
  if y + height > (screenFrame.y + screenFrame.h) then
    y = frame.y - height - padding
  end

  local toastFrame = {
    x = frame.x,
    y = y,
    w = frame.w,
    h = height,
  }

  chromeChooserToastBg = hs.drawing.rectangle(toastFrame)
  chromeChooserToastBg:setRoundedRectRadii(4, 4)
  chromeChooserToastBg:setFillColor({white = 0, alpha = 0.55})
  chromeChooserToastBg:setStroke(false)
  chromeChooserToastBg:setLevel(hs.drawing.windowLevels.overlay)

  chromeChooserToastText = hs.drawing.text(toastFrame, message or "")
  chromeChooserToastText:setTextSize(textSize)
  chromeChooserToastText:setTextColor({white = 1, alpha = 1})
  chromeChooserToastText:setTextFont(".AppleSystemUIFont")
  chromeChooserToastText:setLevel(hs.drawing.windowLevels.overlay)

  chromeChooserToastBg:show()
  chromeChooserToastText:show()

  chromeChooserToastTimer = hs.timer.doAfter(2.0, clearChooserToast)
end

local function stopChooserTaps()
  if chromeChooserArrowTap then chromeChooserArrowTap:stop(); chromeChooserArrowTap = nil end
  if chromeChooserKeyTap   then chromeChooserKeyTap:stop();   chromeChooserKeyTap   = nil end
  if chromeChooserMouseTap then chromeChooserMouseTap:stop(); chromeChooserMouseTap = nil end
  stopChooserIdleTimer()
  clearChooserToast()
end

local function resetChooserIdleTimer()
  stopChooserIdleTimer()
  chromeChooserIdleTimer = hs.timer.doAfter(3.0, function()
    if chromeWindowChooser then chromeWindowChooser:hide() end
    stopChooserTaps()
  end)
end

local function extractTitlesFromChoices(choices)
  local titles = {}
  for _, c in ipairs(choices or {}) do table.insert(titles, c.text) end
  return titles
end

local function showChromeWindowChooser()
  local wins, app = getChromeWindows()
  if #wins == 0 or not app then return end

  local choices = {}
  for i, w in ipairs(wins) do
    choices[i] = {
      text    = chromeWindowDisplayName(w), -- stable key for ordering
      subText = string.format("Window #%d", i),
      win     = w,
    }
  end

  local function refreshChooserSelection(row)
    chromeWindowChooser:choices(choices)
    if row then pcall(function() chromeWindowChooser:selectedRow(row) end) end
  end

  if not chromeWindowChooser then
    chromeWindowChooser = hs.chooser.new(function(choice)
      stopChooserTaps()
      if not choice or not choice.win then return end
      app:activate(true)
      choice.win:focus()
    end)
    chromeWindowChooser:width(30)
    chromeWindowChooser:rows(math.min(#choices, 9))
    -- Hide the toast as soon as the user starts typing
    chromeWindowChooser:queryChangedCallback(function(_)
      clearChooserToast()
    end)
  end

  chromeWindowChooser:choices(choices)

  -- Preselect currently focused Chrome window if present
  local focused = hs.window.focusedWindow()
  local selectedRow = 1
  local focusedName = nil
  if focused and focused:application() and focused:application():name() == "Google Chrome" then
    focusedName = chromeWindowDisplayName(focused)
    local fid = focused:id()
    for idx, c in ipairs(choices) do
      if c.win:id() == fid then selectedRow = idx; break end
    end
  end

  chromeWindowChooser:show()
  chromeWindowChooser:query("")
  pcall(function() chromeWindowChooser:selectedRow(selectedRow) end)

  local nameForToast = focusedName or (choices[1] and choices[1].text) or "Chrome window"
  local toastMessage = "Cmd-0: " .. nameForToast .. "  •  ↑/↓ select • ⌥↑/⌥↓ move • ⌘S save • ⌘R reset • ⌘⏎ save+focus • ⏎ focus (no save)"
  hs.timer.doAfter(0.05, function() showChooserToast(toastMessage) end)
  resetChooserIdleTimer()

  -- Event taps for reordering + save/reset
  stopChooserTaps()

  chromeChooserArrowTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(ev)
    local flags = ev:getFlags()
    local code  = ev:getKeyCode()
    local row   = chromeWindowChooser:selectedRow() or 1

    resetChooserIdleTimer()
    -- Option + Up/Down to move
    if flags.alt and (code == 126 or code == 125) then -- 126=Up, 125=Down
      if code == 126 and row > 1 then
        choices[row], choices[row-1] = choices[row-1], choices[row]
        row = row - 1
        refreshChooserSelection(row)
      elseif code == 125 and row < #choices then
        choices[row], choices[row+1] = choices[row+1], choices[row]
        row = row + 1
        refreshChooserSelection(row)
      end
      return true -- swallow the key
    end
    return false
  end)

  chromeChooserKeyTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(ev)
    local flags = ev:getFlags()
    local code  = ev:getKeyCode()

    resetChooserIdleTimer()
    -- Cmd+S = save current order
    if flags.cmd and not (flags.alt or flags.ctrl or flags.shift) and code == hs.keycodes.map.s then
      saveCustomOrder(extractTitlesFromChoices(choices))
      return true
    end

    -- Cmd+R = reset/clear custom order
    if flags.cmd and not (flags.alt or flags.ctrl or flags.shift) and code == hs.keycodes.map.r then
      saveCustomOrder({})
      hs.alert.show("Reset Chrome window order", 1)

      -- Rebuild choices in default created order
      local wf = hs.window.filter.new(false)
      wf:setAppFilter("Google Chrome", {allowRoles="AXStandardWindow", currentSpace=true, visible=true})
      local wins2 = wf:getWindows(hs.window.filter.sortByCreated)

      choices = {}
      for i, w in ipairs(wins2) do
        choices[i] = { text = chromeWindowDisplayName(w), subText = string.format("Window #%d", i), win = w }
      end
      refreshChooserSelection(1)
      return true
    end

    -- Cmd+Return = save + focus
    if flags.cmd and code == hs.keycodes.map["return"] then
      saveCustomOrder(extractTitlesFromChoices(choices))
      local sel = chromeWindowChooser:selectedRow() and choices[chromeWindowChooser:selectedRow()]
      if sel and sel.win then
        chromeWindowChooser:hide(); stopChooserTaps()
        app:activate(true); sel.win:focus()
      end
      return true
    end

    return false
  end)

  chromeChooserArrowTap:start()
  chromeChooserKeyTap:start()

  -- Reset idle timer on mouse movement while chooser is visible
  chromeChooserMouseTap = hs.eventtap.new({
    hs.eventtap.event.types.mouseMoved,
    hs.eventtap.event.types.leftMouseDragged,
    hs.eventtap.event.types.rightMouseDragged,
  }, function(_)
    resetChooserIdleTimer()
    return false
  end)
  chromeChooserMouseTap:start()
end

---------------------------------------------------------------
-- Chrome-only hotkeys (enabled only when Chrome is frontmost)
---------------------------------------------------------------
local chromeHotkeys = {}
for i = 1, 9 do
  chromeHotkeys[i] = hs.hotkey.new({"cmd"}, tostring(i), function() focusChromeWindow(i) end)
end

-- Cmd-0 shows chooser
local chromeListHotkey = hs.hotkey.new({"cmd"}, "0", showChromeWindowChooser)

-- Enable/disable the above hotkeys when Chrome gains/loses focus
local function setChromeHotkeys(enabled)
  for _, hk in ipairs(chromeHotkeys) do
    if enabled then hk:enable() else hk:disable() end
  end
  if enabled then chromeListHotkey:enable() else chromeListHotkey:disable() end
end

-- App watcher to scope hotkeys to Chrome only
if _G.chromeWatcher then _G.chromeWatcher:stop() end
_G.chromeWatcher = hs.application.watcher.new(function(appName, eventType)
  if appName == "Google Chrome" then
    if eventType == hs.application.watcher.activated then
      setChromeHotkeys(true)
    elseif eventType == hs.application.watcher.deactivated
        or eventType == hs.application.watcher.terminated then
      setChromeHotkeys(false)
    end
  end
end)
_G.chromeWatcher:start()

-- On reload, enable if Chrome is already frontmost
if hs.application.frontmostApplication()
   and hs.application.frontmostApplication():name() == "Google Chrome" then
  setChromeHotkeys(true)
else
  setChromeHotkeys(false)
end
