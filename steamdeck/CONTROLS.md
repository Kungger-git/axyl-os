# Axyl Deck — visual guide

A picture-first guide to the buttons you tap on the Deck and what they do.
Everything here runs inside the **Axyl Hyprland** session, reached either from
the **Axyl Deck** tile in the Steam library or from the app; nothing changes
Game Mode or KDE.

![The Axyl Deck app](assets/axyl-deck-app.svg)

---

## 0. From Game Mode

**Library → Axyl Deck → Play.** The tile uses the Axyl capsule art; its game
page uses the matching hero, logo and icon, and Play switches to the Hyprland
desktop the same way **Switch to Desktop** does. It is added at install time and
put back by every repair.

| Where | How |
|---|---|
| Game Mode | Library, then the **Axyl Deck** tile |
| Big Picture inside the desktop | Same tile; it closes Steam and leaves you on the desktop |
| Terminal | `axyl-deck-steam-library status` (0 = present, 1 = missing, 3 = Steam running) |

---

## 1. Open the Axyl Deck app

Four ways, all equivalent:

| Where | How |
|---|---|
| Waybar | Tap **Axyl** in the top-right of the bar |
| Launcher | `SUPER + D`, then type **Axyl Deck** |
| Desktop | Double-tap the **Axyl Deck** icon |
| Terminal | `axyl-switch` |

The app is a floating window, so it never tiles over your work.

---

## 2. The app buttons

![Axyl Deck app buttons](assets/axyl-deck-app.svg)

The **top button changes with the session**:

- In Hyprland it reads **Return to Steam Game Mode**.
- In Game Mode or KDE it reads **Switch to Axyl Hyprland**.

| # | Button | What it does |
|---|---|---|
| 1 | **Return to Steam Game Mode** / **Switch to Axyl Hyprland** | One-shot session switch. Closes Steam and open apps. A reboot still returns to Game Mode. |
| 2 | **Return to KDE Desktop** | Switches to the stock KDE Plasma session. Only shown while in Hyprland. |
| 3 | **Steam Big Picture** | Opens Steam in Big Picture mode. |
| 4 | **Terminal** | Opens Foot. |
| 5 | **On-Screen Keyboard** | Shows or hides the squeekboard keyboard. |
| 6 | **Deck Controls** | Opens TDP, brightness, volume, governor and fan controls. |
| 7 | **Files** | Opens Dolphin. |
| 8 | **Setup / Repair** | Re-applies packages, the session entry and config. Asks for admin approval. Use after a SteamOS update. |
| 9 | **Logs** | Shows the switch, session and power-key logs. |

The status line above the buttons names the current session and says whether
Hyprland is ready.

---

## 3. The Waybar

![Waybar modules](assets/waybar.svg)

| # | Module | Tap action |
|---|---|---|
| 1 | Workspace **1** | Switch to that workspace |
| 2 | **20:19** (clock) | Hover for the date |
| 3 | **Axyl** | Open the Axyl Deck app |
| 4 | **KB** | Toggle the on-screen keyboard |
| 5 | **B 38%** | Brightness readout |
| 6 | **V 44%** | Volume readout |
| 7 | **W kungger** | Network readout (hover for IP and signal) |
| 8 | **80%** | Battery readout (hover for time left) |
| 9 | Tray | App icons |

Only **Axyl** and **KB** are buttons. Brightness, volume, network and battery are
readouts; change them from the **Deck Controls** window or the hardware keys.

The bar is drawn by `~/.config/theme/render.py` from the active design: the
module set stays compact for 1280x800, while its position, margins, rounding and
colours follow the selected theme (so `violet`, for example, docks it at the
bottom).

`SUPER + ALT + B` (keyboard required) opens the **Waybar modules** menu, a
checklist of every module. The defaults above stay on; optional extras — power
meter, temperatures & fan, GPU, disk, Bluetooth, keyboard layout, resize mode,
window title, media player and pending updates — start off and can be toggled
individually. `↺ Reset to defaults` restores the compact set. Choices are saved
in `~/.config/waybar/modules.json` and persist across theme switches. On the
Deck the power meter uses the battery rail (RAPL energy is root-only) and shows
GPU power in its tooltip; unavailable helpers are marked in the menu.

---

## 4. Switching sessions

![Session flow](assets/session-flow.svg)

- **Game Mode is the default.** `DefaultLoginMode` is never changed.
- **Switch to Hyprland:** the **Axyl Deck** tile in the Steam library, the app
  button, or `axyl-switch hyprland`.
- **Return to Game Mode:** app button, `axyl-switch game`, `SUPER + SHIFT + Escape`,
  or a reboot.
- **KDE** stays available through **Return to KDE Desktop** (or `axyl-switch kde`).

The switch is one-shot: a crash or power cycle always lands in Game Mode.

---

## 5. Physical controls

![Steam Deck controls](assets/deck-controls.svg)

| # | Control | What it does |
|---|---|---|
| 1 | Touchscreen | Pointer and taps (mapped to the internal panel) |
| 2 | Left trackpad | Pointer; press to click |
| 3 | Right trackpad | Pointer; press to click |
| 4 | Left stick | Arrow keys: navigate |
| 5 | Right stick | Arrow keys: navigate |
| 6 | D-pad | Arrow keys: navigate |
| 7 | A / B / X / Y | Enter / Escape / on-screen keyboard / Axyl Deck app |
| 8 | L1 / R1 | Previous / next workspace |
| 9 | L2 / R2 | Right / left mouse click |
| 10 | View / Menu | Window switcher / app launcher |
| 11 | Steam / Quick Access | Steam Big Picture / Deck Controls |
| 12 | Power | **Short press:** the power menu. **Long hold:** hardware force-off. |
| 13 | Volume / Ports | Hardware volume, dock and headphones |
| — | L4 / L5 | Toggle floating / toggle fullscreen |
| — | R4 / R5 | Screenshot region / clipboard history |
| — | Touchscreen, bottom edge | Swipe up: overview. Two-finger tap: on-screen keyboard |
| — | Touchscreen, overview | Tap a window to focus it and close the overview |
| — | Touchscreen, left / right edge | Swipe inward: previous / next workspace |
| — | Touchscreen, two fingers | Press and hold: lift the window and drag it; drag it to a left/right edge to move it to that workspace |
| — | Touchscreen, three fingers | Left / right: window switcher. Down: close. Tap: screenshot |

The back paddles are on the rear of the Deck, so the picture does not badge
them. Steam may also act on the Steam and Quick Access buttons because it reads
the same controller; the actions above are the only ones Axyl adds.

The session starts `axyl-deck-input`, which reads the controller's HID stream and
injects real keyboard and mouse events through `uinput`. Wayland clients, Hyprland
itself, Rofi and Waybar all receive them, so no Steam Input layout has to be
applied by hand. Steam still runs silently in the background for Big Picture and
the games library. The on-screen keyboard is the reliable way to type.

---

## 6. Power menu and controller input

### A short press on the power button

![Power menu](assets/power-menu.svg)

Only the **Axyl Hyprland** session takes over the power button. Press it briefly
and the themed menu appears:

| Entry | What it does |
|---|---|
| **Sleep** | Suspends the Deck (`systemctl suspend`). The power button wakes it. |
| **Restart** | Reboots (`systemctl reboot`). |
| **Power Off** | Shuts down (`systemctl poweroff`). |
| **Return to Game Mode** | Runs `axyl-switch game --yes`. |
| **Logout** | Ends the Hyprland session and returns to the greeter. |
| **Cancel** | Closes the menu without doing anything. |

A **long hold** is not intercepted: the embedded controller forces the Deck off
exactly as before. Waking the Deck with the power button does not reopen the
menu.

The same menu is on `SUPER + SHIFT + Q`. Game Mode and KDE keep their own power
behavior because the daemon only runs inside the Hyprland session.

### Controller bridge

Steam Input turns the Deck into keyboard and mouse events through XTest. XTest
only reaches X11 clients, so the D-pad, sticks and trackpads do nothing in native
Wayland windows. `axyl-deck-input` closes that gap: it reads the same controller
HID reports and injects real keyboard and mouse events through `uinput`, which
every Wayland client receives.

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

The bridge starts on `hyprland.start` and exits when the session ends, so Game
Mode and KDE are untouched. Its log is
`~/.local/state/axyl-deck/input.log`.

---

## 7. Quick answers

- **Where is the Game Mode entry?** Steam → Library → **Axyl Deck**. If it is
  gone, **Setup / Repair** (or the next boot repair) puts it back.

| I want to… | Do this |
|---|---|
| Sleep, restart or power off | Short-press the power button, then pick an entry |
| Leave Hyprland and play a game | **Return to Steam Game Mode**, or `SUPER + SHIFT + Escape` |
| Go back to KDE | **Return to KDE Desktop** |
| Open a terminal | **Terminal**, or `SUPER + Return` |
| Launch an app | **Menu**, or `SUPER + D` (Rofi) |
| Switch between open windows | **View** (window switcher) |
| Change the desktop look | `SUPER + SHIFT + T` (four designs, previewed live) |
| Type without a keyboard | **KB** in Waybar, or `SUPER + SHIFT + K` |
| See every open window at once | Swipe up from the bottom edge, or `SUPER + Tab` |
| Close the window you are using | Three-finger swipe down on the touchscreen |
| Move a window to the next workspace | Two-finger hold, then drag it to the left / right edge |
| Turn touch gestures off | **Deck Controls** → **Touch gestures** |
| Use only the Deck buttons | The controller bridge handles them automatically (section 6) |
| Take a screenshot | **R4**, or `SUPER + SHIFT + C` |
| Change TDP / fan / brightness | **Quick Access**, or the **Deck Controls** app button |
| Keep the screen from turning off | `SUPER + SHIFT + I`, then **Never** |
| Fix things after a SteamOS update | **Setup / Repair** |
| See what went wrong | **Logs** |

---

## 8. If something goes wrong

- **Stuck in Hyprland:** press `SUPER + SHIFT + Escape`, or short-press the power
  button and choose **Power Off** or **Return to Game Mode**. Hold the power
  button only if the session is completely frozen; the hardware force-off still
  works. A reboot returns to Game Mode.
- **Power button still suspends instead of showing the menu:** the daemon is not
  listening. Run `axyl-powerd --check` and read
  `~/.local/state/axyl-deck/power.log`. Re-run **Setup / Repair** if the daemon
  is missing.
- **Power menu opens by itself after waking:** the wake press was not detected as
  a resume. Check the log for `short press`; re-run **Setup / Repair** so the
  current `axyl-powerd` is installed.
- **Session missing after a SteamOS update:** open **Axyl Deck** → **Setup / Repair**,
  or run `steamdeck/install.sh --repair`.
- **On-screen keyboard blank:** the layout file is missing; re-run **Setup / Repair**.
- **Taps land away from your finger:** the touchscreen rotation was lost. Re-run
  **Setup / Repair**; `device.lua` must keep `input.touchdevice.transform = 3`.
- **Deck buttons do nothing:** the controller bridge is not running. Run
  `axyl-deck-input --check` and read `~/.local/state/axyl-deck/input.log`; re-run
  **Setup / Repair** if it is missing.
- **Touch gestures do nothing (or open the Rofi list instead of the overview):**
  the plugins are missing or were built for an older Hyprland. Run
  `axyl-deck-gesture status`, then `sudo axyl-deck-gesture-plugins build` or
  **Setup / Repair**, and start a new session.
- **Lock screen:** intentionally disabled. `SUPER + L` explains why; use the
  power menu → **Sleep** instead.

---

## 9. Keyboard shortcuts

These need a keyboard (docked, Bluetooth, or the controller bridge). They are the
shared Axyl binds plus the three Deck desktop targets.

| Keys | Action |
|---|---|
| `SUPER + Return` | Foot terminal |
| `SUPER + D` | Rofi launcher |
| `SUPER + A` | Window switcher |
| `SUPER + Tab` | Overview (same as the bottom-edge swipe) |
| `SUPER + W` | Steam Big Picture |
| `SUPER + E` | Dolphin |
| `SUPER + Q` | Close window |
| `SUPER + SHIFT + K` | On-screen keyboard |
| `SUPER + SHIFT + O` | Deck Controls |
| `SUPER + ALT + R` | Lock / unlock auto-rotation |
| `SUPER + ALT + B` | Waybar module menu (toggle modules, reset defaults) |
| `SUPER + SHIFT + Z` | Axyl Deck app |
| `SUPER + Page_Up` / `SUPER + Page_Down` | Previous / next workspace |
| `SUPER + SHIFT + Escape` | Return to Game Mode |
| `SUPER + SHIFT + Q` | Power menu |
| `SUPER + /` | Keybind cheat sheet |
| `SUPER + 1…0` | Workspaces |
| `SUPER + F` | Fullscreen |
| `SUPER + V` | Toggle floating |

The full set is in `skel/.config/hypr/conf/keybinds.lua`.
