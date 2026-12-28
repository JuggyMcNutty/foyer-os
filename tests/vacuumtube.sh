#!/bin/sh
# Regression test for `foyer-app youtube`: VacuumTube, the YouTube client
# (`foyer-app vacuumtube`, the id of its trial tile, starts the same):
#   1. the first start copies our default settings to VacuumTube's config; later
#      starts leave that file alone (it is the user's from then on); a copy
#      that fails leaves no part of a config behind, the app starts anyway
#      and the next start copies again
#   2. the app is started through electron with the packaged app.asar first,
#      then full screen, and without electron's sandbox when the session runs
#      as root; arguments after the app id follow these. Only options follow
#      the app's path: VacuumTube takes a word that is no option as a link
#   3. on an HDR session the output is switched to SDR for it, and back
#   4. the app's own exit status is passed on; a missing app.asar or a missing
#      electron is reported and nothing is started
#   5. the default settings themselves: a file in strict JSON, as the app's own
#      parser asks for, with exactly our keys and values (one of them turns off
#      the discovery by phones that cast)
#   6. Chromium's switches for the GPU path (Vulkan, hardware decode on it)
#      reach Alpine's electron launcher in ELECTRON_USER_FLAGS, in front of
#      what an env.d file put there; FOYER_VACUUMTUBE_FLAGS replaces them, and
#      set but empty leaves them out
#   7. `foyer-app youtube` starts the same app; where the app is not installed
#      it opens youtube.com/tv in chromium, and says so when there is neither
# Runs copies of foyer-app with a stand-in electron: no device needed. The
# default settings are read with mpv's JSON parser.
#   sh tests/vacuumtube.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
for t in electron gamescopectl chromium; do
    if command -v $t >/dev/null 2>&1 || [ -x /usr/local/bin/$t ] || [ -x /usr/local/sbin/$t ]; then
        echo "skip  a real $t is installed here"; exit 0
    fi
done
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT

fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }
is() {       # NAME GOT EXPECTED
    if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: got '$2', expected '$3'"; fi
}
lines() { if [ -e "$1" ]; then n=$(wc -l < "$1"); echo $((n)); else echo 0; fi; }

# The package directory /usr/lib/vacuumtube is $T/vt for one copy of foyer-app
# and $T/novt, which has no app.asar, for a second one (the copies keep their
# name: foyer-app takes the app from a name like foyer-NAME).
mkdir -p "$T/bin" "$T/tools" "$T/none" "$T/web" "$T/conf" "$T/stub" "$T/vt" "$T/novt"
sed "s|/usr/lib/vacuumtube|$T/vt|g" "$ROOT/session/bin/foyer-app" > "$T/bin/foyer-app"
grep -q "$T/vt" "$T/bin/foyer-app" || { echo "FAIL  setup: no VacuumTube path found in foyer-app"; exit 1; }
sed "s|/usr/lib/vacuumtube|$T/novt|g" "$ROOT/session/bin/foyer-app" > "$T/novt/foyer-app"
DEFAULTS=$ROOT/aports/foyer-vacuumtube/config.default.json
: > "$T/vt/app.asar"
cp "$DEFAULTS" "$T/vt/config.default.json"
cp "$DEFAULTS" "$T/novt/config.default.json"
# electron and gamescope's control tool: log the call; electron ends with
# $STUB_EXIT. It also logs ELECTRON_USER_FLAGS: Alpine's electron launcher (a
# shell script) puts that variable's words at the end of the real program's
# command line.
cat > "$T/tools/electron" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_DIR/electron.log"
echo "${ELECTRON_USER_FLAGS-(unset)}" >> "$STUB_DIR/electron.flags"
exit "${STUB_EXIT:-0}"
EOF
# chromium, for a box without the app: logs the call
cat > "$T/web/chromium" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_DIR/chromium.log"
EOF
cat > "$T/tools/gamescopectl" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_DIR/gamescopectl.log"
EOF
chmod +x "$T/tools/electron" "$T/tools/gamescopectl" "$T/web/chromium"

CONF=$T/xdg/VacuumTube/config.json
HDR=0; EXIT=0; TOOLS=$T/tools; XDG=$T/xdg; ID=vacuumtube
# The helper's two settings start out unset: a GPU or USERFLAGS in the caller's
# environment (GPU is also a field of the device profiles) is none of the test's.
unset GPU USERFLAGS
# app [FOYER_APP_COPY [ARGUMENT...]] -> $status, $T/err; $HDR, $EXIT, $TOOLS, $XDG and $ID as
# set. $GPU, when set (also empty), is FOYER_VACUUMTUBE_FLAGS and $USERFLAGS,
# when set, is ELECTRON_USER_FLAGS: both reach foyer-app only through an env.d
# file of its config directory, written here for the call (the first as a
# plain assignment, the second with export; neither value holds a quote).
# Without them there is no such file.
app() {
    copy=${1:-$T/bin/foyer-app}
    [ $# -gt 0 ] && shift
    rm -f "$T/conf/env.d/50-test"
    if [ -n "${GPU+set}${USERFLAGS+set}" ]; then
        mkdir -p "$T/conf/env.d"
        {
            [ -z "${GPU+set}" ] || printf "FOYER_VACUUMTUBE_FLAGS='%s'\n" "$GPU"
            [ -z "${USERFLAGS+set}" ] || printf "export ELECTRON_USER_FLAGS='%s'\n" "$USERFLAGS"
        } > "$T/conf/env.d/50-test"
    fi
    (
        unset FOYER_VACUUMTUBE_FLAGS ELECTRON_USER_FLAGS
        STUB_DIR="$T/stub" STUB_EXIT="$EXIT" PATH="$TOOLS:$PATH" FOYER_CONF="$T/conf" XDG_CONFIG_HOME="$XDG" \
            FOYER_HDR="$HDR" sh "$copy" "$ID" "$@" > /dev/null 2> "$T/err"
    )
    status=$?
}
starts() { lines "$T/stub/electron.log"; }
flags() { sed -n '$p' "$T/stub/electron.flags" 2>/dev/null; }
hdr_log() { [ -e "$T/stub/gamescopectl.log" ] && tr '\n' ',' < "$T/stub/gamescopectl.log"; }
# as root (the session, and the test sandbox) electron needs --no-sandbox
NS=; [ "$(id -u)" = 0 ] && NS="--no-sandbox "

app
is "first start: our default settings become VacuumTube's config" \
    "$status $(cmp -s "$CONF" "$DEFAULTS" && echo same)" "0 same"
is "electron is started with the packaged app, full screen (as root: without its sandbox)" \
    "$(cat "$T/stub/electron.log" 2>/dev/null)" "$T/vt/app.asar ${NS}--fullscreen"
# VacuumTube opens the last argument after its own path that is no option as a
# link at start (src/index.js): on a plain start only options may follow the
# path, or the app is handed a link it did not ask for (before: its own path)
is "the app's path comes first, and only options follow it" \
    "$(awk -v p="$T/vt/app.asar" 'NR == 1 { ok = ($1 == p); for (i = 2; i <= NF; i++) if ($i !~ /^--/) ok = 0; print ok ? "yes" : "no" }' "$T/stub/electron.log" 2>/dev/null)" "yes"
is "SDR session: the output is left alone" "$(hdr_log)" ""

# from here on the config is the user's
mkdir -p "$T/xdg/VacuumTube"
printf '{ "fullscreen": false }\n' > "$CONF"
app
is "a later start leaves the user's config alone and starts the app" \
    "$status $(starts) $(cat "$CONF")" '0 2 { "fullscreen": false }'

EXIT=3; app; EXIT=0
is "the app's own exit status is passed on" "$status" 3

HDR=1; app; HDR=0
is "HDR session: the output is switched to SDR for the app, and back" \
    "$status $(starts) $(hdr_log)" "0 4 hdr_enabled 0,hdr_enabled 1,"

app "$T/novt/foyer-app"
is "a missing app.asar is reported, electron not started" \
    "$status $(starts) $(grep -c "missing $T/novt/app.asar" "$T/err")" "127 4 1"

TOOLS=$T/none; app; TOOLS=$T/tools
is "a missing electron is reported" "$status $(starts) $(grep -c 'command not found: electron' "$T/err")" "127 4 1"

# A first start whose copy of the defaults fails half-way (a full disk), in a
# config directory of its own. VacuumTube discards a config that is not
# complete, and one that exists is never copied again: nothing may be left.
cat > "$T/tools/cp" <<'EOF'
#!/bin/sh
# cp SOURCE DEST that gets no further than the first bytes
head -c 20 "$1" > "$2"
exit 1
EOF
chmod +x "$T/tools/cp"
XDG=$T/xdg2; app
is "a copy of the defaults that fails leaves nothing behind, and the app is started" \
    "$status $(starts) $(find "$T/xdg2" ! -type d 2>/dev/null)" "0 5 "
rm -f "$T/tools/cp"
app; XDG=$T/xdg
is "the next start copies the defaults again, and leaves nothing but the config" \
    "$(cmp -s "$T/xdg2/VacuumTube/config.json" "$DEFAULTS" && echo same) $(find "$T/xdg2" ! -type d)" \
    "same $T/xdg2/VacuumTube/config.json"

# arguments after the app id go on to the app: here a video for it to open
app "" --deeplink "https://www.youtube.com/watch?v=test"
is "arguments after the app id reach electron, after --fullscreen" \
    "$status $(sed -n '$p' "$T/stub/electron.log" 2>/dev/null)" \
    "0 $T/vt/app.asar ${NS}--fullscreen --deeplink https://www.youtube.com/watch?v=test"

# ---- the GPU path -------------------------------------------------------------------
# The switches measured on the Renoir box (AGENTS.md). On Vulkan Chromium
# decodes in hardware only with VaapiIgnoreDriverChecks, on a GPU that is not
# Intel's: the four features belong together.
VK="--use-angle=vulkan --enable-features=Vulkan,DefaultANGLEVulkan,VulkanFromANGLE,VaapiIgnoreDriverChecks"
app
is "the launcher gets the switches for the GPU path in ELECTRON_USER_FLAGS" "$status $(flags)" "0 $VK"
# on the app's own line they would follow --fullscreen, and Alpine's launcher
# puts its --enable-features after that: ours would be the one that is dropped
is "the switches are no part of electron's arguments (the app's path, then only its options)" \
    "$(sed -n '$p' "$T/stub/electron.log")" "$T/vt/app.asar ${NS}--fullscreen"
USERFLAGS="--remote-debugging-port=9224"; app; unset USERFLAGS
is "what an env.d file put into ELECTRON_USER_FLAGS stays, after the switches" \
    "$status $(flags)" "0 $VK --remote-debugging-port=9224"
GPU="--use-angle=gl"; app; unset GPU
is "FOYER_VACUUMTUBE_FLAGS replaces the switches" "$status $(flags)" "0 --use-angle=gl"
GPU=""; app
is "FOYER_VACUUMTUBE_FLAGS set and empty: no switches, the variable is not set" "$status $(flags)" "0 (unset)"
USERFLAGS="--remote-debugging-port=9224"; app; unset USERFLAGS GPU
is "FOYER_VACUUMTUBE_FLAGS empty leaves an env.d file's ELECTRON_USER_FLAGS as it is" \
    "$status $(flags)" "0 --remote-debugging-port=9224"

# ---- foyer-app youtube ---------------------------------------------------------------
n=$(starts)
ID=youtube; app
is "foyer-app youtube starts the same app, with the same switches" \
    "$status $(( $(starts) - n )) $(sed -n '$p' "$T/stub/electron.log") | $(flags)" \
    "0 1 $T/vt/app.asar ${NS}--fullscreen | $VK"
# a box without the app (no electron, or no app.asar): youtube.com/tv in chromium
n=$(starts)
TOOLS=$T/web; app; TOOLS=$T/tools
is "foyer-app youtube without electron: chromium opens youtube.com/tv, as a TV" \
    "$status $(( $(starts) - n )) $(lines "$T/stub/chromium.log") $(grep -c -- '--user-agent=.*SMART-TV.* https://www.youtube.com/tv$' "$T/stub/chromium.log")" \
    "0 0 1 1"
mkdir -p "$T/both"; cp "$T/tools/electron" "$T/web/chromium" "$T/both/"
TOOLS=$T/both; app "$T/novt/foyer-app"; TOOLS=$T/tools
is "foyer-app youtube with electron and no app.asar: chromium as well, electron not started" \
    "$status $(( $(starts) - n )) $(lines "$T/stub/chromium.log")" "0 0 2"
TOOLS=$T/none; app; TOOLS=$T/tools
is "foyer-app youtube with neither the app nor chromium: an error that names both" \
    "$status $(grep -c 'no YouTube client: neither electron with .*app.asar (package foyer-vacuumtube) nor chromium' "$T/err")" "127 1"
ID=vacuumtube

# ---- the default settings ---------------------------------------------------------
# VacuumTube reads its config with JSON.parse, discards a file that does not
# parse, and takes each key the file holds in place of its own default. The
# file is read here with mpv's JSON parser, from a small script. That parser
# also takes a comma after the last pair and keys without quotes, which
# JSON.parse does not: so the text is compared as well, white space aside.
if ! command -v mpv >/dev/null 2>&1 || ! command -v timeout >/dev/null 2>&1; then
    echo "skip  the default settings as JSON: no mpv (or no timeout) here to parse them with"
else
    cat > "$T/json.lua" <<'EOF'
-- Prints the pairs of the JSON object in the file, sorted by key, as key=value
-- (with the value's type where it is no boolean); then ends mpv.
local msg = require "mp.msg"
local utils = require "mp.utils"
local f = io.open(mp.get_opt("json-file") or "", "r")
local text = f and f:read("*a") or ""
if f then f:close() end
local t, err = utils.parse_json(text)
if type(t) ~= "table" then
    msg.info("no JSON object: " .. tostring(err))
else
    local keys, out = {}, {}
    for k in pairs(t) do table.insert(keys, tostring(k)) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = t[k]
        table.insert(out, k .. "=" .. (type(v) == "boolean" and tostring(v) or type(v) .. ":" .. tostring(v)))
    end
    msg.info(table.concat(out, " "))
end
mp.command("quit")
EOF
    got=$(timeout 40 mpv --no-config --vo=null --ao=null --idle=yes --force-window=no --input-terminal=no \
        --msg-level=all=no,json=info --script="$T/json.lua" --script-opts-append="json-file=$DEFAULTS" 2>&1 |
        sed -n 's/^\[json\] //p')
    is "the default settings parse as JSON, with exactly our keys and values" "$got" \
        "auto_update=false device_discoverability=false fullscreen=true h264ify=true h264ify_disable_av1=true h264ify_disable_vp8=false h264ify_disable_vp9=false h264ify_disable_webm=false sponsorblock=true"
fi
is "the default settings are written in strict JSON (the text, white space aside)" "$(tr -d ' \t\r\n' < "$DEFAULTS")" \
    '{"fullscreen":true,"auto_update":false,"device_discoverability":false,"sponsorblock":true,"h264ify":true,"h264ify_disable_av1":true,"h264ify_disable_vp9":false,"h264ify_disable_vp8":false,"h264ify_disable_webm":false}'

[ $fail = 0 ] && echo "PASS" || echo "FAILED"
exit $fail
