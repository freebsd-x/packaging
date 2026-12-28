# packaging

How FreeBSD-X gets onto a machine: the FreeBSD package, its installer, app
release bundles and boot images. Developer and test tools live in
[scripts](https://github.com/freebsd-x/scripts), not here.

| File          | Run as | What it does |
|---------------|--------|--------------|
| `mkpkg.sh`    | you    | Builds `dist/freebsd-x-<version>.pkg` from a meson build folder (`-g`: also `freebsd-x-dbg`) |
| `mkkmod.sh`   | you    | Builds `dist/freebsd-x-kmod-<version>.pkg`: the xdrm kernel modules |
| `mkshares.sh` | you    | Builds `dist/freebsd-x-shares-<version>.pkg`: `xsmb`, with which Files opens other computers' shared folders (linked with Samba, so GPLv3, and a package of its own) |
| `test-shares.sh` | root   | Installs that package in a clean system of its own (a jail, taken away at the end), opens a real Samba share with it, and removes it |
| `install.sh`  | root   | Installs or upgrades the packages, sets up the services; `-u` removes them |
| `mkrepo.sh`   | you    | Builds a signed pkg repository from `dist/`, so machines install and upgrade with `pkg` |
| `release.sh`  | you    | Packs every app as an `.xpkg` bundle, signs them, writes `catalog.json` |
| `make-live.sh` | you   | Builds a USB stick image that starts FreeBSD-X, nothing installed |
| `bios-loader.sh` | you | Builds the stick's loader for computers with a BIOS, from `/usr/src` (`make-live.sh` runs it) |
| `mkrelease.sh` | you   | Makes a release's files (signed package repository, compressed image); publishes nothing |
| `mkupdates.sh` | you   | The small package that tells an installed computer where its updates are, and their key |
| `mksources.sh` | you   | Collects the source code a release must offer (GPL and the like), checked; publishes nothing |
| `mkffmpeg.sh` | you   | Builds FreeBSD-X's own ffmpeg, without its GPL parts (LGPL) |
| `mkllama.sh`  | you   | Builds FreeBSD-X's own llama.cpp (MIT), with code for each kind of processor |
| `test-release.sh` | you | Tries `mkrelease.sh` and `mksources.sh` with tiny made-up packages: seconds, no network |
| `test-live.sh` | root  | Starts such an image in a virtual machine and signs in |
| `test-bios.py` | you   | Starts such an image in QEMU, with a BIOS and with UEFI, and looks at the screen |
| `ports/`      | —      | The FreeBSD ports: `x11-wm/freebsd-x`, `graphics/freebsd-x-kmod`, `net/freebsd-x-shares`; `ports/update.sh` pins them |

Trying it on a machine other than the development laptop:
[ANOTHER-MACHINE.md](ANOTHER-MACHINE.md) (what to take, what to try, and
`hwreport` for the report to bring back).

## Install the desktop

```sh
packaging/mkpkg.sh                       # as you: build, then package out/
sudo packaging/install.sh                # as root: install the newest package
startx                               # as you, on a console
```

`mkpkg.sh` runs `ninja` on the build folder (`-C`, default `out`; `-n` skips
the build), stages it with `meson install --destdir`, adds the `xsessiond` and
`xblued` rc.d scripts, leaves out the smoke-test binaries, and records as
dependencies the packages that own every library the binaries link against
directly. The version is the project's plus a timestamp
(`1.0.0.202612150700`), so each snapshot is an upgrade of the last. `-V` sets
it.

`install.sh` first keeps the system as it is, on ZFS: a boot environment named
`freebsdx-<installed version>`, the newest three of them. If an update goes
wrong, choose it under "Boot Environment" in the boot menu. Personal files
(`/home`) are not part of it, so they stay as they are.

It then installs with `pkg add`. pkg tracks every file, so upgrades and
removal are clean, and it fetches missing dependencies. Then it:

- enables `xsessiond` and `xblued` in `rc.conf`;
- lets only `/usr/local/bin/freebsdx` use them. A compositor in a
  user-writable build folder is refused, because it could be replaced with
  anything. To run a desktop from a build folder again, use
  `scripts/xsessiond-install.sh`, which allows the dev builds;
- restarts both services, so the new version runs without a reboot. If someone
  is signed in it asks first, because their desktop closes (`-r`: don't ask).
  With no terminal to ask on, or after a no, it only installs. A desktop
  started with `startx` is left alone, and it prints what to run.
  `test-install.sh` tries these cases with stand-in commands.

`-n` shows what it would do without doing it. `sudo packaging/install.sh -u`
removes the packages and their `rc.conf` settings.

## A package repository

`mkrepo.sh` turns the packages in `dist/` into a signed pkg(8) repository.
Machines that use it install and upgrade FreeBSD-X with `pkg`, like any
other software, and pkg refuses an index not signed by the repository's
key.

```sh
openssl genrsa -out freebsd-x-repo.key 4096        # once; keep it private
openssl rsa -in freebsd-x-repo.key -pubout -out freebsd-x-repo.pub
packaging/mkrepo.sh -k freebsd-x-repo.key          # → dist/repo
```

Serve `dist/repo` over HTTPS as it is. It holds `<ABI>/latest/` (the
packages and their signed index) and `FreeBSD-X.conf`. On each machine:

```sh
# FreeBSD-X.conf, with REPO_URL set to where dist/repo is served:
sudo cp FreeBSD-X.conf /usr/local/etc/pkg/repos/
sudo cp freebsd-x-repo.pub /usr/local/etc/ssl/
sudo pkg update && sudo pkg install freebsd-x
```

Then `pkg upgrade` brings each new snapshot, and so does the desktop: Package
Updates has Check, and Update when there is a new one. `xsessiond` runs
`/usr/local/libexec/freebsdx-update` for it as root, which updates only
`freebsd-x`, the libraries it needs and `freebsd-x-kmod`, only from the signed repository named
`FreeBSD-X`, after making a boot environment to go back to. Where FreeBSD itself is
packages (a computer installed from the stick), it installs FreeBSD's security
updates too, from FreeBSD's own signed repository of that release. `install.sh` is
still needed once, for the services and `rc.conf`.

`DIR` can be a folder on the machine too (`file:///…` as REPO_URL).
`test-repo.sh` tries all of this in a temporary folder, as a normal user.

## Debug info

The package's binaries keep their symbol tables, so crash backtraces name
functions, but not their DWARF, which is about 95% of their size.
`mkpkg.sh -g` puts it in `freebsd-x-dbg`, under `/usr/local/lib/debug`.
Install both together:

```sh
sudo packaging/install.sh dist/freebsd-x-<v>.pkg dist/freebsd-x-dbg-<v>.pkg
```

lldb looks in `/usr/lib/debug` by default. Add the packages' folder:

```
settings append target.debug-file-search-paths /usr/local/lib/debug
```

## The xdrm kernel driver

```sh
packaging/mkkmod.sh                                  # as you
sudo packaging/install.sh dist/freebsd-x-kmod-<v>.pkg
```

`freebsd-x-kmod` holds `xdrm.ko`, `xdrm_fb.ko` and `xdrm_intel.ko` and puts
them in `/boot/modules`, then updates `linker.hints`. It never loads them and
changes no boot setting (`kld_list`, `loader.conf`). Which display driver runs
stays your choice.

- **Built from a commit, not the working copy.** `mkkmod.sh` builds xdrm's
  `HEAD`, or the commit given with `-r`, from a `git archive`, so uncommitted
  edits and leftover objects never get into the package.
- **Tied to the kernel.** Kernel modules only work with the kernel they were
  built for. `mkkmod.sh` stops unless `/usr/src` matches the running kernel,
  and `install.sh` refuses a package built for another one.
- **Versioned to sort correctly.** The version is
  `0.1.<__FreeBSD_version>.<commit date>`, so both a kernel upgrade and a newer
  commit count as upgrades.

## A live USB stick, and installing from it

```sh
packaging/make-live.sh -i FreeBSD-15.2-RELEASE-amd64-memstick.img -w /new/folder
sudo dd if=/new/folder/FreeBSD-X-live.img of=/dev/daX bs=1m conv=sync   # erases the stick
```

It starts FreeBSD-X from the stick, on a computer with UEFI, or with a BIOS to look
around only (installing there is for later). The desktop starts by
itself, as `live` (password `live`, should anything ask), and changes nothing on
the computer. It draws without the graphics chip, so it is slower than an
installed desktop. "Install FreeBSD-X" there puts it on a disk, from the packages
the stick carries (no network needed): the whole disk, after one page that says
what will be erased. The base system comes from FreeBSD's installer image,
everything else from `dist/` and pkg's cache; the image is about 3 GB.

To test it, make the image with `-T` and then, each in a virtual machine (bhyve,
so as root), with pictures and logs kept:

```sh
sudo sh packaging/test-live.sh image.img /new/results        # starts, signs out and in
sudo sh packaging/test-installer.sh image.img /new/results   # installs, starts from the disk, signs in
sudo sh packaging/test-installer.sh -e image.img /new/results   # the same with the disk encrypted
```

Without root, in QEMU (`pkg install qemu-nox11`), whether its desktop shows on a
computer with a BIOS and on one with UEFI, about a minute each:

```sh
packaging/test-bios.py image.img /new/results
```

A `-T` image installs by itself, without asking, onto the test's own made-up disk
and no other: it is for these tests, never for a stick.

## A release

`mkrelease.sh` makes the files of a release, as one GitHub release holds them: the
stick's packages as a `pkg` repository (its catalogue signed with your key), the
live image compressed and in parts under 2 GiB, and `SHA256SUMS`. It publishes
nothing; uploading them is up to you.

```sh
packaging/mksources.sh -r <work>/root/usr/local/share/freebsdx-live/packages -o sources/
packaging/mkrelease.sh -r <work>/root/usr/local/share/freebsdx-live/packages \
    -i freebsd-x-live.img -S sources/ -s /path/to/your/private.key -o release/
```

`mksources.sh` fetches the source code of the packages under the GPL, LGPL, MPL, CDDL
and GFDL (some 670 MB): each port as it was when its package was built, with its patches,
and its archives, checked against the port's checksums; and of FreeBSD-X's own ffmpeg. Whoever passes on those programs
must pass that on too, so a signed release isn't made without it.

An installed computer finds its updates because the stick was made with the public half
of that key: `make-live.sh -K freebsd-x.pub` puts `freebsd-x-updates` (`mkupdates.sh`) on
it, and the installer on the computer. `mkrelease.sh` checks that the stick has the very
key the release is signed with, and looks where the release will be.

`<work>` is `make-live.sh`'s work folder. The key stays with you: never in a
repository. Without `-s` the release is for trying only. A release has no folders
and GitHub changes names with a comma in them, so the packages are renamed and the
catalogue made after that; `pkg` (and Recovery's reinstall) then use
`https://github.com/freebsd-x/packaging/releases/latest/download` as the url, with
`freebsd-x.conf` and `freebsd-x.pub` from the release.

## Ports

`ports/` is a ports overlay with two ports. They build from the GitHub
repos, not from a checkout:

| Port | Builds |
|------|--------|
| `x11-wm/freebsd-x`       | the desktop: one meson build over the manifest's repos, each a `GH_TUPLE` pinned to a commit |
| `graphics/freebsd-x-kmod` | the xdrm kernel modules (`USES=kmod`), versioned by the kernel they are built for |
| `net/freebsd-x-shares` | `xsmb`, built from one file of `xserver`, with the `protocol` and `build` commits named; needs Samba |

The desktop port fetches each repo into the manifest's path and links the
build repo's `meson.build` to the top, as `repo sync` does. It passes
`-Dtests=disabled`, so it builds no tests, and with the default release build
the binaries are stripped.

To move the ports to the latest pushed commits (as you, after pushing):

```sh
packaging/ports/update.sh      # pin origin/main of every repo, set versions,
                               # fetch the tarballs, rewrite distinfo
```

Only pushed commits can be fetched, so `update.sh` pins `origin/main` and
names any repo with commits not pushed yet.

The port's `pkg-plist` names every file it packages; one that isn't there is
left out without a word. `mkpkg.sh` says when its package and that list differ,
and `ports/plist.sh PKG` rewrites the list from the package. What is done after
installing (the sign-in screen's account, the log, the font cache) is the
port's `pkg-install`, which `mkpkg.sh` uses too.

Build them with poudriere, using `ports/` as an overlay:

```sh
poudriere ports -c -p fbx -m null -M /path/to/packaging/ports
poudriere bulk -j <jail> -O fbx x11-wm/freebsd-x graphics/freebsd-x-kmod net/freebsd-x-shares
```

Or straight from the overlay, without poudriere:

```sh
cd packaging/ports/x11-wm/freebsd-x && make package
```
