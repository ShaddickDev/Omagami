local home = os.getenv("HOME")
local config = os.getenv("XDG_CONFIG_HOME")
if not config or config == "" then config = home .. "/.config" end

local default = "Super+Tab"
local allowed_keys = {
  Tab = "TAB", Space = "SPACE", Grave = "GRAVE", Return = "RETURN",
  Minus = "MINUS", Equal = "EQUAL", Comma = "COMMA", Period = "PERIOD",
  Slash = "SLASH", Backslash = "BACKSLASH", Left = "LEFT", Right = "RIGHT",
  Up = "UP", Down = "DOWN", Home = "HOME", End = "END",
  PageUp = "PAGE_UP", PageDown = "PAGE_DOWN", Backspace = "BACKSPACE", Delete = "DELETE",
}

local function parse_shortcut(path)
  local file = io.open(path, "r")
  if not file then return nil, nil end
  local candidate = (file:read(128) or ""):match("^%s*([%w+]+)%s*$")
  file:close()
  if not candidate then return nil, nil end
  local parts, seen = {}, {}
  for part in candidate:gmatch("[^+]+") do parts[#parts + 1] = part end
  if #parts < 2 or #parts > 5 or table.concat(parts, "+") ~= candidate then return nil, nil end
  local chord_parts = {}
  for i = 1, #parts - 1 do
    local mod = parts[i]
    if seen[mod] or not ({ Super = true, Ctrl = true, Alt = true, Shift = true })[mod] then
      return nil, nil
    end
    seen[mod] = true
    chord_parts[#chord_parts + 1] = mod:upper()
  end
  local key = parts[#parts] or ""
  local function_key = tonumber(key:match("^F(%d+)$"))
  local hypr_key = allowed_keys[key]
  if not hypr_key then
    if key:match("^[A-Z0-9]$") or (function_key and function_key >= 1 and function_key <= 24) then
      hypr_key = key:upper()
    else
      return nil, nil
    end
  end
  chord_parts[#chord_parts + 1] = hypr_key
  return candidate, table.concat(chord_parts, " + ")
end

local shortcut, chord = parse_shortcut(config .. "/omagami/shortcut")
if not shortcut then
  shortcut, chord = default, "SUPER + TAB"
end
local search_shortcut, search_chord = parse_shortcut(config .. "/omagami/search-shortcut")
if search_shortcut == shortcut then
  search_shortcut, search_chord = nil, nil
end
-- Spotlight: Super+Period until a shortcut is saved; an empty file means none.
local spotlight_shortcut, spotlight_chord = "Super+Period", "SUPER + PERIOD"
do
  local spotlight_file = io.open(config .. "/omagami/spotlight-shortcut", "r")
  if spotlight_file then
    spotlight_file:close()
    spotlight_shortcut, spotlight_chord = parse_shortcut(config .. "/omagami/spotlight-shortcut")
  end
end
if spotlight_shortcut == shortcut or spotlight_shortcut == search_shortcut then
  spotlight_shortcut, spotlight_chord = nil, nil
end

local state = os.getenv("XDG_STATE_HOME")
if not state or state == "" then state = home .. "/.local/state" end
local layouts = state .. "/omarchy/workspace-layouts/"
local preferences = config .. "/omagami/"

-- Desktop style: Omagami's desktop (floating windows, snap layouts, edge
-- tiling) or Omarchy's stock tiling. Stock leaves out Omagami's window
-- handling and keeps the rest (HUD, glass, bar, dock, Spotlight).
-- omagami-desktop-style switches it and reloads.
local stock_tiling = false
do
  local f = io.open(preferences .. "stock-tiling", "r")
  if f then f:close(); stock_tiling = true end
end

-- Global kill switch: when disabled, keep only the basic floating rule for the
-- Omagami window itself so you can reopen Settings and turn it back on.
do
  local disabled_file = io.open(preferences .. "disabled", "r")
  if disabled_file then
    disabled_file:close()
    o.window("^omagami$", {
      float = true,
      pin = true,
      center = true,
      no_anim = true,
    })
    return
  end
end

-- Load Omagami's persisted display layout if present (wins over conflicting rules).
do
  local mon_file = io.open(preferences .. "monitors.lua", "r")
  if mon_file then
    mon_file:close()
    pcall(dofile, preferences .. "monitors.lua")
  end
end

local function read(path, limit)
  local input = io.open(path, "r")
  if not input then return "" end
  local text = input:read(limit or 65536) or ""
  input:close()
  return text
end

local has_wheely
local function dismiss_wheely()
  if has_wheely == nil then
    local manifest = io.open(config .. "/omarchy/plugins/xpo.wheel/manifest.json", "r")
    if manifest then
      manifest:close()
      has_wheely = true
    else
      has_wheely = false
    end
  end
  if not has_wheely then return end
  hl.exec_cmd("omarchy-shell -q shell call xpo.wheel closeAll ''")
end

function o.omagami_raise()
  local picker = hl.get_window("class:^omagami$")
  if not picker then return end
  local workspace = hl.get_active_workspace()
  if workspace and picker.workspace and picker.workspace.id ~= workspace.id then
    pcall(hl.dispatch, hl.dsp.window.move({ workspace = workspace.name, follow = false, window = picker }))
  end
  pcall(hl.dispatch, hl.dsp.window.alter_zorder({ mode = "top", window = picker }))
  pcall(hl.dispatch, hl.dsp.focus({ window = picker }))
  if hl.dsp and hl.dsp.window and hl.dsp.window.center then
    pcall(hl.dispatch, hl.dsp.window.center({ window = picker }))
  end
end

local hud_release_keys = {}
local hud_reverse_chord = nil
do
  local mod_keysyms = {
    Super = { "Super_L", "Super_R" },
    Alt = { "Alt_L", "Alt_R" },
    Ctrl = { "Control_L", "Control_R" },
    Shift = { "Shift_L", "Shift_R" },
  }
  local parts = {}
  for part in shortcut:gmatch("[^+]+") do parts[#parts + 1] = part end
  local has_shift = false
  local rev_parts = {}
  for i = 1, #parts - 1 do
    local mod = parts[i]
    if mod == "Shift" then has_shift = true end
    rev_parts[#rev_parts + 1] = mod:upper()
    local syms = mod_keysyms[mod]
    if syms then
      for _, sym in ipairs(syms) do hud_release_keys[#hud_release_keys + 1] = sym end
    end
  end
  if not has_shift and #parts >= 2 then
    rev_parts[#rev_parts + 1] = "SHIFT"
    local final_key = chord:match("([^+ ]+)$")
    if final_key then
      rev_parts[#rev_parts + 1] = final_key
      hud_reverse_chord = table.concat(rev_parts, " + ")
    end
  end
end

local hud_active = false
local hud_session = (os.time() % 10000000) * 100
local hud_opened_session = 0
local hud_temp_binds = {}
local hud_trigger_key = chord:match("([^+ ]+)$") or ""

local function hud_bind_alive(kb)
  return kb ~= nil and tostring(kb) ~= "HL.Keybind(expired)"
end

local hud_step, hud_commit, hud_cancel

local function hud_set_temp_binds(enabled)
  if enabled then
    local specs = {}
    for _, sym in ipairs(hud_release_keys) do
      specs["rel:" .. sym] = {
        keys = sym,
        fn = hud_commit,
        opts = { release = true, transparent = true, ignore_mods = true, non_consuming = true },
      }
    end
    if hud_trigger_key ~= "ESCAPE" then
      specs["esc"] = { keys = "ESCAPE", fn = hud_cancel, opts = { ignore_mods = true } }
    end
    if hud_trigger_key ~= "RETURN" then
      specs["ret"] = { keys = "RETURN", fn = hud_commit, opts = { ignore_mods = true } }
    end
    if hud_trigger_key ~= "RIGHT" then
      specs["right"] = { keys = "RIGHT", fn = function() hud_step(1) end, opts = { ignore_mods = true, repeating = true } }
    end
    if hud_trigger_key ~= "LEFT" then
      specs["left"] = { keys = "LEFT", fn = function() hud_step(-1) end, opts = { ignore_mods = true, repeating = true } }
    end
    if hud_reverse_chord and shortcut ~= default then
      specs["rev"] = { keys = hud_reverse_chord, fn = function() hud_step(-1) end, opts = { repeating = true } }
    end
    for id, spec in pairs(specs) do
      if not hud_bind_alive(hud_temp_binds[id]) then
        hud_temp_binds[id] = hl.bind(spec.keys, spec.fn, spec.opts)
      end
      if hud_bind_alive(hud_temp_binds[id]) then
        hud_temp_binds[id]:set_enabled(true)
      end
    end
  else
    for _, kb in pairs(hud_temp_binds) do
      if hud_bind_alive(kb) then
        kb:set_enabled(false)
      end
    end
  end
end

hud_step = function(delta)
  local focused = hl.get_active_window()
  local address = focused and focused.address or "-"
  if not address:match("^0x[0-9a-fA-F]+$") then address = "-" end
  local monitor = hl.get_active_monitor()
  local mon_name = monitor and monitor.name or "-"
  if not mon_name:match("^[%w_.:-]+$") then mon_name = "-" end
  if not hud_active then
    dismiss_wheely()
    hud_active = true
    hud_session = hud_session + 1
    hud_set_temp_binds(true)
  end
  hl.exec_cmd(string.format("omagami --hud-step %d %s %s %d", delta, address, mon_name, hud_session))
end

hud_commit = function()
  if not hud_active then return end
  hud_active = false
  local sid = hud_session
  hud_set_temp_binds(false)
  hl.exec_cmd(string.format("omagami --hud-commit %d", sid))
end

hud_cancel = function()
  if not hud_active then return end
  hud_active = false
  local sid = hud_session
  hud_set_temp_binds(false)
  hl.exec_cmd(string.format("omagami --hud-cancel %d", sid))
end

hl.on("layer.opened", function(layer)
  if layer and layer.namespace == "omagami-hud" then
    hud_opened_session = hud_session
  end
end)

hl.on("layer.closed", function(layer)
  if layer and layer.namespace == "omagami-hud" and hud_active
      and (hud_opened_session == 0 or hud_opened_session == hud_session) then
    hud_active = false
    hud_set_temp_binds(false)
  end
end)

local function open_search()
  dismiss_wheely()
  o.omagami_raise()
  hl.exec_cmd("omagami --search")
end

if shortcut == default then
  o.rebind(chord, "Omagami", function() hud_step(1) end, { repeating = true })
  if hud_reverse_chord then
    o.rebind(hud_reverse_chord, "Omagami (previous)", function() hud_step(-1) end, { repeating = true })
  end
else
  o.bind(chord, "Omagami", function() hud_step(1) end, { repeating = true })
end

o.exec_on_start("omagami --hud-daemon")
-- The app itself, loaded hidden, so the first open from the bar is instant.
o.exec_on_start("omagami --background")
-- The snap layouts dropdown, also hidden and warm, so the titlebar button
-- opens it at once.
if not stock_tiling then o.exec_on_start("omagami --snap-warm") end

if search_shortcut and search_chord then
  o.bind(search_chord, "Omagami Search", open_search)
end

if spotlight_shortcut and spotlight_chord then
  o.bind(spotlight_chord, "Omagami Spotlight", { panel = "omagami.spotlight" })
end

-- Hyprland draws the border, outside the window like every other one's, so a
-- wider border grows outward instead of eating into the app.
o.window("^omagami$", {
  float = true,
  pin = true,
  center = true,
  no_anim = true,
  no_blur = false,
})

local baseline_rounding = tonumber(hl.get_config("decoration.rounding"))
local baseline_border_size = tonumber(hl.get_config("general.border_size"))
local custom_rounding_applied = false
local custom_border_applied = false
local last_app_glass_rule_count = 0

local function parse_json_string_array(raw, key)
  local arr_body = raw:match('"' .. key .. '"%s*:%s*%[(.-)%]')
  local out = {}
  if not arr_body then return out end
  for item in arr_body:gmatch('"([^"]+)"') do
    local unescaped = item:gsub('\\"', '"'):gsub('\\\\', '\\')
    if #unescaped > 0 and unescaped ~= "omagami" and unescaped ~= "omagami-snap-popup" then
      out[#out + 1] = unescaped
    end
  end
  return out
end

local function escape_regex(s)
  return (s:gsub("([\\^$.|?*+()%[%]{}])", "\\%1"))
end

function o.omagami_clear_app_opaque(app_id)
  if not app_id or app_id == "" then return end
  for _, w in ipairs(hl.get_windows()) do
    local matched = false
    if app_id == "@terminals" then
      matched = o.has_tag(w, "terminal") or w.class == "org.omarchy.agent"
    elseif app_id == "*" then
      matched = w.class ~= "omagami" and w.class ~= "omagami-snap-popup"
    else
      matched = (w.class == app_id)
    end
    if matched and w.address then
      hl.dispatch(hl.dsp.window.tag({
        window = "address:" .. w.address,
        tag = "-omagami-glass-off",
      }))
      hl.dispatch(hl.dsp.window.set_prop({
        window = "address:" .. w.address,
        prop = "opaque",
        value = "false",
      }))
    end
  end
end

function o.omagami_toggle_window_glass()
  local raw_settings = read(preferences .. "settings.json")
  local glass = read(preferences .. "glass"):match("^%s*(.-)%s*$") ~= "off"
  if raw_settings:match('"glass"%s*:%s*false') then glass = false end
  local window_toggle = raw_settings:match('"glassWindowToggle"%s*:%s*false') == nil
  if not glass or not window_toggle then
    hl.exec_cmd("omarchy-hyprland-window-transparency-toggle")
    return
  end

  local win = hl.get_active_window()
  if not win or not win.address or win.class == "omagami" or win.class == "omagami-snap-popup" then
    return
  end

  local target = "address:" .. win.address
  local system_blur = raw_settings:match('"systemBlur"%s*:%s*true') ~= nil
  local glass_terminals = raw_settings:match('"glassTerminals"%s*:%s*false') == nil
  local glass_apps = parse_json_string_array(raw_settings, "glassApps")

  local default_on = system_blur
  if not default_on and glass_terminals and (o.has_tag(win, "terminal") or win.class == "org.omarchy.agent") then
    default_on = true
  end
  if not default_on then
    for _, app_id in ipairs(glass_apps) do
      if app_id == win.class or (app_id == "@terminals" and (o.has_tag(win, "terminal") or win.class == "org.omarchy.agent")) then
        default_on = true
        break
      end
    end
  end

  local currently_glassy
  if o.has_tag(win, "omagami-glass-on") then
    currently_glassy = true
  elseif o.has_tag(win, "omagami-glass-off") then
    currently_glassy = false
  else
    currently_glassy = default_on
  end

  if currently_glassy then
    hl.dispatch(hl.dsp.window.tag({ window = target, tag = "-omagami-glass-on" }))
    hl.dispatch(hl.dsp.window.tag({ window = target, tag = "-transparent" }))
    hl.dispatch(hl.dsp.window.tag({ window = target, tag = "+omagami-glass-off" }))
    hl.dispatch(hl.dsp.window.set_prop({ window = target, prop = "opaque", value = "false" }))
  else
    hl.dispatch(hl.dsp.window.tag({ window = target, tag = "-omagami-glass-off" }))
    hl.dispatch(hl.dsp.window.tag({ window = target, tag = "+omagami-glass-on" }))
    hl.dispatch(hl.dsp.window.set_prop({ window = target, prop = "opaque", value = "false" }))
  end
end

o.rebind("SUPER + BACKSPACE", "Toggle window frosted glass", o.omagami_toggle_window_glass)

function o.omagami_apply_glass()
  local raw_settings = read(preferences .. "settings.json")
  local glass = read(preferences .. "glass"):match("^%s*(.-)%s*$") ~= "off"
  if raw_settings:match('"glass"%s*:%s*false') then glass = false end
  local system_blur = raw_settings:match('"systemBlur"%s*:%s*true') ~= nil
  local glass_terminals = raw_settings:match('"glassTerminals"%s*:%s*false') == nil
  local window_toggle = raw_settings:match('"glassWindowToggle"%s*:%s*false') == nil
  local glass_apps = parse_json_string_array(raw_settings, "glassApps")
  local opacity_pct = tonumber(raw_settings:match('"glassOpacity"%s*:%s*(%d+)')) or 78
  local strength = tonumber(raw_settings:match('"blurStrength"%s*:%s*(%d+)'))
    or tonumber(read(preferences .. "blur-strength"):match("%d+")) or 50
  local vibrancy_pct = tonumber(raw_settings:match('"blurVibrancy"%s*:%s*(%d+)')) or 35
  local brightness_pct = tonumber(raw_settings:match('"blurBrightness"%s*:%s*(%d+)')) or 85
  local noise_pct = tonumber(raw_settings:match('"blurNoise"%s*:%s*(%d+)')) or 1
  local corner_strength = tonumber(raw_settings:match('"cornerStrength"%s*:%s*(-?%d+)'))
  local border_strength = tonumber(raw_settings:match('"borderStrength"%s*:%s*(-?%d+)'))

  opacity_pct = math.max(15, math.min(100, opacity_pct))
  strength = math.max(0, math.min(100, strength))
  vibrancy_pct = math.max(0, math.min(100, vibrancy_pct))
  brightness_pct = math.max(40, math.min(140, brightness_pct))
  noise_pct = math.max(0, math.min(10, noise_pct))

  if corner_strength ~= nil and corner_strength >= 0 then
    local clamped = math.max(0, math.min(24, math.floor(corner_strength + 0.5)))
    hl.config({ decoration = { rounding = clamped } })
    custom_rounding_applied = true
  elseif custom_rounding_applied and baseline_rounding ~= nil then
    hl.config({ decoration = { rounding = baseline_rounding } })
    custom_rounding_applied = false
  end

  if border_strength ~= nil and border_strength >= 0 then
    local clamped = math.max(0, math.min(8, math.floor(border_strength + 0.5)))
    hl.config({ general = { border_size = clamped } })
    custom_border_applied = true
  elseif custom_border_applied and baseline_border_size ~= nil then
    hl.config({ general = { border_size = baseline_border_size } })
    custom_border_applied = false
  end

  local blur_on = glass and strength > 0
  local blur_size = math.max(1, math.floor(1 + strength * 0.19 + 0.5))
  local blur_passes = math.max(1, math.min(5, math.floor(1 + strength * 0.04 + 0.5)))
  local vibrancy = vibrancy_pct / 100.0
  local brightness = brightness_pct / 100.0
  local noise = noise_pct / 100.0
  local app_alpha = opacity_pct / 100.0
  local app_opacity = string.format("%.2f override %.2f override", app_alpha, app_alpha)

  -- Only enable & tune global Hyprland blur when Omagami's frosted glass is active;
  -- turning Omagami glass off leaves global blur intact for Wheely, dock, and glassy bars.
  if blur_on then
    hl.config({
      decoration = {
        blur = {
          enabled = true,
          size = blur_size,
          passes = blur_passes,
          new_optimizations = true,
          xray = false,
          contrast = 1.0,
          brightness = brightness,
          noise = noise,
          vibrancy = vibrancy,
          vibrancy_darkness = vibrancy,
          popups = true,
        },
      },
    })
  end

  -- Register default-opaque rule first so subsequent per-app glass rules override it cleanly.
  if glass and not system_blur then
    hl.window_rule({
      name = "omagami-default-app-opaque",
      enabled = true,
      match = { class = ".*" },
      opacity = "1.00 override 1.00 override",
      no_blur = true,
    })
  else
    hl.window_rule({
      name = "omagami-default-app-opaque",
      enabled = false,
      match = { class = ".*" },
    })
  end

  if glass and system_blur then
    hl.window_rule({
      name = "omagami-system-glass",
      enabled = true,
      match = { class = ".*" },
      opacity = app_opacity,
      no_blur = not blur_on,
    })
  else
    hl.window_rule({
      name = "omagami-system-glass",
      enabled = false,
      match = { class = ".*" },
    })
  end

  -- Agent & Terminals follow Omagami blur and glass settings when enabled under Frosted glass.
  if glass and not system_blur and glass_terminals then
    hl.window_rule({
      name = "omagami-terminals-glass",
      enabled = true,
      match = { tag = "terminal" },
      opacity = app_opacity,
      no_blur = not blur_on,
      opaque = false,
    })
    hl.window_rule({
      name = "omagami-agent-glass",
      enabled = true,
      match = { class = "^org\\.omarchy\\.agent$" },
      opacity = app_opacity,
      no_blur = not blur_on,
      opaque = false,
    })
  else
    hl.window_rule({
      name = "omagami-terminals-glass",
      enabled = false,
      match = { tag = "terminal" },
    })
    hl.window_rule({
      name = "omagami-agent-glass",
      enabled = false,
      match = { class = "^org\\.omarchy\\.agent$" },
    })
  end

  -- Per-app opt-in glass rules (off by default unless stated in glassApps).
  local active_app_rules = 0
  if glass and not system_blur then
    for _, app_id in ipairs(glass_apps) do
      if app_id ~= "@terminals" then
        active_app_rules = active_app_rules + 1
        hl.window_rule({
          name = "omagami-app-glass-" .. active_app_rules,
          enabled = true,
          match = { class = "^" .. escape_regex(app_id) .. "$" },
          opacity = app_opacity,
          no_blur = not blur_on,
          opaque = false,
        })
      end
    end
  end

  for i = active_app_rules + 1, last_app_glass_rule_count do
    hl.window_rule({
      name = "omagami-app-glass-" .. i,
      enabled = false,
      match = { class = "^$" },
    })
  end
  if active_app_rules > last_app_glass_rule_count then
    last_app_glass_rule_count = active_app_rules
  end

  -- Per-window Frosted glass toggle (Super + Backspace) overrides defaults cleanly.
  if glass and window_toggle then
    hl.window_rule({
      name = "omagami-tagged-glass",
      enabled = true,
      match = { tag = "omagami-glass-on" },
      opacity = app_opacity,
      no_blur = not blur_on,
      opaque = false,
    })
    hl.window_rule({
      name = "omagami-tagged-opaque",
      enabled = true,
      match = { tag = "omagami-glass-off" },
      opacity = "1.00 override 1.00 override",
      no_blur = true,
    })
  else
    hl.window_rule({
      name = "omagami-tagged-glass",
      enabled = false,
      match = { tag = "omagami-glass-on" },
    })
    hl.window_rule({
      name = "omagami-tagged-opaque",
      enabled = false,
      match = { tag = "omagami-glass-off" },
    })
  end

  hl.window_rule({
    name = "omagami-glass",
    match = { class = "^omagami$" },
    opacity = "1.00 override 1.00 override",
    no_blur = not blur_on,
  })
  hl.layer_rule({
    name = "omagami-bar-plain",
    match = { namespace = "^omagami-bar$" },
    blur = false,
    no_anim = true,
    animation = "none",
  })
  hl.layer_rule({
    name = "omagami-bar-glass",
    match = { namespace = "^omagami-bar-blur$" },
    blur = blur_on,
    ignore_alpha = 0.05,
    no_anim = true,
    animation = "none",
  })
  hl.layer_rule({
    name = "omagami-bar-drag-ghost",
    match = { namespace = "^omagami-bar-drag-ghost$" },
    blur = false,
    no_anim = true,
    animation = "none",
  })
  -- Launcher & App Grid: scrim-alpha = 0.0 + ignore_alpha = 0.12 blurs ONLY the card, never around it.
  hl.layer_rule({
    name = "omagami-launcher-glass",
    match = { namespace = "^(omarchy-menu|omarchy-dock-apps|omagami-spotlight)$" },
    blur = blur_on,
    ignore_alpha = 0.12,
    no_anim = true,
    animation = "none",
  })
  hl.layer_rule({
    name = "omagami-shell-glass",
    match = { namespace = "^(omarchy-dock|omarchy-notifications|omarchy-osd|omarchy-polkit|omarchy-reminders|omarchy-clipboard|omarchy-emojis|omarchy-image-selector|omarchy-keyboard-panel|omarchy-network-qr)$" },
    blur = blur_on,
    ignore_alpha = 0.12,
    no_anim = true,
    animation = "none",
  })
  hl.layer_rule({
    name = "omagami-snap-glass",
    match = { namespace = "^omagami-snap-dropdown$" },
    blur = blur_on,
    ignore_alpha = 0.12,
    no_anim = true,
  })
  hl.layer_rule({
    name = "omagami-hud-glass",
    match = { namespace = "^omagami-hud$" },
    blur = blur_on,
    ignore_alpha = 0.08,
    no_anim = true,
    animation = "none",
  })
end

local function floating_workspace(id)
  if not id or id < 1 then return false end
  local override = read(layouts .. id .. ".lua"):match('mode = "([a-z]+)"')
  local default_mode = read(layouts .. "default.lua"):match('default = "([a-z]+)"')
  return (override or default_mode) == "floating"
end

local function css_gap_value(value)
  if type(value) == "number" then return value end
  if type(value) == "table" then return tonumber(value.top or value.left or value[1]) end
  if type(value) == "string" then return tonumber(value:match("^%s*(%d+)")) end
  return nil
end

local baseline
local active_snap
local baseline_no_warps
local active_no_warps
local warping_focus = false

local function saved_gap_for(id)
  id = tonumber(id)
  if not id or id < 1 then return nil end
  local saved = tonumber(read(preferences .. "snap-gap-" .. id))
  if saved then
    return math.floor(math.max(0, math.min(32, saved)))
  end
  return nil
end

local function gap_for(id)
  local saved = saved_gap_for(id)
  if saved ~= nil then return saved end
  local live = css_gap_value(hl.get_config("general.gaps_in"))
  return math.floor(math.max(0, math.min(32, live or 8)))
end

function o.omagami_edge_snap()
  if stock_tiling then return end
  local ws = hl.get_active_workspace()
  local is_floating = ws and floating_workspace(ws.id) or false
  if ws and ws.id and o.omagami_sync_workspace_gap then
    o.omagami_sync_workspace_gap(ws.id, false)
  end
  if not baseline then
    baseline = {
      enabled = hl.get_config("general.snap.enabled") == true,
      monitor_gap = hl.get_config("general.snap.monitor_gap") or 10,
      window_gap = hl.get_config("general.snap.window_gap") or 10,
      respect_gaps = hl.get_config("general.snap.respect_gaps") == true,
    }
  end
  if baseline_no_warps == nil then
    baseline_no_warps = hl.get_config("cursor.no_warps") == true
  end

  local target = baseline
  if is_floating then
    local gap = gap_for(ws.id)
    local capture = math.max(10, gap)
    target = { enabled = tonumber(read(preferences .. "edge-snap-" .. ws.id)) ~= 0,
               monitor_gap = capture, window_gap = capture, respect_gaps = true }
  end
  local signature = tostring(target.enabled) .. ":" .. target.monitor_gap .. ":" .. target.window_gap
    .. ":" .. tostring(target.respect_gaps)
  if signature ~= active_snap then
    active_snap = signature
    hl.config({ general = { snap = target } })
  end

  if not warping_focus then
    local want_no_warps = is_floating and true or baseline_no_warps
    if want_no_warps ~= active_no_warps then
      active_no_warps = want_no_warps
      hl.config({ cursor = { no_warps = want_no_warps } })
    end
  end
end

hl.on("workspace.active", o.omagami_edge_snap)
hl.on("monitor.focused", o.omagami_edge_snap)
local drag_events_bound = false
local function bind_edge_drag_events()
  if stock_tiling then return end
  if hl.plugin.omagami and hl.plugin.omagami.set_monitor_zones and o.omagami_sync_monitor_zones then
    o.omagami_sync_monitor_zones()
  end
  if drag_events_bound then return end
  if not (hl.plugin.omagami and hl.plugin.omagami.set_snap_preview) then return end
  if hl.plugin.omagami.sync_drag_events then
    hl.plugin.omagami.sync_drag_events()
  end
  hl.on("omagami.drag_motion", o.omagami_edge_drag_motion)
  hl.on("omagami.drag_end", o.omagami_edge_drag_end)
  drag_events_bound = true
end

local last_primary_applied = nil
local function apply_primary_monitor(should_focus)
  local primary = read(preferences .. "primary-monitor"):match("^%s*([%w_.:-]+)%s*$")
  if not primary then return end
  if primary ~= last_primary_applied and o.cmd_present and o.cmd_present("xrandr") then
    last_primary_applied = primary
    hl.exec_cmd("xrandr --output " .. primary .. " --primary")
  end
  if should_focus then
    pcall(hl.dispatch, hl.dsp.focus({ monitor = primary }))
  end
end

hl.on("config.reloaded", function()
  baseline, active_snap = nil, nil
  baseline_no_warps, active_no_warps = nil, nil
  o.omagami_apply_glass()
  if o.omagami_sync_all_workspace_gaps then o.omagami_sync_all_workspace_gaps() end
  o.omagami_edge_snap()
  o.omagami_refresh_edge_tile()
  bind_edge_drag_events()
  apply_primary_monitor(false)
  hl.exec_cmd("omagami --hud-cancel 0")
  hl.exec_cmd("omagami --hud-daemon")
end)
hl.on("hyprland.start", function()
  o.omagami_apply_glass()
  if o.omagami_sync_all_workspace_gaps then o.omagami_sync_all_workspace_gaps() end
  o.omagami_edge_snap()
  o.omagami_refresh_edge_tile()
  bind_edge_drag_events()
  apply_primary_monitor(true)
end)
hl.on("monitor.added", function() if o.omagami_sync_monitor_zones then o.omagami_sync_monitor_zones() end end)
hl.on("monitor.removed", function() if o.omagami_sync_monitor_zones then o.omagami_sync_monitor_zones() end end)
hl.on("monitor.layout_changed", function() if o.omagami_sync_monitor_zones then o.omagami_sync_monitor_zones() end end)

local fitted = {}
local edge_snapped = {}
local snapped_slots = {}
local last_usable = {}
local edge_tile_enabled = true
local preview_accent = { 0.48, 0.64, 0.97 }

local function read_theme_accent()
  local file = io.open(state .. "/omarchy/current/theme/colors.toml", "r")
  if not file then return end
  local content = file:read(16384) or ""
  file:close()
  local hex = content:match('\n%s*accent%s*=%s*["\']?#([0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F])')
    or content:match('^%s*accent%s*=%s*["\']?#([0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F])')
  if not hex then return end
  preview_accent = {
    tonumber(hex:sub(1, 2), 16) / 255,
    tonumber(hex:sub(3, 4), 16) / 255,
    tonumber(hex:sub(5, 6), 16) / 255,
  }
end

function o.omagami_refresh_edge_tile()
  edge_tile_enabled = read(preferences .. "edge-tile"):match("^%s*(.-)%s*$") ~= "off"
  read_theme_accent()
  if not edge_tile_enabled and hl.plugin.omagami and hl.plugin.omagami.clear_snap_preview then
    hl.plugin.omagami.clear_snap_preview()
  end
end

local function titlebar_height_for(window)
  local bar_height = tonumber(hl.get_config("plugin.hyprbars.bar_height")) or 30
  return hl.plugin.hyprbars and o.has_tag(window, "omarchy-titlebar") and bar_height or 0
end

local function window_decoration_extents(window)
  if window and window.address and hl.plugin.omagami and hl.plugin.omagami.window_extents then
    local l, t, r, b = hl.plugin.omagami.window_extents(window.address)
    if l and t and r and b then
      return l, t, r, b
    end
  end
  local border = tonumber(hl.get_config("general.border_size")) or 0
  local titlebar = titlebar_height_for(window)
  return border, titlebar + border, border, border
end

local function snap_geometry(window, monitor, ws, column, row, columns, rows, span)
  if type(columns) ~= "number" or type(rows) ~= "number" or type(span) ~= "number"
      or columns < 1 or rows < 1 or span < 1 then return nil end
  local scale = monitor.scale and monitor.scale > 0 and monitor.scale or 1
  local width = math.floor((monitor.width or 1920) / scale + 0.5)
  local height = math.floor((monitor.height or 1080) / scale + 0.5)
  if (monitor.transform or 0) % 2 == 1 then width, height = height, width end
  local reserved = monitor.reserved or {}
  local left, top = reserved.left or 0, reserved.top or 0
  local usable_w = width - left - (reserved.right or 0)
  local usable_h = height - top - (reserved.bottom or 0)
  local gap = gap_for(ws.id)

  -- Apply uniform gap on all outer edges (left, right, top, bottom) and inner dividers.
  local avail_w = usable_w - gap * (columns + 1)
  local avail_h = usable_h - gap * (rows + 1)
  local origin_x = (monitor.x or 0) + left
  local origin_y = (monitor.y or 0) + top

  local frame_left = origin_x + gap + math.floor(avail_w * column / columns) + gap * column
  local frame_right = origin_x + gap + math.floor(avail_w * (column + span) / columns) + gap * (column + span - 1)
  local frame_top = origin_y + gap + math.floor(avail_h * row / rows) + gap * row
  local frame_bottom = origin_y + gap + math.floor(avail_h * (row + 1) / rows) + gap * row

  local ext_l, ext_t, ext_r, ext_b = window_decoration_extents(window)
  local inner_width = (frame_right - frame_left) - ext_l - ext_r
  local inner_height = (frame_bottom - frame_top) - ext_t - ext_b
  if not (inner_width >= 50 and inner_height >= 50) then return nil end

  return {
    x = frame_left + ext_l,
    y = frame_top + ext_t,
    width = inner_width,
    height = inner_height,
    frame_x = frame_left,
    frame_y = frame_top,
    frame_width = frame_right - frame_left,
    frame_height = frame_bottom - frame_top,
    titlebar = ext_t,
  }
end

local function apply_window_geom(window, x, y, width, height)
  if window.floating and hl.plugin.omagami and hl.plugin.omagami.set_window_geom then
    if hl.plugin.omagami.set_window_geom(window.address, x, y, width, height) then
      return
    end
  end
  hl.dispatch(hl.dsp.window.resize({ x = width, y = height, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, relative = false, window = window }))
end

local function place_snapped_window(window, geometry)
  if window.fullscreen == 1 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = window }))
  end
  fitted[window.address] = nil
  if not window.floating then
    hl.dispatch(hl.dsp.window.float({ action = "on", window = window }))
    hl.dispatch(hl.dsp.window.resize({ x = geometry.width, y = geometry.height, relative = false, window = window }))
    hl.dispatch(hl.dsp.window.move({ x = geometry.x, y = geometry.y, relative = false, window = window }))
    return
  end
  apply_window_geom(window, geometry.x, geometry.y, geometry.width, geometry.height)
end

local function snap_companions(address, ws_id)
  local companions = {}
  for _, candidate in ipairs(hl.get_windows()) do
    if candidate.address ~= address
        and candidate.workspace and candidate.workspace.id == ws_id
        and candidate.mapped ~= false and not candidate.hidden and not candidate.pinned
        and candidate.floating
        and candidate.class ~= "omagami" and candidate.class ~= "omagami-snap-popup"
        and (candidate.fullscreen or 0) <= 1 then
      companions[#companions + 1] = candidate
    end
  end
  table.sort(companions, function(left, right)
    local left_rank = left.focus_history_id or 999999
    local right_rank = right.focus_history_id or 999999
    if left_rank ~= right_rank then return left_rank < right_rank end
    return (left.address or "") < (right.address or "")
  end)
  return companions
end

local function valid_remaining_slots(remaining_slots, columns, rows)
  if type(remaining_slots) ~= "table" then return {} end
  local slots = {}
  for _, slot in ipairs(remaining_slots) do
    if #slots >= 6 then break end
    if type(slot) == "table" then
      local c, r, s = tonumber(slot[1]), tonumber(slot[2]), tonumber(slot[3])
      if c and r and s and c >= 0 and r >= 0 and r < rows and s >= 1 and c + s <= columns then
        slots[#slots + 1] = { c, r, s }
      end
    end
  end
  return slots
end

-- Match the most recent companions to the remaining slots with the least movement,
-- so already-arranged windows keep their places when another window swaps in.
local function assign_companions(companions, slots, monitor, ws, columns, rows)
  local count = math.min(#companions, #slots)
  if count == 0 then return {} end

  local geometries, costs = {}, {}
  for i = 1, count do
    local win = companions[i]
    local wx = win.at and win.size and (win.at.x + win.size.x * 0.5) or nil
    local wy = win.at and win.size and (win.at.y + win.size.y * 0.5) or nil
    geometries[i], costs[i] = {}, {}
    for j = 1, count do
      local slot = slots[j]
      local geom = snap_geometry(win, monitor, ws, slot[1], slot[2], columns, rows, slot[3])
      geometries[i][j] = geom
      if geom and wx and wy then
        local dx = wx - (geom.x + geom.width * 0.5)
        local dy = wy - (geom.y + geom.height * 0.5)
        costs[i][j] = dx * dx + dy * dy
      else
        costs[i][j] = 0
      end
    end
  end

  local best_perm, best_cost
  local used, current = {}, {}
  local function search(depth, total)
    if best_cost and total >= best_cost then return end
    if depth > count then
      best_cost = total
      best_perm = {}
      for i = 1, count do best_perm[i] = current[i] end
      return
    end
    for j = 1, count do
      if not used[j] then
        used[j] = true
        current[depth] = j
        search(depth + 1, total + costs[depth][j])
        used[j] = false
      end
    end
  end
  search(1, 0)

  local placements = {}
  if not best_perm then return placements end
  for i = 1, count do
    local slot_idx = best_perm[i]
    local geom = geometries[i][slot_idx]
    if geom then
      placements[#placements + 1] = { window = companions[i], geometry = geom, slot = slots[slot_idx] }
    end
  end
  return placements
end

function o.omagami_snap(address, column, row, columns, rows, span, remaining_slots)
  if type(address) ~= "string" then return false end
  local window = hl.get_window("address:" .. address)
  local ws = window and window.workspace
  local monitor = window and window.monitor
  if not monitor or not ws or (not window.floating and not floating_workspace(ws.id))
      or (window.fullscreen or 0) > 1 then return false end

  local geometry = snap_geometry(window, monitor, ws, column, row, columns, rows, span)
  if not geometry then return false end

  local slots = valid_remaining_slots(remaining_slots, columns, rows)
  local placements = #slots > 0 and assign_companions(snap_companions(address, ws.id), slots, monitor, ws, columns, rows) or {}
  for i = #placements, 1, -1 do
    local p = placements[i]
    edge_snapped[p.window.address] = nil
    place_snapped_window(p.window, p.geometry)
    if p.slot then
      snapped_slots[p.window.address] = {
        ws_id = ws.id,
        column = p.slot[1],
        row = p.slot[2],
        columns = columns,
        rows = rows,
        span = p.slot[3],
        frame = p.geometry,
      }
    else
      snapped_slots[p.window.address] = nil
    end
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = p.window }))
  end

  edge_snapped[window.address] = nil
  place_snapped_window(window, geometry)
  snapped_slots[window.address] = {
    ws_id = ws.id,
    column = column,
    row = row,
    columns = columns,
    rows = rows,
    span = span,
    frame = geometry,
  }
  hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
  hl.dispatch(hl.dsp.focus({ window = window }))
  return true, geometry
end

function o.omagami_sync_workspace_gap(ws_id, refit_snapped)
  ws_id = tonumber(ws_id)
  if not ws_id or ws_id < 1 then return end
  local saved = saved_gap_for(ws_id)
  if saved ~= nil then
    hl.workspace_rule({
      workspace = tostring(ws_id),
      gaps_in = math.floor(saved / 2),
      gaps_out = saved,
    })
  end
  if refit_snapped then
    local ok_w, windows = pcall(hl.get_windows)
    if ok_w and type(windows) == "table" then
      for _, win in ipairs(windows) do
        if win.floating and win.workspace and win.workspace.id == ws_id and win.monitor then
          local slot = snapped_slots[win.address]
          if slot and slot.ws_id == ws_id then
            local geom = snap_geometry(win, win.monitor, win.workspace,
              slot.column, slot.row, slot.columns, slot.rows, slot.span)
            if geom then
              apply_window_geom(win, geom.x, geom.y, geom.width, geom.height)
              slot.frame = geom
              if fitted[win.address] then fitted[win.address].frame = geom end
              if edge_snapped[win.address] then edge_snapped[win.address].frame = geom end
            end
          end
        end
      end
    end
  end
end

function o.omagami_sync_all_workspace_gaps()
  local ok_ws, workspaces = pcall(hl.get_workspaces)
  if not ok_ws or type(workspaces) ~= "table" then return end
  for _, ws in ipairs(workspaces) do
    if ws.id and ws.id >= 1 then
      o.omagami_sync_workspace_gap(ws.id, false)
    end
  end
end

function o.omagami_tile_frame(address, tile_companions)
  if type(address) ~= "string" then return false end
  local window = hl.get_window("address:" .. address)
  local ws = window and window.workspace
  if not window or not ws or (ws.id or 0) < 1 or (window.fullscreen or 0) > 1 then
    return false
  end

  local gap = gap_for(ws.id)
  if gap > 0 or saved_gap_for(ws.id) ~= nil then
    hl.workspace_rule({
      workspace = tostring(ws.id),
      gaps_in = math.floor(gap / 2),
      gaps_out = gap,
    })
  end

  local function tile_one(win)
    if not win or not win.address then return end
    fitted[win.address] = nil
    edge_snapped[win.address] = nil
    snapped_slots[win.address] = nil
    if win.fullscreen == 1 then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = win }))
    end
    if o.has_tag(win, "omarchy-mode-floated") then
      hl.dispatch(hl.dsp.window.tag({ tag = "-omarchy-mode-floated", window = win }))
    end
    if win.floating then
      hl.dispatch(hl.dsp.window.float({ action = "off", window = win }))
    end
  end

  if tile_companions and floating_workspace(ws.id) then
    for _, companion in ipairs(snap_companions(address, ws.id)) do
      tile_one(companion)
    end
  end
  tile_one(window)
  hl.dispatch(hl.dsp.focus({ window = window }))
  return true
end

function o.omagami_fullscreen(address, mode)
  if type(address) ~= "string" then return false end
  local window = hl.get_window("address:" .. address)
  if not window then return false end
  edge_snapped[address] = nil

  if not window.floating or not window.workspace or not floating_workspace(window.workspace.id)
      or (window.fullscreen or 0) ~= 0 or not window.at or not window.size then
    fitted[address] = nil
    hl.dispatch(hl.dsp.window.fullscreen({ mode = mode or "maximized", action = "toggle", window = window }))
    return true
  end

  local previous = fitted[address]
  if previous then
    fitted[address] = nil
    local frame = previous.frame
    -- Some apps round size to content increments. Require the fitted position
    -- as well, so a window manually dragged away can be maximized again.
    if math.abs(window.at.x - frame.x) < 4 and math.abs(window.at.y - frame.y) < 4
        and math.abs(window.size.x - frame.width) < 24 and math.abs(window.size.y - frame.height) < 24 then
      snapped_slots[address] = nil
      apply_window_geom(window, previous.x, previous.y, previous.width, previous.height)
      return true
    end
  end

  local original = { x = window.at.x, y = window.at.y, width = window.size.x, height = window.size.y }
  local ok, frame = o.omagami_snap(address, 0, 0, 1, 1, 1)
  if ok then
    original.frame = frame
    fitted[address] = original
  end
  return ok
end

hl.on("window.close", function(window)
  if not window or not window.address then return end
  fitted[window.address] = nil
  edge_snapped[window.address] = nil
  snapped_slots[window.address] = nil
end)
hl.on("window.move_to_workspace", function(window)
  if not window or not window.address then return end
  fitted[window.address] = nil
  edge_snapped[window.address] = nil
  snapped_slots[window.address] = nil
end)

local function monitor_usable_rect(mon)
  local scale = mon.scale and mon.scale > 0 and mon.scale or 1
  local w = math.floor((mon.width or 1920) / scale + 0.5)
  local h = math.floor((mon.height or 1080) / scale + 0.5)
  if (mon.transform or 0) % 2 == 1 then w, h = h, w end
  local res = mon.reserved or {}
  local l, t, r, b = res.left or 0, res.top or 0, res.right or 0, res.bottom or 0
  return {
    x = (mon.x or 0) + l,
    y = (mon.y or 0) + t,
    w = math.max(1, w - l - r),
    h = math.max(1, h - t - b),
    left = l,
    top = t,
    right = r,
    bottom = b,
  }
end

local function snapshot_usable_areas()
  local ok, monitors = pcall(hl.get_monitors)
  if not ok or type(monitors) ~= "table" then return end
  for _, mon in ipairs(monitors) do
    if mon.name and not mon.disabled then
      last_usable[mon.name] = monitor_usable_rect(mon)
    end
  end
end

-- Dynamically shift/refit floating and snapped frames when the bar moves edges or resizes.
function o.omagami_compensate_bar(monitor_name)
  local ok_m, monitors = pcall(hl.get_monitors)
  local ok_w, windows = pcall(hl.get_windows)
  if not ok_m or type(monitors) ~= "table" or not ok_w or type(windows) ~= "table" then return end

  for _, mon in ipairs(monitors) do
    if mon.name and not mon.disabled and (not monitor_name or monitor_name == "" or mon.name == monitor_name) then
      local cur = monitor_usable_rect(mon)
      local prev = last_usable[mon.name]
      last_usable[mon.name] = cur

      local dx = prev and (cur.x - prev.x) or 0
      local dy = prev and (cur.y - prev.y) or 0
      local dw = prev and (cur.w - prev.w) or 0
      local dh = prev and (cur.h - prev.h) or 0

      if not prev or dx ~= 0 or dy ~= 0 or dw ~= 0 or dh ~= 0 then
        for _, win in ipairs(windows) do
          if win.floating
              and win.mapped ~= false
              and not win.hidden
              and (win.fullscreen or 0) == 0
              and win.class ~= "omagami"
              and win.class ~= "omagami-snap-popup"
              and win.monitor and win.monitor.name == mon.name
              and win.workspace and (win.workspace.id or 0) > 0
              and win.at and win.size then
            local slot = snapped_slots[win.address]
            local handled_snap = false
            if slot and slot.frame and slot.ws_id == win.workspace.id
                and math.abs(win.at.x - slot.frame.x) <= 24
                and math.abs(win.at.y - slot.frame.y) <= 24
                and math.abs(win.size.x - slot.frame.width) <= 28
                and math.abs(win.size.y - slot.frame.height) <= 28 then
              local next_geom = snap_geometry(win, mon, win.workspace, slot.column, slot.row, slot.columns, slot.rows, slot.span)
              if next_geom then
                apply_window_geom(win, next_geom.x, next_geom.y, next_geom.width, next_geom.height)
                slot.frame = next_geom
                if fitted[win.address] then fitted[win.address].frame = next_geom end
                if edge_snapped[win.address] then edge_snapped[win.address].frame = next_geom end
                handled_snap = true
              end
            else
              snapped_slots[win.address] = nil
            end

            if not handled_snap then
              local ext_l, ext_t, ext_r, ext_b = window_decoration_extents(win)
              local fx = win.at.x - ext_l
              local fy = win.at.y - ext_t
              local fw = win.size.x + ext_l + ext_r
              local fh = win.size.y + ext_t + ext_b

              local nfw = math.min(fw, math.max(120, cur.w))
              local nfh = math.min(fh, math.max(90, cur.h))
              local nfx = math.max(cur.x, math.min(cur.x + cur.w - nfw, fx + dx))
              local nfy = math.max(cur.y, math.min(cur.y + cur.h - nfh, fy + dy))

              local nx = math.floor(nfx + ext_l + 0.5)
              local ny = math.floor(nfy + ext_t + 0.5)
              local nw = math.floor(nfw - ext_l - ext_r + 0.5)
              local nh = math.floor(nfh - ext_t - ext_b + 0.5)
              if nw >= 80 and nh >= 60
                  and (math.abs(nx - win.at.x) >= 1 or math.abs(ny - win.at.y) >= 1
                       or math.abs(nw - win.size.x) >= 1 or math.abs(nh - win.size.y) >= 1) then
                apply_window_geom(win, nx, ny, nw, nh)
              end
            end
          end
        end
      end
    end
  end
  if o.omagami_sync_monitor_zones then
    o.omagami_sync_monitor_zones()
  end
end

snapshot_usable_areas()

local EDGE_CURSOR_ZONE = 3

local function monitor_bounds(mon)
  local scale = mon.scale and mon.scale > 0 and mon.scale or 1
  local width = math.floor((mon.width or 1920) / scale + 0.5)
  local height = math.floor((mon.height or 1080) / scale + 0.5)
  if (mon.transform or 0) % 2 == 1 then width, height = height, width end
  local reserved = mon.reserved or {}
  local x = mon.x or 0
  local y = mon.y or 0
  return {
    x = x,
    y = y,
    width = width,
    height = height,
    usable_left = x + (reserved.left or 0),
    usable_right = x + width - (reserved.right or 0),
    usable_top = y + (reserved.top or 0),
    usable_bottom = y + height - (reserved.bottom or 0),
  }
end

local function target_monitor_at(cx, cy, fallback)
  local monitors = hl.get_monitors() or {}
  local chosen = fallback
  local chosen_bounds = nil
  for _, mon in ipairs(monitors) do
    if not mon.disabled then
      local b = monitor_bounds(mon)
      if cx >= b.x and cx <= b.x + b.width and cy >= b.y and cy <= b.y + b.height then
        chosen = mon
        chosen_bounds = b
        break
      end
    end
  end
  if not chosen then return nil, nil end
  return chosen, chosen_bounds or monitor_bounds(chosen)
end

local function edge_drag_eligible(window)
  if stock_tiling then return false end
  if not edge_tile_enabled or not window or not window.floating or window.pinned then return false end
  if window.class == "omagami" or window.class == "omagami-snap-popup" then return false end
  if (window.fullscreen or 0) > 1 then return false end
  return true
end

local function detect_edge_half(window, cx, cy)
  if not edge_drag_eligible(window) then return nil end
  local mon, b = target_monitor_at(cx, cy, window.monitor)
  if not mon or not b then return nil end
  local ws = mon.active_workspace or window.workspace
  if not ws then return nil end

  local column = nil
  if cx <= b.usable_left + EDGE_CURSOR_ZONE then
    column = 0
  elseif cx >= b.usable_right - EDGE_CURSOR_ZONE then
    column = 1
  end
  return column, mon, ws, b
end

local function clear_edge_preview()
  if hl.plugin.omagami and hl.plugin.omagami.clear_snap_preview then
    hl.plugin.omagami.clear_snap_preview()
  end
end

function o.omagami_edge_drag_motion(window, cx, cy)
  local column, mon, ws = detect_edge_half(window, cx, cy)
  if not column then
    clear_edge_preview()
    return
  end
  local geometry = snap_geometry(window, mon, ws, column, 0, 2, 1, 1)
  if not geometry or not (hl.plugin.omagami and hl.plugin.omagami.set_snap_preview) then
    clear_edge_preview()
    return
  end
  local rounding = tonumber(hl.get_config("decoration.rounding")) or 0
  local animate = hl.get_config("animations.enabled") ~= false
  hl.plugin.omagami.set_snap_preview(
    mon.name,
    geometry.frame_x or geometry.x,
    geometry.frame_y or geometry.y,
    geometry.frame_width or geometry.width,
    geometry.frame_height or geometry.height,
    rounding,
    preview_accent[1],
    preview_accent[2],
    preview_accent[3],
    column,
    cy,
    animate
  )
end

function o.omagami_sync_monitor_zones()
  if not (hl.plugin.omagami and hl.plugin.omagami.set_monitor_zones) then return end
  local monitors = hl.get_monitors() or {}
  local active = {}
  for _, mon in ipairs(monitors) do
    if not mon.disabled then
      local b = monitor_bounds(mon)
      b.name = mon.name
      active[#active + 1] = b
    end
  end
  for i, b in ipairs(active) do
    local shared_left, shared_right = false, false
    for j, ob in ipairs(active) do
      if i ~= j and ob.y < b.y + b.height and ob.y + ob.height > b.y then
        if math.abs((ob.x + ob.width) - b.x) <= 2 then shared_left = true end
        if math.abs(ob.x - (b.x + b.width)) <= 2 then shared_right = true end
      end
    end
    b.shared_left = shared_left
    b.shared_right = shared_right
  end
  hl.plugin.omagami.set_monitor_zones(active)
end

function o.omagami_edge_drag_end(window, cx, cy, preview_active)
  clear_edge_preview()
  if not edge_drag_eligible(window) then return end
  local column, mon, ws, b = detect_edge_half(window, cx, cy)
  local address = window.address

  if preview_active and column then
    local prev = edge_snapped[address]
    local orig_w, orig_h
    if prev and prev.frame and window.size
        and math.abs(window.size.x - prev.frame.width) < 24
        and math.abs(window.size.y - prev.frame.height) < 24 then
      orig_w, orig_h = prev.width, prev.height
    elseif window.size and window.size.x >= 100 and window.size.y >= 100 then
      orig_w, orig_h = window.size.x, window.size.y
    end

    if window.workspace and ws and window.workspace.id ~= ws.id then
      hl.dispatch(hl.dsp.window.move({ workspace = ws.name, follow = false, window = window }))
    end
    local geometry = snap_geometry(window, mon, ws, column, 0, 2, 1, 1)
    if not geometry then return end

    place_snapped_window(window, geometry)
    snapped_slots[address] = {
      ws_id = ws.id,
      column = column,
      row = 0,
      columns = 2,
      rows = 1,
      span = 1,
      frame = geometry,
    }
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
    hl.dispatch(hl.dsp.focus({ window = window }))
    if orig_w and orig_h then
      edge_snapped[address] = { width = orig_w, height = orig_h, frame = geometry }
    else
      edge_snapped[address] = nil
    end
    return
  end

  local prev = edge_snapped[address]
  if not prev or not prev.frame or not b or not window.size or not window.at then return end
  if math.abs(window.size.x - prev.frame.width) >= 24 or math.abs(window.size.y - prev.frame.height) >= 24 then
    edge_snapped[address] = nil
    return
  end
  if math.abs(window.at.x - prev.frame.x) <= 12 and math.abs(window.at.y - prev.frame.y) <= 12 then
    return
  end

  edge_snapped[address] = nil
  snapped_slots[address] = nil
  local ext_l, ext_t, ext_r, ext_b = window_decoration_extents(window)
  local restore_w = math.min(prev.width, math.max(100, b.usable_right - b.usable_left - ext_l - ext_r))
  local restore_h = math.min(prev.height, math.max(100, b.usable_bottom - b.usable_top - ext_t - ext_b))
  local max_x = math.max(b.usable_left + ext_l, b.usable_right - ext_r - restore_w)
  local max_y = math.max(b.usable_top + ext_t, b.usable_bottom - ext_b - restore_h)
  local grab_ratio = window.size.x > 0
      and math.max(0.15, math.min(0.85, (cx - window.at.x) / window.size.x))
      or 0.5
  local target_x = math.floor(math.max(b.usable_left + ext_l, math.min(max_x, cx - restore_w * grab_ratio)))
  local target_y = math.floor(math.max(b.usable_top + ext_t, math.min(max_y, window.at.y)))

  apply_window_geom(window, target_x, target_y, restore_w, restore_h)
end

local function fullscreen_binding(mode)
  return function()
    local window = hl.get_active_window()
    if window then o.omagami_fullscreen(window.address, mode) end
  end
end

if not stock_tiling then
  o.rebind("SUPER + F", "Full screen", fullscreen_binding("fullscreen"))
  o.rebind("SUPER + ALT + F", "Full width", fullscreen_binding("maximized"))

  local function focus_arrow_binding(direction)
    return function()
      local ws = hl.get_active_workspace()
      if ws and floating_workspace(ws.id) and active_no_warps then
        warping_focus = true
        active_no_warps = false
        hl.config({ cursor = { no_warps = false } })
        local ok, err = pcall(hl.dispatch, hl.dsp.focus({ direction = direction }))
        warping_focus = false
        o.omagami_edge_snap()
        if not ok then error(err) end
        return
      end
      hl.dispatch(hl.dsp.focus({ direction = direction }))
    end
  end

  o.rebind("SUPER + LEFT", "Focus on left window", focus_arrow_binding("l"))
  o.rebind("SUPER + RIGHT", "Focus on right window", focus_arrow_binding("r"))
  o.rebind("SUPER + UP", "Focus on above window", focus_arrow_binding("u"))
  o.rebind("SUPER + DOWN", "Focus on below window", focus_arrow_binding("d"))
end

-- This optional module is built against the running compositor's headers.
local module_root = debug.getinfo(1, "S").source:match("^@(.*/)")
if module_root then
  local plugin_library = module_root .. "omagami-hyprland.so"
  local plugin_file = io.open(plugin_library, "rb")
  if plugin_file then
    plugin_file:close()
    pcall(hl.plugin.load, plugin_library)
  end
end

bind_edge_drag_events()

-- These values are filled in when Omarchy registers the titlebar buttons.
local snap_button

-- Smooth Fluent-style deceleration curve for window move/snap transitions.
hl.curve("omagamiSnap", { type = "bezier", points = { { 0.20, 0.90 }, { 0.28, 1.0 } } })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.8, bezier = "omagamiSnap" })

function o.omagami_titlebar_snap(address)
  if not snap_button or type(address) ~= "string" or not address:match("^0x[0-9a-fA-F]+$") then return end
  dismiss_wheely()
  local target = hl.get_window("address:" .. address)
  if not target or not target.monitor or not target.at or not target.size then return end

  local monitor = target.monitor
  if type(monitor.name) ~= "string" or not monitor.name:match("^[%w_.:-]+$") then return end
  local scale = monitor.scale and monitor.scale > 0 and monitor.scale or 1
  local reserved = monitor.reserved or {}
  local width = math.floor((monitor.width or 1920) / scale + 0.5)
  local height = math.floor((monitor.height or 1080) / scale + 0.5)
  if (monitor.transform or 0) % 2 == 1 then width, height = height, width end
  local top = (reserved.top or 0) + 6
  local bottom = height - (reserved.bottom or 0) - 6
  local menu_width, menu_height = 386, 224

  local padding = hl.get_config("plugin.hyprbars.bar_padding") or 10
  local spacing = hl.get_config("plugin.hyprbars.bar_button_padding") or 8
  local left_aligned = hl.get_config("plugin.hyprbars.bar_buttons_alignment") == "left"
  local offset = padding + snap_button.width_before + snap_button.count_before * spacing
  local button_offset = math.floor((left_aligned and offset + snap_button.size or -offset) + 0.5)
  local button_right = target.at.x - (monitor.x or 0) + button_offset + (left_aligned and 0 or target.size.x)
  local titlebar_bottom = target.at.y - (monitor.y or 0)
  local right = math.floor(math.max(1, math.min(width, button_right)) + 0.5)
  menu_width = math.floor(math.min(menu_width, right) + 0.5)
  local left_margin = math.floor(math.max(0, right - menu_width) + 0.5)
  local titlebar_height = math.floor((hl.get_config("plugin.hyprbars.bar_height") or 30) + 0.5)
  local y = titlebar_bottom + 2
  if y + menu_height > bottom then
    y = titlebar_bottom - titlebar_height - menu_height - 2
  end
  y = math.floor(math.max(top, math.min(bottom - menu_height, y)) + 0.5)

  if hl.plugin.omagami and hl.plugin.omagami.attach_snap_anchor then
    hl.plugin.omagami.attach_snap_anchor(address, button_offset, titlebar_height)
  end
  local animate = hl.get_config("animations.enabled") == false and 0 or 1
  hl.exec_cmd(string.format("omagami --snap-window %s %s %d %d %d %d %d %d",
    address, monitor.name, left_margin, y, button_offset, titlebar_height, animate, menu_width))
end

-- Stock tiling keeps Omarchy's own titlebar buttons.
if not stock_tiling then
  local workspace_modes = require("default.hypr.workspace-modes")
  local apply = workspace_modes.apply
  workspace_modes.apply = function(...)
    local load = hl.plugin.load
    local titlebars, add_button
    local function intercept()
      local plugin = hl.plugin.hyprbars
      if not plugin or plugin == titlebars or not plugin.add_button then return end
      titlebars, add_button = plugin, plugin.add_button
      local width_before, count_before = 0, 0
      plugin.add_button = function(button)
        if button.shape == "maximize" then
          button.action = [[hyprctl eval 'o.omagami_fullscreen("%WINDOW%")']]
        elseif type(button.action) == "string" and button.action:match("^omarchy%-hyprland%-window%-tile ") then
          snap_button = { width_before = width_before, count_before = count_before, size = button.size }
          button.action = [[hyprctl eval 'o.omagami_titlebar_snap("%WINDOW%")']]
        end
        local result = add_button(button)
        width_before = width_before + (button.size or 0)
        count_before = count_before + 1
        return result
      end
    end

    intercept()
    hl.plugin.load = function(...)
      local result = load(...)
      intercept()
      return result
    end
    local ok, error_message = pcall(apply, ...)
    hl.plugin.load = load
    if titlebars then
      titlebars.add_button = add_button
      -- The titlebar takes the window's own background, so bar and window read as
      -- one surface (Omarchy's default paints it in the lighter selection color).
      local theme = read(state .. "/omarchy/current/theme/colors.toml", 16384)
      local background = theme:match('\n%s*background%s*=%s*["\']?#(%x%x%x%x%x%x)')
        or theme:match('^%s*background%s*=%s*["\']?#(%x%x%x%x%x%x)')
      hl.config({
        plugin = { hyprbars = {
          on_double_click = [[hyprctl eval 'o.omagami_fullscreen("%WINDOW%")']],
          bar_color = background and ("rgb(" .. background .. ")") or nil,
        } },
      })
      hl.window_rule({ match = { class = "^omagami$" }, ["hyprbars:no_bar"] = true })
    end
    if not ok then error(error_message) end
  end
end
