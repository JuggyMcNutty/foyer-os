#!/bin/sh
# Regression test for Live TV: the channel browser (session/mpv/iptv.lua) under a
# real mpv, and the playlist cache of `foyer-app iptv`.
#   1. The keys as the remote sends them: Back is Backspace (BS) or GO_BACK, OK
#      is a mouse button (MBTN_LEFT) with the pointer anywhere on the screen,
#      also when the pointer moves during the press. Back closes an open list
#      and leaves Live TV only without one; OK opens the channel list and, in
#      a list, chooses the highlighted row; a chosen group opens the channel
#      list of that group. The keys of a list are switched on by that list's
#      own timer: not by the timer of a list it has replaced, and not after
#      the list was closed. In a list on a real OSD, where the rows have a
#      place on the screen, a pointer that moves over other rows before or
#      during the press does not change the row OK chooses. Up and Down change
#      the channel within the group and wrap around at its ends. Right adds
#      the playing channel to Favourites or takes it out again; the Favourites
#      list holds exactly these, and the state file keeps them over a restart.
#   2. The playlist parser: network streams only, and of those only protocols
#      that mpv marks network-safe (no udp://), a scheme in upper case handed
#      to mpv in lower case (and such a channel resumed from the state file);
#      entries labelled [Geo-blocked] or [Not 24/7], alone or together in one
#      pair of brackets or in a later pair, left out, other text in brackets
#      being no label; the title is what follows the attributes, also when it
#      holds quotes and commas, an attribute value holds a comma or attributes
#      come without quotes (the group too); a group named twice in one
#      group-title lists its channel once; a line whose attributes cannot be
#      stepped through keeps its group; a value in single quotes, or an
#      unquoted one with a quote in it, is not read: the group then comes
#      from group-title="..." elsewhere on the line, if there is one;
#      the #EXTVLCOPT user agent reaches its channel and no other; titles,
#      group names, user agents and referrers lose their control characters,
#      titles and group names also the bytes that never occur in UTF-8 (the
#      OSD escape codes of mpv 0.40), while valid UTF-8 stays as it is; a
#      group named like one of the built-in lists is renamed; a line of more
#      than 4096 bytes is not read, and the entries around it stay as they
#      are; a playlist that cannot be read (a directory) is logged, the
#      no-channels message shows and Back still leaves.
#   3. "No signal" for a stream that fails or ends, within 20 s also when the
#      server takes the connection and never answers; not for a channel change.
#   4. A state file that cannot be written in full does not replace the old
#      one; one that cannot be renamed into place (a directory there) is
#      warned about and leaves no new file behind.
#   5. foyer-app iptv: mpv is started without the user's config, with
#      iptv.conf, the channel browser, the list, the state file and
#      gpu-perf.lua, and on an HDR session with the output switched to SDR;
#      the playlist is fetched again (8 MiB at most, http and https only) when
#      the cached copy is missing, older than 12 h or from another URL, and
#      kept when the fetch fails or brings something that is no playlist; the
#      URL is read without blanks and Windows line ends; a local path in
#      iptv.url, or without iptv.url the file iptv.m3u of the config
#      directory, is the list and nothing is fetched; a list that is no
#      regular file, and a missing iptv.lua or iptv.conf, are reported and mpv
#      is not started.
# mpv runs without a window (it then prints the lists to the terminal; the keys
# take the same way through its input system) and a second script presses the
# keys. For the pointer in a list it draws the lists on an OSD instead, in a
# picture that is thrown away. The channels are URLs nothing listens on, but
# for a short clip and a server that never answers, both on the loopback
# interface: no device and no network needed.
#   sh tests/iptv.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT

fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }
is() {       # NAME GOT EXPECTED
    if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: got '$2', expected '$3'"; fi
}
lines() { if [ -e "$1" ]; then n=$(wc -l < "$1"); echo $((n)); else echo 0; fi; }

# ---- iptv.lua under mpv --------------------------------------------------------
cat > "$T/list.m3u" <<'EOF'
#EXTM3U
#EXTINF:-1 tvg-id="a" group-title="News",Alpha News
http://127.0.0.1:9/alpha.m3u8
#EXTINF:-1 tvg-id="b" group-title="News",Bravo News
http://127.0.0.1:9/bravo.m3u8
#EXTINF:-1 tvg-id="c" group-title="News",Charlie News
http://127.0.0.1:9/charlie.m3u8
#EXTINF:-1 tvg-id="d" group-title="Sports",Delta Sports
#EXTVLCOPT:http-user-agent=TestAgent/1.0
#EXTVLCOPT:http-referrer=http://127.0.0.1:9/ref
http://127.0.0.1:9/delta.m3u8
#EXTINF:-1 tvg-id="e" group-title="Sports",Echo Sports
http://127.0.0.1:9/echo.m3u8
#EXTINF:-1 tvg-id="f" group-title="Sports",Blocked Sports [Geo-blocked]
http://127.0.0.1:9/blocked.m3u8
#EXTINF:-1 group-title="Local",File URL
file:///etc/passwd
#EXTINF:-1 group-title="Local",Bare Path
/etc/passwd
#EXTINF:-1 group-title="Local",Relative Path
clip.mkv
#EXTINF:-1 group-title="Local",Filter Graph
lavfi://testsrc
#EXTINF:-1 group-title="Local",Capture Device
av://v4l2:/dev/video0
#EXTINF:-1 group-title="Local",Memory
memory://#EXTM3U
#EXTINF:-1 group-title="Local",UDP Port
udp://127.0.0.1:9
EOF
# The second script: presses keys and reports what it sees.
#   wait:SECONDS  key:NAME  click:BUTTON (down, then up)  down:BUTTON  up:BUTTON
#   mouse:X:Y  sweep:X:Y0:Y1 (the pointer goes along column X from Y0 to Y1,
#   3 px every 5 ms)  await (go on when a list is open)  probe:LABEL
#   osd (the size of the OSD and the video output that draws it)
#   title (the playing channel's title as mpv has it, in hex)
#   group (the playing channel's group as the state file has it, in hex)
#   end (quit with status 7)
# For every URL mpv is given it logs the user agent and the referrer that go
# with it, as text and in hex.
cat > "$T/drive.lua" <<'EOF'
local msg = require "mp.msg"
local utils = require "mp.utils"
local steps = {}
for s in (mp.get_opt("drive-steps") or ""):gmatch("%S+") do table.insert(steps, s) end
local i = 0
local function hex(s) return (s:gsub(".", function(ch) return string.format("%02x", ch:byte()) end)) end
local function list_open() return mp.get_property_native("user-data/mpv/console/open") == true end
local function nextstep()
    i = i + 1
    local s = steps[i]
    if not s then return end
    local op, a, b = s:match("^(%a+):?([^:]*):?(.*)$")
    if op == "wait" then mp.add_timeout(tonumber(a), nextstep); return end
    -- the same step again until a list is open
    if op == "await" and not list_open() then i = i - 1; mp.add_timeout(0.005, nextstep); return end
    if op == "key" then mp.commandv("keypress", a)
    elseif op == "down" then mp.commandv("keydown", a)
    elseif op == "up" then mp.commandv("keyup", a)
    elseif op == "click" then
        mp.commandv("keydown", a)
        mp.add_timeout(0.05, function() mp.commandv("keyup", a); nextstep() end)
        return
    elseif op == "mouse" then mp.commandv("mouse", a, b)
    elseif op == "sweep" then
        local y, last = b:match("^(%d+):(%d+)$")
        y, last = tonumber(y), tonumber(last)
        local function move()
            mp.commandv("mouse", a, tostring(y))
            if y == last then mp.add_timeout(0.02, nextstep); return end
            y = y < last and math.min(y + 3, last) or math.max(y - 3, last)
            mp.add_timeout(0.005, move)
        end
        move()
        return
    elseif op == "probe" then
        msg.info("probe " .. a .. " list=" .. (list_open() and "open" or "closed"))
    elseif op == "osd" then
        local d = mp.get_property_native("osd-dimensions") or {}
        msg.info(string.format("osd=%dx%d vo=%s", d.w or 0, d.h or 0, mp.get_property("current-vo", "")))
    elseif op == "title" then
        msg.info("title-hex=" .. hex(mp.get_property("force-media-title", "")))
    elseif op == "group" then
        local f = io.open(mp.get_opt("iptv-state") or "", "r")
        local t = f and utils.parse_json(f:read("*a") or "")
        if f then f:close() end
        msg.info("group-hex=" .. hex(type(t) == "table" and type(t.group) == "string" and t.group or ""))
    elseif op == "end" then mp.commandv("quit", "7"); return end
    mp.add_timeout(0.02, nextstep)
end
mp.add_hook("on_load", 50, function()
    local ua, referrer = mp.get_property("user-agent", ""), mp.get_property("referrer", "")
    msg.info(string.format("load url=%s ua=%s referrer=%s", mp.get_property("stream-open-filename", ""), ua, referrer))
    msg.info("load-hex ua=" .. hex(ua) .. " referrer=" .. hex(referrer))
end)
mp.register_event("end-file", function(e) msg.info("end-file reason=" .. tostring(e.reason)) end)
mp.add_timeout(0.5, function() msg.info("scale=" .. mp.get_property("scale", "")) end)
mp.add_timeout(0, nextstep)
EOF

ALPHA='{"last":"http://127.0.0.1:9/alpha.m3u8","group":"News"}'
FULL_DISK=
STATE_DIR=   # 1: a directory takes the place of the state file
# more for --msg-level, for one run: ",input=trace" (mpv then logs every key
# section it enables) or ",statusline=status" (mpv then prints its OSD messages,
# as it has no window to show them in)
TRACE=
# mpv as `foyer-app iptv` starts it, but without a window, sound or terminal keys.
play() {     # STATE_JSON("" = first start) STEPS [PLAYLIST] -> $status, $T/log, $T/state.json
    rm -f "$T/state.json" "$T/state.json.tmp"
    [ -n "$1" ] && printf '%s\n' "$1" > "$T/state.json"
    [ -n "$FULL_DISK" ] && ln -s /dev/full "$T/state.json.tmp"
    [ -n "$STATE_DIR" ] && mkdir "$T/state.json"
    FOYER_GPU_PERF=no timeout 40 mpv --no-config --include="$ROOT/session/mpv/iptv.conf" \
        --force-window=no --vo=null --ao=null --input-terminal=no \
        --msg-level="all=error,iptv=info,drive=info$TRACE" \
        --script="$ROOT/session/mpv/iptv.lua" --script="$ROOT/session/mpv/gpu-perf.lua" \
        --script="$T/drive.lua" --script-opts-append="iptv-playlist=${3:-$T/list.m3u}" \
        --script-opts-append="iptv-state=$T/state.json" --script-opts-append="drive-steps=$2" \
        > "$T/log" 2>&1
    status=$?
    if grep -q 'Lua error' "$T/log"; then
        bad "a script failed in mpv: $(grep -m1 'Lua error' "$T/log")"
    fi
}
probe() { sed -n "s/^\[drive\] probe $1 list=//p" "$T/log"; }           # open, closed or nothing (not reached)
tuned() { sed -n 's/^\[iptv\] channel: //p' "$T/log" | tr '\n' ';'; }     # every channel tuned, in order
loaded() { sed -n 's/^\[drive\] load url=//p' "$T/log"; }                 # every URL handed to mpv
count() { grep -cE -- "$1" "$T/log"; }
hex() { od -An -tx1 | tr -d ' \n'; }                                      # stdin as hex, like the script's
# the favourites in the state file, sorted: of each URL the channel's part
favs() {
    sed -n 's/.*"favourites":{\([^}]*\)}.*/\1/p' "$T/state.json" 2>/dev/null | tr ',' '\n' |
        sed -e 's|^"http://127\.0\.0\.1:9/||' -e 's|\.m3u8":true$||' | sort | tr '\n' ','
}

if ! command -v mpv >/dev/null 2>&1 || ! command -v timeout >/dev/null 2>&1; then
    echo "skip  iptv.lua: no mpv (or no timeout) here"
else
    # Back with a list open: resumes Alpha News (News 1/3), opens the channel list twice
    play "$ALPHA" "wait:1 probe:start key:ENTER wait:0.5 probe:list key:BS wait:0.3 probe:bs key:ENTER wait:0.5 probe:list2 key:GO_BACK wait:0.3 probe:goback end"
    is "ENTER opens the channel list" "$(probe start) $(probe list)" "closed open"
    is "BS closes an open list" "$(probe bs)" "closed"
    is "GO_BACK closes an open list" "$(probe list2) $(probe goback)" "open closed"
    is "Back in a list: mpv keeps running" "$status" 7
    # (that foyer-app hands both scripts to mpv is checked with the stand-in mpv below)
    is "gpu-perf.lua next to iptv.lua in one mpv: the cheap scaler is set" "$(sed -n 's/^\[drive\] scale=//p' "$T/log")" "catmull_rom"
    # mpv's own user agent: what a channel without an #EXTVLCOPT line is loaded with
    OWN_UA=$(loaded | sed -n '1s/^.* ua=\(.*\) referrer=$/\1/p')

    # Back without a list
    play "$ALPHA" "wait:1 key:BS wait:2 probe:alive end"
    is "BS without a list leaves Live TV" "$status $(probe alive)" "0 "
    play "$ALPHA" "wait:1 key:GO_BACK wait:2 probe:alive end"
    is "GO_BACK without a list leaves Live TV" "$status $(probe alive)" "0 "

    # OK without a list; the pointer is somewhere on the screen
    play "$ALPHA" "wait:1 mouse:900:500 click:MBTN_LEFT wait:0.5 probe:ok end"
    is "MBTN_LEFT without a list opens the channel list" "$(probe ok) $status" "open 7"
    # the same with a pointer that moves during the press, as an air mouse in
    # the hand does: mpv would take that for the start of a window drag and
    # drop the key
    play "$ALPHA" "wait:1 mouse:900:500 down:MBTN_LEFT mouse:920:520 up:MBTN_LEFT wait:0.5 probe:ok end"
    is "MBTN_LEFT with a moving pointer opens the channel list too" "$(probe ok) $status" "open 7"

    # OK in a list: chooses the row Down moved to (News 3/3), wherever the pointer is
    play "$ALPHA" "wait:1 key:ENTER wait:0.5 key:DOWN wait:0.1 key:DOWN wait:0.1 mouse:5:5 click:MBTN_LEFT wait:0.5 probe:chosen end"
    is "MBTN_LEFT in a list tunes the highlighted channel and no other" "$(tuned)" "Alpha News [News 1/3];Charlie News [News 3/3];"
    is "MBTN_LEFT in a list: only that channel's URL is loaded" "$(loaded | sed 's/ ua=.*//' | tr '\n' ';')" \
        "http://127.0.0.1:9/alpha.m3u8;http://127.0.0.1:9/charlie.m3u8;"
    is "MBTN_LEFT in a list closes it by choosing" "$(probe chosen) $status" "closed 7"
    is "the chosen channel is saved as the last one" "$(grep -c 'charlie.m3u8' "$T/state.json" 2>/dev/null)" 1

    # The same on a real OSD. Printed on the terminal, as in the runs above, the
    # rows of a list have no place on the screen. Here mpv draws its OSD into a
    # picture of 960x540 (vo=kitty; iptv.conf forces the window), so the pointer
    # can lie on a row, as it does on the TV. The picture goes to the standard
    # output and is thrown away, and the messages are taken from a log file,
    # whose lines begin with the time and the level. The OSD font is the
    # launcher's: the sandbox has no font package, and without a font the
    # console fails when a list opens.
    play_osd() {     # STEPS -> $status, $T/log (Alpha News is resumed)
        printf '%s\n' "$ALPHA" > "$T/state.json"
        rm -f "$T/osd.log"
        timeout 40 mpv --no-config --include="$ROOT/session/mpv/iptv.conf" \
            --vo=kitty --vo-kitty-width=960 --vo-kitty-height=540 --ao=null --input-terminal=no \
            --osd-fonts-dir="$ROOT/foyer/data/fonts" "--osd-font=Inter Medium" --log-file="$T/osd.log" \
            --script="$ROOT/session/mpv/iptv.lua" --script="$T/drive.lua" \
            --script-opts-append="iptv-playlist=$T/list.m3u" --script-opts-append="iptv-state=$T/state.json" \
            --script-opts-append="drive-steps=$1" > /dev/null 2>&1
        status=$?
        sed 's/^\[[ 0-9.]*\]\[.\]//' "$T/osd.log" > "$T/log" 2>/dev/null
        if grep -q 'Lua error' "$T/log"; then
            bad "a script failed in mpv: $(grep -m1 'Lua error' "$T/log")"
        fi
    }
    if [ -d "$ROOT/foyer/data/fonts" ]; then
        # Down, Down: the highlight is on Charlie News (News 3/3). Then the
        # pointer crosses the screen from the bottom to the top, through the
        # middle, where the rows are: mpv's console moves the highlight to each
        # row the pointer passes and would leave it on the last one, Alpha
        # News. Then OK.
        play_osd "wait:1 mouse:5:5 key:ENTER wait:0.5 osd probe:list key:DOWN wait:0.1 key:DOWN wait:0.2 sweep:480:537:3 wait:0.1 click:MBTN_LEFT wait:0.5 probe:chosen end"
        is "a list on a real OSD: it is drawn by the video output, 960x540" \
            "$(sed -n 's/^\[drive\] osd=//p' "$T/log") $(probe list)" "960x540 vo=kitty open"
        is "MBTN_LEFT in a list after the pointer has moved over other rows: the highlighted channel is tuned" \
            "$(tuned) $(probe chosen) $status" "Alpha News [News 1/3];Charlie News [News 3/3]; closed 7"
        # the same with the pointer moving while the button is down
        play_osd "wait:1 mouse:5:5 key:ENTER wait:0.5 key:DOWN wait:0.1 key:DOWN wait:0.2 down:MBTN_LEFT sweep:480:537:3 up:MBTN_LEFT wait:0.5 probe:chosen end"
        is "MBTN_LEFT in a list while the pointer moves over other rows: the highlighted channel is tuned" \
            "$(tuned) $(probe chosen) $status" "Alpha News [News 1/3];Charlie News [News 3/3]; closed 7"
    else
        echo "skip  MBTN_LEFT in a list on a real OSD, with a moving pointer: no $ROOT/foyer/data/fonts for the OSD font (submodule foyer not checked out)"
    fi

    # first start: the group list (on News); Down = Sports; its channel list; Down = Echo Sports
    play "" "wait:1 probe:groups key:DOWN wait:0.1 click:MBTN_LEFT wait:0.5 probe:channels key:DOWN wait:0.1 click:MBTN_LEFT wait:0.5 probe:tuned end"
    is "first start opens the group list" "$(probe groups)" "open"
    is "choosing a group opens a channel list" "$(probe channels)" "open"
    is "the channel list is the chosen group's" "$(tuned)" "Echo Sports [Sports 2/2];"
    is "choosing the channel closes the list" "$(probe tuned) $status" "closed 7"

    # Back in a channel list that was reached through the group list leads back
    # to the group list, and Back there closes it. Esc is what Foyer sends for
    # the remote's Back. From Alpha News: Left = groups (on News), Down =
    # Sports, OK = its channels, Back = groups, on Sports: OK opens Sports
    # again, and Down, OK there tunes Echo Sports.
    for k in ESC BS GO_BACK; do
        play "$ALPHA" "wait:1 key:LEFT wait:0.4 key:DOWN wait:0.1 key:ENTER wait:0.4 probe:channels key:$k wait:0.4 probe:groups key:ENTER wait:0.4 key:DOWN wait:0.1 key:ENTER wait:0.4 probe:tuned end"
        is "$k in a group's channel list goes back to the group list" "$(probe channels) $(probe groups) $(probe tuned) $(tuned) $status" \
            "open open closed Alpha News [News 1/3];Echo Sports [Sports 2/2]; 7"
        play "$ALPHA" "wait:1 key:LEFT wait:0.4 key:ENTER wait:0.4 key:$k wait:0.4 probe:groups key:$k wait:0.4 probe:video end"
        is "$k twice: group list, then the picture; mpv keeps running" "$(probe groups) $(probe video) $status" "open closed 7"
    done
    play "$ALPHA" "wait:1 key:ENTER wait:0.4 probe:list key:ESC wait:0.4 probe:video end"
    is "ESC in a channel list opened with OK closes it, no group list follows" "$(probe list) $(probe video) $status" "open closed 7"
    # Favourites is empty: the group list stays, or Back would leave Live TV
    play "$ALPHA" "wait:1 key:LEFT wait:0.4 key:UP wait:0.1 key:ENTER wait:0.4 probe:groups key:ESC wait:0.4 probe:video end"
    is "choosing an empty group leaves the group list open" "$(probe groups) $(probe video) $status" "open closed 7"

    # The list keys (Back, OK) are switched on by a timer, 0.1 s after a list
    # has opened, and that timer is for its own list only. Here a group is
    # chosen as soon as the group list is open, so the group's channel list
    # takes its place before the timer of the group list has run; later a
    # list is closed as soon as it is open, and nothing follows it. With
    # input=trace mpv logs each key section it enables. The console enables
    # its own whenever a list opens or closes: that tells the lists apart in
    # the log.
    TRACE=,input=trace
    play "$ALPHA" "wait:1 key:LEFT await key:ENTER wait:0.5 probe:channels key:BS wait:0.4 probe:back key:BS wait:0.4 probe:closed key:ENTER await key:GO_BACK wait:0.5 probe:gone end"
    TRACE=
    # how often the list keys were enabled for one list, at most; and how
    # often after the last list was closed
    enabled=$(awk "/enable section 'input_forced_console'/ { n = 0 }
                   /enable section 'iptv-list'/ { if (++n > most) most = n }
                   END { print most + 0, n + 0 }" "$T/log")
    is "a list that takes the place of another has the list keys: Back, to the group list, and Back again" "$(probe channels) $(probe back) $(probe closed)" "open open closed"
    is "a list that takes the place of another: its keys are enabled once, not by the first list's timer too" "${enabled% *}" 1
    is "a list closed at once: its timer does not enable the list keys" "$(probe gone) ${enabled#* }" "closed 0"

    # Up is the previous channel of the group. Up at the first channel goes to
    # the last one, Down at the last one to the first. From Bravo News (2/3).
    play '{"last":"http://127.0.0.1:9/bravo.m3u8","group":"News"}' "wait:1 key:UP wait:0.3 key:UP wait:0.3 key:DOWN wait:0.3 end"
    is "UP tunes the previous channel; UP at the first and DOWN at the last channel of the group wrap around" "$(tuned)" \
        "Bravo News [News 2/3];Alpha News [News 1/3];Charlie News [News 3/3];Alpha News [News 1/3];"

    # Favourites. Right adds the playing channel and Right again takes it out:
    # Alpha, Bravo and Charlie are added, and Charlie is taken out again. Then
    # the Favourites list: Left opens the group list on News, Up goes to
    # Favourites, OK opens its channel list, OK tunes the first row, and Down
    # goes through the list.
    play "$ALPHA" "wait:1 key:RIGHT wait:0.2 key:DOWN wait:0.3 key:RIGHT wait:0.2 key:DOWN wait:0.3 key:RIGHT wait:0.2 key:RIGHT wait:0.2 key:LEFT wait:0.5 key:UP wait:0.1 key:ENTER wait:0.5 key:ENTER wait:0.5 key:DOWN wait:0.3 key:DOWN wait:0.3 end"
    is "RIGHT adds the playing channel to Favourites, RIGHT again takes it out: the Favourites list holds exactly the favourites" "$(tuned)" \
        "Alpha News [News 1/3];Bravo News [News 2/3];Charlie News [News 3/3];Alpha News [Favourites 1/2];Bravo News [Favourites 2/2];Alpha News [Favourites 1/2];"
    is "the favourites are in the state file" "$(favs)" "alpha,bravo,"
    # A restart with that state file: Alpha News is resumed in Favourites, and
    # the list is as it was. Then Alpha News is taken out, and mpv ends at once.
    saved=$(cat "$T/state.json" 2>/dev/null)
    play "$saved" "wait:1 key:DOWN wait:0.3 key:DOWN wait:0.3 key:RIGHT wait:0.2 end"
    is "after a restart the favourites are there again" "$(tuned)" \
        "Alpha News [Favourites 1/2];Bravo News [Favourites 2/2];Alpha News [Favourites 1/2];"
    is "a favourite taken out is gone from the state file at once" "$(favs)" "bravo,"

    # the parser: Down six times through "All channels", from Delta Sports (4/5)
    play '{"last":"http://127.0.0.1:9/delta.m3u8","group":"All channels"}' \
        "wait:1 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 end"
    is "parser: 5 of the 13 entries are channels" "$(sed -n 's/^\[iptv\] \([0-9]* channels in [0-9]* groups\) from .*/\1/p' "$T/log")" \
        "5 channels in 2 groups"
    is "parser: no [Geo-blocked] entry, no local entry" "$(tuned)" \
        "Delta Sports [All channels 4/5];Echo Sports [All channels 5/5];Alpha News [All channels 1/5];Bravo News [All channels 2/5];Charlie News [All channels 3/5];Delta Sports [All channels 4/5];Echo Sports [All channels 5/5];"
    is "parser: only network URLs are handed to mpv" "$(loaded | grep -vc '^http://127\.0\.0\.1:9/[a-z]*\.m3u8 ')" 0
    is "parser: #EXTVLCOPT user agent and referrer reach their channel" \
        "$(loaded | grep -c '^http://127.0.0.1:9/delta.m3u8 ua=TestAgent/1.0 referrer=http://127.0.0.1:9/ref$')" 2
    is "parser: and no other channel" "$(loaded | grep -v '/delta.m3u8 ' | grep -cE 'TestAgent|/ref')" 0

    # A line of more than 4096 bytes is not read. Three of them here: the
    # #EXTINF line of an entry (after an entry that has no URL line, whose
    # title must not pass to the URL that follows), a URL line (before a URL
    # without an #EXTINF line, which must not get its title) and a user agent
    # line (its entry stays, with mpv's own user agent). The entries before,
    # between and after keep title, place and user agent. In the group Edge:
    # a URL line of 4096 bytes is read, one of 4097 bytes is not.
    pad() { head -c "$1" /dev/zero | tr '\000' x; }
    {
        printf '#EXTM3U\n'
        printf '#EXTINF:-1 group-title="News",Before\n#EXTVLCOPT:http-user-agent=BeforeAgent/1.0\nhttp://127.0.0.1:9/before.m3u8\n'
        printf '#EXTINF:-1 group-title="News",No Stream\n'
        printf '#EXTINF:-1 group-title="News",%s\nhttp://127.0.0.1:9/longinf.m3u8\n' "$(pad 4100)"
        printf '#EXTINF:-1 group-title="News",Long URL\nhttp://127.0.0.1:9/%s.m3u8\nhttp://127.0.0.1:9/orphan.m3u8\n' "$(pad 4100)"
        printf '#EXTINF:-1 group-title="News",Long Option\n#EXTVLCOPT:http-referrer=http://127.0.0.1:9/kept\n'
        printf '#EXTVLCOPT:http-user-agent=%s\nhttp://127.0.0.1:9/longopt.m3u8\n' "$(pad 4100)"
        printf '#EXTINF:-1 group-title="News",After\n#EXTVLCOPT:http-user-agent=AfterAgent/1.0\nhttp://127.0.0.1:9/after.m3u8\n'
        printf '#EXTINF:-1 group-title="Edge",At The Limit\nhttp://127.0.0.1:9/%s.m3u8\n' "$(pad 4072)"
        printf '#EXTINF:-1 group-title="Edge",Over The Limit\nhttp://127.0.0.1:9/%s.m3u8\n' "$(pad 4073)"
    } > "$T/long.m3u"
    play '{"last":"http://127.0.0.1:9/before.m3u8","group":"News"}' \
        "wait:1 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 end" "$T/long.m3u"
    is "parser: a line of 4096 bytes is read, a longer one is not" \
        "$(awk '/"Edge"/ { getline; printf "%d ", length($0) }' "$T/long.m3u")$(sed -n 's/^\[iptv\] \([0-9]* channels in [0-9]* groups\) from .*/\1/p' "$T/log")" \
        "4096 4097 4 channels in 2 groups"
    is "parser: an entry with an over-long #EXTINF or URL line is left out, the others keep title and place" "$(tuned)" \
        "Before [News 1/3];Long Option [News 2/3];After [News 3/3];Before [News 1/3];"
    is "parser: the others keep their user agents, and an over-long #EXTVLCOPT line is left out by itself" \
        "$(loaded | sed 's|^http://127.0.0.1:9/||' | tr '\n' ';')" \
        "before.m3u8 ua=BeforeAgent/1.0 referrer=;longopt.m3u8 ua=$OWN_UA referrer=http://127.0.0.1:9/kept;after.m3u8 ua=AfterAgent/1.0 referrer=;before.m3u8 ua=BeforeAgent/1.0 referrer=;"

    # Titles and group names from the playlist. Control characters go: here ESC
    # and U+0092, which the OSD of mpv 0.41 reads as the start of its escape
    # code. Each becomes a blank: in the second title the bytes around a U+0092
    # would make another one (c2, c2 92, 92) if it were only taken out. The
    # same for a user agent and a referrer, which go into the HTTP request. The
    # bytes fd, fe and ff go too: they are the escape codes of mpv 0.40's OSD
    # and occur in no UTF-8 text, and with them go the other bytes that occur
    # in none (c0, c1, f5 to fc). A title in valid UTF-8 stays as it is: here
    # characters of 2, 3 and 4 bytes, with lead bytes next to the ones that go
    # (c2, f4) and a second byte from the range of the C1 characters (80, 99).
    # A group named like one of the built-in lists gets another name and keeps
    # its channel.
    UTF8=$(printf 'Caf\303\251 \302\251 \342\200\231 \342\202\254 \360\237\223\272 \364\217\277\275')
    {
        printf '#EXTM3U\n'
        printf '#EXTINF:-1 group-title="News",Bad\033Title\302\222a1{\\fs200}X\n'
        printf 'http://127.0.0.1:9/ctl.m3u8\n'
        printf '#EXTINF:-1 group-title="News",Nested\302\302\222\222Title\n'
        printf 'http://127.0.0.1:9/nested.m3u8\n'
        printf '#EXTINF:-1 group-title="News",Odd Agent\n'
        printf '#EXTVLCOPT:http-user-agent=\001Odd\033Agent\001\n'
        printf '#EXTVLCOPT:http-referrer=http://127.0.0.1:9/re\033f\n'
        printf 'http://127.0.0.1:9/agent.m3u8\n'
        printf '#EXTINF:-1 group-title="Favourites",Named Like Favourites\n'
        printf 'http://127.0.0.1:9/fav.m3u8\n'
        printf '#EXTINF:-1 group-title="All channels;News",Named Like All Channels\n'
        printf 'http://127.0.0.1:9/all.m3u8\n'
        printf '#EXTINF:-1 group-title="Bad\033Group\302\222a1{\\fs200}X",In A Bad Group\n'
        printf 'http://127.0.0.1:9/ctlgroup.m3u8\n'
        printf '#EXTINF:-1 group-title="Old\375Escape\376Codes\377Group",Old\375Escape\376Codes\377Title\n'
        printf 'http://127.0.0.1:9/oldcodes.m3u8\n'
        printf '#EXTINF:-1 group-title="News",All\300The\301Bytes\365\366\367\370\371\372\373\374\375\376\377End\n'
        printf 'http://127.0.0.1:9/allbytes.m3u8\n'
        printf '#EXTINF:-1 group-title="News",%s\n' "$UTF8"
        printf 'http://127.0.0.1:9/utf8.m3u8\n'
    } > "$T/odd.m3u"
    play '{"last":"http://127.0.0.1:9/ctl.m3u8","group":"News"}' "wait:1 title end" "$T/odd.m3u"
    is "parser: a title loses its control characters" "$(sed -n 's/^\[drive\] title-hex=//p' "$T/log")" \
        "$(printf 'Bad Title a1{\\fs200}X' | hex)"
    play '{"last":"http://127.0.0.1:9/nested.m3u8","group":"News"}' "wait:1 title end" "$T/odd.m3u"
    is "parser: the bytes around a control character do not make a new one" "$(sed -n 's/^\[drive\] title-hex=//p' "$T/log")" \
        "$(printf 'Nested\302 \222Title' | hex)"
    play '{"last":"http://127.0.0.1:9/agent.m3u8","group":"News"}' "wait:1 end" "$T/odd.m3u"
    is "parser: a user agent and a referrer lose their control characters" "$(sed -n 's/^\[drive\] load-hex //p' "$T/log")" \
        "ua=$(printf 'Odd Agent' | hex) referrer=$(printf 'http://127.0.0.1:9/re f' | hex)"
    # (no group in these state files: the channel is resumed in its own group)
    play '{"last":"http://127.0.0.1:9/ctlgroup.m3u8"}' "wait:1 group end" "$T/odd.m3u"
    is "parser: a group name loses its control characters" "$(sed -n 's/^\[drive\] group-hex=//p' "$T/log")" \
        "$(printf 'Bad Group a1{\\fs200}X' | hex)"
    play '{"last":"http://127.0.0.1:9/oldcodes.m3u8"}' "wait:1 title group end" "$T/odd.m3u"
    is "parser: a title loses the bytes fd, fe and ff (OSD escape codes of mpv 0.40)" \
        "$(sed -n 's/^\[drive\] title-hex=//p' "$T/log")" "$(printf 'Old Escape Codes Title' | hex)"
    is "parser: and so does a group name" \
        "$(sed -n 's/^\[drive\] group-hex=//p' "$T/log")" "$(printf 'Old Escape Codes Group' | hex)"
    # all 13 of them, each one a blank: 11 lie between "Bytes" and "End"
    play '{"last":"http://127.0.0.1:9/allbytes.m3u8","group":"News"}' "wait:1 title end" "$T/odd.m3u"
    is "parser: a title loses every byte that never occurs in UTF-8 (c0, c1, f5 to ff)" \
        "$(sed -n 's/^\[drive\] title-hex=//p' "$T/log")" "$(printf 'All The Bytes%11sEnd' '' | hex)"
    play '{"last":"http://127.0.0.1:9/utf8.m3u8","group":"News"}' "wait:1 title end" "$T/odd.m3u"
    is "parser: a title in valid UTF-8, with characters of 2, 3 and 4 bytes, stays as it is" \
        "$(sed -n 's/^\[drive\] title-hex=//p' "$T/log")" "$(printf '%s' "$UTF8" | hex)"
    # the built-in Favourites is empty here, so the channel is found in its own group
    play '{"last":"http://127.0.0.1:9/fav.m3u8","group":"Favourites"}' "wait:1 end" "$T/odd.m3u"
    is "parser: a playlist group called Favourites is kept apart from the built-in list" "$(tuned)" \
        "Named Like Favourites [Favourites (playlist) 1/1];"
    play '{"last":"http://127.0.0.1:9/all.m3u8","group":"All channels (playlist)"}' "wait:1 end" "$T/odd.m3u"
    is "parser: a playlist group called All channels is kept apart from the built-in list" "$(tuned)" \
        "Named Like All Channels [All channels (playlist) 1/1];"

    # More shapes of entries.
    # Labels: an entry is left out for a label in square brackets, [Geo-blocked]
    # or [Not 24/7], also when one pair of brackets holds several, separated by
    # ";", as iptv-org writes them. Other text in brackets is no label.
    # Titles: what follows the attributes, whatever the title and the attribute
    # values hold: quotes and commas in the title, a comma in a quoted value.
    # Without attributes, what follows the first comma.
    # Scheme: in upper case it is handed to mpv in lower case, the rest of the
    # URL as it is.
    cat > "$T/shapes.m3u" <<'EOF'
#EXTM3U
#EXTINF:-1 group-title="Labels",Kept
http://127.0.0.1:9/kept.m3u8
#EXTINF:-1 group-title="Labels",Blocked (720p) [Geo-blocked]
http://127.0.0.1:9/geo.m3u8
#EXTINF:-1 group-title="Labels",Part Time (720p) [Not 24/7]
http://127.0.0.1:9/part.m3u8
#EXTINF:-1 group-title="Labels",Both (1080p) [Not 24/7;Geo-blocked]
http://127.0.0.1:9/both.m3u8
#EXTINF:-1 group-title="Labels",Both With Blanks [ Geo-blocked ; Not 24/7 ]
http://127.0.0.1:9/blanks.m3u8
#EXTINF:-1 group-title="Labels",One Of Two [HD;Not 24/7]
http://127.0.0.1:9/oneoftwo.m3u8
#EXTINF:-1 group-title="Labels",Sharp [HD]
http://127.0.0.1:9/hd.m3u8
#EXTINF:-1 group-title="Labels",News [1080p]
http://127.0.0.1:9/1080p.m3u8
#EXTINF:-1 group-title="Labels",Almost [Geo-blocked in Europe]
http://127.0.0.1:9/almost.m3u8
#EXTINF:-1 group-title="Labels",Labelled Later (720p) [HD] [Geo-blocked]
http://127.0.0.1:9/later.m3u8
#EXTINF:-1 tvg-name="x, y" group-title="Titles",Comma, In "Title"
http://127.0.0.1:9/comma.m3u8
#EXTINF:-1 group-title="Titles",He said "hi", then left
http://127.0.0.1:9/quote.m3u8
#EXTINF:-1 tvg-id="v" http-user-agent="Mozilla/5.0 (KHTML, like Gecko)" group-title="Titles",After A Comma In A Value
http://127.0.0.1:9/value.m3u8
#EXTINF:-1,No Attributes, "Quoted", More
http://127.0.0.1:9/noattr.m3u8
#EXTINF:-1,Upper Case Scheme
HTTP://127.0.0.1:9/Upper/Case.M3U8
#EXTINF:-1 tvg-chno=5 tvg-name="a, b" group-title="Unquoted",Unquoted First
http://127.0.0.1:9/unquoted1.m3u8
#EXTINF:-1 group-title=Unquoted tvg-name="c, d",Unquoted Group
http://127.0.0.1:9/unquoted2.m3u8
#EXTINF:-1 group-title="Twice;Twice; Twice ",Named Twice
http://127.0.0.1:9/twice1.m3u8
#EXTINF:-1 group-title="Twice",Named Once
http://127.0.0.1:9/twice2.m3u8
#EXTINF:-1 tvg-id="a"group-title="Odd",No Blank Between
http://127.0.0.1:9/odd1.m3u8
#EXTINF:-1 radio group-title="Odd",Bare Key
http://127.0.0.1:9/odd2.m3u8
#EXTINF:-1 group-title='Quoted Odd',Single Quoted Group
http://127.0.0.1:9/single.m3u8
#EXTINF:-1 group-title='Quoted Odd' group-title="Quote Fallback",Single Then Double
http://127.0.0.1:9/single2.m3u8
#EXTINF:-1 group-title=Children's,Apostrophe Group
http://127.0.0.1:9/apostrophe.m3u8
EOF
    play '{"last":"http://127.0.0.1:9/kept.m3u8","group":"Labels"}' \
        "wait:1 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 key:DOWN wait:0.3 end" "$T/shapes.m3u"
    is "parser: entries labelled [Geo-blocked] or [Not 24/7], alone or together in one pair of brackets or in a later pair, are left out; other text in brackets is no label" \
        "$(tuned)" "Kept [Labels 1/4];Sharp [HD] [Labels 2/4];News [1080p] [Labels 3/4];Almost [Geo-blocked in Europe] [Labels 4/4];Kept [Labels 1/4];"
    play '{"last":"http://127.0.0.1:9/comma.m3u8","group":"Titles"}' "wait:1 key:DOWN wait:0.3 key:DOWN wait:0.3 end" "$T/shapes.m3u"
    is "parser: the title is what follows the attributes, with its quotes and commas, also after a comma in an attribute value" \
        "$(tuned)" 'Comma, In "Title" [Titles 1/3];He said "hi", then left [Titles 2/3];After A Comma In A Value [Titles 3/3];'
    play '{"last":"http://127.0.0.1:9/noattr.m3u8"}' "wait:1 key:DOWN wait:0.3 end" "$T/shapes.m3u"
    is "parser: without attributes the title is what follows the first comma" \
        "$(tuned)" 'No Attributes, "Quoted", More [Other 1/4];Upper Case Scheme [Other 2/4];'
    is "parser: a scheme in upper case is handed to mpv in lower case, the rest of the URL as it is" \
        "$(loaded | sed 's/ ua=.*//' | tr '\n' ';')" "http://127.0.0.1:9/noattr.m3u8;http://127.0.0.1:9/Upper/Case.M3U8;"
    # the state file holds the URL as it was handed to mpv: it resumes there
    play '{"last":"http://127.0.0.1:9/Upper/Case.M3U8"}' "wait:1 end" "$T/shapes.m3u"
    is "parser: a channel whose URL had a scheme in upper case is resumed at the next start" \
        "$(tuned)" "Upper Case Scheme [Other 2/4];"
    # Attributes without quotes (key=value) are stepped over as well: the title
    # is not taken from the comma in a quoted value after them, and the group
    # can be one of them
    play '{"last":"http://127.0.0.1:9/unquoted1.m3u8","group":"Unquoted"}' "wait:1 key:DOWN wait:0.3 end" "$T/shapes.m3u"
    is "parser: attributes without quotes, also as the group, before a quoted value with a comma" \
        "$(tuned)" "Unquoted First [Unquoted 1/2];Unquoted Group [Unquoted 2/2];"
    # a group named twice in one group-title (also with blanks around it) lists
    # the channel once
    play '{"last":"http://127.0.0.1:9/twice1.m3u8","group":"Twice"}' "wait:1 key:DOWN wait:0.3 key:DOWN wait:0.3 end" "$T/shapes.m3u"
    is "parser: a group named twice in one group-title lists the channel once" \
        "$(tuned)" "Named Twice [Twice 1/2];Named Once [Twice 2/2];Named Twice [Twice 1/2];"
    # Lines the attributes cannot be stepped through on (no blank before an
    # attribute, a key without a value): the title as before, and the group
    # from group-title="..." anywhere on the line, as the parser before r25 did
    play '{"last":"http://127.0.0.1:9/odd1.m3u8","group":"Odd"}' "wait:1 key:DOWN wait:0.3 end" "$T/shapes.m3u"
    is "parser: a line whose attributes cannot be stepped through keeps its group" \
        "$(tuned)" "No Blank Between [Odd 1/2];Bare Key [Odd 2/2];"
    # A value in single quotes is not read: a single quote ends the stepping.
    # So a group in single quotes is no group, as before r25, and its quotes
    # never become part of a group name.
    play '{"last":"http://127.0.0.1:9/single.m3u8"}' "wait:1 end" "$T/shapes.m3u"
    is "parser: a group in single quotes is not read" "$(tuned)" "Single Quoted Group [Other 3/4];"
    # A quote in an unquoted value ends the stepping too: the value is not
    # read, also not the part before the quote
    play '{"last":"http://127.0.0.1:9/apostrophe.m3u8"}' "wait:1 end" "$T/shapes.m3u"
    is "parser: an unquoted group with a quote in it is not read" "$(tuned)" "Apostrophe Group [Other 4/4];"
    # After the attribute the stepping ended at, the group comes from
    # group-title="..." elsewhere on the line, as on the lines above
    play '{"last":"http://127.0.0.1:9/single2.m3u8"}' "wait:1 end" "$T/shapes.m3u"
    is "parser: after a value in single quotes the group comes from group-title=\"...\" on the line" \
        "$(tuned)" "Single Then Double [Quote Fallback 1/1];"

    # A playlist that cannot be read: a directory in its place. The error is
    # logged and the script goes on: its message for a playlist without channels
    # shows (mpv prints it here, see TRACE, and again after each line that it
    # logs meanwhile) and its keys are there, so Back leaves Live TV.
    mkdir "$T/nolist.m3u"
    TRACE=,statusline=status
    play "" "wait:1 probe:up key:BS wait:2 probe:alive end" "$T/nolist.m3u"
    TRACE=
    is "a playlist that cannot be read: the error is logged" "$(count "^\[iptv\] cannot read '$T/nolist.m3u': ")" 1
    is "a playlist that cannot be read: the message for no channels shows" \
        "$(grep -m1 '^Live TV: no channels' "$T/log")" "Live TV: no channels in the playlist"
    is "a playlist that cannot be read: BS leaves Live TV" "$(probe up) $status $(probe alive)" "closed 0 "

    # a dead channel: nothing listens on its port, so the open fails at once
    # (iptv.conf has no second try for a connection that fails)
    play "$ALPHA" "wait:2 end"
    is "No signal when a channel cannot be opened" \
        "$(count 'end-file reason=error') $(count '^\[iptv\] no signal: Alpha News')" "1 1"

    # a full disk: the write only fails when the file is closed. (A state file
    # that became the link to /dev/full must not be read: it never ends.)
    if [ -c /dev/full ]; then
        FULL_DISK=1
        play "$ALPHA" "wait:1 end"
        FULL_DISK=
        if [ -L "$T/state.json" ]; then
            bad "full disk: the partial file replaced the old state file"
        else
            is "full disk: the old state file is kept" "$(cat "$T/state.json" 2>/dev/null)" "$ALPHA"
        fi
        if [ ! -e "$T/state.json.tmp" ] && [ ! -L "$T/state.json.tmp" ]; then
            ok "full disk: the partial file is removed"
        else
            bad "full disk: the partial file is still there: $(ls -l "$T/state.json.tmp" 2>&1)"
        fi
        is "full disk: a warning for the failed save" "$(count '^\[iptv\] cannot write')" 1
    else
        echo "skip  full disk: no /dev/full here"
    fi

    # The state file's place is taken by a directory: the new file is written
    # but cannot be renamed into place. A warning, and the new file is taken
    # away. (The script starts as on a first start: the directory cannot be
    # read.) First start: the group list on News; Down = Sports; Down = Echo.
    STATE_DIR=1
    play "" "wait:1 key:DOWN wait:0.1 click:MBTN_LEFT wait:0.5 key:DOWN wait:0.1 click:MBTN_LEFT wait:0.5 end"
    STATE_DIR=
    is "state path taken by a directory: the channel is tuned all the same" "$(tuned)" "Echo Sports [Sports 2/2];"
    is "state path taken by a directory: a warning for the failed save" "$(count "^\[iptv\] cannot write $T/state.json: ")" 1
    if [ ! -e "$T/state.json.tmp" ]; then
        ok "state path taken by a directory: the new file is removed"
    else
        bad "state path taken by a directory: the new file is still there: $(ls -l "$T/state.json.tmp" 2>&1)"
    fi
    rmdir "$T/state.json"

    # a stream that ends: 0.1 s of silence (WAV, 8 kHz mono), served once by nc.
    # Its length is announced: iptv.conf makes mpv reconnect to a stream that
    # breaks off, for longer than this test waits.
    if command -v nc >/dev/null 2>&1; then
        {
            printf 'RIFF\104\003\000\000WAVEfmt \020\000\000\000\001\000\001\000'
            printf '\100\037\000\000\100\037\000\000\001\000\010\000data\040\003\000\000'
            head -c 800 /dev/zero | tr '\000' '\200'
        } > "$T/clip.wav"
        # the first of these ports that nc can listen on (it ends at once on a taken one)
        PORT=
        for p in 18473 18474 18475 18476; do
            { printf 'HTTP/1.0 200 OK\r\nContent-Type: audio/wav\r\nContent-Length: 844\r\n\r\n'; cat "$T/clip.wav"; } |
                timeout 20 nc -l -s 127.0.0.1 -p "$p" >/dev/null 2>&1 &
            sleep 0.5
            if kill -0 $! 2>/dev/null; then PORT=$p; break; fi
        done
        if [ -n "$PORT" ]; then
            printf '#EXTM3U\n#EXTINF:-1 group-title="News",Ending Stream\nhttp://127.0.0.1:%s/clip.wav\n' "$PORT" > "$T/ending.m3u"
            play "{\"last\":\"http://127.0.0.1:$PORT/clip.wav\",\"group\":\"News\"}" "wait:2 end" "$T/ending.m3u"
            kill $! 2>/dev/null
        fi
        wait
        if [ -n "$PORT" ]; then
            is "No signal when a stream ends" \
                "$(count 'end-file reason=eof') $(count '^\[iptv\] no signal: Ending Stream')" "1 1"
        else
            echo "skip  No signal when a stream ends: none of the ports 18473 to 18476 is free for the test server"
        fi

        # A server that takes the connection and never answers: nc, which runs
        # `sleep` for the one that connects. It listens on the first of these
        # ports that is free. The playlist: that server, then a dead channel.
        silent() {   # -> $PORT ("" = no port is free), $T/silent.m3u; the server is the job $!
            PORT=
            for p in 18477 18478 18479 18480; do
                timeout 40 nc -l -s 127.0.0.1 -p "$p" -e sleep 40 >/dev/null 2>&1 &
                sleep 0.5
                if kill -0 $! 2>/dev/null; then PORT=$p; break; fi
            done
            {
                printf '#EXTM3U\n#EXTINF:-1 group-title="News",Silent Server\nhttp://127.0.0.1:%s/silent.m3u8\n' "$PORT"
                printf '#EXTINF:-1 group-title="News",Dead\nhttp://127.0.0.1:9/dead.m3u8\n'
            } > "$T/silent.m3u"
        }
        # the channel is changed while mpv still waits for that server: the
        # stream is stopped, which is no "No signal"; the dead channel after it is one
        silent
        if [ -n "$PORT" ]; then
            play "{\"last\":\"http://127.0.0.1:$PORT/silent.m3u8\",\"group\":\"News\"}" "wait:1 key:DOWN wait:1 end" "$T/silent.m3u"
            kill $! 2>/dev/null
            wait
            is "a channel change ends the old stream with 'stop'" "$(tuned) $(count 'end-file reason=stop')" \
                "Silent Server [News 1/2];Dead [News 2/2]; 1"
            is "No signal only for a stream that failed or ended" \
                "$(count '^\[iptv\] no signal') $(count '^\[iptv\] no signal: Dead')" "$(count 'end-file reason=(error|eof)') 1"
        else
            echo "skip  a channel change, no No signal: none of the ports 18477 to 18480 is free for the test server"
        fi
        # nobody changes the channel: mpv gives up after iptv.conf's
        # network-timeout (15 s), once
        silent
        if [ -n "$PORT" ]; then
            play "{\"last\":\"http://127.0.0.1:$PORT/silent.m3u8\",\"group\":\"News\"}" "wait:20 end" "$T/silent.m3u"
            kill $! 2>/dev/null
            wait
            is "No signal within 20 s when the server never answers" \
                "$(count 'end-file reason=error') $(count '^\[iptv\] no signal: Silent Server')" "1 1"
        else
            echo "skip  No signal when the server never answers: none of the ports 18477 to 18480 is free for the test server"
        fi
    else
        echo "skip  No signal when a stream ends or the server never answers, a channel change: no nc here"
    fi
fi

# ---- the accepted schemes, against mpv's list ----------------------------------------
# iptv.lua may take only protocols that mpv marks as safe network protocols
# (safe_protos in mpv 0.41's stream/stream_lavf.c, plus rtsp and rtsps): what
# arrives over any other one, udp:// among them, may open local files.
safe=" http https mms mmsh mmst rist rtmp rtmpe rtmps rtmpt rtmpte rtmpts rtp rtsp rtsps srt srtp "
schemes=$(sed -n '/^local SCHEMES = {/,/}/p' "$ROOT/session/mpv/iptv.lua" | grep -o '[a-z0-9]* = true' | sed 's/ = true//')
unsafe=
for s in $schemes; do
    case "$safe" in *" $s "*) ;; *) unsafe="$unsafe $s" ;; esac
done
if [ -n "$schemes" ]; then is "parser: every accepted scheme is one mpv marks network-safe" "$unsafe" ""
else bad "setup: the SCHEMES table was not found in iptv.lua"; fi

# ---- foyer-app iptv: the playlist cache -------------------------------------------
mkdir -p "$T/bin" "$T/conf" "$T/stub" "$T/nolua" "$T/noconf"
sed "s|/usr/lib/foyer/mpv|$ROOT/session/mpv|g" "$ROOT/session/bin/foyer-app" > "$T/bin/foyer-app"
grep -q "$ROOT/session/mpv" "$T/bin/foyer-app" || { echo "FAIL  setup: no mpv script path found in foyer-app"; exit 1; }
# the same with a script directory that has no iptv.lua, and one that has no
# iptv.conf (the copies keep their name: foyer-app takes the app from a name
# like foyer-NAME)
sed "s|/usr/lib/foyer/mpv|$T/nolua|g" "$ROOT/session/bin/foyer-app" > "$T/nolua/foyer-app"
cp "$ROOT/session/mpv/iptv.conf" "$T/nolua/"
sed "s|/usr/lib/foyer/mpv|$T/noconf|g" "$ROOT/session/bin/foyer-app" > "$T/noconf/foyer-app"
cp "$ROOT/session/mpv/iptv.lua" "$T/noconf/"
# curl: logs the call and "fetches" a playlist that names its URL; fails while
# $STUB_DIR/offline exists, and brings a web page instead of a playlist while
# $STUB_DIR/junk exists
cat > "$T/bin/curl" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_DIR/curl.log"
[ -e "$STUB_DIR/offline" ] && exit 7
out=; url=
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out=$2; shift ;;
        --max-time|--connect-timeout|--max-filesize|--proto|--proto-redir) shift ;;
        -*) ;;
        *) url=$1 ;;
    esac
    shift
done
if [ -e "$STUB_DIR/junk" ]; then
    printf '<html>not a playlist</html>\n' > "$out"
else
    printf '#EXTM3U\n#EXTINF:-1,From %s\nhttp://127.0.0.1:9/x.m3u8\n' "$url" > "$out"
fi
EOF
# mpv: logs the call and ends as if closed with Back
cat > "$T/bin/mpv" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_DIR/mpv.log"
EOF
chmod +x "$T/bin/curl" "$T/bin/mpv"

LIST=$T/state/iptv/playlist.m3u
HDR=0
app() {      # [FOYER_APP_COPY] -> $status, $T/err; $HDR = 1 for an HDR session
    STUB_DIR="$T/stub" PATH="$T/bin:$PATH" FOYER_CONF="$T/conf" XDG_STATE_HOME="$T/state" FOYER_HDR="$HDR" \
        sh "${1:-$T/bin/foyer-app}" iptv > /dev/null 2> "$T/err"
    status=$?
}
fetches() { lines "$T/stub/curl.log"; }
starts() { lines "$T/stub/mpv.log"; }
source_of() { sed -n 's/^#EXTINF:-1,From //p' "$LIST" 2>/dev/null; }

if [ -x /usr/local/bin/mpv ] || [ -x /usr/local/bin/curl ] || [ -x /usr/local/sbin/mpv ] || [ -x /usr/local/sbin/curl ]; then
    echo "skip  foyer-app iptv: a real mpv or curl in /usr/local comes before the stand-ins"
else
    echo "http://one.invalid/list.m3u" > "$T/conf/iptv.url"
    app
    is "foyer-app iptv: the first start fetches the playlist" "$(fetches) $(source_of)" "1 http://one.invalid/list.m3u"
    is "foyer-app iptv: mpv is started with the cached copy" \
        "$status $(grep -c -- "--script-opts-append=iptv-playlist=$LIST " "$T/stub/mpv.log" 2>/dev/null)" "0 1"
    # all of it, in mpv's own order: without --no-config the user's mpv.conf would
    # apply, without iptv.lua there is no channel browser
    is "foyer-app iptv: mpv gets no user config, iptv.conf, the channel browser, the list, the state file and gpu-perf.lua" \
        "$(cat "$T/stub/mpv.log" 2>/dev/null)" \
        "--no-config --include=$ROOT/session/mpv/iptv.conf --script=$ROOT/session/mpv/iptv.lua --script-opts-append=iptv-playlist=$LIST --script-opts-append=iptv-state=$T/state/iptv/state.json --script=$ROOT/session/mpv/gpu-perf.lua"
    is "foyer-app iptv: the fetch gives up connecting after 5 s" "$(grep -c -- '--connect-timeout 5 ' "$T/stub/curl.log")" 1
    is "foyer-app iptv: the fetch takes 8 MiB at most" "$(grep -c -- '--max-filesize 8388608 ' "$T/stub/curl.log")" 1
    is "foyer-app iptv: the fetch takes http and https only, also where the server sends it on" \
        "$(grep -c -- '--proto =http,https --proto-redir =http,https ' "$T/stub/curl.log")" 1
    app
    is "foyer-app iptv: a second start within 12 h does not fetch" "$(fetches) $(starts)" "1 2"

    echo "http://two.invalid/list.m3u" > "$T/conf/iptv.url"
    app
    is "foyer-app iptv: a changed URL is fetched at once" "$(fetches) $(source_of)" "2 http://two.invalid/list.m3u"
    app
    is "foyer-app iptv: and then cached again" "$(fetches) $(starts)" "2 4"

    echo "http://three.invalid/list.m3u" > "$T/conf/iptv.url"
    : > "$T/stub/offline"
    app
    is "foyer-app iptv: a failing fetch keeps the old list" "$(fetches) $(source_of) $(starts) $status" \
        "3 http://two.invalid/list.m3u 5 0"
    is "foyer-app iptv: a failing fetch is reported" "$(grep -c 'could not refresh http://three.invalid/list.m3u' "$T/err")" 1
    rm -f "$T/stub/offline"
    app
    is "foyer-app iptv: a failed fetch is tried again at the next start" "$(fetches) $(source_of)" "4 http://three.invalid/list.m3u"

    # the fetch "works" but brings a web page (a login page, an error page)
    echo "http://four.invalid/list.m3u" > "$T/conf/iptv.url"
    : > "$T/stub/junk"
    app
    is "foyer-app iptv: a fetched file that is no playlist is not taken" "$(fetches) $(source_of) $(starts) $status" \
        "5 http://three.invalid/list.m3u 7 0"
    is "foyer-app iptv: it is reported, and nothing of it is left" \
        "$(grep -c 'could not refresh http://four.invalid/list.m3u' "$T/err") $(cd "$T/state/iptv" && echo *)" \
        "1 playlist.m3u playlist.url"
    rm -f "$T/stub/junk"
    echo "http://three.invalid/list.m3u" > "$T/conf/iptv.url"

    # 13 hours later
    touch -d "$(date -d "@$(( $(date +%s) - 46800 ))" '+%Y-%m-%d %H:%M:%S')" "$LIST"
    app
    is "foyer-app iptv: a list older than 12 h is fetched again" "$(fetches) $(starts)" "6 8"

    rm -rf "$T/state"
    : > "$T/stub/offline"
    app
    is "foyer-app iptv: no list and no network: fails without starting mpv" \
        "$status $(starts) $(grep -c 'no channel list' "$T/err")" "127 8 1"
    rm -f "$T/stub/offline"

    app "$T/nolua/foyer-app"
    is "foyer-app iptv: a missing iptv.lua is reported, mpv not started" \
        "$status $(starts) $(grep -c "missing $T/nolua/iptv.lua" "$T/err")" "127 8 1"
    app "$T/noconf/foyer-app"
    is "foyer-app iptv: a missing iptv.conf is reported, mpv not started" \
        "$status $(starts) $(grep -c "missing $T/noconf/iptv.conf" "$T/err")" "127 8 1"

    # on an HDR session the streams are shown in SDR: the output is switched for
    # mpv and back after it (run_sdr)
    if command -v gamescopectl >/dev/null 2>&1; then
        echo "skip  foyer-app iptv on an HDR session: a real gamescopectl is installed here"
    else
        cat > "$T/bin/gamescopectl" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_DIR/gamescopectl.log"
EOF
        chmod +x "$T/bin/gamescopectl"
        HDR=1; app; HDR=0
        is "foyer-app iptv: on an HDR session the output is switched to SDR for mpv, and back" \
            "$status $(starts) $([ -e "$T/stub/gamescopectl.log" ] && tr '\n' ',' < "$T/stub/gamescopectl.log")" \
            "0 9 hdr_enabled 0,hdr_enabled 1,"
        rm -f "$T/bin/gamescopectl"
    fi

    # A list of one's own: a local path in iptv.url, or without iptv.url the
    # file iptv.m3u of the config directory. mpv gets that file and nothing is
    # fetched.
    fetched=$(fetches); started=$(starts)
    cp "$T/list.m3u" "$T/own.m3u"
    echo "$T/own.m3u" > "$T/conf/iptv.url"
    app
    is "foyer-app iptv: a local path in iptv.url: mpv gets that file, nothing is fetched" \
        "$status $(( $(starts) - started )) $(sed -n '$p' "$T/stub/mpv.log" 2>/dev/null | grep -c -- "--script-opts-append=iptv-playlist=$T/own.m3u ") $(( $(fetches) - fetched ))" \
        "0 1 1 0"
    rm -f "$T/conf/iptv.url"
    cp "$T/list.m3u" "$T/conf/iptv.m3u"
    app
    is "foyer-app iptv: without iptv.url: mpv gets iptv.m3u of the config directory, nothing is fetched" \
        "$status $(( $(starts) - started )) $(sed -n '$p' "$T/stub/mpv.log" 2>/dev/null | grep -c -- "--script-opts-append=iptv-playlist=$T/conf/iptv.m3u ") $(( $(fetches) - fetched ))" \
        "0 2 1 0"
    # a list that is no file: a directory in its place
    mkdir "$T/dir.m3u"
    echo "$T/dir.m3u" > "$T/conf/iptv.url"
    app
    is "foyer-app iptv: a list that is a directory is reported, mpv not started" \
        "$status $(( $(starts) - started )) $(grep -c "no channel list: $T/dir.m3u" "$T/err")" "127 2 1"

    # iptv.url as an editor on Windows may leave it: an empty first line, blanks
    # around the URL and "\r" before each line end. curl gets the URL alone.
    printf '\r\n  http://five.invalid/list.m3u \r\n' > "$T/conf/iptv.url"
    app
    is "foyer-app iptv: the URL is read without the blanks and Windows line ends around it" \
        "$status $(sed -n '$p' "$T/stub/curl.log" | sed 's/.* //') $(source_of)" \
        "0 http://five.invalid/list.m3u http://five.invalid/list.m3u"
fi

[ $fail = 0 ] && echo "PASS" || echo "FAILED"
exit $fail
