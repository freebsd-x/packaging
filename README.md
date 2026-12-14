# packaging

How FreeBSD-X gets onto a machine: the FreeBSD package, its installer, app
release bundles and boot images. Developer and test tools live in
[scripts](https://github.com/freebsd-x/scripts), not here.

| File          | Run as | What it does |
|---------------|--------|--------------|
| `mkpkg.sh`    | you    | Builds `dist/freebsd-x-<version>.pkg` from a meson build folder (`-g`: also `freebsd-x-dbg`) |
| `mkkmod.sh`   | you    | Builds `dist/freebsd-x-kmod-<version>.pkg`: the xdrm kernel modules |
| `install.sh`  | root   | Installs or upgrades the packages, sets up the services; `-u` removes them |
| `release.sh`  | you    | Packs every app as an `.xpkg` bundle, signs them, writes `catalog.json` |
| `make-iso.sh` | root   | Builds a bootable FreeBSD-X ISO |
| `make-usb.sh` | root   | Builds a USB image from the ISO's staged root |

## Install the desktop

```sh
packaging/mkpkg.sh                       # as you: build, then package out/
sudo packaging/install.sh                # as root: install the newest package
fbx-startx                               # as you, on a console
```

`mkpkg.sh` runs `ninja` on the build folder (`-C`, default `out`; `-n` skips
the build), stages it with `meson install --destdir`, adds the `xsessiond` and
`xblued` rc.d scripts, leaves out the smoke-test binaries, and records as
dependencies the packages that own every library the binaries link against
directly. The version is the project's plus a timestamp
(`1.0.0.202612150700`), so each snapshot is an upgrade of the last. `-V` sets
it.

`install.sh` installs with `pkg add`. pkg tracks every file, so upgrades and
removal are clean, and it fetches missing dependencies. Then it:

- enables `xsessiond` and `xblued` in `rc.conf`;
- lets only `/usr/local/bin/freebsdx` use them. A compositor in a
  user-writable build folder is refused, because it could be replaced with
  anything. To run a desktop from a build folder again, use
  `scripts/xsessiond-install.sh`, which allows the dev builds;
- restarts both services, unless a desktop is running. If one is, it prints
  the command to run after you stop the desktop.

`-n` shows what it would do without doing it. `sudo packaging/install.sh -u`
removes the packages and their `rc.conf` settings.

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

## Not yet

- A ports `Makefile` for the FreeBSD ports tree.
