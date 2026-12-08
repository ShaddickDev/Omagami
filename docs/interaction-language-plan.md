# Omagami Interaction Language: revamp plan

Status: all phases done (branch `interaction-overhaul`) · 2026-12-08

The goal is to keep Omagami's identity exactly as it is and rebuild its **interactive language**: how things respond, move, take focus and recover from mistakes. The result is one documented set of rules, shared by the app (`src/`) and the shell plugin (`share/shell-plugin/`).

---

## 1. Identity: what stays fixed

These come from the current code and README, and the revamp must not change them.

| Trait | Where it lives today |
|---|---|
| **Follows Omarchy live**: palette, light/dark, Hyprland rounding and border size, and language | `src/theme.cpp`, `translator.cpp` |
| **No colours of its own**: every surface is the theme's foreground/background/accent with alpha (`cardFill .055`, `hairline .11`, …) | `Main.qml:44-54` |
| **Frosted glass**, solid or transparent surfaces | bar + HUD |
| **Origami prism** mark, and the "fold" metaphor in the name | `share/omagami.svg` |
| **Keyboard-first**: F1–F6 pages, keycap hints on buttons, `Super+Tab` HUD | `Keycap`, `ActionButton.hint` |
| **Three densities**: compact, default, spacious | `Main.qml:14-27` |
| **Radius capped by role**: control ≤ 8, ui 7–10, card ≤ 12, chip ≤ 6 | `Main.qml:44-47` |
| **Safe apply**: a display change rolls back after 12 s unless confirmed | Displays page |
| **Calm motion**: short, ease-out, can be switched off (`backend.animations`) | `window.motion()` |

---

## 2. Audit: what the interactive language is today

Measured across `Main.qml`, `Hud.qml` and `share/shell-plugin/*.qml`:

- **Motion has no scale.** There are 25+ distinct durations (75, 80, 85, 90, 100, 105, 110, 120, 145, 150, 160, 165, 180, 220, 240, 550 ms …) across 84 `Behavior`s and 70 `NumberAnimation`s. The app uses `window.motion(ms)` and the plugin uses `Style.duration(ms)`, with no shared names.
- **One easing curve for everything.** `OutCubic` is used ×102. Exits move with the same curve as entrances, so dismissals feel as slow as arrivals.
- **State styling is written by hand in each component.** `ActionButton` alone hard-codes 15 alpha values across its variants, and cards, pills and rows each invent their own.
- **Focus is inconsistent.** The ring is 2 px on primary buttons, 1 px on ghost buttons, and on other buttons only changes the border colour (which may fall under 3:1 contrast). `activeFocusOnTab` is set in only 2 places, so most custom items can't be reached with Tab.
- **Accessibility metadata is almost absent.** There is 1 `Accessible.` property in the whole UI.
- **Some targets are small.** Many controls are 16–22 px tall (`implicitHeight: 18` ×9, `20` ×6, `16` ×5), which fails WCAG 2.5.8's 24 px minimum unless they're spaced out.
- **Destructive actions use confirm flags with no undo** (`confirmResetSettings`, `confirmRemoveOmagami`, 47 `confirm` references). There is no undo anywhere.
- **No reduced-motion path** beyond the all-or-nothing animations toggle.
- **Strengths to build on:** hover uses `HoverHandler` ×33, `cursorShape` ×40, `Shortcut` ×48, press-scale 0.98 on buttons, and `contrastRatio()` already exists in `theme.cpp`.

---

## 3. Principles

Each principle comes from the research (sources in §9). Every rule in §4–§6 traces back to one of them.

1. **Answer instantly.** Every input shows a visible change within 100 ms (NN/g 0.1 s, RAIL).
2. **Fold, don't fly.** Motion explains where things come from and where they go, like paper folding open from its edge. It never decorates (Prägnanz, Peak-End, Omagami's identity).
3. **Same thing, same behaviour.** One state model, one focus ring and one motion scale everywhere, in both the app and the bar (Jakob, Similarity, NN/g consistency, GOV.UK "consistent, not uniform").
4. **Keyboard is first-class.** Anything you can click, you can reach and trigger from the keyboard, and see where focus is (WCAG 2.1.1 / 2.4.7, GNOME).
5. **Safe to try.** Prefer undo or automatic rollback to "Are you sure?". Confirm only when something can't be undone (GNOME, NN/g user control, the existing 12 s rollback).
6. **Respect the theme and the person.** Contrast is guaranteed whatever theme is active, and motion can be reduced (WCAG 1.4.3 / 1.4.11 / 2.3.3).

---

## 4. Tokens

These live in a single QML singleton, `Interaction` (see §7), which both the app and the plugin import.

### 4.1 Motion scale

These replace the 25+ ad-hoc durations. The values sit on Microsoft's 83/167/250 rhythm and stay inside NN/g's 0.1 s / 1 s limits.

| Token | ms | Use |
|---|---|---|
| `instant` | 0 | value changes when reduced motion is on |
| `micro` | 90 | hover/press colour, border, press scale |
| `short` | 150 | toggles, chips, selection moving, tooltips |
| `medium` | 240 | cards expanding, page change, popup enter |
| `long` | 360 | HUD open, panel fold-out (maximum for UI) |
| `exitFactor` | ×0.7 | exits run faster than entrances |

`550` (currently 2 uses) only stays if it is a deliberate ambient effect, and then it must be pausable (WCAG 2.2.2).

### 4.2 Easing

| Token | Curve | Use |
|---|---|---|
| `enter` | `OutCubic` (keep it: it's the current feel) | things appearing or arriving |
| `exit` | `InCubic` | things leaving or dismissing |
| `move` | `InOutCubic` | things moving on screen (selection, reorder) |
| `fold` | `OutBack`, overshoot 0.6 | **signature only**: panel/HUD unfold (§6) |

### 4.3 State layers

Every interactive surface takes these overlays on top of its base fill, as alpha of `theme.foreground`. For accent-filled items, overlay `theme.accentForeground` instead.

| State | Overlay | Extra |
|---|---|---|
| rest | 0 | |
| hover | +0.05 | pointer cursor if clickable |
| pressed | +0.10 | scale 0.98, `micro` |
| selected/active | accent at 0.18 | `accentText` label |
| focus (keyboard) | ring, see 4.4 | never only a colour change |
| disabled | content 0.38, fill 0.035 | no hover, no cursor change |
| danger | `dangerColor` replaces accent | |

### 4.4 Focus ring

- 2 px stroke, offset 2 px outside the control, radius = control radius + 2.
- Colour: `theme.accentText`. If its contrast with the background is below 3:1 (checked with the existing `contrastRatio()`), fall back to `theme.foreground`.
- Shown only for keyboard focus (`visualFocus`), never for mouse clicks.
- It must never be clipped by a parent (WCAG 2.4.11), so draw it in a layer above the item rather than inside it.

### 4.5 Sizes and timing

- **Hit targets:** at least 24 × 24 px, enlarging the hit area beyond the visuals where needed. The default control height stays at 32, and the HUD tiles stay large.
- **Feedback budget:** visible state within 100 ms. Over 1 s, show a busy indicator in place. Over 10 s (wallhaven downloads, theme installs), show progress plus Cancel.
- **Tooltips:** appear after 500 ms of hover, hide right away, and are never the only place information lives.

---

## 5. Behaviour contracts

Every interactive component must meet all of these. Each one becomes a test or a lint check.

1. Uses `Interaction` tokens only: no raw ms values or raw alpha values in components.
2. Implements all 7 states from 4.3.
3. Is reachable by Tab (`activeFocusOnTab: true` / `focusPolicy: Qt.StrongFocus`) and shows the focus ring.
4. Keys: `Return` activates, `Space` toggles, arrow keys move inside groups (segmented bars, grids, space pills), `Esc` closes popups/HUD and cancels drags.
5. Activates on **release** and cancels if the pointer leaves (WCAG 2.5.2).
6. Has `Accessible.role` + `Accessible.name`, and `Accessible.description` when it shows a keycap hint.
7. Hover never reveals information you can't get another way (GNOME, WCAG).
8. Anything done by drag (display arrangement, snap layouts) also works without dragging, via arrow keys or a menu (WCAG 2.5.7).
9. Errors appear inline, in text, next to the cause, in plain language with a fix ("Couldn't reach wallhaven.cc — check your connection and retry"), not as codes (NN/g, WCAG 3.3.1).

---

## 6. Signature patterns (where Omagami gets its character)

- **Fold.** Popups, the bar's right-click menu and the HUD unfold from the edge they're attached to: scale 0.96→1 along one axis, plus opacity, with the `fold` easing at `long`. They fold away in `medium × exitFactor` with `exit`. This is the only place overshoot is allowed.
- **Crease.** The selection indicator in segmented bars, space pills and sidebar pages *slides* to the new item (`move`, `short`) instead of cross-fading, so it reads as one piece of paper moving.
- **Safe apply.** The Displays 12 s rollback becomes the general pattern for risky system changes such as bar edge and Hyprland rounding: apply live, show a countdown chip with **Keep** / **Revert**, and revert on timeout or `Esc`.
- **Undo toast.** Reversible destructive actions (delete a downloaded wallpaper, remove a theme, reset a page's settings) act immediately and show a toast for 6 s with **Undo** (`Ctrl+Z`). An explicit confirm stays only for *Remove Omagami*.
- **Reduced motion.** When motion is reduced, `fold` and `crease` become a 90 ms opacity fade and everything else becomes `instant`. Feedback still happens, it just doesn't move. Replace the current on/off animations setting with three choices: **Full**, **Reduced** and **Off**.

---

## 7. Implementation plan

Each phase ships on its own and leaves the app working.

**Phase 0: Foundations (tokens, no visual change)**
- Add `src/Interaction.qml` (a singleton) with the tokens in §4 and a `motion(token)` helper that includes the Full/Reduced/Off logic.
- Have the shell plugin import the same file. Map `Style.duration()` to it so the bar follows the shell where Omarchy dictates, and the tokens everywhere else.
- Add `tests/lint-interaction.sh`. It fails on a raw `duration: window.motion(<number>)` or a hard-coded state alpha inside a component, with an allowlist that shrinks each phase.

**Phase 1: Core controls**
- Migrate `ActionButton`, `TogglePill`, `SegmentedBar`, `SettingToggleRow`, `SettingSliderRow`, `SettingsCard` and `Keycap` to the state layers, focus ring and tokens.
- Enlarge the hit areas of the 16–22 px controls to 24 px.

**Phase 2: Keyboard and accessibility pass**
- Tab order on every page, arrow-key navigation inside groups, `Esc` everywhere, plus `Accessible.*` on every interactive item.
- A test that walks Tab through each page offscreen and checks every stop has visible focus and an accessible name.

**Phase 3: Feedback and safety**
- Busy and progress states with Cancel for wallhaven, theme installs and snap operations.
- The undo toast, and generalising safe apply.
- Rewrite error strings to the §5.9 pattern in `src/i18n/*.json`, keeping all languages in step.

**Phase 4: Signature motion**
- Fold for the HUD, popups and the bar menu, and crease for selection indicators.
- The Full/Reduced/Off setting.

**Phase 5: Bar parity and polish**
- Apply phases 1–4 to `share/shell-plugin/*.qml` (space pills, bar widget menu).
- A contrast test: render the state layers against every installed theme and assert text ≥ 4.5:1 and focus ring/borders ≥ 3:1.

**Enabler (done in v2):** `Main.qml` is split into `components/` and `pages/`.

---

## 7a. Done in v1 (app + HUD; shell plugin not yet)

- `src/Interaction.js` holds every token. All 120+ app and HUD timings now use it, and `motionUsesInteractionTokens` fails the build on a raw number.
- Exit curve (`InCubic`, ×0.7) on the help dialog and the toast. The move curve (`InOutCubic`) on segmented-bar creases, toggle thumbs and display-canvas pans; the canvas pans now also respect the animations setting.
- The fold (`OutBack` 0.6 from 0.955) on the HUD dock and the help dialog.
- A `FocusRing` (2 px, 2 px out, 3:1 fallback) on `ActionButton`, segmented items and `TogglePill`. Focus no longer just recolours borders.
- `ActionButton` uses the state layers. Buttons, segments and switches have `Accessible` roles and names.
- `SettingToggleRow`: clicking the label toggles the switch.
- Deleting a downloaded wallpaper happens at once with an **Undo** toast (6 s, `Ctrl+Z`) instead of a confirm step. The file is only removed when the toast expires or the window closes.

## 7b. Done in v2

- **Split:** `Main.qml` went from 8,572 lines to about 1,800. The 12 shared controls are in `src/components/` and the 4 pages in `src/pages/` (`WorkspacesPage`, `SettingsPage`, `DisplaysPage`, `ThemesPage`). A page exports the few items the window needs (such as `results` and `searchField`) as aliases, and `Main.qml` re-exports them under the same names. The token lint and the string-catalog test now scan every folder in `src/`.
- **Motion setting:** `backend.motion` is `full`, `reduced` or `off`. `motion(ms)` only moves things under Full. The new `fade(ms)` keeps the fold and page-change opacity as a 90 ms fade under Reduced (`Ix.reducedFade`). The crease sheen and canvas pans only run under Full. Settings › Appearance has a three-way control with a one-line description of each option.
- **Undo instead of confirm:** *Reset appearance & behavior* acts at once. The backend snapshots the files it rewrites, and `undoResetSettings()` restores them. *Remove theme* hides the theme straight away and removes it only when the toast expires or the window closes. The remove chip is now a 20 px button with a 28 px hit area, a focus ring, keyboard activation and an accessible name.

## 7c. Done in v3: every phase

- **Phase 1, controls:** `components/Pressable.qml` turns any custom chip, card or tile into a full control: a hit area of at least 24 px, hover and press layers, a click that lands on release, Tab focus with the ring, Return/Enter/Space, and an accessible role and name. Pressables that share a `group` (thumbnail grids, colour swatches, theme cards) also move between each other with the arrow keys. Every hand-made `TapHandler`/`MouseArea` button on the pages now uses it. Sliders get a focus ring and a name, and disabled controls use `Ix.disabledOpacity`.
- **Phase 2, keyboard and accessibility:** each segmented control is one Tab stop; ←/→/↑/↓/Home/End move the choice (mirrored for right-to-left). Displays: each monitor tile is a Tab stop, arrows move it a display-width or height over and Shift+arrows nudge it 10 px (a keyboard alternative to dragging, WCAG 2.5.7); the scale track and rotation dial get rings, roles and Home/End. Lists that are already driven by the arrow keys (results, spaces, the HUD) stay one Tab stop and get list roles, item names and selection. Every text field is named. Tooltips wait 500 ms and also appear on keyboard focus. `everyTabStopIsNamedAndShowsFocus` walks Tab through every page and sub-tab and fails on a stop that is hidden, unnamed, shows no ring, or traps focus.
- **Phase 3, feedback and safety:** wallpaper downloads show a percentage and a bar, and their Set button becomes Cancel; a wallhaven search's Refresh becomes Cancel; a theme install shows a bar on every Themes tab with Cancel. Installs run in their own process group, so Cancel also stops `git`. `ProgressStrip` is the one progress bar; under Reduced/Off it holds still. **Safe apply** now covers switching bars, hiding a bar and moving it to another edge: the toast counts down with **Keep** / **Revert**, and the timeout, Esc or Ctrl+Z revert. Every backend error now says what happened and what to do next (all three catalogs updated).
- **Phase 4, signature motion:** the Displays mode list folds down from its box; everything else already did (v1/v2).
- **Phase 5, bar parity and contrast:** the plugin and tray widget ship a byte-identical copy of `Interaction.js` and time everything as `Style.duration(Ix.<token>)`. Omarchy's own animation switch still applies, and the shell's no-ease-in, no-bounce rule wins over our fold. Quick-control chips and segments are Tab stops with a ring, Return/Space, arrow keys (`Util.readingKey`) and names; workspace pills are named. `barPluginSharesTheInteractionLanguage` keeps the copies in step. `Theme` now computes `accentText`, `dangerText` and `subtleText` so that they read at 4.5:1 on the surfaces they're drawn on, including the selected and danger tints. `stateLayersKeepContrastInEveryInstalledTheme` checks every installed Omarchy theme (24 at the time; before the fix, 29 pairs failed).

Note: the live plugin in `~/.config/omarchy/plugins` had newer work (whole-bar drag, the fixed-thickness surface, left-click toggle) than the repo. v3 adopted it as the base before making these changes.

## 8. Decisions (settled 2026-12-08)

1. **Fold overshoot:** keep it, for the HUD, popups and the bar menu only.
2. **Undo vs confirm:** undo wherever the action can be reversed. Reset settings, theme removal and wallpaper delete act at once with an Undo toast. Only *Remove Omagami* keeps a confirm, because it can't be undone.
3. **Motion setting:** Full / Reduced / Off replaces the on/off toggle. Old settings files carry over (`animations:false` means Off).
4. **Main.qml:** split before the later phases (done in v2).

---

## 9. Sources

- NN/g, [10 Usability Heuristics](https://www.nngroup.com/articles/ten-usability-heuristics/) · [Response Times: 3 Limits](https://www.nngroup.com/articles/response-times-3-important-limits/)
- W3C, [WCAG 2.2 Quick Reference](https://www.w3.org/WAI/WCAG22/quickref/): 1.4.3, 1.4.11, 2.1.1, 2.2.2, 2.3.3, 2.4.7, 2.4.11, 2.5.2, 2.5.7, 2.5.8, 3.2.1, 3.3.1
- web.dev, [RAIL model](https://web.dev/articles/rail)
- Microsoft, [Timing and easing](https://learn.microsoft.com/en-us/windows/apps/design/motion/timing-and-easing)
- GNOME HIG: [Principles](https://developer.gnome.org/hig/principles.html) · [Pointer & touch](https://developer.gnome.org/hig/guidelines/pointer-touch.html) · [Keyboard](https://developer.gnome.org/hig/guidelines/keyboard.html)
- GOV.UK: [Design principles](https://www.gov.uk/guidance/government-design-principles) · [Focus states](https://design-system.service.gov.uk/get-started/focus-states/)
- [Laws of UX](https://lawsofux.com/)
- Material 3 and Apple HIG were tried, but their pages only load in a browser, so nothing from them is used here.

## 9. Control language v4: one archetype per kind of choice

Tabs had become the answer to every question. Each kind of choice now has its own control:

| Choice | Control | Where |
|---|---|---|
| Where am I (pages and their sections) | **Folio rail** (`FolioRail`): one rail on the left, the open page's sections fold out beneath it, and a single accent crease slides to whatever is open. Shows each page's F-key. | Main window; replaces the header dock and the Settings and Themes tab bars |
| A choice you can picture | **Specimen picker** (`SpecimenPicker` + `SpecimenGlyph`): small drawings of the result in theme ink; the chosen one gets a dog-ear fold in the accent | Bar position, background, style, bar mode, display, density, window layout, display mode |
| A graded level | **Detent** (`DetentPicker`): notches on a track; the knob clicks between them; clamps at the ends | Motion, theme animations |
| One from a long list | **Fold menu** (`FoldMenu`): a quiet button naming the choice; the list folds down from it | Sort orders, time range, minimum size, aspect ratio |
| Filters you can stack | Chips (`SegmentedBar` pills / toggles) | Theme filters, wallpaper categories |

All four keep the contract: one Tab stop per group, arrows move within it (mirrored for RTL), Accessible names and roles, FocusRing, and tokenised motion that respects Full/Reduced/Off.
