#!/bin/sh
# packaging/install.sh — install, upgrade or remove FreeBSD-X (run as root).
#
#   install.sh [-n] [-r] [package.pkg ...]   install or upgrade
#   install.sh -u [-n]                  uninstall
#
#   package.pkg  made by mkpkg.sh (default: the newest freebsd-x-*.pkg in
#                packaging/dist). Give freebsd-x-dbg-*.pkg too for debug info,
#                and freebsd-x-kmod-*.pkg (mkkmod.sh) for the xdrm driver.
#   -n           show what would be done; change nothing
#   -r           restart the desktop afterwards without asking
#   -u           remove FreeBSD-X (all three packages) and its rc.conf settings
#
# Install: pkg add the package (pkg tracks every file; what it
# needs is installed from FreeBSD's packages first), enable xsessiond and xblued in rc.conf, allow only the
# installed compositor to use them, and restart them: the sign-in screen comes
# back as the new version, with no reboot. If someone is signed in, it asks
# first, because their desktop closes; the answer is no unless you say yes.
# A desktop started with startx is left alone: stop it and run the printed
# command.
#
# Before anything changes, the system as it is is kept as a ZFS boot environment,
# freebsdx-<installed version>: choose it in the boot menu ("Boot Environment")
# to go back. The newest three are kept. Personal files are not part of it.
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
RESTART=0
while getopts nru opt; do
    case $opt in
        n) DRY=1 ;;
        r) RESTART=1 ;;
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

# The desktops on the screen, "pid user kind" a line: kind is person (signed
# in), signin (the sign-in screen) or startx (by hand, or a build folder's).
# pgrep -a: also the one this runs inside, in its Terminal. Test runs
# (--headless, --virtual) never have the screen and don't count.
desktops() {
    for pid in $(pgrep -ax freebsdx 2>/dev/null); do
        ps -ww -o pid= -o user= -o command= -p "$pid" 2>/dev/null
    done | awk '
        / --(headless|virtual)( |$)/ { next }
        / --sign-in-only( |$)/       { print $1, $2, "signin"; next }
        / --session( |$)/            { print $1, $2, "person"; next }
                                     { print $1, $2, "startx" }'
}
desktop_running() { [ -n "$(desktops)" ]; }

# Stop the services, wait until every desktop has let go of the screen (the
# next one couldn't have it), and start them again. A script of its own: run
# from the desktop's Terminal, it must outlive that desktop.
restart_script() {
    cat <<'EOS'
live() {
    for pid in $(pgrep -ax freebsdx); do
        ps -ww -o command= -p "$pid" | grep -qE -- ' --(session|sign-in-only)( |$)' && echo "$pid"
    done
}
service xsessiond stop
i=0
while [ -n "$(live)" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
stuck=$(live)
if [ -n "$stuck" ]; then
    echo "a desktop did not close in 10 s; ending it"
    # Where each stood, into the system log (the kernel's side too: a display waking, or the
    # VT given back, was where 2026-12-30's waited, and the desktop's own log had ended).
    for pid in $stuck; do
        echo "where $pid stood:"
        procstat -kk "$pid" 2>&1 | head -40
    done
    kill -KILL $stuck
    sleep 1
fi
service xblued restart
service xsessiond start
EOS
}
installed() { pkg info -e "$1" 2>/dev/null; }

# ── Uninstall ─────────────────────────────────────────────────────────────────
if [ "$UNINSTALL" -eq 1 ]; then
    [ $# -eq 0 ] || die "-u takes no package"
    desktop_running && die "a desktop is running; stop it first (stopx)"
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

# A way back, as the desktop's own updates make (freebsdx-update). Nothing here
# stops an install: a full disk mustn't keep a fix out.
# The desktop has to be in it: /usr/local can be a dataset of its own.
restore_point() {
    old=$(pkg query %v "$NAME" 2>/dev/null) && [ -n "$old" ] || return 0
    bectl check >/dev/null 2>&1 || return 0                      # not on ZFS
    [ "$(df / | awk 'NR==2 { print $1 }')" = "$(df "$PREFIX" | awk 'NR==2 { print $1 }')" ] || return 0
    be="freebsdx-$old"
    if bectl list -H 2>/dev/null | cut -f1 | grep -qxF "$be"; then
        echo "=> To go back: $be, in the boot menu (kept already)"
        return 0
    fi
    if run bectl create "$be"; then
        [ "$DRY" -eq 1 ] || echo "=> To go back: $be, in the boot menu"
    else
        echo "=> Warning: the system as it is could not be kept (bectl create): no way back" >&2
        return 0
    fi
    # Only ones named so, and never the one in use or chosen for the next start.
    bectl list -H 2>/dev/null |
        awk -F '\t' '$1 ~ /^freebsdx-[0-9][0-9.]*$/ && $2 == "-" { print $NF "\t" $1 }' |
        sort -r | tail -n +4 | cut -f2 |
        while read -r be; do run bectl destroy "$be" || true; done
}
restore_point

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

people=$(desktops | awk '$3 == "person" { print $2 }' | sort -u | paste -sd ' ' -)
if desktops | grep -q ' startx$'; then
    echo
    echo "=> A desktop is running, so the services were not restarted. Stop it"
    echo "   (stopx), then, as root:"
    echo "     service xsessiond restart && service xblued restart"
    echo "   and start the installed desktop as your user: startx"
    exit 0
fi

if [ -n "$people" ] && [ "$RESTART" -eq 0 ]; then
    answer=
    if [ -t 0 ] && [ "$DRY" -eq 0 ]; then
        echo
        echo "=> Installed. The new version starts when the desktop restarts."
        echo "   Signed in now: $people. Their programs close, and anything not"
        echo "   saved is lost."
        printf "   Restart the desktop now? [y/N] "
        read -r answer || true
    fi
    case $answer in
        [yY]|[yY][eE][sS]) ;;
        *)
            echo
            echo "=> Installed, not restarted: signed in now: $people."
            echo "   When their work is saved, restart the computer, or run this again"
            echo "   with -r: sudo $HERE/install.sh -r"
            exit 0 ;;
    esac
fi

echo
if [ "$DRY" -eq 1 ]; then
    echo "+ restart xsessiond and xblued${people:+, closing the desktop of: $people}"
elif [ -n "$people" ]; then
    echo "=> Restarting the desktop. The sign-in screen comes back in a few seconds."
    # Its own session, so closing this Terminal doesn't end it; to the system log.
    daemon -f -S -T freebsdx-install sh -c "$(restart_script)"
else
    sh -c "$(restart_script)"
    echo "=> Installed and restarted."
    [ "$(sysrc -qn xsessiond_desktop 2>/dev/null)" = YES ] ||
        echo "   Start the desktop as your user, on a console: startx"
fi
