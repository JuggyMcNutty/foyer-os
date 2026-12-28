# HP EliteDesk 705 G5 (AMD) — Hardware Facts

> Source of truth for the box at `192.168.1.184` (ssh: `root@192.168.1.184`).
> Verified 2026-11-28 (fresh foyer-os image, first boot from internal NVMe);
> display link re-measured 2026-12-02.
>
> Replaces the GEOMARK Geobook 240 as the primary box (the geobook moves to
> spare; its facts file, `hardwarefacts.md`, was removed from the tree on
> 2026-12-27 and is in git history).

## TL;DR

**HP EliteDesk 705 G5 Desktop Mini** — AMD Ryzen 5 PRO 3400GE (Renoir, Zen 2 +
Radeon Vega 7 iGPU, RDNA), 16 GB RAM, 256 GB NVMe, 4× DisplayPort 1.4.
**First foyer-os box with an HDR-capable output** (DP 1.4; the geobook's HDMI
1.4 could not do HDR at all). **HDR to the TV does not work yet:** the DP→HDMI
adapter is DP 1.2, so the link is 8-bit without BT.2020 signalling (see
"Known issue").

- **CPU:** Ryzen 5 PRO 3400GE — 4 cores / 8 threads, Zen 2, AVX2
- **GPU:** Radeon Vega 7 (Renoir, `1002:15d8`) — RDNA, amdgpu `radeonsi`
- **RAM:** 16 GB DDR4 (13.6 GiB visible)
- **Storage:** 256 GB NVMe (Micron `1c5c:1327`, 238.5 GB) — `nvme0n1`
- **Display:** 4× DP 1.4 (DP-1…DP-4); 4K60 8-bit to the TOSHIBA TV over DP-4 → HDMI (PS176 adapter, DP 1.2); HDR10 infoframes are sent but the link cannot carry 10-bit BT.2020
- **Audio:** HDA with HDMI/DP codec (Raven/Raven2/Fenghuang) + analog codec
- **Network:** Realtek RTL8168/8169 GbE (`r8169`) — `eth0`
- **Boot:** UEFI, systemd-boot, Alpine `linux-lts` 6.18.65
- **Hostname:** `renoir`

## Identity / DMI

| Field | Value |
|---|---|
| Product | HP EliteDesk 705 G5 Desktop Mini |
| Board | `8619` |
| Serial | `MXL01628J1` |

## CPU & RAM

- AMD Ryzen 5 PRO 3400GE w/ Radeon Vega Graphics — Renoir, 7 nm, 4C/8T, AVX2
- 16 GB DDR4 (~13.6 GiB visible), 2 GB swapfile
- Idle temp ~30 °C (thermal_zone0)

## Graphics

- Radeon Vega 7 (Renoir), PCI `0000:0a:00.0` (`1002:15d8`), amdgpu/radeonsi
- 4× DisplayPort connectors (DP-1…DP-4); no HDMI port on the rear I/O tested
- **HDR state (2026-12-02):** in an HDR session the kernel transmits HDR10
  static metadata infoframes (`dmesg: HDR SB:01 1a 02 00 ...`) and sets
  `Colorspace=BT2020_RGB`, and the primary plane is 10-bit (XR30) — but the
  **wire is 8 bpc** (`amdgpu_current_bpc`: 8) because of the adapter, see
  "DP→HDMI adapter" below. The 2026-11-28 note "10-bit link at 594 MHz" was
  wrong (plane format, not link depth). The AOC 28E850.HDR dummy plug result
  (infoframes on the wire) says nothing about link depth either.
- VAAPI: `radeonsi` (mesa-va-gallium) — the AMD default; no pin needed
- session.sh enables `--hdr-enabled` automatically when the connected display's
  EDID advertises HDR (`HDR=auto` in session.conf; `yes`/`no` to override), plus
  live SDR brightness / vibrancy sliders (`HDR_SDR_NITS` / `HDR_SDR_GAMUT`);
  ITM is a no-op in gamescope 3.16.23 (see AGENTS.md)

## Display test results

| Link | Result |
|---|---|
| DP-4 → PS176 adapter → HDMI (new TV port), TOSHIBA 52" | 4K60 (594 MHz) RGB **8 bpc**; EDID has HDR10 + HLG + Dolby Vision + HDR10+; HDR picture **pastel + banded** ✗ |
| DP-4 → HDMI (old TV port), TOSHIBA 52" | 4K30 only, **no HDR metadata** in EDID — use the new port |
| DP-4, AOC28E850.HDR dummy plug | 4K60 4:4:4, HDR10 (ST.2084) infoframes sent ✓ (link depth not checked) |

## DP→HDMI adapter (measured 2026-12-02)

- **Parade PS176** — DPCD branch OUI `00-1C-F8`, device ID `176GB0`; DP 1.2 →
  HDMI 2.0 protocol converter. Sold as "active 4K60 HDR".
- DPCD rev `0x12`, 4 lanes × HBR2 (`link_settings`: `4 0x14`), 17.28 Gbit/s;
  no extended receiver capability field, no DSC, no LTTPR.
- HDMI side (DPCD `0x80`: `0b f0 02 11`): max TMDS 600 MHz, max 12 bpc.
- 4K60 RGB 10-bit does not fit (742.5 MHz TMDS > 600; also 17.82 Gbit/s >
  HBR2): amdgpu logs
  `Pruned mode 3840 x 2160 (clk 594000) RGB 10-bpc -- Exceed dongle capability`
  and runs 8 bpc. The 600 MHz limit is also the TV port's, so it stays with
  any adapter: 10-bit 4K60 needs YCbCr 4:2:0/4:2:2.
- No VSC SDP colorimetry (DP 1.4), so BT.2020 cannot be signalled through it.
- What fits: 4K60 RGB 8-bit (SDR, correct), 4K30 RGB 10-bit (untested).
- The first adapter (2026-11-28) was never identified; same symptoms.
- Needed for HDR: a DP 1.4 adapter (VSC SDP colorimetry; HBR3 or DSC), e.g.
  Parade PS196, Synaptics VMM7100, Realtek RTD2173 — plus 4:2:0 output for
  10-bit at 4K60 (`force_yuv420_output`, untested; see `plans/hdr-ui.md`).

## TOSHIBA 52" TV (the "4K monitor")

- EDID: `TSB/48`, made 2022-w20, 115×65 cm (52")
- **Two different HDMI ports:** the **new** port is HDMI 2.0, not 2.1 (kernel:
  "HDMI 2.1 support: no"; EDID read through the adapter) (SCDC, 600 MHz char
  rate, 4K60 @ 594 MHz, HDR10/HLG/DV/HDR10+); the **old** port is HDMI 1.4-class
  (4K30, no HDR metadata). Plug into the new port for HDR.
- Preferred 3840x2160@30, native 3840x2160@60; HDMI 2.0 limit (600 MHz): RGB/4:4:4
  8-bit at 4K60, 4:2:2 or 4:2:0 for 10-bit 4K60 (HDR)
- The user's Steam Deck reports/uses HDR on this TV, confirming real HDR support

## Known issue: HDR washed out + banding (cause: the adapter)

- **Symptom:** with `--hdr-enabled`, the picture is pastel / washed out with
  banding in gradients. SDR mode (no HDR) looks correct.
- **Cause (2026-12-02):** the PS176 adapter above. 8 bpc on the wire →
  banding (measured). No BT.2020 signalling over DP 1.2 → the TV most likely
  treats the BT.2020 pixels as BT.709 → pastel (inferred, HDMI side not
  measured). Not a Foyer or gamescope bug.
- **Fix:** a DP 1.4 → HDMI 2.0b/2.1 adapter for the colours; 10-bit at 4K60
  additionally needs YCbCr 4:2:0. Run `HDR=no` until then. Details
  and the verification commands: `plans/hdr-ui.md`, AGENTS.md.
- **Wrong earlier theories:** "all-zeros metadata blob" (dmesg shows a valid
  HDR10 infoframe); "gamescope SDR-on-HDR gamut issue" (the scRGB test row
  was pastel too).
- **Tried (no fix, as expected now):** `--hdr-itm-enabled`,
  `wayland_hdr10_saturation_scale=1.2`, scRGB hdrtest.

## Audio

- `Raven/Raven2/Fenghuang HDMI/DP Audio` — digital stereo to the DP sink (the TV/monitor)
- `Family 17h/19h HD Audio` — analog codec (front jack)
- PipeWire routes via `foyer-ctl audio output/restore` (DP digital by default)

## Network

- `eth0` = Realtek RTL8168/8169 GbE (`r8169`), PCIe, DHCP on 192.168.1.0/24
- Currently `192.168.1.184`
- The Realtek combo card (`05:00.x`) also exposes untested comms/USB functions;
  Wi-Fi/BT not used (profile `WIFI=no BT=no`)

## Storage

| Device | What | Layout / size |
|---|---|---|
| `/dev/nvme0n1` | Micron 256 GB NVMe (`1c5c:1327`) | p1: 256 MB FAT `/boot` (FOYER-ESP) · p2: 238.2 GB ext4 `/` |

## GPU clock and stability (measured 2026-12-17)

- Mesa identifies the iGPU as "AMD Radeon Vega 11 Graphics (radeonsi raven)"
  (PCI `1002:15d8`); "Renoir" in these docs is the name the box goes by.
  Hardware decode seen working: HEVC (mpv), VP9 (chromium). AV1: not
  checked, not expected on this generation.
- DPM levels (`pp_dpm_sclk`): 200 / 700 / 1300 MHz. On `auto` the clock
  stays at 200-330 MHz while the GPU is 70 % busy with a 4K session, so
  frames are dropped; foyer-os pins `profile_standard` (700 MHz) for the
  session (`GPU_PERF` in session.conf, see `AGENTS.md`).
- Package power (RAPL), launcher idle: 4.5-6.0 W on `auto`, 6.6-8.7 W at
  700 MHz. 4K24 VP9 in software: ~21 W. 4K60 VP9 in software: ~40 W;
  with VA-API (chromium): 16-21 W.
- **A forced `high` → `auto` DPM switch on the idle launcher hard-reset the
  box** (`Previous system reset reason [0x08000800]: an uncorrected error
  caused a data fabric sync flood event`). Do not force that switch.
  `/var/log/messages` also shows four earlier boots with no shutdown
  sequence before them (12-06 ×2, 12-14, 12-15); their cause is not known.

## Constraints to design around

1. **DP-only box** — the TV is reached via a DP→HDMI adapter on DP-4; use the
   TV's **new** HDMI port (HDMI 2.0, HDR) not the old one (HDMI 1.4, no HDR)
2. **HDR is display-gated** — session.sh checks the EDID; an SDR display gets an
   SDR session automatically
3. **No usable HDR with the PS176 adapter** — 8-bit link, no BT.2020
   signalling; see "DP→HDMI adapter" and "Known issue" above
4. **musl/Alpine** — glibc-only binaries (AppImages, Steam) need extra work

## Verification

```sh
ssh root@192.168.1.184 'grep -m1 "model name" /proc/cpuinfo; nproc; free -h'
ssh root@192.168.1.184 'foyer-ctl display modes | head -20'   # hdr= line
ssh root@192.168.1.184 'dmesg | grep "HDR SB" | tail -2'      # HDR10 infoframes
ssh root@192.168.1.184 'D=/sys/kernel/debug/dri/0000:0a:00.0; cat $D/crtc-0/amdgpu_current_bpc $D/crtc-0/amdgpu_current_colorspace $D/DP-4/link_settings'  # link depth (want 10 in HDR), HBR2=0x14 / HBR3=0x1e
ssh root@192.168.1.184 'lsblk; df -h /; cat /sys/class/thermal/thermal_zone*/temp'
```
