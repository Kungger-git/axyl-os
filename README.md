# Axyl Linux

Axyl is a custom Linux live/install ISO built with `archiso`. It boots into a
pre-configured **Hyprland / Wayland** desktop using the opencode dark palette
(`#0a0a0a` background, `#fab283` accent). The live session starts as user
`axyl`; the installer creates a normal account with a real password and a
greeter on the installed system.

Two variants are available:

| Variant | Init system | UEFI bootloader | Output |
|---|---|---|---|
| `arch` | systemd | GRUB | `axyl-out/arch/axyl-arch-*.iso` |
| `artix` | runit | GRUB | `axyl-out/artix/axyl-artix-*.iso` |

Both variants identify as **Axyl Linux** in `/etc/os-release` and
`/usr/lib/os-release`; the underlying base remains visible through `ID=arch`
or `ID=artix`.

Both build inside Docker; no native Arch or Artix host is required.

---

## Screenshots

Captured from the built ISO running in QEMU (1600×900 framebuffer, Hyprland on
software GL), not mock-ups. The session was driven over QMP with
`tools/qmp.py`; the only edits are crops and the downscale to README width.

### Designs

![The four Axyl designs switching](docs/screenshots/designs.gif)

| `ember` — floating islands, blur, opencode | `glacier` — flat bar, no blur, nord |
|---|---|
| ![ember](docs/screenshots/design-ember.png) | ![glacier](docs/screenshots/design-glacier.png) |
| `amber` — chunky slab, no blur, gruvbox | `violet` — bottom dock, blur, synthwave84 |
| ![amber](docs/screenshots/design-amber.png) | ![violet](docs/screenshots/design-violet.png) |

Switch with `Super + Shift + T` (the picker previews on highlight) or
`~/.config/theme/themes.py set <name>`.

### Boot and install

| Live UEFI boot menu (systemd-boot) | `axyl-install` |
|---|---|
| ![Boot menu](docs/screenshots/boot-menu.png) | ![Installer](docs/screenshots/installer.png) |

![Installer running](docs/screenshots/installer.gif)

### Desktop menus

| Theme picker (`Super + Shift + T`) | App launcher (`Super + D`) |
|---|---|
| ![Theme picker](docs/screenshots/theme-picker.png) | ![App launcher](docs/screenshots/app-launcher.png) |
| Power menu (`Super + Shift + Q`) | Services menu (`Super + Shift + M`) |
| ![Power menu](docs/screenshots/power-menu.png) | ![Services menu](docs/screenshots/services.png) |

### Gaming

`axyl-game` runs a title under GameMode with MangoHud (or inside a nested
gamescope window with `--gamescope`). SuperTux here runs on the VM's software
renderer, so the frame rate is far below what real hardware produces:

![MangoHud overlay](docs/screenshots/gaming-mangohud.png)

---

## Build

```bash
# Arch variant (systemd)
./build.sh arch

# Artix variant (runit)
./build.sh artix
```

The first build also builds a vendored `brave-bin` package from the AUR inside a
throwaway Arch container. Brave is AUR-only, so the ISO itself never needs AUR
access. Built ISOs, `SHA256SUMS`, and a small manifest are written under
`axyl-out/<variant>/`.

The builder images are rebuilt on each run. `mkarchiso` runs privileged inside
Docker to create the loop-mounted ISO.

### Steam Deck branch

The `steam-deck` branch builds against Valve's SteamOS package repositories
instead of Arch's:

| Purpose | Repositories |
|---|---|
| Build + live + installed system | `jupiter-3.9`, `holo-3.9`, `core-3.9`, `extra-3.9`, `multilib-3.9` |

The only mirror used is
`https://steamdeck-packages.steamos.cloud/archlinux-mirror/$repo/os/$arch`.
`holo-keyring` is installed and `pacman-key --populate archlinux holo` runs in
`customize_airootfs.sh`, so the live and installed system verify Valve's
signatures. The build host has no Valve keyring, so `archiso/pacman.conf` sets
`SigLevel = Never` for the SteamOS repos – that applies to the Docker builder
only.

`axyl-install` copies both `/etc/pacman.conf` and `/etc/pacman.d/mirrorlist`
into the target, so an installed system keeps the SteamOS repos.

The `master` branch is unaffected and still uses Arch `core`/`extra`/`multilib`.

#### Axyl Deck desktop on stock SteamOS

`steamdeck/` adds an optional Axyl Hyprland desktop to a **stock SteamOS** Deck
without replacing Game Mode or KDE. Run `steamdeck/install.sh` in Desktop Mode:
it installs the Hyprland stack from the SteamOS repos, registers the
`axyl-hyprland.desktop` SDDM session from
`/var/lib/axyl-deck/share/wayland-sessions` (so a SteamOS update cannot delete
it), and installs the **Axyl Deck** app
(`axyl-switch`), the hardware CLI (`axyl-deck`) and the on-screen keyboard
toggle (`axyl-osk`). It also adds **Axyl Deck** to the Steam library, so Game
Mode can start the desktop straight from the library tile.

```bash
cd steamdeck
./install.sh
axyl-switch hyprland        # one-shot switch; a reboot returns to Game Mode
axyl-switch game --yes      # back to Steam Game Mode
```

Switching is one-shot through `steamosctl`, so `DefaultLoginMode` is never
changed. The installer keeps KDE's configuration intact, backs up every
overwritten user file, and stages a repair tree plus the
`axyl-deck-repair.service` boot unit so the setup is rebuilt after a SteamOS
update. The **Axyl Deck** desktop icon runs `axyl-deck-launch`: it verifies the
installed files on every launch and automatically reinstalls the packages and
session entry (with one administrator prompt) if the boot repair was skipped.
Inside the Hyprland session a short power-button press
opens a six-action power menu (Sleep, Restart, Power Off, Return to Game Mode,
Logout, Cancel), while a long hold stays the hardware force-off; the controller
bridge (`axyl-deck-input`) gives the Deck buttons, sticks and trackpads their
desktop mapping. When an RTL8811CU/RTL8821CU USB Wi-Fi dongle is plugged in, the
installer also builds a patched `rtw88` against the running SteamOS kernel
(`--wifi`/`--no-wifi`, on by default with a dongle present) and pins it through
`/etc/modprobe.d/axyl-rtw88.conf`; `axyl-wifi` reports, rebuilds and removes it.
See `steamdeck/README.md` for controls, the on-screen keyboard, hardware
controls, and uninstall, and `steamdeck/CONTROLS.md` for a diagrammed guide to
every button.

### CI (GitHub Actions)

`.github/workflows/build-isos.yml` builds both variants in parallel on
GitHub-hosted runners. It runs on:

- pushes to `master` that touch the build inputs, plus `v*` tags
- pull requests that touch the build inputs
- manual dispatch (`both`, `arch`, or `artix`)
- a weekly schedule (Mondays 03:00 UTC)

Each job frees runner disk space, ensures loop devices exist, and caches the
vendored `brave-bin` package (refreshed monthly or when
`docker/Dockerfile.brave` changes). The ISOs are 2.5–2.8 GB, so they are split
into <1900 MiB parts before upload to stay under the 2 GiB per-file limit for
artifacts and release assets.

Every run uploads `axyl-iso-arch` / `axyl-iso-artix` artifacts (14 days) with
the parts, `.sha256`, manifest, and `reassemble-iso.sh`. A `v*` tag also
publishes a GitHub Release with the same files. Reassemble a downloaded ISO:

```bash
./reassemble-iso.sh axyl-arch-2026.11.26-x86_64.iso
```

Tagged builds use the tag (without the leading `v`) as the ISO version;
branch and local builds keep the current date. Standard runners have no
`/dev/kvm`, so CI verifies the checksum, El Torito boot record, initramfs, and
EFI loader but does not boot the desktop.

Optional repository secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`
authenticate the base-image pulls and avoid anonymous Docker Hub rate limits.

Cut a release by pushing a `v*` tag:

```bash
git tag v1.2.0
git push origin v1.2.0
```

### Flash to USB

```bash
sudo ./flash.sh
# or choose an ISO explicitly:
sudo ./flash.sh axyl-out/arch/axyl-arch-*.iso
```

`flash.sh` lists **USB devices only**, excludes the live/root disk, verifies the
`.sha256` file when present, and requires you to type `FLASH` before writing.
Internal disks are never offered.

### Test in QEMU

Hyprland needs a DRM/EGL-capable virtual GPU. Use `virtio-vga-gl` with an
OpenGL display when available; otherwise use `-vga virtio` and a GL-capable
display.

The examples below use a disposable qcow2 disk. Never point `--disk` at a host
disk: inside QEMU the test disk is `/dev/vda`.

```bash
ISO=axyl-out/arch/axyl-arch-*.iso   # or axyl-out/artix/axyl-artix-*.iso
DISK="$HOME/axyl-test.qcow2"
qemu-img create -f qcow2 "$DISK" 20G
```

Boot the live ISO in BIOS mode:

```bash
qemu-system-x86_64 \
  -machine q35 -enable-kvm -cpu host -smp 2 -m 2048 \
  -device virtio-vga-gl -vga none -display gtk,gl=on \
  -nic user,model=virtio-net-pci \
  -boot order=d,menu=off \
  -drive file="$DISK",if=virtio,format=qcow2 \
  -cdrom "$ISO"
```

UEFI live boot (requires `edk2-ovmf`):

```bash
cp /usr/share/ovmf/x64/OVMF_VARS.4m.fd /tmp/axyl-OVMF_VARS.fd

qemu-system-x86_64 \
  -machine q35 -enable-kvm -cpu host -smp 2 -m 2048 \
  -device virtio-vga-gl -vga none -display gtk,gl=on \
  -nic user,model=virtio-net-pci \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/ovmf/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file=/tmp/axyl-OVMF_VARS.fd \
  -boot order=d,menu=off \
  -cdrom "$ISO"
```

The live session autologs in as `axyl` (password `axyl`; `root` is `toor`).
Check the live desktop:

```bash
pactl info
command -v brave dolphin nvim
```

Install to the disposable disk from inside the live session:

```bash
sudo axyl-install --auto --disk /dev/vda --yes --password axyl
```

The installer must finish with `ok Installation complete.` If it reports that
the target is still mounted and a lazy unmount was requested, shut down the VM
and boot the installed disk once before using it.

Boot the installed system without the ISO attached:

```bash
qemu-system-x86_64 \
  -machine q35 -enable-kvm -cpu host -smp 2 -m 2048 \
  -device virtio-vga-gl -vga none -display gtk,gl=on \
  -nic user,model=virtio-net-pci \
  -boot order=c,menu=off \
  -drive file="$DISK",if=virtio,format=qcow2
```

For a UEFI install, keep the two `-drive if=pflash` options from the UEFI live
command and boot the installed disk with `-boot order=c`.

The installed system starts greetd on tty7. Log in as `axyl` with the password
passed to the installer, then verify Hyprland, Waybar, audio, Brave, Dolphin,
and Neovim. `Ctrl+Alt+F2` should show a separate text login.

Additional checks on the installed target:

```bash
# One Waybar pill per pack; a single-battery machine (the Deck) gets one
# unlabelled pill from "auto".
~/.local/bin/waybar-battery BAT0
~/.local/bin/waybar-battery auto
~/.local/bin/battery-guard --status

# Waybar module menu lists every module with its current on/off state.
~/.config/rofi/waybar.sh --list
~/.config/theme/render.py --waybar-list

# Optional Waybar helpers: JSON output and availability checks.
~/.local/bin/waybar-power --available && ~/.local/bin/waybar-power
~/.local/bin/waybar-sensors --available && ~/.local/bin/waybar-sensors
~/.local/bin/waybar-gpu --available && ~/.local/bin/waybar-gpu
~/.local/bin/waybar-updates

# Services menu (Super+Shift+M) lists only installed services.
~/.config/rofi/services.sh --list

# Time sync (systemd-timesyncd on Arch, chrony on Artix).
timedatectl status        # Artix: chronyc tracking

# Early microcode hook is present.
grep '^HOOKS=' /etc/mkinitcpio.conf
```

Test both `arch` and `artix` ISOs. Audio startup is systemd-user based on Arch
and uses the manual PipeWire branch on Artix; in both cases `pactl info` should
report `/run/user/1000/pulse/native`.

---

## Install

The installer is a real full-disk ext4 installer for UEFI and BIOS:

```bash
# Interactive: lists internal disks, asks for a password, requires ERASE.
sudo axyl-install

# Unattended (erases /dev/sda):
sudo axyl-install --auto --disk /dev/sda --yes --password 'choose-a-password'
```

Options: `--user`, `--hostname`, `--timezone`, `--allow-usb`. USB targets are
refused by default. The live/root disk is always refused. The target disk is
partitioned GPT: a 512 MiB EFI partition (UEFI) or 1 MiB BIOS boot partition,
plus the rest as ext4.

The installer:

- installs the variant's package manifest from `/usr/local/share/axyl/`
  (includes `pipewire-audio`, `iw`, and `wireless-regdb`);
- copies the live `/etc/skel` (Hyprland, Waybar, Mako, Foot, Rofi, Neovim,
  Dolphin/KDE, theme engine, Brave wrapper) to the target;
- installs the vendored Brave package;
- creates the user, sets the password, locks root, enables `wheel` sudo;
- enables NetworkManager, Bluetooth, greetd, Early OOM, and a fallback tty2
  console; `fwupd-refresh.timer` is enabled on Arch, while Artix uses manual
  `fwupdmgr` runs because fwupd there is D-Bus-activated;
- enables `systemd-timesyncd` on Arch and `chrony` under runit on Artix; both
  live and installed systems sync time. `upower` is not explicitly listed or
  enabled; Waybar pulls it in as a dependency, but the battery helpers read
  sysfs directly;
- adds the `microcode` initramfs hook for `intel-ucode`/`amd-ucode`;
- drops `resolve` from `nsswitch.conf` (systemd-resolved is not installed) and
  hardens the vfat ESP with `fmask=0077,dmask=0077`;
- writes zram swap (half of RAM, capped at 4 GiB, zstd) plus
  `vm.swappiness=100`/`vm.page-cluster=0`, and hardware-neutral TLP defaults;
- mounts the root filesystem `noatime`, boots with `zswap.enabled=0` (no double
  compression next to zram), and enables weekly TRIM — `fstrim.timer` on Arch,
  the `axyl-tune` runit service on Artix;
- boots the installed system with a 2 s GRUB menu;
- regenerates the user's theme files for the real home directory;
- installs and configures GRUB for the detected firmware;
- writes a greeter-based `/etc/greetd/config.toml` (no live autologin).

Artix's package manifest uses Artix `system/world/galaxy`; only
`mkinitcpio-archiso` and `arch-install-scripts` come from Arch `[extra]` during
the live build.

---

## Desktop

- **Compositor/session**: Hyprland (Lua config), Wayland with XWayland fallback
- **Bar**: Waybar (left-click the `A` opens and closes the launcher; right-click
  it opens the Waybar module menu)
- **Notifications**: Mako
- **Launcher**: Rofi
- **Terminal**: Foot (Kitty stays installed as a fallback)
- **Browser**: Brave (`brave-wayland` Ozone wrapper)
- **File manager**: Dolphin (KDE/KIO, Kvantum + qt6ct theming)
- **Editor**: Neovim with a vendored `lazy.nvim` plugin tree and offline
  Treesitter parsers
- **Shell**: zsh + Starship, autosuggestions, syntax highlighting
- **Audio**: PipeWire/WirePlumber, `wpctl`, pavucontrol
- **Bluetooth**: bluez + a small default-sink helper
- **Batteries**: `waybar-battery` renders one Waybar pill per pack (BAT0/BAT1),
  hides packs that are absent, and collapses to one unlabelled pill with
  `auto` on single-battery machines; `battery-guard` sends low-charge and
  charge-limit notifications from sysfs
- **Waybar module menu**: `Super + Alt + B` (or right-clicking the `A`) opens a
  Rofi menu to toggle every module, including opt-in extras: power meter,
  temperatures & fan, GPU usage, disk usage, Bluetooth, keyboard layout, resize
  mode, window title, media player and pending pacman updates. The existing
  modules stay the defaults; every extra is off by default. The selection is
  saved per profile in `~/.config/waybar/modules.json` and survives theme/design
  changes. `waybar-power` reads Intel RAPL package domains when `energy_uj` is
  readable, falls back to the battery rail (`power_now`, else `current_now ×
  voltage_now`) and reports GPU hwmon power in the tooltip; when no source is
  readable the pill hides itself. `--available` on each helper lets the menu
  mark unsupported modules as unavailable.
- **Services menu**: Rofi toggles Bluetooth, Early OOM, Wi-Fi adapters, and
  installed services; uses `systemctl` on Arch and `sv` on Artix. It also offers a
  "Network wait-online" boot toggle and a "Hyprland effects" switch that turns
  blur, shadows, and animations off at runtime.
- **Wi-Fi menu**: `Super + Shift + N` opens a Rofi list of visible networks from
  `nmcli`, with a password prompt, disconnect, and rescan.
- **Display sleep menu**: `Super + Shift + I` opens a Rofi timer for the
  hypridle display timeout (1, 5, 10, 15, 30 or 60 minutes, or never). The
  choice is written to `~/.config/hypr/hypridle.conf` and hypridle restarts.
- **Theme engine**: `~/.config/theme/render.py` renders Hyprland, Waybar,
  Mako/Rofi, Foot/Kitty, Starship, Neovim, Cava, KDE, Qt6ct, and GTK. Colours
  and layout both come from `~/.config/theme/palette.json`; the four shipped
  designs live in `~/.config/theme/designs.json`.

### Designs

Four complete looks ship in the image. Each one sets the palette **and** the
layout — bar style and position, rounding, gaps, borders, blur and shadows —
so switching changes the whole feel of the desktop, not just the colours.

| Design | Bar | Rounding | Blur | Matches |
|---|---|---|---|---|
| `ember` | floating islands, top | 12 px | on | opencode (default) |
| `glacier` | flat full-width, top | 4 px | off | nord |
| `amber` | chunky slab, top | 8 px | off | gruvbox |
| `violet` | glass dock, bottom | 14 px | on | synthwave84 |

```bash
~/.config/theme/themes.py list             # designs first, then opencode themes
~/.config/theme/themes.py set glacier      # palette + layout
~/.config/theme/themes.py set tokyonight   # colours only, layout kept
~/.config/theme/themes.py pick             # rofi picker (SUPER + SHIFT + T)
```

In the picker, moving the highlight recolours the desktop so you can see a
theme before committing; `Enter` applies it, `Esc` puts the previous palette
back.

Designs also pick the opencode TUI theme shown in the table. `glacier` and
`amber` turn blur off, which is the cheapest option on low-end GPUs;
`violet` moves the bar to the bottom and is the heaviest.
- **Lock/idle**: hyprlock + hypridle
- **Screenshots**: `~/.local/bin/screenshot` (grim + slurp, saves to
  `~/Pictures/Screenshots` and copies to the clipboard)
- **Clipboard**: cliphist + wl-clipboard

### Performance defaults

The image targets low-spec hardware: zram instead of disk swap, TLP power
management, Early OOM, the `schedutil` governor, `noatime`, periodic TRIM,
per-design Hyprland blur (off in `glacier` and `amber`), and Waybar polling no
faster than 5 s. Live menus boot
automatically after 3 s (Arch) or 5 s (Artix), and installed systems use a 2 s
GRUB menu. `~/.local/bin/hypr-effects performance` (or the Services menu) turns
blur, shadows, and animations off for the current session; `hyprctl reload`
restores the configured look.

### Gaming, firmware, and microphones

`axyl-game` wraps a game with GameMode and MangoHud in the current Hyprland
session. MangoHud is applied through the `mangohud` wrapper, so OpenGL titles
get the overlay too (`MANGOHUD=1` alone only covers Vulkan):

```bash
axyl-game /path/to/game
axyl-game --gamescope /path/to/game    # nested 1920x1080@60 gamescope window
axyl-game --no-mangohud /path/to/game
```

`AXYL_GAME_WIDTH`, `AXYL_GAME_HEIGHT`, and `AXYL_GAME_REFRESH` change the
gamescope output size. MangoHud uses `~/.config/MangoHud/MangoHud.conf`; press
`Shift+F12` to toggle it. This is a per-game wrapper only: log in normally to
Hyprland and launch games through it, rather than booting a separate Gamescope
session.

Firmware updates are manual with `sudo fwupdmgr get-updates` and
`sudo fwupdmgr update`. Arch enables `fwupd-refresh.timer`; on Artix fwupd is
D-Bus-activated with no runit service, so run `fwupdmgr refresh` yourself.
Flatpak is installed for sandboxed applications (`flatpak remote-add --if-not-exists
flathub https://flathub.org/repo/flathub.flatpakrepo`).

PipeWire's echo canceller loads from
`~/.config/pipewire/pipewire.conf.d/99-axyl-echo-cancel.conf`. Pick
**Axyl Echo-Cancelled Microphone** in the app's input device list for speaker
echo suppression; when no speakers are active it falls back to the normal
microphone.

The image intentionally ships no 32-bit/multilib gaming stack. Steam and
other 32-bit titles need the `multilib` repository enabled and a
`[multilib]`-aware package list, which this ISO does not configure.

### Main keybindings

All bindings use **Super**.

| Binding | Action |
|---|---|
| `Super + Return` | Terminal |
| `Super + D` | App launcher |
| `Super + W` | Brave |
| `Super + E` | Dolphin |
| `Super + Shift + Q` | Power menu |
| `Super + Shift + M` | Services menu (Bluetooth, Wi-Fi, Docker, VPN, effects) |
| `Super + Shift + N` | Wi-Fi menu (scan and join networks) |
| `Super + Shift + I` | Display sleep timer (1/5/10/15/30/60 min or never) |
| `Super + Alt + B` | Waybar module menu (toggle modules, reset defaults) |
| `Super + Shift + R` | Reload Hyprland |
| `Super + /` | Keybind cheat sheet |
| `Super + Shift + T` | Theme picker |
| `Super + X` | Clipboard history |
| `Super + 1..9` | Workspaces |
| `Super + Shift + 1..9` | Move window to workspace |
| `Super + R` | Enter resize mode |
| `Print` | Region screenshot |

`Super + Shift + Q` uses `hyprlock`, `systemctl` power actions, and the Rofi
power menu installed in `~/.config/rofi/powermenu.sh`. The menu falls back to
`loginctl` when `systemctl` is absent; the power verbs are an elogind feature,
so the fallback is what Artix uses.

---

## Live session

| Account | Password |
|---|---|
| `axyl` | `axyl` |
| `root` | `toor` |

`axyl` has passwordless sudo **in the live session only**. The installed system
does not keep that rule. Live autologin is implemented with greetd
`initial_session`; the installer writes a greeter-only config for the target.

The live timezone is `Asia/Manila`, hostname is `axyl`. The live desktop also
syncs time automatically (`systemd-timesyncd` on Arch, `chrony` on Artix).

---

## Repository layout

```
archiso/        Arch profile: packages, profiledef, airootfs
artixiso/       Artix overlay/profile
skel/           shared /etc/skel (desktop, shell, nvim, theme)
steamdeck/      Axyl Hyprland desktop payload for stock SteamOS (steam-deck branch)
docker/         builder Dockerfiles (arch, artix, brave)
docs/           README screenshots (captured from the ISO in QEMU)
.github/        CI workflow (builds both ISOs, releases on v* tags)
tools/          QEMU helper and ISO reassembly
build.sh        per-variant ISO build, checksums, manifest
flash.sh        USB-only flasher with checksum verification
```

`skel/` is injected into `/etc/skel` at build time. Personal host data
(`~/.ssh`, browser profiles, histories, caches, secrets, host-specific testing
repos) is intentionally not copied.
