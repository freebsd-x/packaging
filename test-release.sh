#!/bin/sh
# packaging/test-release.sh — mkrelease.sh and the refusals of mksources.sh, with tiny made-up packages.
# Seconds, no network, no root; publishes nothing.
#   sh packaging/test-release.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d -t fbx-test-release) || exit 1
trap 'rm -rf "$W"' EXIT
bad=0
ok() { echo "ok    $1"; }
no() { echo "FAIL  $1"; [ ! -f "$W/out" ] || sed 's/^/      /' "$W/out"; bad=1; }
runs() { what=$1; shift; if "$@" > "$W/out" 2>&1; then ok "$what"; else no "$what"; fi; }
refuses() { what=$1 why=$2; shift 2; if "$@" > "$W/out" 2>&1; then no "$what: it wasn't refused"; elif grep -q -- "$why" "$W/out"; then ok "$what"; else no "$what: for another reason"; fi; }
ABI=$(pkg config abi)
make() {    # folder name version origin licence [file-in-package=content-file]...
    d=$1 n=$2 v=$3 o=$4 l=$5; shift 5
    rm -rf "$W/stage"; mkdir -p "$W/stage/usr/local/share/$n" "$d"; echo "$n $v" > "$W/stage/usr/local/share/$n/what"
    for f; do mkdir -p "$W/stage$(dirname "${f%%=*}")"; cp "${f#*=}" "$W/stage${f%%=*}"; done
    printf 'name: "%s"\nversion: "%s"\norigin: "%s"\ncomment: "made up"\nwww: "https://example.org"\nmaintainer: "a@example.org"\nprefix: "/usr/local"\nabi: "%s"\nlicenselogic: "single"\nlicenses: [ "%s" ]\ndesc: "made up"\n' \
        "$n" "$v" "$o" "$ABI" "$l" > "$W/m"
    case $n in freebsd-x*) ;; *) printf 'annotations: { port_git_hash: "0123456789ab" }\n' >> "$W/m" ;; esac
    ( cd "$W/stage" && find usr -type f | sed 's|^|/|' ) > "$W/p"
    pkg create -M "$W/m" -p "$W/p" -r "$W/stage" -o "$d" > "$W/out" 2>&1 || { no "making $n"; exit 1; }
}

URL=https://example.org/download
openssl genrsa -out "$W/key" 2048 2> /dev/null && openssl rsa -in "$W/key" -pubout -out "$W/pub" 2> /dev/null || exit 1
printf 'FreeBSD-X: {\n  url: "%s",\n}\n' "$URL" > "$W/conf"
c=0123456789012345678901234567890123456789
printf 'It was built from these commits:\n\n  https://github.com/freebsd-x/xserver  %s\n\nwith samba999 4.2_1 (https://www.samba.org/), whose source is with it.\n' $c > "$W/source"
P=$W/stick; X=$W/more/freebsd-x-shares-1.0.pkg; L=/usr/local/share/licenses/freebsd-x-shares-1.0/SOURCE
make "$P" freebsd-x 1.0 x11-wm/freebsd-x MIT
make "$P" freebsd-x-updates 1.0 x11-wm/freebsd-x-updates MIT /usr/local/etc/ssl/freebsd-x-repo.pub="$W/pub" /usr/local/etc/pkg/repos/FreeBSD-X.conf="$W/conf"
make "$P" some,tool 2.0,1 misc/tool GPLv2
make "$W/more" freebsd-x-shares 1.0 net/freebsd-x-shares GPLv3 "$L=$W/source"
make "$W/more" samba999 4.2_1 net/samba999 GPLv3
make "$W/other" samba999 4.3 net/samba999 GPLv3
mkdir "$W/src" && echo made up > "$W/src/freebsd-x-sources.tar" && printf 'some,tool 2.0,1\n    misc/tool\n' > "$W/src/SOURCES.txt"
cp -R "$W/src" "$W/src2" && printf '\nfreebsd-x-shares 1.0\n    from\n' >> "$W/src2/SOURCES.txt"
head -c 3000000 /dev/random > "$W/img"
R="sh $HERE/mkrelease.sh"

runs "a release to try, not signed" $R -r "$P" -o "$W/r1" -u $URL
grep -q "without freebsd-x-shares" "$W/out" && ok "it says that the shared folders' package is missing" || no "nothing said about the missing package"
refuses "signed, without the source code" "needs the source code" $R -r "$P" -o "$W/r2" -u $URL -s "$W/key"
refuses "one more package that isn't there" "no package" $R -r "$P" -o "$W/r3" -a "$W/nothing.pkg"
refuses "the shared folders' package without its source" "freebsd-x-shares 1.0" $R -r "$P" -o "$W/r4" -a "$X" -u $URL -s "$W/key" -S "$W/src"
runs "signed, with the shared folders' package, the source and an image in parts" $R -r "$P" -o "$W/r5" -a "$X" -u $URL -s "$W/key" -S "$W/src2" -i "$W/img" -m 1
r=$W/r5
[ -f "$r/freebsd-x-shares-1.0.pkg" ] && [ -f "$r/some_tool-2.0_1.pkg" ] && ok "every package, named as GitHub takes it" || { ls "$r" > "$W/out"; no "the packages' names"; }
tar -xOf "$r/packagesite.pkg" packagesite.yaml | grep -q '"name":"freebsd-x-shares"' && ok "and in the catalogue" || no "the catalogue is without it"
( cd "$r" && sha256sum -c SHA256SUMS ) > "$W/out" 2>&1 && ok "the list of checksums is right" || no "the list of checksums"
! grep -vqE '^[0-9a-f]{64}  [^ ]+$' "$r/SHA256SUMS" && ok "and as a Mac reads it" || no "a line a Mac doesn't read"
[ "$(cat "$r"/freebsd-x-live.img.zst.a? | zstd -d -c | sha256 -q)" = "$(sha256 -q "$W/img")" ] && ok "the parts make the image" || no "the image"

M="sh $HERE/mksources.sh -r $P -n"
refuses "the source, without the Samba it was built with" "built with samba999 4.2_1" $M -o "$W/s1" -a "$X" -a "$W/other/samba999-4.3.pkg"
[ $bad -eq 0 ] && echo PASS || echo FAIL
exit $bad
