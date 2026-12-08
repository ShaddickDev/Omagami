# Omagami

![The Omagami app open on its Bar page, frosted over a Tokyo Night wallpaper, with the Omagami bar along the top](preview.png)

Omagami is a status bar and a desktop app for [Omarchy](https://omarchy.org) 4.5 and later. It takes its colours, blur, rounding and language from your Omarchy theme and changes with it as you switch.

- **The bar** replaces Omarchy's bar on each display you choose. You shape it by dragging it.
- **The app** controls your bar, themes, wallpapers, workspaces, window snapping, displays and frosted glass, and you can drive it entirely from the keyboard.

You can use the bar on its own. The app is optional.

## Install

### The bar

```bash
omarchy plugin add https://github.com/ShaddickDev/Omagami.git --enable
```

### The app

You need CMake 3.21 or later, a C++17 compiler, Qt 6 and LayerShellQt. The app installs into your home folder, so you don't need `sudo`:

```bash
git clone https://github.com/ShaddickDev/Omagami.git && cd Omagami
./bin/test
cmake --install build --prefix ~/.local
```

`./bin/test` builds the app and runs its tests. Afterwards, Omagami appears in the app launcher with an origami prism icon.

For the `Super+Tab` window switcher and the `Super+Backspace` glass toggle, add this line to `~/.config/hypr/bindings.lua` and run `hyprctl reload`:

```lua
dofile(os.getenv("HOME") .. "/.local/share/omagami/hyprland.lua")
```

## The bar

Every part of the bar is an element you can move on its own, including the Omagami mark and the workspaces.

| To | Do this |
| --- | --- |
| Move an element | Drag it along the bar. Drop it off the bar to remove it. The Omagami mark and the workspaces go into the tray instead, so they can't get lost. |
| Move the bar to another edge | Drag an empty part of the bar towards the top, bottom, left or right edge. |
| Change the bar's length | Drag either end. The bar stays centred. Double-click an end to make it full length again. |
| Change the bar's thickness | Drag the edge that faces the screen. Double-click it to go back to the default thickness. |
| Change the background | Double-click an empty part of the bar to switch between solid, glassy and clear. |
| Open the app | Click the Omagami mark. |
| Open quick bar settings | Right-click the mark to change the edge, style or background, or to give every display the same bar. |
| Open Displays | Middle-click the mark. |
| Switch workspace | Click its number. |

Each display keeps its own position, size, background and style. Displays that already share the same settings keep sharing them when you change one.

## The app

The rail on the left lists the pages. The open page's sections fold out beneath it.

| Page | Key | What it does |
| --- | --- | --- |
| Spaces | `F1` | Switch each workspace between tiling, scrolling and floating. |
| Displays | `F2` | Drag your monitors into place. They snap to ruler guides, but you can drag across a guide. A change rolls back after 12 seconds unless you keep it. |
| Themes | `F3` | Installed themes, community themes from omarchytheme.com, wallpapers, bar settings for each display, and frosted glass for each app. |
| Settings | `F4` | Window corners and borders, motion, and advanced options. |
| Snap layouts | `F5` | Snap floating windows into a layout, or into a frame you tile yourself. |
| Help | `F6` | Every shortcut in the app. |

**Wallpapers.** In Themes, press `Ctrl+4` to search wallhaven.cc. It shows safe-for-work results only. You can use every sort the site offers and filter by category, resolution, aspect ratio and colour. Downloads are saved in `~/.config/omarchy/backgrounds/<theme>/`, so Omarchy's wallpaper cycling picks them up.

**Changes you can take back.** When you remove a theme or reset settings, the app offers Undo. Bar changes revert after 12 seconds unless you keep them, and `Esc` reverts them at once. You can cancel theme installs and wallpaper downloads while they run.

**Keyboard and screen readers.** You can reach every control with `Tab`. Each one shows a focus ring and has a name for screen readers. Arrow keys move within a group, and they follow right-to-left languages.

**Motion.** In Settings, set motion to Full, Reduced or Off.

### Outside the app

| Shortcut | What it does |
| --- | --- |
| `Super+Tab` | A frosted-glass window switcher across all workspaces and monitors. You can change the shortcut in Settings. |
| `Super+Backspace` | Turns frosted glass on or off for the focused window. |

## Updating

```bash
omarchy plugin update omagami.bar
```

For the app, pull the latest changes and run the two install commands again.

**Coming from 1.1 or earlier:** the bar's plugin ID has changed from `luke.omagami` to `omagami.bar`, and the tray widget's from `luke.omagami-widget` to `omagami.widget`.

1. Update the bar under its old ID: `omarchy plugin update luke.omagami`.
2. Start the updated app once. It switches your bar settings to the new IDs and renames the plugin folders. It doesn't change anything before the plugin itself is updated, so your bar never points at an ID that isn't installed.

If you don't use the app, remove the old plugin and add it again from the [Install](#install) section, then choose the Omagami bar again.

## Uninstall

The bar:

```bash
omarchy plugin disable omagami.bar && omarchy plugin remove omagami.bar
```

The app: open **Settings → Advanced → Remove Omagami**. Then remove the `hyprland.lua` line from `~/.config/hypr/bindings.lua` if you added it.

## Development

The bar is QML in `share/shell-plugin`. The app is C++ and Qt Quick in `src`. The tests in `tests` run offscreen on every push.

```bash
./bin/build    # build only
./bin/test     # build and run the tests
omarchy plugin validate share/shell-plugin
```

## Licence

[MIT](LICENSE)
