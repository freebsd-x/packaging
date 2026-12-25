#!/bin/sh
# packaging/mkpkg.sh — build the FreeBSD-X package (freebsd-x-<version>.pkg).
#
# Run as your own user, not root: it only reads the build and writes the
# package. Install the result with install.sh (as root).
#
#   packaging/mkpkg.sh [-C builddir] [-o outdir] [-V version] [-g] [-n] [-S]
#
#   -C builddir  meson build folder to package        (default: out)
#   -o outdir    where the .pkg goes                  (default: packaging/dist)
#   -V version   package version   (default: project version + .YYYYMMDDHHMM,
#                so every snapshot sorts newer than the last and pkg upgrades)
#   -g           also make freebsd-x-dbg-<version>.pkg: the debug info, in
#                /usr/local/lib/debug where lldb and gdb look for it
#   -n           don't run ninja first; package the build as it is
#   -S           package even if the sources aren't what's pushed (a test
#                package: say so to whoever installs it)
#
# What isn't built (the rc.d scripts, the system log's settings) is taken
# from the build folder's own source tree, never from beside this script:
# a second checkout behind main once put an old rc.d/xsessiond in a package
# and the sign-in screen didn't come up. And before anything is staged, every
# repo of that tree must be exactly what's on GitHub's main (fetched first):
# nothing behind, nothing unpushed, no changes not committed; and the build
# must be up to date with it.
#
# Steps: ninja → meson install into a staging folder → add the rc.d scripts →
# drop test-only binaries → work out the runtime packages the binaries link
# against → move the debug info out of the binaries → pkg create. pkg then
# tracks every file, so pkg delete and upgrades are clean.

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
PREFIX=/usr/local
NAME=freebsd-x

BUILD="$ROOT/out"
OUTDIR="$HERE/dist"
VERSION=""
NOBUILD=0
DEBUGPKG=0
STALE_OK=0

while getopts C:o:V:gnS opt; do
    case $opt in
        C) BUILD="$(cd "$OPTARG" && pwd)" ;;
        o) OUTDIR="$OPTARG" ;;
        V) VERSION="$OPTARG" ;;
        g) DEBUGPKG=1 ;;
        n) NOBUILD=1 ;;
        S) STALE_OK=1 ;;
        *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;;
    esac
done

die() { echo "mkpkg: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "run as your user, not root (install.sh is the root part)"
[ -f "$BUILD/build.ninja" ] || die "$BUILD is not a meson build folder"

# The tree the build was made from: what isn't built comes from here too.
SRC=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["directories"]["source"])' \
      "$BUILD/meson-info/meson-info.json") || die "can't tell $BUILD's source folder"
[ -d "$SRC/core/xserver/rc.d" ] || die "$SRC has no core/xserver/rc.d"

# ── Every repo of it as it is on main ─────────────────────────────────────────
echo "=> checking the sources in $SRC are main's"
repos=$(cd "$SRC" && find . -maxdepth 3 -name .git -not -path './subprojects/*' -not -path './.repo/*' | sed 's|^\./||; s|/\.git$||' | sort)
[ -n "$repos" ] || die "no git repos in $SRC"
# (fetched side by side: some forty repos one after another take a minute)
fetch_fail=$(echo "$repos" | xargs -P 8 -I{} sh -c 'git -C "$1/$2" fetch -q origin main 2>/dev/null || echo "$2"' _ "$SRC" {})
problems=""
for r in $repos; do
    g="git -C $SRC/$r"
    case " $fetch_fail " in *" $r "*) problems="$problems
   $r: couldn't fetch from GitHub"; continue ;; esac
    behind=$($g rev-list --count HEAD..FETCH_HEAD 2>/dev/null || echo "?")
    ahead=$($g rev-list --count FETCH_HEAD..HEAD 2>/dev/null || echo "?")
    dirty=$($g status --porcelain --untracked-files=no 2>/dev/null | wc -l | tr -d ' ')
    [ "$behind" = 0 ] || problems="$problems
   $r: $behind commit(s) behind main"
    [ "$ahead" = 0 ] || problems="$problems
   $r: $ahead commit(s) not pushed"
    [ "$dirty" = 0 ] || problems="$problems
   $r: $dirty file(s) changed and not committed"
done
if [ -n "$problems" ]; then
    echo "mkpkg: the sources aren't main's:$problems" >&2
    [ "$STALE_OK" -eq 1 ] || die "pull, push or commit first (or -S for a test package)"
    echo "mkpkg: -S: packaging them anyway" >&2
fi
echo "   $(echo "$repos" | wc -l | tr -d ' ') repos at main"

if [ "$NOBUILD" -eq 1 ] && ! ninja -C "$BUILD" -n 2>/dev/null | grep -q '^ninja: no work to do'; then
    [ "$STALE_OK" -eq 1 ] || die "$BUILD is older than its sources: build it (or leave out -n)"
    echo "mkpkg: -S: the build is older than its sources" >&2
fi

if [ -z "$VERSION" ]; then
    base=$(meson introspect "$BUILD" --projectinfo |
           python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')
    VERSION="$base.$(date +%Y%m%d%H%M)"
fi

if [ "$NOBUILD" -eq 0 ]; then
    echo "=> building $BUILD"
    ninja -C "$BUILD"
fi

WORK="$(mktemp -d -t fbx-mkpkg)"
[ -n "${MKPKG_KEEP:-}" ] && echo "   (keeping $WORK)" || trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/root"
P="$STAGE$PREFIX"

echo "=> staging into $STAGE"
meson install --no-rebuild --quiet -C "$BUILD" --destdir "$STAGE"

# The boot services. freebsdx's own rc.d (boot straight into the desktop) is
# left out: it still starts the old xserver binary.
install -d -m 755 "$P/etc/rc.d"
for svc in xsessiond xblued; do
    install -m 755 "$SRC/core/xserver/rc.d/$svc" "$P/etc/rc.d/$svc"
done
# The system log: the desktop's events and xsessiond, in /var/log/freebsdx.log.
install -d -m 755 "$P/etc/syslog.d" "$P/etc/newsyslog.conf.d"
install -m 644 "$SRC/core/xserver/syslog/freebsdx.conf" "$P/etc/syslog.d/freebsdx.conf"
install -m 644 "$SRC/core/xserver/syslog/newsyslog-freebsdx.conf" "$P/etc/newsyslog.conf.d/freebsdx.conf"
# xblued keeps its pairings here (root only).
install -d -m 700 "$STAGE/var/db/xblued"

# Smoke tests are test tools, not part of the desktop.
rm -f "$P"/bin/freebsdx-*-smoke

find "$STAGE" -type f \( -perm -u+x -o -name '*.so*' \) | while read -r f; do
    if file -b "$f" | grep -q '^ELF'; then echo "$f"; fi
done > "$WORK/elfs"

# ── Runtime dependencies: every package that owns a library we link ───────────
echo "=> resolving runtime dependencies"
# Only the libraries a binary names itself (DT_NEEDED): what those pull in is
# their own packages' business.
: > "$WORK/libs"
while read -r f; do
    readelf -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' > "$WORK/needed"
    LD_LIBRARY_PATH="$P/lib" ldd -f '%o %p\n' "$f" 2>/dev/null |
        awk 'NR==FNR { want[$1]; next } ($1 in want) && $2 ~ /^\// { print $2 }' \
            "$WORK/needed" - >> "$WORK/libs" || true
done < "$WORK/elfs"
sort -u "$WORK/libs" | grep -v "^$STAGE" | grep -v '^/lib/\|^/usr/lib/' |
while read -r lib; do
    pkg which -q "$lib" 2>/dev/null || echo "mkpkg: warning: no package owns $lib" >&2
done | sort -u > "$WORK/deppkgs"
echo "   $(wc -l < "$WORK/deppkgs" | tr -d ' ') packages"

# ── Debug info: out of the binaries, into the -dbg stage ──────────────────────
# The symbol tables stay, so crash backtraces still name functions; the DWARF
# (about 95% of the size) goes to /usr/local/lib/debug/<path>.debug, linked
# from the binary by .gnu_debuglink.
echo "=> separating debug info"
DSTAGE="$WORK/dbgroot"
while read -r f; do
    rel=${f#"$STAGE"}
    if [ "$DEBUGPKG" -eq 1 ]; then
        dbg="$DSTAGE$PREFIX/lib/debug$rel.debug"
        mkdir -p "$(dirname "$dbg")"
        objcopy --only-keep-debug "$f" "$dbg"
        chmod 644 "$dbg"
        objcopy --strip-debug --add-gnu-debuglink="$dbg" "$f"
    else
        objcopy --strip-debug "$f"
    fi
done < "$WORK/elfs"

# ── Packages ──────────────────────────────────────────────────────────────────
mkdir -p "$OUTDIR"

# make_pkg NAME STAGE MANIFEST — file list from the stage, then pkg create.
make_pkg() {
    {
        echo "@owner root"
        echo "@group wheel"
        (cd "$2" && find ".$PREFIX" \( -type f -o -type l \) | sed 's|^\./|/|' | sort)
        [ ! -d "$2/var/db/xblued" ] || echo "@dir(root,wheel,0700) /var/db/xblued"
    } > "$WORK/plist.$1"
    echo "=> creating $1-$VERSION.pkg"
    # Level 3 with all CPUs: pkg's default zstd level took minutes for no
    # real gain in size.
    pkg create -T 0 -l 3 -M "$3" -p "$WORK/plist.$1" -r "$2" -o "$OUTDIR"
    [ -f "$OUTDIR/$1-$VERSION.pkg" ] || die "pkg create did not produce $1-$VERSION.pkg"
    echo "   $OUTDIR/$1-$VERSION.pkg ($(($(stat -f %z "$OUTDIR/$1-$VERSION.pkg") / 1048576)) MB," \
         "$(grep -c '^/' "$WORK/plist.$1") files)"
}

# manifest_head NAME COMMENT — the fields both packages share.
manifest_head() {
    cat <<EOF
name: "$1"
version: "$VERSION"
origin: "x11-wm/$NAME"
comment: "$2"
www: "https://github.com/freebsd-x"
maintainer: "freebsd-x@users.noreply.github.com"
prefix: "$PREFIX"
abi: "$(pkg config abi)"
licenselogic: "single"
licenses: [ "MIT" ]
EOF
}

{
    manifest_head "$NAME" "FreeBSD-X desktop: compositor, shell, toolkit and apps"
    cat <<EOF
desc: <<EOD
FreeBSD-X is a desktop for FreeBSD: the freebsdx compositor (Vulkan + DRM),
the xsessiond seat and login daemon, the shell, the xkit toolkit and its
shared library, the xweb engine, the built-in apps, and the SDK headers.
EOD
deps: {
EOF
    while read -r nv; do
        [ -n "$nv" ] || continue
        pkg query '  "%n": { origin: "%o", version: "%v" },' "${nv%-*}"
    done < "$WORK/deppkgs"
    # Fonts no library asks for: text, emoji in colour, and Korean (with the Hanja),
    # which noto-basic hasn't. (Asked of the repository where this computer hasn't them.)
    # mesa-dri: the graphics drivers, found while running, so ldd does not show them; the
    # desktop does not start without one (its lavapipe draws where no chip can).
    for p in mesa-dri noto-basic noto-emoji noto-sans-kr; do
        pkg query '  "%n": { origin: "%o", version: "%v" },' "$p" ||
            pkg rquery '  "%n": { origin: "%o", version: "%v" },' "$p" ||
            { echo "mkpkg: no package $p to depend on" >&2; exit 1; }
    done
    cat <<EOF
}
scripts: {
  post-install: <<EOS
# The system log's file (syslogd writes only to one that's there), then syslogd
# reads its new rule.
[ -e /var/log/freebsdx.log ] || install -m 640 -o root -g wheel /dev/null /var/log/freebsdx.log
service syslogd status >/dev/null 2>&1 && service syslogd reload >/dev/null 2>&1 || true
# The sign-in screen's own account (xsessiond_desktop="YES"): no password, no
# shell, a system uid (under 1000, so it's never listed as a person), its folder;
# in video (the GPU's nodes are root:video).
if ! pw usershow xgreeter >/dev/null 2>&1; then
    for id in \$(jot 100 900); do
        pw usershow -u \$id >/dev/null 2>&1 || pw groupshow -g \$id >/dev/null 2>&1 || break
    done
    pw groupadd -n xgreeter -g \$id >/dev/null 2>&1 &&
    pw useradd -n xgreeter -u \$id -g xgreeter -G video -c "FreeBSD-X sign-in screen" \
        -d /var/db/xgreeter -s /usr/sbin/nologin -w no >/dev/null 2>&1
fi
pw usershow xgreeter >/dev/null 2>&1 && install -d -o xgreeter -g xgreeter -m 700 /var/db/xgreeter
# The system's font cache, up to date: where it isn't, each account's first
# start (a new person's, the sign-in screen's) reads every font folder itself,
# about 1.5 s more before the taskbar is drawn.
fc-cache -s >/dev/null 2>&1 || true
EOS
  post-deinstall: <<EOS
service syslogd status >/dev/null 2>&1 && service syslogd reload >/dev/null 2>&1 || true
EOS
}
messages: [ { message: <<EOM
FreeBSD-X is installed. To use it as the desktop:

  sysrc xsessiond_enable=YES
  sysrc xsessiond_compositor=$PREFIX/bin/freebsdx
  service xsessiond restart
  fbx-startx            (as your user, on a console)

packaging/install.sh does all of this for you.
EOM
} ]
EOF
} > "$WORK/manifest.$NAME"
make_pkg "$NAME" "$STAGE" "$WORK/manifest.$NAME"

if [ "$DEBUGPKG" -eq 1 ]; then
    {
        manifest_head "$NAME-dbg" "Debug info for the FreeBSD-X desktop"
        cat <<EOF
desc: <<EOD
Debug info (DWARF) for the binaries in $NAME, for lldb, gdb and full crash
backtraces. Must match the installed $NAME exactly.
EOD
deps: { "$NAME": { origin: "x11-wm/$NAME", version: "$VERSION" } }
EOF
    } > "$WORK/manifest.$NAME-dbg"
    make_pkg "$NAME-dbg" "$DSTAGE" "$WORK/manifest.$NAME-dbg"
fi

echo "=> install: sudo $HERE/install.sh $OUTDIR/$NAME-$VERSION.pkg"
