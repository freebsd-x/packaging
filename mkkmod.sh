#!/bin/sh
# packaging/mkkmod.sh — build the xdrm kernel driver package
# (freebsd-x-kmod-<version>.pkg).
#
# Run as your own user, not root. Install the result with install.sh.
#
#   packaging/mkkmod.sh [-o outdir] [-r rev] [-s srcdir]
#
#   -o outdir  where the .pkg goes              (default: packaging/dist)
#   -r rev     the xdrm commit to build         (default: HEAD)
#   -s srcdir  the kernel sources               (default: /usr/src)
#
# It builds the committed tree (git archive), never the working copy, so
# the package doesn't depend on uncommitted edits or leftover objects. Kernel
# modules only work with the kernel they were built for, so the sources must
# match the running kernel (__FreeBSD_version), and that version is part of
# the package's version: a kernel upgrade needs a new package.
#
# The package puts xdrm.ko, xdrm_fb.ko and xdrm_intel.ko in /boot/modules
# and updates linker.hints. It never loads them and changes no boot
# settings: which display driver runs stays your choice.

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
XDRM="$ROOT/kernel/xdrm"
NAME=freebsd-x-kmod
BASEVERSION=0.1
MODDIR=/boot/modules

OUTDIR="$HERE/dist"
REV=HEAD
SRCDIR=/usr/src

while getopts o:r:s: opt; do
    case $opt in
        o) OUTDIR="$OPTARG" ;;
        r) REV="$OPTARG" ;;
        s) SRCDIR="$OPTARG" ;;
        *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;;
    esac
done

die() { echo "mkkmod: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "run as your user, not root (install.sh is the root part)"
[ -d "$XDRM/.git" ] || die "no xdrm checkout at $XDRM"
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
# Sorts by kernel first, then by commit date.
VERSION="$BASEVERSION.$SRCVER.$STAMP"
if [ "$REV" = HEAD ] && [ -n "$(git -C "$XDRM" status --porcelain --untracked-files=no)" ]; then
    echo "mkkmod: note: xdrm has uncommitted changes; packaging $COMMIT without them" >&2
fi

WORK="$(mktemp -d -t fbx-mkkmod)"
[ -n "${MKPKG_KEEP:-}" ] && echo "   (keeping $WORK)" || trap 'rm -rf "$WORK"' EXIT

echo "=> xdrm $COMMIT for kernel $SRCVER"
mkdir "$WORK/src"
git -C "$XDRM" archive "$COMMIT" | tar -x -C "$WORK/src" -f -

echo "=> building"
make -C "$WORK/src" SYSDIR="$SRCDIR/sys" -j"$(sysctl -n hw.ncpu)" \
     > "$WORK/build.log" 2>&1 || { tail -30 "$WORK/build.log" >&2; die "build failed"; }

STAGE="$WORK/root"
install -d -m 755 "$STAGE$MODDIR"
mods=$(sed -n 's|^SUBDIR=[[:space:]]*||p' "$WORK/src/Makefile")
[ -n "$mods" ] || die "no SUBDIR in xdrm's Makefile"
for m in $mods; do
    ko="$WORK/src/$m/$(basename "$m").ko"
    [ -f "$ko" ] || die "the build made no $ko"
    install -m 555 "$ko" "$STAGE$MODDIR/"
done

cat > "$WORK/+MANIFEST" <<EOF
name: "$NAME"
version: "$VERSION"
origin: "graphics/$NAME"
comment: "xdrm: FreeBSD-X's DRM framework and display drivers (kernel modules)"
www: "https://github.com/freebsd-x/xdrm"
maintainer: "freebsd-x@users.noreply.github.com"
prefix: "/"
abi: "$(pkg config abi)"
licenselogic: "single"
licenses: [ "BSD2CLAUSE" ]
annotations: { FreeBSD_version: "$SRCVER", xdrm_commit: "$COMMIT" }
desc: <<EOD
xdrm is FreeBSD-X's own DRM framework, written natively for FreeBSD
(no linuxkpi): xdrm.ko (the framework), xdrm_fb.ko (a framebuffer
driver) and xdrm_intel.ko (the Intel display driver). Built from xdrm
$COMMIT for __FreeBSD_version $SRCVER; it needs that kernel.
EOD
scripts: {
  post-install: "kldxref $MODDIR",
  post-deinstall: "kldxref $MODDIR"
}
messages: [ { message: <<EOM
The xdrm modules are in $MODDIR. Nothing was loaded and no boot setting
changed. Only one display stack can run: xdrm refuses to load while
drm-kmod (i915kms, amdgpu, radeonkms) is loaded. From a text console:

  kldload xdrm xdrm_fb          (or xdrm_intel on Intel graphics)
EOM
} ]
EOF

{
    echo "@owner root"
    echo "@group wheel"
    (cd "$STAGE" && find ".$MODDIR" -type f | sed 's|^\./|/|' | sort)
} > "$WORK/plist"

mkdir -p "$OUTDIR"
echo "=> creating $NAME-$VERSION.pkg"
pkg create -T 0 -l 3 -M "$WORK/+MANIFEST" -p "$WORK/plist" -r "$STAGE" -o "$OUTDIR"
PKGFILE="$OUTDIR/$NAME-$VERSION.pkg"
[ -f "$PKGFILE" ] || die "pkg create did not produce $PKGFILE"
echo "   $PKGFILE ($(($(stat -f %z "$PKGFILE") / 1024)) KB: $(grep -c '^/' "$WORK/plist") modules)"
echo "=> install: sudo $HERE/install.sh $PKGFILE"
