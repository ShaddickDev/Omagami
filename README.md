# Omagami

![The Omagami app stepping through its pages: Home, Displays, then Desktop's Theme, Bar, Dock, Glass and Behavior sections, then Settings](docs/tour.gif)

Omagami is a status bar and a desktop app for [Omarchy](https://omarchy.org) 4.5 and later. It takes its colours, blur, rounding and language from your Omarchy theme and changes with it as you switch.

- **The bar** replaces Omarchy's bar on each display you choose. You shape it by dragging it.
- **The app** controls your bar, dock, themes, wallpapers, workspaces, window snapping, displays and frosted glass, and you can drive it entirely from the keyboard.

## Install

```bash
omarchy plugin add https://github.com/ShaddickDev/Omagami.git --enable
```

That installs both. A few seconds after the bar starts, it builds the app from the same download and installs it into your home folder. This takes about half a minute, and notifications tell you when it starts and when it's done. The install also:

- adds the app to the app launcher;
- sets up the `Super+Tab` window switcher and the `Super+Backspace` glass toggle;
- turns on Spotlight (`Super+Period`);
- puts the Omagami dock in place of Omarchy's dock. If you already run a dock of your own, it's left alone; `omarchy plugin enable omagami.dock` swaps the Omagami one in later;
- keeps the frosted glass in step with your theme.

Nothing else needs setting up, and everything goes into your home folder.

You don't need `sudo` unless your system is missing something the build needs: CMake, a C++ compiler, Qt 6 or LayerShellQt. If it is, a notification asks first, and its Install button installs the missing packages in a terminal.

When you update the plugin, the app is rebuilt to match. To use the bar without the app, run `mkdir -p ~/.config/omagami && touch ~/.config/omagami/no-auto-install` before you add the plugin.

To install or reinstall the app by hand from a copy of this repository, run:

```bash
./bin/install-app
```

## The bar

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
| Desktop | `F3` | **Theme**: your themes, community themes from omarchytheme.com, and wallpapers, as three tabs. **Bar** and **Dock**: settings for every display or each one. **Glass**: frosted glass, window corners and borders, density and motion. **Behavior**: search and window arranging. |
| Settings | `F4` | **Shortcuts** for the switcher, search and Spotlight, and **Advanced**: switch Omagami off, reset it, or remove it. |
| Snap layouts | `F5` | Snap floating windows into a layout, or into a frame you tile yourself. |
| Help | `F6` | Every shortcut in the app. |

**Wallpapers.** In Desktop → Theme, open the Wallpapers tab to search wallhaven.cc. It shows safe-for-work results only. You can use every sort the site offers and filter by category, resolution, aspect ratio and colour. Downloads are saved in `~/.config/omarchy/backgrounds/<theme>/`, so Omarchy's wallpaper cycling picks them up.

**Your themes and Omarchy's.** Installed themes come in two groups: yours, and the ones built into Omarchy. You can remove a built-in theme too. It ships with Omarchy, so Omagami sets it aside instead of deleting it. It moves to Removed at the bottom of the list, where Install again brings it back. Omarchy's own theme switcher still lists it.

**Changes you can take back.** When you remove a theme or reset settings, the app offers Undo. Bar changes revert after 12 seconds unless you keep them, and `Esc` reverts them at once. You can cancel theme installs and wallpaper downloads while they run.

**Keyboard and screen readers.** You can reach every control with `Tab`. Each one shows a focus ring and has a name for screen readers. Arrow keys move within a group, and they follow right-to-left languages.

**Motion.** In Desktop → Glass, set motion to Full, Reduced or Off.

**Sections from the keyboard.** In Desktop, `Ctrl+1` to `Ctrl+5` open Theme, Bar, Dock, Glass and Behavior. Theme has three tabs at the top of its page: Installed, Discover and Wallpapers. The buttons beside each gallery's search set the tile size, like a file manager: large, medium or small. In Settings, `Ctrl+1` and `Ctrl+2` open Shortcuts and Advanced.

**Wallpaper colours.** In Desktop → Theme, under the wallpapers, the Colours menu chooses where colours come from. **Omagami** recolours Omagami's app, bar, dock and Spotlight only. **Everything** builds an Omarchy theme called Omagami Wallpaper from the wallpaper and switches to it, so every themed app follows. The colours change with the wallpaper. Choosing another theme turns Everything off, and turning it off puts back the theme you had. The colours are made by [Matugen](https://github.com/InioX/matugen). Turning this on installs Matugen if it's missing. Turning it off removes Matugen, but only if Omagami installed it. Both steps ask for your password in a terminal.

**Browsers in your theme's colours (optional).** Chrome, Chromium, Edge and Brave can take the theme's exact colours. This needs a browser policy, which only an administrator can set, so it's off until you run `sudo ~/.local/share/omagami/browser-theme/install-browser-theme` once. Run it again with `--remove` to take it away.

### Outside the app

| Shortcut | What it does |
| --- | --- |
| `Super+Tab` | A frosted-glass window switcher across all workspaces and monitors. You can change the shortcut in Settings. |
| `Super+Backspace` | Turns frosted glass on or off for the focused window. |

## The Prism wallpaper

Omagami ships a theme, **Omagami Prism**, whose background is alive: Prism, the
Omagami mark, as a clear glass stone on the desktop. Drag it to spin it; let go
and it coasts, then settles back into a slow turn. Its glass has no colour of
its own: everything in it is light from the scene, reflected and refracted.

Pick the light the way you pick any background (Omarchy's background switcher,
or scroll on the desktop):

- **Dark Side**: a white beam strikes the stone and leaves as a spectrum, traced
  through its facets as it turns
- **Studio**: strip lights and a softbox
- **Aurora**: green and violet curtains overhead
- **Ember**: a low sun on a burning horizon
- **Neon**: pink and cyan

Double-clicking the desktop still opens the background picker (left) and the
theme switcher (right). The wallpaper rests while windows cover the screen, and
renders in HDR on a monitor in HDR mode. `omagami --wallpaper-render <light>
<out.png>` renders a still.

## Updating

```bash
omarchy plugin update omagami.bar
```

The app updates itself to match the plugin.

**Coming from 1.1 or earlier:** the bar's plugin ID has changed from `luke.omagami` to `omagami.bar`, and the tray widget's from `luke.omagami-widget` to `omagami.widget`.

1. Update the bar under its old ID: `omarchy plugin update luke.omagami`.
2. Install the new app from the updated plugin:

   ```bash
   ~/.config/omarchy/plugins/luke.omagami/bin/install-app && omarchy restart shell
   ```

   When the new app starts, it moves your bar settings to the new IDs and renames the plugin folders. It changes nothing until the plugin itself is updated, so your bar never points at an ID that isn't installed.

If you don't want the app, remove the old plugin, add it again with `no-auto-install` set (see [Install](#install)), and choose the Omagami bar again.

## Uninstall

The bar:

```bash
omarchy plugin disable omagami.bar && omarchy plugin remove omagami.bar
```

The app: open **Settings → Advanced → Remove Omagami**. It also removes its line from `~/.config/hypr/bindings.lua`, Spotlight and the Omagami dock, and gives you Omarchy's dock back.

## Panels and menus in the Island

With the bar set to Island, any widget's panel opens inside the Island. That includes one asked for by a shortcut or a menu when the widget is not laid out on the Island: the Island loads it unseen and opens it there.

A plugin that draws its own window (the Omarchy menu) can sit in the Island too. It finds the `omagami.island` handler in-process with `Commons.IpcRegistry.handlerFor("omagami.island")`:

- `host(screen, width, height)` holds a card of that size and returns `{ x, y, room, radius, edge }`: where on the screen to draw it, how deep it may grow, and the Island's corner radius. It returns `""` when that screen's bar is not the Island. Call it again whenever the card changes size.
- `unhost(screen)` lets the Island fold back.

While held, the card draws no fill, border or dimming of its own; the Island is its background.

## Spotlight

Press `Super+Period` for one search field. It finds apps and anything in the Omarchy menu. Start a search with a prefix to search one thing only:

| Prefix | Searches | Enter |
| --- | --- | --- |
| `>` | Only the Omarchy menu | Runs the action, or opens that menu |
| `@` | Files and folders in your home folder | Opens it. `Shift+Enter` opens its folder |
| `=` | Sums and unit conversions, like `12*7.5` or `30c in f` | Copies the answer |
| `:` | Emoji | Types it into the app you were using |

Sums and conversions are also answered without the `=` prefix. Change the shortcut and the prefixes under Settings → Shortcuts in the app; leave a prefix empty to turn that search off. On the Island, Spotlight drops out of the island at its width. On the other bars it floats in the middle of the screen and leaves the bar alone.

## Development

The bar is QML in `share/shell-plugin`. The app is C++ and Qt Quick in `src`. The Hyprland plugin is in `hyprland`. The tests in `tests` run offscreen on every push.

```bash
./bin/build         # build only
./bin/test          # build and run the tests
./bin/dev           # sync, test, install, and restart what changed on this machine
./bin/sync-copies   # refresh the tray widget's copies after editing their source
omarchy plugin validate share/shell-plugin
```

The tray widget (`share/shell-widget`) is a separate plugin and carries its own copies of the bar's `BarWidget.qml`, `i18n` and `src/Interaction.js`. Edit those sources only; `bin/sync-copies` (run by `bin/dev`) updates the copies, and the tests fail if they drift.

`bin/dev` puts a new Hyprland plugin on disk without reloading it. Hyprland loads it at the next login.

## Licence

[MIT](LICENSE)
