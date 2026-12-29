#!/bin/sh
# packaging/mkffmpeg.sh — FreeBSD-X's own ffmpeg: without its GPL parts, and without what
# FreeBSD-X doesn't use (networks, other programs' libraries).
#
#   packaging/mkffmpeg.sh -o destdir [-w workdir] [-j jobs]
#
#   -o  where to put it: destdir/usr/local/lib/freebsdx/ffmpeg (nothing else is touched)
#   -w  keep the source and what's built here, for the next time (default: removed at the end)
#   -j  how many compilers at once (default 2)
#
# FreeBSD's package is made with x264 and x265, so it's under the GPL. Made without them
# ffmpeg is under the LGPL 2.1 or later: shared libraries, which anyone can put others in
# place of. The version is that of FreeBSD's package, which may be there beside it.
#
# To build: nasm (without it decoding is several times slower), v4l_compat (the header for
# cameras), gmake, dav1d, webp, openh264.
set -eu

VERSION=9.0.2
SHA256=8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e
SITE=https://ffmpeg.org/releases
PREFIX=/usr/local/lib/freebsdx/ffmpeg

OUT= WORK= JOBS=2 KEEP=1
while getopts o:w:j: o; do
    case $o in
        o) OUT=$OPTARG ;; w) WORK=$OPTARG ;; j) JOBS=$OPTARG ;;
        *) sed -n '2,/^set -eu/{/^set/d;s/^# \{0,1\}//p;}' "$0"; exit 2 ;;
    esac
done
die() { echo "mkffmpeg: $*" >&2; exit 1; }
# Started by a port, make's own settings come along (ARCH=amd64), and would go before those
# configure finds (ARCH=x86): the assembly would be left out.
unset MAKEFLAGS MFLAGS MAKELEVEL
SELF=$(realpath "$0")
[ -n "$OUT" ] || die "where to put it? (-o)"
for t in gmake nasm pkg-config; do command -v $t >/dev/null || die "$t is needed (pkg install $t)"; done
[ -f /usr/local/include/linux/videodev2.h ] || die "the header for cameras is needed (pkg install v4l_compat)"
for l in dav1d libwebp openh264; do pkg-config --exists $l || die "$l is needed"; done

if [ -z "$WORK" ]; then WORK=$(mktemp -d "${TMPDIR:-/tmp}/mkffmpeg.XXXXXX"); KEEP=0; fi
mkdir -p "$WORK" "$OUT"
WORK=$(cd "$WORK" && pwd) OUT=$(cd "$OUT" && pwd)
trap '[ $KEEP = 1 ] || rm -rf "$WORK"' EXIT

cd "$WORK"
TAR=ffmpeg-$VERSION.tar.xz
[ -f $TAR ] || { fetch -q -o $TAR.part $SITE/$TAR && mv $TAR.part $TAR; } || die "couldn't fetch $SITE/$TAR"
[ "$(sha256 -q $TAR)" = $SHA256 ] || die "$TAR isn't the one it should be (its SHA256 differs)"
if [ ! -d ffmpeg-$VERSION ]; then
    rm -rf unpacked && mkdir unpacked && tar xf $TAR -C unpacked
    # As FreeBSD's port has it: programs' own `environ` and `__progname` can be found.
    sed -i '' 's/echo "X { local: \*; };" > \$TMPV/echo "X { global: environ; __progname; local: *; };" > $TMPV/' unpacked/ffmpeg-$VERSION/configure
    grep -q 'global: environ; __progname' unpacked/ffmpeg-$VERSION/configure || die "configure isn't as expected"
    mv unpacked/ffmpeg-$VERSION . && rmdir unpacked
fi

mkdir -p build && cd build
"../ffmpeg-$VERSION/configure" --prefix=$PREFIX --cc=cc --cxx=c++ \
    --extra-cflags=-I/usr/local/include --extra-ldflags=-L/usr/local/lib --enable-rpath \
    --enable-shared --disable-static --enable-pic --disable-debug --disable-doc \
    --disable-gpl --disable-nonfree --disable-version3 --disable-autodetect --disable-network \
    --disable-filter=codecview --disable-filter=perlin \
    --disable-programs --enable-ffmpeg --enable-pthreads \
    --enable-zlib --enable-bzlib --enable-lzma --enable-libdav1d --enable-libwebp --enable-libopenh264 \
    > configure.txt 2>&1 || { tail -20 configure.txt >&2; die "configure failed (workdir's build/ffbuild/config.log)"; }

# What it's for has to be in it, and what it's made for not to be.
grep -q '^#define FFMPEG_LICENSE "LGPL version 2.1 or later"' config.h || die "it isn't under the LGPL 2.1: $(grep FFMPEG_LICENSE config.h)"
for c in LIBOPENH264_ENCODER V4L2_INDEV LAVFI_INDEV AAC_ENCODER MJPEG_ENCODER PNG_ENCODER LIBWEBP_ENCODER RAWVIDEO_ENCODER MP4_MUXER \
         H264_DECODER HEVC_DECODER VP8_DECODER VP9_DECODER LIBDAV1D_DECODER AAC_DECODER MP3_DECODER OPUS_DECODER VORBIS_DECODER FLAC_DECODER \
         FPS_FILTER SCALE_FILTER PAD_FILTER SETSAR_FILTER TESTSRC_FILTER; do
    grep -q "^#define CONFIG_$c 1" config.h config_components.h || die "$c is missing"
done
# Built even with --disable-gpl, from files under the GPL alone (qp_table.c, perlin.c).
for c in CODECVIEW_FILTER PERLIN_FILTER; do
    ! grep -q "^#define CONFIG_$c 1" config.h config_components.h || die "$c is in it (GPL-only code)"
done
[ "$(uname -m)" != amd64 ] || grep -q '^#define HAVE_X86ASM 1' config.h || die "nasm isn't used"

gmake -j"$JOBS" > make.txt 2>&1 || { grep -m5 'error' make.txt >&2 || true; die "it didn't build (workdir's build/make.txt)"; }
gmake install DESTDIR="$OUT" > install.txt 2>&1 || die "it couldn't be put in place (workdir's build/install.txt)"
rm -rf "$OUT$PREFIX/share"
# With its licence, how it was made, and of what (mksources.sh goes by SOURCE).
mkdir -p "$OUT$PREFIX/licence" && cp "../ffmpeg-$VERSION/COPYING.LGPLv2.1" "../ffmpeg-$VERSION/LICENSE.md" "$OUT$PREFIX/licence/"
cp "$SELF" "$OUT$PREFIX/licence/mkffmpeg.sh"
echo "$TAR $SHA256 $SITE/$TAR" > "$OUT$PREFIX/licence/SOURCE"
strip "$OUT$PREFIX/bin/ffmpeg"
for l in "$OUT$PREFIX"/lib/*.so.*.*.*; do strip --strip-unneeded "$l"; done
# (Its folder isn't installed here: without LD_LIBRARY_PATH it would take FreeBSD's
# libraries, whose names are the same, and what's looked at would be theirs.)
USED=$(LD_LIBRARY_PATH="$OUT$PREFIX/lib" ldd "$OUT$PREFIX/bin/ffmpeg" "$OUT$PREFIX"/lib/*.so.*.*.*) || die "ldd can't read it"
if echo "$USED" | grep -E 'x264|x265'; then die "it still uses a GPL library"; fi
if echo "$USED" | grep -E 'lib(av|sw)[a-z]*\.so.*=>' | grep -vF "=> $OUT$PREFIX/lib/"; then die "it uses another ffmpeg's libraries"; fi
echo "ffmpeg $VERSION (LGPL) in $OUT$PREFIX: $(du -sh "$OUT$PREFIX" | cut -f1)"
