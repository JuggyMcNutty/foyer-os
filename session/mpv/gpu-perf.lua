-- foyer-os: smooth 4K video on a small APU without running it at full clock.
--
-- Runs inside a libmpv player (jellyfin-desktop loads it from
-- $FOYER_MPV_SCRIPTS). Two parts:
--
-- 1. GPU clock. On the Renoir APU (EliteDesk 705 G5) amdgpu's automatic
--    DPM keeps the shader clock at ~200 MHz during 4K playback: the load is
--    bursty (one frame per vblank), so the SMU never ramps up, and mpv drops
--    ~12 of 24 frames per second. While a video plays this script pins a
--    performance level; "auto" again when idle / on shutdown (foyer-app
--    resets it too, in case the player is killed).
--      profile_standard  700 MHz shader / 933 MHz memory   ~16-18 W package
--      high              1300 MHz / 1333 MHz              ~27 W
--      auto              200-600 MHz, drops frames        ~12 W
--    $FOYER_GPU_PERF: yes (= profile_standard), high, or no (leave auto).
--
-- 2. Cheaper scaling. mpv's defaults (lanczos + sigmoid upscaling + linear/
--    correct downscaling) cost more than the GPU has at 700 MHz when it
--    upscales 1080p to 4K next to gamescope's HDR composite (~45 % of the
--    GPU). catmull_rom without sigmoid/linear-light passes is nearly as
--    sharp and keeps 24 fps. Measured 2026-12-06 on a 1080p HEVC episode
--    at 4K24 HDR: lanczos ~80 drops/20 s, catmull_rom 1 drop/60 s.
--
-- No-op for the clock on GPUs without the sysfs file (Intel).

local msg = require "mp.msg"
local utils = require "mp.utils"

local mode = os.getenv("FOYER_GPU_PERF") or "yes"
local want = ({ yes = "profile_standard", standard = "profile_standard",
                high = "high" })[mode]

-- Scaling: set once; applies to every file this player opens.
for k, v in pairs({
    ["scale"] = "catmull_rom",
    ["sigmoid-upscaling"] = "no",
    ["linear-downscaling"] = "no",
    ["correct-downscaling"] = "no",
}) do
    mp.set_property(k, v)
end

local level = nil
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

local function set_level(l)
    if l == level then return end
    for _, f in ipairs(dpm_files()) do
        local h = io.open(f, "w")
        if h then
            h:write(l); h:close()
            msg.info(f .. " = " .. l)
        else
            msg.warn("cannot write " .. f)
        end
    end
    level = l
end

local function update()
    if not want then return end
    if reset_timer then reset_timer:kill(); reset_timer = nil end
    local idle = mp.get_property_bool("idle-active", true)
    local has_video = mp.get_property("vid", "no") ~= "no"
        and not mp.get_property_bool("current-tracks/video/image", false)
    if idle or not has_video then
        -- Debounce episode changes.
        if level and level ~= "auto" then
            reset_timer = mp.add_timeout(3, function() reset_timer = nil; set_level("auto") end)
        end
        return
    end
    set_level(want)
end

mp.observe_property("idle-active", "bool", update)
mp.observe_property("vid", "string", update)
mp.register_event("shutdown", function() if level then set_level("auto") end end)
