# HP EliteDesk 705 G5 (AMD) mini-PC — Ryzen 5 PRO 3400G (Renoir, Zen 2 +
# Radeon Vega 7 iGPU, RDNA). 4 cores / 8 threads. DP 1.4 + HDMI 2.0: first
# box with a real HDR10 link (4K60 4:4:4 + HDR metadata), unlike the geobook
# (UHD 605, HDMI 1.4, no HDR).
PROFILE_TITLE="elitedesk 705 g5 (Ryzen 5 3400G, Renoir)"
BASE=alpine
ARCH=x86_64
HOSTNAME=renoir
KERNEL=kernel-lts
FIRMWARE="firmware-rtl"
GPU=gpu-amd
NET="net-ethernet"
WIFI=no
BT=no
BOOT=uefi
DISK=sda                     # 2.5" SATA (M.2 slot also present)
IMG_SIZE=8G                  # image grows to the disk on first boot
# Renoir + 8/16 GB: render at the panel's native resolution (4K).
RENDER_MAX=native
ASSET_BUDGET_MB=256
# VAAPI: default radeonsi driver is correct on AMD; no pin needed.
SWAP_MB=2048
APPS="jellyfin youtube amazon twitch iptv"
EXTRA_PKGS="apps-browser apps-media"
