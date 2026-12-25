#!/bin/sh
# packaging/ports/plist.sh — the desktop port's pkg-plist, from a built package.
#
#   packaging/ports/plist.sh PKG       rewrite it from mkpkg.sh's package
#   packaging/ports/plist.sh -c PKG    only say where they differ (1 if they do)
#
# The port installs what meson installs and packages what pkg-plist lists: a new
# file that isn't listed is left out of the package, and nobody is told.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
LIST="$HERE/x11-wm/freebsd-x/pkg-plist"
CHECK=0
[ "${1:-}" != -c ] || { CHECK=1; shift; }
[ -f "${1:-}" ] || { echo "usage: plist.sh [-c] PKG" >&2; exit 2; }

new="$(mktemp)"
trap 'rm -f "$new"' EXIT
pkg query -F "$1" '%Fp' | sed 's|^/usr/local/||' | LC_ALL=C sort > "$new"
[ -s "$new" ] || { echo "plist: $1 has no files" >&2; exit 2; }
# Folders with an owner or mode of their own aren't files: kept as they are.
grep '^@' "$LIST" >> "$new" || true

if [ "$CHECK" -eq 0 ]; then
    cat "$new" > "$LIST"
    echo "=> x11-wm/freebsd-x/pkg-plist: $(grep -vc '^@' "$LIST") files"
elif ! LC_ALL=C diff "$LIST" "$new" > /dev/null; then
    echo "note: the port's file list is not this package's (ports/plist.sh PKG rewrites it):"
    LC_ALL=C diff "$LIST" "$new" | sed -n -e 's/^>/   not listed:/p' -e 's/^</   not in the package:/p' | head -20
    exit 1
fi
