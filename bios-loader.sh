#!/bin/sh
# packaging/bios-loader.sh — FreeBSD's loader for computers that start with a BIOS, with
# graphics in it. FreeBSD builds its own without (WITHOUT_LOADER_BIOS_TEXTONLY, src.conf(5)):
# the screen then stays in text mode, and the desktop has nothing to draw on.
#
#   packaging/bios-loader.sh out [workdir]
#
# From FreeBSD's source, unchanged, in /usr/src (or SRC). No root; about a minute.
# For the live stick (make-live.sh). loader.conf needs screen.textmode="0" with it.
set -eu
OUT=${1:?the file to write} WORK=${2:-$(mktemp -d -t bios-loader)}
SRC=${SRC:-/usr/src}
die() { echo "bios-loader: $*" >&2; exit 1; }
[ -d "$SRC/stand/i386/loader_lua" ] || die "no FreeBSD source in $SRC"
mkdir -p "$WORK"
export MAKEOBJDIRPREFIX="$WORK"
for d in libsa libsa32 liblua liblua32 images fonts i386; do
    # (Some of its code warns when built this way, and FreeBSD never builds it so.)
    ( cd "$SRC/stand/$d" && nice make -j3 MK_LOADER_BIOS_TEXTONLY=no MK_FORTH=no MK_WERROR=no NO_WERROR=1 obj all ) \
        >> "$WORK/log" 2>&1 || die "stand/$d could not be built (see $WORK/log)"
done
made=$(find "$WORK" -path '*/i386/loader_lua/loader_lua' -type f | head -1)
[ -n "$made" ] || die "no loader was made (see $WORK/log)"
# What a BIOS can load below 640 KB; FreeBSD's own limit.
size=$(stat -f %z "$made")
[ "$size" -le 500000 ] || die "the loader is too big: $size bytes"
cp "$made" "$OUT" && chmod 555 "$OUT"
echo "=> $OUT ($size bytes)"
