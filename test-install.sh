#!/bin/sh
# What install.sh restarts, and when it asks: with stand-ins for every command
# that would change the system. As a normal user, in a temporary folder.
#   packaging/test-install.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
w=$(mktemp -d -t fbx-install); trap 'rm -rf "$w"' EXIT
mkdir "$w/bin"; : > "$w/freebsd-x-1.pkg"
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$w/bin/$1"; chmod +x "$w/bin/$1"; }
stub id 'echo 0'
stub pkg 'case "$1" in query) case "$*" in *%dn*) ;; *"%v freebsd-x") cat "$W/old" 2>/dev/null ;; *) echo freebsd-x-1 ;; esac ;; *) echo "pkg $*" >> "$W/log" ;; esac'
stub sysrc 'case "$1" in -qn) echo YES ;; esac'
# The desktops: "pid user command" lines; they close when xsessiond stops.
stub pgrep 'case "$1" in *a*) ;; *) exit 1 ;; esac; awk "{print \$1}" "$W/ps"'
stub ps 'pid=; for a; do pid=$a; done
case "$*" in *=,*) echo "${*#*=}"; exit ;; esac   # (as the real one: the rest is a heading)
case "$*" in *user=*) grep "^$pid " "$W/ps" ;; *) grep "^$pid " "$W/ps" | cut -d" " -f3- ;; esac'
stub service 'echo "service $*" >> "$W/log"
[ "$*" = "xsessiond stop" ] && [ ! -e "$W/stuck" ] && : > "$W/ps"; exit 0'
stub daemon 'while [ "$1" != sh ]; do shift; done; echo detached >> "$W/log"; "$@"'
stub sleep ':'
# Boot environments: "name active mountpoint space created", tabs between.
stub df 'echo "Filesystem x"; case "$1:$(cat "$W/apart" 2>/dev/null)" in /usr/local:yes) echo other ;; *) echo root ;; esac'
stub bectl 'case "$1" in
check) [ -e "$W/bes" ] ;;
list) cat "$W/bes" ;;
create) echo "keep $2" >> "$W/log"; [ ! -e "$W/full" ] && printf "%s\t-\t-\t8K\t2026-12-25 10:00\n" "$2" >> "$W/bes" ;;
destroy) echo "drop $2" >> "$W/log"; grep -v "^$2	" "$W/bes" > "$W/bes.new"; mv "$W/bes.new" "$W/bes" ;;
esac'
be() { printf '%s\t%s\t-\t8K\t%s 10:00\n' "$1" "$2" "$3"; }
fails=0
check() {   # name, what the log must be after pkg's line
    got=$(grep -v '^pkg' "$w/log" | paste -sd, -) || true
    if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got '$got', want '$2'"; fails=1; fi
}
says() { grep -q -- "$2" "$w/out" && echo "ok   $1" || { echo "FAIL $1: no '$2' in:"; cat "$w/out"; fails=1; }; }
go() { : > "$w/log"; W=$w PATH="$w/bin:$PATH" sh "$here/install.sh" "$@" "$w/freebsd-x-1.pkg" > "$w/out" 2>&1 < /dev/null; }
ask() { # answer, at a terminal
    : > "$w/log"
    (command sleep 1; echo "$1"; command sleep 1) |
        W=$w PATH="$w/bin:$PATH" script -q "$w/out" sh "$here/install.sh" "$w/freebsd-x-1.pkg" > /dev/null 2>&1
}
all="service xsessiond stop,service xblued restart,service xsessiond start"
sam="99999991 sam /usr/local/bin/freebsdx --session"
kim="99999992 kim /usr/local/bin/freebsdx --session"

: > "$w/ps"; go; check "nothing running: restarted" "$all"
echo "99999990 xgreeter /usr/local/bin/freebsdx --sign-in-only" > "$w/ps"
go; check "only the sign-in screen: restarted without asking" "$all"
echo "$sam" > "$w/ps"
go; check "signed in, no terminal: left alone" ""; says "and says who" "signed in now: sam"
printf '%s\n%s\n' "$sam" "$kim" > "$w/ps"
ask n; check "answer no: left alone" ""; says "both are named" "kim sam"
ask ""; check "just Enter: left alone" ""
ask y; check "answer yes: restarted, on its own" "detached,$all"
echo "$sam" > "$w/ps"
go -r; check "-r: restarted without asking" "detached,$all"
echo "$sam" > "$w/ps"; : > "$w/stuck"
go -r; check "a desktop that won't close doesn't stop it" "detached,$all"
rm "$w/stuck"
echo "$sam" > "$w/ps"
go -n -r; check "-n: nothing changes" ""
echo "99999993 sam /usr/local/bin/freebsdx" > "$w/ps"
go -r; check "fbx-startx's desktop: left alone" ""; says "and says what to do" "fbx-stopx"
echo "99999994 sam /x/out/freebsdx --headless" > "$w/ps"
go; check "a test run doesn't count" "$all"

# The system as it was, kept before the package goes in.
: > "$w/ps"
echo 0.9 > "$w/old"
go; check "not on ZFS: nothing kept" "$all"
{ be default NR 2023-11-23; be 15.1-RELEASE-p1_2026-08-15 - 2026-08-15; } > "$w/bes"
go; check "kept, before anything else" "keep freebsdx-0.9,$all"; says "and says its name" "To go back: freebsdx-0.9"
[ "$(head -1 "$w/log")" = "keep freebsdx-0.9" ] && echo "ok   first of all" || { echo "FAIL first of all"; fails=1; }
go; check "the same version again: kept already" "$all"
{ be freebsdx-0.6 - 2026-12-01; be freebsdx-0.7 R 2026-12-02; be freebsdx-0.8 - 2026-12-03; be freebsdx-0.5 - 2026-11-30
  be freebsdx-mine - 2026-01-01; } >> "$w/bes"
echo 1.0 > "$w/old"
go; check "the newest three stay; others' and the next start's too" "keep freebsdx-1.0,drop freebsdx-0.6,drop freebsdx-0.5,$all"
echo 1.1 > "$w/old"; : > "$w/full"
go; check "no room: installed all the same" "keep freebsdx-1.1,$all"; says "with a warning" "no way back"
rm "$w/full"
go -n; check "-n: nothing kept or dropped" ""
echo yes > "$w/apart"
go; check "/usr/local elsewhere: no use, not made" "$all"

[ $fails -eq 0 ] && echo "PASS" || { echo "FAILED"; exit 1; }
