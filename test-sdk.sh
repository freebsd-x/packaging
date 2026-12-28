#!/bin/sh
# Someone outside with nothing but the package: makes the starter apps with `xpkg new`,
# builds them against the package's headers and library, and starts them on its desktop
# without a screen. As a normal user, in a temporary folder; the installed system isn't
# touched, and nothing is read from the source tree.
#   packaging/test-sdk.sh freebsd-x-VERSION.pkg
set -eu
pkg=${1:?which package?}
[ -f "$pkg" ] || { echo "no such package: $pkg" >&2; exit 2; }
w=$(mktemp -d /tmp/fbx-sdk.XXXXXX)
desktop='' app=''
end() {
    for p in $app $desktop; do kill "$p" 2>/dev/null || true; done
    wait 2>/dev/null || true
    [ -n "${KEEP:-}" ] && echo "kept: $w" || rm -rf "$w"
}
trap end EXIT
trap 'exit 1' INT TERM
fail() { echo "FAIL $1" >&2; [ -f "${2:-}" ] && tail -25 "$2" >&2; exit 1; }

mkdir -p "$w/root" "$w/pc" "$w/home/.config/freebsd-x" "$w/run"
chmod 700 "$w/run"
tar -xf "$pkg" -C "$w/root" 2>/dev/null || tar -xPf "$pkg" -C "$w/root" -s '|^/||'
u=$w/root/usr/local
[ -x "$u/bin/xpkg" ] && [ -f "$u/libdata/pkgconfig/fbx-ui.pc" ] || fail "the package has no SDK"
# (Installed, the prefix is /usr/local; here it's where the package was unpacked.)
for f in "$u"/libdata/pkgconfig/fbx-*.pc; do sed "s|^prefix=.*|prefix=$u|" "$f" > "$w/pc/${f##*/}"; done
echo "welcome.done=1" > "$w/home/.config/freebsd-x/config"

# Nothing of the caller's session: no display, no socket, no log of a live desktop.
clean() {
    env -i HOME="$w/home" USER="${USER:-nobody}" LANG=C.UTF-8 PATH="$u/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
        LD_LIBRARY_PATH="$u/lib" PKG_CONFIG_PATH="$w/pc" XDG_RUNTIME_DIR="$w/run" XBUS_SOCKET="$w/x.sock" \
        XSESSIOND_SOCK="$w/run/none" XBLUED_SOCK="$w/run/none" FBX_NO_AUDIO=1 FBX_NO_SYSLOG=1 FBX_NEARBY=none \
        FREEBSDX_SHADER_DIR="$u/share/freebsdx/freebsdx.p" "$@"
}
cd "$w"

build() {   # Name folder [--canvas, --game or --3d]
    clean xpkg new "$1" ${3:-} > "$w/$1.txt" 2>&1 || fail "xpkg new $1" "$w/$1.txt"
    [ -f "$w/$2/meson.build" ] || fail "xpkg new $1 made no $2" "$w/$1.txt"
    { cd "$w/$2" && clean meson setup build && clean ninja -C build -j2; } >> "$w/$1.txt" 2>&1 || fail "$1 doesn't build" "$w/$1.txt"
    cd "$w"
    [ -x "$2/build/$2" ] || fail "$1's program isn't there" "$w/$1.txt"
    # The library it was built with is the package's, and it's asked for by its versioned name.
    readelf -d "$2/build/$2" | grep -q 'NEEDED.*libfbx-ui\.so\.[0-9]' || fail "$1 doesn't ask for a version of the library"
    ! grep -q 'warning:' "$w/$1.txt" || fail "$1 builds with warnings" "$w/$1.txt"
    echo "ok   $1 is made and builds"
}
build Timer timer & a=$!
build Pad pad --canvas & b=$!
bad=0
wait $a || bad=1
wait $b || bad=1
build Catch catch --game & a=$!
build Robot robot --3d & b=$!
wait $a || bad=1
wait $b || bad=1
[ $bad = 0 ] || exit 1

# The example apps Code offers, each from the copy the package brings, two at a time.
sdk=$u/share/freebsdx/sdk
examples=$(sed -n 's/^\(examples\/[^|]*\)|.*/\1/p' "$sdk/examples/list.txt" 2>/dev/null)
[ -n "$examples" ] || fail "the package has no list of examples"
example() {
    n=${1##*/}
    cp -R "$sdk/$1" "$w/$n" && [ -x "$w/$n/bundle.sh" ] || fail "$n isn't whole"
    { cd "$w/$n" && clean meson setup build && clean ninja -C build -j2; } > "$w/$n.txt" 2>&1 || fail "$n doesn't build" "$w/$n.txt"
    ! grep -q 'warning:' "$w/$n.txt" || fail "$n builds with warnings" "$w/$n.txt"
    cd "$w"; echo "ok   $n builds"
}
names='' waiting=''
for e in $examples; do
    names="$names ${e##*/}"
    example "$e" & waiting="$waiting $!"
    set -- $waiting
    if [ $# = 2 ]; then
        for p; do wait "$p" || bad=1; done
        waiting=''
    fi
done
for p in $waiting; do wait "$p" || bad=1; done
[ $bad = 0 ] || exit 1

clean freebsdx --headless > "$w/desktop.txt" 2>&1 & desktop=$!
i=0
while [ ! -S "$w/x.sock" ]; do
    i=$((i + 1)); [ $i -lt 60 ] && kill -0 $desktop 2>/dev/null || fail "the desktop didn't start" "$w/desktop.txt"
    sleep 0.5
done
sleep 1
for n in timer pad catch robot $names; do
    clean "$w/$n/build/$n" > "$w/$n-run.txt" 2>&1 & app=$!
    i=0
    until grep -q 'Painting frame' "$w/$n-run.txt"; do
        i=$((i + 1)); [ $i -lt 60 ] && kill -0 $app 2>/dev/null || fail "$n didn't draw" "$w/$n-run.txt"
        sleep 0.5
    done
    sleep 2
    kill -0 $app 2>/dev/null || fail "$n ended by itself" "$w/$n-run.txt"
    echo "ok   $n opens and draws"
    kill $app; wait $app 2>/dev/null || true; app=''
done

# As a bundle: installed for this person, listed, removed.
cd "$w/timer" && clean ./bundle.sh > "$w/bundle.txt" 2>&1 || fail "the bundle doesn't install" "$w/bundle.txt"
clean xpkg list 2>&1 | grep -qi timer || fail "it isn't listed" "$w/bundle.txt"
echo "ok   it installs as an app"
echo "PASS"
