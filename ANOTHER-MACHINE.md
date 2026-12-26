# Trying FreeBSD-X on another machine

FreeBSD-X is used on one laptop (Intel UHD 620) and an iMac (Radeon). This is how
to try it on another, ideally a newer one with AMD graphics, and bring back what's
needed to fix what doesn't work.

There are two ways: a USB stick that installs FreeBSD-X by itself (new, and so
far tried only in a virtual machine), or the package on a FreeBSD you install
yourself.

## From a USB stick

1. Make the stick: `packaging/make-live.sh` (see the README), without `-T`, which
   is for the virtual machine tests only: such an image signs out by itself. Then
   `dd` it to a stick of 4 GB or more.
2. Start the other machine from it (turn Secure Boot off). The desktop comes up by
   itself. Nothing on the machine is changed so far: look around. If this is all
   you want to try, go on at "What to try", and switch it off when you're done.
3. "Install FreeBSD-X" asks for the language and keyboard, the disk, your name
   and password, and the time zone, then shows one page with the disk that will
   be erased. After it's done, restart and take the stick out. If it fails, "Show
   details" says what it did: take a photo of the end of it.
4. Hold on to the stick. The installed system has Recovery too: in the boot menu,
   and by itself when the desktop didn't come up twice. Try that once if you can.

What to know before trying it on a machine that matters:

- It takes the **whole disk**. Nothing else on it survives.
- A computer with an old BIOS starts the stick, to look around, but don't install
  on it: that needs UEFI.
- The stick draws without the graphics chip, so slowly. The installed system uses
  our own Intel driver on 7th generation chips and the 8th's UHD 620 (never yet
  tried on a computer the installer set up). On any other chip it draws as the
  stick does; add the chip's driver afterwards as in step 2 of "Set it up" below
  (for AMD that needs a network).
- The firmware for newer Wi-Fi cards (Intel, Realtek, MediaTek, Qualcomm) is on
  the stick and gets installed, but no such card was ever tried. Have a cable at
  hand, and note the card: `pciconf -lv | grep -B3 -A1 network`.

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

Run `fbx-hwreport` as your user after a session, on the stick as well, in
Terminal (it reads the last session's log; on the stick copy the file off before
you switch off, or keep the stick, which keeps it) and send the file it writes, plus your notes. If the desktop never
appeared, also send `~/.local/state/freebsdx/freebsdx.log` and the output of
`dmesg`.
