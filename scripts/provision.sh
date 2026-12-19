#!/bin/sh
# provision.sh — turn a stock Alpine install into foyer-os, over SSH.
#
#   scripts/provision.sh PROFILE [user@]HOST [--apks DIR | --release TAG]
#
# Installs the profile's packages from the official Alpine mirrors plus the
# foyer-os APKs (local out/apks/<arch>/ by default, or a GitHub release) with
# --allow-untrusted, writes /etc/foyer/session.conf for the profile and wires
# the session. Nothing is compiled on the target. Idempotent; re-run to update.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
. "$HERE/lib-profile.sh"
. "$HERE/alpine.lock"

[ $# -ge 2 ] || { sed -n '2,9p' "$0"; exit 2; }
load_profile "$1"; HOST=$2; shift 2
SRC=local; APKS="$REPO/out/apks/$ARCH"; TAG=""
while [ $# -gt 0 ]; do
    case "$1" in
        --apks) APKS=$2; shift 2 ;;
        --release) SRC=release; TAG=$2; shift 2 ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done

PKGS=$(profile_pkgs)
SESSION_CONF=$(profile_session_conf)
echo "==> provisioning $HOST as '$PROFILE_TITLE' ($PROFILE_NAME, $BASE)"

# Staging on the target: a directory of its own that only root can write to
# (mktemp -d), not a fixed name in /tmp that another user could make first.
# Readable for all (755): apt reads the .debs as its own user, _apt. Removed
# at the end; a run that stops half-way leaves it behind (nothing removes
# other /tmp/foyer-provision.* entries: anyone can make those). The answer
# is taken only in mktemp's own shape: a line that a shell startup file on
# the target printed must not reach the commands it goes into.
stage_dir() {
    STAGE=$(ssh "$HOST" 'd=$(mktemp -d /tmp/foyer-provision.XXXXXX) && chmod 755 "$d" && echo "$d"')
    case "$STAGE" in
    /tmp/foyer-provision.[A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9]) ;;
    *) echo "no staging directory on $HOST: '$STAGE'" >&2; exit 1 ;;
    esac
}

if [ "$BASE" = debian ]; then
    # Stock Debian (trixie) target: apt packages + our .debs, systemd session.
    DEBS="${DEBS:-$REPO/out/debs/$SUITE}"
    if [ $SRC = local ]; then
        ls "$DEBS"/foyer_*.deb >/dev/null 2>&1 || { echo "no .debs in $DEBS (run scripts/build-debs.sh)" >&2; exit 1; }
    fi
    stage_dir
    if [ $SRC = local ]; then
        scp -q "$DEBS"/*.deb "$HOST:$STAGE/"
    fi
    ssh "$HOST" "STAGE=$STAGE SUITE=$SUITE SRC=$SRC TAG=$TAG HOSTNAME_=$HOSTNAME PROFILE_NAME=$PROFILE_NAME" sh -s -- $PKGS <<'REMOTE'
set -eu
export DEBIAN_FRONTEND=noninteractive
cat > /etc/apt/sources.list.d/foyer-os.list <<SRC
deb http://deb.debian.org/debian $SUITE main contrib non-free non-free-firmware
deb http://deb.debian.org/debian $SUITE-backports main contrib non-free non-free-firmware
SRC
apt-get update -qq
apt-get install -y -qq "$@"
if [ "$SRC" = release ]; then
    apt-get install -y -qq curl
    curl -fsSL "https://api.github.com/repos/JuggyMcNutty/foyer-os/releases/tags/$TAG" |
        sed -n 's/.*"browser_download_url": *"\([^"]*\.deb\)".*/\1/p' | while read -r u; do curl -fsSL -o "$STAGE/$(basename "$u")" "$u"; done
fi
apt-get install -y -qq -t "$SUITE-backports" gamescope pipewire pipewire-pulse wireplumber "$STAGE"/*.deb
echo "$HOSTNAME_" > /etc/hostname; hostnamectl set-hostname "$HOSTNAME_" 2>/dev/null || true
echo "$PROFILE_NAME" > /etc/foyer/profile
systemctl daemon-reload
systemctl disable getty@tty1.service 2>/dev/null || true
systemctl enable foyer-session.service NetworkManager.service seatd.service ssh.service 2>/dev/null || true
rm -rf "$STAGE"
echo "==> done: $(dpkg-query -W -f '${Package} ${Version}\n' 'foyer*' | tr '\n' ' ')"
REMOTE
    printf '%s\n' "$SESSION_CONF" | ssh "$HOST" 'f=/etc/foyer/session.conf; grep -qE "^WIDTH=(native|[0-9])" $f 2>/dev/null || cat > $f'
    [ -n "${VA_DRIVER:-}" ] && ssh "$HOST" "mkdir -p /etc/foyer/env.d && printf 'export LIBVA_DRIVER_NAME=%s\n' '$VA_DRIVER' > /etc/foyer/env.d/libva.conf"
    echo "==> provisioned. Start the session: ssh $HOST systemctl restart foyer-session"
    exit 0
fi

if [ $SRC = local ]; then
    ls "$APKS"/foyer-*.apk >/dev/null 2>&1 || { echo "no APKs in $APKS (run scripts/build-apks.sh)" >&2; exit 1; }
fi
stage_dir
if [ $SRC = local ]; then
    echo "==> copying APKs from $APKS"
    # newest-apk.sh goes along: out/apks may hold earlier builds of a package
    # too, and the target installs the newest of each.
    scp -q "$APKS"/*.apk "$HERE/newest-apk.sh" "$HOST:$STAGE/"
fi

# Variables for the remote side (ssh flattens argv, so ship them as a file)
{
    for v in STAGE PKGS FOYER_PKGS SRC TAG ALPINE_BRANCH ALPINE_MIRROR SWAP_MB ASSET_BUDGET_MB PROFILE_NAME; do
        eval "val=\$$v"
        printf "%s='%s'\n" "$v" "$val"
    done
    printf "HOSTNAME_='%s'\n" "$HOSTNAME"
} | ssh "$HOST" "cat > $STAGE/env"
ssh "$HOST" sh -s -- "$STAGE" <<'REMOTE'
set -eu
. "$1/env"
echo "==> repositories ($ALPINE_BRANCH main + community)"
printf '%s/%s/main\n%s/%s/community\n' "$ALPINE_MIRROR" "$ALPINE_BRANCH" "$ALPINE_MIRROR" "$ALPINE_BRANCH" > /etc/apk/repositories
apk update -q
echo "==> profile packages"
# shellcheck disable=SC2086
apk add -q $PKGS
echo "==> foyer-os packages"
if [ "$SRC" = release ]; then
    # bootstrap foyer-update straight from the release, then let it install the rest
    apk add -q curl
    REL=$(curl -fsSL "https://api.github.com/repos/JuggyMcNutty/foyer-os/releases/tags/$TAG")
    U=$(printf '%s' "$REL" | sed -n 's/.*"browser_download_url": *"\([^"]*foyer-update-[^"]*\.apk\)".*/\1/p' | head -1)
    curl -fsSL -o "$STAGE/foyer-update.apk" "$U"
    apk add -q --allow-untrusted "$STAGE/foyer-update.apk"
    foyer-update "$TAG"
else
    # one file per package, its newest build
    # shellcheck disable=SC2086
    FILES=$(sh "$STAGE/newest-apk.sh" "$STAGE" $FOYER_PKGS)
    # shellcheck disable=SC2086
    apk add -q --allow-untrusted --upgrade $FILES
fi
# Remove pre-packaging leftovers (old /usr/local installs shadow packaged ones)
rm -f /usr/local/bin/foyer-ctl /usr/local/bin/foyer-app /usr/local/bin/htpc-*
[ -x /usr/bin/red ] && rm -f /usr/local/bin/red
[ -x /usr/bin/jellyfin-desktop ] && rm -f /usr/local/bin/jellyfin-desktop
rm -rf /opt/htpc/launcher
echo "$HOSTNAME_" > /etc/hostname; hostname "$HOSTNAME_" 2>/dev/null || true
# texture budget for this device
if [ -f /etc/foyer/settings.toml ] && grep -q '^asset_budget_mb' /etc/foyer/settings.toml; then
    sed -i "s/^asset_budget_mb.*/asset_budget_mb = $ASSET_BUDGET_MB/" /etc/foyer/settings.toml
fi
if [ "$SWAP_MB" -gt 0 ] && [ ! -f /swapfile ] && ! grep -q swap /etc/fstab; then
    dd if=/dev/zero of=/swapfile bs=1M count="$SWAP_MB" status=none && chmod 600 /swapfile && mkswap /swapfile >/dev/null
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
    rc-update add swap boot >/dev/null 2>&1 || true
fi
for s in sshd networking; do rc-update add $s default >/dev/null 2>&1 || true; done
# time sync: keep an existing ntpd, else chronyd
rc-update show default 2>/dev/null | grep -q ntpd || rc-update add chronyd default >/dev/null 2>&1 || true
echo "$PROFILE_NAME" > /etc/foyer/profile
rm -rf "$STAGE"
echo "==> done: $(apk info -v foyer foyer-session 2>/dev/null | tr '\n' ' ')"
REMOTE
# session.conf: profile defaults, but keep a mode the user already picked
printf '%s\n' "$SESSION_CONF" | ssh "$HOST" 'f=/etc/foyer/session.conf; if grep -qE "^WIDTH=(native|[0-9])" $f 2>/dev/null; then n=$(mktemp) || exit 1; cat > "$n"; { grep "^RENDER_" "$n"; grep -v "^RENDER_" $f; } > $f.tmp; mv $f.tmp $f; rm -f "$n"; else cat > $f; fi'
[ "${VA_DRIVER:-}" != "" ] && ssh "$HOST" "mkdir -p /etc/foyer/env.d && printf 'export LIBVA_DRIVER_NAME=%s\n' '$VA_DRIVER' > /etc/foyer/env.d/libva.conf"
echo "==> provisioned. Restart the session: ssh $HOST 'kill -9 \$(pidof gamescope-wl gamescope)' or reboot."
