local home = os.getenv("HOME")
local config = os.getenv("XDG_CONFIG_HOME")
if not config or config == "" then config = home .. "/.config" end

local default = "Super+Tab"
local shortcut = default
local file = io.open(config .. "/night-relay/shortcut", "r")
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
  o.rebind(chord, "Night Relay", { launch = "night-relay", focus = "^night-relay$" })
else
  o.bind(chord, "Night Relay", { launch = "night-relay", focus = "^night-relay$" })
end

o.window("^night-relay$", {
  float = true,
  center = true,
  no_anim = true,
  border_size = 0,
  opaque = true,
  no_blur = false,
})
