# Night Relay

![Night Relay showing sample windows and workspaces](share/preview.png)

Night Relay is a native Qt Quick window and workspace switcher for Omarchy. Hyprland places its frosted floating window in the center of the active monitor. The app follows Omarchy’s palette and language.

| Shortcut | Action |
| --- | --- |
| Super+Tab | Open Night Relay by default |
| Up / Down | Move through search results |
| Enter | Focus the selected window or workspace |
| F1 | Show shortcuts |
| F2 | Open Settings |
| Escape | Return to search or close |

In Settings, enter a combination such as `Super+Tab` or `Ctrl+Alt+J` and select **Apply**. Night Relay checks for conflicts, then asks Hyprland to reload. Changing away from Super+Tab restores Omarchy’s default Next workspace binding. Settings also has a Frosted glass switch.

## Local build

Run `bin/test` to build and test offscreen. Run `cmake --install build --prefix ~/.local` to install for the current user. To register the shortcut and floating window rule, load `~/.local/share/night-relay/hyprland.lua` from your Hyprland user bindings, after Omarchy’s defaults. Reload Hyprland after adding the include.
