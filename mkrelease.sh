#!/bin/sh
# packaging/mkrelease.sh — the files of a release, as a GitHub release holds them.
#
#   packaging/mkrelease.sh -r pkgdir -o outdir [-i image] [-s key] [-u url] [-m MiB]
#
#   -r  the packages (the folder make-live.sh fills on the stick:
#       <work>/root/usr/local/share/freebsdx-live/packages)
#   -o  where to put the release; it must be new or empty
#   -i  the live image (make-live.sh's), to go with them, compressed
#   -s  the private key to sign the catalogue with (RSA, PEM). Without one the release
#       is for trying only: nothing tells a download from a forgery
#   -u  where it will be served (default: the packaging repository's newest release)
#   -m  the largest file, in MiB (default 1900: GitHub takes files under 2 GiB)
#
# It makes files and publishes nothing. In outdir, all in one folder (a release has
# no folders):
#   *.pkg, meta*, data.pkg, packagesite.pkg   a pkg repository (the catalogue signed)
#   freebsd-x.conf, freebsd-x.pub             how pkg is told of it, and the key to check with
#   freebsd-x-live.img.zst[.aa, .ab…]         the image; cat the parts together first
#   SHA256SUMS
# GitHub changes names with other letters than A-Z a-z 0-9 . - _ (a comma becomes a
# dot), and the catalogue names each package's file: so they are renamed first.
# Recovery's "reinstall" and `pkg` use it as it is: url .../releases/latest/download.
set -eu

PKGS= OUT= IMG= KEY= MAX=1900
URL=https://github.com/freebsd-x/packaging/releases/latest/download
while getopts r:o:i:s:u:m: o; do
    case $o in
        r) PKGS=$OPTARG ;; o) OUT=$OPTARG ;; i) IMG=$OPTARG ;; s) KEY=$OPTARG ;;
        u) URL=$OPTARG ;; m) MAX=$OPTARG ;;
        *) sed -n '2,24p' "$0" >&2; exit 2 ;;
    esac
done
die() { echo "mkrelease: $*" >&2; exit 1; }
say() { echo "=> $*"; }
[ -n "$PKGS" ] && [ -n "$OUT" ] || { sed -n '2,24p' "$0" >&2; exit 2; }
[ -d "$PKGS" ] || die "no folder $PKGS"
[ -z "$IMG" ] || [ -f "$IMG" ] || die "no image $IMG"
[ -z "$KEY" ] || [ -f "$KEY" ] || die "no key $KEY"
mkdir -p "$OUT"
[ -z "$(ls -A "$OUT")" ] || die "$OUT is not empty"
OUT=$(cd "$OUT" && pwd)
export LC_ALL=C

say "the packages"
n=0 renamed=0
for f in "$PKGS"/*.pkg; do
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
    cat > "$OUT/freebsd-x.conf" <<EOF
# FreeBSD-X's packages. With freebsd-x.pub beside it, in /usr/local/etc/pkg/repos.
freebsd-x: {
  url: "$URL",
  signature_type: "pubkey",
  pubkey: "/usr/local/etc/pkg/repos/freebsd-x.pub",
  enabled: yes
}
EOF
else
    pkg repo "$OUT" > "$OUT/.log" 2>&1 || { cat "$OUT/.log" >&2; die "the catalogue could not be made"; }
    printf '# FreeBSD-X'"'"'s packages, NOT SIGNED: for trying only.\nfreebsd-x: { url: "%s", enabled: yes }\n' "$URL" > "$OUT/freebsd-x.conf"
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
( cd "$OUT" && sha256 -r -- * | grep -v ' SHA256SUMS$' > SHA256SUMS )
files=$(ls "$OUT" | wc -l | tr -d ' ')
[ "$files" -le 1000 ] || die "$files files: a GitHub release takes 1000"
big=$(find "$OUT" -type f -size +$((MAX * 2048)) | head -1)
[ -z "$big" ] || die "$big is over $MAX MiB"
odd=$(ls "$OUT" | grep -v '^[A-Za-z0-9._-]*$' || true)
[ -z "$odd" ] || die "names GitHub would change: $odd"
echo "   $files files, $(du -sh "$OUT" | cut -f1): $OUT"
[ -n "$KEY" ] || echo "   NOT SIGNED: for trying only, not for publishing"
