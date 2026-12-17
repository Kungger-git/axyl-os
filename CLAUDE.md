# CLAUDE.md — Axyl Linux ISO (Arch + Artix, Hyprland)

This file is the authoritative reference for all future Claude sessions in this repository. Follow every rule here precisely and consistently.

---

## Project Overview

**Axyl Linux** is a custom Linux live/install ISO built with `archiso`. It boots straight into a **Hyprland / Wayland** desktop themed with the opencode dark palette (`#0a0a0a` background, `#fab283` accent), with greetd autologin, Waybar, Mako, Rofi, Foot, and an interactive full-disk installer.

There is **no bspwm, X11 session, polybar, sxhkd, picom, or dunst** in this tree. Anything describing those is stale by definition.

| Variant | Init system | Live BIOS | Live UEFI | Installed bootloader |
|---|---|---|---|---|
| `arch` | systemd | syslinux | systemd-boot | GRUB |
| `artix` | runit | syslinux | GRUB | GRUB |

**Build command:** `./build.sh [arch|artix]` — defaults to `arch`.

**Editing environment:** Windows (VS Code / OneDrive). **Build environment:** any Linux host with Docker. Both variants build inside Docker; no native Arch or Artix host is required.

---

## Repository Layout

`build.sh` assembles a temporary profile directory per variant, then runs `mkarchiso` inside a container:

1. Copy `archiso/` (base for both variants)
2. For artix only: overlay `artixiso/` on top (`cp -rT` — files in `artixiso/` win on collision)
3. Copy `skel/` into `tmp/airootfs/etc/skel/` (shared; variant-neutral)
4. Copy the vendored `brave-bin` package into `tmp/airootfs/usr/local/share/axyl/`

`skel/` lives at the repo root so it is clearly owned by neither variant.

```
archiso/                              ← base profile for both variants
  profiledef.sh                       ← ISO metadata, bootmodes, compression, file_permissions
  packages.x86_64                     ← every package installed in the Arch live system
  pacman.conf                         ← profile pacman config (ParallelDownloads=1)
  airootfs/                           ← overlay copied verbatim into the live rootfs
    etc/
      axyl/variant                    ← "arch"  (artix overlay writes "artix")
      greetd/config.toml              ← live autologin via [initial_session], VT7
      issue, locale.conf, vconsole.conf, os-release
      mkinitcpio.conf
      pacman.conf, pacman.d/mirrorlist
      pacman.d/hooks/99-axyl-os-release.hook   ← keeps /usr/lib/os-release branded
      sysctl.d/99-zram.conf, systemd/zram-generator.conf, tlp.d/50-axyl.conf
    root/
      customize_airootfs.sh           ← chroot hook: runs after packages installed
    usr/local/bin/
      start-hyprland-session          ← Wayland session entry point (greetd)
      brave-wayland                   ← Brave with Ozone/Wayland flags
      axyl-install                    ← full-disk installer (both variants)
      axyl-setup                      ← post-install repair helper
      axyl-game                       ← GameMode + MangoHud (+ gamescope) wrapper
    usr/local/share/axyl/
      packages.target                 ← package list the installer pacstraps
      brave-bin-*.pkg.tar.zst         ← injected by build.sh (not committed)
  efiboot/loader/                     ← systemd-boot (live Arch UEFI)
  syslinux/syslinux.cfg               ← live BIOS menu (both variants)

artixiso/                             ← override layer: files here win over archiso/
  profiledef.sh                       ← Artix overrides (labels, uefi-x64.grub.esp)
  packages.x86_64                     ← Artix package list (runit packages, zramen, chrony)
  pacman.conf                         ← system/world/galaxy + Arch [extra]
  grub/grub.cfg                       ← live GRUB UEFI menu
  airootfs/
    etc/axyl/variant                  ← "artix"
    etc/greetd/config.toml            ← live autologin (identical to archiso)
    etc/mkinitcpio.conf               ← MODULES includes isofs
    etc/pacman.conf, pacman.d/mirrorlist
    etc/runit/sv/axyl-tune/run        ← sysctl + weekly fstrim, never exits
    etc/runit/sv/tlp/{run,finish}     ← TLP under runsv
    etc/runit/sv/zramen/conf          ← zramen tunables
    root/customize_airootfs.sh        ← runit services, initramfs rebuild
    usr/bin/{pacstrap,arch-chroot,genfstab}          ← arch-install-scripts payload
    usr/lib/initcpio/{hooks,install}/archiso*        ← mkinitcpio-archiso payload
    usr/local/bin/{axyl-install,axyl-setup,brave-wayland,start-hyprland-session}
    usr/local/share/axyl/packages.target

skel/                                 ← shared /etc/skel, injected by build.sh into both variants
  .bash_profile, .bashrc, .zshrc, .gtkrc-2.0
  .local/bin/
    screenshot                        ← grim + slurp, saves + copies to clipboard
    start-audio.sh                    ← PipeWire bootstrap (systemd or manual)
    bt-default-sink.sh                ← keeps a bluez sink as default (manual helper)
    waybar-battery                    ← JSON battery module for Waybar (BAT0/BAT1/auto)
    waybar-power                      ← JSON power meter (RAPL → battery → GPU fallback)
    waybar-sensors                    ← JSON CPU/board temperatures + fan (hwmon/thermal)
    waybar-gpu                        ← JSON GPU busy/temp/power (DRM/hwmon/nvidia-smi)
    waybar-updates                    ← JSON pending pacman update count
    battery-guard                     ← low-charge / charge-limit notifications (manual helper)
    hypr-effects                      ← runtime blur/shadow/animation switch
    timer                             ← themed ASCII countdown timer
  .config/
    hypr/hyprland.lua                 ← entry point; requires conf/*.lua
    hypr/conf/{variables,palette,design,appearance,env,input,misc,autostart,keybinds,rules,monitors}.lua
    hypr/hypridle.conf, hypr/hyprlock.conf        (hyprlock.conf is generated)
    waybar/{config,style.css}                     (both generated)
    mako/config                                   (generated)
    rofi/{config.rasi,style.rasi,powermenu.rasi}  (style/powermenu generated)
    rofi/{powermenu.sh,services.sh,keybinds.sh,wifi.sh,display-sleep.sh,waybar.sh}
    foot/{foot.ini,colors.ini}                    (colors.ini generated)
    kitty/{kitty.conf,colors.conf}                (colors.conf generated)
    theme/palette.json                ← SOURCE OF TRUTH for colours + layout
    theme/palette.prev.json           ← previous theme (written by themes.py set)
    theme/designs.json                ← the four Axyl designs (palette + layout)
    theme/render.py                   ← palette.json → every app config
    theme/themes.py                   ← switch designs / opencode themes / picker / sync
    theme/opencode-themes/*.json      ← vendored opencode theme assets
    nvim/{init.lua,lazy-bootstrap.lua,lazy-lock.json,colors/opencode.lua}
    KDE/Qt: kdeglobals (generated), dolphinrc, kiorc, baloofileinformationrc,
            filetypesrc, mimeapps.list, qt5ct/, qt6ct/, Kvantum/
    gtk-3.0/, gtk-4.0/                (settings.ini + gtk.css generated)
    starship.toml (generated), cava/config (generated block)
    fastfetch/{config.jsonc,axyl.txt}, zathura/zathurarc, ranger/,
    MangoHud/MangoHud.conf, pipewire/pipewire.conf.d/99-axyl-echo-cancel.conf,
    ascii-timer/config, environment.d/qt-theme.conf
  .local/share/nvim/lazy/                         ← vendored plugin tree (do not prune casually)
  .local/share/color-schemes/opencode.colors      (generated)

docker/
  Dockerfile.arch                     ← build-host packages for the arch variant
  Dockerfile.artix                    ← build-host packages for the artix variant
  Dockerfile.brave                    ← builds the vendored brave-bin package
steamdeck/                            ← Axyl Hyprland desktop payload for stock SteamOS (steam-deck branch)
  install.sh, uninstall.sh            ← package + session + user install / removal
  CONTROLS.md                         ← visual guide: app buttons, Waybar, physical controls
  bin/{axyl-deck-launch,axyl-switch,axyl-deck-steam,axyl-deck-steam-library,
       axyl-hyprland-session,axyl-deck,axyl-osk,axyl-powerd,axyl-deck-input}
  config/{hypr/conf/device.lua,hypr/scripts/auto-rotate,rofi,foot}
  system/{wayland-sessions,applications}/*.desktop, system/axyl-deck.svg
  system/grid/axyl-deck{,p}.png       ← Steam header + Game Mode capsule art
  system/grid/axyl-deck-{hero,logo}.png ← Steam game page hero + logo art
  system/grid/axyl-deck-icon.png      ← shortcut icon used by the game page
  assets/{axyl-deck-app,deck-controls,power-menu,waybar,session-flow}.svg  ← diagrams for CONTROLS.md
  share/squeekboard/us.yaml           ← vendored squeekboard layout (missing on SteamOS)
build.sh                              ← assembles profile, builds image, runs mkarchiso
flash.sh                              ← USB-only ISO writer with checksum verification
setup.sh                              ← host prep (Docker, optional QEMU)
test.sh                               ← QEMU harness (BIOS/UEFI, disk, QMP, headless)
tools/qmp.py                          ← QMP helper copied to ~/axyl-qemu for headless tests
tools/reassemble-iso.sh               ← joins split CI ISO parts and verifies the .sha256
docs/screenshots/                     ← README screenshots captured from the ISO in QEMU
.github/workflows/build-isos.yml      ← CI: builds both variants, releases on v* tags
```

---

## Build System

### Build pipeline (`build.sh`)

1. `mktemp -d /tmp/axyl-<variant>-XXXXX`, `cp -rT archiso/` (plus `artixiso/` for artix).
2. `cp -rT skel/ → airootfs/etc/skel` — this happens **before** `useradd -m`, so the live user's home is fully populated.
3. Build `brave-bin` once into `axyl-build/pkgs/` (gitignored) using `docker/Dockerfile.brave`, then copy it into `airootfs/usr/local/share/axyl/`.
4. `docker rmi` the builder image if present, then `docker build --pull --no-cache` from `docker/Dockerfile.<variant>`. Nothing is cached.
5. Clear `axyl-out/<variant>/` of old ISOs/checksums, then run `mkarchiso -v -w /tmp/axyl-work -o /out /profile` with `--privileged` (loop mounts).
6. Write `<iso>.sha256` and `axyl-<variant>-manifest.txt` (`variant`, `version`, `iso`, `sha256`, `built_utc`, `profile`).

Output paths: `axyl-out/arch/axyl-arch-<Y.m.d>-x86_64.iso`, `axyl-out/artix/axyl-artix-<Y.m.d>-x86_64.iso`.

### steam-deck branch

The `steam-deck` branch targets Valve's SteamOS 3.9 repositories:

- `archiso/pacman.conf` (build host): `jupiter-3.9`, `holo-3.9`, `core-3.9`, `extra-3.9`, `multilib-3.9`, each with `SigLevel = Never` because the Docker builder has no Valve keyring.
- `archiso/airootfs/etc/pacman.conf` (live + installed): the same five repos via `Include = /etc/pacman.d/mirrorlist`.
- `archiso/airootfs/etc/pacman.d/mirrorlist`: only `https://steamdeck-packages.steamos.cloud/archlinux-mirror/$repo/os/$arch`.
- `holo-keyring` is in both `packages.x86_64` and `packages.target`; `customize_airootfs.sh` runs `pacman-key --populate archlinux holo`.
- `axyl-install` copies `/etc/pacman.conf` into the target alongside the mirrorlist.

`master` keeps Arch `core`/`extra`/`multilib`. Do not merge SteamOS repo changes into `master`.

### Axyl Deck desktop (`steamdeck/`)

`steamdeck/` adds an **Axyl Hyprland desktop to a stock SteamOS Deck** without
touching Game Mode or KDE's configuration. It is a separate payload: `build.sh` does not
consume it, and `archiso/packages.x86_64` / `packages.target` are unchanged.

Entry points:

- `steamdeck/install.sh` — installs SteamOS packages with `pacman -S --needed`
  (never `-Syu`, never a downgrade), writes the SDDM session entry to
  `/var/lib/axyl-deck/share/wayland-sessions/`, points SDDM at it through
  `/etc/sddm.conf.d/99-axyl-deck.conf`, teaches `steamos-manager` the directory
  through `/etc/systemd/user/steamos-manager.service.d/50-axyl-deck.conf`,
  installs `/etc/systemd/system/axyl-deck-repair.service` + `/etc/axyl-deck/repair.sh`,
  copies user config, renders the palette, stages a repair tree. Temporarily runs
  `steamos-readonly disable` (restored by an EXIT trap) because SteamOS mounts
  the btrfs root read-only, runs `pacman -Sy` only when the sync database is
  missing, and reinitializes `pacman-key` when the update emptied the keyring.
  Flags: `--yes`, `--repair`, `--user-only`, `--no-packages`, `--wifi`,
  `--no-wifi`, `--user NAME`.
  - The Wi-Fi flag defaults to auto-detect: a plugged-in RTL8811CU/RTL8821CU
    dongle (`0bda:c811` or its `0bda:1a2b` storage mode) turns it on. The build
    needs ~400 MB free on `/`; below that it is skipped with a warning so the
    desktop repair still succeeds. It is also skipped when the running kernel
    already has the patched module.
  - The root phase then runs `bin/axyl-deck-gesture-plugins ensure` (`sudo` when
    the installer is not root). A failed plugin build is a warning, never a
    failed install: the session falls back to the Rofi window list.
- `steamdeck/bin/axyl-deck-launch` — desktop entry target. Verifies the user
  binaries, Hyprland config, session entry, `/etc` SDDM and `steamos-manager`
  config, repair unit and package commands; repairs automatically through the staged installer
  (`pkexec` when needed) and then opens `axyl-switch`. `--check` reports only,
  `--repair` forces the repair.
- `steamdeck/uninstall.sh` — removes the patched Wi-Fi driver (through
  `axyl-wifi remove`, before the helper is deleted), then disables and removes
  the repair unit, the session
  entry, `/etc/sddm.conf.d/99-axyl-deck.conf`, the `steamos-manager` drop-in, the
  app icon and any legacy `/usr/local/bin` symlinks; it stops the gesture
  watcher first. `--purge` also removes the user config, the built gesture
  plugins and their state. Packages and backups are kept.
- `steamdeck/bin/axyl-switch` — GTK3 app **and** CLI (`hyprland`, `kde`, `game`,
  `steam`, `terminal`, `keyboard`, `controls`, `status`, `logs`, `setup`).
  `--dry-run` prints what a switch would run. `hyprland --from-steam` (alias
  `--from-game-mode`) is the Game Mode path: it never shuts Steam down first
  (Steam owns that transition), never uses the sudo/polkit SDDM fallback, and
  inside Hyprland it only closes Steam (Big Picture) instead of switching.
- `steamdeck/bin/axyl-deck-steam` — the Steam library entry point. Steam launches
  it from Gamescope; it strips Steam's runtime environment
  (`LD_PRELOAD`, `LD_LIBRARY_PATH`, `PYTHON*`, `SteamAppId`), pins `PATH` and
  `XDG_RUNTIME_DIR`, runs `axyl-switch hyprland --from-steam` in the foreground
  (so the D-Bus request lands before gamescope is torn down) and always exits 0
  so Steam never shows an error. Arguments are forwarded, which is how the entry
  is tested without leaving the session (`axyl-deck-steam hyprland --from-steam
  --dry-run`). Log: `~/.local/state/axyl-deck/steam.log`.
- `steamdeck/bin/axyl-deck-steam-library` — `add`/`remove`/`status` for the
  "Axyl Deck" Steam library entry, its `NoDisplay` `.desktop` and its capsule,
  hero, logo and icon artwork. While Steam runs it adds through Valve's
  `steam://addnonsteamgame/<url-encoded desktop file>` (with the
  `/tmp/addnonsteamgamefile` sentinel Valve's own helper creates) and never
  touches `shortcuts.vdf`; with Steam closed it rewrites the file. It refuses
  symlinked VDFs, aborts on an unknown VDF value type (never guesses a payload
  length), proves the parse/serialize round trip is byte-exact before writing,
  writes a temp file in the same directory, verifies it, `os.replace`s it and
  keeps five timestamped backups. `upsert` only fixes `AppName`/`Exe`/`StartDir`
  so Steam Input, overlay, launch options, playtime and Steam's own appid
  survive; missing `appid` is set to a deterministic `crc32|0x80000000`.
  `status` exits 0 present, 1 missing, 2 refused, 3 unverified (Steam running and
  the file not flushed).
- `steamdeck/bin/axyl-hyprland-session` — SDDM session wrapper; sets the Qt/
  Wayland env, renders the palette, pins `DBUS_SESSION_BUS_ADDRESS` to the
  systemd user bus and execs `start-hyprland` (falling back to `Hyprland`; a
  private `dbus-run-session` bus is created only when no user bus exists).
- `steamdeck/bin/axyl-deck` — TDP/governor/fan via `steamosctl`, brightness via
  `brightnessctl`, volume via `wpctl`, plus `files`/`screenshot`.
- `steamdeck/bin/axyl-osk` — squeekboard/wvkbd toggle.
- `steamdeck/bin/axyl-powerd` — power-key daemon for the Hyprland session;
  `--check` prints the detected device, `--menu` opens the menu once.
- `steamdeck/bin/axyl-deck-input` — controller bridge; reads the Deck's HID
  reports and injects uinput keyboard/mouse events so the D-pad, sticks and
  trackpads reach native Wayland clients; `--check` reports device state.
- `steamdeck/config/hypr/scripts/auto-rotate` — accelerometer auto-rotation
  (`daemon`, `toggle`, `status`, `test`, `debug`). SteamOS exposes no IIO
  sensor for the IMU, so it reads the controller's vendor HID report (type 9,
  accel at offset 24) and drops every report that does not match it. The
  report's sensor fields are off by default and Steam writes its defaults back
  when it takes the controller over, so the daemon sends hid-steam's own
  IMU-mode feature report on open and re-sends it after 2 s of zeroed samples.
  The panel is portrait-native, so landscape is `transform 3`; the other three
  follow, and the same value goes to `input:touchdevice:transform`. A ±0.01 Hz
  refresh nudge is not enough to make Hyprland re-apply the rule, so each apply
  asserts a persisted 0.1 Hz step (59.2–60.8) — see the pitfall below.
- `steamdeck/bin/axyl-deck-gesture` — touch gesture actions (`overview`,
  `switcher`, `close`, `screenshot`, `osk`, `drag`, `toggle`, `on`/`off`,
  `sensitivity N`, `status`). Gates on
  `~/.local/state/axyl-deck/{gestures,gesture-sensitivity}` and on a fullscreen
  window, and falls back to `rofi -show window` when `hymission` is missing.
- `steamdeck/bin/axyl-deck-gesture-watch` — started on `hyprland.start`; reads
  `.socket2`, writes or removes `~/.local/state/axyl-deck/fullscreen` and
  reloads the config when the focus enters or leaves fullscreen (hyprgrass
  claims a touch as soon as a bind matches, so the binds are removed and
  `gestures:workspace_swipe_touch` is switched off together), and follows the
  two-finger drag marker to drag the window under the fingers, and moves it to
  the neighbouring workspace when the drag reaches a screen edge. Hyprland's
  own mouse drag is not used: it picks its target from the pointer, which on a
  touchscreen stays wherever the last touch left it. The longpress bind writes
  and removes the marker itself (no helper process), so the release lands
  before hyprgrass warps the pointer back, which the watcher would read as a
  finger move.
- `steamdeck/bin/axyl-deck-gesture-plugins` — root-only builder for `hyprgrass`
  and `hymission`. The `hyprland` package already ships full headers in
  `/usr/include`, so those are used when `src/version.h` matches the running
  commit; otherwise `hyprpm update` generates a matching tree (it must run as
  the target user with a private `XDG_RUNTIME_DIR`, and `hyprpm add` cannot be
  used without a live compositor). Before that it walks the pkg-config closure
  of `hyprland lua gtk4 libadwaita-1 gtk4-layer-shell-0` and reinstalls the
  owning package of every module that does not resolve: SteamOS deletes the
  developer files from its base image while leaving the package database
  intact, so `gtk4`/`glib2`/`libdrm` are "installed" without headers and the
  same-version reinstall is what puts them back. `hyprgrass` is checked out at
  the pin for the running commit, or at the `hl-<Hyprland version>` release tag
  when a distribution build has no pin entry. Meson/CMake then build the
  plugins into `~/.local/share/axyl-deck/plugins/` with an ABI stamp; `status`
  and `ensure` skip a rebuild when the stamp matches. `hyprgrass` is required,
  `hymission` is optional (Rofi fallback), and a Lua 5.5 `lua.pc` alias is
  generated when only `lua5.5.pc` exists. The checkout is reset before every
  patch, and both plugins are patched from `steamdeck/gestures/`: hymission for
  overview taps, hyprgrass so it cannot cancel the touch up that Hyprland ends
  its native edge swipe with. A patch that no longer applies is a warning, not
  a build failure, but it is the difference between working and stuck gestures.
- `steamdeck/bin/axyl-wifi` — patched out-of-tree `rtw88` for RTL8811CU/8821CU
  USB dongles. Builds `lwfinger/rtw88` at commit
  `f1dd7c3a5b87478ab23c3dbb1f8f0d6b82f3f71c` (sha256 `88077509…00e3`) against
  the running SteamOS kernel with `steamdeck/wifi/rtw88-rfe7.patch`, installs
  the modules to `/usr/lib/modules/<kernel>/updates/axyl-rtw88`, writes
  `/etc/modprobe.d/axyl-rtw88.conf` and swaps the live stack. `status` is the
  default; `install`, `activate` and `remove` re-exec through `sudo`. The
  in-kernel `rtw88_*` stack must be fully blacklisted because both stacks
  export the same `rtw_*` symbols; the out-of-tree build also drives the Deck's
  internal RTL8822CE. Source and patch are cached in `/var/lib/axyl-deck/wifi`;
  build-only packages are removed after a successful install.
- `steamdeck/wifi/rtw88-rfe7.patch` — adds the RFE type 7 definition to
  `rtw8821c.c` (`[7] = RTW_DEF_RFE_EXT(8821c, 0, 0, 0, 2)` and the 2.4 GHz
  path-B power-index copy). `steamdeck/wifi/rtw88.conf` is the blacklist.
- `steamdeck/gestures/hymission-touch-tap.patch` — adds touch taps to the
  overview. Hymission draws in the compositor, so without the patch Hyprland
  delivers the finger to the window underneath and taps do nothing. The patch
  claims fingers outside the workspace-swipe edge band, focuses the preview
  under the finger and closes the overview; taps on empty space just close it.
  `axyl-deck-gesture-plugins` applies it to the hymission release tag and
  degrades to the unpatched overview when it no longer applies.
- `steamdeck/gestures/hyprgrass-swipe-up.patch` — keeps hyprgrass from
  cancelling the touch up while `g_pUnifiedWorkspaceSwipe->isGestureInProgress()`.
  Hyprland's `CInputManager::onTouchUp` ends its native edge swipe from that
  event, so a cancelled up leaves the swipe in progress: the workspace view
  freezes at the last finger position and every later touch down is ignored
  (`CInputManager::onTouchDown` returns early while a swipe is in progress).
  hyprgrass cancels the up whenever `send_cancel` is on and the touch focus
  surface is gone, which is the normal case for a swipe that starts in the
  screen-edge gap or after the last window closed.

  A rebuilt plugin only takes effect in a new session: Hyprland's
  `plugin unload`/`load` keeps the old image mapped, so the loaded code is the
  old one even though the file on disk changed (`/proc/<Hyprland pid>/maps`
  shows the old inode as `(deleted)`). Loading the same library from a second
  path is not a workaround either: `g_pGestureManager`,
  `g_pUnifiedWorkspaceSwipe` and the touch listeners are `inline`/static, so a
  second copy double-processes every event.

  Until the patched build is loaded, the bug can be cleared (not prevented) at
  runtime:
  `hyprctl eval 'hl.config({ plugin = { hyprgrass = { debug = { send_cancel = false } } } })'`,
  then touch the screen once; multi-finger gestures then also leak their
  touches to the window, so this is a stopgap only.
- `steamdeck/config/rofi/powermenu.sh` — Deck overlay of the shared power menu
  (Sleep, Restart, Power Off, Return to Game Mode, Logout, Cancel).

Installed packages (all from SteamOS repos, filtered by availability):
`hyprland waybar foot rofi mako hyprlock hypridle grim slurp wl-clipboard
cliphist hyprpicker rofi-emoji brightnessctl playerctl
xdg-desktop-portal-hyprland xdg-desktop-portal-gtk squeekboard
ttf-jetbrains-mono ttf-nerd-fonts-symbols polkit-kde-agent`.

**No Axyl-owned file lives in `/usr`.** SteamOS updates replace the `/usr`
image, which is what made the old `/usr/local/bin` symlinks and the
`/usr/share/wayland-sessions` entry disappear. The canonical session entry is
`/var/lib/axyl-deck/share/wayland-sessions/axyl-hyprland.desktop`. SDDM is
pointed there by `/etc/sddm.conf.d/99-axyl-deck.conf`. `steamos-manager` scans
only `XDG_DATA_DIRS` (not the user's data home), and its stock list is entirely
under `/usr`, so `/etc/systemd/user/steamos-manager.service.d/50-axyl-deck.conf`
sets `XDG_DATA_DIRS=/var/lib/axyl-deck/share:/usr/local/share:/usr/share` for
that daemon. `/var` is its own ext4 filesystem and the repair unit lives in
`/etc` — an overlay whose upperdir is `/var/lib/overlays/etc/upper` — so all of
it survives an update.
`axyl-deck-repair.service` runs before `sddm.service`; its script exits
immediately while Hyprland is installed and the Wi-Fi driver and gesture plugin
ABI both still match, otherwise waits up to 120 s for the network and runs the
staged installer (`--repair --yes`); its log is
`~/.local/state/axyl-deck/repair.log`. It also compares the gesture plugin ABI
stamp with `Hyprland --version-json` and repairs when an update changed the
compositor. `axyl-deck-launch` stays the manual fallback. Downloaded packages
are kept in `~/.local/share/axyl-deck/pkgcache` for that repair.

The one Axyl-owned file outside `/etc` and `/var` is the patched Wi-Fi driver in
`/usr/lib/modules/<kernel>/updates/axyl-rtw88` — modules cannot be loaded from
anywhere else. A SteamOS update therefore deletes it, which is why `repair.sh`
moves `/etc/modprobe.d/axyl-rtw88.conf` aside (the blacklist lives in `/etc` and
would otherwise leave the Deck with no Wi-Fi at all) and falls back to the
in-kernel `rtw88_8822ce` until `install.sh --repair` rebuilds the driver.

**Session switching is one-shot.** `axyl-switch` uses
`steamosctl switch-to-desktop-mode <session>` / `switch-to-game-mode` and never
changes `DefaultLoginMode`, so a reboot returns to Game Mode. Every invocation
pins `DBUS_SESSION_BUS_ADDRESS` to `$XDG_RUNTIME_DIR/bus` when that socket
exists: the `com.steampowered.SteamOSManager1` user service that `steamosctl`
calls lives only on the systemd user bus, so a private `dbus-run-session` bus
makes every switch fail (and used to fall through to a `pkexec` password
prompt).
`current_session()` trusts logind (`loginctl show-session -p Desktop`) before the
inherited `XDG_CURRENT_DESKTOP`, which otherwise still says Hyprland after a
switch begins. `ensure_switch()` waits for the target session; if a Hyprland/KDE
session does not change it ends that session (`hyprctl dispatch
'hl.dsp.exit()'`, else `loginctl terminate-session`) so SDDM re-reads the
temporary config. That applies to a Game Mode target too: `steamosctl
switch-to-game-mode` only writes the one-shot config while the Hyprland session
holds the DRM master, so leaving it alive makes the switch do nothing. Only a
running Game Mode session is never terminated (SteamOS restarts SDDM itself when
leaving it). The fallback path temporarily disables the read-only root, writes
`/etc/sddm.conf.d/zzt-holo-temp-login.conf`, restores the read-only root through
an `EXIT` trap and ends the current session so the running SDDM starts the
requested one; it only uses `sudo -n` and never opens a password prompt.

**Steam library entry.** `install.sh` adds "Axyl Deck" to the *running* Steam
client through `steam://addnonsteamgame` (Steam flushes `shortcuts.vdf` within a
second, which is what makes `status` reliable); with Steam closed — the boot
repair case — `axyl-deck-steam-library` rewrites `shortcuts.vdf` itself. Every
repair re-adds the entry when it is gone, and `axyl-deck-launch --check` reports
it as missing so the icon's repair path restores it. Artwork lives in
`~/.local/share/axyl-deck/grid/` and is copied to
`userdata/<id>/config/grid/<appid>.png` (460x215 header), `<appid>p.png`
(600x900 Game Mode capsule), `<appid>_hero.png` (3840x1240 game page hero) and
`<appid>_logo.png` (transparent wordmark); the id is Steam's, remembered in
`~/.local/state/axyl-deck/steam-appid`, so re-adding never orphans the art. The
shortcut's `icon` field points at the absolute `axyl-deck-icon.png` path,
because a bare name only resolves inside Steam's own theme.
entry runs `~/.local/bin/axyl-deck-steam`, which forwards to
`axyl-switch hyprland --from-steam`: no `steam -shutdown` (Steam owns the
transition), no sudo/polkit fallback, and inside Hyprland it only closes Steam.

`steamdeck/config/hypr/conf/device.lua` is loaded last by
`skel/.config/hypr/hyprland.lua` via `pcall(require, "conf.device")`. It sets the
Deck monitor (`eDP-1`, `preferred`, `scale 1`, **`transform 3`** — the panel
reports 800x1280 portrait and the Deck's panel is mounted rotated 180°), rotates
the touchscreen with it (`input.touchdevice.transform = 3`; the digitizer reports
the same native portrait frame), touchpad tuning, the four-finger workspace
gesture, and rebinds
`SUPER + W` (Steam Big Picture), `SUPER + SHIFT + Escape` (return to Game
Mode) and `SUPER + TAB` (overview; the stock group-next bind is removed first).
It adds the Steam Input desktop targets `SUPER + SHIFT + Z` (Axyl Deck app) and
`SUPER + Page_Up` / `SUPER + Page_Down` (previous / next workspace).
Because `hl.bind` appends, it first removes the stock binds with
`pcall(hl.unbind, ...)`. It adds `SUPER + ALT + R` (lock auto-rotation) and
autostarts `axyl-powerd`, `axyl-deck-input`, `axyl-deck-gesture-watch`,
`auto-rotate daemon` and `steam -silent` on `hyprland.start`.

Touch gestures are loaded from the same file. It reads
`~/.local/state/axyl-deck/gestures` (`on`/`off`) and `gesture-sensitivity`
(1–10 → `plugin:hyprgrass:sensitivity` 0.5–5.0), calls
`hl.plugin.load(~/.local/share/axyl-deck/plugins/{hyprgrass,hymission}.so)` when
the files exist, and registers the `hyprgrass.bind` patterns only after the
plugin namespace appears (Hyprland reloads once after the plugin set changes).
The binds use **two** fingers for the long-press window drag so that a
single-finger long press still reaches the application, three fingers for the
switcher/close/tap actions, the bottom edge for the overview and a two-finger
tap for the on-screen keyboard (0.56 edge gestures carry no finger count, so an
edge swipe cannot be split by finger). Every action calls `axyl-deck-gesture`,
which re-checks the state file and the focused fullscreen window. A fullscreen
window must not lose its touches, and hyprgrass claims a touch as soon as a bind
matches, so the binds are only registered while the `fullscreen` marker is
absent and `workspace_swipe_touch` follows the same flag; the watcher writes the
marker and reloads the config on every fullscreen change, then forces a re-apply
of the swipe option after `configreloaded`.

Taps inside the overview are handled by the patched hymission rather than by
hyprgrass: the plugin renders the overview in the compositor, so Hyprland would
deliver the finger to the window underneath. `steamdeck/gestures/hymission-touch-tap.patch`
claims fingers outside the workspace-swipe edge band, focuses the preview under
the finger on release and closes the overview; taps on empty space just close
it. The builder applies the patch after checking out the release tag.

The left/right edge swipe is Hyprland's own (`gestures:workspace_swipe_touch`)
and hyprgrass must not interfere with it. hyprgrass cancels the touch up when
`send_cancel` is on and there is no valid `m_touchData.touchFocusSurface`, and
Hyprland ends the native swipe from that same event; the swipe then stays in
progress, the view freezes mid-swipe and `onTouchDown` ignores every later
touch until the session restarts. `steamdeck/gestures/hyprgrass-swipe-up.patch`
forces `cbinfo.cancelled = false` in `hkOnTouchUp` while
`g_pUnifiedWorkspaceSwipe->isGestureInProgress()`, and leaves the cancel in
place for every other gesture.

Auto-rotation is handled by `auto-rotate`, not by the gesture watcher. The
controller report gives gravity, and the orientation comes from the component
in the panel plane — it stays decodable when the Deck is set down, because the
back shell holds the panel a few degrees off horizontal — with hysteresis:
portrait needs 65°, landscape returns at 55°, and only a face-down or perfectly
level pose holds the last transform. The sensor fields in report 9 are off by
default, so the daemon arms them with the same feature report hid-steam writes
and re-arms after 2 s of zeros; otherwise the daemon goes blind as soon as
Steam initialises the controller. The lock file freezes the orientation for
games and videos; fullscreen windows deliberately do **not** inhibit rotation,
since a fullscreen video made the common "set it down" case look broken. The
daemon re-asserts the transform against `hyprctl reload` on a 1 s tick and
refreshes the Waybar `custom/rotation` module with `SIGRTMIN+12`.

The Deck profile renders in **`hypr` scope** (`AXYL_RENDER_SCOPE=hypr`, persisted
in `~/.config/theme/scope`). `render.py` then skips `kdeglobals`, Qt6ct, GTK,
KDE colour schemes and `gsettings`, so switching back to KDE leaves its desktop
untouched. It also writes a **compact Waybar** for 1280x800: `waybar_config(...,
compact=True)` drops the logo, CPU, RAM and dual-battery pills, keeps numeric
workspaces and `custom/axyl` + `custom/osk`, caps the height at 34, and still
follows the design's bar style, position and margins. The remaining battery pill
calls `waybar-battery auto`, so the Deck shows one unlabelled pill instead of
the desktop's Int/Ext pair. `AXYL_FONT_MONO="JetBrains Mono"` /
`AXYL_FONT_ICON="Symbols Nerd Font"` match the fonts SteamOS actually ships.
The compact profile has its own default module set, but the `SUPER + ALT + B`
Waybar module menu can still enable the optional modules above (power,
sensors, GPU, disk, Bluetooth, language, submap, media, updates, window title);
selection state is keyed by profile so toggling a module on the Deck never
changes the desktop profile. On the Deck, `/sys/class/powercap/intel-rapl:0/`
`energy_uj` is root-only, so the power meter uses the battery rail and shows
GPU hwmon power in its tooltip; no privileged udev rule is installed.

**On-screen keyboard:** squeekboard only raises itself for a `text-input-v3`
client, and Rofi never does, so `axyl-osk` toggles it through its D-Bus API
(`sm.puri.OSK0`, `/sm/puri/OSK0`, `SetVisible`). Inside the session it uses the
pam_systemd user bus; outside it recovers `DBUS_SESSION_BUS_ADDRESS` from
`/proc/<Hyprland>/environ`. The SteamOS `squeekboard` package ships no
layout data, so `share/squeekboard/us.yaml` is installed to
`~/.local/share/squeekboard/keyboards/us.yaml`; without it the keyboard is blank.

**Lock is intentionally disabled.** `hyprlock` is a fullscreen window and
squeekboard is a layer surface, so the OSK cannot appear above it; on a Deck with
no hardware keyboard that is a lockout. `SUPER + L` shows a notification instead.

**Power button:** `axyl-powerd` listens to the Deck power key only while the
Hyprland session runs. A press shorter than 2 s opens `powermenu.sh`; longer
presses are left to the embedded controller, which still forces the Deck off.
The key shares the internal i8042 keyboard, so the daemon must **not**
`EVIOCGRAB` it (that would kill the volume and media keys). In Desktop Mode
`steamos-powerbuttond` is inactive and logind has `HandlePowerKey=ignore`, so
nothing else acts on the press. Wake presses are detected with
`CLOCK_BOOTTIME` vs `CLOCK_MONOTONIC` and ignored. `axyl-powerd --check` prints
the selected device and readability; discovery prefers the internal i8042
keyboard, then `pmic_pwrkey`, then another udev-tagged device. The daemon exits
when the Hyprland event socket disappears.

**Controller input:** Steam Input converts the Deck controller into keyboard and
mouse events through XTest, which only reaches X11 clients — the D-pad, sticks
and trackpads do nothing in native Wayland windows, and Hyprland's portal has no
RemoteDesktop interface for Steam to use instead. `axyl-deck-input` therefore
reads the Deck's HID reports (`Valve Software Steam Deck Controller`, USB
interface `input2`) and injects `uinput` keyboard and mouse events, which every
client receives. D-pad and both sticks are arrow keys, both trackpads move the
pointer and click, A/B are Enter/Escape, X/Y are the OSK and Axyl Deck targets,
L1/R1 change workspace, L2/R2 are right/left click, View/Menu open the window
switcher and app launcher, Steam opens Big Picture, Quick Access opens Deck
Controls, and L4/L5/R4/R5 toggle floating/fullscreen and take a
screenshot/open clipboard history. `uinput` devices are named
`Axyl Deck Keyboard` and `Axyl Deck Pointer`. The daemon never writes to Steam's
config and exits with the session; Steam still runs for Big Picture, and its own
XTest events can duplicate a press inside XWayland windows.

Runtime state is in `~/.local/state/axyl-deck/`: `switch.log`, `session.log`,
`keyboard.log`, `power.log`, `power.lock`, `input.log`, `input.lock`,
`packages-before.txt`, `launcher.log`, `repair.log`, `steam.log`,
`steam-appid`, `tree/`
(staged repair copy used by `axyl-deck-launch` and `axyl-switch setup`, which
run `pkexec install.sh --repair --yes --user deck`), `backup-*/` and
`steam-backup-*-shortcuts.vdf` (timestamped backups; never deleted by
uninstall).

Pitfalls:

| Symptom | Cause | Fix |
|---|---|---|
| Screen upside-down or portrait | panel is mounted rotated; native mode is 800x1280 | `transform = 3` in `device.lua` (2 is upside-down landscape, 1 is wrong here) |
| Taps land away from the finger | digitizer reports the panel's native 800x1280 frame; without a transform Hyprland stretches it over the rotated output | Keep `input.touchdevice.transform = 3` in `device.lua`; the global option also covers OLED Deck controllers, whose names differ |
| KDE colours/fonts change after using Hyprland | `render.py` ran in `all` scope | Keep `AXYL_RENDER_SCOPE=hypr` and `~/.config/theme/scope` = `hypr` |
| Session not listed by SteamOS after install | SDDM has not re-read the session dir | `sudo systemctl restart sddm` or reboot |
| Switching to Game Mode does nothing | SDDM did not act on the one-shot config | `ensure_switch` ends the desktop session; never kill a Game Mode session |
| On-screen keyboard blank | squeekboard has no layout data | Ensure `~/.local/share/squeekboard/keyboards/us.yaml` exists |
| OSK does not appear over Rofi | squeekboard waits for text-input-v3 | Use `axyl-osk toggle` (D-Bus), not auto-show |
| Power button still suspends or does nothing | `axyl-powerd` is not running, or the device was not found | `axyl-powerd --check`; read `power.log`; `install.sh --repair` |
| Restart / Power Off / Sleep close the menu and do nothing | systemd's `loginctl` has no power verbs (only elogind's does), so `loginctl reboot` fails silently | The menu calls `systemctl` (with `loginctl` as the elogind fallback); failures land in `power.log`; re-run `install.sh --repair` |
| Power menu reopens on wake | the wake press was not recognised as a resume | Keep the `CLOCK_BOOTTIME` check in `axyl-powerd`; reinstall/repair |
| Grabbing the power key breaks volume/media | the key shares the internal i8042 keyboard | Never `EVIOCGRAB` it; listen only |
| Deck buttons, sticks or trackpads do nothing in the desktop | Steam Input injects through XTest, which never reaches native Wayland clients | Keep `axyl-deck-input` running (`--check`, `input.log`); it injects uinput events |
| A Deck press acts twice in an XWayland app | Steam Input's own XTest event also lands in X11 windows | Expected; Wayland clients, Hyprland and Rofi see only the bridge |
| `hyprctl` fails over ssh | session env missing / stale instance dirs | `axyl-switch` sets `XDG_RUNTIME_DIR` and picks the newest live `hypr/*/.socket.sock` |
| Axyl Deck never appears in the Game Mode library | install ran with Steam closed, or the entry was deleted in Steam | `axyl-deck-steam-library status` (1 = missing); `install.sh --repair` or the boot repair re-adds it. Steam must read `shortcuts.vdf` once, so the entry shows after the client's next start |
| `axyl-deck-steam-library add` reports `unverified` | Steam is running and has not written `shortcuts.vdf` yet | Not an error: the entry is in Steam's memory. Run `status` after the next boot or with Steam closed |
| `remove` refuses with "Steam is running" | Steam rewrites `shortcuts.vdf` from memory and would drop the change | Library → Axyl Deck → Manage → Remove non-Steam game, or close Steam and re-run `remove` |
| Selecting Axyl Deck in Game Mode does nothing | `steam.log` will say why: `hypr_problems()` ("Hyprland is not ready") or `steamosctl` refusing | Re-run `install.sh --repair`, then `axyl-switch hyprland` from a terminal; the wrapper always exits 0 so Steam never shows the error itself |
| Other shortcuts or playtime lost after a repair | `shortcuts.vdf` was written by hand instead of through `axyl-deck-steam-library` | The helper only fixes `AppName`/`Exe`/`StartDir`, keeps Steam's `appid` and every user field, verifies the round trip and backs the file up to `steam-backup-*` |
| `install.sh` fails with `cannot create directory .../share/axyl-deck/grid` | an older root phase created `~/.local/share/axyl-deck` as root for the package cache | Fixed by `install_system()` (it re-owns the directory); for existing installs `sudo chown -R "$USER" ~/.local/share/axyl-deck` |
| A Deck press in Game Mode launches the desktop twice | Steam Input's own XTest event and the bridge both fire | Not applicable in Game Mode (the bridge only runs inside Hyprland); the entry exits immediately |
| SteamOS update removes the packages | updates rewrite `/usr` | `axyl-deck-repair.service` rebuilds them before SDDM at the next boot (`repair.log`); the Axyl Deck icon (`axyl-deck-launch`) or **Repair** in the app is the fallback. The session entry and `/etc` config survive the update |
| Session entry missing after an update | it was installed to `/usr/share/wayland-sessions` (old versions) | Re-run `install.sh --repair`; the entry now lives in `/var/lib/axyl-deck/share/wayland-sessions` |
| `steamosctl` does not list the session | `steamos-manager` scans only `XDG_DATA_DIRS`, not `~/.local/share` | Keep `/etc/systemd/user/steamos-manager.service.d/50-axyl-deck.conf`; re-run `install.sh --repair`, then log in again |
| Repair unit does not run at boot | `/etc` was reset, or the unit is not enabled | `systemctl is-enabled axyl-deck-repair.service`; re-run `install.sh --repair` |
| `pacman`: `unable to lock database: Read-only file system` | SteamOS keeps the btrfs root read-only (`steamos-readonly status` = `enabled`) | Installer disables it before writing and re-enables it on exit; manually `sudo steamos-readonly disable` if a repair is interrupted |
| `pacman`: `Public keyring not found` / `keyring is not writable` | A SteamOS update reset the keyring and left it empty | Installer runs `pacman-key --init` and `--populate archlinux holo` before installing |
| `pacman -S` fails on space | `/` is small | Installer uses `~/.local/share/axyl-deck/pkgcache` (kept for later repairs); abort below 350 MB, warn below 600 MB |
| USB Wi-Fi dongle never creates an interface | SteamOS `rtw88` has no RFE type 7, so probe fails with `rfe 7 isn't supported` | Plug it in and re-run `install.sh` (`--wifi`), or `axyl-wifi install`; check with `axyl-wifi status` |
| `axyl-wifi install` stops at the build packages | the headers/gcc transaction needs ~400 MB free on `/` | Free space, `sudo pacman -Sy`, retry; the source and patch are already cached |
| Internal Wi-Fi disappears after a SteamOS update | the update deleted the out-of-tree modules from `/usr` but the `/etc` blacklist stayed | `repair.sh` moves the blacklist to `.disabled` and loads `rtw88_8822ce`; run `install.sh --repair` with the dongle plugged in to rebuild |
| Both Wi-Fi cards vanish after uninstalling | the modules were deleted while the blacklist stayed | `axyl-wifi remove` handles both; if it was removed by hand, delete `/etc/modprobe.d/axyl-rtw88.conf` |
| Wi-Fi driver fails after a kernel update | the modules are built for one kernel version (`vermagic`) | `axyl-wifi install` rebuilds for the running kernel; no DKMS on purpose |

`AXYL_VERSION` overrides the version (CI passes the tag without its leading `v`). `build.sh` rewrites `iso_version` in the temporary profile because mkarchiso takes the filename version from `profiledef.sh`, not from the script's `VERSION`.

### CI (GitHub Actions)

`.github/workflows/build-isos.yml` builds both variants in parallel on `ubuntu-latest` (privileged Docker, loop devices). Triggers: pushes/PRs touching build inputs, `v*` tags, manual dispatch (`both`/`arch`/`artix`), and a weekly schedule.

- Frees runner disk space and creates `/dev/loop8..15` when `losetup -f` finds none.
- Caches `axyl-build/pkgs` under `brave-bin-<YYYY-MM>-<Dockerfile.brave hash>`.
- Validates each ISO: manifest, `sha256sum -c`, El Torito record, `/arch/boot/x86_64/initramfs-linux.img`, `/EFI/BOOT/BOOTX64.EFI`.
- Splits the ISO into 1900 MiB parts (`split -d -a 3`) and uploads `axyl-iso-<variant>`; `v*` tags publish a GitHub Release via `gh`.
- Hosted runners have no `/dev/kvm`, so CI does not boot the desktop.

### profiledef.sh — current values

**Arch** (`archiso/profiledef.sh`):

```bash
iso_name="axyl-arch"
iso_label="AXYL_ARCH_$(date +%y.%m)"
iso_application="Axyl Linux Live/Install CD (Arch-based / systemd)"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux' 'uefi.systemd-boot')
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '15' '-b' '512K')
```

**Artix** (`artixiso/profiledef.sh`): identical except

```bash
iso_name="axyl-artix"
iso_label="AXYL_ARTIX_$(date +%y.%m)"
iso_application="Axyl Linux Live/Install CD (Artix-based / runit)"
bootmodes=('bios.syslinux' 'uefi-x64.grub.esp')
```

Note the label uses a two-digit year (`%y.%m`), and `install_dir` stays `"arch"` on **both** variants — the ISO payload path is `/arch/...` even for `axyl-artix`.

### file_permissions

`file_permissions` is applied by mkarchiso before the chroot runs; paths are live-rootfs paths. **It must be a plain assignment, not `declare -A`:** mkarchiso sources `profiledef.sh` inside a function, where `declare` would create a local array and leave mkarchiso's global `file_permissions` empty — every overlay file would stay `0644`.

Arch list (`archiso/profiledef.sh`):

```bash
file_permissions=(
    ["/root/customize_airootfs.sh"]="0:0:755"
    ["/usr/local/bin/start-hyprland-session"]="0:0:755"
    ["/usr/local/bin/brave-wayland"]="0:0:755"
    ["/usr/local/bin/axyl-install"]="0:0:755"
    ["/usr/local/bin/axyl-setup"]="0:0:755"
    ["/usr/local/bin/axyl-game"]="0:0:755"
    ["/etc/skel/.local/bin/bt-default-sink.sh"]="0:0:755"
    ["/etc/skel/.local/bin/waybar-battery"]="0:0:755"
    ["/etc/skel/.local/bin/waybar-power"]="0:0:755"
    ["/etc/skel/.local/bin/waybar-sensors"]="0:0:755"
    ["/etc/skel/.local/bin/waybar-gpu"]="0:0:755"
    ["/etc/skel/.local/bin/waybar-updates"]="0:0:755"
    ["/etc/skel/.local/bin/battery-guard"]="0:0:755"
    ["/etc/skel/.local/bin/start-audio.sh"]="0:0:755"
    ["/etc/skel/.local/bin/timer"]="0:0:755"
    ["/etc/skel/.local/bin/screenshot"]="0:0:755"
    ["/etc/skel/.local/bin/hypr-effects"]="0:0:755"
    ["/etc/skel/.config/rofi/powermenu.sh"]="0:0:755"
    ["/etc/skel/.config/rofi/services.sh"]="0:0:755"
    ["/etc/skel/.config/rofi/keybinds.sh"]="0:0:755"
    ["/etc/skel/.config/rofi/wifi.sh"]="0:0:755"
    ["/etc/skel/.config/rofi/waybar.sh"]="0:0:755"
    ["/etc/skel/.config/theme/render.py"]="0:0:755"
    ["/etc/skel/.config/theme/themes.py"]="0:0:755"
)
```

Artix adds the overlay-only entries: `/usr/bin/{pacstrap,arch-chroot,genfstab}`, `/usr/lib/initcpio/{hooks,install}/archiso*`, and `/etc/runit/sv/{axyl-tune,tlp}/{run,finish}`.

`customize_airootfs.sh` repeats the `chmod 0755` for the same paths (skel **and** `/home/axyl`) as a safety net, because `useradd -m` does not reliably preserve execute bits.

### mkinitcpio.conf

**Arch:** `MODULES=(loop squashfs overlay)`, `HOOKS=(base udev modconf archiso archiso_loop_mnt kms block filesystems keyboard)`, `COMPRESSION="xz"`.

**Artix:** identical except `MODULES=(loop squashfs overlay isofs)`.

**Why `isofs` is required for Artix:** the Arch `mkinitcpio-archiso` install hook adds `isofs` internally. On Artix the hook set is shipped in this overlay and the live system uses Artix's `mkinitcpio` from `[world]`; without `isofs` in the initramfs the `archiso` hook finds the CD-ROM by label but cannot mount ISO 9660 — kernel panic `VFS: Unable to mount root fs on unknown-block(0,0)`.

**Hook rules (non-negotiable):**

- `archiso` and `archiso_loop_mnt` come from **`mkinitcpio-archiso`**, not from `archiso`.
- `archiso_shutdown` was removed from `mkinitcpio-archiso`. Never add it.
- `archiso_kms` is deprecated. Use the standard `kms` hook.
- `archiso` and `archiso_loop_mnt` must appear before `block`.
- The file is a direct `/etc/mkinitcpio.conf` (not a drop-in) and takes precedence over anything in `mkinitcpio.conf.d/`.

### Bootloaders

**Live BIOS — syslinux** (`archiso/syslinux/syslinux.cfg`, used by both variants; `TIMEOUT 30` = 3 s):

```
APPEND archisobasedir=%INSTALL_DIR% archisolabel=%ARCHISO_LABEL% cow_spacesize=1G zswap.enabled=0
```

Entries: normal, `nomodeset`, reboot, poweroff.

**Live Arch UEFI — systemd-boot** (`archiso/efiboot/loader/`): same cmdline, timeout 3, `editor no`. Initrds reference `/%INSTALL_DIR%/boot/intel-ucode.img`, `.../amd-ucode.img`, and `/%INSTALL_DIR%/boot/x86_64/initramfs-linux.img`. systemd-boot needs **no grub package on the build host**.

**Live Artix UEFI — GRUB** (`artixiso/grub/grub.cfg`): `uefi-x64.grub.esp` calls `grub-mkstandalone` on the build host, so `grub` MUST be in `docker/Dockerfile.artix`. Timeout 5.

**Installed systems always use GRUB** (UEFI `--target=x86_64-efi --efi-directory=/boot --bootloader-id=Axyl`, BIOS `--target=i386-pc`) with a 2 s menu and `quiet zswap.enabled=0`. Do not "fix" the live Arch UEFI bootmode to match the installed system.

### customize_airootfs.sh — execution order

Runs in a chroot of the live rootfs after packages are installed. **Order matters.**

Arch (`archiso/airootfs/root/customize_airootfs.sh`):

1. `pacman-key --init && pacman-key --populate archlinux` — MUST be first
2. Locale (`en_US.UTF-8`), timezone `Asia/Manila`, hostname `axyl`, `/etc/hosts`
3. Branding: `install -Dm644 /etc/os-release /usr/lib/os-release`
4. `systemctl enable`: NetworkManager, greetd, getty@tty2, bluetooth, systemd-timesyncd, tlp, fstrim.timer, earlyoom, fwupd-refresh.timer; `disable NetworkManager-wait-online`; `set-default graphical.target`
5. Create the `greeter` group/user and `/var/lib/greetd` if the package did not
6. `groupadd -f` for wheel/audio/video/render/input/storage/optical/network, then `useradd -m -G ... -s /bin/zsh axyl` (copies `/etc/skel`, including the vendored nvim tree)
7. Passwords (`axyl`/`axyl`, `root`/`toor`), passwordless sudo for `axyl`, `xdg-user-dirs-update`, `~/Pictures/Screenshots`
8. Install the vendored `brave-bin` package, retrying with `CheckSpace` disabled on failure
9. `chmod 0755` safety net (skel + `/home/axyl`)
10. Run `~/.config/theme/render.py` as `axyl` so generated files belong to the user
11. `fc-cache -fv` for root and `axyl`
12. `pacman -Scc --noconfirm`

Artix inserts the initramfs rebuild after branding (step 3) and replaces step 4 with runit symlinks:

```bash
for svc in dbus NetworkManager greetd bluetoothd agetty-tty2 chrony tlp zramen axyl-tune earlyoom; do
    [ -d "/etc/runit/sv/$svc" ] && ln -sf "/etc/runit/sv/$svc" /etc/runit/runsvdir/default/
done
```

`elogind-runit` already enables `logind` (an alias for the same service) — never add `elogind` as well, or two supervisors run one daemon. Only `agetty-tty2` stays enabled: greetd owns VT7 and tty2 is the documented fallback console.

### greetd and the session chain

Live config (`archiso/airootfs/etc/greetd/config.toml`, copied verbatim into `artixiso/`), VT7:

```toml
[default_session]
command = "agreety --cmd /usr/local/bin/start-hyprland-session"
user = "greeter"

[initial_session]
command = "/usr/local/bin/start-hyprland-session"
user = "axyl"
```

`[initial_session]` **is** the autologin mechanism. `[default_session]` is only the fallback greeter shown after the session ends. The installer and `axyl-setup` rewrite this file **without** `[initial_session]` for installed systems.

```
greetd (PAM session for axyl, VT7)
  └─ /usr/local/bin/start-hyprland-session
       ├─ XDG_RUNTIME_DIR: reuse /run/user/<uid>, else private mktemp dir
       ├─ XDG_SESSION_TYPE=wayland, XDG_SESSION_DESKTOP/XDG_CURRENT_DESKTOP=Hyprland
       ├─ QT_QPA_PLATFORM="wayland;xcb", QT_QPA_PLATFORMTHEME=qt6ct,
       │  QT_STYLE_OVERRIDE=kvantum, MOZ_ENABLE_WAYLAND=1,
       │  ELECTRON_OZONE_PLATFORM_HINT=auto
       ├─ VM detection (qemu/kvm/virtualbox/vmware): WLR_NO_HARDWARE_CURSORS=1 and,
       │  only when /dev/dri/renderD128 is absent, WLR_RENDERER=pixman
       ├─ runs ~/.config/theme/render.py (regenerates every themed file)
       └─ exec dbus-run-session start-hyprland
            └─ hyprland.lua requires conf/{monitors,env,autostart,appearance,input,misc,keybinds,rules}
                 └─ autostart on "hyprland.start":
                      start-audio.sh, waybar, mako, hypridle,
                      wl-paste --watch cliphist store,
                      /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1
```

`start-hyprland-session` is **not** an X session: there is no `startx`, no `.xinitrc`, no `xset`/`xsetroot`.

---

## Desktop Architecture

### Hyprland configuration (Lua)

Hyprland **≥ 0.55** is required: if `~/.config/hypr/hyprland.lua` exists it is loaded instead of `hyprland.conf`. Editing a `.conf` file has no effect.

- `hyprland.lua` is only a list of `require()` calls. Each module runs in its own scope, so a syntax error in one does not stop the others.
- Shared values (terminal, file manager, launcher, modifier) live in `conf/variables.lua`, which returns a table.
- Colours come from `conf/palette.lua`, which is **generated** — never edit it.
- Keybinds in `conf/keybinds.lua` all carry a `description`, because `rofi/keybinds.sh` builds the cheat sheet from `hyprctl binds` (JSON when it parses, plain text otherwise).
- `conf/variables.lua` honours `AXYL_BROWSER` (default `brave-wayland`) and `conf/appearance.lua` honours `AXYL_PERF=1` (shadow, blur and animations off). The Pi branch sets both in `start-hyprland-session`; on x86 they are unset.
- `hyprctl keyword` does not work with a Lua config on 0.5x; use `hyprctl eval "hl.config({...})"`. `hypr-effects` tries `eval` first and falls back to keywords for older releases.
- `hyprctl dispatch <name> <args>` is parsed as Lua too, so plain dispatchers fail (`hl.dispatch(dpms on)` is a syntax error). Pass a Lua expression instead: `hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })'`, `hyprctl dispatch 'hl.dsp.exit()'`. Shell scripts and `hypridle.conf` must use this form.

### Theme engine

`~/.config/theme/palette.json` is the single source of truth for every colour **and** for layout. It carries a `layout` block (`bar_style`, `bar_position`, `bar_height`, `bar_margin`, `bar_radius`, `rounding`, `gaps_in/out`, `border_size`, shadow/blur settings, `rofi_radius`, `rofi_width`). `render.py` fills templates with those tokens and writes:

```
hypr/conf/palette.lua         hypr/conf/design.lua
hypr/hyprlock.conf            kitty/colors.conf
foot/colors.ini               mako/config
fastfetch/config.jsonc        waybar/config
waybar/style.css              rofi/style.rasi
rofi/powermenu.rasi           starship.toml
nvim/colors/opencode.lua      cava/config (managed [color] block)
kdeglobals                    .local/share/color-schemes/opencode.colors
qt6ct/colors/opencode.conf    gtk-3.0/{settings.ini,gtk.css}
gtk-4.0/{settings.ini,gtk.css}
```

Every generated file carries a `GENERATED by ~/.config/theme/render.py -- do not edit by hand` header. To change the look, edit `palette.json` (or the templates inside `render.py`) and run:

```bash
~/.config/theme/render.py            # regenerate
~/.config/theme/render.py --reload   # regenerate + hyprctl reload, kitty USR1, waybar SIGUSR2
~/.config/theme/render.py --waybar-list
~/.config/theme/render.py --waybar-toggle custom/power
~/.config/theme/render.py --waybar-reset
```

`--waybar-list` prints `id<TAB>label<TAB>on|off<TAB>available` for the current
render scope (`all` desktop, `hypr` Deck). `--waybar-toggle` flips one module,
rewrites `~/.config/waybar/modules.json` for the current profile, regenerates
`waybar/config` and `style.css`, and sends `SIGUSR2` to Waybar; `--waybar-reset`
drops that profile's override. Module state is deliberately a separate file
from `palette.json` because `themes.py set/preview` rewrite the palette on theme
switches and must not reset the chosen Waybar modules.

`themes.py` switches between the four Axyl designs defined in `designs.json` and the vendored opencode themes:

```bash
~/.config/theme/themes.py list       # designs + themes, current marked
~/.config/theme/themes.py current
~/.config/theme/themes.py set <name> # design or opencode theme
~/.config/theme/themes.py pick       # rofi picker (SUPER + SHIFT + T)
~/.config/theme/themes.py preview <name>  # apply without persisting (picker hover)
~/.config/theme/themes.py sync       # re-vendor theme JSONs from GitHub for the installed opencode
```

The picker passes `-on-selection-changed` to rofi, so highlighting a row runs
`preview <name>`: the palette is applied and re-rendered immediately, and the
original bytes are written back when rofi exits without a choice. `preview`
never touches `palette.prev.json` or `opencode/cli.json`. An opencode theme
keeps the layout the picker started from (saved in
`~/.config/theme/.preview-base.json`), so hovering a bottom-dock design first
cannot drag the bar down for the themes after it.

| Design | Bar | Rounding | Blur | TUI theme |
|---|---|---|---|---|
| `ember` | floating islands, top | 12 | on | `opencode` |
| `glacier` | flat full-width, top | 4 | off | `nord` |
| `amber` | chunky slab, top | 8 | off | `gruvbox` |
| `violet` | glass dock, bottom | 14 | on | `synthwave84` |

A design sets palette **and** layout together. An opencode theme changes colours only and keeps the current layout. `set` keeps the previous palette in `palette.prev.json`, warns below 4.5:1 contrast, restores the old palette if rendering fails, and writes `theme = { name, mode = "dark" }` to `~/.config/opencode/cli.json` before calling `opencode reload`. `lucent-orng` is excluded because all its backgrounds are transparent.

The README gallery in `docs/screenshots/` is captured from the built ISO, not rendered from `designs.json`: the live system is booted headless in QEMU at 1600×900 and driven over QMP (`tools/qmp.py`). Re-shoot the affected images whenever a design, layout value, or menu changes — a stale screenshot is worse than none.

### Desktop components

| Role | Component | Notes |
|---|---|---|
| Compositor | Hyprland (Lua config) | Wayland + XWayland fallback |
| Bar | Waybar | generated `config` (JSONC) + `style.css` from the layout block |
| Notifications | Mako | generated config |
| Launcher / menus | Rofi | `drun`, window switcher (`SUPER+A`), power, services, keybinds, emoji |
| Terminal | Foot | Kitty is installed as a fallback and themed too |
| Browser | Brave (`brave-bin`) | `brave-wayland` adds Ozone/Wayland flags |
| File manager | Dolphin (KDE/KIO) | Kvantum + qt6ct + `kdeglobals` |
| Editor | Neovim | vendored `lazy.nvim` tree + parsers; no network at startup |
| Shell | zsh + Starship | autosuggestions, syntax highlighting, completion |
| Audio | PipeWire / WirePlumber | `wpctl`, `pactl`, pavucontrol |
| Lock / idle | hyprlock + hypridle | autolock disabled; DPMS off after 330 s (`SUPER + SHIFT + I` changes it) |
| Clipboard | cliphist + wl-clipboard | `wl-paste --watch cliphist store` in autostart |
| Screenshots | grim + slurp + jq | `~/.local/bin/screenshot` |
| Wallpaper | none | solid `misc.background_color`; Hyprland logo/mascot disabled |

Helpers that are **not** auto-started (run them manually or from a bind): `bt-default-sink.sh`, `battery-guard`. `waybar-battery` is invoked by Waybar every 10 s; `waybar-power`, `waybar-sensors`, `waybar-gpu` and `waybar-updates` are only invoked when their optional module is enabled (polling ≥ 5 s, or 30 min for updates).

### Waybar modules

`render.py` owns the module catalogue (`WAYBAR_DEFAULTS`, `WAYBAR_ORDER`,
`WAYBAR_INFO`, `WAYBAR_OPTIONAL_CONFIG`). The default arrays in `WAYBAR_DEFAULTS`
match the original desktop and Deck bars; every curated extra is opt-in and off
by default. Optional modules: `custom/power`, `custom/sensors`, `custom/gpu`,
`disk`, `bluetooth`, `hyprland/language`, `hyprland/submap`,
`hyprland/window`, `mpris`, `custom/updates`. Only enabled optional modules are
emitted in the generated JSON, and the CSS has selectors for all of them.
`custom/logo` keeps left-click launcher behaviour and gains a right-click
`waybar.sh` bind.

`skel/.config/rofi/waybar.sh` (bound to `SUPER + ALT + B`) loops a checkmark
menu over `render.py --waybar-list`, calls `--waybar-toggle ID`/`--waybar-reset`,
and supports `--list` for tests. Availability checks live in each helper's
`--available` mode; listed-but-unavailable modules are marked in the menu.
`waybar-power` reads RAPL package domains when `energy_uj` is readable
(caching the previous sample in `$XDG_RUNTIME_DIR`, wrapping modulo
`max_energy_range_uj`), otherwise battery `power_now` or
`current_now * voltage_now`, then GPU hwmon `power1_average`; `waybar-sensors`
uses hwmon and thermal zones; `waybar-gpu` uses DRM `gpu_busy_percent` plus
hwmon, falling back to `nvidia-smi`; `waybar-updates` counts `pacman -Qu`.
All four accept overridable sysfs roots/env timers for tests and hide the pill
(empty text) when no source is readable. Extra packages are not required —
`playerctl`, `bluez`, `waybar` and `python` are already in the image and target
package lists.

### Rofi scripts

- `rofi/powermenu.sh` — Lock (`hyprlock`), Logout (`hyprctl dispatch 'hl.dsp.exit()'`), Reboot/Shutdown/Suspend via `systemctl`, falling back to `loginctl` when `systemctl` is absent. The Deck menu (`steamdeck/config/rofi/powermenu.sh`) uses the same helper and appends failures to `power.log`.
- `rofi/services.sh` — toggles Bluetooth, Early OOM, Wi-Fi adapters, and installed services (Docker/SSH/Apache/Proton VPN); plus NetworkManager wait-online (systemd) and the Hyprland effects switch. Detects systemd vs runit at runtime (`/run/systemd/system`), uses `systemctl` or `sv` + `runsvdir` symlinks; root actions via passwordless sudo, else `pkexec`. `--list` prints the menu without opening rofi.
- `rofi/keybinds.sh` — reads `hyprctl binds` (JSON, falling back to the plain listing when `hyprctl binds -j` emits malformed JSON for Lua binds) and renders the cheat sheet. `--list` prints text.
- `rofi/wifi.sh` — scans and joins Wi-Fi networks through `nmcli`, with a rofi password prompt and a disconnect/rescan entry. `--list` prints the visible networks.
- `rofi/display-sleep.sh` — sets the hypridle display-off timeout (1/5/10/15/30/60 minutes or never) by rewriting only the DPMS `disable` listener in `~/.config/hypr/hypridle.conf`, then restarts hypridle. `--list`, `--status` and `--set <value>` work without rofi.
- `rofi/waybar.sh` — toggles Waybar modules (including the optional power, sensors, GPU, disk, Bluetooth, language, submap, window, media and updates modules) and resets the current profile to defaults; writes through `render.py --waybar-toggle`/`--waybar-reset`. `--list` prints the menu without opening rofi. Also bound to right-clicking `custom/logo` on desktop profiles.

### Effects switch

`hypr-effects [status|full|performance|toggle]` switches `decoration:blur`, `decoration:shadow`, `animations` at runtime only; `hyprctl reload` or a re-login restores `conf/appearance.lua`.

---

## Colour Scheme

The shipped default is the `ember` design: opencode's dark palette with a softer border, a floating island bar, 12px rounding and 8/12px gaps. The other three designs (`glacier`, `amber`, `violet`) live in `theme/designs.json`. `palette.json` roles:

| Role | Hex | Used in |
|---|---|---|
| `bg` | `#0a0a0a` | Desktop background, bar, terminal |
| `bg_panel` | `#141414` | Panels, notifications, lock screen |
| `bg_elem` | `#1e1e1e` | Inputs, selected rows |
| `overlay` | `#4e4e4e` | Overlays, disabled text |
| `border` | `#2a2a2a` | Borders, separators |
| `scrollbar` | `#5a5a5a` | Scrollbars |
| `fg` | `#eeeeee` | Primary text |
| `fg_muted` | `#808080` | Secondary text, inactive |
| `accent` | `#fab283` | Focused border, prompt, active workspace |
| `secondary` | `#5c9cf5` | Links, info highlights |
| `accent_alt` | `#9d7cd8` | Preselection, hover |
| `red` / `green` / `yellow` / `orange` / `cyan` | `#e06c75` `#7fd88f` `#f8c17b` `#f5a742` `#56b6c2` | Urgent, success, warnings, highlights |

`bright.*` provides the lighter ramp used by terminals and Neovim.

The live desktop uses `SUPER + SHIFT + T` (theme picker) to switch themes; the choice persists in `palette.json` and `~/.config/opencode/cli.json`.

---

## Keybindings

All binds use **Super**. Source: `skel/.config/hypr/conf/keybinds.lua`.

| Binding | Action |
|---|---|
| `SUPER + Return` | Foot terminal |
| `SUPER + D` | Rofi app launcher |
| `SUPER + A` | Rofi window switcher |
| `SUPER + W` | Brave |
| `SUPER + E` | Dolphin |
| `SUPER + Q` | Close window |
| `SUPER + L` | Lock (hyprlock) |
| `SUPER + SHIFT + Q` | Power menu |
| `SUPER + SHIFT + M` | Services menu |
| `SUPER + SHIFT + N` | Wi-Fi menu |
| `SUPER + SHIFT + I` | Display sleep timer (1/5/10/15/30/60 min or never) |
| `SUPER + ALT + B` | Waybar module menu (toggle modules, reset defaults) |
| `SUPER + SHIFT + E` | Exit Hyprland (`hyprshutdown` if present, else `hl.dsp.exit()`) |
| `SUPER + SHIFT + R` | Reload Hyprland config |
| `SUPER + SHIFT + B` | Reload Waybar |
| `SUPER + SHIFT + D` | Displays off (DPMS, 500 ms delay) |
| `SUPER + SHIFT + T` | Theme picker |
| `SUPER + /` | Keybind cheat sheet |
| `SUPER + X` | Clipboard history |
| `SUPER + SHIFT + X` | Emoji picker |
| `SUPER + C` | Colour picker (hyprpicker) |
| `Print` | Screenshot region |
| `SHIFT + Print` | Screenshot window |
| `SUPER + Print` | Screenshot output |
| `SUPER + SHIFT + C` | Screenshot region (alt) |
| `SUPER + SHIFT + A` | Screenshot region to clipboard |
| `SUPER + {left,right,up,down}` | Focus direction |
| `SUPER + SHIFT + {left,right,up,down}` | Swap window in direction |
| `SUPER + CTRL + {left,right,up,down}` | Resize window (repeating, 20 px) |
| `SUPER + ALT + {left,right}` | Focus monitor |
| `SUPER + SHIFT + ALT + {left,right}` | Move window to monitor |
| `SUPER + {1..9,0}` | Focus workspace 1–10 |
| `SUPER + SHIFT + {1..9,0}` | Move window to workspace |
| `SUPER + SHIFT + ALT + {1..9,0}` | Move window silently |
| `SUPER + V` | Toggle floating |
| `SUPER + P` | Toggle pseudotile |
| `SUPER + J` | Toggle split |
| `SUPER + F` | Toggle fullscreen |
| `SUPER + SHIFT + F` | Toggle maximize |
| `SUPER + SHIFT + P` | Pin window |
| `SUPER + CTRL + C` | Center window |
| `SUPER + grave` | Raise window to top |
| `SUPER + G` | Toggle window group |
| `SUPER + SHIFT + G` | Lock window group |
| `SUPER + TAB` / `SUPER + SHIFT + TAB` | Next/previous in group |
| `SUPER + CTRL + TAB` | Move window in group |
| `SUPER + S` / `SUPER + SHIFT + S` | Toggle scratchpad / move window there |
| `SUPER + R` | Enter resize submap (arrows resize, Esc/Enter exit) |
| `SUPER + mouse_down/up` | Next/previous workspace |
| `SUPER + mouse drag` / `SUPER + right drag` | Move / resize window |
| `ALT + Tab` | Cycle windows (X11-style MRU) |
| `XF86Audio*` | `wpctl` volume/mute, `playerctl` media |
| `XF86MonBrightness*` | `brightnessctl` 10 % steps |

Volume, brightness and media binds use `locked = true` so they keep working on the lock screen.

---

## Packages

`archiso/packages.x86_64` — installed in the Arch live system:

| Group | Key packages |
|---|---|
| Base | base, linux, linux-firmware, intel-ucode, amd-ucode |
| Initramfs | mkinitcpio, **mkinitcpio-archiso**, archlinux-keyring |
| Install/boot | grub, efibootmgr, mtools, os-prober, syslinux, arch-install-scripts, parted, gptfdisk, dosfstools, e2fsprogs, exfatprogs, ntfs-3g |
| GPU | mesa, vulkan-icd-loader, vulkan-radeon, vulkan-intel |
| Audio hw | sof-firmware, alsa-firmware, alsa-ucm-conf, alsa-utils |
| Desktop | hyprland, greetd, xorg-xwayland, waybar, mako, hyprlock, hypridle, hyprpicker, rofi, rofi-emoji, kitty, foot |
| Audio | pipewire, pipewire-alsa, pipewire-pulse, **pipewire-audio**, wireplumber, gst-plugin-pipewire, pavucontrol, playerctl |
| Network | networkmanager, iw, wireless-regdb, bluez, bluez-utils, openssh |
| Power | zram-generator, tlp |
| Gaming/maint | gamescope, gamemode, mangohud, earlyoom, fwupd, flatpak |
| KDE | dolphin, kio-extras, ark, ffmpegthumbs, kimageformats, breeze-icons, kde-cli-tools, qt6-multimedia |
| Qt/portal | qt5-wayland, qt6-wayland, qt5ct, qt6ct, kvantum, kvantum-theme-materia, xdg-desktop-portal{,-hyprland,-gtk}, xdg-user-dirs, xdg-utils, polkit, polkit-gnome, gnome-keyring, libsecret |
| Shell/apps | zsh, zsh-autosuggestions, zsh-syntax-highlighting, zsh-completions, starship, neovim, vim, nano, cava, ranger, fastfetch, btop, htop, imv, mpv, zathura, zathura-pdf-mupdf |
| Dev | git, curl, wget, python, ripgrep, fd, fzf, jq, tree-sitter |
| Brave deps | gtk3, libxss, nss, alsa-lib, ttf-dejavu |
| Fonts | ttf-jetbrains-mono, ttf-jetbrains-mono-nerd, ttf-nerd-fonts-symbols, otf-font-awesome, noto-fonts, noto-fonts-emoji, terminus-font |
| Theme | papirus-icon-theme, adwaita-icon-theme, gnome-themes-extra |
| Wayland tools | cliphist, wl-clipboard, grim, slurp |
| Utils | udisks2, procps-ng, psmisc, util-linux, rsync, pv, less, man-db, man-pages, bash-completion, zip, unzip, 7zip |

**`archiso/airootfs/usr/local/share/axyl/packages.target`** is the list `axyl-install` actually pacstraps. It is *not* identical to `packages.x86_64`: it targets an installed system (adds `sudo`, drops live-only tooling, adds `grub`, `xdg-desktop-portal-hyprland`, `chrony`/`zramen` on Artix). Keep both lists in sync whenever a runtime dependency changes.

`artixiso/packages.x86_64` differs from the Arch list by: `artix-keyring` instead of `archlinux-keyring`; every daemon paired with its `-runit` package (`dbus-runit`, `elogind-runit`, `networkmanager-runit`, `greetd-runit`, `bluez-runit`, `earlyoom-runit`, `chrony-runit`, `zramen-runit`); `elogind` (provides `loginctl`), `runit`, `device-mapper`, `udev`, `openssl`; `chrony` instead of systemd-timesyncd; `zramen` instead of zram-generator; `greetd`/`greetd-runit`; **no** `mkinitcpio-archiso` and **no** `arch-install-scripts` (their payloads ship in `artixiso/airootfs`).

### Gaming, firmware, microphones

- `axyl-game` wraps a command with `gamemoderun` and `mangohud`; the wrapper (not just `MANGOHUD=1`) is required for OpenGL titles, since the env var alone only enables the Vulkan implicit layer. `--gamescope` runs it in a nested gamescope window sized by `AXYL_GAME_WIDTH/HEIGHT/REFRESH` (default 1920x1080@60). It ships **once** in `archiso/airootfs/usr/local/bin/` and is inherited by the Artix overlay — do not duplicate it there.
- `skel/.config/MangoHud/MangoHud.conf` and `skel/.config/pipewire/pipewire.conf.d/99-axyl-echo-cancel.conf` arrive through `/etc/skel`; no extra package is needed for echo cancellation (`pipewire-audio` pulls in `webrtc-audio-processing`).
- Early OOM: `earlyoom.service` on Arch, `earlyoom` runit service on Artix. `fwupd-refresh.timer` is Arch-only; fwupd on Artix is D-Bus activated, so firmware metadata refresh is manual.
- No 32-bit/multilib gaming stack is shipped; `archiso/pacman.conf` still lists `[multilib]` for the build host only.

---

## Artix Variant

### Docker build host (`docker/Dockerfile.artix`)

`artixlinux/artixlinux:base-runit`, curated mirrorlist, then `archiso`, `arch-install-scripts`, `dosfstools`, `e2fsprogs`, `libisoburn`, `mtools`, `squashfs-tools`, `syslinux`, `grub`, `mkinitcpio`, `git`.

The Arch `[extra]` repo is appended to the container's `pacman.conf` with `SigLevel = Never`. The section **must** be named `[extra]` — pacman fetches `<section>.db`, so a custom name requests a non-existent `.db` and 404s. `grub` is mandatory on the build host for `uefi-x64.grub.esp`.

### Repo structure (`artixiso/pacman.conf`)

`[system]`, `[world]`, `[galaxy]` via `Include = /etc/pacman.d/mirrorlist`, plus Arch `[extra]` from `geo.mirror.pkgbuild.com` with `SigLevel = Never`. `[artix]` is an internal, unmirrored repo and is never used. Artix packages remain signature-verified; `Never` applies only to the build-only `[extra]`.

### Initramfs preset bypass

Artix's `mkinitcpio` (from `[world]`) generates a `Configuration: archiso` INI section header in the merged temp file when `mkinitcpio-archiso`'s drop-in is present, then tries to source it as bash:

```
/tmp/mkinitcpio.XXXXXX: line 5: Configuration: command not found
==> ERROR: Failed to read configuration
```

The authoritative initramfs is therefore rebuilt explicitly in `customize_airootfs.sh` (and by `axyl-install` for the target):

```bash
mkinitcpio -c /etc/mkinitcpio.conf -k /boot/vmlinuz-linux -g /boot/initramfs-linux.img
```

No preset, no drop-in. A failure at pacman hook step 15/25 is expected and harmless.

### Power commands — `loginctl` / `sv`, not `systemctl`

Artix has no systemd. Rules:

- `systemctl reboot|poweroff|suspend` → `loginctl ...` (elogind). Only call these after `command -v systemctl` fails: systemd's `loginctl` never had the power verbs, so `rofi/powermenu.sh` prefers `systemctl` and keeps `loginctl` for elogind.
- `systemctl enable|disable` → `ln -sf /etc/runit/sv/<svc> /etc/runit/runsvdir/default/` / `rm -f` + `sv down`
- `systemctl is-active` → `sv status <svc>`

Scripts must branch at runtime rather than assume one init: `rofi/services.sh`, `axyl-setup`, `start-audio.sh`, and `axyl-install` all test for `/run/systemd/system`. Because of that runtime branching, `artixiso/airootfs/usr/local/bin/{axyl-install,axyl-setup,start-hyprland-session,brave-wayland}` are currently **byte-identical copies** of the `archiso` versions — redundant, but harmless (the overlay is what wins).

### Services shipped by the overlay

| Service | Source | Notes |
|---|---|---|
| `axyl-tune` | overlay `run` | applies `99-zram.conf` once, then `fstrim -av` at boot and weekly; loops forever so runsv does not restart it |
| `tlp` | overlay `run`/`finish` | `tlp start` then `exec pause`; `finish` runs `tlp stop` |
| `zramen` | `zramen-runit` + overlay `conf` | 50 % of RAM, capped at 4096 MB, zstd, priority 100 |
| `chrony` | `chrony-runit` | live clock sync (Arch uses systemd-timesyncd) |
| `earlyoom` | `earlyoom-runit` | OOM protection |
| `dbus`, `NetworkManager`, `greetd`, `bluetoothd`, `agetty-tty2` | `*-runit` packages | enabled by symlink |

### Live Artix UEFI GRUB rules

- Microcode initrds are **not** in the `x86_64` subdirectory:
  `initrd /%INSTALL_DIR%/boot/intel-ucode.img /%INSTALL_DIR%/boot/amd-ucode.img /%INSTALL_DIR%/boot/x86_64/initramfs-linux.img`
- `loadfont unicode` must run **before** `terminal_output gfxterm`, otherwise box-drawing borders render as `?`.
- `uefi.systemd-boot` MUST NOT be used on Artix (`install: cannot stat '.../systemd-bootx64.efi'`).

---

## Installer (`axyl-install`)

One script for both variants; it reads `/etc/axyl/variant` to pick the OS label, runit symlinks, and initramfs command.

```bash
sudo axyl-install                                   # interactive, requires typing ERASE
sudo axyl-install --auto --disk /dev/sda --yes --password '...'   # unattended
```

Options: `--auto`, `--disk`, `--password`/`AXYL_PASSWORD`, `--yes`, `--allow-usb`, `--user`, `--hostname`, `--timezone` (defaults `axyl`/`axyl`/`Asia/Manila`).

Safety rules that must not be relaxed:

- refuses non-block devices and non-whole disks
- refuses the live/root disk (checks `/run/archiso/bootmnt`, `/run/archiso/img_dev`, and `/`)
- refuses USB targets unless `--allow-usb`
- refuses disks below 8 GiB and disks with mounted partitions
- `--auto` additionally requires `--yes`

Layout: GPT, 512 MiB EFI (`ef00`) for UEFI or 1 MiB BIOS boot (`ef02`), remainder ext4 labelled `AXYL`; root mounted at `/mnt`, ESP at `/mnt/boot`.

Steps: `pacstrap -K` the variant's `/usr/local/share/axyl/packages.target` (retry without `-K` on keyring failure) → `genfstab -U` → `noatime` on `/`, `fmask=0077,dmask=0077` on `/boot` → copy `/etc/skel`, `start-hyprland-session`, `brave-wayland`, `axyl-setup`, `axyl-game`, the vendored Brave package, os-release/variant/mirrorlist/hook/locale → rewrite `mkinitcpio.conf` (`MODULES=(virtio_blk virtio_pci virtio_net virtio_gpu)`, add `microcode` hook) → drop `resolve` from `nsswitch.conf` → copy TLP/zram/sysctl config and (Artix) the `tlp`/`axyl-tune`/`zramen` service dirs → write greeter-only `greetd/config.toml` and `/etc/default/grub` (`GRUB_TIMEOUT=2`, `quiet zswap.enabled=0`) → create groups/user, lock root, enable `wheel` sudo, timezone, locale, `xdg-user-dirs-update`, regenerate the user's theme files → install Brave into the target → enable services → `mkinitcpio -P` (Arch) or explicit `mkinitcpio -c/-k/-g` (Artix) → `grub-install` + `grub-mkconfig` → unmount.

The installer is copy-based: it does **not** reinstall the live ISO and does not touch the live root. It also does not keep passwordless sudo for the target user.

`axyl-setup` (`sudo axyl-setup`) re-applies the installed-system half of that work on an existing install: greeter-only greetd config, service enablement for the detected init, xdg dirs, theme render.

---

## Build, Flash, Test Commands

```bash
# Build (Docker, no root needed)
./build.sh arch
./build.sh artix

# Flash to USB (lists USB devices only, verifies .sha256, requires typing FLASH)
sudo ./flash.sh
sudo ./flash.sh axyl-out/arch/axyl-arch-*.iso

# QEMU harness
./test.sh                     # menu of built ISOs
./test.sh arch                # newest arch ISO, BIOS, persistent disk
./test.sh artix --uefi        # OVMF with per-VM NVRAM
./test.sh arch --snapshot     # discard disk writes
./test.sh arch --boot disk    # boot the installed system, no ISO
./test.sh arch --share ~/Pictures
./test.sh arch --headless --gl --verify --dry-run
```

`test.sh` keeps disks and QMP sockets in `~/axyl-qemu/`; `--headless` drives the VM through QMP (`python3 ~/axyl-qemu/qmp.py <sock> shot out.ppm`). Hyprland needs a DRM/EGL-capable virtual GPU: prefer `-device virtio-vga-gl -display gtk,gl=on`.

Raw QEMU equivalents are documented in `README.md`.

---

## Live System Credentials

| Account | Password | Notes |
|---|---|---|
| `axyl` | `axyl` | Default user, passwordless sudo (live only), shell `/bin/zsh` |
| `root` | `toor` | Root account |

Live timezone `Asia/Manila`, hostname `axyl`, clock synced by systemd-timesyncd (Arch) or chrony (Artix). Installed systems get a chosen timezone and a greeter instead of autologin.

---

## Known Pitfalls

### Hyprland / Wayland

| Symptom | Cause | Fix |
|---|---|---|
| Edits to `~/.config/hypr/*.conf` do nothing | Hyprland loads `hyprland.lua` when present (≥ 0.55) | Edit `conf/*.lua`; there is no `hyprland.conf` |
| Colours or layout revert after re-login | `palette.lua`, `design.lua`, `waybar/config`, `style.css`, `mako/config`, `hyprlock.conf`, GTK/KDE files are generated | Change `theme/palette.json` / `theme/designs.json`, then run `render.py` |
| Theme picker has no effect | `themes.py set` writes `palette.json` + `cli.json` then re-renders; a render failure restores the old palette | Check `~/.config/opencode/cli.json` and stderr |
| Gaps, rounding and blur stop applying | `appearance.lua` reads `conf/design.lua`, which `render.py` generates | Run `render.py`; a missing `design.lua` makes the whole appearance module fail |
| Bar missing after switching to `violet` | the dock is `position: bottom` with `margin-bottom: 16` | expected; `themes.py set ember` returns it to the top |
| Hand edits to `waybar/config` or `waybar/style.css` vanish | both are generated from the layout block | Edit `designs.json` / `render.py`, then re-render |
| `hyprctl keyword ...` returns "unknown request" | Lua config on Hyprland 0.5x | Use `hyprctl eval "hl.config({...})"` |
| `hyprctl dispatch dpms on` / `hyprctl dispatch exit` fail with a Lua syntax error | Lua config parses `dispatch` as Lua | Pass a Lua expression: `hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })'`, `hyprctl dispatch 'hl.dsp.exit()'` |
| Keybind cheat sheet is empty | `hyprctl binds -j` emits malformed JSON for Lua binds | `rofi/keybinds.sh` falls back to plain `hyprctl binds`; keep that fallback |
| Black screen / no cursor in QEMU | no usable hardware cursor or no EGL render node | `start-hyprland-session` sets `WLR_NO_HARDWARE_CURSORS=1`; pass `-device virtio-vga-gl -display gtk,gl=on`; only VMs without `/dev/dri/renderD128` fall back to `WLR_RENDERER=pixman` |
| Waybar battery pill missing | `waybar-battery` prints empty text for an absent pack and Waybar hides empty custom modules | Expected on single-battery machines; `BAT1` reappears on hotplug |
| Power meter pill empty or `-- W` | no readable source: RAPL `energy_uj` is root-only on the Deck (and absent on many ARM/Pi boxes), and no battery/GPU rail is available | Run `~/.local/bin/waybar-power --available`; readable RAPL needs udev permissions (not installed by default), the Deck falls back to battery `current_now * voltage_now` and GPU hwmon power. `-- W` is only the first-sample state while the RAPL cache warms up |
| Waybar optional module shows nothing | helper returned empty text or `--available` failed | Test the helper directly (e.g. `~/.local/bin/waybar-sensors`); the menu marks unavailable modules, and theme switching preserves `~/.config/waybar/modules.json` |
| Waybar module toggles lost / bar odd after test | state is per profile in `~/.config/waybar/modules.json`; a test with an isolated HOME may not see the user's file | Run `~/.config/theme/render.py --waybar-reset` in the real HOME; remember `AXYL_RENDER_SCOPE` or `~/.config/theme/scope` selects `all` vs `hypr` |
| No clipboard history | `wl-paste --watch cliphist store` not running | It is in `conf/autostart.lua`; restart the session or run it manually |
| Screenshots fail | `grim`/`slurp`/`jq`/`wl-clipboard` missing, or not on Wayland | Keep those packages; `screenshot window` needs `hyprctl` + `jq` |
| Audio silent on Arch | PipeWire started manually instead of via systemd user units | Use `~/.local/bin/start-audio.sh`; it prefers `systemctl --user` and only falls back to manual daemons |
| Audio silent on Artix | no systemd user manager | `start-audio.sh` starts `pipewire`, `wireplumber`, `pipewire-pulse` directly and waits for the socket |
| Locked screen ignores volume/brightness | binds missing `locked = true` | Keep it on media/volume/brightness binds |
| Qt apps look unthemed | `QT_QPA_PLATFORMTHEME`/`QT_STYLE_OVERRIDE` unset | Session sets `qt6ct` + `kvantum`; `~/.config/environment.d/qt-theme.conf` mirrors it |
| Touch gestures do nothing after a SteamOS update | `hyprgrass`/`hymission` are ABI-locked to Hyprland; the old `.so` is refused (logged, never a crash) | Run `axyl-deck-gesture status`; the boot repair rebuilds on an ABI change, or run `sudo axyl-deck-gesture-plugins build` and start a new session |
| Bottom-edge swipe opens the Rofi window list | `hymission` is not loaded (not built or ABI mismatch) | `axyl-deck-gesture-plugins status`; the Rofi fallback is intentional |
| Tapping a window in the overview does nothing | the overview is drawn in the compositor, so Hyprland sends the finger to the client below and the upstream hymission release has no tap handler | the builder applies `steamdeck/gestures/hymission-touch-tap.patch`; rebuild if it warned that the patch no longer applies |
| Gestures still work over a fullscreen game | watcher not running, or `workspace_swipe_touch` was re-enabled by a reload | `pgrep -f axyl-deck-gesture-watch`; it writes `~/.local/state/axyl-deck/fullscreen` and reloads, and re-applies on `configreloaded`; check `~/.local/state/axyl-deck/gestures.log` |
| Two-finger drag moves nothing, or the wrong window | Hyprland's own mouse drag picks its target from the pointer, and a touchscreen never moves the pointer | the watcher drags the window itself with `hl.dsp.window.move()`; keep `axyl-deck-gesture-watch` running and the longpress bind on `mouse = true` |
| `hyprpm update` reports no headers / missing deps | it needs `cmake cpio make hyprwayland-scanner pkgconf git gcc` and `XDG_RUNTIME_DIR` | `axyl-deck-gesture-plugins build` uses the `hyprland` package headers directly when they match and only falls back to `hyprpm`, which it runs as the target user with a private runtime dir; `hyprpm add` cannot work without a running compositor |
| `pkg-config` says a package is missing although it is installed | SteamOS deletes the developer files from its base image and keeps the package database, so `pacman -Q gtk4` succeeds with no `gtk4.pc` | The builder walks the pkg-config closure and reinstalls the same version of the owning package; do that by hand with `sudo pacman -S <pkg>` |
| `hyprgrass` compilation fails on `hyprland/src/config/lua/...` or a similar header | the default branch tracks the latest Hyprland, but a distribution build has its own commit and no pin entry | The builder falls back to the `hl-<Hyprland version>` release tag (SteamOS v0.56.0 → `hl-0.56.0`) |
| One-finger long press no longer selects text / drags | a one-finger `longpress` bind claims it before the app | Keep the window grab on **two** fingers (`device.lua`) |
| Screen does not follow the Deck | the IMU has no IIO device on SteamOS, so nothing is available through `iio-sensor-proxy` | `auto-rotate` reads `/dev/hidraw*` vendor reports instead; check `auto-rotate status` and `~/.local/state/axyl-deck/rotate.log` |
| Rotation works for a moment after login, then the Deck stops turning | report 9's sensor fields are off by default, and Steam clears the setting when it initialises the controller, so the daemon reads zeros | the daemon arms the IMU with hid-steam's feature report and re-arms after 2 s of zeros; look for `IMU re-armed` in `rotate.log` |
| `transform` changes but windows, Waybar and the bar layout stay in the old orientation | Hyprland 0.56 treats `transform` as a **soft** monitor property: the rule is applied without committing the output, and the hard/soft decision compares the rule against the active one field by field | Assert a refresh that differs from the last one sent (the script's persisted 0.1 Hz counter); a fixed ±0.01 Hz nudge collides with the active rule after a daemon restart or `hyprctl reload` |
| Screen rotates while lying flat, or refuses to | the orientation is the panel-plane gravity component, not the normal | Only face-down and truly level poses hold; the back shell's tilt keeps laid-down poses decodable |
| Rotation fights a game or a video | auto-rotation is never inhibited by fullscreen | `SUPER + ALT + R`, or click the Waybar rotate icon, to lock the current orientation |
| Edge swipe freezes mid-way, then every edge swipe is ignored | hyprgrass cancelled the touch up that ends Hyprland's native swipe (a swipe that starts in the screen-edge gap has no surface to cancel for) | the patched build (`steamdeck/gestures/hyprgrass-swipe-up.patch`) keeps the up; rebuild with `axyl-deck-gesture-plugins build` and start a new session. A running session can only be un-stuck with the `send_cancel = false` eval above |

### Build system

| Symptom | Cause | Fix |
|---|---|---|
| Overlay files are `0644` in the live system | `profiledef.sh` used `declare -A file_permissions` | Use a plain `file_permissions=( ... )` assignment |
| `Hook 'archiso' cannot be found` | `archiso` in `packages.x86_64` instead of `mkinitcpio-archiso` | Use `mkinitcpio-archiso` (Arch variant) |
| `Hook 'archiso_shutdown' cannot be found` | hook removed upstream | Remove it from `HOOKS` |
| `Hook 'archiso_kms' is deprecated` | old hook name | Use `kms` |
| `install: cannot stat '.../systemd-bootx64.efi'` | `uefi.systemd-boot` on Artix | `artixiso/profiledef.sh` must use `uefi-x64.grub.esp`; `grub` must be in `docker/Dockerfile.artix` |
| `pacman -U brave-bin` fails with `CheckSpace` | no mount table for `/` inside the mkarchiso chroot | Both `customize_airootfs.sh` and `axyl-install` retry with only `CheckSpace` commented out |
| Build picks up stale config | builder image is always removed and rebuilt; profile is a fresh `mktemp -d` | If something still looks stale, check `axyl-build/pkgs/` for an old `brave-bin` package |
| ISO name/label mismatch | `iso_label` uses `%y.%m`; `install_dir` is `arch` on both variants | Do not change `install_dir` without updating syslinux, GRUB, systemd-boot, and `profiledef.sh` |
| `losetup: cannot find an unused loop device` in CI | runner has no free loop device | Workflow runs `modprobe loop` and creates `/dev/loop8..15` when needed |
| ISO artifact/release upload fails near 2 GiB | GitHub caps artifact and release files at 2 GiB | Keep the `split -b 1900M` step and upload the parts |
| `archlinux:latest` pull fails with `toomanyrequests` | anonymous Docker Hub rate limit on shared runner IPs | Set `DOCKERHUB_USERNAME`/`DOCKERHUB_TOKEN` repository secrets |
| CI fails with `cp: cannot create regular file '/out/brave-bin-...': Permission denied` | `Dockerfile.brave` ends with `USER builder` (uid 1000), which cannot write a bind mount owned by the runner's uid | `build.sh` copies the package with `docker run --user 0:0` |
| Tagged ISO still uses today's date | mkarchiso reads `iso_version` from `profiledef.sh` | `build.sh` rewrites it from `AXYL_VERSION` in the temp profile |

### Artix build errors

| Symptom | Cause | Fix |
|---|---|---|
| `Configuration: command not found` in a pacman hook (15/25) | Artix `mkinitcpio` + Arch-format drop-in | Rebuild with explicit `mkinitcpio -c/-k/-g` in `customize_airootfs.sh`; the hook failure is expected |
| `useradd: group 'storage' does not exist` | `esysusers` hooks do not run in the mkarchiso chroot | `groupadd -f` the full group list before `useradd` |
| `KERNEL PANIC! VFS: Unable to mount root fs` | `isofs` absent from the initramfs | Add `isofs` to `MODULES=` in `artixiso/etc/mkinitcpio.conf` |
| GRUB borders render as `?` | `terminal_output gfxterm` before `loadfont unicode` | Load the font first inside `if loadfont unicode; then` |
| GRUB `file .../boot/x86_64/intel-ucode.img not found` | microcode images live in `boot/`, not `boot/x86_64/` | Fix the initrd paths |
| `systemctl: command not found` | no systemd on Artix | Branch on `/run/systemd/system`, or use `loginctl`/`sv` |
| Two supervisors for one daemon | enabling both `logind` and `elogind` | `elogind-runit` already enables `logind`; never add `elogind` |
| `ttys 1,3,4,5,6` still prompt | runit gettys not removed | Remove the `agetty-tty*` symlinks; keep only `agetty-tty2` |
| Wi-Fi/Bluetooth toggle does nothing on Artix | `rofi/services.sh` used systemd commands | It detects runit and uses `sv`/`runsvdir`; verify the `-runit` package is installed |

### Shell / dotfiles

| Symptom | Cause | Fix |
|---|---|---|
| `command not found: export` on line 1 of `.zshrc` | UTF-8 BOM prepended by a Windows editor | Strip the BOM; write without BOM |
| Script does not execute at all | BOM before `#!` hides the shebang | Same fix; verify the first three bytes are not `EF BB BF` |
| `nvim` tries to download plugins at login | lazy bootstrap cannot fetch | The plugin tree is vendored in `skel/.local/share/nvim/lazy`; keep `lazy-bootstrap.lua` offline-safe |
| Nerd Font glyphs show as boxes | font missing or wrong family | Keep `ttf-jetbrains-mono-nerd` + `ttf-nerd-fonts-symbols`; Waybar uses `JetBrainsMono Nerd Font` |
| `.bash_profile` breaks in a POSIX shell | bash-only syntax | Keep `.bash_profile` POSIX (`[ ]`, no `[[ ]]`); `.bashrc` itself may use bash syntax |

### Fonts and special characters

Nerd Font glyphs live in the Unicode Private Use Area and emoji live outside the BMP. Pasting them through a Windows editor can silently drop or corrupt them, so prefer escapes where the format allows one:

- `render.py`'s `waybar_config()` stores module icons as raw UTF-8 bytes (workspaces, CPU, volume, network, optional modules) and writes them into the generated `skel/.config/waybar/config`.
- `skel/.config/rofi/powermenu.sh` uses `printf '\uf023'`-style escapes instead of raw bytes — both approaches are valid; do not "normalise" one into the other. The POSIX Waybar helpers use octal `printf '\357...'` bytes for the same reason.

Verify the raw-byte file still contains multibyte characters:

```bash
grep -cP "[\x80-\xFF]" skel/.config/waybar/config
```

Expected: non-zero.

---

## Coding Rules

- Shell scripts: `#!/usr/bin/env bash` and `set -euo pipefail`. POSIX helpers under `skel/.local/bin` may use `#!/bin/sh` (e.g. `screenshot`, `waybar-battery`, `waybar-power`, `waybar-sensors`, `waybar-gpu`, `waybar-updates`).
- `.bash_profile` must stay POSIX. `.bashrc` is bash-only and may use `[[ ]]`.
- No comments unless the WHY is non-obvious. Never add placeholder or stub code.
- Keep configs minimal: do not add packages or features that were not requested.
- **Never hand-edit generated files.** A file with a `GENERATED by ~/.config/theme/render.py` header is overwritten on every login, by `themes.py`, and by the installer.
- Colour changes go into `~/.config/theme/palette.json`; structural/template changes go into `render.py`.
- `profiledef.sh` uses plain array assignment for `file_permissions` (see above).
- Every new executable must be added to **both** variants' `file_permissions`, to the matching `chmod` loop in `customize_airootfs.sh`, and — if it lives in `/usr/local/bin` — copied by `axyl-install`.
- Scripts that run on both variants must branch on `/run/systemd/system` (or use `loginctl`); `systemctl` may never be called unconditionally.
- PowerShell writes must never include a BOM:
  ```powershell
  $utf8 = [System.Text.UTF8Encoding]::new($false)
  [System.IO.File]::WriteAllText($path, $content, $utf8)
  ```

---

## Dependency Management

**Never assume a dependency is available. Verify it.**

For every new feature:

1. Identify every binary, library, service, and config file it references.
2. Trace each to its Arch package **and** its Artix equivalent (`-runit` companion for daemons).
3. Add it to `packages.x86_64` (live) and, if the installed system needs it, to `packages.target`.
4. Update the Artix lists where the package differs (`zramen`, `chrony`, `elogind`, runit pairs).
5. Check nothing conflicts (e.g. `pipewire` vs `pulseaudio`, `polkit-gnome` vs `hyprpolkitagent`).

Examples already enforced: `screenshot` needs `grim slurp jq wl-clipboard libnotify`; `keybinds.sh` needs `python` + `rofi`; `battery-guard` needs `python`; `wpctl` needs `wireplumber`; `pactl` needs `pipewire-pulse`; `cliphist` needs `wl-clipboard`; theme engine needs `python`; Brave needs `gtk3 libxss nss alsa-lib ttf-dejavu`.

---

## Task Tracking (TODOs)

**Every task Claude performs must be tracked as a TODO.**

- Write the TODO list with `TodoWrite` before starting any work.
- Mark each item complete immediately when done — do not batch completions.
- Never leave a TODO open at the end of a session without noting its status.
- TODOs must be granular: one action per item.

---

## File Structure Checks

Run mentally after every edit session:

- Every binary referenced in `skel/**`, `airootfs/usr/local/bin/**`, and `airootfs/etc/runit/sv/**` has a package in the matching `packages.x86_64` (and `packages.target` if installed systems use it).
- Every script under `airootfs/usr/local/bin/`, `skel/.local/bin/` (including `waybar-power`, `waybar-sensors`, `waybar-gpu`, `waybar-updates`), `skel/.config/rofi/*.sh` (including `waybar.sh`), `skel/.config/theme/*.py`, and the Artix runit services appears in that variant's `file_permissions` at `0:0:755`, in both `customize_airootfs.sh` chmod loops, and in `steamdeck/install.sh`'s backup/copy/stage helper lists.
- `render.py` keeps the default Waybar module arrays unchanged; optional modules stay off by default, and `skel/.config/waybar/modules.json` is runtime state (never committed).
- `profiledef.sh` uses a plain `file_permissions=( ... )` assignment.
- `mkinitcpio.conf` HOOKS contain no removed/deprecated hook names; Artix includes `isofs`.
- Arch live UEFI uses `uefi.systemd-boot`; Artix live UEFI uses `uefi-x64.grub.esp` and `artixiso/grub/grub.cfg` exists with `/%INSTALL_DIR%/boot/intel-ucode.img` (no `x86_64` subdir).
- `greetd/config.toml` keeps `[initial_session]` in **both** live overlays; the installer-written target config must not have it.
- `/etc/axyl/variant` says `arch` in `archiso/`, `artix` in `artixiso/`.
- Generated files still carry their GENERATED header; no hand edits accumulate.
- Every daemon enabled in `customize_airootfs.sh` has a base package **and** a `-runit` companion in `artixiso/packages.x86_64`.
- No script calls `systemctl` unconditionally; Artix paths use `loginctl`/`sv` or runtime detection.
- `axyl-game` exists once (in `archiso/`) and is listed in both `file_permissions` files, both `chmod` loops, and both `packages.target` blocks.
- The gaming/maintenance block stays in sync between `packages.x86_64` and `packages.target` (`earlyoom-runit` only on Artix).
- Vendored `skel/.local/share/nvim/lazy` is intact; `lazy-lock.json` matches it.

---

## Workflow Checklist

```
[ ] Write TODOs before starting
[ ] Read the codebase and identify files that are no longer needed; confirm before deleting
[ ] Identify all new dependencies (Arch + Artix); add to packages.x86_64 / packages.target
[ ] Edit or create the relevant files
[ ] Verify file structure is still consistent
[ ] Update README.md — always; every task that changes behaviour, commands, files, or defaults must be reflected in README.md
[ ] Update CLAUDE.md when architecture, paths, packages, or pitfalls change
[ ] Mark all TODOs complete (or annotate blockers)
```

---

## Known Inconsistencies (fix when touched)

- `artixiso/airootfs/usr/local/bin/{axyl-install,axyl-setup,start-hyprland-session,brave-wayland}` are byte-identical to the `archiso` originals; the overlay copies are redundant.
- `README.md` still says `mkinitcpio-archiso` and `arch-install-scripts` come from Arch `[extra]` during the Artix build. In practice both payloads ship in `artixiso/airootfs` and neither package is in `artixiso/packages.x86_64`.
- `artixiso/pacman.conf` keeps the Arch `[extra]` section although the Artix live list no longer pulls from it.
