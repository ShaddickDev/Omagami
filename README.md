# Omagami

![Omagami](preview.png)

Omagami is an Omarchy 4.5 / 4.6+ shell bar plugin (`bar` + `bar-widget`) and companion native C++ / Qt Quick desktop studio for Hyprland on Omarchy. It follows your active Omarchy theme, blur, rounding, and language live.

## Features

- **Per-Display Omarchy Shell Bar (`luke.omagami`)** — Native `omarchy-shell` bar and bar widget supporting horizontal and vertical edges (`top`, `bottom`, `left`, `right`), `solid` / `glassy` / `transparent` backgrounds, `default` / `pill` styles, per-display bar width/length, quick workspace/station pills, and live switching between Omagami bar and Omarchy's default bar.
- **`Super+Tab` Frosted-Glass HUD** — Minimal `Cmd+Tab`-style Layer-Shell overlay (`omagami --hud-daemon`) showing open frames across spaces and monitors in MRU order.
- **Spaces, Snap Layouts & Dynamic Tiling** — Search open frames and spaces, switch per-space layout modes (`Tiling`, `Scrolling`, `Floating`), preserve workspace gaps on snapped and dynamically tiled frames, and snap floating frames into halves, thirds, quarters, wide splits, or dynamic tiling.
- **Displays** — Drag-and-drop multi-monitor arrangement and resolution/refresh/scale/rotation controls with 12-second safe preview & rollback.
- **Themes, Discover & Bar** — Browse installed Omarchy themes and wallpapers, control theme intro/loop animations (`Full`, `Boot only`, `Paused`), browse/install community themes from `omarchytheme.com`, and configure the status bar under **Themes → Bar**.
- **Frosted Glass & Settings** — Tune blur opacity, strength, tinting, vibrancy, brightness, noise, corners, and borders; apply glass to Agent & terminals, toggle frosted glass per window with `Super+Backspace`, or opt in individual apps under **Settings → Appearance → Frosted glass** (off by default on other apps).

## Dependencies

### Shell Plugin Runtime
- **Omarchy 4.5 / 4.6+** (`omarchy-shell` / Quickshell, Qt 6.12+)
- **Hyprland** (`hyprctl`)

### Companion Desktop App (Optional Local Build)
- CMake ≥ 3.21 and a C++17 compiler (C++23 when building the optional Hyprland snap-anchor plugin)
- Qt 6 (`Core`, `Gui`, `Network`, `Qml`, `Quick`, `QuickControls2`, `DBus`, `Test`)
- `LayerShellQt`
- Optional: Hyprland development headers & Lua (`hyprland >= 0.57.2`, `lua`) for `omagami-hyprland.so`

No `sudo` or `pkexec` is required.

## Installation

### 1. Install the Omarchy Shell Plugin

Install directly from Git using Omarchy's plugin CLI:

```bash
omarchy plugin add https://github.com/ShaddickDev/Omagami.git --enable
```

Or validate and install from a local checkout:

```bash
omarchy plugin validate .
cp -r share/shell-plugin ~/.config/omarchy/plugins/luke.omagami
cp -r share/shell-widget ~/.config/omarchy/plugins/luke.omagami-widget
omarchy-shell shell rescanPlugins
omarchy plugin enable luke.omagami
```

### 2. Build & Install the Companion Desktop App (Optional)

```bash
# Build and run the offscreen Qt test suite
./bin/test

# Install binary, Hyprland Lua/plugin, sync hook, and shell plugins for the current user
cmake --install build --prefix ~/.local
```

Opt-in desktop integration (never overwrites user configuration without explicit consent):

1. Add `dofile(os.getenv("HOME") .. "/.local/share/omagami/hyprland.lua")` to `~/.config/hypr/bindings.lua` after Omarchy's defaults, then run `hyprctl reload`.
2. Optionally copy `~/.local/share/omagami/omagami-sync-hook` to `~/.config/omarchy/hooks/theme-set.d/20-omagami-sync` and `~/.config/omarchy/hooks/post-boot.d/20-omagami-sync`.

## Usage

- Click the **Omagami** widget in the bar to open quick bar controls (switch between Omagami bar and Default bar, change edge, background, style, or jump to Spaces / Displays / Themes / Settings).
- Left-click workspace/station pills in the bar widget to switch spaces; middle-click to open Displays.
- Launch `omagami` (or press `Super+Tab` / `F2`–`F6` inside Omagami) to manage spaces, displays, themes, bar, and frosted glass settings.

### Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Super+Tab` / `Super+Shift+Tab` | Open the MRU glass switcher HUD and step forward / backward (release `Super` to focus) |
| `Super+Backspace` | Toggle Frosted glass on the focused window (when enabled under **Settings → Appearance → Frosted glass**) |
| `Up` / `Down` | Move through search results |
| `Enter` | Focus the selected frame or space |
| `F1` | Toggle shortcuts help |
| `F2` | Open Settings (`Shortcuts`, `Appearance`, `Behavior`, `Advanced`) |
| `F3` | Focus the Spaces rail and switch layout modes (`1`/`2`/`3`) |
| `F4` | Choose a snap zone or dynamic **Tile frame** for the selected floating frame |
| `F5` | Open Displays |
| `F6` | Open Themes (`Installed`, `Discover`, `Bar`) |
| `Ctrl+1` / `2` / `3` / `4` | Switch between sub-tabs |
| `Escape` | Return to search, cancel shortcut recording, or close |

## Removal

### Remove the Shell Plugin

```bash
omarchy plugin disable luke.omagami
omarchy plugin remove luke.omagami
omarchy plugin remove luke.omagami-widget 2>/dev/null || true
omarchy-shell shell rescanPlugins
```

### Remove the Companion Desktop App & Hooks

You can suspend or uninstall Omagami directly from **Settings → Advanced** (**Kill Omagami** / **Remove Omagami**), or remove files manually:

```bash
rm -f ~/.local/bin/omagami
rm -f ~/.local/share/applications/omagami.desktop
rm -rf ~/.local/share/omagami
rm -f ~/.config/omarchy/hooks/theme-set.d/20-omagami-sync
rm -f ~/.config/omarchy/hooks/post-boot.d/20-omagami-sync
rm -rf ~/.config/omagami
```

If you added the `dofile(.../omagami/hyprland.lua)` line to `~/.config/hypr/bindings.lua`, remove that line and run `hyprctl reload`.

## License

Licensed under the [MIT License](LICENSE).
