# PLAN — Fix washed-out SDR UI in HDR mode (Foyer → true scRGB output)

## Status: BLOCKED on hardware — waiting for an active DP→HDMI 2.0 HDR adapter

**2026-11-28 (session 2):** the X11 + Vulkan + scRGB path **works on the
software side** (gamescope log confirms it, see "X11 test result" below) but the
TV still showed **pastel/desaturated** colors — and so did a row
pre-compensated for a BT.2020→BT.709 mismatch. The Steam Deck in HDR looks
right on the same TV port, so the TV is fine; the prime suspect is the current
**DP→HDMI adapter** (unknown type, probably passive DP++/cheap converter that
mangles the HDR/colorimetry signalling). The user has an **active 4K60 HDR
adapter on the way**. Do not implement in Foyer until the new adapter is tested.

The box is **back to stock** (session.sh == `.bak` == repo `session/session.sh`;
Foyer running). The X11 test binary is kept at `/root/hdrtest` (`/tmp` is wiped
on reboot).

Meanwhile the box runs on the TV's 2nd HDMI 1.4 port (4K30, no HDR in the
EDID); the HDMI 2.1 port is the HDR target.

### Next session (when the new adapter arrives)
1. Plug the active adapter into DP-4 → TV new HDMI port. Check the plain Foyer
   UI in HDR mode first: if it already looks right, the whole problem was the
   adapter and gamescope's own SDR→HDR path is enough (no Foyer change needed;
   then tune with Settings → Display → HDR sliders (SDR brightness /
   vibrancy, live). Set HDR back to Automatic first: the box is on `HDR=no`
   until the adapter arrives.
2. If the SDR UI is still pastel, run the X11 hdrtest (procedure below) and
   compare rows. Middle row right → implement the scRGB path in Foyer
   (step 2 of "Next steps"). Bottom row right → something in the chain treats
   BT.2020 as BT.709 (check the AVI infoframe / adapter).
3. Optional baseline: `hdrtest srgb` (plain sRGB swapchain, no linear output).

### Running hdrtest
```sh
ssh root@192.168.1.184 'cp /root/hdrtest /tmp/hdrtest; cp /usr/lib/foyer/session.sh /usr/lib/foyer/session.sh.bak
  sed -i "s|^    LAUNCHER=foyer|    LAUNCHER=/tmp/hdrtest|; s|-- \$LAUNCHER \$ARGS$|-- \$LAUNCHER \$ARGS 2>>/tmp/gamescope.log|" /usr/lib/foyer/session.sh
  rm -f /run/foyer/gamescope-fails; pkill -9 -x gamescope-wl'
# restore: cp /usr/lib/foyer/session.sh.bak /usr/lib/foyer/session.sh; rm -f /run/foyer/gamescope-fails; pkill -9 -x gamescope-wl
```
(The running binary is busy: `scp` to `/tmp/hdrtest.new` then `mv -f`.)
Build: `scripts/alpine-env.sh -- sh -c 'cd /work/out/hdrtest && cc -O2 -Wall -o hdrtest hdrtest.c $(pkg-config --cflags --libs sdl3) -lm'`

### X11 test result (2026-11-28) — software path confirmed
`/tmp/gamescope.log` with the X11 hdrtest as the session app:
- `server hdr output enabled: true`, `hdr formats exposed to client: true`
- swapchain `VK_FORMAT_R16G16B16A16_SFLOAT` + `VK_COLOR_SPACE_EXTENDED_SRGB_LINEAR_EXT`
  (no silent fallback), surface bypasses XWayland (`Made gamescope surface`).
- Still one `create_swapchain: Surface already had a gamescope_swapchain!`
  warning — from the swapchain *re*-creation (oldSwapchain != 0) after the
  fullscreen resize; harmless (the second feedback replaces the first).
- DRM state while running: connector `Colorspace=BT2020_RGB`,
  `HDR_OUTPUT_METADATA` = ST.2084 static type 1 with the TV's EDID primaries,
  primary plane XRGB2101010, `max bpc 16`, `subconnector=HDMI` (the DP→HDMI
  conversion is visible to the driver).
- The amdgpu planes expose **no `AMD_PLANE_*` color properties** on this kernel
  (only COLOR_ENCODING/COLOR_RANGE) and the DTN log shows DPP gamma/gamut
  `Bypass` → gamescope does the color conversion in its **Vulkan composite**,
  not in KMS. So the "single-plane optimization skips output_tf" theory is moot.
- TV: middle row (scRGB) **pastel**, bottom row (pre-multiplied 2020→709)
  **also wrong** → not a simple colorimetry flag mismatch on the PC side.

## Background

With `gamescope --hdr-enabled`, the Foyer UI (SDR/BT.709) looks washed out on
the TOSHIBA TV; SDR mode is correct. Chosen direction (AGENTS.md): make Foyer
output true HDR so gamescope treats it as HDR content (BT.2020/PQ out).

## Box state (as of 2026-11-28)

- `ssh root@192.168.1.184`. TV is on DP-4 (use the TV's **new** HDMI port).
- `/usr/lib/foyer/session.sh` is **patched** (diff vs `.bak`):
  - launcher block replaced with `cd /tmp; LAUNCHER=/tmp/hdrtest`
  - gamescope line: `gamescope $GS_ARGS -- env WAYLAND_DISPLAY=gamescope-0 $LAUNCHER $ARGS 2>>/tmp/gamescope.log`
- `/usr/lib/foyer/session.sh.bak` = original session.sh.
- `/tmp/hdrtest` = test binary (built in the bwrap sandbox, `out/hdrtest/` in repo).
- `/tmp/gamescope.log` = gamescope stderr (the `2>>` redirect).
- `/tmp/drm_planes.py` = scratch DRM plane-probe script (failed: DRM master held by gamescope).
- **Restore:** `cp /usr/lib/foyer/session.sh.bak /usr/lib/foyer/session.sh && rm -f /run/foyer/gamescope-fails && pkill -9 -x gamescope`
  (OpenRC respawns the session → Foyer UI returns).
  - **Use `pkill -9 -x gamescope`** (exact name). `pkill -f gamescope*` matches
    your own ssh shell's command line and kills it.
- gamescope 3.16.23, SDL3 3.4.10, mesa 26.1.6 (radeonsi), kernel 6.18.65.

## Verified facts (with sources)

### How Foyer runs today
- Foyer is an **X11/XWayland + OpenGL** client: `Video: opengl renderer` in
  `/var/lib/foyer/state/foyer/foyer.log`.
- SDL3 3.4.10's Wayland backend refuses to be the *preferred* driver without
  the **fifo-v1** protocol; gamescope 3.16.23 does not implement fifo-v1 →
  SDL falls back to XWayland ("for GPU performance reasons").
  (`src/video/wayland/SDL_waylandvideo.c`, `Wayland_IsPreferred`.)
- `SDL_HINT_VIDEO_DRIVER=wayland` forces Wayland (fallback path, no fifo check).

### gamescope HDR pipeline (3.16.23, `src/`, `layer/`, `protocol/`)
- Output swapchain: always **BT.2020/PQ 10-bit** when `--hdr-enabled`
  (`vulkan_make_swapchain` prefers `VK_COLOR_SPACE_HDR10_ST2084_EXT`).
- Client colorspace = `swapchain_feedback` (gamescope-swapchain protocol) →
  `commit_t::colorspace()` → `GAMESCOPE_APP_TEXTURE_COLORSPACE_{SRGB,SCRGB,HDR10_PQ}`.
- SDL3 does **not** implement the gamescope_swapchain protocol — but
  **gamescope's WSI layer (`VkLayer_FROG_gamescope_wsi`) does it for the
  client**: it intercepts `vkCreateSwapchainKHR` and sends
  `swapchain_feedback` with the *actual* format/colorspace
  (`layer/VkLayer_FROG_gamescope_wsi.cpp:1253`). No protocol code needed in Foyer.
- **HDR formats are exposed to a client only if `shouldExposeHDR()`**:
  - **X11/XWayland client:** `hdrOutput` is read from the
    `GAMESCOPE_HDR_OUTPUT_FEEDBACK` X11 property (set on the XWayland root by
    gamescope when `g_bOutputHDREnabled`, `steamcompmgr.cpp:8583`).
    → HDR formats **are** exposed, incl.
    `R16G16B16A16_SFLOAT + VK_COLOR_SPACE_EXTENDED_SRGB_LINEAR_EXT`
    (`s_ExtraHDRSurfaceFormat2s`).
  - **Native Wayland client:** `hdrOutput = false, // XXXX FIXME FIXME FIXME`
    hardcoded (`VkLayer_FROG_gamescope_wsi.cpp:758`).
    → HDR formats **never** exposed.
- scRGB client → layer gets `s_scRGB709To2020Matrix` CTM + PQ output encoding.
- SDR client in HDR session → G22→PQ LUT path (`create_color_mgmt_luts`,
  "G22 -> PQ. SDR content going on an HDR output").
- DRM commit: `bWantsHDR10 = g_bOutputHDREnabled && frameInfo->outputEncodingEOTF == EOTF_PQ`
  → `DRM_MODE_COLORIMETRY_BT2020_RGB` + (client or default) HDR metadata blob.
  The all-zeros `sdr_static_metadata` is only used when `bWantsHDR10` is false.
  dmesg "HDR SB" lines on the box show a **valid non-zero** HDR10 infoframe
  (primaries from the TV's EDID colorimetry) — the old "all-zeros blob" theory
  in the hardwarefacts doc is wrong.
- `cv_drm_single_plane_optimizations` (default **true**): single-layer frames
  skip `output_tf` (AMD_PLANE_BLEND_TF) — possibly relevant to the washed-out
  look, unverified.
- DRM color mgmt needs `AMD_PLANE_CTM`/`AMD_PLANE_BLEND_TF` plane properties
  (amdgpu has them; box check failed because gamescope holds DRM master).

### SDL3 3.4.10 (the box's version)
- `SDL_PROP_RENDERER_CREATE_OUTPUT_COLORSPACE_NUMBER = SDL_COLORSPACE_SRGB_LINEAR`
  (0x12000500): Vulkan backend creates `R16G16B16A16_SFLOAT` +
  `VK_COLOR_SPACE_EXTENDED_SRGB_LINEAR_EXT` swapchain. Values written are
  linear; 1.0 = SDR white (100 nits); `SDL_PROP_RENDERER_SDR_WHITE_POINT_FLOAT`
  is multiplied into the color scale automatically.
- Textures: RGBA32 textures become `VK_FORMAT_R8G8B8A8_SRGB` → **hardware
  sRGB→linear decode**. Foyer's textures need no changes.
- Solid colors/modulate: the app must pass **linear** values (Foyer's
  `SDL_Color` is sRGB 8-bit → needs an sRGB→linear LUT in `Canvas`).
- **Silent fallback:** if the surface doesn't offer the requested format, the
  Vulkan backend falls back to the surface's first format with **no error**.
- Software renderer rejects non-SRGB output colorspace → screenshot mode
  (software renderer) stays sRGB, unaffected.
- Wayland window HDR state (color-management-v1): gamescope 3.16.23 does not
  serve it to clients (only its nested-output WaylandBackend uses it) →
  `SDL_PROP_WINDOW_HDR_ENABLED_BOOLEAN` stays false under gamescope. Use an
  env var from session.sh instead.

### hdrtest results (`out/hdrtest/` in repo)
- `hdrtest.c`: SDL3 app, Vulkan renderer, SRGB_LINEAR output, test pattern
  (gray ramp + 10 color patches). Current version: native Wayland via an
  external `wl_display` (needed so it can catch the
  `gamescope_swapchain_factory_v2` global before SDL consumes the registry) +
  **manual** gamescope_swapchain protocol client (`gs-swapchain-protocol.c`,
  generated by wayland-scanner from `gamescope-swapchain.xml`).
- Run as the session's main app: `renderer=vulkan output_colorspace=0x12000500`
  ✓, but WSI log: `server hdr output enabled: false`, `hdr formats exposed to
  client: false` → SDL **silently fell back to B8G8R8A8_SRGB** while my manual
  feedback claimed linear → mismatch (not shippable). Plus
  `create_swapchain: Surface already had a gamescope_swapchain!` (double
  registration: WSI layer + my manual code).
- **Native Wayland is a dead end on gamescope 3.16.23** (hardcoded FIXME).

## The path that works: X11 client + Vulkan renderer + SRGB_LINEAR

Foyer stays on X11/XWayland (as today). The WSI layer's X11 path
(`CreateGamescopeSurface`) reads `GAMESCOPE_HDR_OUTPUT_FEEDBACK`, exposes the
HDR formats, and sends `swapchain_feedback` itself. So:

1. Foyer forces the **Vulkan** renderer (`SDL_CreateRenderer(window, "vulkan")`).
2. In HDR sessions (env `FOYER_HDR=1` from session.sh), create the renderer
   with `SDL_COLORSPACE_SRGB_LINEAR` output.
3. `Canvas` linearizes its 8-bit colors (sRGB→linear LUT) in HDR mode:
   `SDL_SetRenderDrawColorFloat` (clear/fill), `SDL_SetTextureColorModFloat`
   (nine-slice/texture), linearized `SDL_FColor` (gradient). Textures: no
   change (hardware sRGB decode).
4. No gamescope_swapchain protocol code in Foyer (WSI layer handles it).

## Next steps

1. **Test the X11 path** (the critical unknown):
   - Simplify `hdrtest.c`: `SDL_HINT_VIDEO_DRIVER=x11` (DISPLAY=:0 under
     gamescope), Vulkan renderer + SRGB_LINEAR, **remove** the manual
     gamescope_swapchain code (WSI layer does it).
   - Run as session main app (session.sh is already patched; set
     `LAUNCHER=/tmp/hdrtest` without the WAYLAND_DISPLAY env line).
   - Check `/tmp/gamescope.log`: expect `server hdr output enabled: true`,
     `hdr formats exposed to client: true`, swapchain
     `R16G16B16A16_SFLOAT ... EXTENDED_SRGB_LINEAR`.
   - **User checks the TV:** colors should look like normal SDR (saturated,
     not washed out). This is the go/no-go.
   - If the X11 window can't bypass XWayland (`canBypassXWayland` fails), the
     WSI falls back to the XCB surface (sRGB8888) — check the log.
2. **Implement in Foyer** (if the test passes):
   - `App::init_video()`: `FOYER_HDR=1` env (or `--hdr` flag) + not screenshot
     mode → vulkan renderer + SRGB_LINEAR; log the actual output colorspace
     (`SDL_PROP_RENDERER_OUTPUT_COLORSPACE_NUMBER`).
   - `Canvas`: `linear_` flag + 256-entry sRGB→linear LUT; linearize in
     clear/fill/nine/texture/gradient.
   - `session.sh`: export `FOYER_HDR=1` when it passes `--hdr-enabled`
     (remove the `2>>/tmp/gamescope.log` redirect when done).
   - Screenshot mode: software renderer, sRGB — no change. Check
     `Engine::screenshot` readback for the live-renderer case.
   - Bump foyer pkgrel (7→8), `scripts/build-apks.sh foyer`, deploy, TV check.
3. **Verify on the TV:** UI saturated/correct in HDR mode; SDR mode unchanged;
   quick-panel overlay over an app (overlay stays X11/SDR — same as today);
   real HDR video (mpv) still fine.

## Open questions

- Why the SDR-on-HDR UI is washed out today is **not fully pinned down** —
  the G22→PQ LUT path should handle it. Candidates: single-plane optimization
  skipping `output_tf`, LUT/CTM not applied on this amdgpu kernel, or TV
  metadata handling. The scRGB fix sidesteps it entirely.
- ITM (`--hdr-itm-enabled`): **resolved — it is a no-op** in gamescope 3.16.23
  (and master): `itm_enable` is never passed to `pipeline()`, so the shader's
  `c_itm_enable` spec constant is always false. Explains "tried, no fix".
- Blending in linear space: semi-transparent overlays composite slightly
  differently (more correct). Visual check.
- If gamescope 3.16.23's X11 path turns out broken too: fallback options are
  (a) patch the WSI layer's Wayland FIXME (`hdrOutput = false`) and build
  gamescope from source, or (b) the old alternative — patch gamescope to not
  send HDR metadata for SDR content (TV stays SDR for the UI).

## Files

| File | What |
|---|---|
| `out/hdrtest/hdrtest.c` | test program, **X11 variant** (gray ramp / scRGB patches / 2020→709 pre-compensated patches; `hdrtest srgb` = baseline) |
| `out/hdrtest/gs-swapchain-protocol.{h,c}` | generated gamescope_swapchain client (only for the abandoned native-Wayland variant; unused) |
| `out/hdrtest/gamescope-swapchain.xml` | protocol from gamescope 3.16.23 |
| `foyer/src/core/app.cpp` | `init_video()` (renderer creation), `mark_gamescope_overlay` |
| `foyer/src/ui/engine/canvas.{hpp,cpp}` | all 2D drawing; add linear mode |
| `session/session.sh` | session; HDR decision; will export `FOYER_HDR` |
