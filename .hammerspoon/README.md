# Hammerspoon: Chrome Window Manager

`~/.hammerspoon/init.lua` — a Hammerspoon configuration that turns Cmd-1…9
and Cmd-0 into a Chrome window manager, scoped exclusively to Chrome.

## What It Does

| Hotkey | Action | Scope |
|--------|--------|-------|
| `Cmd-1`…`Cmd-8` | Focus the Nth Chrome window | Chrome only |
| `Cmd-9` | Focus the **last** Chrome window (not necessarily 9th) | Chrome only |
| `Cmd-0` | Interactive chooser: select, reorder, save layout | Chrome only |
| `Cmd-Alt-Ctrl-H` | Reload the Hammerspoon config | Global |

When Chrome is **not** the frontmost app, Cmd-1…0 pass through to the
active application normally.

### Inside the Chooser (`Cmd-0`)

| Key | Action |
|-----|--------|
| `↑` / `↓` | Select window |
| `⌥↑` / `⌥↓` | Move selected window up/down in the list (reorder) |
| `Return` | Focus the selected window (no save) |
| `⌘Return` | Save current order + focus |
| `⌘S` | Save current order (persists across restarts) |
| `⌘R` | Reset to default (created-time) order |
| _3s idle_ | Chooser auto-hides |

The custom order is persisted via `hs.settings` and survives Hammerspoon
reloads and system reboots.

## Design Decisions

### Hotkeys Scoped to Chrome Only

An `hs.application.watcher` enables the hotkeys when Chrome activates and
disables them when Chrome deactivates. This means Cmd-1…0 work normally in
every other app — no key remapping conflicts.

```lua
_G.chromeWatcher = hs.application.watcher.new(function(appName, eventType)
  if appName == "Google Chrome" then
    if eventType == hs.application.watcher.activated then
      setChromeHotkeys(true)
    elseif eventType == hs.application.watcher.deactivated then
      setChromeHotkeys(false)
    end
  end
end)
```

### Cmd-9 = "Last Window", Not "9th Window"

If you have 4 Chrome windows, Cmd-9 focuses the 4th. If you have 12, it
focuses the 12th. The key always goes to the end of the list regardless of
how many windows are open. Cmd-1…8 clamp similarly — Cmd-4 with 3 windows
hits the 3rd.

```lua
if n == 9 then n = count end
if n > count then n = count end
```

### Window Title Cleanup

Chrome window titles carry verbose branding like `"Page Title - Google Chrome"`
or `"Google Chrome — Page Title"`. The script strips all of it before display:

```lua
s = s:gsub("%s*[%-%–—|:·•]+%s*Google Chrome%s*[%-%–—|:·•]+%s*", " ")
s = s:gsub("Google Chrome", "")
```

The cleanup handles em dashes (`—`), en dashes (`–`), bullets (`·`, `•`),
pipes (`|`), and colons (`:`) in any position.

### "Name Window" (AXTitle) Preferred

Chrome's right-click → "Name Window" sets an accessibility title (`AXTitle`)
that's independent of the page title. The script checks for it first and falls
back to the standard window title:

```lua
local okAX, ax = pcall(hs.axuielement.windowElement, win)
if okAX and ax then
  local okT, axTitle = pcall(ax.attributeValue, ax, "AXTitle")
  if okT and axTitle and #axTitle > 0 then
    return stripChromeBranding(stripIndexPrefix(axTitle))
  end
end
```

This means you can give windows stable names (e.g. "Email", "Docs", "GitHub")
that persist even as you navigate within them.

### Persistent Custom Order

The chooser's order is saved as a list of window display names. On next
reload, windows are sorted to match the saved order. Windows not in the saved
list appear at the end in creation order.

```lua
local ORDER_KEY = "chrome.customOrder.v1"
local function saveCustomOrder(orderTitles)
  hs.settings.set(ORDER_KEY, orderTitles or {})
end
```

This survives Hammerspoon reloads (`Cmd-Alt-Ctrl-H`) and macOS reboots
because `hs.settings` writes to `~/Library/Application Support/Hammerspoon/`.

### Chooser: Toast Instead of Alerts

The chooser shows a toast overlay above/below the Hammerspoon window
explaining the available keys. `hs.alert` is avoided because it would steal
focus from the chooser. The toast is drawn with `hs.drawing` primitives
(rectangle background + text) and auto-hides after 2 seconds.

## Setup (githome + symlink)

```bash
# Install Hammerspoon
brew install hammerspoon --cask

# Create machine-specific directory
mkdir ~/.hammerspoon-macbook2

# Symlink (same pattern as .inputrc, .claude, etc.)
ln -s ~/.hammerspoon-macbook2 ~/.hammerspoon

# Track in githome
githome add ~/.hammerspoon-macbook2/init.lua

# In Launchpad, click the yellow Hammerspoon icon to open the console
# Type hs.reload() and press Return to load the config
```

## Reload During Development

```
Cmd-Alt-Ctrl-H → reloads the config from disk
```

The reload hotkey closes all open Hammerspoon alerts, shows a brief
"Reloading Hammerspoon…" toast, then calls `hs.reload()` after a 250ms delay
(to allow the alert to render first).

## Why Hammerspoon and Not a Simpler Tool?

| Alternative | Why Rejected |
|-------------|-------------|
| macOS Keyboard Shortcuts (System Preferences) | No per-app conditional logic; can't do "if Chrome then do X else pass through" |
| Karabiner-Elements | Complex JSON config for conditional app-scoping; no window listing/chooser API |
| BetterTouchTool | Paid; GUI-based; less scriptable |
| AppleScript / Automator | No hotkey interception; can't distinguish Cmd-1 in Chrome vs elsewhere |
| yabai / aerospace | Window *tiling* managers, not window *switching* managers — different problem |

Hammerspoon gives you: a Lua runtime, macOS accessibility APIs, window
enumeration/filtering, event taps for key interception, and application
watchers — all in one tool.

## File Provenance

This `init.lua` evolved through 9+ iterations (see `init.lua.1` through
`init.lua.9` in the githome-tracked directory). The initial version just
focused windows; the chooser with reordering and persistence was added
incrementally.

The dotfiles repo contains the canonical copy at `.hammerspoon/init.lua`.
The actual live copy lives at `~/.hammerspoon-macbook2/init.lua` (tracked
via githome) with `~/.hammerspoon → .hammerspoon-macbook2` being a symlink
so Hammerspoon finds it at its expected path.
