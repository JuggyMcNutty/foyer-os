#!/bin/sh
# Regression test: nothing in the session may LOWER amdgpu's forced DPM level at
# runtime. A forced high -> auto switch hard-reset the EliteDesk 705 G5
# (AGENTS.md), so every writer only raises the level or undoes the 700 MHz pin:
#   foyer-ctl sys gpu/clock    the session pin (GPU_PERF in session.conf)
#   foyer-app jellyfin, iptv   the reset after the player, GPU_PERF=playback
#   session/mpv/gpu-perf.lua   the pin while a video plays, GPU_PERF=playback
# Allowed moves: auto -> profile_standard, auto/profile_standard -> high, and in
# playback mode profile_standard -> auto. Everything else stays as it is.
# Also here, as they belong to the same setting: `foyer-ctl power suspend`
# reports how the suspend went, not how the pin after it went; the Jellyfin
# player gets gpu-perf.lua in every GPU_PERF mode, and in every mode the script
# sets its scaler options; gpu-perf.lua reports a new level only when the driver
# took it, and it keeps the pin when the next video starts within the 3 s after
# which an idle player gives it up.
#
# Runs copies of the scripts against a fake sysfs tree: no device needed.
#   sh tests/gpu-clock.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
F=$T/drm/card1/device/power_dpm_force_performance_level
mkdir -p "$T/drm/card1/device" "$T/conf" "$T/bin"
# The copies never reach the machine's own files: the DPM level, the mpv
# scripts, the init backend and the kernel's suspend switch are all under $T.
for s in foyer-ctl foyer-app; do
    sed -e "s|/sys/class/drm|$T/drm|g" -e "s|/usr/lib/foyer/mpv|$ROOT/session/mpv|g" \
        -e "s|/usr/lib/foyer/backend_|$T/backend_|g" -e "s|/sys/power/state|$T/power-state|g" \
        "$ROOT/session/bin/$s" > "$T/bin/$s"
    grep -q "$T/drm" "$T/bin/$s" || { echo "FAIL  setup: no sysfs path found in $s"; exit 1; }
done
sed "s|/sys/class/drm|$T/drm|g" "$ROOT/session/mpv/gpu-perf.lua" > "$T/gpu-perf.lua"
grep -q "$T/drm" "$T/gpu-perf.lua" || { echo "FAIL  setup: no sysfs path found in gpu-perf.lua"; exit 1; }

fail=0
check() {    # NAME EXPECTED_LEVEL
    got=$(cat "$F" 2>/dev/null)
    if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "FAIL  $1: level is '$got', expected '$2'"; fail=1; fi
}

# ---- foyer-ctl sys gpu/clock ------------------------------------------------
ctl() {      # SESSION_CONF_LINE START EXPECTED
    printf '%s\n' "$1" > "$T/conf/session.conf"
    echo "$2" > "$F"
    out=$(FOYER_CONF="$T/conf" sh "$T/bin/foyer-ctl" sys gpu/clock 2>/dev/null)
    check "foyer-ctl [${1:-no GPU_PERF line}] from $2" "$3"
    # it reports what the driver now has, not what it wished for
    [ "$out" = "level=$3" ] || { echo "FAIL  foyer-ctl [${1:-no GPU_PERF line}] from $2: printed '$out', expected 'level=$3'"; fail=1; }
}
ctl ''                  auto             profile_standard
ctl 'GPU_PERF=yes'      auto             profile_standard
ctl 'GPU_PERF=yes'      profile_standard profile_standard
ctl 'GPU_PERF=yes'      high             high
ctl 'GPU_PERF=yes'      manual           manual
ctl 'GPU_PERF=high'     auto             high
ctl 'GPU_PERF=high'     profile_standard high
ctl 'GPU_PERF=high'     high             high
ctl 'GPU_PERF=high'     manual           manual
ctl 'GPU_PERF=high'     low              low
ctl 'GPU_PERF=playback' auto             auto
ctl 'GPU_PERF=playback' profile_standard profile_standard
ctl 'GPU_PERF=playback' high             high
ctl 'GPU_PERF=no'       auto             auto
ctl 'GPU_PERF=no'       high             high
# session.sh sources session.conf as shell: quotes and comments must read the same here
ctl 'GPU_PERF="no"'     auto             auto
ctl 'GPU_PERF="high"'   auto             high
ctl "GPU_PERF='high'"   auto             high
ctl 'GPU_PERF=no   # leave the driver alone' auto auto
# a GPU without the sysfs file (Intel): nothing to do, and it says so
printf '%s\n' 'GPU_PERF=yes' > "$T/conf/session.conf"
rm -f "$F"
out=$(FOYER_CONF="$T/conf" sh "$T/bin/foyer-ctl" sys gpu/clock 2>/dev/null); rc=$?
if [ "$out" = "level=n/a" ] && [ $rc = 0 ] && [ ! -e "$F" ]; then echo "ok    foyer-ctl without the sysfs file"
else echo "FAIL  foyer-ctl without the sysfs file: printed '$out' (exit $rc), expected 'level=n/a' (exit 0)"; fail=1; fi

# ---- foyer-ctl power suspend ----------------------------------------------------
# A stand-in for the init backend: "suspending" returns at once with $SUSPEND_RC
# and notes the DPM level it saw, so the pin can be told to come after it.
for b in openrc systemd; do
    cat > "$T/backend_$b.sh" <<'EOF'
be_poweroff() { :; }; be_reboot() { :; }; be_restart_session() { :; }
be_ntp_sync() { return 1; }; be_upgrade() { return 1; }; be_wifi_kind() { echo wpa; }
be_suspend() { cat "$DPM_FILE" > "$DPM_FILE.at-suspend"; return "$SUSPEND_RC"; }
EOF
done
chmod +x "$T/bin/foyer-ctl"     # it calls itself for the pin
if grep -q -e '/usr/lib/foyer/backend_' -e '/sys/power/state' "$T/bin/foyer-ctl"; then
    echo "FAIL  setup: the foyer-ctl copy could still suspend this machine"; fail=1
else
    suspended() {    # SUSPEND_RC
        printf '%s\n' 'GPU_PERF=yes' > "$T/conf/session.conf"
        echo auto > "$F"; rm -f "$F.at-suspend"
        DPM_FILE="$F" SUSPEND_RC="$1" FOYER_CONF="$T/conf" sh "$T/bin/foyer-ctl" power suspend >/dev/null 2>&1
        rc=$?
        if [ $rc = "$1" ]; then echo "ok    foyer-ctl power suspend: exit status $1 of the suspend is passed on"
        else echo "FAIL  foyer-ctl power suspend: exit status $rc, expected $1 (the suspend's)"; fail=1; fi
    }
    suspended 0
    suspended 5
    if [ "$(cat "$F.at-suspend" 2>/dev/null)" = auto ]; then check "foyer-ctl power suspend: the clock is pinned again after it" profile_standard
    else echo "FAIL  foyer-ctl power suspend: the stand-in suspend did not run before the pin"; fail=1; fi
fi

# ---- foyer-app jellyfin: reset after the player --------------------------------
if command -v jellyfin-desktop >/dev/null 2>&1 || command -v gamescopectl >/dev/null 2>&1; then
    echo "skip  foyer-app: a real jellyfin-desktop or gamescopectl is installed here"
else
    # stand-ins for the player and for gamescope's control tool. The player
    # notes the mpv scripts it is given and, in playback mode, pins the clock as
    # gpu-perf.lua does while a video plays (auto -> profile_standard). Then it
    # exits at once, as if killed, and the pin stays: only a reset that runs
    # after the player takes it away.
    cat > "$T/bin/jellyfin-desktop" <<'EOF'
#!/bin/sh
echo "${FOYER_MPV_SCRIPTS:-}" > "$STUB_SCRIPTS"
if [ "${FOYER_GPU_PERF:-}" = playback ] && [ "$(cat "$DPM_FILE")" = auto ]; then
    echo profile_standard > "$DPM_FILE"
fi
EOF
    printf '#!/bin/sh\nexit 0\n' > "$T/bin/gamescopectl"
    chmod +x "$T/bin/jellyfin-desktop" "$T/bin/gamescopectl"
    player() {   # FOYER_GPU_PERF START -> the DPM level, $T/mpv-scripts
        echo "$2" > "$F"; rm -f "$T/mpv-scripts"
        PATH="$T/bin:$PATH" FOYER_CONF="$T/conf" FOYER_GPU_PERF="$1" FOYER_REFRESH_SWITCH=no \
            FOYER_RENDER_WIDTH=1920 STUB_SCRIPTS="$T/mpv-scripts" DPM_FILE="$F" sh "$T/bin/foyer-app" jellyfin >/dev/null 2>&1
    }
    app() {  # FOYER_GPU_PERF START EXPECTED
        player "$1" "$2"
        check "foyer-app jellyfin [GPU_PERF=$1] player gone, level was $2" "$3"
    }
    app playback profile_standard auto
    app playback auto             auto
    app playback high             high
    app playback manual           manual
    app session  profile_standard profile_standard
    app session  high             high
    app no       high             high
    # gpu-perf.lua also holds the cheap scaler, which is for every mode: the
    # player gets the script whatever GPU_PERF says
    for m in session playback no; do
        player "$m" auto
        got=$(cat "$T/mpv-scripts" 2>/dev/null)
        case ":$got:" in
            *":$ROOT/session/mpv/gpu-perf.lua:"*) echo "ok    foyer-app jellyfin [GPU_PERF=$m] the player gets gpu-perf.lua" ;;
            *) echo "FAIL  foyer-app jellyfin [GPU_PERF=$m] the player gets gpu-perf.lua: FOYER_MPV_SCRIPTS was '$got'"; fail=1 ;;
        esac
    done

    # Live TV (foyer-app iptv): mpv runs gpu-perf.lua itself and can be killed
    # with its pin in place, as the player above. The stand-in pins and exits.
    # On an HDR session the reset comes after HDR is back on (run_sdr).
    cat > "$T/bin/mpv" <<'EOF'
#!/bin/sh
if [ "${FOYER_GPU_PERF:-}" = playback ] && [ "$(cat "$DPM_FILE")" = auto ]; then
    echo profile_standard > "$DPM_FILE"
fi
EOF
    chmod +x "$T/bin/mpv"
    printf '#EXTM3U\n#EXTINF:-1,One\nhttp://one.invalid/a\n' > "$T/conf/iptv.m3u"
    tv() {   # FOYER_HDR FOYER_GPU_PERF START EXPECTED
        echo "$3" > "$F"
        PATH="$T/bin:$PATH" FOYER_CONF="$T/conf" XDG_STATE_HOME="$T/state" FOYER_HDR="$1" FOYER_GPU_PERF="$2" \
            FOYER_RENDER_WIDTH=1920 DPM_FILE="$F" sh "$T/bin/foyer-app" iptv >/dev/null 2>&1
        check "foyer-app iptv [HDR=$1, GPU_PERF=$2] player gone, level was $3" "$4"
    }
    tv 0 playback auto             auto
    tv 1 playback auto             auto
    tv 0 playback high             high
    tv 0 session  auto             auto
    tv 0 session  profile_standard profile_standard
fi

# ---- gpu-perf.lua under a stand-in for mpv's script API --------------------------
# LuaJIT first: it is what mpv runs the script with.
LUA=
for l in luajit lua lua5.4 lua5.3 lua5.2 lua5.1; do
    command -v "$l" >/dev/null 2>&1 && { LUA=$l; break; }
done
if [ -z "$LUA" ]; then
    echo "skip  gpu-perf.lua: no lua interpreter here"
else
    cat > "$T/harness.lua" <<'EOF'
-- Enough of mpv's script API to drive gpu-perf.lua through "a video starts",
-- "the player goes idle" (timers fire at once) and "shutdown". Prints the DPM
-- level after each step.
-- With a fourth argument it also prints what the script reported, a message
-- per line, and that argument says what the driver does with a new level:
-- "takes" it, or refuses it in the "write" or, the output being buffered,
-- only in the "close".
local script, levelfile, drmdir, driver = arg[1], arg[2], arg[3], arg[4]
local props = { ["idle-active"] = true, vid = "no" }
local observers, events, said = {}, {}, {}
local function get(n, d) local v = props[n]; if v == nil then return d end; return v end
local function say(kind) return function(text) table.insert(said, kind .. ": " .. text) end end
mp = {
    set_property = function() end,
    get_property = get,
    get_property_bool = get,
    observe_property = function(_, _, f) table.insert(observers, f) end,
    register_event = function(n, f) events[n] = f end,
    add_timeout = function(_, f) f(); return { kill = function() end } end,
}
package.preload["mp.msg"] = function()
    return { info = say("info"), warn = say("warn"), verbose = function() end }
end
package.preload["mp.utils"] = function()
    return {
        readdir = function(d) if d == drmdir then return { "card1" } end end,
        file_info = function(f) local h = io.open(f, "r"); if h then h:close(); return {} end end,
    }
end
if driver == "write" or driver == "close" then
    -- A file opened for reading takes no write; /dev/full takes one into
    -- the buffer and fails when that is written out.
    local open = io.open
    io.open = function(path, mode)
        if mode ~= "w" then return open(path, mode) end
        if driver == "write" then return open(path, "r") end
        return open("/dev/full", "w")
    end
end
local function level()
    local h = assert(io.open(levelfile, "r")); local s = h:read("*l"); h:close(); return s
end
local function notify() for _, f in ipairs(observers) do f() end end
dofile(script)
props["idle-active"], props.vid = false, "1"; notify()
io.write(level(), " ")
props["idle-active"], props.vid = true, "no"; notify()
io.write(level(), " ")
if events.shutdown then events.shutdown() end
io.write(level(), "\n")
if driver then for _, s in ipairs(said) do print(s) end end
EOF
    lua_case() {     # FOYER_GPU_PERF START "PLAYING IDLE SHUTDOWN"
        echo "$2" > "$F"
        got=$(FOYER_GPU_PERF="$1" "$LUA" "$T/harness.lua" "$T/gpu-perf.lua" "$F" "$T/drm" 2>&1)
        if [ "$got" = "$3" ]; then echo "ok    gpu-perf.lua [GPU_PERF=$1] from $2: $got"
        else echo "FAIL  gpu-perf.lua [GPU_PERF=$1] from $2: playing/idle/shutdown = '$got', expected '$3'"; fail=1; fi
    }
    lua_case playback auto             "profile_standard auto auto"
    lua_case playback profile_standard "profile_standard auto auto"
    lua_case playback high             "high high high"
    lua_case playback manual           "manual manual manual"
    lua_case session  auto             "auto auto auto"
    lua_case session  high             "high high high"
    lua_case no       high             "high high high"
    # What the script reports about a move: the new level when the driver has
    # taken it, and a warning that names the file when the driver refuses it.
    # (A refused move is tried again at the player's next event: the same
    # warning several times in a row counts as one.)
    lua_says() {     # NAME DRIVER(takes|write|close) "PLAYING IDLE SHUTDOWN" "MESSAGE;..." (GPU_PERF=playback from auto)
        echo auto > "$F"
        got=$(FOYER_GPU_PERF=playback "$LUA" "$T/harness.lua" "$T/gpu-perf.lua" "$F" "$T/drm" "$2" 2>&1 | uniq | tr '\n' ';')
        if [ "$got" = "$3;$4" ]; then echo "ok    gpu-perf.lua: $1"
        else echo "FAIL  gpu-perf.lua: $1: levels and messages were '$got', expected '$3;$4'"; fail=1; fi
    }
    lua_says "a level the driver took is reported" takes \
        "profile_standard auto auto" "info: $F = profile_standard;info: $F = auto;"
    lua_says "a level refused in the write is a warning, not reported as set" write \
        "auto auto auto" "warn: cannot write $F;"
    if [ -c /dev/full ]; then
        lua_says "a level refused only in the close is a warning, not reported as set" close \
            "auto auto auto" "warn: cannot write $F;"
    else
        echo "skip  gpu-perf.lua: a level refused only in the close: no /dev/full here"
    fi
fi

# ---- gpu-perf.lua under a real mpv ---------------------------------------------------
# The same moves with mpv's own script API and timers: a test picture plays for
# 1.5 s, then mpv ends (shutdown) or stays idle (the pin is held for 3 s). Before
# that the scaler part, which needs no video.
if ! command -v mpv >/dev/null 2>&1 || ! command -v timeout >/dev/null 2>&1; then
    echo "skip  gpu-perf.lua under mpv: no mpv (or no timeout) here"
else
    cat > "$T/scaler.lua" <<'EOF'
-- Reports the player's scaler options, then ends mpv.
local msg = require "mp.msg"
mp.add_timeout(0.3, function()
    local t = {}
    for _, k in ipairs({ "scale", "sigmoid-upscaling", "linear-downscaling", "correct-downscaling" }) do
        table.insert(t, k .. "=" .. mp.get_property(k, "?"))
    end
    msg.info(table.concat(t, " "))
    mp.command("quit")
end)
EOF
    # the cheap scaler is for every mode, whatever the clock part does
    for m in session playback no; do
        echo auto > "$F"
        got=$(FOYER_GPU_PERF="$m" timeout 40 mpv --no-config --vo=null --ao=null --input-terminal=no --idle=yes \
            --msg-level=all=no,scaler=info --script="$T/gpu-perf.lua" --script="$T/scaler.lua" 2>&1 |
            sed -n 's/^\[scaler\] //p')
        want="scale=catmull_rom sigmoid-upscaling=no linear-downscaling=no correct-downscaling=no"
        if [ "$got" = "$want" ]; then echo "ok    gpu-perf.lua in mpv [GPU_PERF=$m] the cheap scaler is set"
        else echo "FAIL  gpu-perf.lua in mpv [GPU_PERF=$m] the cheap scaler is set: '$got', expected '$want'"; fail=1; fi
    done
    cat > "$T/watch.lua" <<'EOF'
-- Reports the DPM level while the video plays and, if mpv stays idle after it,
-- 1.5 s and 4 s into the idle time; then ends mpv. With the option watch-next
-- (a second video) the idle time ends after 1 s with that video, and the level
-- is reported 3 s into it, which is 4 s after the player went idle.
local msg = require "mp.msg"
local file = mp.get_opt("watch-file")
local next_video = mp.get_opt("watch-next") or ""
local function level()
    local h = io.open(file, "r"); if not h then return "?" end
    local s = h:read("*l"); h:close(); return s
end
local played = false
mp.register_event("file-loaded", function()
    if played then
        mp.add_timeout(3, function() msg.info("next-3s=" .. level()); mp.command("quit") end)
        return
    end
    played = true
    mp.add_timeout(0.5, function() msg.info("playing=" .. level()) end)
end)
mp.observe_property("idle-active", "bool", function(_, idle)
    if not (idle and played) then return end
    if next_video ~= "" then
        mp.add_timeout(1, function() msg.info("idle-1s=" .. level()); mp.commandv("loadfile", next_video) end)
        return
    end
    mp.add_timeout(1.5, function() msg.info("idle-1.5s=" .. level()) end)
    mp.add_timeout(4, function() msg.info("idle-4s=" .. level()); mp.command("quit") end)
end)
EOF
    mpv_case() {     # FOYER_GPU_PERF START STAY_IDLE(yes|no) "EXPECTED" [NEXT_VIDEO]
        echo "$2" > "$F"
        got=$(FOYER_GPU_PERF="$1" timeout 40 mpv --no-config --vo=null --ao=null --input-terminal=no \
            --idle="$3" --msg-level=all=no,watch=info --script="$T/gpu-perf.lua" --script="$T/watch.lua" \
            --script-opts-append="watch-file=$F" --script-opts-append="watch-next=${5:-}" \
            "av://lavfi:testsrc=duration=1.5:size=64x64:rate=10" 2>&1 |
            sed -n 's/^\[watch\] //p' | tr '\n' ' ')
        got="${got}end=$(cat "$F")"
        if [ "$got" = "$4" ]; then echo "ok    gpu-perf.lua in mpv [GPU_PERF=$1, idle=$3${5:+, then a second video}] from $2: $got"
        else echo "FAIL  gpu-perf.lua in mpv [GPU_PERF=$1, idle=$3${5:+, then a second video}] from $2: '$got', expected '$4'"; fail=1; fi
    }
    echo auto > "$F"
    if ! FOYER_GPU_PERF=no timeout 40 mpv --no-config --vo=null --ao=null --input-terminal=no \
        --msg-level=all=no,watch=info --script="$T/watch.lua" --script-opts-append="watch-file=$F" \
        "av://lavfi:testsrc=duration=1.5:size=64x64:rate=10" 2>&1 | grep -q '^\[watch\] playing='; then
        echo "skip  gpu-perf.lua under mpv: the test picture (lavfi) does not play here"
    else
        mpv_case playback auto             no  "playing=profile_standard end=auto"
        mpv_case playback profile_standard no  "playing=profile_standard end=auto"
        mpv_case playback high             no  "playing=high end=high"
        mpv_case session  auto             no  "playing=auto end=auto"
        mpv_case playback auto             yes "playing=profile_standard idle-1.5s=profile_standard idle-4s=auto end=auto"
        mpv_case playback high             yes "playing=high idle-1.5s=high idle-4s=high end=high"
        # The timer that takes the pin away 3 s into the idle time is cancelled
        # when the next video starts, here after 1 s: 4 s after the player went
        # idle that video plays, and the pin is still there.
        mpv_case playback auto             yes "playing=profile_standard idle-1s=profile_standard next-3s=profile_standard end=auto" \
            "av://lavfi:testsrc=duration=6:size=64x64:rate=10"
    fi
fi

[ $fail = 0 ] && echo "PASS" || echo "FAILED"
exit $fail
