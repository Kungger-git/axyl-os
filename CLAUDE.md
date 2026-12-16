# CLAUDE.md — Axyl Linux (Raspberry Pi branch)

This file is the authoritative reference for all future Claude sessions in this
repository. Follow every rule here precisely and consistently.

---

## Project Overview

**Axyl Linux for Raspberry Pi** is a dd-able 8 GiB `.img.xz` that boots straight
into a **Hyprland / Wayland** desktop on HDMI/DSI themed with the opencode dark
palette (`#0a0a0a` background, `#fab283` accent), with greetd autologin, Waybar,
Mako, Rofi, Foot, Chromium, and a Pi-native installer that writes the same
system to an NVMe or USB SSD. Without HDMI/DSI it falls back to a tty1 console
on an attached 3.5" SPI panel.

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
  boot/config.txt            firmware config: vc4 KMS, SPI panel, cma, Pi 5 PCIe
  boot/cmdline.txt           root=PARTUUID template (build substitutes it)
  boot/overlays/             axyl-waveshare35.dts/.dtbo (SPI console panel)
  customize_rootfs.sh        chroot hook, runs after pacstrap inside the image
  rootfs/                    overlay copied verbatim into the image root
    etc/
      axyl/variant           "pi"
      os-release             Axyl branding (IMAGE_ID=axyl-pi)
      issue
      greetd/config.toml     autologin via [initial_session]
      mkinitcpio.conf        Pi storage modules, zstd initramfs
      pacman.d/hooks/99-axyl-os-release.hook
      NetworkManager/conf.d/99-axyl-wifi-powersave.conf
                             disable Wi-Fi power saving on brcmfmac
      sysctl.d/99-zram.conf
      systemd/zram-generator.conf
      systemd/system/axyl-growroot.service
      systemd/system/axyl-seed.service
      systemd/system/axyl-display-detect.service
    usr/local/bin/
      axyl-install           Pi-native installer (NVMe/USB SSD)
      axyl-setup             post-install repair helper
      axyl-seed              apply /boot/wpa_supplicant.conf and custom.toml
      axyl-growroot          grow the root partition on first boot
      axyl-display-detect    start greetd only when a KMS output is connected
      start-hyprland-session Wayland session entry point (greetd)
      chromium-wayland       Chromium with Ozone/Wayland flags
      axyl-game              GameMode + gamescope wrapper (skips MangoHud)
      axyl-mirrorlist        benchmark ALARM mirrors and rewrite mirrorlist
      axyl-update            refresh mirrorlist then run pacman -Syu

skel/                        shared /etc/skel, synced from master
docker/Dockerfile.pi         ALARM aarch64 root filesystem (builder)
tools/build-pi-image.sh      image assembly; runs inside the builder container
tools/sync-skel.sh           git checkout origin/master -- skel/
tools/reassemble-image.sh    join split release assets and verify the .sha256
tools/qmp.py                 QMP helper for headless desktop testing
build.sh                     docker build + docker run of the image builder
flash.sh                     SD/USB writer: checksum, read-back, Wi-Fi seed
test.sh                      qemu-system-aarch64 -M virt smoke test
setup.sh                     host prep (docker, optional qemu/mtools)
pi-audit-fixes-2026-12-16.md device audit notes (ownership, mirrors, powersave)
docs/screenshots/            README gallery (desktop only)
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
    `start4.elf`, `fixup4.dat`, `bcm2711-rpi-4-b.dtb`,
    `overlays/vc4-kms-v3d.dtbo` or `overlays/axyl-waveshare35.dtbo` are
    missing; warns if the Pi 5 device tree is absent.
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
  `overlays/*.dtbo` (including `vc4-kms-v3d.dtbo`), and `linux-aarch64`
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
dtoverlay=vc4-kms-v3d
cma-256
disable_overscan=1
disable_splash=1
dtparam=audio=on
[pi5]
dtparam=pciex1
[all]
dtoverlay=axyl-waveshare35
```

- `kernel=Image` (not `kernel8.img`) matches the ALARM package layout.
- `initramfs … followkernel` keeps the initramfs adjacent to the kernel.
- `dtoverlay=vc4-kms-v3d` is required for Hyprland; there is no legacy
  (`fkms`) fallback.
- `dtoverlay=axyl-waveshare35` binds `fb_ili9486` to SPI0 as `fb0` for the
  tty1 console. Remove the line for an HDMI/DSI-only system. The panel is not
  a KMS output, so Wayland cannot use it.
- `[pi5] dtparam=pciex1` enables the PCIe connector for NVMe HATs.
- Pi 5 has no analog audio jack; `dtparam=audio=on` is harmless there.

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
5. `systemctl enable`: NetworkManager, getty@tty1, `axyl-display-detect`,
   bluetooth, systemd-timesyncd, fstrim.timer, earlyoom, `axyl-growroot`,
   `axyl-seed`, `sshd`; `disable NetworkManager-wait-online`, greetd and
   getty@tty2; `set-default graphical.target`.
6. Create the `greeter` group/user if the package did not.
7. `groupadd -f` for wheel/audio/video/render/input/storage/optical/network,
   then `useradd -m -G … -s /bin/zsh axyl` (copies `/etc/skel`).
8. Passwords `axyl`/`axyl`, lock root, passwordless sudo via
   `/etc/sudoers.d/10-wheel` (mode 0440), `xdg-user-dirs-update`,
   `~/Pictures/Screenshots`.
9. `chmod 0755` the skel and `/usr/local/bin` scripts (the overlay is copied
   without modes).
10. Rewrite `brave-browser.desktop` → `chromium.desktop` in
    `/etc/skel/.config/mimeapps.list` and `/home/axyl/.config/mimeapps.list`.
11. Run `~/.config/theme/render.py` as `axyl` (generated files must belong to
    the user).
12. `fc-cache -f`, then `mkinitcpio -P`.
13. `pacman -Scc --noconfirm`.

Every new executable must be added to the `chmod` loop **and** to
`axyl-install`'s `copy_payload` if installed systems need it.

---

## Session Chain

```
systemd → getty@tty1 (text console on the SPI panel)
systemd → axyl-display-detect (graphical.target)
  └─ greetd (VT7), only when a DRM connector reports "connected"
       └─ /usr/local/bin/start-hyprland-session       (user axyl)
            ├─ XDG_RUNTIME_DIR: reuse /run/user/<uid>, else private mktemp dir
            ├─ XDG_SESSION_TYPE=wayland, XDG_SESSION_DESKTOP/XDG_CURRENT_DESKTOP=Hyprland
            ├─ QT_QPA_PLATFORM="wayland;xcb", QT_QPA_PLATFORMTHEME=qt6ct,
            │  QT_STYLE_OVERRIDE=kvantum, MOZ_ENABLE_WAYLAND=1,
            │  ELECTRON_OZONE_PLATFORM_HINT=auto
            ├─ AXYL_PLATFORM=pi, AXYL_BROWSER=chromium-wayland, AXYL_PERF=1
            ├─ WLR_NO_HARDWARE_CURSORS=1 (vc4 cursor planes under wlroots)
            ├─ VM guard: WLR_RENDERER=pixman only when /dev/dri/renderD128 is absent
            ├─ waits for /dev/dri/card* so vc4 is ready before Hyprland
            ├─ runs ~/.config/theme/render.py
            └─ exec dbus-run-session start-hyprland
                 └─ hyprland.lua requires conf/{monitors,env,autostart,appearance,
                    input,misc,keybinds,rules}
                      └─ autostart on "hyprland.start": start-audio.sh, waybar, mako,
                         hypridle, wl-paste --watch cliphist store,
                         polkit-gnome authentication agent
```

- `AXYL_BROWSER` is read by `skel/.config/hypr/conf/variables.lua`; `AXYL_PERF`
  by `skel/.config/hypr/conf/appearance.lua`. These two hooks are the only
  reason `skel/` works unchanged on both platforms — do not remove them.
- `greetd/config.toml` keeps `[initial_session]` (autologin) in the image.
  `axyl-install` and `axyl-setup` write the same file **without** it.
- `greetd` is **not** enabled. `axyl-display-detect` starts it only when a
  `/sys/class/drm/card*-*/status` reports `connected`; otherwise the
  `getty@tty1` prompt stays on the SPI panel. greetd's
  `Conflicts=getty@tty1.service` replaces that getty with the desktop.
- There is no `startx`, no `.xinitrc`, and no X11 session.

---

## First Boot

`axyl-growroot.service` (oneshot, `Before=greetd.service`,
`ConditionPathExists=!/var/lib/axyl/grown`):

- resolves the root block device, its parent disk and partition number;
- `growpart <disk> <part>` (falls back to `parted resizepart`), `partx -u`,
  `resize2fs`;
- touches `/var/lib/axyl/grown` only after verifying the filesystem fills the
  partition; otherwise the unit fails and retries on the next boot.

`axyl-seed.service` (oneshot, `Wants/After=NetworkManager`,
`Before=greetd.service`):

- `/boot/wpa_supplicant.conf` → `nmcli device wifi connect` (ssid/psk/hidden);
- `/boot/custom.toml` (Raspberry Pi Imager) → `[wifi]` and `[system] hostname`,
  parsed with `python` + `tomllib` and passed through `shlex.quote`;
- both files are deleted after a successful apply.

`axyl-display-detect.service` (graphical.target) polls
`/sys/class/drm/card*-*/status` for up to 10 s. If any connector is
`connected`, it starts `greetd`; otherwise it exits and leaves the tty1 getty
on the SPI panel. HDMI hot-plug after boot does not start the desktop — reboot
or `sudo systemctl start greetd`.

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
(skel, session wrapper, Chromium wrapper, axyl-install, axyl-setup, axyl-game,
axyl-mirrorlist, axyl-update, axyl-seed and its unit, axyl-display-detect and
its unit, os-release symlink, variant, pacman.conf, mirrorlist, hook,
mkinitcpio.conf, NetworkManager powersave conf and existing
`*.nmconnection` profiles, boot templates, SPI overlay, zram/sysctl,
greeter-only greetd config, hostname/hosts/locale) →
`configure_system` (groups, greeter user, useradd, chpasswd, lock root, wheel
sudo, timezone, locale-gen, xdg dirs, theme render, fc-cache, services incl.
`axyl-seed`, `set-default graphical.target`) → `install_initramfs`
(`mkinitcpio -P`) → `write_boot_config` (DTBs at the boot root,
`/boot/overlays/axyl-waveshare35.dtbo`, config.txt + cmdline.txt with the new
`PARTUUID`, fatal check for the whole boot chain, Pi 5 device-tree warning) →
unmount.

The installer never touches the running SD system, installs no bootloader, and
does not keep passwordless sudo on the target.

**Pi 4 USB boot** needs a one-time EEPROM boot-order change; the installer
cannot make it and only warns. Document it, never claim it works unattended.

---

## Desktop Architecture

Identical to `master`; see that branch's `CLAUDE.md` for the full component
list. The Pi-specific differences are:

- **Hyprland Lua config** (`hyprland.lua` + `conf/*.lua`) — Hyprland ≥ 0.55
  loads the Lua file when present, so editing a `.conf` file does nothing.
- **Theme engine**: `~/.config/theme/palette.json` drives every generated file
  via `render.py`; `themes.py` switches the four designs and opencode themes.
  Never hand-edit a file with a `GENERATED by ~/.config/theme/render.py`
  header.
- **Effects off by default**: `AXYL_PERF=1` gates `decoration:blur`,
  `decoration:shadow` and `animations` in `conf/appearance.lua`.
  `hypr-effects full|performance|toggle` changes them at runtime.
- **Browser**: Chromium via `chromium-wayland` (Ozone/Wayland,
  `--password-store=basic`). `brave-bin` does not exist on aarch64.
- **`axyl-game`**: wraps with `gamemoderun` and, when present, `mangohud`;
  MangoHud is not packaged for ALARM, so the wrapper skips it silently.
  `--gamescope` uses `AXYL_GAME_WIDTH/HEIGHT/REFRESH` (default 1920x1080@60).
- **Rofi**: `drun`, window switcher, power, services, keybinds, Wi-Fi. The
  `Super + Shift + X` emoji bind fails with a Rofi error because `rofi-emoji`
  is not packaged; this is expected.

### Colour Scheme

Default design `ember`: `bg #0a0a0a`, `bg_panel #141414`, `bg_elem #1e1e1e`,
`overlay #4e4e4e`, `border #2a2a2a`, `fg #eeeeee`, `fg_muted #808080`,
`accent #fab283`, `secondary #5c9cf5`, `accent_alt #9d7cd8`, `red #e06c75`,
`green #7fd88f`, `yellow #f8c17b`, `orange #f5a742`, `cyan #56b6c2`.
`glacier`, `amber` and `violet` live in `theme/designs.json`.

### Keybindings

Source: `skel/.config/hypr/conf/keybinds.lua`. All binds use **Super**; every
bind carries a `description` for `rofi/keybinds.sh`.

`Return` Foot · `D` launcher · `A` window switcher · `W` Chromium · `E`
Dolphin · `Q` close · `L` lock · `SHIFT+Q` power menu · `SHIFT+M` services ·
`SHIFT+N` Wi-Fi · `SHIFT+E` exit · `SHIFT+R` reload config · `SHIFT+B` reload
Waybar · `SHIFT+D` DPMS off · `SHIFT+T` theme picker · `/` cheat sheet · `X`
clipboard · `C` colour picker · `Print` screenshot region · `SHIFT+Print`
window · `Print` output · arrows focus/swap/resize · `1..0` workspaces ·
`V` floating · `F` fullscreen · `SHIFT+F` maximize · `SHIFT+P` pin ·
`TAB` group cycle · `S` scratchpad · `R` resize submap · `ALT+Tab` MRU.

Volume, brightness and media binds use `locked = true` so they work on the lock
screen.

---

## Packages

`pi/packages` is the image; `pi/packages.target` is what `axyl-install`
pacstraps. Keep them in sync when a runtime dependency changes — the only
intentional differences are `cloud-utils` (image-only: `growpart`) and the
build-only tooling.

Key groups: base + `linux-aarch64` + `linux-firmware` +
`raspberrypi-bootloader raspberrypi-overlays firmware-raspberrypi` +
`archlinuxarm-keyring` + `mkinitcpio`;
install/boot `arch-install-scripts dosfstools e2fsprogs exfatprogs ntfs-3g
parted gptfdisk` (+ `cloud-utils`); graphics `mesa vulkan-broadcom
vulkan-icd-loader`; desktop `hyprland greetd xorg-xwayland waybar mako
hyprlock hypridle hyprpicker rofi foot`; audio `pipewire{,-alsa,-pulse,
-audio} wireplumber gst-plugin-pipewire pavucontrol playerctl`; network
`networkmanager wpa_supplicant iw wireless-regdb bluez bluez-utils openssh`;
power `zram-generator earlyoom`; gaming `gamescope gamemode flatpak`; KDE
`dolphin kio-extras ark ffmpegthumbs kimageformats breeze-icons kde-cli-tools
qt6-multimedia`; Qt/portal `qt5-wayland qt6-wayland qt5ct qt6ct kvantum
kvantum-theme-materia xdg-desktop-portal{,-hyprland,-gtk} xdg-user-dirs
xdg-utils polkit polkit-gnome gnome-keyring libsecret`; shell/apps `zsh
zsh-autosuggestions zsh-syntax-highlighting zsh-completions starship neovim vim
nano cava ranger fastfetch btop imv mpv zathura zathura-pdf-mupdf`; dev
`git curl wget python ripgrep fd fzf jq tree-sitter`; browser `chromium gtk3
nss alsa-lib ttf-dejavu`; fonts `ttf-jetbrains-mono{,-nerd}
ttf-nerd-fonts-symbols otf-font-awesome noto-fonts noto-fonts-emoji`; theme
`papirus-icon-theme adwaita-icon-theme
gnome-themes-extra`; Wayland tools `cliphist wl-clipboard grim slurp`; utils
`udisks2 procps-ng psmisc util-linux rsync pv less man-db man-pages
bash-completion zip unzip 7zip`.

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
- Platform behaviour must come from environment hooks
  (`AXYL_BROWSER`, `AXYL_PERF`) or from Pi-only scripts under
  `pi/rootfs/usr/local/bin/`, never from conditionals in `skel/`.
- Pi-only corrections to shared files (for example the
  `brave-browser.desktop` → `chromium.desktop` rewrite in `mimeapps.list`)
  belong in `pi/customize_rootfs.sh` and `axyl-install`, applied with `sed` at
  build/install time.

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
- Every script under `pi/rootfs/usr/local/bin/`, `skel/.local/bin/`,
  `skel/.config/rofi/*.sh` and `skel/.config/theme/*.py` appears in the
  `chmod` loop of `pi/customize_rootfs.sh`, and scripts installed systems need
  (`axyl-mirrorlist`, `axyl-update`) are in `axyl-install`'s `copy_payload`.
- `pi/pacman.conf` keeps `NoUpgrade = etc/pacman.d/mirrorlist`; `axyl-mirrorlist`
  owns the generated mirrorlist and removes any stale `mirrorlist.pacnew`.
- `pi/rootfs/etc/NetworkManager/conf.d/99-axyl-wifi-powersave.conf` is
  installed by both the image overlay and `axyl-install`/`axyl-setup`.
- `pi/rootfs/etc/mkinitcpio.conf` lists every storage module the installer can
  target and no `archiso*` hook.
- `pi/boot/config.txt` keeps `arm_64bit=1`, `kernel=Image`,
  `dtoverlay=vc4-kms-v3d`, `dtoverlay=axyl-waveshare35`, and the
  `[pi5] dtparam=pciex1` block.
- `pi/boot/overlays/axyl-waveshare35.dtbo` matches its `.dts` source
  (`dtc -@ -I dts -O dtb` after any edit) and is installed by both
  `tools/build-pi-image.sh` and `axyl-install`/`axyl-setup`; the image keeps a
  copy in `/usr/local/share/axyl/` beside the current `config.txt` template.
  Older images can fall back to `/boot/overlays/axyl-waveshare35.dtbo`.
- `getty@tty1` and `axyl-display-detect` are enabled; `greetd` and
  `getty@tty2` are not.
- `/etc/fstab` mounts both the root and the `AXYLBOOT` partition at `/boot`;
  without the second entry `config.txt` lives only on the FAT partition and is
  invisible to the running system.
- `pi/rootfs/etc/greetd/config.toml` keeps `[initial_session]`; the config
  written by `axyl-install`/`axyl-setup` must not have it.
- `/etc/axyl/variant` says `pi`; `os-release` carries `IMAGE_ID=axyl-pi`.
- Generated files still carry their GENERATED header; `skel/` has no local
  edits (`git status --short skel/` is empty).
- `pi/packages` and `pi/packages.target` differ only by `cloud-utils` and
  build-only tooling.
- No script requires `brave`, `rpi-eeprom` or `archiso`; `axyl-game` must keep
  skipping MangoHud when the binary is absent.
- `skel/.local/share/nvim/lazy` is intact and `lazy-lock.json` matches it.

---

## Known Pitfalls

### Boot

| Symptom | Cause | Fix |
|---|---|---|
| Rainbow screen, no HDMI | Firmware cannot find `config.txt`/`Image` | Check partition 1 is FAT32 with the boot flag and contains both files |
| Kernel panic `VFS: Unable to mount root fs` | Wrong `PARTUUID` or missing storage module | Re-flash; `sdhci`/`nvme`/`xhci_pci` must be in `MODULES` |
| Firmware boots but no kernel output | Board DTB missing from the boot-partition root | `linux-aarch64` keeps DTBs in `/boot/dtbs/broadcom`; copy them to `/boot/` |
| No DRM device / Hyprland uses pixman | `vc4-kms-v3d.dtbo` missing | `raspberrypi-overlays` must be installed; check `/boot/overlays/vc4-kms-v3d.dtbo` |
| `dtoverlay=`/`dtparam=` in `config.txt` silently do nothing | ALARM ships the upstream device trees, whose labels differ from Raspberry Pi's (`spi` instead of `spi0`, no `mmcnr`/`wifi`/`i2c_arm`), so the firmware cannot resolve the overlay's `target = <&spi0>` and skips it | Reference a label that exists (`gpio`, `dma`, `pcie0`) or write the overlay with `target-path`; check the result in `/proc/device-tree` |
| 3.5" SPI panel (Waveshare/ILI9486) stays blank or white | The overlay did not apply (ALARM's DTB labels the controller `spi`), the board uses different DC/RESET pins, the SPI node lacks `cs-gpios`, or the init sequence is fbtft's default | Check `/proc/fb` for `fb_ili9486` and `virtual_size` `480,320`; the shipped `axyl-waveshare35` overlay fixes the label, `cs-gpios`, DC 24/RESET 25 and the `0x36 0x28` init |
| `OF: Read of boolean property 'bgr' with a value` | fbtft treats `bgr` as boolean, so `bgr = <0>` still enables it and logs the warning | Use the valueless `bgr;` property in the overlay |
| Pi 5 hangs after firmware | Board DTB or overlay missing from the boot partition | Check the build warning; copy `/boot/dtbs/broadcom/*.dtb` to `/boot/` and install `raspberrypi-overlays` |
| Pi 5 does not see NVMe | PCIe disabled | `dtparam=pciex1` in `config.txt`, verify with `lspci` |
| Card stays 8 GiB | `axyl-growroot` failed | `sudo growpart /dev/mmcblk0 2 && sudo resize2fs /dev/mmcblk0p2`, then touch the marker |
| Clock wrong after boot | No RTC | `systemctl restart systemd-timesyncd` |

### Desktop

| Symptom | Cause | Fix |
|---|---|---|
| Edits to `~/.config/hypr/*.conf` do nothing | Hyprland loads `hyprland.lua` | Edit `conf/*.lua` |
| Colours/layout revert after re-login | Generated files | Change `palette.json`/`designs.json`, run `render.py` |
| Gaps, rounding or blur stop applying | `conf/design.lua` missing | Run `render.py` |
| Black screen / no cursor | vc4 cursor planes | `WLR_NO_HARDWARE_CURSORS=1` is set in the session |
| Boots to the tty1 console instead of Hyprland | No HDMI/DSI connector reported `connected`, so `axyl-display-detect` kept the console on the SPI panel | Attach HDMI/DSI and reboot, or `sudo systemctl start greetd`; check `cat /sys/class/drm/card*-*/status` |
| Bar missing after switching to `violet` | the dock is bottom-anchored | expected; `themes.py set ember` |
| `hyprctl keyword …` returns "unknown request" | Lua config on Hyprland 0.5x | `hyprctl eval "hl.config({...})"` |
| No sound | Wrong sink / Pi 5 has no analog jack | `wpctl status`, `pavucontrol`, HDMI audio |
| `Super + Shift + X` shows a Rofi error | `rofi-emoji` is not packaged for ALARM | expected |
| No clipboard history | `wl-paste --watch cliphist store` not running | restart the session |
| Qt apps unthemed | env not set | the session sets `qt6ct` + `kvantum` |
| Chromium opens slowly / no HW decode | V3D + software decode | expected on Pi 4 |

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
| Nerd Font glyphs show as boxes | missing font | keep `ttf-jetbrains-mono-nerd` + `ttf-nerd-fonts-symbols` |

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

- The README screenshot gallery is captured from a Hyprland session, not from
  the Pi image itself (hosted runners cannot boot the Pi firmware). Re-shoot
  the affected images whenever a design or menu changes.
- `skel/.bashrc` and `skel/.zshrc` still define `alias brave='brave-wayland'`,
  which does not exist on the Pi. It is harmless and must not be "fixed" here;
  the real fix belongs on `master`.
- `tools/qmp.py` is shared with the x86 test harness; `test.sh` on this branch
  does not use it, but it stays for headless desktop testing.
