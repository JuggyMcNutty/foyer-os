# YouTube TV-style clients for foyer-os: what to trial after Red

**Outcome (2026-12-27):** VacuumTube, number 1 below, is the YouTube client: Foyer's `youtube` tile starts it, with Chromium on Vulkan (`AGENTS.md`, "GPU path"). Red is removed from the repo and from the box, by the user's decision. Everything below is the research as it was written on 2026-12-17 and 2026-12-18: where it calls Red the client or VacuumTube a trial, read it as history. Of the risks in (c), number 2 is settled on this box (Electron 42 decodes VP9 in hardware: `VaapiVideoDecoder`), number 7 too (2160p is offered and plays), and number 11 did not show on Electron's Vulkan path (player overlay, home feed and side menu looked clean in screenshots). Section (d) is as open as it was.

Research only, 2026-12-17. I changed nothing in the repo and ran nothing on the box. Each claim was checked against the cited source today unless it is marked unverified. Facts marked "measured on the box" come from today's uncommitted `AGENTS.md` in the working tree, which is not my work.

## Headline

- **Trial VacuumTube first.** It is the most complete and most active Leanback wrapper I found: release 2.1.1 on 2026-11-17, commits up to 2026-12-15.[1][2] Nothing in it needs rebuilding for musl: I unpacked the 2.1.1 release, and its `app.asar` holds 389 files and no native modules.[2]
- **The gain over Red on this box is hardware decode.** Measured on the box: Alpine's `qt6-qtwebengine` is built without VA-API, so Red decodes VP9 in software (4K60 takes about 4.5 cores), while Alpine's `chromium` hardware-decodes VP9 under XWayland. Alpine's `electron` recipe sets `use_vaapi=true` as well; that build has not been tried on the box.[24]
- **Electron is the catch.** Alpine 3.24 and 3.25 have no `electron` package in main or community.[18][111] Edge has `electron 43.9.1-r1`, in `testing` only, and it cannot install on 3.24: five sonames are missing, among them `libavcodec.so.63`.[113][108]
- **There is a 3.24 build, but it is frozen.** The Alpine electron maintainer keeps his packages "up to date against the latest release of Alpine" in his own apk repo.[26] For 3.24 that repo holds `electron 42.11.18-r0`, built 2026-11-01, and all 66 of its dependencies resolve against the 3.24 indexes.[90][108] For 3.25 it holds 43.9.2-r0.[112]
- **The Chromium fallback needs another user agent.** `session/bin/foyer-app` sends a Tizen 2.3 string. One project measured its Tizen profile at "720p and below, hard capped" and its PS4 profile at 2160p60; another marks Tizen and webOS strings as not reaching 1080.[50][46] Measured on the box: that fallback, signed out, stops at "Sign in to confirm you're not a bot".
- **Red on the box is two releases old.** `aports/foyer-red` builds 10.4.0. Version 10.4.1 fixed "videos stopping after about a minute" and 10.4.2 fixed Google sign-in.[66]
- **VacuumTube does not embed TizenTube.** Neither the 2.1.1 source nor `main` mentions it; ad blocking, SponsorBlock and DeArrow are its own modules.[104]
- **Limits shared by every candidate:** YouTube's stream attestation can stop playback after about 45 s on affected accounts, and it was reproduced on plain `youtube.com/tv` in a browser.[33] No candidate offers HDR under gamescope or refresh-rate matching today.[10][16]

## (a) Comparison

| Candidate | Stack, licence, status | Features | Alpine 3.24 (musl) | Known problems |
|---|---|---|---|---|
| **VacuumTube 2.1.1** | Electron wrapper around youtube.com/tv (upstream pins `electron ^45.3.2`), MIT, 88 open issues [1][3] | Ad block, SponsorBlock, DeArrow, Return Dislikes, per-codec filter (WebM, VP8, VP9, AV1), hardware-decoding toggle, Unlock Resolution, DIAL casting, custom CSS, controller support [1][6] | No package in 3.24 or 3.25. Edge/testing `vacuumtube 2.1.1-r1` is `app.asar` plus `depends="electron"` [20][22]. Flathub `rocks.shy.VacuumTube` [72] | No HDR in gamescope sessions [10][11]; freezes and flashes with hardware decoding on Steam Deck [14][17]; no refresh-rate switching [16]; no Widevine [39] |
| **Red 10.4.2** (box: 10.4.0) | Qt 6.11+ QtWebEngine; GPL-3.0-or-later plus a source-available licensing module; released 2026-12-12 [44][109][45] | TV mode, ad block, SponsorBlock, Return Dislikes, preferred codec, gamepad, `red --tv`, `red --profile NAME` [44][67]. Its VA-API toggle does nothing on Alpine (measured on the box). DeArrow is listed as "LATER" [110] | Built by `aports/foyer-red`. Upstream ships an AppImage, Flathub `com.ktechpit.red` and a snap [44] | TV mode shows page scripts `Cobalt/19.lts.0-qa` and sends `Cobalt/25.lts.40` on the wire [65]. A VacuumTube PR suspected that same split in attestation failures [35] |
| **Chromium 158 kiosk on /tv** (today's fallback) | Alpine community `158.0.8127.107-r0`, built with `use_vaapi` and `proprietary_codecs=true` [32][63] | Leanback as YouTube serves it, including "Link with TV code" [85]. Ad block, SponsorBlock and a codec filter need an extension or a sidecar | Installed. The launcher reads `/etc/chromium/*.conf` and `CHROMIUM_USER_FLAGS` [62] | Desktop user agents get a redirect page [89]; Tizen and webOS user agents are reported capped below 1080p [46][50] |
| **Firefox 160 kiosk on /tv** | Gecko; Alpine community `160.0-r0` [78] | Add-ons such as uBlock Origin [64]; VA-API on by default on AMD since Firefox 136 [82]; AV1 off with `media.av1.enabled` [101] | `apk add firefox`, `firefox --kiosk URL` [82] | Needs a user-agent override [89]. The one gamescope write-up calls gamescope's Wayland too minimal for Firefox, nests KWin and turns VA-API off [64] |
| **TizenTube** (userscript) | JS bundle `@foxreis/tizentube` 1.15.2, GPL-3.0-only; last push 2026-10-16 [52][53] | Ad block, SponsorBlock, DeArrow, speed control, picture-in-picture [52] | Not a Linux app: a TizenBrew module, and TizenTube Cobalt is Android-only [52][103]. A small Windows project injects the bundle into Electron [50] | Its auto frame rate needs a native `h5vcc.tizentube.SetFrameRate` bridge [54] |
| **marcosrg9/YouTubeTV 3.0.1** | Electron from castlabs (`v37.10.3+wvcus`, Widevine), MIT; last stable release 2026-02-06 [41][47] | Casting from the phone, up to 4K, DRM [41] | `.deb` and `.rpm` only, tied to castlabs' prebuilt Electron [41][47] | No ad blocking: the author rejects it [41] |
| Small wrappers | `youtube-cast-receiver` 1.0.3 (Electron 43, user-agent spoof, fullscreen) [85]; `decktube` 1.0.4 (8 commits, all on one day) [106]; `pelasgus/youtube-tv` (Rust, no releases) [114] | — | Prebuilt glibc packages | Nothing VacuumTube lacks |
| **Cobalt 27.lts** (YouTube's own TV runtime) | Chromium-based, BSD-3-Clause; several releases a month [59] | The official runtime | No package. Releases carry only Evergreen `.crx` cores for a partner-built loader [58][59]. Linux means a source build, "tested on a clean Ubuntu 22.04" [57] | Linux is the "developer workstation" target; hardware decoding is validated on AOSP or RDK [58]. Certified devices sign requests with a secret key [60] |
| **FreeTube 0.26.1-beta** | Electron, AGPL-3.0; released 2026-12-11 [69][74] | No ads, SponsorBlock, DeArrow, external player, local profiles; no Google account [69] | Edge/testing `freetube 0.26.1-r0` [21]; Flathub `io.freetubeapp.FreeTube` [74] | Desktop UI: gamepad navigation and remote-control support are open requests from 2023 and 2025 [70][71] |
| mpv / yt-dlp front ends | PlasmaTube (mpv, yt-dlp, Invidious/Piped/PeerTube) [77]; Minitube (Qt 5, mpv; last push 2024-10) [96] | Desktop layouts, not Leanback | `plasmatube 26.04.2-r0` and `pipe-viewer 0.5.3` in community [79][97] | My GitHub searches found no mpv/yt-dlp client with a 10-foot UI |
| Plasma Bigscreen + Aura | KDE TV shell; Aura is its QtWebEngine browser "designed to be used with remotes" [105][76] | Not YouTube clients | In 3.25 and edge only [102][81] | Bigscreen's own site points to VacuumTube for YouTube [75] |
| Sidecars | iSponsorBlockTV 2.11.0 (Python): SponsorBlock skipping plus ad mute and skip for a YouTube TV app, paired by TV code [68]. `yt-cast-receiver` (Node): a DIAL cast receiver for your own player [86] | — | Python wheel / Node library | Not clients. Untested against a desktop Leanback session |
| Android apps | SmartTube, TizenTube Cobalt [95][55] | — | Only through Waydroid (`waydroid 1.6.2-r0`) [80] | Not evaluated |

## (b) Ranked top 3 to trial

**Before comparing anything, bump `foyer-red` to 10.4.2** (see the changelog entries above).[66] One thing to check while there: Red's LICENSING.md allows building the licensing module unmodified "for your own use" but not redistributing it, which matters if `foyer-red` APKs are published as release assets.[109]

Number 1 is the best client if Electron behaves; number 2 is the one whose decode path is already proven on this box. Whichever is added to `foyer-app` should go through its `run_sdr` wrapper, as Red and Chromium do in the working tree.

### 1. VacuumTube 2.1.1 on the maintainer's Electron 42

It has the full feature list, blocks AV1 while keeping VP9, signs in with a TV code and takes casts without a code since 1.8.0.[1][38][40] Several Google accounts can be signed in at once.[92] Alpine edge shipped VacuumTube 2.0.1 to 2.1.1 on Electron 42.11.18 from 2026-10-23 to 2026-12-04, so this pairing was distributed; I did not run it.[98][99]

```sh
# Electron 42.11.18-r0 for 3.24, from the Alpine electron maintainer's apk repo (third party; tagged so only named packages come from it)
cd /etc/apk/keys && curl -JO https://ayakael.net/api/packages/forge/alpine/key    # saved as forge@b2ff…2aad.rsa.pub
echo '@aya https://ayakael.net/api/packages/forge/alpine/v3.24/backports' >> /etc/apk/repositories
apk add electron@aya libva mesa-va-gallium
# the app is plain JS: take it from the upstream release
curl -LO https://github.com/shy1132/VacuumTube/releases/download/v2.1.1/VacuumTube-x64.tar.gz
tar -xzf VacuumTube-x64.tar.gz VacuumTube-x64/resources/app.asar
install -Dm644 VacuumTube-x64/resources/app.asar /usr/lib/vacuumtube/app.asar
# root, XWayland, fullscreen
electron /usr/lib/vacuumtube/app.asar --no-sandbox --ozone-platform=x11 --fullscreen
```

- **Packaging.** For the image, either install the release's `app.asar` as above or use the aports recipe (`nodejs`, `npm`, `npm i`, `npm run linux:build-unpacked`).[22] Its `startvacuumtube` wrapper forwards no arguments, so call `electron` directly.[23]
- **Flags.** `--no-sandbox` is Electron's documented switch.[84] Electron 38 and later run as a native Wayland client when `XDG_SESSION_TYPE=wayland`; `--ozone-platform=x11` forces XWayland.[83] Write Chromium flags as `--name=value`, the form the README asks for.[1] Alpine's `electron` wrapper also reads `/etc/electron/*.conf` and `ELECTRON_USER_FLAGS`.[25]
- **VA-API.** `hardware_decoding` defaults to true and enables `AcceleratedVideoDecoder`, `AcceleratedVideoDecodeLinuxGL` and `AcceleratedVideoDecodeLinuxZeroCopyGL`.[4][6] The Alpine recipe builds with `use_vaapi=true`, but the package does not depend on libva, hence the explicit `libva mesa-va-gallium`.[24][90] Check with `--debug-gpu`, which opens `chrome://gpu`, or with `--remote-debugging-port=N` and the working tree's `scripts/debug/cdp.py`.[1] If it decodes in software, add the extras that worked for Chromium on this box to `flags.txt`: `--ignore-gpu-blocklist` and `--enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder,VaapiIgnoreDriverChecks`. VacuumTube merges them with its own.[4]
- **Config.** `~/.config/VacuumTube/config.json`, or `--portable DIR`; extra Chromium flags go in `flags.txt` in the same folder.[1] A partial file is merged with the defaults.[6] Pre-seed:
  `{"fullscreen": true, "auto_update": false, "h264ify": true, "h264ify_disable_av1": true, "h264ify_disable_vp9": false, "h264ify_disable_vp8": false, "h264ify_disable_webm": false, "sponsorblock": true, "dearrow": true, "dislikes": true}`
  (`h264ify` on its own blocks WebM, VP8, VP9 and AV1, so the three `false` entries are needed to keep VP9.)[6][7]
- **Other routes to Electron.**
  - Alpine 3.25: the same repo has `electron 43.9.2-r0`, and its dependencies resolve on 3.25.[112][111]
  - Build the `electron` aport yourself: a Chromium-scale build.[24]
  - Flatpak (`flatpak 1.16.6` is in 3.24 community): `flatpak install flathub rocks.shy.VacuumTube`, then `flatpak run rocks.shy.VacuumTube -- (args)`.[31][72][1] That build bundles upstream's Electron on `org.freedesktop.Platform` 26.08.[48]

### 2. Chromium kiosk with a PS4 user agent

No new packages. `foyer-app` already reads the user agent from `/etc/foyer/smarttv-ua`, so the trial is one file plus launching Chromium instead of Red. For the launcher itself, append the VA-API switches below to `CHROMIUM_ARGS`.

```sh
printf '%s\n' 'Mozilla/5.0 (PS4; Leanback Shell) Cobalt/24.lts.13.1032728-gold v8/8.8.278.8-jit gles Starboard/14, SystemIntegratorName_PS4_ChipsetModelNumber_2024/FirmwareVersion (Sony, PS4, Wired)' > /etc/foyer/smarttv-ua
chromium --no-sandbox --kiosk --start-fullscreen --force-device-scale-factor=1 --ignore-gpu-blocklist \
  --enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiIgnoreDriverChecks \
  --user-agent="$(cat /etc/foyer/smarttv-ua)" https://www.youtube.com/tv
```

- **User agent.** That string is the profile measured at 2160p60 on Windows; the same source says YouTube also picks the stream from the viewport size in CSS pixels, hence the scale factor.[50][51] A second option is the default of marcosrg9/YouTubeTV: `Mozilla/5.0 (PS4; Leanback Shell) Gecko/20100101 Firefox/65.0 LeanbackShell/01.00.01.75 Sony PS4/ (PS4, , no, CH)`.[46] Both returned the Leanback app in my fetch today, as did Tizen 6 and webOS strings; desktop Chrome and Firefox strings got "You are being directed to youtube.com".[89]
- **VA-API.** Measured on the box: with this flag set (not minimised) Chromium 158 hardware-decodes VP9 under XWayland, and a local 4K60 clip reached 57 fps with HDR output off. The Arch wiki expects VA-API to need no flags since Chromium 143, and notes that Chromium only accelerates video larger than 720p.[61]
- **AV1.** I found no documented switch. Use an h264ify-type extension (the Arch wiki names "enhanced-h264ify" and "Not yet, AV1"), or a small unpacked one loaded with `--load-extension=DIR` that hides `av01` from `MediaSource.isTypeSupported` and `canPlayType`, as VacuumTube's module does.[61][7] Google's plan removes that switch from branded Chrome only.[88]
- **Ads and SponsorBlock.** Either inject TizenTube's bundle (`https://cdn.jsdelivr.net/npm/@foxreis/tizentube@{version}/dist/userScript.js`) from the same extension, or run iSponsorBlockTV beside it.[50][68] The Windows shell disables Trusted Types because they "block userscripts".[107]
- **Root.** Alpine's launcher adds `--user-data-dir` by itself when run as root.[62]

### 3. Firefox kiosk

A second engine for the case that Chromium's decode path misbehaves under gamescope. One VacuumTube user reports going "back to Firefox kiosk mode with a spoofed user agent" when playback broke, and the reporter of the attestation issue publishes a Firefox kiosk setup for gamescope.[34][64]

```sh
apk add firefox        # 160.0-r0
MOZ_ENABLE_WAYLAND=0 firefox --kiosk https://www.youtube.com/tv
```

- **Prefs.** Lock them with AutoConfig: `/etc/firefox/defaults/pref/autoconfig.js` plus `/etc/firefox/firefox.cfg` containing `lockPref("general.useragent.override", "<PS4 string>")` and `lockPref("media.av1.enabled", false)`.[82][91][101] The wiki notes that the `/etc/firefox` location is not officially documented; a `user.js` in the profile folder (`~/.config/mozilla/firefox/` for new installs) is the fallback.[82]
- **VA-API.** On by default on AMD; confirm with `MOZ_LOG="FFmpegVideo:5"`.[82]
- **Add-ons.** uBlock Origin, as in the Bazzite write-up.[64] SponsorBlock's own support for `/tv` has been an open issue since 2019, so pair iSponsorBlockTV instead.[87][68]

## (c) Risks to verify on the device

1. **Attestation.** Sign in and watch several videos past two minutes. Failures are per account and come and go; one user's cleared up with no change at all.[33][36] A consistent client identity was tested and was "not a durable fix".[35] Measured on the box: the signed-out Chromium fallback hit the bot wall, while guest playback works in Red.
2. **Hardware decode in Electron.** Proven on this box for Chromium 158 only (VP9, XWayland); Electron 42 is untested. VacuumTube's hardware-decoding issue has been open since March 2025. Its latest AMD report got GPU decoding on Wayland only with the "Wayland HDR" setting on, and saw none in the Flatpak.[12] Steam Deck users report stutter, freezes and flashing; some cured it by turning hardware decoding off, in VacuumTube and in Firefox.[17][14] In VacuumTube that setting calls `app.disableHardwareAcceleration()`, so it turns off all GPU acceleration, not only video decode.[4]
3. **Electron on 3.24.** A third-party repo, frozen at 42.11.18, running an app that upstream builds against Electron 45.[90][3] Alpine 3.25 came out on 2026-12-03, and 3.24's community repo is no longer supported.[29]
4. **HDR.** In gamescope sessions VacuumTube shows no HDR quality options; both issues are open.[10][11] Its "Wayland HDR" setting only toggles Chromium's Wayland colour-management feature and needs "a compatible Wayland compositor".[1][4] The one HDR setup I found is a LibreELEC mod that runs VacuumTube under Hyprland.[56] The working tree already turns gamescope's HDR output off while a browser-based app runs, so plan for SDR.
5. **Refresh-rate matching.** An open VacuumTube request; that same mod patches it in.[16][56] Hooking `gamescopectl debug_set_fps_limit` as the mpv script does would be new work. `AGENTS.md` lists the resulting 3:2 pulldown as still open for browser clients.
6. **Remote OK button.** Remotes whose OK arrives as a left mouse click can move around VacuumTube but not select.[9] AGENTS.md lists this remote's OK as usage `0x090001`, which is on the HID button page, so check that apps receive Enter.
7. **Resolution.** Confirm that 2160p is offered. Measured on the box: Red gets up to 2160p VP9 because it tells Leanback the screen size through an `h5vcc` shim. VacuumTube does the same from `window.screen`, unless "Unlock Resolution" is on.[94] A plain browser has no such shim, and the player may also assume "no hfr (capping videos at 720p30)" because Chromium accepts every `isTypeSupported` query; VacuumTube patches that too.[8]
8. **Identity in a plain browser.** VacuumTube overrides the client-hint metadata along with the user-agent string.[5] With `--user-agent` alone, check what `navigator.userAgentData` reports (unverified).
9. **Sign-in.** Use the TV-code flow; VacuumTube disables "Sign in with your remote" as broken.[93][38] Signed-out use can end in a "sign in to prove you're not a bot" wall.[37]
10. **DRM.** VacuumTube's own error text says movies are not supported because of encryption.[39]
11. **Rendering.** `foyer-app` already records that Chromium's Vulkan path corrupts the UI under gamescope on this box; if Electron shows the same, look at `chrome://gpu` first.

## (d) Deferred: YouTube's page next to Node code, as root

Noted on 2026-12-18 and left for later work by the user's decision. The VacuumTube tile stays on trial as it is.

- **What.** VacuumTube 2.1.1 opens YouTube's TV site with `nodeIntegration: false`, `contextIsolation: false`, `sandbox: false` and `nodeIntegrationInSubFrames: true` (`src/index.js` lines 356-360 in the release's `app.asar`, read 2026-12-18). Its preload code loads Node's `fs` and `os`, and its casting (DIAL) part also `http` and `dgram` (`src/preload/`). With context isolation off, YouTube's scripts run in the same JavaScript world as that code, in every frame (the preload runs in sub-frames too). With the sandbox off, the renderer process is not confined either. `foyer-app` starts it as root.
- **Why it matters.** Electron's checklist asks for context isolation and process sandboxing in every renderer, and says that `nodeIntegration: false` does not keep Node primitives from the page unless `contextIsolation` is used as well.[116] Here only the preload's own care stands between a script in YouTube's page and Node access, in a process that runs as root.
- **What limits it today.** Casting discovery is off since `foyer-vacuumtube` r1 (on the box since 2026-12-18): the DIAL/SSDP listeners do not start, so nothing on the LAN talks to that code.
- **Fix options.**
  1. Run VacuumTube as its own unprivileged user: a `foyer-app` change (a user with access to the GPU, audio and the X display; the config moves to that user's home). Leaves upstream's code alone.
  2. Patch the app to `contextIsolation: true` and `sandbox: true`, with a `contextBridge` API for what the page side needs: a large change, as its modules patch YouTube's page objects directly.
  3. Raise it upstream.

## Not verified

- Anything on the device: I ran no playback, VA-API, HDR, remote or sign-in test. The device facts quoted are from the working tree's `AGENTS.md`.
- VacuumTube 2.1.1 at runtime on Electron 42, and Flatpak or Firefox as root inside the gamescope session.
- `--load-extension` on Chromium 158, and TizenTube's bundle inside a Chromium extension (seen only in Electron).
- Whether the Tizen 2.3 string is capped like the Tizen 5 and 6 strings others measured, and whether the PS4 string gives 2160p in Linux Chromium.
- iSponsorBlockTV against a desktop Leanback session.
- The Linux Cobalt build: its decoder path, a musl build, and what an uncertified build is served.
- Widevine on musl, and running upstream's glibc Electron under `gcompat` (1.1.0 is in 3.24 main).[115]

## Sources

[1] https://github.com/shy1132/VacuumTube
[2] https://github.com/shy1132/VacuumTube/releases/tag/v2.1.1
[3] https://github.com/shy1132/VacuumTube/blob/v2.1.1/package.json
[4] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/index.js
[5] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/ua.js
[6] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/config.js
[7] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/preload/modules/h264ify.js
[8] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/preload/modules/media-capabilities.js
[9] https://github.com/shy1132/VacuumTube/issues/326
[10] https://github.com/shy1132/VacuumTube/issues/243
[11] https://github.com/shy1132/VacuumTube/issues/206
[12] https://github.com/shy1132/VacuumTube/issues/2
[14] https://github.com/shy1132/VacuumTube/issues/303
[16] https://github.com/shy1132/VacuumTube/issues/138
[17] https://github.com/shy1132/VacuumTube/issues/134
[18] https://pkgs.alpinelinux.org/packages?name=electron*&branch=v3.24&repo=&arch=x86_64
[20] https://pkgs.alpinelinux.org/package/edge/testing/x86_64/vacuumtube
[21] https://pkgs.alpinelinux.org/package/edge/testing/x86_64/freetube
[22] https://github.com/alpinelinux/aports/blob/master/testing/vacuumtube/APKBUILD
[23] https://github.com/alpinelinux/aports/blob/master/testing/vacuumtube/startvacuumtube
[24] https://github.com/alpinelinux/aports/blob/master/testing/electron/APKBUILD
[25] https://github.com/alpinelinux/aports/blob/master/testing/electron/electron-launcher.sh
[26] https://github.com/alpinelinux/aports/blob/master/testing/electron/README.md
[29] https://alpinelinux.org/releases
[31] https://pkgs.alpinelinux.org/packages?name=flatpak&branch=v3.24&repo=&arch=x86_64
[32] https://pkgs.alpinelinux.org/packages?name=chromium&branch=v3.24&repo=&arch=x86_64
[33] https://github.com/shy1132/VacuumTube/issues/189
[34] https://github.com/shy1132/VacuumTube/issues/198
[35] https://github.com/shy1132/VacuumTube/pull/258
[36] https://github.com/shy1132/VacuumTube/issues/317
[37] https://github.com/shy1132/VacuumTube/issues/233
[38] https://github.com/shy1132/VacuumTube/issues/143
[39] https://github.com/shy1132/VacuumTube/issues/83
[40] https://github.com/shy1132/VacuumTube/releases
[41] https://github.com/marcosrg9/YouTubeTV
[44] https://github.com/keshavbhatt/red
[45] https://github.com/keshavbhatt/red/releases
[46] https://github.com/marcosrg9/YouTubeTV/blob/main/renderers/main/main.renderer.ts
[47] https://github.com/marcosrg9/YouTubeTV/blob/main/package.json
[48] https://github.com/flathub/rocks.shy.VacuumTube/blob/master/rocks.shy.VacuumTube.yml
[50] https://github.com/abdullah-shabib/TizenTube-Windows
[51] https://github.com/abdullah-shabib/TizenTube-Windows/blob/main/src/main/config.js
[52] https://github.com/reisxd/TizenTube
[53] https://github.com/reisxd/TizenTube/blob/main/package.json
[54] https://github.com/reisxd/TizenTube/blob/main/mods/features/autoFrameRate.js
[55] https://github.com/reisxd/TizenTubeCobalt
[56] https://github.com/atrugiel69/vacuumtubemod
[57] https://github.com/youtube/cobalt/blob/main/cobalt/site/docs/development/setup-linux.md
[58] https://github.com/youtube/cobalt/blob/main/cobalt/site/docs/development/index.md
[59] https://github.com/youtube/cobalt/releases
[60] https://github.com/youtube/cobalt/blob/main/cobalt/doc/device_authentication.md
[61] https://wiki.archlinux.org/title/Chromium
[62] https://github.com/alpinelinux/aports/blob/3.24-stable/community/chromium/chromium-launcher.sh
[63] https://github.com/alpinelinux/aports/blob/3.24-stable/community/chromium/APKBUILD
[64] https://gist.github.com/eliottness/99cbddb5c5bcb31a57adb86435035164
[65] https://github.com/keshavbhatt/red/blob/v10.4.2/src/web/user_agent.cpp
[66] https://github.com/keshavbhatt/red/blob/v10.4.2/CHANGELOG.md
[67] https://github.com/keshavbhatt/red/blob/v10.4.2/GUIDE.md
[68] https://github.com/dmunozv04/iSponsorBlockTV
[69] https://github.com/FreeTubeApp/FreeTube
[70] https://github.com/FreeTubeApp/FreeTube/issues/4277
[71] https://github.com/FreeTubeApp/FreeTube/issues/7350
[72] https://flathub.org/apps/rocks.shy.VacuumTube
[74] https://flathub.org/apps/io.freetubeapp.FreeTube
[75] https://plasma-bigscreen.org
[76] https://github.com/KDE/aura-browser
[77] https://github.com/KDE/plasmatube
[78] https://pkgs.alpinelinux.org/packages?name=firefox&branch=v3.24&repo=&arch=x86_64
[79] https://pkgs.alpinelinux.org/packages?name=plasmatube&branch=v3.24&repo=&arch=x86_64
[80] https://pkgs.alpinelinux.org/packages?name=waydroid&branch=v3.24&repo=&arch=x86_64
[81] https://pkgs.alpinelinux.org/packages?name=aura-browser&branch=v3.25&repo=&arch=x86_64
[82] https://wiki.archlinux.org/title/Firefox
[83] https://github.com/electron/electron/blob/main/docs/breaking-changes.md
[84] https://github.com/electron/electron/blob/main/docs/tutorial/sandbox.md
[85] https://github.com/GarrettBlackmon/youtube-cast-receiver
[86] https://github.com/patrickkfkan/yt-cast-receiver
[87] https://github.com/ajayyy/SponsorBlock/issues/213
[88] https://groups.google.com/a/chromium.org/g/chromium-extensions/c/aEHdhDZ-V0E/m/UWP4-k32AgAJ
[89] https://www.youtube.com/tv
[90] https://ayakael.net/api/packages/forge/alpine/v3.24/backports/x86_64/APKINDEX.tar.gz
[91] https://github.com/mozilla-firefox/firefox/blob/main/dom/base/Navigator.cpp
[92] https://github.com/shy1132/VacuumTube/issues/312
[93] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/preload/modules/disable-direct-sign-in.js
[94] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/preload/modules/h5vcc/index.js
[95] https://github.com/yuliskov/SmartTube
[96] https://github.com/flaviotordini/minitube
[97] https://pkgs.alpinelinux.org/packages?name=pipe-viewer*&branch=v3.24&repo=&arch=x86_64
[98] https://github.com/alpinelinux/aports/commits/master/testing/electron
[99] https://github.com/alpinelinux/aports/commits/master/testing/vacuumtube
[101] https://github.com/mozilla-firefox/firefox/blob/main/testing/profiles/unittest-features/user.js
[102] https://pkgs.alpinelinux.org/packages?name=plasma-bigscreen&branch=v3.25&repo=&arch=x86_64
[103] https://github.com/reisxd/TizenTubeCobalt/releases
[104] https://github.com/shy1132/VacuumTube/blob/v2.1.1/src/preload/modules/adblock.js
[105] https://github.com/KDE/plasma-bigscreen
[106] https://github.com/fletcherholt/decktube
[107] https://github.com/abdullah-shabib/TizenTube-Windows/blob/main/src/main/main.js
[108] https://dl-cdn.alpinelinux.org/alpine/v3.24/community/x86_64/APKINDEX.tar.gz
[109] https://github.com/keshavbhatt/red/blob/v10.4.2/LICENSING.md
[110] https://github.com/keshavbhatt/red/blob/v10.4.2/DOCS/FEATURES.md
[111] https://dl-cdn.alpinelinux.org/alpine/v3.25/community/x86_64/APKINDEX.tar.gz
[112] https://ayakael.net/api/packages/forge/alpine/v3.25/backports/x86_64/APKINDEX.tar.gz
[113] https://dl-cdn.alpinelinux.org/alpine/edge/testing/x86_64/APKINDEX.tar.gz
[114] https://github.com/pelasgus/youtube-tv
[115] https://pkgs.alpinelinux.org/packages?name=gcompat&branch=v3.24&repo=&arch=x86_64
[116] https://www.electronjs.org/docs/latest/tutorial/security
