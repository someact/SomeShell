-- Helpers shared by every other file. Loaded first.

HOME = os.getenv("HOME")
CONFIG_HOME = os.getenv("XDG_CONFIG_HOME") or HOME .. "/.config"
HYPR_DIR = CONFIG_HOME .. "/hypr"
SOMESHELL_DIR = CONFIG_HOME .. "/someshell"
SCRIPTS = HYPR_DIR .. "/scripts"

JSON = require("lib.json")

function file_exists(path)
    local f = io.open(path, "r")
    if f then f:close() return true end
    return false
end

-- require() a module only when its file exists (machine-written files).
function require_optional(name)
    if package.searchpath(name, package.path) then
        require(name)
        return true
    end
    return false
end

-- The first of `names` found in $PATH, else the first name. Reads the
-- directories itself, so loading the config starts no process.
function first_available(names)
    for _, name in ipairs(names) do
        local cmd = name:match("^(%S+)")
        for dir in (os.getenv("PATH") or ""):gmatch("[^:]+") do
            if file_exists(dir .. "/" .. cmd) then return name end
        end
    end
    return names[1]
end

-- Case-insensitive: does `s` match any Lua pattern in `patterns`?
function matches_any(s, patterns)
    if s == nil or s == "" then return false end
    s = s:lower()
    for _, p in ipairs(patterns) do
        if s:find(p) then return true end
    end
    return false
end

-- Choices from the settings window (~/.config/someshell/hypr.json). It holds
-- only what was changed, so the defaults in these files cover the rest. A
-- broken file is ignored (SETTINGS_ERROR says why) instead of breaking Hyprland.
SETTINGS, SETTINGS_ERROR = JSON.read(SOMESHELL_DIR .. "/hypr.json")
if SETTINGS_ERROR == "missing" then SETTINGS_ERROR = nil end
if type(SETTINGS) ~= "table" then SETTINGS = {} end

-- setting("apps.terminal", "kitty"): the value at a dotted path, or `default`
-- when it is unset (an empty string counts as unset).
function setting(path, default)
    local v = SETTINGS
    for part in path:gmatch("[^.]+") do
        if type(v) ~= "table" then return default end
        v = v[part]
    end
    if v == nil or v == "" then return default end
    return v
end

-- Monitors from left to right (then top to bottom). Workspace numbers come in
-- groups of 10 per monitor in this order: the left one has 1-10, the next 11-20.
function monitors_in_order()
    local list = hl.get_monitors() or {}
    local function pos(m)
        local p = m.position
        if type(p) == "table" then return p.x or p[1] or 0, p.y or p[2] or 0 end
        return 0, 0
    end
    table.sort(list, function(a, b)
        local ax, ay = pos(a)
        local bx, by = pos(b)
        if ax ~= bx then return ax < bx end
        return ay < by
    end)
    return list
end

-- Workspaces are shared by every monitor: numbers 1..10 (SomeShell.md,
-- Overview). The number `delta` steps away from the focused one, wrapping
-- 10 -> 1 and 1 -> 10.
function workspace_step(delta)
    local ws = hl.get_active_workspace()
    local id = (ws and ws.id and ws.id >= 1 and ws.id <= 10) and ws.id or 1
    return (id - 1 + delta) % 10 + 1
end

-- Were the screens off just before this key? The key itself wakes them before
-- its bind runs, so their state is no answer then: whoever turns them off (the
-- power key, hypridle) calls screens_going_off(), and a look once a second,
-- only while they are off, notices when the mouse or another key woke them.
local screens_off = false
local screens_watch = nil
local screens_timer = nil

local function any_screen_off()
    for _, m in ipairs(hl.get_monitors()) do
        if not m.dpms_status then return true end
    end
    return false
end

function screens_going_off()
    screens_off = true
    if screens_watch then screens_watch:set_enabled(false) end
    local seen, looks = false, 0
    screens_watch = hl.timer(function()
        looks = looks + 1
        if any_screen_off() then
            seen = true
        elseif seen or looks > 5 then
            -- On again, or they never went off
            screens_off = false
            screens_watch:set_enabled(false)
        end
    end, { timeout = 1000, type = "repeat" })
end

-- Off in a second (the lock page shows first); another press calls it off
function screens_off_soon()
    screens_going_off()
    screens_timer = hl.timer(function()
        screens_timer = nil
        hl.dispatch(hl.dsp.dpms({ action = "disable" }))
    end, { timeout = 1000, type = "oneshot" })
end

-- The answer, and forgets it (the caller turns them on)
function screens_were_off()
    if screens_timer then
        screens_timer:set_enabled(false)
        screens_timer = nil
    end
    local off = screens_off or any_screen_off()
    screens_off = false
    if screens_watch then screens_watch:set_enabled(false) end
    return off
end
