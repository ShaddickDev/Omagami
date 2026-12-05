local home = os.getenv("HOME")
local config = os.getenv("XDG_CONFIG_HOME")
if not config or config == "" then config = home .. "/.config" end

local default = "Super+Tab"
local shortcut = default
local file = io.open(config .. "/omaview-workspaces/shortcut", "r")
if file then
  local candidate = (file:read(128) or ""):match("^%s*([%w+]+)%s*$")
  file:close()
  if candidate then
    local parts, seen = {}, {}
    local valid = true
    for part in candidate:gmatch("[^+]+") do parts[#parts + 1] = part end
    for i = 1, #parts - 1 do
      local mod = parts[i]
      if seen[mod] or not ({ Super = true, Ctrl = true, Alt = true, Shift = true })[mod] then valid = false end
      seen[mod] = true
    end
    local key = parts[#parts] or ""
    local function_key = tonumber(key:match("^F(%d+)$"))
    if valid and #parts >= 2 and #parts <= 5 and table.concat(parts, "+") == candidate
      and (key:match("^[A-Z0-9]$") or key == "Tab" or key == "Space"
        or (function_key and function_key >= 1 and function_key <= 24)) then
      shortcut = candidate
    end
  end
end

local chord = shortcut:upper():gsub("%+", " + ")
if shortcut == default then
  o.rebind(chord, "OmaView", { launch = "omaview-workspaces", focus = "^omaview-workspaces$" })
else
  o.bind(chord, "OmaView", { launch = "omaview-workspaces", focus = "^omaview-workspaces$" })
end

o.window("^omaview-workspaces$", {
  float = true,
  center = true,
  no_anim = true,
  border_size = 0,
  opaque = true,
  no_blur = false,
})

local state = os.getenv("XDG_STATE_HOME")
if not state or state == "" then state = home .. "/.local/state" end
local layouts = state .. "/omarchy/workspace-layouts/"
local preferences = config .. "/omaview-workspaces/"

local function read(path)
  local input = io.open(path, "r")
  if not input then return "" end
  local text = input:read(256) or ""
  input:close()
  return text
end

local function floating_workspace(id)
  if not id or id < 1 then return false end
  local override = read(layouts .. id .. ".lua"):match('mode = "([a-z]+)"')
  local default_mode = read(layouts .. "default.lua"):match('default = "([a-z]+)"')
  return (override or default_mode) == "floating"
end

local function gap_for(id)
  return math.floor(math.max(0, math.min(32, tonumber(read(preferences .. "snap-gap-" .. id)) or 8)))
end

local baseline
local active_snap
function o.omaview_edge_snap()
  local ws = hl.get_active_workspace()
  if not baseline then
    baseline = {
      enabled = hl.get_config("general.snap.enabled") == true,
      monitor_gap = hl.get_config("general.snap.monitor_gap") or 10,
      window_gap = hl.get_config("general.snap.window_gap") or 10,
    }
  end
  local target = baseline
  if ws and floating_workspace(ws.id) then
    local gap = gap_for(ws.id)
    target = { enabled = tonumber(read(preferences .. "edge-snap-" .. ws.id)) ~= 0,
               monitor_gap = gap, window_gap = gap }
  end
  local signature = tostring(target.enabled) .. ":" .. target.monitor_gap .. ":" .. target.window_gap
  if signature == active_snap then return end
  active_snap = signature
  hl.config({ general = { snap = target } })
end

hl.on("workspace.active", o.omaview_edge_snap)
hl.on("monitor.focused", o.omaview_edge_snap)
hl.on("config.reloaded", function()
  baseline, active_snap = nil, nil
  o.omaview_edge_snap()
end)
hl.on("hyprland.start", o.omaview_edge_snap)

function o.omaview_snap(address, column, row, columns, rows, span)
  local window = hl.get_window("address:" .. address)
  local ws = window and window.workspace
  local monitor = window and window.monitor
  if not monitor or not ws or not floating_workspace(ws.id)
      or (window.fullscreen or 0) ~= 0 then return false end

  local width = math.floor(monitor.width / monitor.scale)
  local height = math.floor(monitor.height / monitor.scale)
  if (monitor.transform or 0) % 2 == 1 then width, height = height, width end
  local reserved = monitor.reserved or {}
  local left, top = reserved.left or 0, reserved.top or 0
  width = width - left - (reserved.right or 0)
  height = height - top - (reserved.bottom or 0)
  local gap = gap_for(ws.id)
  local x = math.floor(width * column / columns)
  local y = math.floor(height * row / rows)
  local right = math.floor(width * (column + span) / columns)
  local bottom = math.floor(height * (row + 1) / rows)
  local titlebar = hl.plugin.hyprbars and o.has_tag(window, "omarchy-titlebar") and 30 or 0
  local inner_width = right - x - gap * 2
  local inner_height = bottom - y - gap * 2 - titlebar
  if inner_width < 50 or inner_height < 50 then return false end

  hl.dispatch(hl.dsp.window.float({ action = "on", window = window }))
  hl.dispatch(hl.dsp.window.resize({ x = inner_width, y = inner_height, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({
    x = (monitor.x or 0) + left + x + gap,
    y = (monitor.y or 0) + top + y + gap + titlebar,
    relative = false, window = window,
  }))
  hl.dispatch(hl.dsp.focus({ window = window }))
  return true
end
