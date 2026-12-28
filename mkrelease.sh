#!/bin/sh
# packaging/mkrelease.sh — the files of a release, as a GitHub release holds them.
#
#   packaging/mkrelease.sh -r pkgdir -o outdir [-a package]… [-i image] [-s key] [-S sources]
#       [-u url] [-m MiB]
#
#   -r  the packages (the folder make-live.sh fills on the stick:
#       <work>/root/usr/local/share/freebsdx-live/packages)
#   -o  where to put the release; it must be new or empty
#   -a  one more package, that isn't on the stick: freebsd-x-shares (mkshares.sh), which Files
#       installs from here when somebody first opens a shared folder
#   -i  the live image (make-live.sh's), to go with them, compressed
#   -s  the private key to sign the catalogue with (RSA, PEM), the one whose public half the
#       stick has (make-live.sh -K). Without one the release
#       is for trying only: nothing tells a download from a forgery
#   -S  the programs' source code (mksources.sh's folder, from the same packages). A signed
#       release isn't made without it: the GPL and its like ask for it
#   -u  where it will be served (default: the packaging repository's newest release)
#   -m  the largest file, in MiB (default 1900: GitHub takes files under 2 GiB)
#
# It makes files and publishes nothing. In outdir, all in one folder (a release has
# no folders):
#   *.pkg, meta*, data.pkg, packagesite.pkg   a pkg repository (the catalogue signed)
#   freebsd-x.conf, freebsd-x.pub             how pkg is told of it, and the key to check with
#   freebsd-x-live.img.zst[.aa, .ab…]         the image; cat the parts together first
#   freebsd-x-sources.tar[.aa, .ab…], SOURCES.txt   the source code, and what it's of
#   SHA256SUMS
# GitHub changes names with other letters than A-Z a-z 0-9 . - _ (a comma becomes a
# dot), and the catalogue names each package's file: so they are renamed first.
# Recovery's "reinstall" and `pkg` use it as it is: url .../releases/latest/download.
set -eu

PKGS= OUT= IMG= KEY= SRC= MORE= MAX=1900
NL='
'
URL=https://github.com/freebsd-x/packaging/releases/latest/download
while getopts r:o:a:i:s:S:u:m: o; do
    case $o in
        r) PKGS=$OPTARG ;; o) OUT=$OPTARG ;; i) IMG=$OPTARG ;; s) KEY=$OPTARG ;;
        a) [ -f "$OPTARG" ] || { echo "mkrelease: no package $OPTARG" >&2; exit 1; }
           MORE=$MORE$OPTARG$NL ;;
        S) SRC=$OPTARG ;; u) URL=$OPTARG ;; m) MAX=$OPTARG ;;
        *) sed -n '2,/^set -eu/p' "$0" >&2; exit 2 ;;
    esac
done
die() { echo "mkrelease: $*" >&2; exit 1; }
say() { echo "=> $*"; }
[ -n "$PKGS" ] && [ -n "$OUT" ] || { sed -n '2,/^set -eu/p' "$0" >&2; exit 2; }
[ -d "$PKGS" ] || die "no folder $PKGS"
[ -z "$IMG" ] || [ -f "$IMG" ] || die "no image $IMG"
[ -z "$KEY" ] || [ -f "$KEY" ] || die "no key $KEY"
[ -z "$KEY" ] || [ -n "$SRC" ] || die "a release to publish needs the source code too: mksources.sh, then -S"
[ -z "$SRC" ] || { [ -s "$SRC/SOURCES.txt" ] && ls "$SRC"/freebsd-x-sources.tar* > /dev/null 2>&1; } || die "no source code in $SRC (mksources.sh makes it)"
mkdir -p "$OUT"
[ -z "$(ls -A "$OUT")" ] || die "$OUT is not empty"
OUT=$(cd "$OUT" && pwd)
export LC_ALL=C

say "the packages"
n=0 renamed=0
# (The stick's, then the ones named with -a, a line each.)
IFS=$NL; set -f; set -- $MORE; set +f; unset IFS
for f in "$PKGS"/*.pkg "$@"; do
    [ -f "$f" ] || die "no packages in $PKGS"
    b=${f##*/}
    s=$(printf %s "$b" | tr -c 'A-Za-z0-9._-' '_')
    [ ! -e "$OUT/$s" ] || die "two packages would be called $s"
    cp "$f" "$OUT/$s"
    n=$((n + 1)); [ "$b" = "$s" ] || renamed=$((renamed + 1))
done
echo "   $n packages ($renamed renamed)"

say "the catalogue"
if [ -n "$KEY" ]; then
    pkg repo "$OUT" "rsa:$KEY" > "$OUT/.log" 2>&1 || { cat "$OUT/.log" >&2; die "the catalogue could not be made"; }
    openssl rsa -in "$KEY" -pubout -out "$OUT/freebsd-x.pub" 2>/dev/null || die "no public key from $KEY"
    # What this stick installs must be able to update from here: the same key, the same place.
    u=$(ls "$PKGS"/freebsd-x-updates-[0-9]*.pkg 2>/dev/null | head -1)
    [ -n "$u" ] || die "these packages have no freebsd-x-updates: computers installed with them would find no updates (make-live.sh -K)"
    tar -xOf "$u" /usr/local/etc/ssl/freebsd-x-repo.pub 2>/dev/null | cmp -s - "$OUT/freebsd-x.pub" ||
        die "the stick has another key than $KEY: updates signed with it would be refused"
    tar -xOf "$u" /usr/local/etc/pkg/repos/FreeBSD-X.conf 2>/dev/null | grep -qF "url: \"$URL\"" ||
        die "the stick looks for updates elsewhere than $URL"
    cat > "$OUT/freebsd-x.conf" <<EOF
# FreeBSD-X's packages: this file in /usr/local/etc/pkg/repos/FreeBSD-X.conf, freebsd-x.pub
# in /usr/local/etc/ssl/freebsd-x-repo.pub. (Installed from the stick, both are there.)
FreeBSD-X: {
  url: "$URL",
  signature_type: "pubkey",
  pubkey: "/usr/local/etc/ssl/freebsd-x-repo.pub",
  enabled: yes
}
EOF
else
    pkg repo "$OUT" > "$OUT/.log" 2>&1 || { cat "$OUT/.log" >&2; die "the catalogue could not be made"; }
    printf '# FreeBSD-X'"'"'s packages, NOT SIGNED: for trying only.\nFreeBSD-X: { url: "%s", enabled: yes }\n' "$URL" > "$OUT/freebsd-x.conf"
fi
rm -f "$OUT/.log"

# Read back as pkg will read it, the signature checked: every package is in it.
say "read back"
chk=$(mktemp -d -t fbx-release)
trap 'rm -rf "$chk"' EXIT
mkdir "$chk/conf" "$chk/root"
if [ -n "$KEY" ]; then
    echo "check: { url: \"file://$OUT\", signature_type: \"pubkey\", pubkey: \"$OUT/freebsd-x.pub\", enabled: yes }" > "$chk/conf/c.conf"
else
    echo "check: { url: \"file://$OUT\", enabled: yes }" > "$chk/conf/c.conf"
fi
q() { pkg --rootdir "$chk/root" --repo-conf-dir "$chk/conf" -o IGNORE_OSVERSION=yes -o INSTALL_AS_USER=true "$@"; }
q update -f > "$chk/log" 2>&1 || { cat "$chk/log" >&2; die "pkg cannot read the catalogue"; }
got=$(q rquery -a '%n' | wc -l | tr -d ' ')
[ "$got" -eq "$n" ] || die "the catalogue has $got packages, the folder $n"
# ... and each file it names is there under that name, in this one folder.
tar -xOf "$OUT/packagesite.pkg" packagesite.yaml | python3 -c '
import json, os, sys
bad = [p for p in (json.loads(l).get("repopath", "?") for l in sys.stdin if l.strip())
       if "/" in p or not os.path.isfile(os.path.join(sys.argv[1], p))]
if bad: sys.exit("mkrelease: the catalogue names files that are not there: " + " ".join(bad[:5]))
' "$OUT" || exit 1
echo "   $got packages${KEY:+, signature good}"

if [ -n "$SRC" ]; then
    say "the source code"
    # For these very packages (the licences are as in mksources.sh).
    q rquery -a '%n %v|%o|%L' | awk -F'|' '$3 ~ /GPL|MPL|CDDL|GFDL|EUPL|EPL/ { print ($2 ~ /^base\// ? substr($1, 1, index($1, " ") - 1) ":" : $1) }' | sort -u > "$chk/need"
    awk 'NR == FNR { have[$0] = 1; sub(/: .*/, ":"); have[$0] = 1; next } !($0 in have)' "$SRC/SOURCES.txt" "$chk/need" > "$chk/missing"
    [ ! -s "$chk/missing" ] || { cat "$chk/missing" >&2; die "their source is not in $SRC: run mksources.sh for these packages"; }
    # (FreeBSD-X's own ffmpeg is in its package, not one of its own.)
    for f in "$OUT"/freebsd-x-[0-9]*.pkg; do
        [ -f "$f" ] || continue
        ff=$(tar -xOf "$f" /usr/local/lib/freebsdx/ffmpeg/licence/SOURCE 2>/dev/null | cut -d' ' -f1) || true
        if [ -z "$ff" ] && pkg query -F "$f" %Fp | grep -q '^/usr/local/lib/freebsdx/ffmpeg/lib/libavcodec'; then die "$f has ffmpeg, but doesn't say of which source"; fi
        [ -z "$ff" ] || grep -qF "freebsd-x/ffmpeg/$ff," "$SRC/SOURCES.txt" || die "$ff's source is not in $SRC: run mksources.sh for these packages"
    done
    cp "$SRC"/freebsd-x-sources.tar* "$SRC/SOURCES.txt" "$OUT/"
    echo "   of $(wc -l < "$chk/need" | tr -d ' ') packages"
fi

if [ -n "$IMG" ]; then
    say "the image"
    zstd -q -10 -T0 -o "$OUT/freebsd-x-live.img.zst" "$IMG" || die "the image could not be compressed"
    zstd -q -t "$OUT/freebsd-x-live.img.zst" || die "the compressed image does not read back"
    size=$(stat -f %z "$OUT/freebsd-x-live.img.zst")
    if [ "$size" -gt $((MAX * 1048576)) ]; then
        ( cd "$OUT" && split -b "${MAX}m" freebsd-x-live.img.zst freebsd-x-live.img.zst. && rm freebsd-x-live.img.zst )
        [ "$(cat "$OUT"/freebsd-x-live.img.zst.* | zstd -d -c | sha256 -q)" = "$(sha256 -q "$IMG")" ] || die "the parts do not make the image"
        echo "   in $(ls "$OUT"/freebsd-x-live.img.zst.* | wc -l | tr -d ' ') parts: cat freebsd-x-live.img.zst.* | zstd -d > freebsd-x-live.img"
    else
        echo "   $((size / 1048576)) MiB: zstd -d freebsd-x-live.img.zst"
    fi
fi

say "the list"
# (Two spaces between: a Mac's shasum takes no line with one.)
( cd "$OUT" && sha256 -r -- * | grep -v ' SHA256SUMS$' | sed 's/ /  /' > SHA256SUMS )
files=$(ls "$OUT" | wc -l | tr -d ' ')
[ "$files" -le 1000 ] || die "$files files: a GitHub release takes 1000"
big=$(find "$OUT" -type f -size +$((MAX * 2048)) | head -1)
[ -z "$big" ] || die "$big is over $MAX MiB"
odd=$(ls "$OUT" | grep -v '^[A-Za-z0-9._-]*$' || true)
[ -z "$odd" ] || die "names GitHub would change: $odd"
echo "   $files files, $(du -sh "$OUT" | cut -f1): $OUT"
ls "$OUT"/freebsd-x-shares-[0-9]*.pkg > /dev/null 2>&1 || echo "   without freebsd-x-shares (-a): Files can't install what opens shared folders"
[ -n "$KEY" ] || echo "   NOT SIGNED: for trying only, not for publishing"
