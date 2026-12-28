#!/bin/sh
# packaging/mksources.sh — the source code that must go with a release.
#
#   packaging/mksources.sh -r pkgdir -o outdir [-a package]… [-c cachedir] [-n]
#
#   -r  the packages (as for mkrelease.sh)
#   -o  where to put it; it must be new or empty
#   -a  one more package: freebsd-x-shares, if the release has it, and the Samba it was built
#       with (from FreeBSD: pkg fetch, or pkg create), whose source must go with it
#   -c  keep downloads here, for the next time (default: outdir's, removed at the end)
#   -n  only say what would be fetched, and how much
#
# Whoever passes on a program under the GPL, LGPL, MPL, CDDL or GFDL must pass on its
# source. For each such package from the ports collection: the port as it was at the
# commit the package was built from (its Makefile and patches), and the archives its
# distinfo names, each checked against the SHA256 there. FreeBSD-X's own ffmpeg (LGPL, made
# by mkffmpeg.sh) says in the package what it was made from. FreeBSD's own packages (ZFS,
# diff3…) are not fetched here: SOURCES.txt names the release their source is in.
#
# outdir gets freebsd-x-sources.tar[.aa, .ab…] and SOURCES.txt. Nothing is published.
set -eu

PKGS= OUT= CACHE= LIST=0 MORE=
NL='
'
while getopts r:o:a:c:n o; do
    case $o in
        r) PKGS=$OPTARG ;; o) OUT=$OPTARG ;; c) CACHE=$OPTARG ;; n) LIST=1 ;;
        a) [ -f "$OPTARG" ] || { echo "mksources: no package $OPTARG" >&2; exit 1; }
           MORE=$MORE$OPTARG$NL ;;
        *) sed -n '2,/^set -eu/{/^set/d;s/^# \{0,1\}//p;}' "$0"; exit 2 ;;
    esac
done
die() { echo "mksources: $*" >&2; exit 1; }

COPYLEFT='GPL|MPL|CDDL|GFDL|EUPL|EPL'
PORTS=https://github.com/freebsd/freebsd-ports.git
# (http, as the ports do: it has no certificate of its name. What counts is the SHA256, and
# that comes with the ports, over https.)
DIST=http://distcache.FreeBSD.org/ports-distfiles
MAX=1900    # MiB in one file: GitHub takes less than 2 GiB

[ -n "$PKGS" ] && [ -d "$PKGS" ] || die "which packages? (-r)"
[ -n "$OUT" ] || die "where to? (-o)"
[ ! -e "$OUT" ] || [ -z "$(ls -A "$OUT")" ] || die "$OUT is not empty"
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d "$OUT/.work.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
[ -n "$CACHE" ] || CACHE=$WORK/cache
mkdir -p "$CACHE/distfiles"; CACHE=$(cd "$CACHE" && pwd)

# ── Which packages ────────────────────────────────────────────────────────────
echo "=> reading the packages' licences"
{ find "$PKGS" -maxdepth 1 -name '*.pkg' ! -name data.pkg ! -name packagesite.pkg; printf %s "$MORE"; } > "$WORK/given"
tr '\n' '\0' < "$WORK/given" |
    xargs -0 -P 4 -n 25 sh -c '
        exec > "$(mktemp "$0.XXXXXX")"      # (each its own: lines written side by side run together)
        for f; do
            lic=$(pkg query -F "$f" %L | sort | tr "\n" " ")
            commit=$(pkg query -F "$f" "%At=%Av" | sed -n "s/^port_git_hash=//p")
            pkg query -F "$f" "%n|%v|%o|${commit:--}|$lic" || echo "unreadable|$f|||"
        done' "$WORK/part"
cat "$WORK"/part.* | sort > "$WORK/all"
[ -s "$WORK/all" ] || die "no packages in $PKGS"
! awk -F'|' 'NF != 5' "$WORK/all" | grep . >&2 || die "can't make out these packages"
[ "$(wc -l < "$WORK/all")" -eq "$(wc -l < "$WORK/given")" ] || die "not every package was read"
! grep '^unreadable|' "$WORK/all" >&2 || die "a package can't be read"
! grep '|$' "$WORK/all" | grep -v '^freebsd-x' >&2 || die "packages without a licence"
awk -F'|' -v l="$COPYLEFT" '$5 ~ l' "$WORK/all" > "$WORK/copyleft"
grep '|base/' "$WORK/copyleft" > "$WORK/base" || true
grep -v '|base/' "$WORK/copyleft" | grep -v '^freebsd-x-shares|' > "$WORK/ports" || true
[ -s "$WORK/ports" ] || die "no package here needs its source: is $PKGS the right folder?"
! awk -F'|' '$4 == "-"' "$WORK/ports" | grep . >&2 || die "packages that don't say their ports commit"
echo "   $(wc -l < "$WORK/all" | tr -d ' ') packages; $(wc -l < "$WORK/ports" | tr -d ' ') from ports need their source, $(wc -l < "$WORK/base" | tr -d ' ') from FreeBSD itself"

# The shared folders' helper: our own source, under the GPL as built, for the Samba it's linked with.
# It says in the package which commits it's from, and which Samba: that very one must be here.
shares=
if [ "$(grep -c '^freebsd-x-shares|' "$WORK/all")" -gt 1 ]; then die "more than one freebsd-x-shares"; fi
while IFS= read -r f; do
    [ "$(pkg query -F "$f" %n)" = freebsd-x-shares ] || continue
    shares=$(pkg query -F "$f" '%n %v')
    l=$(pkg query -F "$f" %Fp | grep '/licenses/freebsd-x-shares-.*/SOURCE$') || die "$f doesn't say of which source it is"
    tar -xOf "$f" "$l" > "$WORK/shares" 2>/dev/null && grep -q 'https://github.com/freebsd-x/xserver  *[0-9a-f]\{40\}' "$WORK/shares" || die "$f doesn't say of which source it is"
    smb=$(sed -n 's/^with \(samba[0-9]*\) \([^ ]*\) .*/\1|\2/p' "$WORK/shares")
    [ -n "$smb" ] || die "$f doesn't say which Samba it was built with"
    grep -qF "$smb|" "$WORK/ports" || die "$f was built with $(echo "$smb" | tr '|' ' '): name that package too (-a), its source goes with it"
    echo "   and $shares, with $(echo "$smb" | tr '|' ' ')"
done < "$WORK/given"

# ffmpeg, in FreeBSD-X's package: "archive sha256 address", with its recipe beside it.
FF=usr/local/lib/freebsdx/ffmpeg own=0
for f in "$PKGS"/freebsd-x-[0-9]*.pkg; do
    [ -f "$f" ] || continue
    pkg query -F "$f" %Fp | grep -q "^/$FF/lib/libavcodec" || continue
    mkdir -p "$WORK/ffmpeg"
    for n in SOURCE mkffmpeg.sh COPYING.LGPLv2.1 LICENSE.md; do
        tar -xOf "$f" "/$FF/licence/$n" > "$WORK/ffmpeg/$n" 2>/dev/null && [ -s "$WORK/ffmpeg/$n" ] || die "$f has ffmpeg, but not its licence/$n"
    done
    read -r ff_file ff_sum ff_url < "$WORK/ffmpeg/SOURCE"
    case $ff_file in ffmpeg-[0-9]*.tar.xz) ;; *) die "$f: ffmpeg's SOURCE isn't as expected" ;; esac
    case $ff_file$ff_sum in *[!A-Za-z0-9._-]*) die "$f: ffmpeg's SOURCE isn't as expected" ;; esac
    [ "$ff_url" = "https://ffmpeg.org/releases/$ff_file" ] && [ ${#ff_sum} -eq 64 ] || die "$f: ffmpeg's SOURCE isn't as expected"
    own=1
    echo "   and FreeBSD-X's own ffmpeg: $ff_file"
done

# ── The ports, as they were ───────────────────────────────────────────────────
echo "=> the ports at the packages' commits"
[ -d "$CACHE/ports.git" ] || {
    git init -q --bare "$CACHE/ports.git"
    git -C "$CACHE/ports.git" remote add origin "$PORTS"
    git -C "$CACHE/ports.git" config remote.origin.promisor true
    git -C "$CACHE/ports.git" config remote.origin.partialclonefilter blob:none
}
P="git -C $CACHE/ports.git"
cut -d'|' -f4 "$WORK/ports" | sort -u > "$WORK/commits"
# (only what each commit lists; the files wanted come below)
xargs $P fetch -q --no-tags --depth 1 --filter=blob:none origin < "$WORK/commits" || die "can't fetch the ports"
S=$WORK/freebsd-x-sources; mkdir -p "$S/ports" "$S/distfiles"
bring() {   # "commit origin" lines: those ports' files, in one go (one by one takes minutes)
    while read -r c o; do $P ls-tree -r --format='%(objectname)' "$c" "$o/"; done | sort -u |
        $P fetch -q --no-tags --no-write-fetch-head --filter=blob:none --stdin origin || die "can't fetch the ports' files"
}
awk -F'|' '{ print $4, $3 }' "$WORK/ports" | sort -u | bring
take() {    # commit origin: the port's folder, into ports/<commit>/<origin>
    d=$S/ports/$(echo "$1" | cut -c1-12)
    [ ! -d "$d/$2" ] || return 0
    mkdir -p "$d"
    $P archive --prefix="$2/" "$1:$2" > "$WORK/port.tar" || die "no $2 in ports at $1"
    tar -xf "$WORK/port.tar" -C "$d"
}
: > "$WORK/files"
while IFS='|' read -r name version origin commit lic; do
    take "$commit" "$origin"
    dir=$S/ports/$(echo "$commit" | cut -c1-12)
    info=$dir/$origin/distinfo
    # A port made from another one (MASTERDIR, or a file of its included) has that one's too.
    for m in $(sed -n -e 's|^MASTERDIR[?:]*=[[:space:]]*${\.CURDIR[^}]*}/||p' \
                   -e 's|^\.include "${\.CURDIR[^}]*}/\(\.\./.*\)/[^/]*"|\1|p' "$dir/$origin/Makefile"); do
        case $m in
            ../../*/*) m=${m#../../} ;;
            ../*) m=${origin%/*}/${m#../} ;;
            *) die "$origin: can't follow $m" ;;
        esac
        take "$commit" "$m"
        [ -f "$info" ] || info=$dir/$m/distinfo
    done
    [ -f "$info" ] || die "$origin has no distinfo: which archives it is made from isn't known"
    awk -v p="$name" '
        /^SHA256 \(/ { f = $2; gsub(/[()]/, "", f); sum[f] = $4 }
        /^SIZE \(/   { f = $2; gsub(/[()]/, "", f); print f "|" sum[f] "|" $4 "|" p }' "$info" >> "$WORK/files"
done < "$WORK/ports"
sort -u -t'|' -k1,3 "$WORK/files" > "$WORK/fetch"
[ "$(cut -d'|' -f1 "$WORK/fetch" | sort | uniq -d | wc -l)" -eq 0 ] ||
    { cut -d'|' -f1 "$WORK/fetch" | sort | uniq -d >&2; die "archives of one name and two contents"; }
awk -F'|' '{ s += $3 } END { printf "   %d archives, %.0f MB\n", NR, s / 1e6 }' "$WORK/fetch"
if [ $LIST -eq 1 ]; then
    sort -t'|' -k3,3 -rn "$WORK/fetch" | awk -F'|' 'NR <= 15 { printf "   %6.1f MB  %s (%s)\n", $3 / 1e6, $1, $4 }'
    exit 0
fi

# ── The archives ──────────────────────────────────────────────────────────────
echo "=> the archives"
cat > "$WORK/get" <<'G'
f=$1 want=$2 to=$3/distfiles/$1
have() { [ -f "$1" ] && [ "$(sha256 -q "$1")" = "$want" ]; }
have "$to" && exit 0
mkdir -p "$(dirname "$to")"
for try in 1 2 3; do
    curl -fsL --retry 2 --connect-timeout 20 -o "$to.part" "$4/$f" && have "$to.part" &&
        { mv "$to.part" "$to"; exit 0; }
done
rm -f "$to.part"; echo "$f" >> "$5"
G
: > "$WORK/failed"
while IFS='|' read -r f sum size who; do printf '%s\0%s\0' "$f" "$sum"; done < "$WORK/fetch" |
    xargs -0 -P 4 -n 2 sh -c 'sh "$1" "$5" "$6" "$2" "$3" "$4"' _ "$WORK/get" "$CACHE" "$DIST" "$WORK/failed"
[ ! -s "$WORK/failed" ] || { cat "$WORK/failed" >&2; die "not there, or not what distinfo says (run it again with -c to go on)"; }
while IFS='|' read -r f rest; do
    mkdir -p "$S/distfiles/$(dirname "$f")"
    ln "$CACHE/distfiles/$f" "$S/distfiles/$f" 2>/dev/null || cp "$CACHE/distfiles/$f" "$S/distfiles/$f"
done < "$WORK/fetch"

if [ $own -eq 1 ]; then
    sh "$WORK/get" "$ff_file" "$ff_sum" "$CACHE" "${ff_url%/*}" "$WORK/failed"
    [ ! -s "$WORK/failed" ] || die "$ff_url isn't there, or not what the package says"
    mkdir -p "$S/freebsd-x/ffmpeg"
    cp "$WORK"/ffmpeg/* "$CACHE/distfiles/$ff_file" "$S/freebsd-x/ffmpeg/"
fi

# ── What it is, and one file of it ────────────────────────────────────────────
base=$(awk -F'|' '{ print $2 }' "$WORK/base" | sort -u | tr '\n' ' ')
{
    cat <<T
The source code of the programs on this stick that are under the GNU GPL or LGPL, the
MPL, the CDDL or the GFDL. freebsd-x-sources.tar holds, for each package below:

  ports/<commit>/<origin>   how FreeBSD builds it: the Makefile and FreeBSD's patches
  distfiles/                the archives its authors published (names in the port's distinfo)

To build one: get the FreeBSD ports tree at that commit (https://git.FreeBSD.org/ports.git),
put distfiles/ in /usr/ports/distfiles, and run "make" in the port's folder.
FreeBSD-X's own source: https://github.com/freebsd-x

T
    awk -F'|' '{ printf "%s %s\n    %s at %s\n    %s\n", $1, $2, $3, $4, $5 }' "$WORK/ports"
    if [ $own -eq 1 ]; then
        printf '\nffmpeg in FreeBSD-X (/%s): LGPL 2.1 or later\n    freebsd-x/ffmpeg/%s, made by the mkffmpeg.sh there\n' "$FF" "$ff_file"
    fi
    if [ -n "$shares" ]; then
        printf '\n%s\n' "$shares"
        sed 's/^/    /; s/ *$//' "$WORK/shares"
    fi
    if [ -s "$WORK/base" ]; then
        printf '\nFrom FreeBSD itself (version %s): the source is src.txz of that release,\nhttps://download.FreeBSD.org/releases/, and https://git.FreeBSD.org/src.git\n\n' "${base% }"
        awk -F'|' '{ printf "%s: %s\n", $1, $5 }' "$WORK/base"
    fi
} > "$S/SOURCES.txt"
cp "$S/SOURCES.txt" "$OUT/"
echo "=> freebsd-x-sources.tar"
tar -cf - -C "$WORK" freebsd-x-sources | split -b ${MAX}m - "$OUT/freebsd-x-sources.tar."
[ -e "$OUT/freebsd-x-sources.tar.ab" ] || mv "$OUT/freebsd-x-sources.tar.aa" "$OUT/freebsd-x-sources.tar"
ls -lh "$OUT" | awk 'NR > 1 { print "   " $5 "  " $NF }'
