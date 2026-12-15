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
