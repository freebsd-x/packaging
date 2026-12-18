#!/bin/sh
# packaging/install.sh — install, upgrade or remove FreeBSD-X (run as root).
#
#   install.sh [-n] [package.pkg ...]   install or upgrade
#   install.sh -u [-n]                  uninstall
#
#   package.pkg  made by mkpkg.sh (default: the newest freebsd-x-*.pkg in
#                packaging/dist). Give freebsd-x-dbg-*.pkg too for debug info,
#                and freebsd-x-kmod-*.pkg (mkkmod.sh) for the xdrm driver.
#   -n           show what would be done; change nothing
#   -u           remove FreeBSD-X (all three packages) and its rc.conf settings
#
# Install: pkg add the package (pkg tracks every file; what it
# needs is installed from FreeBSD's packages first), enable xsessiond and xblued in rc.conf, allow only the
# installed compositor to use them, and restart them. The services are left
# alone while a desktop is running (it is using them): stop the desktop and
# run the printed command.
#
# The kmod package only puts the xdrm modules in /boot/modules: nothing is
# loaded and no boot setting changes. It is refused unless it was built for
# the running kernel.
#
# Build the package first, as your own user:  packaging/mkpkg.sh

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
PREFIX=/usr/local
NAME=freebsd-x
COMPOSITOR="$PREFIX/bin/freebsdx"
SERVICES="xsessiond xblued"

DRY=0
UNINSTALL=0
while getopts nu opt; do
    case $opt in
        n) DRY=1 ;;
        u) UNINSTALL=1 ;;
        *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;;
    esac
done
shift $((OPTIND - 1))

die() { echo "install: $*" >&2; exit 1; }
run() {
    echo "+ $*"
    [ "$DRY" -eq 1 ] || "$@"
}

[ "$DRY" -eq 1 ] || [ "$(id -u)" -eq 0 ] || die "must run as root (sudo $0 $*)"

desktop_running() { pgrep -x freebsdx >/dev/null 2>&1; }
installed() { pkg info -e "$1" 2>/dev/null; }

# ── Uninstall ─────────────────────────────────────────────────────────────────
if [ "$UNINSTALL" -eq 1 ]; then
    [ $# -eq 0 ] || die "-u takes no package"
    desktop_running && die "a desktop is running; stop it first (fbx-stopx)"
    for svc in $SERVICES; do
        if [ -x "$PREFIX/etc/rc.d/$svc" ]; then
            run service "$svc" onestop || true
        fi
    done
    run sysrc -x xsessiond_enable xsessiond_compositor xblued_enable xblued_compositor || true
    for p in "$NAME-dbg" "$NAME" "$NAME-kmod"; do
        if installed "$p"; then run pkg delete -y "$p"; fi
    done
    echo "=> FreeBSD-X removed. Bluetooth pairings, if any, stay in /var/db/xblued."
    if grep -qs xdrm /etc/rc.conf /etc/rc.conf.d/kld /boot/loader.conf /boot/loader.conf.d/*; then
        echo "   Boot settings still name xdrm (kld_list or loader.conf); the next boot"
        echo "   falls back to the text console until you change them."
    fi
    exit 0
fi

# ── Install / upgrade ─────────────────────────────────────────────────────────
if [ $# -eq 0 ]; then
    newest=$(ls -t "$HERE"/dist/"$NAME"-[0-9]*.pkg 2>/dev/null | head -1 || true)
    [ -n "$newest" ] || die "no package in $HERE/dist; build one first (as your user): $HERE/mkpkg.sh"
    set -- "$newest"
fi
DESKTOP=0
for f in "$@"; do
    [ -r "$f" ] || die "cannot read $f"
    n=$(pkg query -F "$f" '%n-%v' 2>/dev/null) && [ -n "$n" ] || die "$f is not a package"
    case ${n%-*} in
        "$NAME") DESKTOP=1 ;;
        "$NAME-dbg") ;;
        "$NAME-kmod")
            # Kernel modules work only with the kernel they were built for.
            want=$(pkg query -F "$f" '%At=%Av' | sed -n 's/^FreeBSD_version=//p')
            [ "$want" = "$(uname -K)" ] ||
                die "$f is for kernel $want, this one is $(uname -K); rebuild it (mkkmod.sh)"
            ;;
        *) die "$f is ${n%-*}, not $NAME" ;;
    esac
    echo "=> $n"
done

# Names this seat daemon has had before (fbx-seatd → fbx-sessiond → xsessiond).
[ "$DESKTOP" -eq 0 ] || for old in fbx-seatd fbx-sessiond; do
    if [ -e "$PREFIX/etc/rc.d/$old" ] || [ -e "$PREFIX/bin/$old" ]; then
        run service "$old" onestop || true
        run sysrc -x "fbx_${old#fbx-}_enable" || true
        run rm -f "$PREFIX/bin/$old" "$PREFIX/etc/rc.d/$old"
    fi
done

# What they need and this computer hasn't (fonts, libraries): from FreeBSD's packages. pkg
# add only takes those from the packages' own folder, and refuses without them.
need=
for f in "$@"; do
    for d in $(pkg query -F "$f" '%dn'); do
        case "$d" in "$NAME"|"$NAME"-*) continue ;; esac
        installed "$d" || case " $need " in *" $d "*) ;; *) need="$need $d" ;; esac
    done
done
# shellcheck disable=SC2086  # names, one word each
[ -z "$need" ] || run pkg install -y -A $need

# One pkg add for all of them: it takes a dependency (freebsd-x for -dbg) from
# the same folder if it is there. -f replaces an installed version, same or not.
run pkg add -f "$@"

if [ "$DESKTOP" -eq 0 ]; then
    echo "=> Installed."
    exit 0
fi

# Only the installed, root-owned compositor may use the root daemons: a
# compositor in a user-writable build folder could be swapped for anything.
run sysrc xsessiond_enable=YES xsessiond_compositor="$COMPOSITOR"
run sysrc xblued_enable=YES xblued_compositor="$COMPOSITOR"

if desktop_running; then
    echo
    echo "=> A desktop is running, so the services were not restarted. Stop it"
    echo "   (fbx-stopx), then, as root:"
    echo "     service xsessiond restart && service xblued restart"
    echo "   and start the installed desktop as your user: fbx-startx"
else
    for svc in $SERVICES; do
        run service "$svc" restart
    done
    echo
    echo "=> Installed. Start the desktop as your user, on a console: fbx-startx"
fi
