# CLAUDE.md — Axyl Linux (Raspberry Pi branch)

This file is the authoritative reference for all future Claude sessions in this
repository. Follow every rule here precisely and consistently.

---

## Project Overview

**Axyl Linux for Raspberry Pi** is a dd-able 8 GiB `.img.xz` that boots to a
text console on `tty1` (HDMI or an attached 3.5" SPI panel), with
NetworkManager, SSH, and a Pi-native installer that writes the same system to
an NVMe or USB SSD. There is no Hyprland/Wayland desktop, display manager or
graphical target.

| Board | Status | Boot media |
|---|---|---|
| Raspberry Pi 4B | supported | SD, USB (EEPROM boot order) |
| CM4 / CM5 | supported | eMMC, NVMe, USB |
| Raspberry Pi 5 | experimental | SD, NVMe (PCIe HAT), USB |

- Base: **Arch Linux ARM (aarch64)** + **systemd**. There is no Artix/runit
  variant on ARM.
- Boot: stock Pi firmware (`config.txt`, `cmdline.txt`, `Image`,
  `initramfs-linux.img`). No GRUB, no UEFI, no `archiso`.
- Build host: **aarch64 only**, inside Docker. CI uses `ubuntu-24.04-arm`.

**Branch model:** `pi` is created from `master` and never merges back. The x86
ISO tree (`archiso/`, `artixiso/`, x86 Dockerfiles, syslinux, efiboot, GRUB,
`tools/reassemble-iso.sh`) exists only on `master`. `skel/` is shared and is
**owned by master** — see [skel sync](#skel-sync-non-negotiable).

---

## Repository Layout

```
pi/
  pacman.conf                ALARM repositories: [core] [extra] [alarm]
  mirrorlist                 ALARM mirrors for pacstrap and installed systems
  packages                   package set pacstrapped into the image
  packages.target            package set axyl-install pacstraps onto a new disk
  boot/config.txt            firmware config: SPI panel, Pi 5 PCIe
  boot/cmdline.txt           root=PARTUUID template (build substitutes it)
  boot/overlays/             axyl-waveshare35.dts/.dtbo (SPI console panel)
  customize_rootfs.sh        chroot hook, runs after pacstrap inside the image
  rootfs/                    overlay copied verbatim into the image root
    etc/
      axyl/variant           "pi"
      os-release             Axyl branding (IMAGE_ID=axyl-pi)
      issue
      mkinitcpio.conf        Pi storage modules, zstd initramfs
      pacman.d/hooks/99-axyl-os-release.hook
      NetworkManager/conf.d/99-axyl-wifi-powersave.conf
                             disable Wi-Fi power saving on brcmfmac
      sysctl.d/99-zram.conf
      systemd/zram-generator.conf
      systemd/system/axyl-growroot.service
      systemd/system/axyl-seed.service
    usr/local/bin/
      axyl-install           Pi-native installer (NVMe/USB SSD)
      axyl-setup             post-install repair helper
      axyl-seed              apply /boot/wpa_supplicant.conf and custom.toml
      axyl-growroot          grow the root partition on first boot
      axyl-mirrorlist        benchmark ALARM mirrors and rewrite mirrorlist
      axyl-update            refresh mirrorlist then run pacman -Syu

skel/                        shared /etc/skel, synced from master
docker/Dockerfile.pi         ALARM aarch64 root filesystem (builder)
tools/build-pi-image.sh      image assembly; runs inside the builder container
tools/sync-skel.sh           git checkout origin/master -- skel/
tools/reassemble-image.sh    join split release assets and verify the .sha256
tools/qmp.py                 QMP helper for headless QEMU testing
build.sh                     docker build + docker run of the image builder
flash.sh                     SD/USB writer: checksum, read-back, Wi-Fi seed
test.sh                      qemu-system-aarch64 -M virt smoke test
setup.sh                     host prep (docker, optional qemu/mtools)
pi-audit-fixes-2026-12-16.md device audit notes (ownership, mirrors, powersave)
docs/screenshots/            legacy desktop screenshots (unused)
.github/workflows/build-pi.yml
```

---

## Build System

### `build.sh`

1. Requires `uname -m == aarch64` and a running Docker daemon.
2. Builds `axyl-pi-builder:latest` from `docker/Dockerfile.pi` (`--pull`, plus
   `--no-cache` when `AXYL_NO_CACHE=1`).
3. Clears `axyl-out/pi/` of old images, checksums and manifests.
4. Runs `docker run --rm --privileged -v <repo>:/src:ro -v axyl-out/pi:/out`
   with `AXYL_VERSION`, `AXYL_SRC=/src`, `AXYL_OUT=/out`.
5. `chown`s the output back to the invoking uid/gid.

`AXYL_VERSION` defaults to `date +%Y.%m.%d` and is validated against
`[0-9A-Za-z._+-]`. CI passes the tag without its `pi-v` prefix.

Output: `axyl-out/pi/axyl-pi-<version>-aarch64.img.xz` + `.sha256` +
`axyl-pi-manifest.txt` (`variant`, `version`, `image`, `sha256`, `arch`,
`built_utc`, `profile`).

### `docker/Dockerfile.pi`

Two stages and **no `RUN` on the ALARM rootfs**: an Alpine stage downloads
`http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz` and unpacks
it, and `FROM scratch` copies the tree in. This keeps the image layer as the
upstream tarball and avoids any dependency on a shell existing during the
build.

Build tooling (`arch-install-scripts`, `dosfstools`, `e2fsprogs`, `parted`,
`gptfdisk`, `cloud-utils`, `xz`, `util-linux`) is installed by
`tools/build-pi-image.sh` at run time, after `pacman-key --init` and
`pacman-key --populate archlinuxarm`. Do not move that work into the
Dockerfile: `pacman -Syy` inside a build layer bakes mirror state into the
image and cannot be retried.

### `tools/build-pi-image.sh`

1. Refuses to run on anything but aarch64.
2. Prepares the builder (keyring, `pi/pacman.conf`, `pi/mirrorlist`, tooling).
3. `truncate -s 8G` (override with `AXYL_IMAGE_SIZE`), `parted` MBR:
   partition 1 FAT32 1–513 MiB (boot flag), partition 2 ext4 513 MiB–100 %.
4. `losetup -Pf`, `mkfs.fat -F32 -n AXYLBOOT`, `mkfs.ext4 -F -L AXYLROOT`,
   mount at `/mnt`-style `$WORK/root`.
5. `pacstrap -C pi/pacman.conf -K` the `pi/packages` list.
6. Restores `pi/pacman.conf` and `pi/mirrorlist` over the package defaults.
7. Copies `skel/. → /etc/skel/` and `pi/rootfs/. → /` with
   `cp -a --no-preserve=ownership`, then enforces `root:root` and modes on
   `/`, `/usr`, `/usr/lib/os-release`, `/etc` and `/usr/local`. Plain `cp -a`
   would leak the checkout's uid (1001) onto `/` and `/usr` and follow the
   `/etc/os-release` symlink into `/usr/lib/os-release`. (`/` mode is later set
   to 555 by systemd's `root.conf` tmpfiles rule; only ownership is repaired.)
8. Installs the boot templates, the SPI overlay and `packages.target` into
   `/usr/local/share/axyl/`, then runs `pi/customize_rootfs.sh` under
   `arch-chroot` and deletes it. After the chroot it asserts `/`, `/usr`,
   `/usr/lib/os-release`, `/etc` and `/usr/local/bin` are `0:0` and that
   `/usr` is mode 755.
9. Writes `/boot/config.txt` and `cmdline.txt` with the root `PARTUUID`, and
   installs `/boot/overlays/axyl-waveshare35.dtbo`.
10. Copies `/boot/dtbs/broadcom/*.dtb` to the boot-partition root, then fails
    the build if `Image`, `initramfs-linux.img`, `config.txt`, `cmdline.txt`,
    `start4.elf`, `fixup4.dat`, `bcm2711-rpi-4-b.dtb` or
    `overlays/axyl-waveshare35.dtbo` are missing; warns if the Pi 5 device tree
    is absent.
11. `xz -T0` (level 6, `AXYL_XZ_LEVEL`), writes `.sha256` and the manifest.

`trap cleanup EXIT` unmounts `/boot` and the root, detaches the loop device,
and removes the temporary work directory and raw image.

---

## Image Layout

```
/dev/mmcblk0
  p1  512 MiB  FAT32  AXYLBOOT   config.txt, cmdline.txt, Image,
                                 initramfs-linux.img, start*.elf, fixup*.dat,
                                 overlays/, bcm271* firmware
  p2  rest     ext4   AXYLROOT   /
```

- MBR (msdos) label, partition 1 has the boot flag. The Pi firmware needs
  `bootcode.bin`/`start*.elf` on a FAT partition; there is no ESP and no
  `efi` flag.
- `config.txt` is shipped from `pi/boot/config.txt`; `cmdline.txt` is
  `root=PARTUUID=<p2 uuid> rootfstype=ext4 rootwait rw quiet zswap.enabled=0
  console=tty1`.
- `axyl-waveshare35.dtbo` is built from `pi/boot/overlays/axyl-waveshare35.dts`
  and enables the 3.5" ILI9486 panel as a legacy fbcon output on tty1. It
  targets `/soc/spi@7e204000` by path and supplies `cs-gpios` because ALARM's
  upstream DTB labels the controller `spi`, not `spi0`.
- The boot chain is split across packages: `raspberrypi-bootloader` provides
  `bootcode.bin`/`start*.elf`/`fixup*.dat`, `raspberrypi-overlays` provides
  `overlays/*.dtbo`, and `linux-aarch64`
  provides `Image`, the initramfs and every board's DTB under
  `/boot/dtbs/<vendor>/`. `firmware-raspberrypi` supplies the Pi-specific
  `brcmfmac` Wi-Fi/Bluetooth firmware in `/usr/lib/firmware/updates/brcm/`.
- The firmware only reads the board DTB from the root of the boot partition,
  so `tools/build-pi-image.sh` and `axyl-install` copy
  `/boot/dtbs/broadcom/*.dtb` to `/boot/`. A kernel upgrade refreshes
  `/boot/dtbs` but not those copies; they stay valid across upgrades.
- The root filesystem is 8 GiB in the image and grows to the card's size on
  first boot (`axyl-growroot`).

### `pi/boot/config.txt`

```
arm_64bit=1
kernel=Image
initramfs initramfs-linux.img followkernel
disable_overscan=1
disable_splash=1
[pi5]
dtparam=pciex1
[all]
dtoverlay=axyl-waveshare35
```

- `kernel=Image` (not `kernel8.img`) matches the ALARM package layout.
- `initramfs … followkernel` keeps the initramfs adjacent to the kernel.
- There is no `vc4-kms-v3d`, CMA reservation or audio parameter: the image is
  console-only and the firmware/SPI framebuffer carries `tty1`.
- `dtoverlay=axyl-waveshare35` binds `fb_ili9486` to SPI0 as `fb0` for the
  tty1 console. Remove the line for an HDMI-only system.
- `[pi5] dtparam=pciex1` enables the PCIe connector for NVMe HATs.

### `pi/rootfs/etc/mkinitcpio.conf`

`MODULES=(sdhci mmc_block nvme pcie_brcmstb xhci_pci usb_storage ext4
virtio_blk virtio_pci)`, `HOOKS=(base udev autodetect modconf kms keyboard
block filesystems fsck)`, `COMPRESSION="zstd"`.

Every storage path the installer can target must be in `MODULES`: SD
(`sdhci`/`mmc_block`), NVMe (`nvme`/`pcie_brcmstb`), USB (`xhci_pci`/
`usb_storage`), and virtio for the QEMU smoke test. `archiso` and
`archiso_loop_mnt` do not exist here — this is not a live ISO.

---

## `customize_rootfs.sh` — execution order

Runs inside an aarch64 chroot after `pacstrap`, before the image is sealed.

1. `pacman-key --init` and `pacman-key --populate archlinuxarm` — must be first.
2. Locale (`en_US.UTF-8`), `KEYMAP=us`, timezone `Asia/Manila`. `hwclock
   --systohc` is allowed to fail: the Pi has no RTC.
3. Hostname `axyl` and `/etc/hosts`.
4. Branding: `install -Dm644 /etc/os-release /usr/lib/os-release`.
5. `systemctl enable`: NetworkManager, getty@tty1, bluetooth,
   systemd-timesyncd, fstrim.timer, earlyoom, `axyl-growroot`, `axyl-seed`,
   `sshd`; `disable NetworkManager-wait-online` and getty@tty2;
   `set-default multi-user.target`.
6. `groupadd -f` for wheel/audio/video/render/input/storage/optical/network,
   then `useradd -m -G … -s /bin/zsh axyl` (copies `/etc/skel`).
7. Passwords `axyl`/`axyl`, lock root, passwordless sudo via
   `/etc/sudoers.d/10-wheel` (mode 0440).
8. `chmod 0755` the `/usr/local/bin` scripts (the overlay is copied without
   modes); keep only the Pi scripts and the shared `timer` helper.
9. `mkinitcpio -P`.
10. `pacman -Scc --noconfirm`.

Every new executable must be added to the `chmod` loop **and** to
`axyl-install`'s `copy_payload` if installed systems need it.

---

## Session Chain

```
systemd → getty@tty1 (text console on HDMI or the SPI panel)
systemd → sshd (remote console)
```

- The default target is `multi-user.target`; there is no `graphical.target`
  session, display manager, greetd, Hyprland, Wayland or X11.
- The shared `skel/` tree still carries desktop dotfiles from `master`; they
  are copied to `/etc/skel` and the user home but are inert without the
  desktop packages.
- There is no `startx`, no `.xinitrc`, and no X11 session.
- Console login is `axyl`/`axyl` (passwordless sudo on the image); the root
  account is locked and SSH is enabled.

---

## First Boot

`axyl-growroot.service` (oneshot,
`ConditionPathExists=!/var/lib/axyl/grown`):

- resolves the root block device, its parent disk and partition number;
- `growpart <disk> <part>` (falls back to `parted resizepart`), `partx -u`,
  `resize2fs`;
- touches `/var/lib/axyl/grown` only after verifying the filesystem fills the
  partition; otherwise the unit fails and retries on the next boot.

`axyl-seed.service` (oneshot, `Wants/After=NetworkManager`):

- `/boot/wpa_supplicant.conf` → `nmcli device wifi connect` (ssid/psk/hidden);
- `/boot/custom.toml` (Raspberry Pi Imager) → `[wifi]` and `[system] hostname`,
  parsed with `python` + `tomllib` and passed through `shlex.quote`;
- both files are deleted after a successful apply.

There is no display detection or greetd start-up; the console stays on
`getty@tty1` regardless of HDMI/SPI attachment.

---

## Installer (`axyl-install`)

```bash
sudo axyl-install                                    # interactive
sudo axyl-install --auto --disk /dev/nvme0n1 --yes --password '...'
```

Options: `--auto`, `--disk`, `--password`/`AXYL_PASSWORD`, `--yes`, `--user`,
`--hostname`, `--timezone` (defaults `axyl`/`axyl`/`Asia/Manila`).

Safety rules that must not be relaxed:

- preflights every required payload file before the target disk is erased;
- refuses non-block devices, non-whole disks and virtual/optical/eMMC boot
  devices;
- refuses any disk in use by the running system (`/`, `/boot` or swap via
  `findmnt`/`swapon` → `lsblk PKNAME`);
- refuses disks below 8 GiB and disks with mounted partitions;
- **USB targets are allowed** (no `--allow-usb` gate) because the Pi has no
  other way to install to one, but the live SD card is still refused;
- `--auto` requires `--yes`.

Flow: `wait_network` → `validate_disk`/`choose_disk` → `confirm_erase` (typing
`ERASE`) → `partition_disk` (MBR, 512 MiB FAT32 `AXYLBOOT`, ext4 `AXYLROOT`,
mount `/mnt` + `/mnt/boot`) → `install_packages` (`pacstrap -K`, retry without
`-K`, `genfstab -U`, `noatime`, `fmask=0077,dmask=0077`) → `copy_payload`
(skel, axyl-install, axyl-setup, axyl-mirrorlist, axyl-update, axyl-seed and
its unit, os-release symlink, variant, pacman.conf, mirrorlist, hook,
mkinitcpio.conf, NetworkManager powersave conf and existing
`*.nmconnection` profiles, boot templates, SPI overlay, zram/sysctl,
hostname/hosts/locale) → `configure_system` (groups, useradd, chpasswd, lock
root, wheel sudo, timezone, locale-gen, services incl. `axyl-seed`,
`set-default multi-user.target`) → `install_initramfs` (`mkinitcpio -P`) →
`write_boot_config` (DTBs at the boot root,
`/boot/overlays/axyl-waveshare35.dtbo`, config.txt + cmdline.txt with the new
`PARTUUID`, fatal check for the whole boot chain, Pi 5 device-tree warning) →
unmount.

The installer never touches the running SD system, installs no bootloader, and
does not keep passwordless sudo on the target.

**Pi 4 USB boot** needs a one-time EEPROM boot-order change; the installer
cannot make it and only warns. Document it, never claim it works unattended.

---

## Console System

The Pi image is intentionally headless:

- no Hyprland, Wayland, X11, greetd or display manager;
- no audio stack, browser, fonts, icon themes, portals, Flatpak or gaming
  packages;
- console login on `getty@tty1` (HDMI or the 3.5" SPI panel), SSH enabled, and
  `multi-user.target` as the default;
- CLI/TUI tools (`zsh` + Starship, Neovim/Vim/Nano, Ranger, fastfetch, btop,
  git/curl/wget/python/ripgrep/fd/fzf/jq/tree-sitter) stay installed.

The shared `skel/` tree still contains desktop dotfiles and theme scripts from
`master`. They are copied to `/etc/skel` and the user home but are not started
and do not require desktop packages. Do not edit `skel/` on this branch; it is
owned by `master`.

---

## Packages

`pi/packages` is the image; `pi/packages.target` is what `axyl-install`
pacstraps. Keep them in sync when a runtime dependency changes — the only
intentional differences are `cloud-utils` (image-only: `growpart`) and the
build-only tooling.

Key groups: base + `linux-aarch64` + `linux-firmware` +
`raspberrypi-bootloader raspberrypi-overlays firmware-raspberrypi` +
`archlinuxarm-keyring` + `mkinitcpio`; install/boot `arch-install-scripts
dosfstools e2fsprogs exfatprogs ntfs-3g parted gptfdisk` (+ `cloud-utils`);
network `networkmanager wpa_supplicant iw wireless-regdb bluez bluez-utils
openssh`; power `zram-generator earlyoom`; shell/apps `zsh
zsh-autosuggestions zsh-syntax-highlighting zsh-completions starship neovim vim
nano ranger fastfetch btop`; dev `git curl wget python ripgrep fd fzf jq
tree-sitter`; compatibility `nss` (required by NetworkManager); storage/CLI
`udisks2 polkit procps-ng psmisc util-linux rsync pv less man-db man-pages
bash-completion zip unzip 7zip`.

**Not installed (no desktop):** `hyprland`, `greetd`, `xorg-xwayland`, `waybar`,
`mako`, `hyprlock`, `hypridle`, `hyprpicker`, `rofi`, `foot`, `mesa`,
`vulkan-*`, `alsa-*`, `pipewire*`, `wireplumber`, `pavucontrol`, `playerctl`,
`brightnessctl`, `libnotify`, `gamescope`, `gamemode`, `flatpak`, KDE/Dolphin,
Qt/portal/theme/font/browser packages, Wayland screenshot/clipboard tools, and
GUI media viewers (`imv`, `mpv`, `zathura`). `polkit` stays because `udisks2`
requires it; `polkit-gnome` is not installed.

**Not available on ALARM** (do not add, do not vendor): `brave-bin`,
`mangohud`, `rofi-emoji`, `rpi-eeprom`, `reflector`, `archiso`,
`raspi-config`, `growpart` (use `cloud-utils`), `lib32-*`. `rpi-eeprom` in
particular is absent: never write `rpi-eeprom-config` into a script.

`pi/pacman.conf` uses `Architecture = aarch64`, `ParallelDownloads = 4`, and
`SigLevel = Required DatabaseOptional`; `[alarm]` is a real, mirrored
repository on ALARM (unlike on the x86 Artix build, where `[artix]` is
internal and must never be used).

---

## skel sync (non-negotiable)

`skel/` is shared with `master` and is **owned by master**. On this branch:

- Never edit files under `skel/` and commit them — the next sync overwrites
  them. Make the change on `master`, then sync.
- `./tools/sync-skel.sh` runs `git fetch origin master`, removes `skel/`, and
  `git checkout origin/master -- skel/`. It refuses to run if `skel/` has
  uncommitted changes; `--force` discards them.
- `skel/` is copied verbatim into the Pi image and user homes. Its desktop
  dotfiles remain inert because the desktop packages are not installed; do not
  prune or rewrite them on this branch.
- Pi-only behaviour belongs in scripts under `pi/rootfs/usr/local/bin/` or in
  `pi/customize_rootfs.sh` / `axyl-install`, never in `skel/`.

---

## Coding Rules

- Shell scripts: `#!/usr/bin/env bash` and `set -euo pipefail`; POSIX helpers
  under `skel/.local/bin` may use `#!/bin/sh`.
- `.bash_profile` must stay POSIX; `.bashrc` may use bash syntax.
- No comments unless the WHY is non-obvious. Never add placeholder code.
- Keep configs minimal: do not add packages or features that were not
  requested.
- **Never hand-edit generated files** (`GENERATED by ~/.config/theme/render.py`).
  Colour changes go to `palette.json`; structural changes to `render.py`.
- Every new executable must be added to the `chmod` loop in
  `pi/customize_rootfs.sh` and, when installed systems need it, to
  `axyl-install`'s `copy_payload`. `file_permissions` arrays do not exist on
  this branch (no `profiledef.sh`).
- Scripts must work with `systemd` only. There is no runit, no `sv`, no
  `elogind`; `loginctl` works because systemd-logind is present.
- Never assume a dependency exists: trace every binary to a package in
  `pi/packages` (and `pi/packages.target`), and verify it exists on ALARM
  before adding it (`https://archlinuxarm.org/packages/aarch64/<pkg>` returns
  404 when missing).
- `flash.sh` must keep: root-disk exclusion, `.sha256` verification, the
  `FLASH` confirmation, read-back verification, and the Wi-Fi seed. The seed
  must be written **after** read-back (it lands inside the hashed boot
  partition), must never print the PSK, and must skip cleanly when `nmcli` is
  missing, no Wi-Fi is active, the profile is not WPA-PSK, or `--no-wifi` is
  passed.
- `axyl-install` must keep every safety rule listed above.

---

## File Structure Checks

Run mentally after every edit session:

- Every binary referenced by `pi/rootfs/usr/local/bin/**` and `skel/**` has a
  package in `pi/packages` (and `pi/packages.target` if installed systems use
  it).
- Every script under `pi/rootfs/usr/local/bin/` appears in the `chmod` loop of
  `pi/customize_rootfs.sh`, and scripts installed systems need
  (`axyl-mirrorlist`, `axyl-update`) are in `axyl-install`'s `copy_payload`.
  `skel/` desktop scripts are not made executable on the Pi and are inert.
- `pi/pacman.conf` keeps `NoUpgrade = etc/pacman.d/mirrorlist`; `axyl-mirrorlist`
  owns the generated mirrorlist and removes any stale `mirrorlist.pacnew`.
- `pi/rootfs/etc/NetworkManager/conf.d/99-axyl-wifi-powersave.conf` is
  installed by both the image overlay and `axyl-install`/`axyl-setup`.
- `pi/rootfs/etc/mkinitcpio.conf` lists every storage module the installer can
  target and no `archiso*` hook.
- `pi/boot/config.txt` keeps `arm_64bit=1`, `kernel=Image`,
  `dtoverlay=axyl-waveshare35`, and the `[pi5] dtparam=pciex1` block, and has
  no `vc4-kms-v3d`, `cma-256` or `dtparam=audio=on`.
- `pi/boot/overlays/axyl-waveshare35.dtbo` matches its `.dts` source
  (`dtc -@ -I dts -O dtb` after any edit) and is installed by both
  `tools/build-pi-image.sh` and `axyl-install`/`axyl-setup`; the image keeps a
  copy in `/usr/local/share/axyl/` beside the current `config.txt` template.
  Older images can fall back to `/boot/overlays/axyl-waveshare35.dtbo`.
- `getty@tty1` is enabled; `multi-user.target` is the default; `greetd`,
  `axyl-display-detect`, other display managers and the graphical target are
  absent.
- `/etc/fstab` mounts both the root and the `AXYLBOOT` partition at `/boot`;
  without the second entry `config.txt` lives only on the FAT partition and is
  invisible to the running system.
- `/etc/axyl/variant` says `pi`; `os-release` carries `IMAGE_ID=axyl-pi`.
- `skel/` has no local edits (`git status --short skel/` is empty).
- `pi/packages` and `pi/packages.target` differ only by `cloud-utils` and
  build-only tooling.
- No script requires `brave`, `rpi-eeprom` or `archiso`; no package list,
  unit or script reintroduces a desktop stack.
- `skel/.local/share/nvim/lazy` is intact and `lazy-lock.json` matches it.

---

## Known Pitfalls

### Boot

| Symptom | Cause | Fix |
|---|---|---|
| Rainbow screen, no HDMI | Firmware cannot find `config.txt`/`Image` | Check partition 1 is FAT32 with the boot flag and contains both files |
| Kernel panic `VFS: Unable to mount root fs` | Wrong `PARTUUID` or missing storage module | Re-flash; `sdhci`/`nvme`/`xhci_pci` must be in `MODULES` |
| Firmware boots but no kernel output | Board DTB missing from the boot-partition root | `linux-aarch64` keeps DTBs in `/boot/dtbs/broadcom`; copy them to `/boot/` |
| `dtoverlay=`/`dtparam=` in `config.txt` silently do nothing | ALARM ships the upstream device trees, whose labels differ from Raspberry Pi's (`spi` instead of `spi0`, no `mmcnr`/`wifi`/`i2c_arm`), so the firmware cannot resolve the overlay's `target = <&spi0>` and skips it | Reference a label that exists (`gpio`, `dma`, `pcie0`) or write the overlay with `target-path`; check the result in `/proc/device-tree` |
| 3.5" SPI panel (Waveshare/ILI9486) stays blank or white | The overlay did not apply (ALARM's DTB labels the controller `spi`), the board uses different DC/RESET pins, the SPI node lacks `cs-gpios`, or the init sequence is fbtft's default | Check `/proc/fb` for `fb_ili9486` and `virtual_size` `480,320`; the shipped `axyl-waveshare35` overlay fixes the label, `cs-gpios`, DC 24/RESET 25 and the `0x36 0x28` init |
| `OF: Read of boolean property 'bgr' with a value` | fbtft treats `bgr` as boolean, so `bgr = <0>` still enables it and logs the warning | Use the valueless `bgr;` property in the overlay |
| Pi 5 hangs after firmware | Board DTB or overlay missing from the boot partition | Check the build warning; copy `/boot/dtbs/broadcom/*.dtb` to `/boot/` and install `raspberrypi-overlays` |
| Pi 5 does not see NVMe | PCIe disabled | `dtparam=pciex1` in `config.txt`, verify with `lspci` |
| Card stays 8 GiB | `axyl-growroot` failed | `sudo growpart /dev/mmcblk0 2 && sudo resize2fs /dev/mmcblk0p2`, then touch the marker |
| Clock wrong after boot | No RTC | `systemctl restart systemd-timesyncd` |

### Build

| Symptom | Cause | Fix |
|---|---|---|
| `losetup: cannot find an unused loop device` | no free loop device | CI creates `/dev/loop8..15`; locally `modprobe loop` |
| `pacstrap` fails on keys | target keyring not initialised | `-K` is passed; the builder keyring is populated first |
| `This build must run on aarch64` | x86 host | use an arm64 host or the arm64 runner |
| `Missing /boot/Image` | kernel package did not install to `/boot` | check `pi/packages` contains `linux-aarch64` |
| Image is huge / upload fails near 2 GiB | GitHub asset limit | keep `split -b 1900M` and upload the parts |
| `docker build` fails on `FROM scratch` | a `RUN` was added to `Dockerfile.pi` | keep the Dockerfile to `COPY` only |
| `sshd`: `Unsafe AuthorizedKeysCommand "/usr/bin/userdbctl"`; `systemd-tmpfiles`: `unsafe path transition / (owned by 1001)` | Old images copied the overlay with plain `cp -a`; the checkout uid landed on `/`, `/usr` and (through the `/etc/os-release` symlink) `/usr/lib/os-release` | Build copies with `--no-preserve=ownership` and chowns `/`, `/usr`, `/usr/lib/os-release`; `axyl-setup` repairs installed systems with `chown root:root / /usr /usr/lib/os-release && chmod 0755 /usr` |
| `pacman-mirrorlist` upgrade leaves `mirrorlist.pacnew` | Axyl replaces the package's `/etc/pacman.d/mirrorlist` | `pi/pacman.conf` lists it as `NoUpgrade`; `axyl-mirrorlist` also removes stale `.pacnew` |

### Networking / maintenance

| Symptom | Cause | Fix |
|---|---|---|
| Wi-Fi latency spikes / dropped frames on Pi | `brcmfmac` power save enabled by default | `NetworkManager/conf.d/99-axyl-wifi-powersave.conf` sets `wifi.powersave = 2`; check `iw dev wlan0 get power_save` |
| Mirrorlist is stale or a mirror is unreachable | Static 3-mirror list | `sudo axyl-mirrorlist` benchmarks official ALARM mirrors; `sudo axyl-update` refreshes mirrors then runs `pacman -Syu` |

### Shell / dotfiles

| Symptom | Cause | Fix |
|---|---|---|
| `command not found: export` on line 1 | UTF-8 BOM from a Windows editor | strip the BOM |
| Script does not execute | BOM before `#!` | same |
| `nvim` tries to download plugins | lazy bootstrap cannot fetch | the plugin tree is vendored; keep the bootstrap offline-safe |
| Nerd Font glyphs show as boxes | the headless image does not install fonts | expected; the console uses the kernel font |
| Desktop commands/configs in `~/.config` do nothing | shared `skel/` desktop dotfiles are inert without desktop packages | expected; do not add desktop packages |

---

## Workflow Checklist

```
[ ] Write TODOs before starting
[ ] Confirm no changes are being made under skel/ (or make them on master)
[ ] Identify all new dependencies; verify they exist on ALARM; add to
    pi/packages and pi/packages.target
[ ] Edit or create the relevant files
[ ] Run bash -n on every touched script
[ ] Verify the file structure checks above
[ ] Update README.md — every task that changes behaviour, commands, files or
    defaults must be reflected there
[ ] Update CLAUDE.md when architecture, paths, packages or pitfalls change
[ ] Mark all TODOs complete (or annotate blockers)
```

---

## Known Inconsistencies

- `docs/screenshots/` still contains legacy desktop screenshots, but the README
  no longer references them because the Pi image is headless.
- `skel/` still carries desktop dotfiles from `master` (Hyprland, Waybar, Rofi,
  Foot, KDE/Qt/GTK, theme, cava, MangoHud, zathura) and `skel/.bashrc` /
  `skel/.zshrc` still define `alias brave='brave-wayland'`. They are inert on
  the Pi and must not be "fixed" here; the real cleanup belongs on `master`.
- `tools/qmp.py` is shared with the x86 test harness; `test.sh` on this branch
  does not use it, but it stays for headless QEMU testing.
