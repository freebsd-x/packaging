#!/bin/sh
# packaging/mkshares.sh — build the shared folders package (freebsd-x-shares-<version>.pkg).
#
# Run as your own user, not root. Install the result with pkg, beside freebsd-x.
#
#   packaging/mkshares.sh [-C builddir] [-o outdir] [-V version] [-n] [-S]
#
#   -C builddir  meson build folder it's in           (default: out)
#   -o outdir    where the .pkg goes, and where the newest freebsd-x-<version>.pkg is
#                looked for                           (default: packaging/dist)
#   -V version   package version   (default: project version + .YYYYMMDDHHMM)
#   -n           don't run ninja first; package xsmb as it is
#   -S           package even if the sources aren't what's pushed (a test package)
#
# It holds one program, xsmb, with which Files opens other computers' shared folders. That
# is linked with Samba's libsmbclient, so the built program is passed on under the GPL,
# version 3 (its own source is MIT), and Samba is a lot to install: so it's a package of its
# own, and freebsd-x neither has it nor asks for Samba. The package names the exact commits
# it was built from; they must stay on GitHub. The source of the Samba it was built with
# goes with the release: give mksources.sh a folder that has Samba's package too.

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
PREFIX=/usr/local
NAME=freebsd-x-shares
SAMBA=samba424

BUILD="$ROOT/out"
OUTDIR="$HERE/dist"
VERSION=""
NOBUILD=0
STALE_OK=0

while getopts C:o:V:nS opt; do
    case $opt in
        C) BUILD="$(cd "$OPTARG" && pwd)" ;;
        o) OUTDIR="$OPTARG" ;;
        V) VERSION="$OPTARG" ;;
        n) NOBUILD=1 ;;
        S) STALE_OK=1 ;;
        *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;;
    esac
done

die() { echo "mkshares: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "run as your user, not root"
[ -f "$BUILD/build.ninja" ] || die "$BUILD is not a meson build folder"
SRC=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["directories"]["source"])' \
      "$BUILD/meson-info/meson-info.json") || die "can't tell $BUILD's source folder"

# ── What it's built from, as it is on main ────────────────────────────────────
# (These three are all of it: one source file, its headers, and how it's built.)
echo "=> checking the sources in $SRC are main's"
problems="" source=""
for r in protocol:include xserver:core/xserver build:build; do
    d="$SRC/${r#*:}"
    git -C "$d" rev-parse -q --verify HEAD >/dev/null 2>&1 || die "no git repo at $d"
    git -C "$d" fetch -q origin main 2>/dev/null || problems="$problems
   ${r%%:*}: couldn't fetch from GitHub"
    behind=$(git -C "$d" rev-list --count HEAD..FETCH_HEAD 2>/dev/null || echo "?")
    ahead=$(git -C "$d" rev-list --count FETCH_HEAD..HEAD 2>/dev/null || echo "?")
    dirty=$(git -C "$d" status --porcelain --untracked-files=no | wc -l | tr -d ' ')
    [ "$behind" = 0 ] || problems="$problems
   ${r%%:*}: $behind commit(s) behind main"
    [ "$ahead" = 0 ] || problems="$problems
   ${r%%:*}: $ahead commit(s) not pushed"
    [ "$dirty" = 0 ] || problems="$problems
   ${r%%:*}: $dirty file(s) changed and not committed"
    source="$source
  https://github.com/freebsd-x/${r%%:*}  $(git -C "$d" rev-parse HEAD)"
done
script=$(git -C "$HERE" log -1 --format=%H -- mkshares.sh 2>/dev/null) || script=""
[ -n "$script" ] && [ -z "$(git -C "$HERE" status --porcelain -- mkshares.sh)" ] || problems="$problems
   packaging: mkshares.sh isn't committed"
if [ -n "$problems" ]; then
    echo "mkshares: the sources aren't main's:$problems" >&2
    [ "$STALE_OK" -eq 1 ] || die "pull, push or commit first (or -S for a test package)"
    echo "mkshares: -S: packaging them anyway" >&2
fi
source="$source
  https://github.com/freebsd-x/packaging  ${script:-(not committed)}  (mkshares.sh)"

# ── Samba, and the desktop it goes with ───────────────────────────────────────
sambaver=$(pkg query %v "$SAMBA") || die "$SAMBA isn't installed: it's built with that"
sambalic=$(pkg query %L "$SAMBA")
case $sambalic in GPLv3*) ;; *) die "$SAMBA's licence is '$sambalic', not the GPL 3: look at this again" ;; esac

desktop=$(ls -t "$OUTDIR"/freebsd-x-[0-9]*.pkg 2>/dev/null | head -1)
if [ -n "$desktop" ]; then
    freebsdx=$(pkg query -F "$desktop" '  "%n": { origin: "%o", version: "%v" }')
    ! pkg query -F "$desktop" %Fp | grep -qx "$PREFIX/bin/xsmb" || die "$desktop has $PREFIX/bin/xsmb too"
else
    freebsdx=$(pkg query '  "%n": { origin: "%o", version: "%v" }' freebsd-x) ||
        die "no freebsd-x package in $OUTDIR (run mkpkg.sh first), nor one installed"
fi
if owner=$(pkg which -q "$PREFIX/bin/xsmb" 2>/dev/null); then
    case $owner in "$NAME"-*|"") ;; *) die "$owner has $PREFIX/bin/xsmb too" ;; esac
fi

# ── The program ───────────────────────────────────────────────────────────────
ninja -C "$BUILD" -t query xsmb >/dev/null 2>&1 ||
    die "no xsmb in $BUILD: it's made only where Samba is (meson setup --reconfigure -Dwindows_shares=enabled $BUILD)"
if [ "$NOBUILD" -eq 0 ]; then
    echo "=> building xsmb"
    ninja -C "$BUILD" xsmb >/dev/null || die "the build failed"
elif ! ninja -C "$BUILD" -n xsmb 2>/dev/null | grep -q '^ninja: no work to do'; then
    [ "$STALE_OK" -eq 1 ] || die "$BUILD's xsmb is older than its sources (or leave out -n)"
    echo "mkshares: -S: xsmb is older than its sources" >&2
fi
[ -x "$BUILD/xsmb" ] || die "the build made no xsmb"
readelf -d "$BUILD/xsmb" | grep -q 'NEEDED.*libsmbclient' || die "xsmb isn't linked with libsmbclient"

if [ -z "$VERSION" ]; then
    base=$(meson introspect "$BUILD" --projectinfo |
           python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')
    VERSION="$base.$(date +%Y%m%d%H%M)"
fi

WORK="$(mktemp -d -t fbx-mkshares)"
trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/root"
LICDIR="$PREFIX/share/licenses/$NAME-$VERSION"
install -d -m 755 "$STAGE$PREFIX/bin" "$STAGE$LICDIR"
install -m 755 "$BUILD/xsmb" "$STAGE$PREFIX/bin/xsmb"
objcopy --strip-debug "$STAGE$PREFIX/bin/xsmb"

install -m 444 "$SRC/core/xserver/LICENSE" "$STAGE$LICDIR/MIT"
# (The text as Samba's own package has it.)
gpl="$PREFIX/share/licenses/$SAMBA-$sambaver/$sambalic"
grep -q "GNU GENERAL PUBLIC LICENSE" "$gpl" && grep -q "Version 3, 29 June 2007" "$gpl" || die "no text of the GPL 3 at $gpl"
install -m 444 "$gpl" "$STAGE$LICDIR/GPLv3"
cat > "$STAGE$LICDIR/SOURCE" <<EOF
xsmb is linked with Samba's libsmbclient, so this built program is passed on under the GNU
General Public License, version 3 (GPLv3, beside this). Its own source is under the MIT
licence (MIT, beside this). There's no warranty.

It was built from these commits:
$source

with $SAMBA $sambaver (https://www.samba.org/), whose source is with FreeBSD-X's release.
EOF

cat > "$WORK/+MANIFEST" <<EOF
name: "$NAME"
version: "$VERSION"
origin: "net/$NAME"
comment: "Other computers' shared folders (Windows, NAS) in FreeBSD-X's Files"
www: "https://github.com/freebsd-x/xserver"
maintainer: "freebsd-x@users.noreply.github.com"
prefix: "$PREFIX"
abi: "$(pkg config abi)"
licenselogic: "single"
licenses: [ "GPLv3" ]
desc: <<EOD
xsmb, with which FreeBSD-X's Files opens folders shared by other computers:
Windows, network disks (NAS), and Samba. It speaks SMB 2 and 3 through Samba's
libsmbclient, and runs as you, in a sandbox, only while a folder is open.

The built program is under the GPL, version 3; its own source is MIT.
EOD
deps: {
$freebsdx,
$(pkg query '  "%n": { origin: "%o", version: "%v" }' "$SAMBA")
}
EOF
{
    echo "@owner root"
    echo "@group wheel"
    (cd "$STAGE" && find ".$PREFIX" -type f | sed 's|^\./|/|' | sort)
} > "$WORK/plist"

mkdir -p "$OUTDIR"
echo "=> creating $NAME-$VERSION.pkg"
pkg create -T 0 -l 3 -M "$WORK/+MANIFEST" -p "$WORK/plist" -r "$STAGE" -o "$OUTDIR"
PKGFILE="$OUTDIR/$NAME-$VERSION.pkg"
[ -f "$PKGFILE" ] || die "pkg create did not produce $PKGFILE"
# (mksources.sh doesn't stop on a freebsd-x package without a licence, so it's looked at here.)
[ "$(pkg query -F "$PKGFILE" %L)" = GPLv3 ] || { rm -f "$PKGFILE"; die "the package doesn't say its licence"; }
echo "   $PKGFILE ($(($(stat -f %z "$PKGFILE") / 1024)) KB)"
echo "=> install: sudo pkg add $PKGFILE   (it needs freebsd-x and $SAMBA)"
