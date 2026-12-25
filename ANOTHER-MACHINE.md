# Trying FreeBSD-X on another machine

FreeBSD-X has been tested on one laptop (Intel UHD 620). This is how to try it
on another, ideally one with AMD graphics, and bring back what's needed to fix
what doesn't work.

There are two ways: a USB stick that installs FreeBSD-X by itself (new, and so
far tried only in a virtual machine), or the package on a FreeBSD you install
yourself.

## From a USB stick

1. Make the stick: `packaging/make-live.sh` (see the README), then `dd` the image
   to a stick of 4 GB or more.
2. Start the other machine from it (UEFI; turn Secure Boot off). The desktop
   comes up by itself. Nothing on the machine is changed so far: look around.
3. "Install FreeBSD-X" asks for the language and keyboard, the disk, your name
   and password, and the time zone, then shows one page with the disk that will
   be erased. After it's done, restart and take the stick out.

What to know before trying it on a machine that matters:

- It takes the **whole disk**. Nothing else on it survives.
- An old BIOS can't start the stick (UEFI only).
- The installed system draws without the graphics chip, as the stick does: it
  works, slower. Add the chip's driver afterwards as in step 2 of "Set it up"
  below (for AMD that needs a network).
- Newer Intel Wi-Fi cards have no firmware on the stick: use a cable for those.

Then go on at "What to try".

## What to take

For the other way, from this machine's `packaging/dist/`:

- `freebsd-x-<version>.pkg`: the desktop (built by `mkpkg.sh`);
- `freebsd-x-kmod-<version>.pkg`: the xdrm driver, for Intel graphics only.
  It is built for one kernel, so the other machine must run the same
  FreeBSD release and patch level (`freebsd-version -k`);
- `install.sh` from this folder.

## Set it up

1. Install FreeBSD 15.1 (UEFI boot) with a user account, and bring it up to
   the same patch level: `freebsd-update fetch install`.
2. Graphics driver:
   - **AMD:** `pkg install drm-kmod`, then `sysrc kld_list+=amdgpu` (older
     Radeon cards: `radeonkms`), then reboot.
   - **Intel:** either `pkg install drm-kmod` and `sysrc kld_list+=i915kms`, or
     the xdrm package: give it to `install.sh` and load `xdrm_intel`.
   - **NVIDIA:** not expected to work yet. Try `nvidia-drm` if you like, and
     send the report.
3. `sudo sh install.sh freebsd-x-<version>.pkg` (pkg fetches what it needs).
4. Log out of any X session; on a text console, as your user: `fbx-startx`.

## What to try

Write down what happens at each step: works, looks wrong (a photo helps), or
fails.

1. The login screen appears; logging in reaches the desktop.
2. The launcher opens; Files, Text Editor, Settings and Terminal open, take
   typing and close.
3. Text is sharp; Settings > Display scale (100%, 150%, 200%) changes it.
4. The browser loads a page; a video plays with sound.
5. Brightness and volume keys; Wi-Fi in Settings.
6. Close the lid or `acpiconf -s 3`, wake it: the desktop comes back by
   itself, without moving the mouse.
7. An external monitor: plugging it in shows the desktop on it.
8. Ctrl+Alt+F1 to a console and Ctrl+Alt+F9 back.
9. Bluetooth (Settings), if the machine has it.
10. A phone or camera on USB: a notice says it's connected. On an Android
    phone, unlock it and choose File transfer, then press Open: Files shows
    its storage. Copy a photo off it, copy a file onto it, then Eject. (Nothing
    to install: FreeBSD-X talks to it itself.) Note the make and model.

## Bring back

Run `fbx-hwreport` as your user after a session (it reads the last session's
log) and send the file it writes, plus your notes. If the desktop never
appeared, also send `~/.local/state/freebsdx/freebsdx.log` and the output of
`dmesg`.
