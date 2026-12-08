# Omagami

![Omagami](preview.png)

> **TL;DR** — A per-monitor status bar plugin for Omarchy, plus an optional desktop app to control your bar, themes, spaces, window snapping, displays, and frosted glass. Everything follows your active Omarchy theme and language live.

Omagami is a customizable per-monitor status bar (`luke.omagami`) and a native Qt Quick desktop app for Hyprland on **Omarchy 4.5+**. It picks up your theme's blur, rounding and language as you change them.

## Shell Plugin

- **Status bar** — Top, bottom, left or right edge. Solid, glassy or transparent background. Pill or default style. Quick workspace pills.
- **Bar widget** — Click the prism to open the Omagami app, or right-click it to change the bar's edge or style. Left-click a space pill to switch to it, or middle-click for Displays.

## Omagami App

The desktop app (`omagami`) has a launcher entry with an origami prism icon. Its pages share one navigation sidebar:

- **Themes & Bar** (`F6`) — Installed and community themes (Discover · omarchytheme.com), wallpapers, per-display bar settings, and per-app frosted glass.
- **Wallpapers · wallhaven.cc** (`Ctrl+4` in Themes) — Search wallhaven.cc by every sorting it offers (Top with its time range, Hot, Latest, Views, Favorites, Random, Relevance; ascending or descending), filtered by category, minimum resolution, aspect ratio and color. Downloads go to `~/.config/omarchy/backgrounds/<theme>/`, so Omarchy's wallpaper cycling includes them, and the Downloaded view sets, opens or deletes them, sorted by date, resolution, file size or name. Safe-for-work results only.
- **Spaces** (`F3`) — Switch each space between Tiling, Scrolling and Floating.
- **Snap layouts** (`F4`) — Snap floating windows into layouts or a dynamic Tile frame.
- **Displays** (`F5`) — Drag and drop your monitors into place. A change rolls back after 12 seconds unless you confirm it.
- **Settings** (`F2`) — Appearance (window corner radius and border width) and Advanced options.
- **`Super+Tab` HUD** — A minimal frosted-glass window switcher across spaces and monitors.
- **`Super+Backspace`** — Turns frosted glass on or off for the focused window.

Press `F1` in the app for the full help.

## Install

### Shell Plugin (Recommended)

```bash
omarchy plugin add https://github.com/ShaddickDev/Omagami.git --enable
```

### Omagami App (Optional)

Requires CMake ≥ 3.21, C++17, Qt 6 and `LayerShellQt`. No `sudo` needed:

```bash
./bin/test
cmake --install build --prefix ~/.local
```

To get the `Super+Tab` and `Super+Backspace` bindings:

1. Add `dofile(os.getenv("HOME") .. "/.local/share/omagami/hyprland.lua")` to `~/.config/hypr/bindings.lua`.
2. Run `hyprctl reload`.

## Uninstall

**Shell plugin:**

```bash
omarchy plugin disable luke.omagami && omarchy plugin remove luke.omagami
```

**App:**

1. Use **Settings → Advanced → Remove Omagami**.
2. If you added the `hyprland.lua` line to `~/.config/hypr/bindings.lua`, remove it.

## License

[MIT](LICENSE)
