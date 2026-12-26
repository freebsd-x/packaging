#!/bin/sh
# packaging/mkkmod.sh — build the kernel driver package: xdrm (the display) and xtfs (sticks)
# (freebsd-x-kmod-<version>.pkg).
#
# Run as your own user, not root. Install the result with install.sh.
#
#   packaging/mkkmod.sh [-o outdir] [-r rev] [-x rev] [-s srcdir]
#
#   -o outdir  where the .pkg goes              (default: packaging/dist)
#   -r rev     the xdrm commit to build         (default: HEAD)
#   -x rev     the xtfs commit to build         (default: HEAD)
#   -s srcdir  the kernel sources               (default: /usr/src)
#
# It builds the committed trees (git archive), never the working copy, so
# the package doesn't depend on uncommitted edits or leftover objects. Kernel
# modules only work with the kernel they were built for, so the sources must
# match the running kernel (__FreeBSD_version), and that version is part of
# the package's version: a kernel upgrade needs a new package.
#
# The package puts xdrm.ko, xdrm_fb.ko, xdrm_intel.ko and xtfs.ko in /boot/modules
# and updates linker.hints. It never loads them and changes no boot
# settings: which display driver runs stays your choice. The kernel loads
# xtfs.ko by itself when an XTFS stick is opened.

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
XDRM="$ROOT/kernel/xdrm"
XTFS="$ROOT/kernel/xtfs"
NAME=freebsd-x-kmod
BASEVERSION=0.1
MODDIR=/boot/modules

OUTDIR="$HERE/dist"
REV=HEAD
XTFSREV=HEAD
SRCDIR=/usr/src

while getopts o:r:x:s: opt; do
    case $opt in
        o) OUTDIR="$OPTARG" ;;
        r) REV="$OPTARG" ;;
        x) XTFSREV="$OPTARG" ;;
        s) SRCDIR="$OPTARG" ;;
        *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;;
    esac
done

die() { echo "mkkmod: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "run as your user, not root (install.sh is the root part)"
[ -d "$XDRM/.git" ] || die "no xdrm checkout at $XDRM"
[ -d "$XTFS/.git" ] || die "no xtfs checkout at $XTFS (github.com/freebsd-x/xtfs)"
[ -f "$SRCDIR/sys/conf/kmod.mk" ] || die "no kernel sources in $SRCDIR"

# The kernel the sources are for, and the one running.
SRCVER=$(sed -n 's/^#define[[:space:]]*__FreeBSD_version[[:space:]]*\([0-9]*\).*/\1/p' \
         "$SRCDIR/sys/sys/param.h")
KERNVER=$(uname -K)
[ -n "$SRCVER" ] || die "cannot read __FreeBSD_version from $SRCDIR"
[ "$SRCVER" = "$KERNVER" ] ||
    die "$SRCDIR is for $SRCVER but the running kernel is $KERNVER; update the sources"

COMMIT=$(git -C "$XDRM" rev-parse --short "$REV^{commit}") || die "no commit $REV in xdrm"
STAMP=$(git -C "$XDRM" log -1 --format=%cd --date=format:%Y%m%d%H%M "$COMMIT")
XTFSCOMMIT=$(git -C "$XTFS" rev-parse --short "$XTFSREV^{commit}") || die "no commit $XTFSREV in xtfs"
XTFSSTAMP=$(git -C "$XTFS" log -1 --format=%cd --date=format:%Y%m%d%H%M "$XTFSCOMMIT")
[ "$XTFSSTAMP" -le "$STAMP" ] || STAMP=$XTFSSTAMP
# Sorts by kernel first, then by the later commit's date.
VERSION="$BASEVERSION.$SRCVER.$STAMP"
if [ "$REV" = HEAD ] && [ -n "$(git -C "$XDRM" status --porcelain --untracked-files=no)" ]; then
    echo "mkkmod: note: xdrm has uncommitted changes; packaging $COMMIT without them" >&2
fi

if [ "$XTFSREV" = HEAD ] && [ -n "$(git -C "$XTFS" status --porcelain --untracked-files=no)" ]; then
    echo "mkkmod: note: xtfs has uncommitted changes; packaging $XTFSCOMMIT without them" >&2
fi

WORK="$(mktemp -d -t fbx-mkkmod)"
[ -n "${MKPKG_KEEP:-}" ] && echo "   (keeping $WORK)" || trap 'rm -rf "$WORK"' EXIT

echo "=> xdrm $COMMIT and xtfs $XTFSCOMMIT for kernel $SRCVER"
mkdir "$WORK/src" "$WORK/xtfs"
git -C "$XTFS" archive "$XTFSCOMMIT" | tar -x -C "$WORK/xtfs" -f -
git -C "$XDRM" archive "$COMMIT" | tar -x -C "$WORK/src" -f -

echo "=> building"
make -C "$WORK/src" SYSDIR="$SRCDIR/sys" -j"$(sysctl -n hw.ncpu)" \
     > "$WORK/build.log" 2>&1 || { tail -30 "$WORK/build.log" >&2; die "build failed"; }
make -C "$WORK/xtfs/kernel" SYSDIR="$SRCDIR/sys" \
     > "$WORK/xtfs.log" 2>&1 || { tail -30 "$WORK/xtfs.log" >&2; die "xtfs's build failed"; }

STAGE="$WORK/root"
install -d -m 755 "$STAGE$MODDIR"
mods=$(sed -n 's|^SUBDIR=[[:space:]]*||p' "$WORK/src/Makefile")
[ -n "$mods" ] || die "no SUBDIR in xdrm's Makefile"
for m in $mods; do
    ko="$WORK/src/$m/$(basename "$m").ko"
    [ -f "$ko" ] || die "the build made no $ko"
    install -m 555 "$ko" "$STAGE$MODDIR/"
done

[ -f "$WORK/xtfs/kernel/xtfs.ko" ] || die "the build made no xtfs.ko"
install -m 555 "$WORK/xtfs/kernel/xtfs.ko" "$STAGE$MODDIR/"

# The licence texts go with the modules, as a port's do.
LICDIR=/usr/local/share/licenses/$NAME-$VERSION
install -d -m 755 "$STAGE$LICDIR"
for r in xdrm:src xtfs:xtfs; do
    for f in LICENSE LICENSE.third-party; do
        install -m 444 "$WORK/${r#*:}/$f" "$STAGE$LICDIR/${r%:*}-$f" || die "${r%:*} has no $f"
    done
done

cat > "$WORK/+MANIFEST" <<EOF
name: "$NAME"
version: "$VERSION"
origin: "graphics/$NAME"
comment: "FreeBSD-X's kernel modules: xdrm (display drivers) and xtfs (sticks)"
www: "https://github.com/freebsd-x/xdrm"
maintainer: "freebsd-x@users.noreply.github.com"
prefix: "/"
abi: "$(pkg config abi)"
licenselogic: "multi"
licenses: [ "BSD2CLAUSE", "MIT" ]
annotations: { FreeBSD_version: "$SRCVER", xdrm_commit: "$COMMIT", xtfs_commit: "$XTFSCOMMIT" }
desc: <<EOD
xdrm is FreeBSD-X's own DRM framework, written natively for FreeBSD
(no linuxkpi): xdrm.ko (the framework), xdrm_fb.ko (a framebuffer
driver) and xdrm_intel.ko (the Intel display driver). Built from xdrm
$COMMIT for __FreeBSD_version $SRCVER; it needs that kernel.

xtfs.ko reads and writes XTFS, FreeBSD-X's file system for sticks. The
kernel loads it when an XTFS volume is mounted. Built from xtfs $XTFSCOMMIT.
EOD
scripts: {
  post-install: "kldxref $MODDIR",
  post-deinstall: "kldxref $MODDIR"
}
messages: [ { message: <<EOM
The xdrm and xtfs modules are in $MODDIR. Nothing was loaded and no boot setting
changed. Only one display stack can run: xdrm refuses to load while
drm-kmod (i915kms, amdgpu, radeonkms) is loaded. From a text console:

  kldload xdrm xdrm_fb          (or xdrm_intel on Intel graphics)
EOM
} ]
EOF

{
    echo "@owner root"
    echo "@group wheel"
    (cd "$STAGE" && find ".$MODDIR" ".$LICDIR" -type f | sed 's|^\./|/|' | sort)
} > "$WORK/plist"

mkdir -p "$OUTDIR"
echo "=> creating $NAME-$VERSION.pkg"
pkg create -T 0 -l 3 -M "$WORK/+MANIFEST" -p "$WORK/plist" -r "$STAGE" -o "$OUTDIR"
PKGFILE="$OUTDIR/$NAME-$VERSION.pkg"
[ -f "$PKGFILE" ] || die "pkg create did not produce $PKGFILE"
echo "   $PKGFILE ($(($(stat -f %z "$PKGFILE") / 1024)) KB: $(grep -c '\.ko$' "$WORK/plist") modules)"
echo "=> install: sudo $HERE/install.sh $PKGFILE"
