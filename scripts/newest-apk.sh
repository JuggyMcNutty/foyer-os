#!/bin/sh
# newest-apk.sh DIR PKG... [--optional PKG...] — the newest build of each
# package in DIR: its path, one per line. A package without a file is an
# error; one named after --optional is left out. At least one package has to
# be named.
#
# out/apks keeps earlier builds next to the current one, and `apk add`, given
# several files of one package, does not install the newest of them: of r0 to
# r24 of foyer-session it took r9, the last one as a file pattern sorts them.
# So make-image.sh (in its sandbox) and provision.sh (on the target) name one
# file per package, chosen here. Which build is the newest is for apk to say
# (`apk version -t`): by its rules a release comes after its _pre and _rc
# builds, which a version sort of the file names puts first. So this runs
# where apk is. The newest is the highest version, not the build made last:
# after a version has been lowered, an older build with a higher one is
# taken until it is deleted from DIR.
set -eu
usage() { echo "usage: newest-apk.sh DIR PKG... [--optional PKG...]" >&2; exit 2; }
[ $# -ge 2 ] || usage
command -v apk >/dev/null 2>&1 || { echo "newest-apk.sh: no apk here (it runs in the build sandbox and on the target)" >&2; exit 1; }
dir=$1; shift
named=0
for pkg in "$@"; do [ "$pkg" = --optional ] || named=1; done
[ $named = 1 ] || usage
need=1
for pkg in "$@"; do
    if [ "$pkg" = --optional ]; then need=0; continue; fi
    best=; bestv=
    # PKG-<version>-r<N>.apk. A version starts with a digit, so the files of
    # foyer-session do not count for foyer.
    for f in "$dir/$pkg"-[0-9]*.apk; do
        [ -e "$f" ] || continue
        v=${f##*/}; v=${v#"$pkg"-}; v=${v%.apk}
        if [ -z "$best" ]; then best=$f; bestv=$v; continue; fi
        case $(apk version -t "$v" "$bestv" 2>/dev/null) in
            '>') best=$f; bestv=$v ;;
            '<' | '=') ;;
            *) echo "newest-apk.sh: apk cannot tell which build of $pkg is newer, $v or $bestv ($dir)" >&2; exit 1 ;;
        esac
    done
    if [ -n "$best" ]; then
        echo "$best"
    elif [ $need = 1 ]; then
        echo "newest-apk.sh: no $pkg APK in $dir (run scripts/build-apks.sh)" >&2; exit 1
    fi
done
