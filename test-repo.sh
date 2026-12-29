#!/bin/sh
# Publish, install and upgrade from a signed repository, then refuse one signed by
# another key; then the same with what the desktop's Update runs (freebsdx-update),
# and the cases it must refuse. As a normal user, in a temporary folder; the system isn't touched.
#   packaging/test-repo.sh
set -eu
updater=${UPDATER:-$(cd "$(dirname "$0")" && pwd)/../core/xserver/daemons/xsessiond/freebsdx-update}
mkrepo=${MKREPO:-$(cd "$(dirname "$0")" && pwd)/mkrepo.sh}
w=$(mktemp -d -t fbx-repo); trap 'rm -rf "$w"' EXIT
mkdir -p "$w/st/usr/local/share/fbx" "$w/repos" "$w/db" "$w/cache" "$w/root" "$w/dist"
for k in good other; do openssl genrsa -out "$w/$k.key" 2048 2>/dev/null; done
openssl rsa -in "$w/good.key" -pubout -out "$w/good.pub" 2>/dev/null
publish() {   # version key [line for the manifest]
    echo "$1" > "$w/st/usr/local/share/fbx/version"
    cat > "$w/manifest" <<M
name: "freebsd-x"
version: "$1"
origin: "x11-wm/freebsd-x"
comment: "stand-in"
www: "https://github.com/freebsd-x"
maintainer: "freebsd-x@users.noreply.github.com"
prefix: "/usr/local"
abi: "$(pkg config abi)"
desc: "stand-in"
${3:-}
M
    { echo /usr/local/share/fbx/version; echo "${extra:-}"; } | grep . > "$w/plist"
    pkg create -M "$w/manifest" -p "$w/plist" -r "$w/st" -o "$w/dist"
    sh "$mkrepo" -k "$w/$2.key" -o "$w/repo" "$w/dist/freebsd-x-$1.pkg" >/dev/null
}
p() {
    pkg -o REPOS_DIR="$w/repos" -o PKG_DBDIR="$w/db" -o PKG_CACHEDIR="$w/cache" \
        -o INSTALL_AS_USER=yes -o RUN_SCRIPTS=no -r "$w/root" "$@" >"$w/log" 2>&1 || true
}
expect() {   # what version
    have=$(cat "$w/root/usr/local/share/fbx/version" 2>/dev/null || echo none)
    [ "$have" = "$2" ] || { echo "FAIL $1: have $have, not $2" >&2; cat "$w/log" >&2; exit 1; }
    echo "ok   $1"
}
publish 1.0.1 good
sed "s|REPO_URL|file://$w/repo|; s|\"/usr/local/etc/ssl/freebsd-x-repo.pub\"|\"$w/good.pub\"|" \
    "$w/repo/FreeBSD-X.conf" > "$w/repos/FreeBSD-X.conf"
p update -f; p install -y freebsd-x; expect "install" 1.0.1
publish 1.0.2 good;  p update -f; p upgrade -y freebsd-x; expect "upgrade" 1.0.2
publish 1.0.3 other; p update -f; p upgrade -y freebsd-x; expect "another key is refused" 1.0.2
publish 1.0.3 good;  p update -f; p upgrade -y freebsd-x; expect "and the right key works again" 1.0.3

# The desktop's updater, with this pkg database and a bectl that only takes notes.
cat > "$w/pkg" <<P
#!/bin/sh
exec pkg -o REPOS_DIR=$w/repos -o PKG_DBDIR=$w/db -o PKG_CACHEDIR=$w/cache -o INSTALL_AS_USER=yes -o RUN_SCRIPTS=no -r $w/root "\$@"
P
cat > "$w/bectl" <<B
#!/bin/sh
echo "\$*" >> $w/be.log
case \$1 in
list) cat $w/be.list 2>/dev/null ;;
create) [ ! -e $w/be.full ] || exit 1; printf '%s\t-\t-\t1M\t2026-12-%02d 10:00\n' "\$2" "\$(grep -c create $w/be.log)" >> $w/be.list ;;
destroy) grep -v "^\$2	" $w/be.list > $w/be.l2; mv $w/be.l2 $w/be.list ;;
esac
B
chmod +x "$w/pkg" "$w/bectl"
update() {   # check|install  state  [words of the note]
    FBX_UPDATE_PKG="$w/pkg" FBX_UPDATE_BECTL="$w/bectl" FBX_UPDATE_STATUS="$w/status" FBX_UPDATE_LOG="$w/log" \
        sh "$updater" "$1" || true
    grep -qx "state=$2" "$w/status" && grep -q "note=.*${3:-}" "$w/status" ||
        { echo "FAIL $1: not $2 ${3:-}" >&2; cat "$w/status" "$w/log" >&2; exit 1; }
}
bes() { cut -f1 "$w/be.list" 2>/dev/null | tr '\n' ' '; }
same() { [ "$2" = "$3" ] || { echo "FAIL $1: $2, not $3" >&2; exit 1; }; echo "ok   $1"; }

update check current; echo "ok   updater: nothing newer"
publish 1.0.4 good; update check available; grep -qx available=1.0.4 "$w/status"; expect "updater: check installs nothing" 1.0.3
printf 'default\tNR\t/\t9G\t2026-01-01 10:00\nfreebsdx-mine\t-\t-\t1M\t2026-01-01 10:00\n' > "$w/be.list"
update install installed; expect "updater: install" 1.0.4
publish 1.0.5 good; update install installed; publish 1.0.6 good; update install installed; expect "updater: twice more" 1.0.6
same "updater: the newest two restore points stay, and the user's own" "$(bes)" "default freebsdx-mine freebsdx-1.0.4 freebsdx-1.0.5 "
publish 1.0.7 other; update install failed "right key"; expect "updater: another key is refused" 1.0.6
publish 1.0.7 good; touch "$w/be.full"; update install failed "restore point"; expect "updater: no restore point, no update" 1.0.6; rm "$w/be.full"
publish 1.0.2 good; update install current; expect "updater: never an older one" 1.0.6
publish 1.0.7 good
sed -i '' 's/enabled: yes/enabled: no/' "$w/repos/FreeBSD-X.conf"; update install failed "No signed"; expect "updater: a repository that's off" 1.0.6
sed -i '' 's/enabled: no/enabled: yes/; s/signature_type: "pubkey"/signature_type: "none"/' "$w/repos/FreeBSD-X.conf"
update install failed "No signed"; expect "updater: an unsigned repository" 1.0.6
sed -i '' 's/signature_type: "none"/signature_type: "pubkey"/' "$w/repos/FreeBSD-X.conf"
cp -R "$w/repo" "$w/elsewhere"; printf 'Other: { url: "file://%s/${ABI}/latest", enabled: yes }\n' "$w/elsewhere" > "$w/repos/Other.conf"
p update -f; update install failed "Another package source (Other)"; expect "updater: not if someone else has one too" 1.0.6
rm "$w/repos/Other.conf"; update install installed; expect "updater: and then it works again" 1.0.7
# Another package, with a file that the next version brings too: they can't both be there.
mkdir -p "$w/o/usr/local/share/fbx"; echo mine > "$w/o/usr/local/share/fbx/shared"
sed 's/^name: .*/name: "other"/; s|^origin: .*|origin: "x11/other"|' "$w/manifest" > "$w/om"
echo /usr/local/share/fbx/shared > "$w/op"; pkg create -M "$w/om" -p "$w/op" -r "$w/o" -o "$w/dist"
p add "$w/dist/other-1.0.7.pkg"; [ -e "$w/root/usr/local/share/fbx/shared" ] || { echo "FAIL: other isn't installed" >&2; cat "$w/log"; exit 1; }
echo new > "$w/st/usr/local/share/fbx/shared"; extra=/usr/local/share/fbx/shared
publish 1.0.8 good; before=$(bes); update install failed "another installed package"; expect "updater: not if it clashes with another package" 1.0.7
[ -e "$w/root/usr/local/share/fbx/shared" ] && same "updater: that one stays, and no restore point is made" "$(bes)" "$before"

# The drivers' package comes along where it's installed, and the person is told to restart.
extra=; rm -f "$w/st/usr/local/share/fbx/shared"
drivers() {   # version: a stand-in for freebsd-x-kmod, in the next publish
    mkdir -p "$w/k/usr/local/share/fbx"; echo "$1" > "$w/k/usr/local/share/fbx/drivers"
    sed "s/^name: .*/name: \"freebsd-x-kmod\"/; s/^version: .*/version: \"$1\"/; s|^origin: .*|origin: \"graphics/freebsd-x-kmod\"|" "$w/manifest" > "$w/km"
    echo /usr/local/share/fbx/drivers > "$w/kp"; pkg create -M "$w/km" -p "$w/kp" -r "$w/k" -o "$w/dist"
}
both() {      # version of the desktop, of the drivers
    publish "$1" good; drivers "$2"
    sh "$mkrepo" -k "$w/good.key" -o "$w/repo" "$w/dist/freebsd-x-$1.pkg" "$w/dist/freebsd-x-kmod-$2.pkg" >/dev/null
}
have() { cat "$w/root/usr/local/share/fbx/drivers" 2>/dev/null || echo none; }
both 1.1.0 0.1; update install installed; expect "updater: drivers nobody installed" 1.1.0; same "updater: stay away" "$(have)" none
p add "$w/dist/freebsd-x-kmod-0.1.pkg"
both 1.1.1 0.2; update install installed "Restart the computer"; expect "updater: with new drivers" 1.1.1; same "updater: they're there" "$(have)" 0.2
both 1.1.2 0.2; update install installed; expect "updater: with the same drivers" 1.1.2
same "updater: no restart asked" "$(grep -c Restart "$w/status")" 0

# The package that opens shared folders, which Files offers to install (freebsdx-update shares).
shares() {    # state [words of the note]
    FBX_UPDATE_PKG="$w/pkg" FBX_UPDATE_BECTL="$w/bectl" FBX_UPDATE_STATUS="$w/status" FBX_UPDATE_LOG="$w/log" \
        FBX_SHARES_STATUS="$w/shares" FBX_SHARES_LOG="$w/shares.log" sh "$updater" shares || true
    grep -qx "state=$1" "$w/shares" && grep -q "note=.*${2:-}" "$w/shares" ||
        { echo "FAIL shares: not $1 ${2:-}" >&2; cat "$w/shares" "$w/shares.log" >&2; exit 1; }
}
part() { cat "$w/root/usr/local/share/fbx/part" 2>/dev/null || echo none; }
stand_in() {  # version: a stand-in for freebsd-x-shares
    mkdir -p "$w/s/usr/local/share/fbx"; echo "$1" > "$w/s/usr/local/share/fbx/part"
    sed "s/^name: .*/name: \"freebsd-x-shares\"/; s/^version: .*/version: \"$1\"/; s|^origin: .*|origin: \"net/freebsd-x-shares\"|" "$w/manifest" > "$w/sm"
    echo /usr/local/share/fbx/part > "$w/sp"; pkg create -M "$w/sm" -p "$w/sp" -r "$w/s" -o "$w/dist"
    sh "$mkrepo" -k "$w/${key:-good}.key" -o "$w/repo" "$w/dist/freebsd-x-1.1.2.pkg" "$w/dist/freebsd-x-shares-$1.pkg" >/dev/null
}
before=$(cat "$w/status" "$w/log")
shares failed "doesn't have freebsd-x-shares"; same "shares: not in the source" "$(part)" none
key=other; stand_in 0.1; shares failed "right key"; same "shares: another key is refused" "$(part)" none; key=good
stand_in 0.2; shares installed; same "shares: installed" "$(part)" 0.2; expect "shares: the desktop stays as it was" 1.1.2
shares installed; same "shares: asked again, it's still there" "$(part)" 0.2
same "shares: the desktop's own update isn't touched by it" "$(cat "$w/status" "$w/log")" "$before"
"$w/pkg" delete -y freebsd-x-shares >/dev/null 2>&1
cp -R "$w/repo" "$w/elsewhere2"; printf 'Other: { url: "file://%s/${ABI}/latest", enabled: yes }\n' "$w/elsewhere2" > "$w/repos/Other.conf"
shares failed "Another package source"; same "shares: not if someone else has one too" "$(part)" none; rm "$w/repos/Other.conf"

# mkupdates.sh: what the installer puts on a computer is what the updater wants.
mkupdates=$(dirname "$mkrepo")/mkupdates.sh
if sh "$mkupdates" -k "$w/good.key" -o "$w/up" > /dev/null 2>&1; then echo "FAIL: a private key was taken" >&2; exit 1; fi
echo "ok   update source: never with a private key"
sh "$mkupdates" -k "$w/good.pub" -u "file://$w/repo/$(pkg config abi)/latest" -o "$w/up" > /dev/null
rm "$w/repos/FreeBSD-X.conf"; both 1.1.3 0.3
update install failed "No signed update source"; expect "update source: none, no update" 1.1.2
p add "$w"/up/freebsd-x-updates-*.pkg
sed "s|\"/usr/local/etc/ssl/|\"$w/root/usr/local/etc/ssl/|" "$w/root/usr/local/etc/pkg/repos/FreeBSD-X.conf" > "$w/repos/FreeBSD-X.conf"
update install installed; expect "update source: from the package, and it updates" 1.1.3

# FreeBSD's own updates, from a stand-in for its repository: a second one, with its own key.
mkdir -p "$w/base" "$w/bdist"
freebsd() {   # version key [line for the manifest]
    mkdir -p "$w/b/usr/local/share/fbx"; echo "$1" > "$w/b/usr/local/share/fbx/freebsd"
    { sed "s/^name: .*/name: \"FreeBSD-runtime\"/; s/^version: .*/version: \"$1\"/; s|^origin: .*|origin: \"base/FreeBSD-runtime\"|" "$w/manifest"; echo "${3:-}"; } > "$w/bm"
    echo /usr/local/share/fbx/freebsd > "$w/bp"; pkg create -M "$w/bm" -p "$w/bp" -r "$w/b" -o "$w/bdist"
    sh "$mkrepo" -k "$w/$2.key" -o "$w/brepo" "$w/bdist/FreeBSD-runtime-$1.pkg" >/dev/null
    sed "s|REPO_URL|file://$w/brepo|; s|^FreeBSD-X:|FreeBSD-base:|; s|\"/usr/local/etc/ssl/freebsd-x-repo.pub\"|\"$w/other.pub\"|" "$w/brepo/FreeBSD-X.conf" > "$w/base/b.conf"
}
openssl rsa -in "$w/other.key" -pubout -out "$w/other.pub" 2>/dev/null
export FBX_UPDATE_BASE="$w/base" FBX_UPDATE_RELEASES="$w/releases" FBX_UPDATE_RUNNING=15.2-RELEASE-p1
of() { cat "$w/root/usr/local/share/fbx/freebsd" 2>/dev/null || echo none; }
freebsd 15.2 other; update check current; echo "ok   FreeBSD: not where it isn't packages"
p add "$w/bdist/FreeBSD-runtime-15.2.pkg"; update check current; echo "ok   FreeBSD: nothing newer"
freebsd 15.2 other 'vital: true'; update check current; echo "ok   FreeBSD: the same version with another flag is no update"
freebsd 15.2p1 other; update check available "Security updates for FreeBSD can"; same "FreeBSD: check installs nothing" "$(of)" 15.2
before=$(bes); update install installed "Restart the computer"; same "FreeBSD: installed" "$(of)" 15.2p1; expect "FreeBSD: the desktop stays as it was" 1.1.3
[ "$(bes)" != "$before" ] && echo "ok   FreeBSD: with a restore point" || { echo "FAIL: no restore point" >&2; exit 1; }
freebsd 15.2p2 good; update check failed "right key\|couldn't be fetched"; update install failed; same "FreeBSD: another key is refused" "$(of)" 15.2p1
both 1.1.4 0.3; update install installed; expect "FreeBSD: its failing doesn't hold the desktop back" 1.1.4
freebsd 15.2p2 other; both 1.1.5 0.4; update check available; update install installed "for FreeBSD are installed"; expect "FreeBSD: both at once" 1.1.5; same "FreeBSD: it too" "$(of)" 15.2p2
freebsd 15.2p3 other; mv "$w/repos/FreeBSD-X.conf" "$w/off"; update check available "for FreeBSD can"; update install installed "for FreeBSD are"
same "FreeBSD: also without an update source for the desktop" "$(of)" 15.2p3; mv "$w/off" "$w/repos/FreeBSD-X.conf"
sleep 1     # (a restore point is named by the second)
freebsd 15.2p4 other; touch "$w/be.full"; update install failed "restore point"; same "FreeBSD: no restore point, no update" "$(of)" 15.2p3; rm "$w/be.full"

# The loader's two copies on the EFI partition: renewed with FreeBSD, when they're its own.
e="$w/efi" l="$w/root/usr/local/share/fbx/loader.efi"
export FBX_UPDATE_EFI="$e" FBX_UPDATE_LOADER="$l" FBX_UPDATE_PENDING="$w/pending"
mkdir -p "$e/EFI/BOOT" "$e/EFI/freebsd" "$w/b/usr/local/share/fbx"
loader() {    # version of FreeBSD, what its loader is
    echo "$2" > "$w/b/usr/local/share/fbx/loader.efi"
    mkdir -p "$w/b/usr/local/share/fbx"; echo "$1" > "$w/b/usr/local/share/fbx/freebsd"
    sed "s/^name: .*/name: \"FreeBSD-runtime\"/; s/^version: .*/version: \"$1\"/; s|^origin: .*|origin: \"base/FreeBSD-runtime\"|" "$w/manifest" > "$w/bm"
    printf '/usr/local/share/fbx/%s\n' freebsd loader.efi > "$w/bp"; pkg create -M "$w/bm" -p "$w/bp" -r "$w/b" -o "$w/bdist"
    sh "$mkrepo" -k "$w/other.key" -o "$w/brepo" "$w/bdist/FreeBSD-runtime-$1.pkg" >/dev/null
    sleep 1; }
one() { cat "$e/EFI/freebsd/loader.efi"; }
two() { cat "$e/EFI/BOOT/BOOTX64.EFI"; }
none_left() { [ -z "$(find "$e" -name '*.new')" ] && [ "$(ls "$w/pending" 2>/dev/null)" = "$1" ] || { echo "FAIL $2: something is left" >&2; find "$e" "$w/pending" >&2; exit 1; }; }
loader 15.2p5 first; update install installed; cp "$l" "$e/EFI/BOOT/BOOTX64.EFI"; cp "$l" "$e/EFI/freebsd/loader.efi"
loader 15.2p6 second; update check available; same "loader: check changes nothing" "$(one) $(two)" "first first"
update install installed; same "loader: both renewed" "$(one) $(two)" "second second"; none_left "" "loader: renewed"
loader 15.2p7 second; update install installed; same "loader: the same one again" "$(one) $(two)" "second second"
echo signed > "$e/EFI/BOOT/BOOTX64.EFI"; loader 15.2p8 third; update install installed; same "loader: not somebody's own" "$(one) $(two)" "third signed"; none_left "" "loader: somebody's own"
cp "$l" "$e/EFI/BOOT/BOOTX64.EFI"; chmod 555 "$e/EFI/freebsd"; loader 15.2p9 fourth; : > "$w/pending"; update install installed
same "loader: can't be written, and the update is there" "$(one) $(two) $(of)" "third third 15.2p9"; chmod 755 "$e/EFI/freebsd"; none_left "$w/pending" "loader: can't be written"
loader 15.2p9_1 between; FBX_UPDATE_EFI="$w/gone" update install installed; same "loader: no EFI partition, and the update is there" "$(one) $(two) $(of)" "third third 15.2p9_1"; none_left "$w/pending" "loader: no EFI partition"
loader 15.2p10 fifth; update install installed; same "loader: made good the next time" "$(one) $(two)" "fifth fifth"; none_left "" "loader: made good"

# The next release of FreeBSD: only one that FreeBSD-X lists, and that's there.
nextrel() {    # release: a repository of that release's own
    n=$w/n$1; mkdir -p "$w/base/$1" "$n"
    echo "$1" > "$w/b/usr/local/share/fbx/freebsd"
    sed "s/^version: .*/version: \"$1\"/" "$w/bm" > "$w/nm"; pkg create -M "$w/nm" -p "$w/bp" -r "$w/b" -o "$n"
    sh "$mkrepo" -k "$w/other.key" -o "$n/repo" "$n/FreeBSD-runtime-$1.pkg" > /dev/null
    sed "s|REPO_URL|file://$n/repo|; s|^FreeBSD-X:|FreeBSD-base:|; s|\"/usr/local/etc/ssl/freebsd-x-repo.pub\"|\"$w/other.pub\"|" "$n/repo/FreeBSD-X.conf" > "$w/base/$1/b.conf"
}
was=$(of)
printf '# tried\n15.1\n15.2\n16.0\n' > "$w/releases"; nextrel 15.3; nextrel 16.0
update check current; same "release: none that isn't listed, no older one, no other major one" "$(of)" "$was"
printf '15.2\n15.3\n15.4\n' > "$w/releases"; mkdir "$w/base/15.4"
echo 'FreeBSD-base: { url: "file:///nonexistent", enabled: yes, signature_type: "pubkey", pubkey: "/nonexistent" }' > "$w/base/15.4/b.conf"
update check current; same "release: one that isn't there yet" "$(of)" "$was"
loader 15.2p11 sixth; update check available "Security updates"; same "release: this one's updates meanwhile" "$(of)" "$was"
printf '15.3\n' > "$w/releases"; before=$(bes)
update check available "A new release"; same "release: check installs nothing" "$(of)" "$was"
update install installed "A new release of FreeBSD is installed. Restart"; same "release: installed" "$(of)" 15.3
[ "$(bes)" != "$before" ] && echo "ok   release: with a restore point" || { echo "FAIL release: no restore point" >&2; exit 1; }
cp "$w/bdist/FreeBSD-runtime-15.2p11.pkg" "$w/dist/" && cp "$w/n15.3/FreeBSD-runtime-15.3.pkg" "$w/bdist/"      # (as fetched, for the recovery partition below)
FBX_UPDATE_RUNNING=15.3-RELEASE; update check current; echo "ok   release: and then it's there"
eval "$(sed -n '/^foreign()/p' "$updater")"
same "release: it may drop a part of FreeBSD's" "$(printf 'x to be REMOVED:\n\tFreeBSD-old: 1\n\nNew packages\n\tnew: 1\n' | foreign)" ""
same "release: never somebody's package" "$(printf 'x to be REMOVED:\n\tFreeBSD-old: 1\n\tfirefox: 2\n\nNumber: 3\n' | foreign)" "firefox:"

# The recovery partition: the same versions as here, once this system started with them.
rec="$w/rec"; mkdir -p "$rec/etc" "$w/rdb"
cat > "$w/rpkg" <<P
#!/bin/sh
exec pkg -r $rec -o PKG_DBDIR=$w/rdb -o INSTALL_AS_USER=yes -o RUN_SCRIPTS=no "\$@"
P
chmod +x "$w/rpkg"; : > "$w/local.lua"
"$w/rpkg" add -M "$w/dist/freebsd-x-1.0.1.pkg" > /dev/null; "$w/rpkg" add -M "$w/bdist/FreeBSD-runtime-15.2.pkg" > /dev/null
refresh() {    # when this system started [a pkg for the partition]
    : > "$w/rlog"
    FBX_UPDATE_PKG="$w/pkg" FBX_UPDATE_RPKG="${2:-$w/rpkg}" FBX_UPDATE_RECOVERY="$rec" FBX_UPDATE_RDONE="$w/rdone" FBX_UPDATE_RLOG="$w/rlog" FBX_UPDATE_BOOTED="$1" TMPDIR="$w" \
        FBX_UPDATE_NETS="$w/nets" FBX_UPDATE_ZPOOL="$w/zpool" FBX_UPDATE_BOOTMENU="$w/local.lua" \
        sh "$updater" recovery < /dev/null || true
}
rhas() { echo "$(cat "$rec/usr/local/share/fbx/version") $(cat "$rec/usr/local/share/fbx/freebsd") $(ls "$rec/etc")"; }
want() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: $2, not $3" >&2; cat "$w/rlog" >&2; exit 1; }; }
now=$(($(date +%s) + 60)); here=$(cat "$w/root/usr/local/share/fbx/version") fb=$(of)
refresh "$now"; want "recovery: one that never was whole is left alone" "$(rhas)" "1.0.1 15.2 "
: > "$rec/etc/freebsdx-recovery"; touch -t 202601020304 "$rec/etc/freebsdx-recovery"
refresh 1000; want "recovery: not before a start with the new version" "$(rhas)" "1.0.1 15.2 freebsdx-recovery"
want "recovery: (the log says why)" "$(grep -c 'Waits until' "$w/rlog")" 1
rm "$w/local.lua"; refresh 1000; want "recovery: another system's isn't looked at" "$(rhas) $(wc -c < "$w/rlog" | tr -d ' ')" "1.0.1 15.2 freebsdx-recovery 0"; : > "$w/local.lua"
refresh "$now"; want "recovery: waits where the fetched packages are gone" "$(rhas)" "1.0.1 15.2 freebsdx-recovery"
# (From a folder pkg keeps no copy. Fetched, there's one, by a name with a sum, and a link to it.)
for f in "$w/dist/freebsd-x-$here" "$w/bdist/FreeBSD-runtime-$fb"; do
    n=${f##*/}; cp "$f.pkg" "$w/cache/$n~0123456789.pkg"; ln -s "$n~0123456789.pkg" "$w/cache/$n.pkg"
done
cat > "$w/badpkg" <<P
#!/bin/sh
case "\$*" in *"install -y"*) exit 1 ;; esac
exec $w/rpkg "\$@"
P
chmod +x "$w/badpkg"
refresh "$now" "$w/badpkg"; want "recovery: stopped halfway, it isn't offered" "$(rhas)" "1.0.1 15.2 "
refresh "$now"; want "recovery: and made good the next time" "$(rhas)" "$here $fb freebsdx-recovery"
want "recovery: its mark is as old as it was" "$(stat -f %Sm -t %Y%m%d%H%M "$rec/etc/freebsdx-recovery")" 202601020304
[ ! -e "$w/rdone.half" ] && [ -s "$w/rdone" ] || { echo "FAIL recovery: not noted" >&2; exit 1; }
refresh "$now"; want "recovery: nothing to do" "$(wc -c < "$w/rlog" | tr -d ' ')" 0
# Files a package has that aren't there: only those that the installer's stick leaves out may be.
missing() {    # files…: the partition looked at again, where these aren't
    { echo '#!/bin/sh'; echo 'case "$*" in *"check -s -q freebsd-x") '; for f; do echo "echo 'freebsd-x-1: $f' >&2"; done; echo "exit 1 ;; esac; exec $w/rpkg \"\$@\""; } > "$w/lacks"; chmod +x "$w/lacks"
    rm -f "$w/rdone"; : > "$w/rdone.half"; touch -r "$rec/etc/freebsdx-recovery" "$w/rdone.half"; refresh "$now" "$w/lacks"
}
missing "missing file /usr/local/include/freebsdx/a.h" "missing file /usr/local/lib/libx.a" "missing file /usr/local/share/doc/freebsdx/g.md"
want "recovery: whole without what only developers need" "$(ls "$rec/etc") $(ls "$w" | grep rdone)" "freebsdx-recovery rdone"
for f in "missing file /usr/local/bin/freebsdx" "checksum mismatch for /usr/local/include/freebsdx/a.h" "missing file /usr/local/lib/libfbx-ui.so"; do
    missing "missing file /usr/local/include/freebsdx/a.h" "$f"; want "recovery: not whole: $f" "$(ls "$rec/etc")" ""
    refresh "$now"; want "recovery: and whole again" "$(ls "$rec/etc")" freebsdx-recovery
done
missing; want "recovery: not whole where nobody says why" "$(ls "$rec/etc")" ""; refresh "$now"
echo secret > "$w/nets"; printf '#!/bin/sh\nprintf "%%b" "$(cat %s/on)"\n' "$w" > "$w/zpool"; chmod +x "$w/zpool"
: > "$w/on"; refresh "$now"; want "recovery: nor where it can't be told" "$(ls "$rec/etc")" freebsdx-recovery
echo 'zroot\t9G\n\t/dev/ada0p4.eli\t9G' > "$w/on"; refresh "$now"; want "recovery: no Wi-Fi passwords from an encrypted disk" "$(ls "$rec/etc")" freebsdx-recovery
echo 'zroot\t9G\n\t/dev/gpt/fbx-system\t9G' > "$w/on"; refresh "$now"; want "recovery: the Wi-Fi networks, for root alone" "$(cat "$rec/etc/wpa_supplicant.conf") $(stat -f %Lp "$rec/etc/wpa_supplicant.conf") $(ls "$rec/etc" | wc -l | tr -d ' ')" "secret 600 2"
[ -z "$(find "$w" -maxdepth 1 -name 'freebsdx-recovery.*')" ] && echo "ok   recovery: nothing left behind" || { echo "FAIL recovery: something is left" >&2; exit 1; }
