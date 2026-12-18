-- foyer-os: smooth 4K video on a small APU without running it at full clock.
--
-- Runs inside mpv: jellyfin-desktop's player loads it from $FOYER_MPV_SCRIPTS
-- and `foyer-app iptv` gives it to the Live TV mpv. Two parts:
--
-- 1. Cheaper scaling (always). mpv's defaults (lanczos + sigmoid upscaling +
--    linear/correct downscaling) cost more than the GPU has at 700 MHz when
--    it upscales 1080p to 4K next to gamescope's HDR composite (~45 % of the
--    GPU). catmull_rom without sigmoid/linear-light passes is nearly as
--    sharp and keeps 24 fps. Measured 2026-12-06 on a 1080p HEVC episode
--    at 4K24 HDR: lanczos ~80 drops/20 s, catmull_rom 1 drop/60 s.
--
-- 2. GPU clock, only with GPU_PERF=playback in session.conf. On the Renoir
--    APU (EliteDesk 705 G5) amdgpu's automatic DPM keeps the shader clock
--    at ~200 MHz during 4K playback: the load is bursty (one frame per
--    vblank), so the SMU never ramps up, and mpv drops ~12 of 24 frames per
--    second. In that mode this script pins profile_standard (700 MHz
--    shader / 933 MHz memory) while a video plays and goes back to "auto"
--    when idle / on shutdown (after jellyfin-desktop foyer-app resets it
--    too, in case the player is killed). It goes by what the driver's file
--    says, not by what it wrote itself: only "auto" is pinned and only
--    "profile_standard" is released. Any other level (high, manual, ...)
--    was set by someone else and is never written over: a forced high ->
--    auto switch hard-reset the box. By default the session pins the clock
--    itself, for every app (session.sh, $FOYER_GPU_PERF=session), and with
--    GPU_PERF=no nothing pins it: in both cases this part does nothing.
--
-- No-op for the clock on GPUs without the sysfs file (Intel).

local msg = require "mp.msg"
local utils = require "mp.utils"

local mode = os.getenv("FOYER_GPU_PERF") or "session"
local want = ({ playback = "profile_standard" })[mode]

-- Scaling: set once; applies to every file this player opens.
for k, v in pairs({
    ["scale"] = "catmull_rom",
    ["sigmoid-upscaling"] = "no",
    ["linear-downscaling"] = "no",
    ["correct-downscaling"] = "no",
}) do
    mp.set_property(k, v)
end

local reset_timer = nil

local function dpm_files()
    local files = {}
    for _, e in ipairs(utils.readdir("/sys/class/drm") or {}) do
        if e:match("^card%d+$") then
            local f = "/sys/class/drm/" .. e .. "/device/power_dpm_force_performance_level"
            if utils.file_info(f) then table.insert(files, f) end
        end
    end
    return files
end

local function read_level(f)
    local h = io.open(f, "r")
    if not h then return nil end
    local l = h:read("*l")
    h:close()
    return l
end

-- Write level `to` to every DPM file that says `from`; all others stay.
local function move_level(from, to)
    for _, f in ipairs(dpm_files()) do
        if read_level(f) == from then
            local h = io.open(f, "w")
            -- The driver may refuse the level: that shows in the write or,
            -- the output being buffered, only in the close.
            local written = h and h:write(to)
            local closed = h and h:close()
            if written and closed then
                msg.info(f .. " = " .. to)
            else
                msg.warn("cannot write " .. f)
            end
        end
    end
end

local function update()
    if not want then return end
    if reset_timer then reset_timer:kill(); reset_timer = nil end
    local idle = mp.get_property_bool("idle-active", true)
    local has_video = mp.get_property("vid", "no") ~= "no"
        and not mp.get_property_bool("current-tracks/video/image", false)
    if idle or not has_video then
        -- Debounce episode changes.
        reset_timer = mp.add_timeout(3, function() reset_timer = nil; move_level(want, "auto") end)
        return
    end
    move_level("auto", want)
end

mp.observe_property("idle-active", "bool", update)
mp.observe_property("vid", "string", update)
mp.register_event("shutdown", function() if want then move_level(want, "auto") end end)
