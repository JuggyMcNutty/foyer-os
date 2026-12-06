-- foyer-os: match the display refresh rate to the video frame rate.
--
-- Runs inside a libmpv player (jellyfin-desktop loads it from
-- $FOYER_MPV_SCRIPTS). Asks gamescope for a refresh cycle with
-- `gamescopectl debug_set_fps_limit N`. gamescope then switches the output
-- to the highest valid rate that is a multiple of N (24 -> 24 Hz,
-- 25 -> 50 Hz) and caps the app at N fps. `0` resets to the normal rate.
--
-- Only switches when the normal (highest) rate is not already a multiple of
-- the video rate: 30/60 fps video stays at 60 Hz, no blank-out needed.
-- Requires gamescope started with the external-display convar enabled
-- (/usr/share/gamescope/scripts/90-foyer/refresh-switch.lua).

local msg = require "mp.msg"

local requested = 0     -- what we last asked gamescope for
local rates = nil       -- gamescope's valid refresh rates (Hz), cached
local reset_timer = nil

local function gamescopectl(args)
    table.insert(args, 1, "gamescopectl")
    return mp.command_native({
        name = "subprocess", args = args, playback_only = false,
        capture_stdout = true, capture_stderr = true,
    })
end

local function valid_rates()
    if rates then return rates end
    local r = gamescopectl({})
    local list = {}
    if r and r.status == 0 and r.stdout then
        local line = r.stdout:match("ValidRefreshRates:%s*([%d, ]+)")
        for hz in (line or ""):gmatch("%d+") do table.insert(list, tonumber(hz)) end
    end
    rates = list
    msg.info("gamescope refresh rates: " .. (#list > 0 and table.concat(list, ", ") or "none"))
    return rates
end

-- The refresh rate gamescope will pick for a cycle of n fps: the highest
-- valid rate that is a multiple of n (mirrors gamescope's own choice).
local function rate_for(n)
    local list = valid_rates()
    for i = #list, 1, -1 do
        if list[i] % n == 0 then return list[i] end
    end
    return nil
end

local function request(n)
    if n == requested then return end
    local r = gamescopectl({ "debug_set_fps_limit", tostring(n) })
    if r and r.status == 0 then
        requested = n
        msg.info("requested refresh cycle " .. n .. (n == 0 and " (reset)" or " fps"))
    else
        msg.warn("gamescopectl failed: " .. ((r and r.stderr) or "?"))
    end
end

-- The refresh cycle (fps) to ask for, 0 = none.
local function target_for(fps)
    if not fps or fps <= 0 then return 0 end
    local n = math.floor(fps + 0.5)
    local list = valid_rates()
    if #list < 2 then return 0 end     -- no switching available
    local top = list[#list]
    if top % n == 0 then return 0 end  -- already judder-free at the top rate
    for _, hz in ipairs(list) do
        if hz % n == 0 then return n end
    end
    return 0                           -- no matching mode: leave it alone
end

local function update()
    if reset_timer then reset_timer:kill(); reset_timer = nil end
    local idle = mp.get_property_bool("idle-active", true)
    local has_video = mp.get_property("vid", "no") ~= "no"
        and not mp.get_property_bool("current-tracks/video/image", false)
    if idle or not has_video then
        -- Debounce: episode changes go idle briefly; don't blink the TV.
        if requested ~= 0 then
            reset_timer = mp.add_timeout(3, function() reset_timer = nil; request(0) end)
        end
        return
    end
    local fps = mp.get_property_number("container-fps")
    if not fps or fps <= 0 then fps = mp.get_property_number("estimated-vf-fps") end
    local n = target_for(fps)
    request(n)
    -- jellyfin-desktop sets display-fps-override from X11 (60 Hz) for every
    -- file; tell mpv the real rate so its frame timing matches the TV.
    local hz = (n > 0 and requested == n) and rate_for(n) or nil
    if hz then mp.set_property_number("display-fps-override", hz) end
end

mp.observe_property("container-fps", "number", update)
mp.observe_property("idle-active", "bool", update)
mp.observe_property("vid", "string", update)
mp.register_event("shutdown", function() request(0) end)
