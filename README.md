# OmaView

![OmaView showing floating-window snap layouts](share/preview.png)

OmaView is a native Qt Quick switcher and workspace manager for Omarchy. Its glass window opens in the center of the active monitor and follows the Omarchy theme and language.

| Shortcut | Action |
| --- | --- |
| Super+Tab | Open OmaView |
| Up / Down | Move through search results |
| Enter | Focus the selected window or workspace |
| F1 | Show shortcuts |
| F2 | Customize the global shortcut or glass |
| F3 | Choose a workspace and change its layout |
| F4 | Choose a snap zone for the selected window on a floating workspace |
| Escape | Return to search or close |

In **Workspaces**, choose Tiling, Scrolling, or Floating. Floating workspaces have settings for edge and window snapping and the snap gap. **Snap layouts** offers halves, thirds, quarters, wide/narrow splits, and the full usable display. Choose the zone on the diagram to place the window.

OmaView shares Omarchy’s per-workspace layout state and follows live Hyprland events. It reads Station’s committed display mapping to label workspace controls. Preferences are stored by Hyprland workspace ID. Wheely can discover the desktop entry as an app and see the same live compositor windows and workspaces when installed.

OmaView uses the internal ID `omaview-workspaces`, so it can be installed alongside Omarchy’s Omaview image viewer. Changing away from Super+Tab restores Omarchy’s Next workspace shortcut.

## Local build

Run `bin/test` to build and test offscreen. Run `cmake --install build --prefix ~/.local` to install for the current user. Load `~/.local/share/omaview-workspaces/hyprland.lua` from your Hyprland user bindings after Omarchy’s defaults, then reload Hyprland.
