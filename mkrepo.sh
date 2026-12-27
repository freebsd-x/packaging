#!/bin/sh
# Build a signed pkg(8) repository from the packages in dist/, so machines
# install and upgrade FreeBSD-X with pkg, like any other software.
#
#   packaging/mkrepo.sh -k KEY [-o DIR] [PKG ...]
#
#   -k KEY  the repository's RSA private key (PEM). Keep it off the machine
#           that serves the repository. Make one with:
#             openssl genrsa -out freebsd-x-repo.key 4096
#             openssl rsa -in freebsd-x-repo.key -pubout -out freebsd-x-repo.pub
#   -o DIR  where the repository goes (default dist/repo). Copy DIR as it is
#           to the web server; its URL is what FreeBSD-X.conf names.
#   PKG     the packages to put in (default: the newest of each in dist/).
#
# The result:
#   DIR/<ABI>/latest/All/*.pkg, the packages
#   DIR/<ABI>/latest/{meta.conf,packagesite.pkg,data.pkg}, the signed index
#   DIR/FreeBSD-X.conf, the repository's pkg configuration (fill in its URL)
# <ABI> is this machine's (pkg config abi), e.g. FreeBSD:15:amd64.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
key=""; out="$here/dist/repo"
while getopts k:o: o; do
    case $o in
    k) key=$OPTARG ;;
    o) out=$OPTARG ;;
    *) sed -n '2,20p' "$0" >&2; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
[ -n "$key" ] || { echo "mkrepo: -k KEY is required (see the top of this script)" >&2; exit 2; }
[ -r "$key" ] || { echo "mkrepo: can't read $key" >&2; exit 1; }

if [ $# -eq 0 ]; then
    # The newest of each package: freebsd-x, freebsd-x-dbg, freebsd-x-kmod, freebsd-x-shares.
    set --
    for name in freebsd-x freebsd-x-dbg freebsd-x-kmod freebsd-x-shares; do
        newest=$(ls -t "$here"/dist/"$name"-[0-9]*.pkg 2>/dev/null | head -1)
        [ -n "$newest" ] && set -- "$@" "$newest"
    done
    [ $# -gt 0 ] || { echo "mkrepo: no packages in $here/dist (run mkpkg.sh)" >&2; exit 1; }
fi

abi=$(pkg config abi)
dir="$out/$abi/latest"
rm -rf "$dir"
mkdir -p "$dir/All"
for p in "$@"; do
    cp "$p" "$dir/All/"
    echo "  $(basename "$p")"
done

pkg repo -q "$dir" "$key"

cat > "$out/FreeBSD-X.conf" <<CONF
# FreeBSD-X's package repository. Put this file in /usr/local/etc/pkg/repos/
# and the repository's public key at /usr/local/etc/ssl/freebsd-x-repo.pub;
# then: pkg update && pkg install freebsd-x
FreeBSD-X: {
  url: "REPO_URL/\${ABI}/latest",
  signature_type: "pubkey",
  pubkey: "/usr/local/etc/ssl/freebsd-x-repo.pub",
  enabled: yes
}
CONF
echo "Repository: $dir"
echo "Its pkg configuration: $out/FreeBSD-X.conf (set REPO_URL to where DIR is served)"
