# Axyl Deck — Hyprland on stock SteamOS

`steamdeck/` ships a desktop application and a session that add an **Axyl
Hyprland desktop** to a stock SteamOS Steam Deck, without replacing Game Mode or
KDE. It installs the Hyprland stack as SteamOS system packages, registers an
SDDM session, and switches to it one-shot, so a reboot always returns to Game
Mode.

This is the `steam-deck` branch only. `master` does not use this directory.

**Visual guide:** [CONTROLS.md](CONTROLS.md) shows what every app button, Waybar
pill and physical control does, with diagrams.

---

## What it does

- Installs `hyprland`, `waybar`, `foot`, `rofi`, `mako`, `hyprlock`, `hypridle`,
  portals, Deck input/OSK helpers and fonts from the **SteamOS repositories**
  with `pacman -S --needed` (never `-Syu`, never a downgrade).
- Registers the `axyl-hyprland.desktop` Wayland session in
  `/var/lib/axyl-deck/share/wayland-sessions/`, adds it to SDDM through
  `/etc/sddm.conf.d/99-axyl-deck.conf` and to `steamosctl` through a
  `steamos-manager.service` user drop-in. No Axyl-owned file lives in `/usr`.
- Copies the shared `skel/` desktop config, then overlays the Deck profile from
  `steamdeck/config/`: 1280x800 landscape monitor, touchpad/gesture tuning and
  1280x800 Foot/Rofi profiles. `render.py` draws a compact, theme-aware Waybar
  for the Deck (numeric workspaces, no CPU/RAM pills, one auto-detected battery
  pill) while following the selected design's bar style, position and margins.
  `SUPER + ALT + B` opens a Rofi menu to toggle modules, including opt-in
  power meter, sensors/fan, GPU, disk, Bluetooth, keyboard layout, resize mode,
  window title, media player and pending updates; all extras are off by default
  and the choice persists in `~/.config/waybar/modules.json` across theme
  switches.
- Registers **Axyl Deck**, a GTK3 app (also on the desktop and in Rofi) that
  switches sessions, opens Steam Big Picture, opens a terminal, toggles the
  on-screen keyboard, and exposes the Deck hardware controls.
- Adds **Axyl Deck to the Steam library**, so the desktop is one tap away in
  Game Mode: selecting it hands the session over through `steamosctl`. The entry
  is verified and put back by every repair, and it carries Game Mode capsule,
  game page hero and logo artwork.
- Runs the desktop icon through **`axyl-deck-launch`**, which verifies every
  installed file on each launch and automatically re-runs the repair (asking
  for administrator approval once) when a SteamOS update removed `/usr`.
- Runs **`axyl-powerd`** inside the Hyprland session: a short power-button press
  opens a six-action power menu, while a long hold still forces the Deck off
  through the embedded controller.
- Renders the opencode palette in **`hypr` scope**, so KDE, Qt6ct, GTK and the
  KDE colour scheme are never restyled.
- Installs **touch gestures** for the Deck panel: bottom-edge swipe for a Mission
  Control overview, edge swipe for workspaces, two-finger grab-and-drag, and
  three-finger app switcher / close / screenshot. `hyprgrass` and `hymission` are
  built for the installed Hyprland, and the boot repair rebuilds them when an
  update changes its ABI.
- Rotates the panel from the controller's accelerometer in all four
  orientations, touchscreen included, with a hysteresis band so a small tilt
  does not flip it. `SUPER + ALT + R` or the Waybar rotate icon locks the
  current orientation for games and videos.
- Carries the four Axyl designs from `master` (`ember`, `glacier`, `amber`,
  `violet`); `SUPER + SHIFT + T` previews them live and `themes.py set <name>`
  persists one. The look stays inside the Hyprland session.
- Stages a self-contained repair tree at `~/.local/state/axyl-deck/tree/` and
  installs `/etc/systemd/system/axyl-deck-repair.service`, which rebuilds the
  desktop at boot whenever a SteamOS update replaced `/usr`. The installer also
  refreshes the pacman database when the update resets it, and keeps the
  downloaded packages in `~/.local/share/axyl-deck/pkgcache` so a later repair
  can reuse them.

KDE's configuration is left untouched and `DefaultLoginMode` is never changed.

---

## Requirements

- SteamOS 3.9.x on a Steam Deck (LCD or OLED), booted into **Desktop Mode**.
- An internet connection (packages come from the SteamOS repos).
- At least ~600 MB free on `/` (the installer aborts below 350 MB). With a USB
  Wi-Fi dongle plugged in, ~400 MB more are needed while the driver builds; the
  headers are removed again afterwards, and the build is skipped with a warning
  when there is not enough room. The gesture plugins add a few minutes of build
  time (`make`, `cmake`, `meson`, `ninja`, `hyprwayland-scanner` and the GTK4
  headers are installed from the SteamOS repos when missing).
- The `deck` user's password, for `sudo`.

Hyprland 0.56 on SteamOS reads the Lua config (`~/.config/hypr/hyprland.lua`);
editing `.conf` files has no effect.

---

## Install

From the repository root, on the Deck:

```bash
cd steamdeck
./install.sh
```

The installer asks for confirmation, then runs the package step through `sudo`.
It temporarily disables the SteamOS read-only root (`steamos-readonly disable`)
while it writes and enables it again when it exits. Useful flags:

| Flag | Effect |
|---|---|
| `--yes` | no confirmation prompts |
| `--repair` | re-apply packages, files and the session entry (keeps backups) |
| `--user-only` | write only the user configuration |
| `--no-packages` | skip pacman |
| `--wifi` | build the patched rtw88 driver for an RTL8811CU/8821CU USB dongle |
| `--no-wifi` | skip the Wi-Fi driver (the default is to install it when a supported dongle is plugged in) |
| `--user NAME` | target user (required when run as root/`pkexec`) |

When it finishes it prints the next command. If SteamOS does not yet list the
session, restart SDDM once (`sudo systemctl restart sddm`) or reboot.

Every overwritten user file is backed up to
`~/.local/state/axyl-deck/backup-<UTC>/`, and the pre-install package set is
saved to `packages-before.txt`.

### Automatic repair after a SteamOS update

SteamOS updates replace `/usr`, which removes the packaged binaries (Hyprland,
Waybar, Foot, Rofi, Mako, …) and pacman's local database. Nothing Axyl itself
adds lives there, so the session entry, the SDDM configuration, the launcher and
every dotfile survive. Two layers rebuild the packages:

- **At boot:** `/etc/systemd/system/axyl-deck-repair.service` runs
  `/etc/axyl-deck/repair.sh` before SDDM starts. The script exits immediately
  while Hyprland is installed; after an update it waits up to two minutes for
  the network and runs the staged installer (`--repair --yes`). The log is
  `~/.local/state/axyl-deck/repair.log`.
- **On demand:** the **Axyl Deck** desktop icon runs `axyl-deck-launch`, so a
  missed or failed boot repair is recovered on the next click:

1. The launcher checks the user binaries, Hyprland configuration, session
   entry, the SDDM and `steamos-manager` configuration, the repair unit and the
   package commands.
2. If anything is missing it runs the staged installer (`--repair`, and
   `--no-packages` when the packages are still present). `pkexec` shows the KDE
   administrator prompt; no terminal is needed.
3. The installer temporarily disables the SteamOS read-only root, syncs the
   repositories and reinitializes the pacman keyring if the update reset them,
   reinstalls the packages with `pacman -S --needed`, restores the session entry
   and re-renders the theme, then enables the read-only root again.

The launcher re-checks the result and opens the app. Progress is written to
`~/.local/state/axyl-deck/launcher.log` and a notification appears on the
desktop.

The downloaded packages stay in `~/.local/share/axyl-deck/pkgcache`; delete that
directory by hand if you want the space back.

The patched Wi-Fi driver is rebuilt by the same repair: `repair.sh` first drops
the rtw88 blacklist when the out-of-tree modules vanished with `/usr`, so the
internal card works again with the in-kernel driver, and the staged
`install.sh --repair` then rebuilds the patched one while the dongle is plugged
in.

The touch gesture plugins (`hyprgrass`, `hymission`) are compiled against the
exact Hyprland ABI. The repair also compares their build stamp with the installed
Hyprland and rebuilds them when an update changed the compositor, so the bottom
edge keeps opening the overview instead of silently falling back.

Check the state without changing anything:

```bash
axyl-deck-launch --check
```

Force a repair:

```bash
axyl-deck-launch --repair
```

---

## USB Wi-Fi dongle (RTL8811CU / RTL8821CU)

SteamOS 3.9's in-kernel `rtw88` driver has no entry for Realtek's RFE type 7,
so RTL8811CU dongles (USB `0bda:c811`, e.g. the Vention AX1800) fail to probe:

```
rtw88_8821cu 1-1:1.0: rfe 7 isn't supported
rtw88_8821cu 1-1:1.0: failed to setup chip efuse info
```

Plug the dongle in before running the installer and it is handled
automatically; otherwise pass `--wifi`. The installer calls `axyl-wifi`, which:

- downloads `lwfinger/rtw88` at a pinned commit, verifies its SHA-256 and adds
  the RFE type 7 definition (`steamdeck/wifi/rtw88-rfe7.patch`);
- builds it against the **running SteamOS kernel** in `/tmp` and installs the
  modules to `/usr/lib/modules/<kernel>/updates/axyl-rtw88`;
- installs `/etc/modprobe.d/axyl-rtw88.conf`, and unloads the in-kernel stack
  in favour of the new one so no reboot is needed (a reboot works too);
- removes the header and compiler packages again if this run added them.

The out-of-tree stack exports the same `rtw_*` symbols as the in-kernel `rtw88`
stack, so the two cannot be loaded together: the Deck's internal RTL8822CE
runs on the patched stack as well, and that is why every in-kernel `rtw88`
module is blacklisted. Both cards keep working — the internal one keeps its
NetworkManager profile, the dongle gets its own.

```bash
axyl-wifi                   # dongle, module and interface state
axyl-wifi install           # build/rebuild for the running kernel
axyl-wifi activate          # reload without rebuilding
axyl-wifi remove            # uninstall and restore the in-kernel driver
```

`install`, `activate` and `remove` ask for `sudo`. The source tarball and the
patch are cached in `/var/lib/axyl-deck/wifi`, so a rebuild needs no network.
`install.sh` skips the build when the running kernel already has the module.

A SteamOS update changes the kernel version, and the modules are built for one
kernel only. `--repair` (boot unit, desktop icon, or manual) rebuilds them; until
then `repair.sh` drops the blacklist so the internal Wi-Fi keeps working.

---

## Switch to Hyprland

```bash
axyl-switch hyprland        # one-shot switch to the Axyl Hyprland session
```

or open **Axyl Deck** and press **Switch to Axyl Hyprland**. The switch is
one-shot: `DefaultLoginMode` stays `game`, so a reboot (or a crash) comes back to
Game Mode.

On first login the session renders the palette, starts Waybar, Mako, the
clipboard watcher, the polkit agent, the power-key daemon, the controller bridge
and **Steam in silent mode**.

---

## Launch from Game Mode

The installer puts **Axyl Deck** in the Steam library. In Game Mode open the
library, pick **Axyl Deck** and the Deck switches into the Hyprland desktop the
same way **Switch to Desktop** does. Nothing else about Game Mode changes, and
the entry also works from Big Picture inside the desktop (it just closes Steam
and leaves you on the desktop).

| Piece | What it does |
|---|---|
| `~/.local/share/applications/axyl-deck-steam.desktop` | `NoDisplay` launcher that Steam registers; never in the app menu |
| `~/.local/bin/axyl-deck-steam` | Game Mode entry point: cleans Steam's environment, runs `axyl-switch hyprland --from-steam` |
| `~/.local/bin/axyl-deck-steam-library` | `add` / `remove` / `status` for the library entry and its artwork |

The entry is added through Valve's own `steam://addnonsteamgame` URL while Steam
is running (no restart, the library updates immediately) and by rewriting
`shortcuts.vdf` when it is not. `shortcuts.vdf` is never edited underneath a
running Steam: Steam keeps it in memory and would overwrite the change. Steam
picks the entry's id when it adds it itself; `steam-appid` records that id so the
capsule, hero and logo art follows it (a with-Steam-closed add uses the
deterministic id).

```bash
axyl-deck-steam-library status    # exit 0 in the library, 1 missing, 3 can't tell (Steam running)
axyl-deck-steam-library add       # put it back (repairs do this for you)
axyl-deck-steam-library remove    # remove only this entry, keep the others
axyl-switch hyprland --from-steam --dry-run   # what the Game Mode tap runs
```

Every repair re-checks the entry, so deleting it in Steam is undone by the next
repair, `axyl-deck-launch` or install. `remove` refuses while Steam is running
(it prints the Steam UI path instead), never touches any other shortcut, and
verifies that the file can be reproduced byte for byte before writing it.

---

## Return to Game Mode

The primary way out is the **Return to Game Mode** button in the Axyl Deck app
(or `SUPER + SHIFT + Escape`). It closes Steam and switches back through
`steamosctl`. The app always reaches the SteamOS manager on the systemd user
bus, so the switch is handled by SteamOS itself: it does not ask for a password
and does not restart SDDM behind a live compositor (which left Game Mode on a
black screen). If SDDM does not pick a desktop-session change up, the app ends
the current desktop session so SDDM re-reads its config.

```bash
axyl-switch game --yes
```

Rebooting also returns to Game Mode.

---

## Power button

While the Axyl Hyprland session is running, `axyl-powerd` listens to the Deck's
power key.

| Press | Result |
|---|---|
| Short press | Themed menu: **Sleep**, **Restart**, **Power Off**, **Return to Game Mode**, **Logout**, **Cancel** |
| Long hold | The embedded controller forces the Deck off; the daemon does not interfere |

The same menu opens with `SUPER + SHIFT + Q`. The daemon starts on
`hyprland.start` and exits when the Hyprland event socket disappears, so Game
Mode and KDE keep their own power behavior.

```bash
axyl-powerd --check      # detected device, readability and session state
axyl-powerd --menu       # open the menu once
```

The power key shares the internal keyboard device, so the daemon reads it
without grabbing it. In Desktop Mode SteamOS's own power-button daemon is
inactive and logind has `HandlePowerKey=ignore`, so nothing else acts on the
short press. Events are logged to `~/.local/state/axyl-deck/power.log`.

---

## The Axyl Deck app and CLI

The desktop icon starts `axyl-deck-launch`, which verifies the installation and
then opens `axyl-switch`. `axyl-switch` is both the GUI and the CLI.

```bash
axyl-switch                 # open the app
axyl-switch hyprland        # one-shot switch to Hyprland
axyl-switch kde             # one-shot switch to KDE Plasma
axyl-switch game            # return to Steam Game Mode
axyl-switch steam           # open Steam Big Picture
axyl-switch terminal        # open foot
axyl-switch keyboard        # toggle the on-screen keyboard
axyl-switch controls        # open the Deck hardware controls
axyl-switch status          # session + readiness information
axyl-switch logs            # last log lines
axyl-switch setup           # repair (re-run the installer via pkexec)
```

The app shows the current session, readiness (session entry, Hyprland binary,
TDP, governor, battery) and the action buttons. It is a floating 760x680 dialog,
not a tiled window.

---

## Deck controls

See [CONTROLS.md](CONTROLS.md) for a diagram of every physical control and app
button.

| Control | Result |
|---|---|
| Trackpads | Pointer motion; press the pad to click (controller bridge) |
| Touchscreen | Pointer and tapping; rotated to match the panel (`touchdevice.transform = 3`) |
| Touchpad input options | Tap-to-click, natural scroll, clickfinger |
| Four-finger horizontal swipe | Previous / next workspace |
| One-finger swipe up from the bottom edge | Overview (Mission Control style) |
| One-finger swipe inward from the left / right edge | Previous / next workspace (follows the finger) |
| Two-finger swipe up from the bottom edge | On-screen keyboard |
| Two-finger hold, then drag | Grab the window; drag it to a left/right edge to move it to that workspace |
| Three-finger swipe left / right | Window switcher |
| Three-finger swipe down | Close the focused window |
| Three-finger tap | Region screenshot |
| D-pad | Arrow keys: move focus |
| Left / right stick | Arrow keys: move focus |
| A / B | Enter / Escape |
| X | On-screen keyboard |
| Y | Axyl Deck app |
| L1 / R1 | Previous / next workspace |
| L2 / R2 | Right / left mouse click |
| View | Window switcher |
| Menu | App launcher |
| Steam | Steam Big Picture |
| Quick Access | Deck Controls |
| L4 / L5 | Toggle floating / fullscreen |
| R4 / R5 | Screenshot region / clipboard history |
| Power (short press) | Power menu (Sleep / Restart / Power Off / Game Mode / Logout) |
| Power (long hold) | Hardware force-off through the embedded controller |
| `SUPER + Return` | Foot terminal |
| `SUPER + D` | Rofi launcher |
| `SUPER + A` | Rofi window switcher |
| `SUPER + Tab` | Overview (same as the bottom-edge swipe) |
| `SUPER + W` / `SUPER + SHIFT + W` | Steam Big Picture |
| `SUPER + E` | Dolphin |
| `SUPER + SHIFT + K` / `SUPER + CTRL + K` | On-screen keyboard |
| `SUPER + SHIFT + O` | Deck Controls |
| `SUPER + SHIFT + I` | Display sleep timer (Rofi) |
| `SUPER + ALT + R` | Lock / unlock accelerometer auto-rotation |
| `SUPER + ALT + B` | Waybar module menu (toggle modules, reset defaults) |
| `SUPER + SHIFT + Escape` | Return to Steam Game Mode |
| `SUPER + SHIFT + Q` | Power menu |
| `SUPER + /` | Keybind cheat sheet |

The remaining binds are the shared Axyl set from
`skel/.config/hypr/conf/keybinds.lua`. The Deck profile removes the stock
`SUPER + W` browser bind (Brave may be absent) and the stock `SUPER + L` lock
bind (see below).

**Steam** is not required for the Deck controls: `axyl-deck-input` reads the
controller directly. Steam still runs silently in the background; open Big
Picture with `SUPER + W` when you want the gamepad UI.

### Controller bridge

Steam Input injects keyboard and mouse events through XTest. XTest only reaches
X11 clients, so the D-pad, sticks and trackpads do nothing in native Wayland
windows. `axyl-deck-input` reads the controller's HID reports and injects real
keyboard and mouse events through `uinput`, which every Wayland client receives.

| Deck input | Desktop action |
|---|---|
| D-pad | Arrow keys |
| Left stick, right stick | Arrow keys |
| Left / right trackpad | Pointer motion |
| Trackpad press | Left click |
| A | `Enter` |
| B | `Escape` |
| X | Toggle the on-screen keyboard |
| Y | Open Axyl Deck |
| L1 / R1 | Previous / next workspace |
| L2 / R2 | Right / left mouse click |
| View | Window switcher |
| Menu | App launcher |
| Steam | Steam Big Picture |
| Quick Access | Deck Controls |
| L4 / L5 | Toggle floating / fullscreen |
| R4 / R5 | Screenshot region / clipboard history |

```bash
axyl-deck-input --check     # controller, /dev/uinput and session state
```

The bridge starts on `hyprland.start`, exits when the session ends, and logs to
`~/.local/state/axyl-deck/input.log`. The touchscreen keeps its own rotation
(`input.touchdevice.transform = 3`) and needs no bridge mapping.

Steam Input may still deliver its desktop-layout events to XWayland windows, so a
button that Steam also binds can arrive twice in an X11 app such as the Steam
client. Wayland windows, the compositor, Rofi and Waybar see only the bridge.

### On-screen keyboard

`squeekboard` only raises itself for a client that announces `text-input-v3`, and
Rofi never does, so `axyl-osk` toggles it through its D-Bus API
(`sm.puri.OSK0` / `SetVisible`). Inside the session it uses the pam_systemd user
bus; outside the session it recovers the bus address from the compositor.

The SteamOS `squeekboard` package ships the binary without layout data, so the
installer copies a vendored `us.yaml` to
`~/.local/share/squeekboard/keyboards/us.yaml`. Without it the keyboard is blank.

The `KB` pill in Waybar taps through to `axyl-osk toggle`. Touch input is rotated
to match the panel, so taps land where you put your finger; the same transform
also makes every other on-screen target reachable with the touchscreen.

### Waybar modules

`SUPER + ALT + B` opens a Rofi menu (with a keyboard, docked or via the
controller bridge) listing every Waybar module: existing compact modules plus
optional extras — power meter, temperatures & fan, GPU usage, disk usage,
Bluetooth, keyboard layout, resize mode, window title, media player and pending
pacman updates. Optional modules are off by default and unavailable ones are
marked in the menu; toggling regenerates the bar immediately and `↺ Reset to
defaults` restores the Deck defaults. Selections are saved per profile in
`~/.config/waybar/modules.json` and survive theme switches.

On the Deck the power meter (`waybar-power`) cannot read RAPL package energy
because `/sys/class/powercap/intel-rapl:0/energy_uj` is root-only; it falls back
to the battery rail and includes GPU hwmon power in the tooltip. No privileged
udev rule is installed. The sensors, GPU and update helpers are
`~/.local/bin/waybar-{sensors,gpu,updates}`; each supports `--available` and
prints a JSON line for Waybar.

### Touch gestures

Gestures come from the [hyprgrass](https://github.com/horriblename/hyprgrass)
plugin; the overview is [hymission](https://github.com/gfhdhytghd/hymission).
Both are compiled for the exact Hyprland build, so `install.sh` builds them and
the boot repair rebuilds them after a SteamOS update.

| Gesture | Action |
|---|---|
| One finger, swipe up from the bottom edge | Overview (Mission Control style); `SUPER + Tab` does the same |
| Tap a window in the overview | Focus it and close the overview; tapping empty space just closes it |
| One finger, swipe inward from the left / right edge | Previous / next workspace; Hyprland's native touch swipe follows the finger 1:1 |
| Two-finger tap | On-screen keyboard |
| Two fingers, press and hold, then drag | Grab the window under the fingers and move it; drag it to a left/right edge to move it to the next workspace |
| Three fingers, swipe left / right | Rofi window switcher |
| Three fingers, swipe down | Close the focused window |
| Three-finger tap | Region screenshot |

Gestures are on by default and can be switched off, or made more or less
sensitive, in **Deck Controls** (`axyl-switch controls`):

```bash
axyl-deck-gesture status          # state, plugins, current ABI
axyl-deck-gesture off             # disable every touch gesture
axyl-deck-gesture on              # enable them again
axyl-deck-gesture sensitivity 7   # 1 (long swipes) .. 10 (short swipes)
axyl-deck-gesture overview        # open the overview (also the Rofi fallback)
```

While a fullscreen window is focused the gesture bindings are removed and the
native touch swipe is switched off, so a fullscreen game or video keeps every
touch. `axyl-deck-gesture-watch` follows the focused window and reloads the
config when fullscreen is entered or left. It also does the window drag itself:
hyprgrass only warps the pointer to the fingers, because Hyprland's mouse drag
would otherwise pick the window under the pointer, which on a touchscreen is
wherever the last touch left it. The state lives in
`~/.local/state/axyl-deck/{gestures,gesture-sensitivity}`; the watcher tracks
the fullscreen marker in the same directory.

If the plugins are missing or no longer match Hyprland (for example after an
update the repair did not reach), the session keeps working: the native
left/right edge swipe still changes workspaces, the bottom-edge swipe opens the
Rofi window list when only `hymission` is gone, and every keybinding stays. The
remaining hyprgrass gestures simply do nothing until the plugins are rebuilt:

```bash
sudo axyl-deck-gesture-plugins build    # also installs the build dependencies
axyl-deck-gesture-plugins status        # build state without changing anything
```

The `hyprland` package ships the compiler headers, so the build uses them
directly when they belong to the running commit; `hyprpm update` is only a
fallback. SteamOS deletes the developer files of many packages from its base
image while keeping the package database, so `gtk4`, `glib2` or `libdrm` can be
"installed" with no `.pc` file or headers; the builder walks the pkg-config
closure of the two builds and reinstalls the same version of whatever package
owns a missing module. Nothing is upgraded. `hyprgrass` is taken from the
release tag for the running Hyprland (`hl-0.56.0` on this SteamOS) when the
upstream pin table has no entry for the distribution's commit. Both plugins are
compiled into `~/.local/share/axyl-deck/plugins/`.

The overview is rendered inside the compositor rather than by a client surface,
so Hyprland hands a finger to the window underneath and upstream hymission has
no tap handling. The builder applies `steamdeck/gestures/hymission-touch-tap.patch`,
which claims fingers that do not start in the workspace-swipe edge band and
focuses the preview under a tap. If the patch stops applying to a newer
release the build still succeeds and only taps in the overview are lost.

`hyprgrass` is patched as well. Hyprland ends its native edge workspace swipe
on the touch-up event, but upstream hyprgrass cancels that event whenever it
has no window surface to send a cancel to — which is the normal case for a
swipe that starts in the screen-edge gap. The swipe then stays "in progress"
for ever: its view freezes where the finger let go and every later edge swipe
is ignored until the session restarts. `steamdeck/gestures/hyprgrass-swipe-up.patch`
lets the up through while a native swipe is active; multi-finger gestures keep
their cancel behaviour.

Nothing is installed into `/usr`; the plugin `.so` files and their ABI stamp
survive a SteamOS update so the repair can compare and rebuild them.

Note that the three-finger gestures are claimed before the application sees
them — that is why window drag uses **two** fingers instead of a long press on
one finger, which would fight text selection in the app. If you prefer the
application's own three-finger gestures, switch gestures off.

### Auto-rotation

The Deck's accelerometer is read straight from the controller's HID report —
SteamOS exposes no IIO sensor for it — and the panel follows the device through
all four orientations, touchscreen included.

- Unlocked on every login, so the screen rotates as soon as the Deck is turned.
- The daemon arms the controller's IMU itself and re-arms it after two seconds
  of zeroed samples, so rotation keeps working when the Steam client starts
  after the session and resets the controller's sensor settings.
- `SUPER + ALT + R`, or clicking the rotate icon in Waybar, locks the current
  orientation and unlocks it again. The icon turns yellow while locked.
- Entering portrait needs a 65° turn and returning to landscape needs 55°, so a
  slight tilt does not flip the screen.
- A face-down or perfectly level Deck holds the last orientation instead of
  guessing.
- Rotation is **not** inhibited by fullscreen windows; lock it before a game or
  a video.

`~/.config/hypr/scripts/auto-rotate` (`daemon`, `toggle`, `status`, `test`,
`debug`) does the work. The lock and orientation live in `$XDG_RUNTIME_DIR`;
the log is `~/.local/state/axyl-deck/rotate.log`. Verified on the LCD Deck — if
the controller never exposes the state report, `status` says so and the panel
simply stays in landscape.

### Lock screen is disabled

`hyprlock` is a fullscreen window and `squeekboard` is a layer surface, so the
on-screen keyboard cannot be drawn above the lock screen. On a Deck with no
hardware keyboard that would be a lockout. `SUPER + L` therefore shows a
notification instead of locking. Short-press the power button and choose
**Sleep**, or attach a keyboard and run `hyprlock` manually if you want to lock.

---

## Hardware controls

`axyl-deck` wraps Valve's `steamosctl`, `brightnessctl` and `wpctl`:

```bash
axyl-deck status            # battery, brightness, volume, TDP, governor, fan
axyl-deck tdp 10            # TDP limit in watts (3-15 W on the LCD Deck)
axyl-deck profile max       # eco | balanced | max (TDP + governor + fan)
axyl-deck brightness up
axyl-deck volume mute
axyl-deck governor performance
axyl-deck fan bios
axyl-deck files             # open Dolphin
axyl-deck screenshot region
```

On the LCD Deck only TDP, CPU governor and fan control are exposed through
`steamosctl`; the performance/GPU profile interfaces are unavailable.

---

## Updates, space and rollback

- **SteamOS updates** rewrite `/usr`. The `axyl-deck-repair.service` boot unit
  reinstalls the packages before SDDM starts, and the **Axyl Deck** desktop icon
  (`axyl-deck-launch`, or **Repair** in the app) is the fallback. The session
  entry and search paths live in `/var/lib/axyl-deck/share/wayland-sessions` and
  `/etc`, so the update cannot remove them. User configuration under `~/.config`
  is untouched. A kernel bump also invalidates the patched Wi-Fi driver; the
  repair rebuilds it, and `repair.sh` drops the blacklist first so the internal
  card keeps working in the meantime.
- **pacman cache:** packages are downloaded to
  `~/.local/share/axyl-deck/pkgcache` and kept so a later repair can reuse them;
  delete that directory by hand to reclaim the space. The SteamOS database lives
  in `/usr/lib/holo/pacmandb`; the installer syncs it and reinitializes the
  keyring only when a SteamOS update has reset them, and never upgrades existing
  packages.
- **Uninstall** (packages are kept, since other sessions may use them):

  ```bash
  cd steamdeck
  ./uninstall.sh              # remove session entry, commands, app icon
  ./uninstall.sh --purge      # also remove the user config
  ```

  The uninstaller stops `axyl-powerd` before removing its files and takes the
  **Axyl Deck** entry back out of the Steam library. With Steam running it cannot
  write `shortcuts.vdf`, so it prints the Steam UI path instead
  (Library → Axyl Deck → Manage → Remove non-Steam game). Backups under
  `~/.local/state/axyl-deck/backup-*` and `steam-backup-*` are never deleted.

---

## Files

```
steamdeck/
  install.sh                          package + session + user install
  uninstall.sh                        reversible removal
  bin/axyl-switch                     GTK3 app and session-switch CLI
  bin/axyl-deck-steam                 Game Mode entry point for the Steam shortcut
  bin/axyl-deck-steam-library         add/remove/status for the Steam library entry
  bin/axyl-deck-launch                desktop icon: verify, auto-repair, open app
  bin/axyl-hyprland-session           SDDM session wrapper and environment
  bin/axyl-deck                       TDP/governor/fan/brightness/volume CLI
  bin/axyl-osk                        squeekboard/wvkbd toggle
  bin/axyl-powerd                     Deck power-key daemon (short press menu)
  bin/axyl-deck-input                 Deck controller to uinput bridge
  bin/axyl-deck-gesture               touch gesture actions + state
  bin/axyl-deck-gesture-watch         fullscreen/workspace gesture watcher
  bin/axyl-deck-gesture-plugins       build hyprgrass + hymission for this Hyprland
  bin/axyl-wifi                       patched rtw88 driver for USB dongles
  wifi/rtw88-rfe7.patch               RFE type 7 support for rtw8821c
  wifi/rtw88.conf                     modprobe blacklist for in-kernel rtw88
  config/hypr/conf/device.lua         Deck monitor, input, binds, Steam autostart
  config/hypr/scripts/auto-rotate     accelerometer auto-rotation daemon
  config/rofi/config.rasi             touch-friendly launcher
  config/rofi/powermenu.sh            six-action Deck power menu
  config/foot/foot.ini                compact terminal
  system/wayland-sessions/axyl-hyprland.desktop
  system/applications/axyl-switch.desktop
  system/axyl-deck.svg
  system/grid/axyl-deck.png          Steam header art (460x215)
  system/grid/axyl-deckp.png         Steam Game Mode capsule (600x900)
  system/grid/axyl-deck-hero.png     Steam game page hero (3840x1240)
  system/grid/axyl-deck-logo.png     Steam game page logo (1280x400, transparent)
  system/grid/axyl-deck-icon.png     Shortcut icon used by the game page (256x256)
  share/squeekboard/us.yaml           vendored layout for squeekboard
```

Runtime state lives in `~/.local/state/axyl-deck/`:

| File | Purpose |
|---|---|
| `switch.log` | every switch and `steamosctl` call |
| `session.log` | Hyprland session output |
| `keyboard.log` | on-screen keyboard events |
| `power.log` | power-key presses and menu actions |
| `power.lock` | PID of the running power-key daemon |
| `gestures` | `on` or `off`; the gesture state the app and the session share |
| `gesture-sensitivity` | gesture sensitivity, `1` (low) .. `10` (high) |
| `drag` | present while a two-finger window drag is in progress |
| `fullscreen` | present while a fullscreen window is focused; the config registers no gesture binds then |
| `gestures.log` | gesture actions, skipped gestures and drag-to-edge moves |
| `rotate.log` | orientation changes, applied transforms and rotation-lock toggles |
| `steam.log` | Game Mode launches and Steam library changes |
| `steam-appid` | the library id Steam assigned to the Axyl Deck entry |
| `steam-backup-*-shortcuts.vdf` | the five most recent `shortcuts.vdf` backups |
| `gesture-build.log` | latest `axyl-deck-gesture-plugins` build output |
| `launcher.log` | desktop-icon checks and repairs |
| `packages-before.txt` | package set at install time |
| `tree/` | staged copy used by **Repair** |
| `backup-*` | timestamped user-file backups |
