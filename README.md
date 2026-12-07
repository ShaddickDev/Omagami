# Omagami

![Omagami](share/preview.png)

Omagami is a native C++ / Qt Quick desktop switcher, workspace & display manager, theme browser, and Omarchy shell bar plugin for Hyprland on Omarchy. It follows your active Omarchy theme, blur, rounding, and language live.

## Features

- **`Super+Tab` Frosted-Glass HUD** — Ultra-minimal macOS `Cmd+Tab`-style Layer-Shell overlay (`omagami --hud-daemon`) showing all open windows across spaces and monitors in MRU order. Hold `Super`, tap `Tab` / `Shift+Tab` (or `Left` / `Right`), and release `Super` to switch immediately (`Escape` cancels).
- **Unified Spaces & Frames** — Search all open frames and workspaces, switch per-space layout modes (`Tiling`, `Scrolling`, `Floating`), adjust per-space edge snapping & snap gaps, and arrange floating windows with interactive **Snap layouts** (halves, thirds, quarters, wide/narrow splits, auto-arranged companions, and live edge-tiling on drag via `omagami-hyprland.so`).
- **Displays & Omarchy Bar Plugins** — Drag-and-drop multi-monitor arrangement, resolution/refresh/scale/rotation controls with 12-second safe preview & rollback, plus native Omarchy shell plugins (`luke.omagami` customizable per-display bar and `luke.omagami-widget` tray control for the default bar).
- **Themes & Discover** — Browse installed Omarchy themes and wallpapers, control theme intro/loop animations (`Full`, `Boot only`, `Paused`), and browse/install community themes from `omarchytheme.com`.
- **Settings & Kill Switch** — Record or type global shortcuts, tune frosted glass & blur parameters, configure behavior, and cleanly suspend or uninstall Omagami across all workspaces via **Settings → Advanced** (**Kill Omagami** / **Remove Omagami**).

## Shortcuts

| Shortcut | Action |
| --- | --- |
| `Super+Tab` / `Super+Shift+Tab` | Open the MRU glass switcher HUD and step forward / backward (release `Super` to focus) |
| `Up` / `Down` | Move through search results |
| `Enter` | Focus the selected frame or space |
| `F1` | Toggle shortcuts help |
| `F2` | Open Settings (`Shortcuts`, `Appearance`, `Behavior`, `Advanced`) |
| `F3` | Focus the Spaces rail and switch layout modes (`1`/`2`/`3`) |
| `F4` | Choose a snap zone for the selected floating frame |
| `F5` | Open Displays & Bar settings |
| `F6` | Open Themes & Discover |
| `Ctrl+1` / `2` / `3` / `4` | Switch between sub-tabs |
| `Escape` | Return to search, cancel shortcut recording, or close |

## Local Build & Install

```bash
# Build and run the offscreen Qt test suite
bin/test

# Install binary, Hyprland Lua/plugin, sync hook, and shell plugins for the current user
cmake --install build --prefix ~/.local
```

Then:
1. Load `~/.local/share/omagami/hyprland.lua` from `~/.config/hypr/bindings.lua` after Omarchy’s defaults and run `hyprctl reload`.
2. Copy `~/.local/share/omagami/shell-plugin` to `~/.config/omarchy/plugins/luke.omagami` and `~/.local/share/omagami/shell-widget` to `~/.config/omarchy/plugins/luke.omagami-widget`.
3. Optionally install `~/.local/share/omagami/omagami-sync-hook` into `~/.config/omarchy/hooks/theme-set.d/20-omagami-sync` and `~/.config/omarchy/hooks/post-boot.d/20-omagami-sync`.
