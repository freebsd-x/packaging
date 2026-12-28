#!/bin/sh
# packaging/test-shares.sh: freebsd-x-shares in a clean system, as someone installs it.
#
# Run as root. The system is a jail of its own, made for this from FreeBSD's signed packages
# in a new folder, with no network but itself, and taken away at the end (also when
# something fails). Nothing is installed on this computer, and none of its settings change.
#
#   sudo packaging/test-shares.sh [-k] pkgdir testdir
#
#   pkgdir   holds freebsd-x-shares-<version>.pkg and the freebsd-x-<version>.pkg it's for
#            (a cache folder in it, of packages fetched before, saves fetching them again:
#            pkg checks each against the signed catalogue all the same)
#   testdir  the build folder with xserver_share_ops_test, and what drives it is taken from its source
#   -k       keep the folder, to look into (the jail is stopped all the same)
#
# What's looked at: pkg installs it with what it needs and finds nothing missing; the
# program opens a real Samba share, there, as an ordinary user; and it's removed whole.

set -eu
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

die() { echo "test-shares: $*" >&2; exit 1; }
KEEP=0
while getopts k opt; do case $opt in k) KEEP=1 ;; *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;; esac; done
shift $((OPTIND - 1))
[ $# -eq 2 ] || { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2; }
[ "$(id -u)" -eq 0 ] || die "run as root (it makes a jail)"
PKGS=$(cd "$1" && pwd); OUT=$(cd "$2" && pwd)
one() { # the newest package of that name
    ls -t "$PKGS/$1"-[0-9]*.pkg 2>/dev/null | head -1
}
shares=$(one freebsd-x-shares); desktop=$(one freebsd-x)
[ -n "$shares" ] || die "no freebsd-x-shares package in $PKGS"
[ -n "$desktop" ] || die "no freebsd-x package in $PKGS"
[ -x "$OUT/xserver_share_ops_test" ] || die "no xserver_share_ops_test in $OUT"
SRC=$(sed -n 's/.*"source": *"\([^"]*\)".*/\1/p' "$OUT/meson-info/meson-info.json" | head -1)   # (on one line or many)
[ -n "$SRC" ] || die "$OUT doesn't say where its source is"
driver="$SRC/core/xserver/tests/smb/real_share.py"
[ -f "$driver" ] || die "no $driver"

J=$(mktemp -d /var/tmp/fbx-shares.XXXXXX)
R="$J/root"; NAME="fbxshares$$"
# What pkg reads and keeps is in the clean system, and found by the same path from here and there.
IN="$R$J"
mkdir -p "$R" "$IN/repo" "$IN/cache" "$IN/conf"
ln -s "$IN/repo" "$J/repo"
hints() { stat -f '%m %z' /var/run/ld-elf.so.hints; }
hints_before=$(hints)
finish() {
    r=$?
    trap - EXIT INT TERM
    jail -r "$NAME" >/dev/null 2>&1 || :
    if mount -p | awk '{print $2}' | grep -qx "$R/dev"; then umount "$R/dev" || :; fi
    # (Never through a mount: a /dev still there, and the folder is left.)
    if mount -p | awk '{print $2}' | grep -q "^$J/"; then
        echo "test-shares: something is still mounted in $J: left as it is" >&2
    elif [ "$KEEP" -eq 1 ]; then echo "=> kept: $J"
    else chflags -R 0 "$R" 2>/dev/null || :; rm -rfx "$J"
    fi
    [ "$r" -eq 0 ] && echo "test-shares: all passed" || echo "test-shares: FAILED" >&2
    exit "$r"
}
trap finish EXIT
trap 'exit 130' INT TERM

# ── The clean system ──────────────────────────────────────────────────────────
echo "=> a clean system in $J"
mkdir -p "$R/usr/share"
cp -R /usr/share/keys "$R/usr/share/keys"        # (what the packages are checked with)
cp /etc/pkg/FreeBSD.conf "$IN/conf/"
cp "$shares" "$desktop" "$IN/repo/"
pkg repo -q "$IN/repo"
if [ -d "$PKGS/cache" ]; then cp -R "$PKGS/cache/." "$IN/cache/"; fi
cat > "$IN/conf/ours.conf" <<EOF
FreeBSD-base: { enabled: yes }
FreeBSD-ports-kmods: { enabled: no }
ours: { url: "file://$J/repo", enabled: yes, priority: 10 }
EOF
# From out here pkg only fetches and unpacks. With -r, the packages' own scripts would run on
# this computer, not in there: they're run in the jail, which has no network (hence -U: what
# it needs has been fetched).
p() { pkg -r "$R" -R "$IN/conf" -o ASSUME_ALWAYS_YES=yes -o RUN_SCRIPTS=no -o PKG_CACHEDIR="$IN/cache" "$@"; }
inside() { pkg -j "$NAME" -R "$J/conf" -o ASSUME_ALWAYS_YES=yes -o PKG_CACHEDIR="$J/cache" "$@"; }
p update -q
p install -q -r FreeBSD-base FreeBSD-set-minimal-jail
mkdir -p "$R/dev" "$R/tmp"
chmod 1777 "$R/tmp"
jail -c name="$NAME" path="$R" host.hostname="$NAME" vnet persist mount.devfs devfs_ruleset=4 \
    allow.chflags >/dev/null        # (some of the base system's files are marked as not to be changed)
ifconfig -j "$NAME" lo0 inet 127.0.0.1/8 up
# What the base system's scripts would have made, and it starting up.
jexec "$NAME" pwd_mkdb -p /etc/master.passwd
jexec "$NAME" cap_mkdb /etc/login.conf
jexec "$NAME" service ldconfig onestart >/dev/null

# ── Installed as anyone would ─────────────────────────────────────────────────
echo "=> pkg install freebsd-x-shares, and what it needs (some 840 MB: a while)"
p install -q -F freebsd-x-shares
inside install -q -U freebsd-x-shares
inside info -e freebsd-x samba424 || die "it didn't bring what it needs"
[ -x "$R/usr/local/bin/xsmb" ] || die "no xsmb where the desktop looks for it"
missing=$(inside check -dna 2>&1) || die "something's missing: $missing"
inside check -sq freebsd-x-shares || die "its files aren't as packaged"
echo "ok   installed; nothing missing"

# ── A real share, opened by the installed program ─────────────────────────────
mkdir "$R/fbxtest"
cp "$OUT/xserver_share_ops_test" "$driver" "$R/fbxtest/"
# (The test's own library: not the installed program's, whose libraries are looked at first.)
for l in $(ldd "$OUT/xserver_share_ops_test" | awk '$3 ~ /libgtest/ {print $3}'); do cp "$l" "$R/fbxtest/"; done
chmod -R a+rX "$R/fbxtest"
jexec "$NAME" pw useradd tester -m -s /bin/sh
lost=$(jexec "$NAME" ldd /usr/local/bin/xsmb | grep "not found") && die "xsmb's libraries are missing: $lost"
python=$(ls "$R"/usr/local/bin/python3.* 2>/dev/null | grep -E 'python3\.[0-9]+$' | head -1)
[ -n "$python" ] || die "no Python there (Samba's package brings it)"
echo "=> a Samba share there, opened with the installed xsmb"
r=0
jexec -l -U tester "$NAME" /usr/bin/env LD_LIBRARY_PATH=/fbxtest "/usr/local/bin/${python##*/}" -B /fbxtest/real_share.py /fbxtest/xserver_share_ops_test /usr/local/bin/xsmb || r=$?
[ "$r" -ne 77 ] || die "the share test was skipped"
[ "$r" -eq 0 ] || die "the share test failed ($r)"
echo "ok   the share"

# ── And gone again ────────────────────────────────────────────────────────────
inside delete -q freebsd-x-shares
[ ! -e "$R/usr/local/bin/xsmb" ] || die "xsmb is still there"
[ -z "$(ls -d "$R"/usr/local/share/licenses/freebsd-x-shares-* 2>/dev/null)" ] || die "its licence folder is still there"
inside info -e freebsd-x || die "the desktop went with it"
missing=$(inside check -dna 2>&1) || die "something's missing after: $missing"
echo "ok   removed; the desktop is as it was"
[ "$(hints)" = "$hints_before" ] || die "this computer's own library list was made again: something ran out here"
