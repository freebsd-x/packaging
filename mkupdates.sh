#!/bin/sh
# packaging/mkupdates.sh — the package that tells a computer where FreeBSD-X's updates are.
#
#   packaging/mkupdates.sh -k key.pub [-u url] [-o dir] [-V version]
#
#   -k  the PUBLIC key of the pair a release is signed with (openssl rsa -in KEY -pubout)
#   -u  where the packages are served (default: the packaging repository's newest release)
#   -o  where the package goes (default: packaging/dist)
#   -V  its version (default: today's date)
#
# freebsd-x-updates-<version>.pkg has two files: pkg's configuration of the repository
# FreeBSD-X, and the key its list must be signed with. make-live.sh -K puts it on the
# stick, and the installer on the computer: then the desktop's Package Updates works.
set -eu
KEY= URL=https://github.com/freebsd-x/packaging/releases/latest/download
OUT=$(cd "$(dirname "$0")" && pwd)/dist VERSION=$(date +%Y%m%d)
while getopts k:u:o:V: o; do
    case $o in
        k) KEY=$OPTARG ;; u) URL=$OPTARG ;; o) OUT=$OPTARG ;; V) VERSION=$OPTARG ;;
        *) sed -n '2,/^set -eu/{/^set/d;s/^# \{0,1\}//p;}' "$0"; exit 2 ;;
    esac
done
die() { echo "mkupdates: $*" >&2; exit 1; }
[ -r "$KEY" ] || die "which public key? (-k)"
! grep -q PRIVATE "$KEY" || die "$KEY is a PRIVATE key. It stays with you: give the public one"
openssl rsa -pubin -in "$KEY" -noout 2>/dev/null || die "$KEY is not a public RSA key"
case $URL in https://*|file:///*) ;; *) die "the url must be https" ;; esac
case $URL in *[\"\\\ ]*) die "the url has a character that can't be in it" ;; esac

work=$(mktemp -d -t fbx-updates); trap 'rm -rf "$work"' EXIT
root=$work/root
CONF=/usr/local/etc/pkg/repos/FreeBSD-X.conf PUB=/usr/local/etc/ssl/freebsd-x-repo.pub
install -d -m 755 "$root${CONF%/*}" "$root${PUB%/*}"
install -m 644 "$KEY" "$root$PUB"
cat > "$root$CONF" <<EOF
# FreeBSD-X's updates. The name is the updater's (freebsdx-update): it takes no other.
FreeBSD-X: {
  url: "$URL",
  signature_type: "pubkey",
  pubkey: "$PUB",
  enabled: yes
}
EOF
cat > "$work/manifest" <<EOF
name: "freebsd-x-updates"
version: "$VERSION"
origin: "x11-wm/freebsd-x-updates"
comment: "Where FreeBSD-X's updates come from, and the key they're signed with"
www: "https://github.com/freebsd-x"
maintainer: "freebsd-x@users.noreply.github.com"
prefix: "/usr/local"
abi: "FreeBSD:*:*"
licenselogic: "single"
licenses: [ "MIT" ]
desc: "The package repository FreeBSD-X is updated from, for pkg and for the desktop's Package Updates."
EOF
printf '@owner root\n@group wheel\n@config %s\n%s\n' "$CONF" "$PUB" > "$work/plist"
mkdir -p "$OUT"
pkg create -M "$work/manifest" -p "$work/plist" -r "$root" -o "$OUT"
echo "$OUT/freebsd-x-updates-$VERSION.pkg"
