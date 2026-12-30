# foyer-os — agent notes

Reproducible living-room appliance: **Alpine (musl) or Debian (glibc) +
gamescope + PipeWire + the [Foyer](https://github.com/JuggyMcNutty/foyer)
big-picture launcher**, built per device from a **profile**. Rootless builds
(bubblewrap, no podman/docker/root), APKs (or .debs) as GitHub release assets,
flashable GPT disk images, QEMU boot-tested. See `README.md` for the full
picture.

## Current box (primary)

**HP EliteDesk 705 G5 (AMD)** — Ryzen 5 PRO 3400GE (Renoir, Vega 7), 16 GB,
256 GB NVMe, 4× DP 1.4. `192.168.1.184`, hostname `renoir`,
`ssh root@192.168.1.184`. Profile: `profiles/elitedesk-705-g5.sh`.
First foyer-os box with working HDR (DP 1.4 → HDMI via a real DP 1.4
adapter, installed 2026-12-05).

Full hardware facts: `hardwarefacts-elitedesk-705-g5.md`.

### Hardware search history

There is **one box, not a fleet** — each earlier board was an iteration in a
hardware search: we kept upgrading until a board met the display requirements
(4K first, then HDR). The old boards are just leftovers of that search, kept
as spares (profiles stay in the repo for reference):
- **ideapad 120S** (N3350) — first attempt; HDMI-only, no HDR.
- **Geobook 240** (N5030/UHD 605, HDMI 1.4, no HDR) — still short of the
  requirements — profile `geobook-240.sh`, was `192.168.1.123`
  (`htpc`/`streamyboi`).
- **EliteDesk 705 G5** — 4× DP 1.4, the first board that met them. Even then
  the display requirements weren't fully met until the DP→HDMI **adapter** was
  swapped for a real DP 1.4 one (see the resolved HDR section below).

The two old boards' fact files (`hardwarefacts-ideapad-120s.md`,
`hardwarefacts.md`) and the original design (`PLAN.md`) were removed by the
user on 2026-12-27; git history has them (`git log -- PLAN.md`).

## Build flow

```sh
scripts/build-apks.sh [PKG...]              # -> out/apks/x86_64/*.apk
scripts/make-image.sh PROFILE --ssh-key ~/.ssh/id_ed25519.pub
                                            # -> out/foyer-os-<profile>-<ver>.img(.zst)
scripts/provision.sh PROFILE root@BOX       # turn a stock Alpine/Debian box into foyer-os
scripts/test.sh                             # tests/*.sh in the Alpine sandbox (busybox ash, mpv, LuaJIT)
```

- A new board = copy `profiles/generic-x86_64.sh`, set the fields, build an
  image, flash it. `GPU=gpu-amd` for AMD, `gpu-intel` for Intel.
- `foyer-session` APKBUILD ships `session.sh` + `foyer-ctl` + defaults. Bump
  `pkgrel` when you change it; rebuild with `scripts/build-apks.sh foyer-session`.
- Run `scripts/test.sh` before building `foyer-session`: the tests drive
  copies of `foyer-app`, `foyer-ctl` and the mpv scripts with stand-in
  programs and a fake sysfs tree, in the box's userland. A test that prints
  a `skip` line counts as failed.
- Release on a `v*` tag: CI builds APKs + images per profile, QEMU boot test,
  GitHub release assets. `foyer-update` pulls from releases.
- `foyer` has a CI of its own (`foyer/.github/workflows/ci.yml`, on a push
  to its `main` and on pull requests): an Alpine job with
  `-DFOYER_WERROR=ON` (`-Wall -Wextra -Wpedantic -Werror`) and a Debian job
  without it. The package builds here do not set it either. Read the
  Alpine job's result after a push to foyer: it was red through nine
  pushes, from 2026-11-29 to 2026-12-27. Its first error was musl's
  `ioctl`, which takes the request as an `int` (a read request overflows
  it, reported under `-Wpedantic`). Behind it sat a wrong string literal:
  `"\xB0C"` is one hex escape, not a byte and a `C`. The Units labels of
  Settings → Weather held `C2 0C` and `C2 0F` for `°C` and `°F` in the
  packages from r12 to r18: two placeholder glyphs each, in an offscreen
  render. Fixed in r19 (2026-12-28).
- `out/apks` keeps every build made on a machine (25 of foyer-session by
  2026-12-18). `make-image.sh` and `provision.sh` install one file per
  package, the newest by apk's own order of versions:
  `scripts/newest-apk.sh`, run where apk is (in the image sandbox; on the
  target, where provision.sh copies it with the packages). Before that
  they handed apk file patterns, and apk installs the file named last: of
  r0 to r24 a local image got r9, and its boot test passed all the same.
  CI builds from a fresh checkout, one build per package, and was not
  affected. A version sort of the file names is no substitute: it puts
  `2.1.0_pre2-r3` after `2.1.0-r0`. To see what a local image holds:
  `debugfs -R "cat /lib/apk/db/installed" "IMG?offset=$((START * 512))"`
  with START = the start sector of partition 2 (`sfdisk -d IMG`).
  `tests/newest-apks.sh`.

## Session / display / HDR

`session/session.sh` (on tty1) resolves the display mode from the profile's
`session.conf` (`WIDTH=native` = the EDID's native resolution) and launches
`gamescope ... -- foyer`.

**HDR is auto-detected.** session.sh passes `--hdr-enabled` when the connected
display's EDID advertises HDR (`HDR=auto` in session.conf; `yes`/`no` to
override) and exports `FOYER_HDR=1` to the launcher.

**Steam-style SDR-on-HDR sliders** (Settings → Display → HDR, shown only in an
HDR session): *SDR content brightness* (nits, gamescope default 203) and *SDR
colour vibrancy* (gamut wideness 0–100 %, 0 = accurate BT.709, 100 = panel
native). Foyer applies them **live** like Steam does, by setting gamescope's
X root properties `GAMESCOPE_SDR_ON_HDR_CONTENT_BRIGHTNESS` /
`GAMESCOPE_COLOR_SDR_GAMUT_WIDENESS` (float bit patterns, `App::set_sdr_on_hdr`),
and persists them via `foyer-ctl display hdr/set NITS [GAMUT%]` →
`HDR_SDR_NITS` / `HDR_SDR_GAMUT` in session.conf (session.sh passes them as
`--hdr-sdr-content-nits` / `--sdr-gamut-wideness` at start). The HDR row
(Auto/On/Off → `foyer-ctl display hdr/mode`, writes `HDR=`) restarts the session.

**ITM is dead code in gamescope 3.16.23:** `--hdr-itm-enabled` /
`GAMESCOPE_HDR_ITM_*` only force a full composite; no `pipeline()` call passes
`itm_enable`, so the BT.2446a shader never runs (also true on gamescope
master as of 2026-11). `HDR_ITM` now defaults to `no`; no ITM slider until a
gamescope build actually wires it up.

`foyer-ctl display modes` reports the EDID's HDR capability (`hdr=HDR10 ...`).

### RESOLVED (2026-12-05): HDR washed out + banding — was the DP 1.2 adapter

Fixed by swapping in a DP 1.4 → HDMI adapter: HDR looks correct on the TV.
Measured after the swap: link verified/reported HBR3 (`0x1e`), currently
trained at HBR2 (`0x14`), `amdgpu_current_bpc` = 8, colorspace
`BT2020_RGB`, `force_yuv420_output` = 0. So it's 8-bit PQ, correctly
labelled, and it looks fine. 10-bit would need YCbCr 4:2:0 (see below).
The history below is kept for reference.

With `--hdr-enabled`, the picture is **pastel / washed out with banding in
gradients** on the TV. SDR mode looks correct. **Not a Foyer or gamescope bug:
do not change software for this.** Full findings: `plans/hdr-ui.md`.

**Root cause (measured 2026-12-02, with the new "active 4K60 HDR" adapter):**

- The adapter is a **Parade PS176** (DPCD branch OUI `00-1C-F8`, device ID
  `176GB0`): **DP 1.2** → HDMI 2.0. DPCD rev `0x12`, max link 4 lanes × HBR2
  (17.28 Gbit/s), no extended receiver capability field.
- amdgpu prunes 4K60 RGB 10-bit
  (`Pruned mode 3840x2160 (clk 594000) RGB 10-bpc -- Exceed dongle capability`)
  and falls back to **8 bpc**: `amdgpu_current_bpc` = `Current: 8` while the
  colorspace is `BT2020_RGB` and the HDR10 infoframe is still sent.
  PQ in 8 bits = the **banding**.
- **Two limits** block 4K60 RGB 10-bit, and only one is the adapter's:
  (a) HDMI side: it needs a 742.5 MHz TMDS clock; the adapter (DPCD `0x81` =
  `f0`) **and the TV's HDR port** (HF-VSDB) both stop at **600 MHz** (HDMI
  2.0; the kernel reports "HDMI 2.1 support: no" for this EDID). This is
  what the "Exceed dongle capability" line is about. (b) DP side: 17.82
  Gbit/s vs 17.28 for HBR2.
  So 10-bit 4K60 to this TV is only possible as **YCbCr 4:2:0 / 4:2:2** (the
  EDID allows 4K60 4:2:0 at 10/12-bit), whatever the adapter.
- BT.2020 RGB over DP is signalled with VSC SDP colorimetry, a **DP 1.4**
  feature; the driver never even reads that capability on this adapter. The
  TV most likely gets BT.2020 pixels labelled as default/BT.709 = the
  **pastel** look (inferred from the DPCD facts, not measured on the HDMI side).
- The first adapter gave the same picture; the scRGB test row did not help
  either, which fits: the fault is after gamescope.

**Fix: hardware first, then one software step.** A real **DP 1.4** → HDMI
2.0b/2.1 adapter (VSC SDP colorimetry; HBR3 or DSC): chips like Parade PS196,
Synaptics VMM7100, Realtek RTD2173. "4K60 HDR" on the listing proves nothing.
That should cure the pastel look. For 10-bit at 4K60 the output must also be
YCbCr 4:2:0 (TMDS limit above): amdgpu picks 8-bit RGB by itself, so expect
to need `echo 1 > $D/DP-4/force_yuv420_output` + a modeset (untested here),
or an adapter that converts to 4:2:0/4:2:2 itself. 8-bit PQ on a correctly
labelled link may already be acceptable. Check any new adapter with the
commands below before trusting it. Until then run `HDR=no` (4K60 8-bit SDR
is correct). The box runs `HDR=yes` (TV's HDR port).

```sh
D=/sys/kernel/debug/dri/0000:0a:00.0
cat $D/crtc-0/amdgpu_current_bpc $D/crtc-0/amdgpu_current_colorspace  # want 10 + BT2020_RGB
cat $D/DP-4/link_settings              # 0x14 = HBR2 (too slow), 0x1e = HBR3
# adapter identity + prune reasons (re-detects DP-4, the screen blinks):
dmesg -c >/dev/null; echo 0x106 > /sys/module/drm/parameters/debug
echo 1 > $D/DP-4/trigger_hotplug; sleep 3; echo 0 > /sys/module/drm/parameters/debug
dmesg | grep -E "0x00000 AUX|0x00500 AUX|Pruned mode|color_depth"
```
(`0x00000` byte 0 = DPCD rev, want `14`; `0x00500` = branch OUI + device ID.)

**Untested with this adapter:** 4K30 HDR (RGB 10-bit = 371 MHz, fits both
limits; should cure the banding, probably not the pastel look) and whether
the TV shows its HDR badge.

Software facts that stay valid (for a later true-HDR UI, only if the UI is
still wrong on a good link):

- Foyer runs as an **X11/XWayland + OpenGL** client (SDL3 falls back to
  XWayland: gamescope 3.16.23 lacks the fifo-v1 protocol). X11 = sRGB8888,
  no HDR.
- gamescope's output is always BT.2020/PQ 10-bit with `--hdr-enabled`; the
  client's colorspace comes from the gamescope_swapchain protocol, which
  gamescope's **WSI layer** (`VkLayer_FROG_gamescope_wsi`) fills in for the
  client — no protocol code needed in Foyer.
- HDR swapchain formats (incl. `R16G16B16A16_SFLOAT` +
  `VK_COLOR_SPACE_EXTENDED_SRGB_LINEAR_EXT`) are exposed to **X11 clients**
  (via the `GAMESCOPE_HDR_OUTPUT_FEEDBACK` X11 property) but **never to
  native Wayland clients** (hardcoded `hdrOutput = false // FIXME` in the
  WSI layer, gamescope 3.16.23).
- The X11 + **Vulkan** renderer + `SDL_COLORSPACE_SRGB_LINEAR` path is
  confirmed in gamescope's log (hdrtest: `out/hdrtest/`, binary at
  `/root/hdrtest` on the box). Not implemented in Foyer.
- **Tried, no fix (all explained by the adapter):** `--hdr-itm-enabled`,
  `wayland_hdr10_saturation_scale`, scRGB hdrtest.

## Weather widget (foyer r12)

Non-focusable panel parked in the top-right corner of the home tab (hero
area) — never in the focus order; configured in Settings →
Weather): current conditions + 3-day strip, plus an NWS alert strip for US
locations. Data sources, both free and key-less:

- **Open-Meteo** — forecast (`api.open-meteo.com/v1/forecast`, variables are
  `temperature_2m` etc.) and the GUI location search
  (`geocoding-api.open-meteo.com/v1/search`). Units come from `[weather]
  units` (celsius default; wind follows km/h ↔ mph).
- **NWS alerts** — `api.weather.gov/alerts/active?point=lat,lon`; requires an
  identifying `User-Agent` header. Non-US points return HTTP 400 "out of
  bounds", which is treated as "no alerts"; the fetch only runs when the
  geocoded `country_code` is US (manual coordinates: tried, 400 tolerated).
  Alerts sort severity-desc (Extreme…Minor), top two shown, danger-tinted for
  Severe/Extreme.

Fetched with curl through Foyer's JobQueue, on its Network lane (foyer r20:
a worker of its own; before, a lookup that ran into its 12 s timeout held up
every volume, status and settings command behind it) (curl/ca-certificates already ship
in foyer-session — no new deps). Last good snapshot cached at
`/var/lib/foyer/state/foyer/weather.cache` (flat text): the card paints on
cold boot and survives offline; data older than 3 h shows "Updated Xh ago".
Refresh: startup, every 30 min while no app runs, and "Refresh now" in the
GUI. Config: `[weather]` in settings.toml (enabled, place, latitude,
longitude, country, units, forecast_days) + Settings → Weather page.
Condition icons `data/icons/ui/weather-*.svg`: cloud/moon/bolt line shapes
derived from Feather (MIT) — attribution in foyer `data/icons/README.md`.
Tests: `tests/test_weather.cpp` (JSON reader, parsers, cache, settings).

## Jellyfin playback (jellyfin-desktop, libmpv)

- **Hardware decoding must be `enabled` (zero-copy VAAPI), not upstream's
  default `copy`.** In copy mode each decoded frame goes GPU → RAM → GPU: on
  the Renoir box 4K HEVC Main10 HDR (72 Mbit/s) decoded at ~1.5× realtime
  vs ~3.8× zero-copy (ffmpeg benchmark), and playback dropped frames / hit
  A/V desync in action scenes. The `foyer-jellyfin-desktop` APKBUILD patches
  the default (pkgrel 2). Existing profiles keep their stored value: check
  `/var/lib/foyer/share/jellyfin-desktop/profiles/*/jellyfin-desktop.conf`
  (`"hardwareDecoding"`) or Settings → Video → Hardware Decoding.
- **Web process growth (2026-12-30; package r4).** Measured on the box
  during playback, 5 h 48 min after the start: the QtWebEngine renderer had
  918 MB of anonymous memory (peak RSS 1.5 GB) and grew 2.6-2.9 MB a
  minute, in malloc'ed memory, not in V8's heap; jellyfin-desktop itself
  moved by 30 MB in 20 min, without a clear trend. Reproduced in the Alpine
  sandbox with the same qt6-qtwebengine and a bare page: each QWebChannel
  signal leaves about 400 B (`positionUpdate`) to 670 B
  (`bufferedRangesUpdated`), a 4 kB one about 9 kB. It is garbage, not a
  leak proper: a forced collection keeps the page flat, but V8 does not
  count that memory and rarely runs one. `foyer-periodic-gc.patch`:
  `--js-flags=--expose-gc` and a `window.gc` every 5 minutes. **Not yet
  measured on the box with the patch.** Check: `RssAnon` in
  `/proc/PID/status` of the largest QtWebEngineProcess, over an hour of
  playback.
- Verify in `.../profiles/*/logs/jellyfin-desktop.log`:
  `Using hardware decoding (vaapi)` (no `-copy`), no `desynchronisation`.
- The `VK_KHR_video_decode_queue` errors are harmless: RADV has no Vulkan
  video on Renoir, so mpv falls back to VAAPI.
- **Refresh-rate switching (24p judder fix, 2026-12-05).** The TV plays films
  at 24 Hz instead of 3:2 pulldown at 60 Hz. Pieces:
  - `session/gamescope/90-foyer/refresh-switch.lua` →
    `/usr/share/gamescope/scripts/90-foyer/`: a gamescope startup script that
    sets convar `drm_allow_dynamic_modes_for_external_display` (off by
    default for external displays; it must be set **before** the connector
    is probed, so `gamescopectl` at runtime is too late). Then
    `gamescopectl` lists `ValidRefreshRates: 24, 25, 30, 50, 60`.
  - `session/mpv/refresh-switch.lua` → `/usr/lib/foyer/mpv/`: an mpv script
    that runs `gamescopectl debug_set_fps_limit N` for the video's fps
    (gamescope picks the highest valid rate that is a multiple of N, and
    caps the app at N fps), `0` 3 s after playback ends or on shutdown. It
    skips rates the top rate already divides (30/60 fps stay at 60 Hz). It
    also sets `display-fps-override` to the real rate.
  - jellyfin-desktop patch `foyer-mpv-scripts.patch`: loads the scripts
    listed in `$FOYER_MPV_SCRIPTS` (`load-script`; libmpv reads no
    config-dir scripts, and the `scripts` option can't be changed after
    init).
  - `foyer-app jellyfin` exports `FOYER_MPV_SCRIPTS` and stays as a wrapper
    (`run_app`, see "App wrapper" below) so it can run
    `debug_set_fps_limit 0` after jellyfin-desktop exits, even after a
    SIGKILL of the player. Without that, the TV would stay at 24 Hz and
    Foyer capped at 24 fps.
  - `REFRESH_SWITCH=no` in session.conf turns it off: Settings → Display →
    **TV mode switching** (foyer r20, foyer-session r27; `foyer-ctl display
    switch/get`, `switch/set all|refresh|hdr|off`, which writes this key and
    `SDR_APPS`). `foyer-app` reads both keys at every app start, so a change
    needs no session restart; what session.sh exported counts only where
    session.conf lacks the key. For that the gamescope script sets its
    convar always. `tests/mode-switch.sh`.
  - Each switch is a modeset: the TV blanks for ~1–2 s when playback
    starts and stops. Measured: 4K24 = 297 MHz pixel clock, and amdgpu then
    runs **12 bpc** (vs 8 at 4K60).
  - Check: `XDG_RUNTIME_DIR=/run/foyer GAMESCOPE_WAYLAND_DISPLAY=gamescope-0
    gamescopectl` (rates), `grep -m1 mode: $D/state` (current mode), mpv
    log lines `[refresh_switch]` in the jellyfin-desktop log.
- **GPU clock + scaling (2026-12-06; session-wide since 2026-12-17).**
  amdgpu's auto DPM keeps the Renoir GPU at ~200 MHz under a per-vblank
  load (the SMU never ramps): mpv dropped ~half the frames at 4K (24 Hz and
  60 Hz alike), and so did everything else (next section). `GPU_PERF` in
  session.conf: `yes` (default) = `profile_standard` (700/933 MHz) pinned by
  session.sh for the whole session (`foyer-ctl sys gpu/clock`; `foyer-ctl
  power suspend` calls it again after the resume: OpenRC backend only,
  untested on the box); `high` = 1300/1333 MHz for the whole session;
  `playback` = the pre-r20 behaviour (auto, 700 MHz only while mpv plays:
  `gpu-perf.lua`; after jellyfin-desktop `foyer-app` releases the pin
  too); `no` = untouched. Every writer goes by what the driver's file says
  and makes only these moves: `auto` → `profile_standard`, `auto` or
  `profile_standard` → `high`, and in playback mode `profile_standard` →
  `auto`. Any other level is left alone, so a setting that lowers the
  clock applies at the next boot. `tests/gpu-clock.sh` holds the three
  writers to that. `session/mpv/gpu-perf.lua` (→ `/usr/lib/foyer/mpv/`)
  always sets the cheap scaler (mpv `scale=catmull_rom`, no
  sigmoid/linear/correct downscaling: 1 drop/60 s at 700 MHz; lanczos
  defaults ~80 drops/20 s). Idle cost of the pin, launcher on screen: about
  +2 W package (4.5-6.0 W auto, 6.6-8.7 W pinned). Measured with RAPL
  (`/sys/class/powercap/intel-rapl:0/energy_uj`) + mpv `frame-drop-count`.
  Untested: the 3832x1600 HDR10/DV HEVC films at 700 MHz. If they drop,
  `high` is not the way out (next item).
- **`high` decodes wrong frames (2026-12-27).** ffmpeg's VA-API decode of a
  4K60 VP9 clip (27.6 s of Big Buck Bunny, looped in one decoder session at
  the real-time rate, every third frame fetched back, hashed and compared
  with a software decode of the clip). Forced `high`: 305 of 3869, 167 of
  2764 and 103 of 3869 hashed frames were wrong, in stretches of up to 5.3 s
  of video. The monitor log (a line every 5 s) has the time per decoder
  job for the runs with 167 and 103 wrong frames. In the longest wrong
  stretch of each, the decoder had fallen from 85-90 jobs/s of about 7 ms
  each to 27-35 jobs/s of 28-37 ms each, for 10 and 15 s. Of their three
  shorter stretches, one came with a smaller fall (42-46 jobs/s of 20-24
  ms each) and two with none that the log shows (87-91 jobs/s of about
  7 ms each). `profile_standard`: 0 of 2764 and 0 of 3869, at 85-95 jobs/s
  of 9 ms throughout. Order of the runs: high, high, reboot, standard,
  standard, high. GPU 52-69 °C in all of them. Short runs at `high` were
  exact: the clip once through at 51-52 frames a second, not held to real
  time, twice; and its first 600 frames at the real-time rate next to a
  playing VacuumTube (of that run only the verdict was kept: no log shows
  the level or the playing VacuumTube). Cause not found. Not checked: the
  player's own picture at `high` past 10 s, HEVC, another clip in a long
  run. Until it is understood, `GPU_PERF=high` is not for video, and the
  lines of this file that name `high` as a way out were written before it.

## Frame pacing: GPU clock, HDR composite, SDR apps (2026-12-17)

Symptom: YouTube (Red) "really juddery", and it was not before. Measured on
the box with `scripts/debug/frame-pacing.py` (page flips from the kernel's
`drm_vblank_event_delivered` tracepoint, GPU time per process from DRM
fdinfo) and `scripts/debug/cdp.py` (decoder, dropped frames). 4K TV, HDR
session; "700 MHz" = `profile_standard`:

| Case | On screen | Dropped | Package |
|---|---|---|---|
| Red, 4K24 VP9, auto DPM (the complaint) | 15.0 fps, every frame held 4 refreshes | 38 % | 21 W |
| same, 700 MHz | 24 fps (3:2) | 0 % | 21 W |
| same, auto DPM, HDR output off | 24 fps (3:2) | not read | 20 W |
| Red, 4K60 VP9, 700 MHz, HDR on | 27 fps | 50 % | 40 W |
| Red, 4K60 VP9, 700 MHz, HDR output off | 54-58 fps | 3-9 % | 40 W |
| chromium + VA-API, local 4K60 VP9 clip, 700 MHz, HDR on / off | 47 / 57 fps | 22 / 5 % | 21 / 16 W |
| Foyer focus animation, auto / 700 MHz | 20 fps / 30 fps and up | | |

Two causes, both since HDR went on (12-05):

- **GPU clock** (previous section). At ~200 MHz one 4K frame costs Red
  ~40 ms and gamescope's composite ~36 ms of GPU time while both run (Red
  alone: 16 ms), so the pipeline locks to every 4th vblank.
- **HDR composite.** With `--hdr-enabled` gamescope composites every frame
  of an SDR client (compute shader: ~10 ms per 4K frame at 700 MHz, ~6 ms
  at 1300). With HDR output off it scans the client's buffer out directly:
  no GPU time at all. 60 fps at 4K does not fit next to the composite at
  700 MHz, in any client.

Fixes (foyer-session r20):

- Session-wide GPU clock (previous section).
- **SDR apps.** `foyer-app` runs the browser-based apps (VacuumTube for
  YouTube; chromium for Amazon, Twitch and the YouTube fallback) through
  `run_sdr`: `gamescopectl
  hdr_enabled 0` before, `1` after (the wrapper stays for that: next
  item). The TV re-syncs for a second or two each way and
  gets plain 8-bit SDR instead of SDR re-encoded as 8-bit PQ.
  `SDR_APPS=no` in session.conf (Settings → Display → TV mode switching)
  keeps HDR on (60 fps video is then ~27 fps).
  Jellyfin and the launcher stay HDR. Not checked from here (no eyes on the
  TV): how the TV's SDR picture compares with the 303-nit SDR-in-HDR look,
  and that the launcher keeps `HDR_SDR_NITS` after the switch back
  (gamescope's code does not reset it).
- **App wrapper.** Every app runs under `run_app` in `foyer-app` (no
  `exec`). Foyer's SIGTERM to the process group reaches the app itself; the
  wrapper only notes it, runs its cleanup (HDR back on; after Jellyfin the
  refresh-rate limit and, in playback mode, the clock pin) with the signals
  ignored, so a second close cannot cut it short, and exits 143 whatever
  the app returned (electron dies with 133, mpv with 4, and Foyer toasts
  every status but 0, 143 and 137). Without a close request the app's own
  status passes through. One gap is left: a close that arrives in the
  instant between the wrapper's check and the start of the app is reported
  as 143, but the app still starts. Proven off the box:
  `tests/app-close.sh`. On the box the 143 for a requested close has been
  seen (2026-12-27: "Driving it" in the YouTube section, below).

Still open: 24/25 fps YouTube at 60 Hz is 3:2 pulldown plus 4.5-8.5 % of
the frames one refresh off (no refresh switching for browser clients, and
the frame clock: "GPU path" below); with `SDR_APPS=no`, or for an HDR app
at 60 fps, only `GPU_PERF=high` leaves room for the composite, and `high`
decodes wrong frames (GPU clock, above). The table's Red rows are history:
Red was the YouTube client until 2026-12-27 (next section).

Client facts measured here:

- **Red could not hardware-decode on Alpine** (Red: the YouTube client
  until 2026-12-27). qt6-qtwebengine 6.11.1 is built
  without VA-API (no `VaapiVideoDecoder` string in the library; Chromium
  reports `video_decode: disabled_software`). Red's "hardware video
  decoding" setting only changes flags. Software VP9: 4K24 ~1.6 cores,
  4K60 ~4.5 cores.
- **Alpine's chromium 158 can** (`VaapiVideoDecoder` for VP9 under
  XWayland, ANGLE on GL), started with `--ignore-gpu-blocklist
  --enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiIgnoreDriverChecks`
  (set not minimised). Its window is 32-bit ARGB; its log has
  `GetVSyncParametersIfAvailable() failed`.
- Mesa names the iGPU "Radeon Vega 11 Graphics (radeonsi raven)". VP9 and
  HEVC decode in hardware (seen); AV1 not checked, and not expected on this
  GPU generation.
- Red told Leanback the X screen size (`tv/h5vcc.js`), so on the 4K session
  YouTube served it up to 2160p VP9. VacuumTube is offered 2160p as well.
- chromium kiosk + the Smart-TV UA on `youtube.com/tv`, not signed in:
  "Sign in to confirm you're not a bot". Guest playback worked in Red.

### YouTube client: hardware decode is required (2026-12-17)

User requirement: software video decoding is not acceptable for the YouTube
client. Red could not meet it on Alpine (first bullet above): Qt 6.11.1 has a
`webengine-vaapi` feature, but it needs libva, GBM and Qt's Vulkan support
at build time and the bundled libvpx, and Alpine's qt6-qtwebengine recipe
lists `libvpx-dev` and no `libva-dev`. Giving Red VA-API meant our own
qt6-qtwebengine build (Chromium-sized); not attempted.

**VacuumTube is the YouTube client (user's decision, 2026-12-27). Red is
gone**: from the repo its package (`aports/foyer-red`), its logo, the `red`
branch of `foyer-app` and its place in the build and install lists; from
the box the package and its data (`/root/.config/ktechpit`,
`/root/.cache/ktechpit*`, `/var/lib/foyer/share/ktechpit`). A box set up
before that still has it: `apk del foyer-red`. VacuumTube is an Electron
wrapper around youtube.com/tv. Foyer's `youtube` tile (YouTube logo, "TV
mode") runs `foyer-app youtube`:
`electron /usr/lib/vacuumtube/app.asar --no-sandbox --fullscreen` through
`run_sdr`, with the switches of "GPU path" below. `foyer-app vacuumtube`,
the id of the tile it had on trial, starts the same. Where electron or the
app is missing, `foyer-app youtube` opens youtube.com/tv in chromium with
the Smart-TV user agent (signed out that ends at the bot check: last client
fact above).

- Packages: `aports/foyer-vacuumtube` (upstream's plain-JS `app.asar`
  2.1.1 and a default config; no tile of its own since r2; not in
  build-apks.sh's default set)
  and `electron`, which Alpine 3.24 does not ship. It comes from the Alpine
  electron maintainer's own repo: `electron@aya` 42.11.18-r0 (Chromium 148;
  106 MB download, 263 MB installed). On the box: the line
  `@aya https://ayakael.net/api/packages/forge/alpine/v3.24/backports` in
  `/etc/apk/repositories`, and the key from
  `https://ayakael.net/api/packages/forge/alpine/key` (`curl -JO` in
  `/etc/apk/keys`: the file must keep its name, `forge@b2ff...2aad.rsa.pub`).
  Third party, and built for 3.24 only as long as its maintainer keeps that
  branch. Not in provision.sh / make-image.sh yet: an image or a
  provisioned box has no VacuumTube, and its `youtube` tile opens the
  chromium fallback. A third-party repository and its key in every image
  is the user's decision, still open.
- Config: `/root/.config/VacuumTube/config.json`, seeded on first start
  from `/usr/lib/vacuumtube/config.default.json` (fullscreen, no
  self-update, SponsorBlock, AV1 hidden so YouTube serves VP9: this GPU has
  no AV1 decode; since package r1 `device_discoverability` off: no DIAL
  server, so phones on the LAN do not find the box for casting). The app
  fills in the keys that are missing with its own defaults and writes the
  file back, and `foyer-app` never writes a config that exists: a changed
  default reaches an installed box only through the app's settings or an
  edit of its config.json (with the app closed).
- Measured signed out, 4K TV, HDR session (output SDR while it runs),
  700 MHz, on Chromium's default GPU path (2026-12-17; "GPU path" below).
  Decoder in every VacuumTube row: `VaapiVideoDecoder`, VP9.

  | Big Buck Bunny 60 fps (`aqz-KE-bpKQ`) | On screen | Dropped | Package |
  |---|---|---|---|
  | 720p60 | 60.1 fps, every frame 1 refresh | 0 % | 16 W |
  | 1440p60 | 58-60 fps | 0.2-3 % | 19 W |
  | 2160p60 | 54-56 fps | 6-11 % | 22 W |
  | Red, 2160p60 (software, for comparison) | 54-58 fps | 3-9 % | 40 W |

  At 2160p60 the GPU's decode engine is busy 80 % of the time (14-15 ms per
  frame). That alone is not the limit: on Vulkan (next item) the decoder
  is as busy, and 0.2-2.2 % of the frames are dropped.
- **GPU path: Vulkan (2026-12-27, foyer-session r26).** The table above is
  Chromium's default under X11, ANGLE on OpenGL. There a hardware decoded
  4K60 stream costs about three jobs per frame on the 3D engine and two
  more in Xwayland (0.34 s + 0.31 s of GPU time per second at 700 MHz), and
  the frames wait for each other. `foyer-app` starts VacuumTube with
  `--use-angle=vulkan
  --enable-features=Vulkan,DefaultANGLEVulkan,VulkanFromANGLE,VaapiIgnoreDriverChecks`
  in `ELECTRON_USER_FLAGS` (Alpine's electron launcher puts that last on
  the line; VacuumTube adds its own features to the list): one job per
  frame (0.13 s/s) and none in Xwayland, the picture goes to gamescope
  through its Vulkan layer. Without `VaapiIgnoreDriverChecks` Chromium on
  Vulkan decodes in software on every GPU that is not Intel's
  (`media/mojo/services/gpu_mojo_media_client_linux.cc` in Chromium 148;
  seen: `VpxVideoDecoder`). `FOYER_VACUUMTUBE_FLAGS` in an env.d file
  replaces the switches; set and empty, it gives Chromium's default back.
  Seen on electron's command line and in DevTools' GPU data
  (`ANGLE_VULKAN`, `GaneshVulkan`, `VaapiVideoDecoder`). Signed in, 4K TV,
  output SDR, 700 MHz, every start from the tile, 60 s windows:

  | Big Buck Bunny 2160p60 VP9 | Dropped | Per minute | Package |
  |---|---|---|---|
  | OpenGL, the default (4 windows, 2 starts) | 5.7-10.9 % | 205-393 | 22 W |
  | Vulkan, the shipped switches: 11 of 17 starts (16 windows) | 0.17-0.31 % | 6-11 | 16 W |
  | the same: the other 6 starts (9 windows) | 1.1-2.2 % | 39-78 | 16 W |
  | Vulkan without `VaapiIgnoreDriverChecks` (software) | 1.6-1.7 % | 58-60 | 28 W |
  | OpenGL, `--disable-features=VideoDecodeBatching` | 18 % | 660-670 | 20 W |
  | `--use-angle=gl-egl` (decodes in software) | 18 % | 650-670 | 39 W |
  | Vulkan, `--disable-frame-rate-limit` | 4 pictures a second on screen | | 14 W |

  Dropped: the video element's count, read through the test's DevTools
  port. The two rows of the shipped switches count the frames held for
  more than one refresh instead, which every window has: in the nine of
  their windows that have both, the two counts are within two frames of
  each other. The port was on in every other row and in the 24 fps
  windows. A 24 fps film (CHARGE, 3840x1608 VP9, 45 s windows): no frame
  dropped on either path; frames one refresh off their 3:2 slot 13-14 % on
  OpenGL, 4.5-8.5 % on Vulkan; 15 W and 13-14 W.

  What is left is the frame clock. Under X11 Chromium gets no vsync signal
  and runs its compositor from the refresh rate the X server reports.
  gamescope's Xwayland reports a CVT mode of 59.981 Hz
  (`scripts/debug/xrr-rate.py`), and the TV link runs at 60.111 Hz: page
  flips against the kernel's clock, which chrony keeps on NTP time
  (uncorrected it would be 28 ppm slow). So the mode's 594 MHz clock is
  about 0.18 % fast, like the TSC (the kernel marks it unstable at boot:
  0.177 % against HPET). The video follows the HDMI audio clock and with it
  the display. The compositor falls one frame behind every 7.7 s: 7.8
  frames a minute, the "6-11" row, where the late frames come one or two
  at a time. In the windows of the row under it they come one to five at a
  time and in bursts of 6 to 18 within 2-5 s, three to six bursts a
  window; one window has 31 over 8 s in a row. A start has one rate or the
  other in all its windows (four starts had two to five windows, five
  minutes of windows at most), and the decoder's and the 3D engine's jobs
  take the same time in both (medians 11.8-11.9 ms and 2.1-2.2 ms). Neither
  the test's DevTools port nor its seek through the player API nor the part
  of the film decides which rate a start gets: both were seen with and
  without the port, with and without the seek, and on the same part of the
  film. Of the 17 starts (12 of them one run later that evening: one
  window each, account and output mode not read in that run), the 6
  without the port (the installed state) gave the low rate three times and
  the higher one three times, the 11 with it eight times and three times;
  with the seek it was four and three, without it seven and three; three
  starts with the same steps, whose windows ended within a second of each
  other in the film, gave 0.19, 0.17 and 2.07 %. What does decide it is
  not known, and 17 starts cannot show whether one of the three shifts the
  odds. At 24 fps the same drift is what moves frames off their slot. Not
  tried: VacuumTube as a native Wayland client (frame callbacks are the
  real vblank; gamescope would have to run with `--expose-wayland`), and a
  rate from Xwayland that is not below the display's.

  The UI on Vulkan looked right in six screenshots (home feed, side menu,
  settings, the player with its controls, full-screen video): the
  corruption that `foyer-app` records for QtWebEngine on Vulkan did not
  show.
- Open. The list is from the signed-out trial of 2026-12-17; the runs of
  2026-12-27 were signed in, on the user's account:
  - Two of three videos (`3E-T_lx4YBU`, `R6MlUcmOul8`) ended in
    VacuumTube's dialog "This video couldn't be decoded. Movies aren't
    supported in VacuumTube due to encryption. If this happens on other
    videos, try logging in or switching accounts." Big Buck Bunny played
    before and after. Signed in the dialog did not come up (two videos,
    about twenty starts); the two refused ones were not tried again.
  - Quality "auto" stayed at 720p for the 60 fps clip (1440p on a later
    load) although the player listed 2160p as optimal; 2160p was set
    through the player API (`setPlaybackQualityRange`). Signed in, with
    2160p stored as the player's quality (`yt-player-quality`), the clip
    came up at 2160p60 on every start.
  - No 30 fps video is measured; a 24 fps one is ("GPU path", above).
  - The air mouse inside VacuumTube.
  - The launch deep link: settled. VacuumTube 2.1.1 takes the last
    positional argument, counted from the line's third word, as the link
    to open at start (`src/index.js`). Since r25 the app's path comes
    first on electron's line, and on the box a start from the tile has
    `window.h5vcc.runtime.initialDeepLink` = null (2026-12-27, r26).
    `tests/vacuumtube.sh` pins the order of the arguments.
  - **Security, deferred to later work (user's decision, 2026-12-18).**
    VacuumTube runs YouTube's page with `contextIsolation: false` and
    `sandbox: false` (`src/index.js` 356-360; the preload also runs in
    sub-frames) next to preload code that loads fs and os, and for
    casting http and dgram: the page shares its JavaScript world with
    Node-capable code, here as root. Upstream's design. What limits it
    today and the fix options: `plans/youtube-clients.md`, section (d).
- First start shows YouTube's sign-in code screen; "More options" has
  "Watch as guest".
- Driving it: a second instance forwards a deep link to the running one
  (`electron /usr/lib/vacuumtube/app.asar --no-sandbox --deeplink URL` with
  the first one's environment); setting `location` or `?v=` is dropped.
  DevTools: `export ELECTRON_USER_FLAGS="--remote-debugging-port=9224"` in
  an env.d file (`foyer-app` puts its GPU switches in front of it). A
  SIGTERM to the group ends electron with exit 133 (SIGTRAP; the status
  seen once, the kernel's `trap int3` line at each of the 17 closes of
  VacuumTube that `foyer.log` held on the evening of 2026-12-27; the log's
  stamps are UTC and date them 12-28) and mpv with 4 (leaving Live TV with
  Back gives 0).
  Up to r23 Foyer showed "VacuumTube crashed (signal 5)" or "Live TV exited
  with error 4" for that, also when the close came from Foyer's own menu:
  it takes only exit status 0, 143 and 137 as a normal end (`report_exit`
  in `foyer/src/core/app.cpp`). From r24 the wrapper reports 143 for a
  requested close (App wrapper, above): seen on the box on 2026-12-27 for
  VacuumTube, Live TV and Twitch (`exited with 143`, no toast). The closes
  were the test's SIGTERM to the group, none from Foyer's own menu.
- Other candidates and sources: `plans/youtube-clients.md`.

### Hard reset on a forced DPM switch (2026-12-17)

`echo auto > power_dpm_force_performance_level` right after `high`, on the
idle launcher, reset the box. Next boot: `x86/amd: Previous system reset
reason [0x08000800]: an uncorrected error caused a data fabric sync flood
event`. The same switch during playback was fine twice;
`profile_standard` → `auto` (gpu-perf.lua, 10 times since 12-10) never
coincided with a reset. Rule: **never force `high` → `auto`**, and do not
lower the level at runtime without need (the session pin never does).
`/var/log/messages` has four earlier boots without a shutdown sequence
(12-06 02:22 and 04:28, 12-14 23:18, 12-15 01:09 UTC), cause unknown: the
reset reason is only in the next boot's dmesg and `/var/log/dmesg` keeps
one boot.

### Driving the box from here (`scripts/debug/`, as root on the box)

Copy the scripts to `/tmp` (tmpfs: a reboot wipes it) or stream one:
`ssh root@BOX 'python3 - 20 label' < scripts/debug/frame-pacing.py`.
`gamescopectl` needs `XDG_RUNTIME_DIR=/run/foyer
GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`.

- **An idle screen is not a free TV.** Ask the user before driving the TV
  (keys, launching or closing apps, commands through an app's server
  session) and wait for the go-ahead. During a run, check before every
  step that the app you launched is still the one running (`pidof` against
  the launch pid): an exit or launch you did not cause means the user has
  the remote. On 2026-12-17 a test started on an idle screen; the user sat
  down mid-run and two Jellyfin "play on this device" commands changed the
  channel in the user's own session, with the sound still muted by the
  test.
- `frame-pacing.py SECONDS [LABEL]`: flips/s, `dseq` (refresh periods per
  flip: 60 fps = all 1, 30 fps = all 2, 24 fps = 3/2 alternating), GPU
  clock and load, GPU ms per process, scanout planes, package power, CPU
  per process/thread.
- `gamescopectl screenshot /tmp/x.png`: what is on the TV.
- `inject-keys.py enter sleep=1 right ...`: a temporary uinput keyboard;
  keys go to whatever is in front. In Foyer a first key may only wake the
  screensaver, and keys sent right after an app closed were lost. `home`
  does not move the focus back to the first tile when a tile already has
  it, and `down` from the third or fourth tile of the first row did not
  reach the shorter second row: go `left` to the first tile, then count.
  `esc` moves focus to the tab bar. Check the focus with a screenshot
  before `enter`, and confirm with `Launched '<tile title>'` in
  `foyer.log` (the app's log file is named after the title:
  `apps/live-tv.log`).
- `cdp.py info|media|frames N|gpuinfo|eval JS|nav URL`: DevTools for the
  QtWebEngine app (jellyfin-desktop) after
  `echo 'export QTWEBENGINE_REMOTE_DEBUGGING=127.0.0.1:9222' > /etc/foyer/env.d/90-debug`
  and a relaunch from Foyer (delete the file afterwards); chromium/Electron
  take `--remote-debugging-port=N` (`CDP_PORT=N cdp.py ...`).
- `xwins.py`: the session's X windows (size, depth, mapped, class).
- `xrr-rate.py`: the refresh rate the X server reports to its clients (what
  Chromium's frame clock runs from).
- Open a video in the running VacuumTube: its deep link ("Driving it" in
  the YouTube section). A clip played in the user's profile lands in the
  watch history and gets a resume point: say so in the report.
- Close an app the way Foyer does: `kill -TERM -PGID`, PGID = the pid in
  `Launched '...' (pid N` (busybox `kill` takes no `--`).
- `wpctl set-mute @DEFAULT_SINK@ 1` for quiet tests: it survives a reboot,
  set it back.
- `scripts/build-apks.sh` fails at signing (`mktemp`) when `TMPDIR` points
  outside the sandbox: `env -u TMPDIR scripts/build-apks.sh PKG`. Same for
  `scripts/build-debs.sh`, which then fails in `dpkg-deb` and leaves an
  empty .deb behind. With `TMP` or `TEMP` set that way, foyer's own tests
  fail in the package's `check()` (`temp_directory_path`): `env -u TMPDIR
  -u TMP -u TEMP scripts/build-apks.sh foyer`.

## Live TV (IPTV; foyer-session r24)

`foyer-app iptv` (tile "Live TV") = mpv with a channel browser:
`session/mpv/iptv.lua` + `iptv.conf` (→ `/usr/lib/foyer/mpv/`). No guide
(EPG) and no recording: if those are wanted, Jellyfin Live TV on the server
is the next step (`plans/iptv.md`).

**Jellyfin Live TV, first trial 2026-12-17** (the user set up the M3U
tuner, the XMLTV guide and a recordings folder on the server; details in
`plans/iptv.md`, "Trial on the box"). Cut short, so no verdict yet. Seen:
one 1080p30 channel played cleanly (VA-API, 30 fps on screen) but took
25 s to start; one channel showed no picture and one got HTTP 500 from the
server; the user saw Jellyfin draw icons over other content in the Live TV
tab (not reproduced, cause open); the app shows all times in UTC because
the box has no time zone.

- Channel list: `/etc/foyer/iptv.url` holds the URL of an M3U playlist or a
  local path. Default: iptv-org's US list
  (`https://iptv-org.github.io/iptv/countries/us.m3u`). A URL is fetched
  with curl (5 s to connect, 20 s and 8 MiB at most) into
  `/var/lib/foyer/state/iptv/playlist.m3u` when there is no copy, when the
  copy is older than 12 h or when it came from another URL (`playlist.url`
  next to it holds the URL of the copy); if the fetch fails or brings
  something that is no playlist, the cached copy is used and the next
  start tries again. Without `iptv.url`: `/etc/foyer/iptv.m3u`.
- Read from the playlist: title, `group-title` (several separated by `;`)
  and the `#EXTVLCOPT` user agent / referrer lines. The title is what
  follows the attributes: the `key="value"` pairs after the duration are
  stepped over, so a comma in a value or a quote in a title does no harm.
  Entries labelled `[Geo-blocked]` or `[Not 24/7]`, alone or together in
  one pair of brackets (`[Not 24/7;Geo-blocked]`), are left out (script
  option `iptv-skip`). 2026-12-18: 1,327 channels in 29 groups. The list is
  remote data and not trusted:
  - Only network stream URLs are taken, and of those only protocols that
    mpv itself marks as safe network protocols (http, https, rtmp, rtmps,
    rtsp, rtsps, rtp, srt, mms, mmsh): for these mpv lets what arrives
    point only to other network streams. `udp://` is left out on purpose:
    mpv treats what it receives on a UDP port like a file the user opened
    (`check_origin` in its `stream.c`), so anyone who can send the box a
    datagram could make it read and write local files (found by the review
    of 2026-12-18). A scheme in upper case is stored in lower case (ffmpeg
    knows no protocol `HTTP`).
  - Titles, group names, user agents and referrers lose their control
    characters and the bytes that never occur in UTF-8 (0xC0, 0xC1, 0xF5
    to 0xFF), each replaced by a blank: the OSD of mpv 0.41 takes U+0092
    as an escape code, that of mpv 0.40 (the Debian images) the bytes 0xFD
    and 0xFE. A line of more than 4096 bytes is not read; as the `#EXTINF`
    or URL line it takes its entry with it.
  - A playlist group called Favourites or All channels is shown with
    " (playlist)" after its name: those two names belong to the built-in
    lists.
  - A local list has to be a regular file (`foyer-app` stops with "no
    channel list" otherwise). A list that cannot be read to its end is
    logged and the channels read so far stay; with none, "no channels"
    shows and Back still leaves. Before r24 a read error ended the script:
    mpv stayed up without the script's keys, a black screen on which Back
    did nothing (seen in the sandbox).
- Keys: Up/Down = previous/next channel of the group, OK = channel list,
  Left = group list (Favourites, the groups, All channels), Right =
  favourite on/off, Back = from a channel list reached through the group
  list back to the group list, else close the list, or leave Live TV. Bound in mpv:
  the arrows; Enter and `MBTN_LEFT` as OK (the air mouse's OK is a HID
  button, `0x090001`, so a click wherever the pointer is); Esc, Backspace
  and `GO_BACK` (HID AC Back) as Back. The lists are mpv's console
  (`mp.input` select), which takes the keys and the pointer while one is
  open: there Backspace only edits the search line, `GO_BACK` is unbound,
  a click chooses the row under the pointer or, off the list, closes it,
  and the highlight follows a pointer that moves over a row (an air
  mouse's pointer moves with the hand, so OK then chose another channel
  than Up and Down had reached). So while a list is open iptv.lua puts a
  key section of its own on top: Back = close, OK = Enter = the
  highlighted row, pointer movement taken and ignored. It has to follow
  the console's, 0.1 s after the list opens: a key pressed or a pointer
  moved before that gets the console's meaning. `window-dragging=no` in
  iptv.conf, or an OK press with a moving pointer is taken for a window
  drag and lost. Proven in the sandbox's mpv 0.41 (`tests/iptv.sh`: key
  presses through mpv's input system, headless; for the pointer the list
  is drawn on a real OSD, `--vo=kitty` with the picture thrown away).
  **Not checked with the air mouse itself.**
- State: `/var/lib/foyer/state/iptv/state.json` (last channel, its group,
  favourites). The first start opens the group list on News; later starts
  resume the last channel.
- mpv: `hwdec=vaapi`, `deinterlace=auto`, `ytdl=no`, started with
  `--no-config --include=iptv.conf`. The output is switched to SDR as for
  the browser apps (`run_sdr`). "No signal" shows for a stream that fails
  or ends, not for a channel change. A server that does not answer is
  given up after 15 s (`network-timeout`); a first connection that fails
  is not tried again; a stream that breaks off is connected again (four
  tries, after waits of 0, 1, 3 and 7 s). Seen in `tests/iptv.sh`, not on
  the box.
- mpv's OSD and its console need a fontconfig font, and neither mpv nor
  foyer-session depends on one: the box has a font only because chromium
  pulls in font-opensans. Without a font the console fails when a list
  opens (seen in the test sandbox, which has no font package:
  `tests/iptv.sh` points mpv at the launcher's font for its OSD case). A
  profile with `apps-media` and without `apps-browser` needs a font
  package.
- Measured with a uinput keyboard: ABC News Live 1080p = 30.1 fps on
  screen, every frame held 2 refreshes, VA-API decode, direct scanout,
  15 W. The first News channel stalled for seconds at a time. Free lists
  carry dead and slow streams (`plans/iptv.md` counted about 11 % dead in
  this one).
- Off the box: `tests/iptv.sh` (keys, the pointer in a list, favourites,
  parser, cache, mpv's arguments, "No signal"; real mpv in the sandbox)
  and `tests/vacuumtube.sh` (config seeding, electron's arguments, the
  default settings). When adding a check, break the thing it guards in a
  copy of the tree and see the check fail: checks that could not fail
  were found that way on 2026-12-18.

## Air mouse (XING WEI 2.4G, USB 4842:0001)

Foyer reads the remote itself (`foyer/src/input/airmouse.cpp`). Every
button arrives as an MSC_SCAN HID usage followed by the kernel's EV_KEY;
the remap (Settings → Air mouse, `[input.airmouse]` in settings.toml) is
keyed by the usage. Defaults: D-pad `0x0C0042..45` Up/Down/Left/Right,
OK `0x090001` + Select `0x0C0041` Accept, Back `0x0C0224` + Backspace
`0x07002A` Back, Home `0x0C0223`, Menu `0x070065`, Mute `0x0C00E2`, Vol
`0x0C00E9`/`EA`, Mic `0x0C00CF` (unassigned), Power `0x010081` → power menu.
While Foyer is in front, the button nodes are EVIOCGRAB'd. They are
released while an app runs. The System Control node (Power) stays grabbed,
so the remote never reaches acpid's `poweroff`.

## On the device

| | |
|---|---|
| Config | `/etc/foyer/` — `settings.toml`, `layout.toml`, `apps.d/*.toml`, `themes/`, `session.conf` |
| Session | `/usr/lib/foyer/session.sh` on tty1 (OpenRC `inittab`) |
| Logs | `/var/lib/foyer/state/foyer/foyer.log` (emptied whenever a Foyer process starts, the in-app menu included), per-app in `.../apps/` |
| Control | `foyer-ctl {audio,display,net,wifi,bt,sys,power} ...` |
| Update | `foyer-update [--check] [TAG]` |
| Restart UI | `kill -9 $(pidof gamescope-wl)` (init respawns the session) |

## Conventions

- **One branch (`main`)**; short-lived topic branches merged same day. Releases
  = git tags + GitHub release assets.
- `foyer` is a git submodule (pinned tag); `foyer-os` is the build framework.
- Never exec on the host (outside the distrobox) without approval; all build
  tooling runs in the bwrap sandbox.
- When the user corrects a fact or framing in conversation, update the
  relevant docs (this file, `README.md`, `hardwarefacts*.md`, `plans/`) in
  the same change.
- Keep `foyer-ctl` busybox-awk clean (POSIX sh + awk).
