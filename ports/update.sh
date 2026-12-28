#!/bin/sh
# packaging/ports/update.sh — pin the ports to the repos' pushed commits.
#
#   packaging/ports/update.sh [-n]
#
#   -n  only rewrite the Makefiles; don't fetch or regenerate distinfo
#
# x11-wm/freebsd-x: one GH_TUPLE per repo in the manifest (except manifest
# and packaging, which aren't built, ng_ubt, a kernel module of its own, and
# xdrm's kernel side, which is the kmod port), each at its origin/main and in the manifest's path. DISTVERSION =
# the project version + the date of the newest commit pinned.
# net/freebsd-x-shares: the protocol, xserver and build commits of the first, and the latest's date.
# graphics/freebsd-x-kmod: xdrm's and xtfs's origin/main, and the later one's date.
#
# Only pushed commits can be fetched, so origin/main is used, not HEAD: a
# repo with commits not pushed yet is pinned without them (and named).
# Then `make makesum` downloads the tarballs and rewrites distinfo.

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
MANIFEST="$ROOT/manifest/default.xml"
DESKTOP="$HERE/x11-wm/freebsd-x"
KMOD="$HERE/graphics/freebsd-x-kmod"
SHARES="$HERE/net/freebsd-x-shares"
SKIP="manifest packaging ng_ubt"

FETCH=1
[ "${1:-}" = -n ] && FETCH=0

die() { echo "update: $*" >&2; exit 1; }

# name path, for every project in the manifest
projects() {
    sed -n 's|.*<project name="\([^"]*\)"[[:space:]]*path="\([^"]*\)".*|\1 \2|p' "$MANIFEST"
}

pin() {    # path → short hash of origin/main (warns about unpushed commits)
    git -C "$ROOT/$1" rev-parse --verify -q origin/main >/dev/null ||
        die "$1 has no origin/main"
    ahead=$(git -C "$ROOT/$1" rev-list --count origin/main..HEAD)
    [ "$ahead" -eq 0 ] ||
        echo "update: note: $1 has $ahead commit(s) not pushed; pinning without them" >&2
    git -C "$ROOT/$1" rev-parse --short=12 origin/main
}

when() {   # path → commit date of origin/main, YYYYMMDDHHMM (UTC)
    TZ=UTC git -C "$ROOT/$1" log -1 --format=%cd --date=format-local:%Y%m%d%H%M origin/main
}

# ── x11-wm/freebsd-x ──────────────────────────────────────────────────────────
tuples="$(mktemp)"
trap 'rm -f "$tuples"' EXIT
projects | while read -r name path; do
    case " $SKIP " in *" $name "*) continue ;; esac
    # GH_TUPLE group: letters, digits and _ only.
    group=$(echo "$name" | tr 'A-Z-' 'a-z_')
    echo "freebsd-x:$name:$(pin "$path"):$group/$path $(when "$path")"
done > "$tuples"
[ -s "$tuples" ] || die "no projects read from $MANIFEST"
newest=$(cut -d' ' -f2 "$tuples" | sort -n | tail -1)
n=$(wc -l < "$tuples" | tr -d ' ')
base=$(sed -n "s/^[[:space:]]*version[[:space:]]*:[[:space:]]*'\([^']*\)'.*/\1/p" \
       "$ROOT/build/meson.build" | head -1)
[ -n "$base" ] || die "no project version in build/meson.build"

python3 - "$DESKTOP/Makefile" "$base.$newest" "$tuples" <<'EOF'
import re, sys
path, version, tuples = sys.argv[1:]
lines = [l.split()[0] for l in open(tuples) if l.strip()]
body = "GH_TUPLE=\t" + " \\\n\t\t".join(lines) + "\n"
s = open(path).read()
s, k = re.subn(r"(# BEGIN GH_TUPLE \(update.sh\)\n).*?(# END GH_TUPLE)",
               lambda m: m.group(1) + body + m.group(2), s, flags=re.S)
assert k == 1, "GH_TUPLE markers not found"
s, k = re.subn(r"^DISTVERSION=\t.*$", "DISTVERSION=\t" + version, s, flags=re.M)
assert k == 1
open(path, "w").write(s)
EOF
echo "=> x11-wm/freebsd-x $base.$newest ($n repos)"
# Its own ffmpeg: the same script as mkpkg.sh's, and the version that one has.
ff=$(sed -n 's/^VERSION=\([0-9.]*\)$/\1/p' "$HERE/../mkffmpeg.sh")
[ -n "$ff" ] || die "no version in mkffmpeg.sh"
mkdir -p "$DESKTOP/files"
cp "$HERE/../mkffmpeg.sh" "$DESKTOP/files/mkffmpeg.sh"
sed -i '' "s/^FFMPEG_VERSION=.*/FFMPEG_VERSION=	$ff/" "$DESKTOP/Makefile"
echo "=> its ffmpeg $ff"
# And its own llama.cpp, the same way.
ll=$(sed -n 's/^VERSION=\(b[0-9]*\)$/\1/p' "$HERE/../mkllama.sh")
[ -n "$ll" ] || die "no version in mkllama.sh"
cp "$HERE/../mkllama.sh" "$DESKTOP/files/mkllama.sh"
sed -i '' "s/^LLAMA_VERSION=.*/LLAMA_VERSION=	$ll/" "$DESKTOP/Makefile"
echo "=> its llama.cpp $ll"
# And what mkpkg.sh installs from this repository, which the port doesn't fetch.
cp "$HERE/../freebsd-releases" "$HERE/../recovery/local.lua" "$DESKTOP/files/"

# ── net/freebsd-x-shares ──────────────────────────────────────────────────────
sd=0
for r in protocol:include xserver:core/xserver build:build; do
    h=$(pin "${r#*:}")
    d=$(when "${r#*:}")
    [ "$d" -le "$sd" ] || sd=$d
    sed -i '' -e "s/\(freebsd-x:${r%%:*}:\)[0-9a-f]*:/\1$h:/" "$SHARES/Makefile"
    grep -q "freebsd-x:${r%%:*}:$h:" "$SHARES/Makefile" || die "the shares port's ${r%%:*} commit was not set"
done
sed -i '' -e "s/^DISTVERSION=.*/DISTVERSION=	$base.$sd/" "$SHARES/Makefile"
echo "=> net/freebsd-x-shares $base.$sd"

# ── graphics/freebsd-x-kmod ───────────────────────────────────────────────────
# The version takes the later commit's date of the two, as mkkmod.sh's does.
xh=$(pin kernel/xdrm)
xd=$(when kernel/xdrm)
th=$(pin kernel/xtfs)
td=$(when kernel/xtfs)
[ "$td" -le "$xd" ] || xd=$td
sed -i '' -e "s/^GH_TAGNAME=.*/GH_TAGNAME=	$xh/" \
          -e "s/^XDRM_DATE=.*/XDRM_DATE=	$xd/" \
          -e "s/^\(GH_TUPLE=	freebsd-x:xtfs:\)[0-9a-f]*:/\1$th:/" "$KMOD/Makefile"
grep -q "freebsd-x:xtfs:$th:" "$KMOD/Makefile" || die "the kmod port's xtfs commit was not set"
echo "=> graphics/freebsd-x-kmod xdrm $xh, xtfs $th ($xd)"

if [ "$FETCH" -eq 1 ]; then
    for port in "$DESKTOP" "$KMOD" "$SHARES"; do
        echo "=> distinfo: ${port#"$HERE"/}"
        make -C "$port" makesum DISTDIR="${DISTDIR:-$HERE/.distfiles}" >/dev/null
    done
fi
