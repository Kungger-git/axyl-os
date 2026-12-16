# Axyl Linux — Raspberry Pi

A dd-able 8 GiB image for Raspberry Pi that boots straight into a
pre-configured **Hyprland / Wayland** desktop using the opencode dark palette
(`#0a0a0a` background, `#fab283` accent). The session starts automatically as
user `axyl`; a Pi-native installer writes the same system to an NVMe or USB
SSD.

| Board | Status | Boot |
|---|---|---|
| Raspberry Pi 4B | supported | SD, USB (EEPROM boot order) |
| CM4 / CM5 | supported | eMMC, NVMe, USB |
| Raspberry Pi 5 | experimental | SD, NVMe (PCIe HAT), USB |

- Base: **Arch Linux ARM (aarch64)** with **systemd**. There is no Artix or
  runit variant on ARM.
- Boot: the stock Pi firmware chain (`config.txt`, `cmdline.txt`, `Image`,
  `initramfs-linux.img`). No GRUB, no UEFI.
- Image: MBR, 512 MiB FAT32 boot partition plus an ext4 root partition that
  grows to fill the card on first boot.
- Desktop: Hyprland, Waybar, Mako, Rofi, Foot, Chromium, PipeWire, Dolphin,
  Neovim — the same configuration as the x86 builds, with effects off by
  default for the Pi's GPU.

This branch (`pi`) is Pi-only and long-lived. The x86 ISO tree lives on
`master`.

---

## Screenshots

The desktop is the shared Axyl configuration; these were captured from a
Hyprland session at 1600×900.

### Designs

![The four Axyl designs switching](docs/screenshots/designs.gif)

| `ember` — floating islands, blur, opencode | `glacier` — flat bar, no blur, nord |
|---|---|
| ![ember](docs/screenshots/design-ember.png) | ![glacier](docs/screenshots/design-glacier.png) |
| `amber` — chunky slab, no blur, gruvbox | `violet` — bottom dock, blur, synthwave84 |
| ![amber](docs/screenshots/design-amber.png) | ![violet](docs/screenshots/design-violet.png) |

Switch with `Super + Shift + T` (the picker previews on highlight) or
`~/.config/theme/themes.py set <name>`. The Pi image starts on `ember` with
blur, shadows and animations disabled; `hypr-effects full` turns them back on.

### Menus

| Theme picker (`Super + Shift + T`) | App launcher (`Super + D`) |
|---|---|
| ![Theme picker](docs/screenshots/theme-picker.png) | ![App launcher](docs/screenshots/app-launcher.png) |
| Power menu (`Super + Shift + Q`) | Services menu (`Super + Shift + M`) |
| ![Power menu](docs/screenshots/power-menu.png) | ![Services menu](docs/screenshots/services.png) |

---

## Requirements

- A Raspberry Pi 4B (2 GB or more; 4 GB recommended), CM4, CM5, or a Pi 5.
- A microSD card of at least 8 GB. The image is 8 GiB uncompressed; the root
  filesystem is expanded to the card's real size on first boot.
- A card reader on the machine you flash from, with NetworkManager running if
  you want `flash.sh` to provision the current Wi-Fi network.
- An HDMI display and a USB keyboard are optional: without HDMI the tty1
  console runs on an attached 3.5" SPI panel.

## Download

Tagged builds are published as split release assets (`pi-v*`). Reassemble and
verify them with the bundled script:

```bash
./reassemble-image.sh axyl-pi-1.2.3-aarch64.img.xz
```

## Flash

```bash
sudo ./flash.sh                                  # newest image under axyl-out/pi
sudo ./flash.sh axyl-out/pi/axyl-pi-*.img.xz     # explicit image
sudo ./flash.sh axyl-pi-1.2.3.img.xz --no-wifi   # skip Wi-Fi provisioning
```

`flash.sh` lists only SD cards and USB disks, verifies the `.sha256`, asks you
to type `FLASH`, and reads the written data back. After verification it copies
the host's active Wi-Fi credentials (SSID and WPA-PSK from NetworkManager)
onto the boot partition as `/boot/wpa_supplicant.conf`, so a freshly flashed
Pi joins the same network on first boot and deletes the file. The secret is
never printed; `--no-wifi` skips the step, and a host without an active Wi-Fi
connection only gets a warning. Any other writer works too:

```bash
xz -dc axyl-pi-1.2.3-aarch64.img.xz \
  | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

## First boot

1. Insert the card and power on. A 3.5" SPI panel shows the tty1 console;
   Hyprland still needs HDMI or DSI.
2. `axyl-growroot` expands the root partition and filesystem to the card's
   full size (once, before the desktop starts).
3. With an HDMI/DSI display connected, `axyl-display-detect` starts greetd,
   which autologins as `axyl` and launches Hyprland. Without one, the tty1
   login prompt stays on the SPI panel. **User `axyl` / password `axyl`**,
   passwordless sudo. The root account is locked; use `sudo -i`. The session
   wrapper waits for the vc4 KMS device before launching Hyprland.
4. `sshd` is enabled, so the Pi is reachable without a monitor:
   `ssh axyl@<pi-ip>` (hostname `axyl`; there is no mDNS responder in the
   image), password `axyl`.

### Wi-Fi

`flash.sh` seeds the host's active Wi-Fi credentials automatically, so a card
flashed from a machine on your network comes up online. To use a different
network, open the menu with `Super + Shift + N`, or put a seed file on the boot
partition before the first boot:

- `/boot/wpa_supplicant.conf` with `ssid="…"` and `psk="…"`, or
- `/boot/custom.toml` written by Raspberry Pi Imager, which also sets the
  hostname.

`axyl-seed` applies the file through NetworkManager and deletes it after a
successful connect; if the join fails it keeps the file and retries on the next
boot. Both files are on the FAT partition, so they can be created from any OS.
Wi-Fi power saving is disabled by default (`99-axyl-wifi-powersave.conf`) to
avoid `brcmfmac` latency spikes and dropped frames.

## Updating

The image ships `axyl-mirrorlist`, which benchmarks the official Arch Linux ARM
mirrors against `core.db` and writes the fastest working ones to
`/etc/pacman.d/mirrorlist`:

```bash
sudo axyl-mirrorlist              # probe mirrors and rewrite the list
sudo axyl-mirrorlist --dry-run    # show ranking without writing
sudo axyl-mirrorlist --count 3    # keep more/fewer mirrors
```

The previous list is kept as `/etc/pacman.d/mirrorlist.bak`. `pacman.conf`
marks the mirrorlist as `NoUpgrade`, so `pacman-mirrorlist` package upgrades do
not overwrite it or leave `mirrorlist.pacnew` behind.

Refresh the mirrorlist and run a full system upgrade with:

```bash
sudo axyl-update
sudo axyl-update --no-mirrors    # keep the current mirrorlist
```

Extra arguments are passed to `pacman -Syu`.

## Install to NVMe or USB SSD

The running SD system installs itself onto a second disk:

```bash
sudo axyl-install                                    # interactive
sudo axyl-install --auto --disk /dev/nvme0n1 --yes --password 'secret'
```

Options: `--auto`, `--disk`, `--password` (`AXYL_PASSWORD`), `--yes`,
`--user`, `--hostname`, `--timezone` (defaults `axyl`/`axyl`/`Asia/Manila`).

The installer:

- validates every required setup file before erasing anything;
- refuses non-block devices, non-whole disks, virtual/optical disks, disks
  under 8 GiB, disks with mounted partitions, and any disk in use by the
  running system (`/`, `/boot` or swap);
- allows USB targets by default (there is no other way to install to one) but
  still refuses the live SD card;
- writes MBR + 512 MiB FAT32 boot + ext4 root, pacstraps
  `/usr/local/share/axyl/packages.target`, copies the Axyl configuration
  (including `axyl-install`, `axyl-setup`, `axyl-seed` and the current
  NetworkManager Wi-Fi profiles) and the stock boot files, creates the user,
  and installs no bootloader — the Pi firmware boots `config.txt`/`Image`
  directly;
- fails the install if any required firmware, kernel, initramfs, overlay or
  board DTB file is missing from the new boot partition;
- leaves the running SD card untouched, so the Pi still boots from it until
  you change the boot order.

**Pi 4 USB boot** needs the EEPROM boot order changed once (`raspi-config`,
Raspberry Pi Imager's bootloader image, or `rpi-eeprom-config`). The installer
cannot do this. **Pi 5 NVMe** works through the PCIe connector with
`dtparam=pciex1`, which the shipped `config.txt` already enables.

## Desktop

| Role | Component | Notes |
|---|---|---|
| Compositor | Hyprland (Lua config) | Wayland + XWayland fallback |
| Bar | Waybar | generated `config` + `style.css` |
| Notifications | Mako | generated config |
| Launcher / menus | Rofi | `drun`, window switcher, power, services, keybinds, Wi-Fi |
| Terminal | Foot | Wayland-native |
| Browser | Chromium (`chromium-wayland`) | Brave is x86_64-only upstream |
| File manager | Dolphin (KDE/KIO) | Kvantum + qt6ct + `kdeglobals` |
| Editor | Neovim | vendored `lazy.nvim` tree, no network at startup |
| Shell | zsh + Starship | autosuggestions, syntax highlighting, completion |
| Audio | PipeWire / WirePlumber | `wpctl`, `pactl`, pavucontrol |
| Lock / idle | hyprlock + hypridle | autolock disabled; DPMS off after 330 s |
| Clipboard | cliphist + wl-clipboard | `wl-paste --watch cliphist store` |
| Screenshots | grim + slurp + jq | `~/.local/bin/screenshot` |
| Wallpaper | none | solid `misc.background_color` |

### Keybindings

All binds use **Super**.

| Binding | Action |
|---|---|
| `SUPER + Return` | Foot terminal |
| `SUPER + D` | Rofi app launcher |
| `SUPER + A` | Rofi window switcher |
| `SUPER + W` | Chromium |
| `SUPER + E` | Dolphin |
| `SUPER + Q` | Close window |
| `SUPER + L` | Lock (hyprlock) |
| `SUPER + SHIFT + Q` | Power menu |
| `SUPER + SHIFT + M` | Services menu |
| `SUPER + SHIFT + N` | Wi-Fi menu |
| `SUPER + SHIFT + E` | Exit Hyprland |
| `SUPER + SHIFT + R` | Reload Hyprland config |
| `SUPER + SHIFT + B` | Reload Waybar |
| `SUPER + SHIFT + D` | Displays off (DPMS) |
| `SUPER + SHIFT + T` | Theme picker |
| `SUPER + /` | Keybind cheat sheet |
| `SUPER + X` | Clipboard history |
| `SUPER + C` | Colour picker (hyprpicker) |
| `Print` | Screenshot region |
| `SHIFT + Print` | Screenshot window |
| `SUPER + Print` | Screenshot output |
| `SUPER + {left,right,up,down}` | Focus direction |
| `SUPER + SHIFT + {left,right,up,down}` | Swap window in direction |
| `SUPER + CTRL + {left,right,up,down}` | Resize window (20 px steps) |
| `SUPER + {1..9,0}` | Focus workspace 1–10 |
| `SUPER + SHIFT + {1..9,0}` | Move window to workspace |
| `SUPER + V` | Toggle floating |
| `SUPER + F` | Toggle fullscreen |
| `SUPER + SHIFT + F` | Toggle maximize |
| `SUPER + SHIFT + P` | Pin window |
| `SUPER + TAB` | Next window in group |
| `SUPER + S` | Toggle scratchpad |
| `SUPER + R` | Enter resize submap |
| `SUPER + mouse drag` | Move window |
| `SUPER + right drag` | Resize window |
| `ALT + Tab` | Cycle windows |
| `XF86Audio*` | `wpctl` volume/mute, `playerctl` media |
| `XF86MonBrightness*` | `brightnessctl` 10 % steps |

The volume, brightness and media binds use `locked = true`, so they keep
working on the lock screen.

### Theme

`~/.config/theme/palette.json` is the single source of truth for colours and
layout. `render.py` regenerates every themed file; `themes.py` switches between
the four Axyl designs and the vendored opencode themes:

```bash
~/.config/theme/render.py            # regenerate
~/.config/theme/render.py --reload   # regenerate + reload running apps
~/.config/theme/themes.py set glacier
~/.config/theme/themes.py pick       # rofi picker (Super + Shift + T)
```

The Pi session sets `AXYL_PERF=1`, so `conf/appearance.lua` starts with
shadow, blur and animations off. `hypr-effects full` turns them on for the
current session; `hypr-effects performance` turns them off again.

---

## Building

The image is assembled natively on **aarch64**: a full desktop pacstrap cannot
be cross-installed from x86_64 without qemu-user, which is far too slow.

```bash
./setup.sh            # docker (+ optional QEMU/mtools for ./test.sh)
./build.sh            # -> axyl-out/pi/axyl-pi-<date>-aarch64.img.xz
AXYL_VERSION=1.2.3 ./build.sh
AXYL_NO_CACHE=1 ./build.sh   # re-download the ALARM root filesystem
```

`build.sh` builds `docker/Dockerfile.pi` (the upstream Arch Linux ARM tarball
as a build root), then runs `tools/build-pi-image.sh` inside it with loop
devices. The script creates an 8 GiB sparse image, partitions it, pacstraps
`pi/packages`, copies `skel/` and the `pi/rootfs/` overlay, runs
`pi/customize_rootfs.sh` in the chroot, publishes the Broadcom DTBs at the
boot-partition root (where the firmware looks for them), writes
`config.txt`/`cmdline.txt` with the real root `PARTUUID`, verifies the firmware
files are present, and compresses the result with `xz`.

Outputs: `axyl-pi-<version>-aarch64.img.xz`, its `.sha256`, and
`axyl-pi-manifest.txt`.

### Testing

```bash
./test.sh --graphical    # newest image, virtio-gpu + GTK window
./test.sh                # serial console
./test.sh --dry-run      # print the QEMU command
```

`test.sh` boots the image's kernel and initramfs under `qemu-system-aarch64 -M
virt` with the raw image as a virtio disk. QEMU does not emulate the VideoCore
firmware, so `config.txt`, `start4.elf` and the real boot path are bypassed;
this catches kernel, initramfs, root-mount and desktop problems, not firmware
or GPU ones. Real hardware testing is still required before a release.

### Repository layout

```
pi/
  pacman.conf          ALARM repositories (core, extra, alarm)
  mirrorlist           ALARM mirrors for the image and installed systems
  packages             package set pacstrapped into the image
  packages.target      package set axyl-install pacstraps onto a new disk
  boot/config.txt      firmware configuration (vc4 KMS, SPI console, Pi 5 PCIe)
  boot/cmdline.txt     root=PARTUUID template
  boot/overlays/       axyl-waveshare35.dts/.dtbo (ILI9486 console panel)
  customize_rootfs.sh  chroot hook: locale, user, services, initramfs
  rootfs/              overlay copied into the image root
    etc/               os-release, greetd autologin, NetworkManager powersave,
                       mkinitcpio, zram, systemd units
    usr/local/bin/     axyl-install, axyl-setup, axyl-seed, axyl-growroot,
                       axyl-display-detect, start-hyprland-session,
                       chromium-wayland, axyl-game, axyl-mirrorlist, axyl-update
skel/                  shared desktop configuration, synced from master
docker/Dockerfile.pi   aarch64 builder root filesystem
tools/build-pi-image.sh  image assembly (runs inside the builder)
tools/sync-skel.sh     pull skel/ from origin/master
tools/reassemble-image.sh  join and verify split release assets
build.sh flash.sh test.sh setup.sh
pi-audit-fixes-2026-12-16.md  device audit notes (ownership bug, mirrors, powersave)
.github/workflows/build-pi.yml
```

### Branch model

`pi` is created from `master` and never merges back. `skel/` is the one shared
tree and is **owned by master** — the Pi branch never edits it:

```bash
./tools/sync-skel.sh            # copy skel/ from origin/master
./tools/sync-skel.sh --force    # discard local skel edits first
```

Platform differences come from environment hooks that already exist on master:
`start-hyprland-session` sets `AXYL_BROWSER=chromium-wayland` (read by
`conf/variables.lua`) and `AXYL_PERF=1` (read by `conf/appearance.lua`).

### CI

`.github/workflows/build-pi.yml` builds on `ubuntu-24.04-arm`, verifies the
image structure (MBR, firmware files, `os-release`, installed binaries,
greetd autologin), splits it into 1900 MiB parts, and publishes a GitHub
release for tags matching `pi-v*`. Hosted runners have no `/dev/kvm` and no Pi
firmware emulation, so CI cannot boot the desktop or exercise the SPI panel.

---

## Known limitations

- **Pi 5 is experimental.** Its bootloader lives in the SPI EEPROM, so the
  image only ships `config.txt`, the kernel, the `bcm2712` device tree and the
  overlays; the build warns if the Pi 5 device tree is missing.
- **No MangoHud** on aarch64: `axyl-game` detects the missing binary and skips
  it. GameMode and gamescope are installed.
- **Chromium, not Brave**: `brave-bin` is x86_64-only. The `brave` shell alias
  from the shared dotfiles does nothing here.
- **No emoji picker**: `rofi-emoji` is not packaged for ALARM; `Super + Shift +
  X` exits with an error from Rofi.
- **No hardware video decode in Chromium** beyond what V3D/V4L2 offers; expect
  software decoding for high-bitrate 4K.
- **No RTC**: the clock is set from the network by `systemd-timesyncd`.
- **USB boot on Pi 4** requires a one-time EEPROM boot-order change.
- The desktop runs on the `vc4-kms-v3d` driver with 256 MiB CMA. Raising
  `cma-256` in `config.txt` helps 4K displays on 8 GB boards.

## Credentials

| Account | Password | Notes |
|---|---|---|
| `axyl` | `axyl` | Desktop user, passwordless sudo on the image, SSH login |
| `root` | locked | `sudo -i` |

`axyl-setup` (installed systems) re-applies the greeter-only greetd config,
repairs root ownership on `/` and `/usr`, applies the NetworkManager Wi-Fi
powersave setting, installs/restores the SPI overlay, enables the tty1 console
fallback and seed/grow services when present, and re-renders the theme. The
installer does **not** keep passwordless sudo on the target.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Rainbow screen / no HDMI output | Firmware did not find `config.txt` or `Image` | Check the FAT partition; the build verifies both files |
| Firmware boots but there is no kernel output | Board DTB missing from the boot-partition root | `ls /boot/bcm271*-*.dtb`; the build copies them from `/boot/dtbs/broadcom` |
| `dtoverlay=`/`dtparam=` lines are ignored | The firmware resolves overlay targets through the base DTB's labels, and ALARM ships upstream trees (`spi` rather than `spi0`) | Use labels that exist or an overlay with `target-path`; verify in `/proc/device-tree` |
| 3.5" SPI LCD stays blank | A blank panel means the overlay did not apply, the board uses different DC/RESET pins, or the SPI node lacks `cs-gpios` | `ls /proc/fb` must show `fb_ili9486` and `virtual_size` must be `480,320`; see *SPI display console*; Wayland needs HDMI or DSI |
| No DRM device / Hyprland falls back to pixman | `vc4-kms-v3d.dtbo` missing | Install `raspberrypi-overlays`; `ls /boot/overlays/vc4-kms-v3d.dtbo` |
| Boots to the tty1 console instead of Hyprland | No HDMI/DSI connector is connected, so `axyl-display-detect` keeps the console on the SPI panel | Attach HDMI/DSI, or start `greetd` manually; the SPI panel cannot carry Wayland |
| Kernel panic `VFS: Unable to mount root fs` | Root `PARTUUID` mismatch or missing storage module | Re-flash; the initramfs includes `sdhci`, `nvme`, `xhci_pci`, `usb_storage` |
| Desktop starts but the card stays 8 GiB | `axyl-growroot` failed | `sudo growpart /dev/mmcblk0 2 && sudo resize2fs /dev/mmcblk0p2`, then `sudo touch /var/lib/axyl/grown` |
| `sshd` logs `Unsafe AuthorizedKeysCommand "/usr/bin/userdbctl"` or `systemd-tmpfiles` warns `unsafe path transition / (owned by 1001)` | Old images leaked the checkout uid onto `/`, `/usr` and `/usr/lib/os-release` | `sudo chown root:root / /usr /usr/lib/os-release && sudo chmod 0755 /usr`, or run `sudo axyl-setup` / re-flash |
| Mirrorlist is slow, stale or has a dead mirror | Static mirror list | `sudo axyl-mirrorlist`; `mirrorlist.pacnew` is handled by `NoUpgrade` and the updater |
| Wi-Fi menu lists nothing | NetworkManager not running or the interface is rfkill-blocked | `sudo systemctl status NetworkManager`, `rfkill list` |
| Wi-Fi associates but LAN/internet fails while Ethernet is also connected | Both interfaces are on the same subnet, so the wired route wins and replies leave on the wrong interface | Unplug Ethernet (Wi-Fi takes over), or raise the wired profile's route metric |
| No sound | Wrong PipeWire sink | `wpctl status`, `pavucontrol`; Pi 5 has no analog jack |
| Blur and animations are off | `AXYL_PERF=1` in the session | `hypr-effects full` |
| Edits to `~/.config/hypr/*.conf` do nothing | Hyprland loads `hyprland.lua` | Edit `conf/*.lua` |
| Theme changes revert after re-login | Most configs are generated | Change `theme/palette.json`, run `render.py` |
| Pi 4 will not boot from the USB SSD | EEPROM boot order still SD-first | Update the bootloader EEPROM |
| Pi 5 does not see the NVMe drive | PCIe disabled or unsupported HAT | `dtparam=pciex1` in `config.txt`, check `lspci` |

### SPI display console

The image ships `axyl-waveshare35.dtbo` (source:
`pi/boot/overlays/axyl-waveshare35.dts`) and enables it in `config.txt` with
`dtoverlay=axyl-waveshare35`. It targets the SPI controller by path because
ALARM's upstream device tree labels it `spi`, not the `spi0` the Raspberry Pi
`piscreen` overlay expects; the stock overlay is skipped without an error.

fbtft is a legacy framebuffer, not a KMS output, so the panel can only carry
the text console; Hyprland needs HDMI or DSI. `axyl-display-detect.service`
starts greetd only when a DRM connector reports `connected`. Otherwise it
leaves the `getty@tty1` login prompt on the panel. `quiet` stays in
`cmdline.txt`, so the panel settles on the prompt instead of boot noise.

The overlay matches the Waveshare 3.5" A / "3.5 Inch RPi Display" (XPT2046
touch): **DC = GPIO24, RESET = GPIO25**, `rotate = <270>`, `regwidth = <16>`,
and the panel's `0xB0` / `MADCTL 0x28` init sequence. Removing
`dtoverlay=axyl-waveshare35` from `config.txt` disables the panel for a
HDMI/DSI-only system.

If the panel stays blank ("backlight on, white screen"), the usual causes are
a different board wiring (the 3.2" boards use DC 25 / RESET 27), a missing
`cs-gpios` on the SPI node, or control pins left in their firmware alt
function. Rebuild the overlay from the shipped source with:

    dtc -@ -I dts -O dtb -o axyl-waveshare35.dtbo axyl-waveshare35.dts

Check `/sys/class/graphics/fb0/virtual_size` (expect `480,320`) and
`/proc/fb` (expect `fb_ili9486`) after boot.

