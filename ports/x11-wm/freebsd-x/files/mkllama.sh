#!/bin/sh
# packaging/mkllama.sh — FreeBSD-X's own llama.cpp: the program that runs the AI on this
# computer (llama-server), with calculation code for each kind of processor.
#
#   packaging/mkllama.sh -o destdir [-w workdir] [-j jobs]
#
#   -o  where to put it: destdir/usr/local/lib/freebsdx/llama (nothing else is touched)
#   -w  keep the source and what's built here, for the next time (default: removed at the end)
#   -j  how many compilers at once (default 2)
#
# FreeBSD's package is made without AVX, for any processor: on a Core i7 of 2011 it reads a
# question four times slower than code with it. Here each kind of processor has a library of
# its own, and the fastest one this processor can run is taken when the program starts.
#
# No web page, no downloads (no HTTPS), no programs run for a model: the Assistant asks it on
# 127.0.0.1 and needs none of them. To build: cmake, ninja.
set -eu

VERSION=b10975
SHA256=6491ac15bed978b5dc89ddc9fdb72e7e785c91f8d53788a5b90cda0ef44241f3
SITE=https://github.com/ggml-org/llama.cpp/archive/refs/tags
PREFIX=/usr/local/lib/freebsdx/llama

OUT= WORK= JOBS=2 KEEP=1
while getopts o:w:j: o; do
    case $o in
        o) OUT=$OPTARG ;; w) WORK=$OPTARG ;; j) JOBS=$OPTARG ;;
        *) sed -n '2,/^set -eu/{/^set/d;s/^# \{0,1\}//p;}' "$0"; exit 2 ;;
    esac
done
die() { echo "mkllama: $*" >&2; exit 1; }
SELF=$(realpath "$0")
[ -n "$OUT" ] || die "where to put it? (-o)"
for t in cmake ninja; do command -v $t >/dev/null || die "$t is needed (pkg install $t)"; done

if [ -z "$WORK" ]; then WORK=$(mktemp -d "${TMPDIR:-/tmp}/mkllama.XXXXXX"); KEEP=0; fi
mkdir -p "$WORK" "$OUT"
WORK=$(cd "$WORK" && pwd) OUT=$(cd "$OUT" && pwd)
trap '[ $KEEP = 1 ] || rm -rf "$WORK"' EXIT

cd "$WORK"
TAR=llama.cpp-$VERSION.tar.gz SRC=llama.cpp-$VERSION
[ -f $TAR ] || { fetch -q -o $TAR.part $SITE/$VERSION.tar.gz && mv $TAR.part $TAR; } || die "couldn't fetch $SITE/$VERSION.tar.gz"
[ "$(sha256 -q $TAR)" = $SHA256 ] || die "$TAR isn't the one it should be (its SHA256 differs)"
if [ ! -d $SRC ]; then
    rm -rf unpacked && mkdir unpacked && tar xf $TAR -C unpacked
    # The libraries for the processors are looked for beside libggml only. As it comes, the
    # program's folder (by way of /proc) and the folder it's started in are looked through
    # too: whatever was put there would run.
    R=unpacked/$SRC/ggml/src/ggml-backend-reg.cpp
    awk '
        /^#ifdef GGML_BACKEND_DIR$/ && !done { skip = 1
            print "        Dl_info self{};   // (FreeBSD-X: beside this library, nowhere else)"
            print "        if (dladdr(reinterpret_cast<const void *>(&ggml_backend_load_all), &self) && self.dli_fname) {"
            print "            search_paths.push_back(fs::path(self.dli_fname).parent_path());"
            print "        }" }
        skip && /^    } else {$/ { skip = 0; done = 1 }
        !skip { print }
    ' $R > $R.new && mv $R.new $R
    sed -i '' 's/^#include "ggml-backend-dl.h"$/&\
#include <dlfcn.h>/' $R
    [ "$(grep -c 'search_paths.push_back' $R)" = 2 ] && grep -q '^#include <dlfcn.h>' $R || die "ggml-backend-reg.cpp isn't as expected"
    mv unpacked/$SRC . && rmdir unpacked
fi

cmake -G Ninja -S $SRC -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=cc -DCMAKE_CXX_COMPILER=c++ \
    -DBUILD_SHARED_LIBS=ON -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON -DGGML_NATIVE=OFF -DGGML_CCACHE=OFF \
    -DGGML_OPENMP=ON -DGGML_VULKAN=OFF -DGGML_BLAS=OFF \
    -DLLAMA_BUILD_NUMBER="${VERSION#b}" -DLLAMA_BUILD_COMMIT=$VERSION -DLLAMA_BUILD_IS_DEV=OFF \
    -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_TOOLS=ON -DLLAMA_BUILD_SERVER=ON \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_SUBPROCESS=OFF -DLLAMA_LLGUIDANCE=OFF \
    -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON '-DCMAKE_INSTALL_RPATH=$ORIGIN/../lib;$ORIGIN' \
    -DCMAKE_EXE_LINKER_FLAGS=-Wl,-z,origin -DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,origin -DCMAKE_MODULE_LINKER_FLAGS=-Wl,-z,origin \
    > configure.txt 2>&1 || { tail -20 configure.txt >&2; die "configure failed (workdir's configure.txt)"; }
# (The libraries for the processors are asked for by name: nothing links to them.)
CPUS=$(ninja -C build -t targets all | sed -n 's/^\(ggml-cpu-[a-z0-9_.]*\): phony$/\1/p' | sort -u)
[ -n "$CPUS" ] || die "no libraries for the processors"
ninja -C build -j"$JOBS" llama-server $CPUS > make.txt 2>&1 || { grep -m5 'error:\|^FAILED\|not found' make.txt >&2 || true; die "it didn't build (workdir's make.txt)"; }

P=$OUT$PREFIX
rm -rf "$P" && mkdir -p "$P/bin" "$P/lib" "$P/licence"
install -s -m 755 build/bin/llama-server "$P/bin/"
for l in $(LD_LIBRARY_PATH="$WORK/build/bin" ldd build/bin/llama-server | sed -n "s|^.*=> \($WORK/build/bin/[^ ]*\) .*|\1|p" | sort -u); do
    install -m 755 "$l" "$P/lib/" && strip --strip-unneeded "$P/lib/$(basename "$l")"
done
for l in build/bin/libggml-cpu-*.so; do install -m 755 "$l" "$P/lib/" && strip --strip-unneeded "$P/lib/$(basename "$l")"; done

# With its licences, how it was made, and of what (mksources.sh goes by SOURCE).
cp $SRC/LICENSE "$P/licence/LICENSE"
cp $SRC/licenses/LICENSE-jsonhpp "$P/licence/"
cp $SRC/vendor/cpp-httplib/LICENSE "$P/licence/LICENSE-cpp-httplib"
# (Two parts of ggml are others', under the MIT licence too: their notices are only in the source.)
CPU=$SRC/ggml/src/ggml-cpu
{
    echo "In ggml, made by others and under this licence:"
    sed -n 's|^// \(Copyright .*Mozilla.*\)|  Fast multiplying of matrices (llamafile): \1|p' $CPU/llamafile/sgemm.cpp
    sed -n 's|^// MIT licensed\. \(Copyright .*Peng\)\.$|  YaRN: \1|p' $CPU/ops.cpp
    echo
    sed -n '/^\/\/ Permission is hereby granted/,/^\/\/ SOFTWARE\.$/s|^// \{0,1\}||p' $CPU/llamafile/sgemm.cpp
} > "$P/licence/LICENSE-ggml-parts"
[ "$(grep -c '^  .*Copyright' "$P/licence/LICENSE-ggml-parts")" = 2 ] && grep -q '^SOFTWARE\.$' "$P/licence/LICENSE-ggml-parts" || die "the notices in ggml's source aren't as expected"
cp "$SELF" "$P/licence/mkllama.sh"
echo "$TAR $SHA256 $SITE/$VERSION.tar.gz" > "$P/licence/SOURCE"

# What it's for has to be in it, and it may use only its own libraries and FreeBSD's base.
if [ "$(uname -m)" = amd64 ]; then
    for c in x64 sse42 sandybridge haswell; do [ -f "$P/lib/libggml-cpu-$c.so" ] || die "the library for $c is missing"; done
fi
USED=$(ldd "$P/bin/llama-server" "$P"/lib/*.so*) || die "ldd can't read it"
if echo "$USED" | grep 'not found'; then die "it lacks a library"; fi
if echo "$USED" | sed -n 's/^.*=> \(\/[^ ]*\) .*/\1/p' | sort -u | grep -vE "^(/lib|/usr/lib)/" | grep -vF "$P/"; then die "it uses other programs' libraries"; fi
"$P/bin/llama-server" --version > version.txt 2>&1 || { cat version.txt >&2; die "it doesn't start"; }
echo "llama.cpp $VERSION (MIT) in $P: $(du -sh "$P" | cut -f1), for $(ls "$P"/lib/libggml-cpu-*.so | wc -l | tr -d ' ') kinds of processor"
