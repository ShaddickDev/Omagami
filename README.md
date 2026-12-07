# Omagami

![Omagami](preview.png)

A customizable per-monitor status bar (`luke.omagami`) and optional native Qt Quick desktop studio for Hyprland on **Omarchy 4.5+**. Follows your active theme, blur, rounding, and language live.

## TL;DR

- **Status Bar** — Top/bottom/left/right edges, solid/glassy/transparent backgrounds, pill or default style, and quick workspace pills.
- **`Super+Tab` HUD** — Minimal frosted-glass window switcher across spaces and monitors.
- **Spaces & Snapping** — Switch Tiling / Scrolling / Floating modes, snap floating windows into layouts, or dynamically tile them.
- **Displays** — Drag-and-drop monitor arrangement with 12-second safe rollback.
- **Themes & Glass** — Browse installed/community themes, wallpapers, bar controls, and per-window frosted glass (`Super+Backspace`).

## Install

### Shell Plugin (Recommended)

```bash
omarchy plugin add https://github.com/ShaddickDev/Omagami.git --enable
```

### Companion Desktop App (Optional)

Requires CMake ≥ 3.21, C++17, Qt 6, and `LayerShellQt` (no `sudo` required):

```bash
./bin/test
cmake --install build --prefix ~/.local
```

For `Super+Tab` / `Super+Backspace` bindings, add `dofile(os.getenv("HOME") .. "/.local/share/omagami/hyprland.lua")` to `~/.config/hypr/bindings.lua` and run `hyprctl reload`.

## Quick Controls

- **Bar widget** — Click to tweak bar edge/style or open Omagami; left-click space pills to switch, middle-click for Displays.
- **Shortcuts** — `Super+Tab` switcher · `Super+Backspace` toggle window glass · `F2` Settings · `F3` Spaces · `F4` Snap/Tile · `F5` Displays · `F6` Themes & Bar · `F1` Full help.

## Uninstall

**Shell plugin:**

```bash
omarchy plugin disable luke.omagami && omarchy plugin remove luke.omagami
```

**Companion app:** use **Settings → Advanced → Remove Omagami** (and remove the `hyprland.lua` line from `~/.config/hypr/bindings.lua` if added).

## License

[MIT](LICENSE)
