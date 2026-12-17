#!/usr/bin/env python3
"""Render the opencode-dark palette into every app config.

Source of truth : ~/.config/theme/palette.json
Generated files  : ~/.config/hypr/conf/palette.lua
                   ~/.config/hypr/hyprlock.conf
                   ~/.config/kitty/colors.conf
                   ~/.config/foot/colors.ini
                   ~/.config/mako/config
                   ~/.config/fastfetch/config.jsonc
                   ~/.config/hypr/conf/design.lua
                   ~/.config/waybar/{config,style.css}
                   ~/.config/rofi/style.rasi
                   ~/.config/rofi/powermenu.rasi
                   ~/.config/starship.toml
                   ~/.config/nvim/colors/opencode.lua
                   managed [color] block inside ~/.config/cava/config
                   ~/.config/kdeglobals                     (Qt/KDE apps, e.g. Dolphin)
                   ~/.local/share/color-schemes/opencode.colors
                   ~/.config/qt6ct/colors/opencode.conf      (Qt6 palette)
                   ~/.config/gtk-3.0/{settings.ini,gtk.css}  (GTK3 apps)
                   ~/.config/gtk-4.0/{settings.ini,gtk.css}  (GTK4/libadwaita apps)

Usage: render.py [--reload]
        --reload          also pokes running apps (hyprctl reload, kitty/waybar signals)
        --waybar-list     tab-separated module list for ~/.config/rofi/waybar.sh
        --waybar-toggle ID
                          toggle a module for the current profile and reload Waybar
        --waybar-reset    restore the current profile's default Waybar modules

Waybar selection is persisted per render scope in ~/.config/waybar/modules.json
so switching themes or designs never changes which modules are visible.

Environment
        AXYL_RENDER_SCOPE=hypr   skip KDE/Qt/GTK/gsettings outputs (SteamOS Deck)
        AXYL_FONT_MONO=<family>  override the monospace family
        AXYL_FONT_ICON=<family>  override the icon family
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

CONFIG = Path.home() / ".config"
THEME = CONFIG / "theme"
PALETTE = THEME / "palette.json"

# "all" writes every app including KDE/Qt/GTK. "hypr" is for sessions that must
# not restyle another desktop (SteamOS KDE) -- it only writes Wayland-side files.
# The environment wins; otherwise ~/.config/theme/scope is used, because a
# manual run on a shared home must not repaint the other desktop.
def _scope() -> str:
    value = os.environ.get("AXYL_RENDER_SCOPE")
    if value:
        return value
    try:
        return (THEME / "scope").read_text(encoding="utf-8").strip() or "all"
    except OSError:
        return "all"


SCOPE = _scope()

DEFAULT_LAYOUT = {
    "bar_style": "flat",
    "bar_position": "top",
    "bar_height": 30,
    "bar_margin": 0,
    "bar_radius": 0,
    "rounding": 8,
    "gaps_in": 6,
    "gaps_out": 8,
    "border_size": 1,
    "shadow": True,
    "shadow_range": 6,
    "shadow_power": 2,
    "blur": True,
    "blur_size": 4,
    "blur_passes": 1,
    "blur_vibrancy": 0.1,
    "rofi_radius": 10,
    "rofi_width": 560,
}


def layout_of(palette: dict) -> dict:
    layout = dict(DEFAULT_LAYOUT)
    layout.update(palette.get("layout") or {})
    return layout


FONT_MONO = os.environ.get("AXYL_FONT_MONO", "JetBrainsMono Nerd Font")
FONT_ICON = os.environ.get("AXYL_FONT_ICON", "Symbols Nerd Font")

CAVA_BEGIN = "# >>> opencode theme (generated) >>>"
CAVA_END = "# <<< opencode theme (generated) <<<"

ORDER = [
    "bg", "bg_panel", "bg_elem", "overlay", "border", "scrollbar",
    "fg", "fg_muted", "accent", "secondary", "accent_alt",
    "red", "green", "yellow", "orange", "cyan",
]


def hex_to_rgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def rgba(value: str, alpha: float) -> str:
    r, g, b = hex_to_rgb(value)
    return f"rgba({r}, {g}, {b}, {alpha:g})"


def build_tokens(p: dict, layout: dict | None = None) -> dict:
    layout = layout if layout is not None else layout_of(p)
    t = {k: v for k, v in p.items() if isinstance(v, str)}
    for key, value in list(t.items()):
        t["nh_" + key] = value.lstrip("#")  # no-hash form for rgba(...) colour types
        # Pango markup inside hyprlock.conf cannot use #rrggbb: Hyprland treats
        # '#' as a comment and truncates the value.
        if re.fullmatch(r"#[0-9a-fA-F]{6}", value):
            t["rgb_" + key] = "rgb(%d, %d, %d)" % hex_to_rgb(value)
    t["bg_rgba"] = rgba(p["bg"], 0.92)
    t["bg_panel_rgba"] = rgba(p["bg_panel"], 0.95)
    t["accent_rgba"] = rgba(p["accent"], 0.55)
    t["font_mono"] = FONT_MONO
    t["font_icon"] = FONT_ICON
    for k, v in p["bright"].items():
        t[f"b_{k}"] = v
        t[f"nh_b_{k}"] = v.lstrip("#")
    for k, v in layout.items():
        t["lay_" + k] = str(v).lower() if isinstance(v, bool) else str(v)
    t["rofi_elem_radius"] = max(int(layout["rofi_radius"]) - 6, 2)
    t["rofi_radius"] = str(layout["rofi_radius"])
    t["rofi_width"] = str(layout["rofi_width"])
    return t


def fill(text: str, tokens: dict) -> str:
    for key, value in tokens.items():
        text = text.replace("{{%s}}" % key, str(value))
    return text


def write(path: Path, body: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body if body.endswith("\n") else body + "\n")


# ---------------------------------------------------------------- Hyprland ---
def write_hypr_palette(p: dict) -> None:
    lines = [
        "-- GENERATED by ~/.config/theme/render.py -- do not edit by hand.",
        "-- Source of truth: ~/.config/theme/palette.json",
        "return {",
    ]
    for key in ORDER:
        lines.append('  %-10s = "%s",' % (key, p[key].lstrip("#")))
    lines.append("}")
    write(CONFIG / "hypr/conf/palette.lua", "\n".join(lines))


def write_hypr_design(layout: dict) -> None:
    flag = lambda value: "true" if value else "false"
    lines = [
        "-- GENERATED by ~/.config/theme/render.py -- do not edit by hand.",
        "-- Source of truth: ~/.config/theme/palette.json (layout block)",
        "return {",
        "  gaps_in        = %d," % layout["gaps_in"],
        "  gaps_out       = %d," % layout["gaps_out"],
        "  border_size    = %d," % layout["border_size"],
        "  rounding       = %d," % layout["rounding"],
        "  shadow         = %s," % flag(layout["shadow"]),
        "  shadow_range   = %d," % layout["shadow_range"],
        "  shadow_power   = %d," % layout["shadow_power"],
        "  blur           = %s," % flag(layout["blur"]),
        "  blur_size      = %d," % layout["blur_size"],
        "  blur_passes    = %d," % layout["blur_passes"],
        "  blur_vibrancy  = %s," % layout["blur_vibrancy"],
        '  bar_style      = "%s",' % layout["bar_style"],
        '  bar_position   = "%s",' % layout["bar_position"],
        "  bar_height     = %d," % layout["bar_height"],
        "}",
    ]
    write(CONFIG / "hypr/conf/design.lua", "\n".join(lines))


HYPRLOCK = """
# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

general {
    hide_cursor        = true
    ignore_empty_input = true
}

background {
    monitor       = 
    path          = screenshot
    blur_passes   = 3
    blur_size     = 6
    noise         = 0.0
    contrast      = 1.0
    brightness    = 0.55
    vibrancy      = 0.2
    color         = rgba({{nh_bg}}ff)
}

input-field {
    monitor             = 
    size                = 320, 52
    outline_thickness   = 2
    dots_size           = 0.22
    dots_spacing        = 0.25
    dots_center         = true
    rounding            = 10
    outer_color         = rgba({{nh_accent}}ff)
    inner_color         = rgba({{nh_bg}}ff)
    font_color          = rgba({{nh_fg}}ff)
    check_color         = rgba({{nh_yellow}}ff)
    fail_color          = rgba({{nh_red}}ff)
    capslock_color      = rgba({{nh_orange}}ff)
    placeholder_text    = <span foreground="{{rgb_fg_muted}}">Password&hellip;</span>
    fail_text           = <span foreground="{{rgb_red}}">$FAIL ($ATTEMPTS)</span>
    fade_on_empty       = false
}

label {
    monitor     = 
    text        = cmd[update:1000] echo "$(date '+%H:%M')"
    color       = rgba({{nh_fg}}ff)
    font_size   = 72
    font_family = {{font_mono}}
    position    = 0, 110
    halign      = center
    valign      = center
}

label {
    monitor     = 
    text        = cmd[update:60000] echo "$(date '+%A, %d %B')"
    color       = rgba({{nh_fg_muted}}ff)
    font_size   = 16
    font_family = {{font_mono}}
    position    = 0, 55
    halign      = center
    valign      = center
}
"""


# ------------------------------------------------------------------- kitty ---
KITTY_COLORS = """
# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

background            {{bg}}
foreground            {{fg}}
cursor                {{accent}}
cursor_text_color     {{bg}}
selection_background  {{bg_elem}}
selection_foreground  {{fg}}
url_color             {{accent}}

active_border_color     {{accent}}
inactive_border_color   {{border}}
active_tab_background   {{accent}}
active_tab_foreground   {{bg}}
inactive_tab_background {{bg_panel}}
inactive_tab_foreground {{fg_muted}}
tab_bar_background      {{bg}}

# Normal
color0  {{bg_elem}}
color1  {{red}}
color2  {{green}}
color3  {{yellow}}
color4  {{secondary}}
color5  {{accent_alt}}
color6  {{cyan}}
color7  {{fg}}
# Bright
color8  {{b_black}}
color9  {{b_red}}
color10 {{b_green}}
color11 {{b_yellow}}
color12 {{b_blue}}
color13 {{b_purple}}
color14 {{b_cyan}}
color15 {{b_white}}
"""


# -------------------------------------------------------------------- foot ---
FOOT_COLORS = """
# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

[colors-dark]
alpha=1.0
background={{nh_bg}}
foreground={{nh_fg}}
cursor={{nh_accent}} {{nh_bg}}

regular0={{nh_bg_elem}}
regular1={{nh_red}}
regular2={{nh_green}}
regular3={{nh_yellow}}
regular4={{nh_secondary}}
regular5={{nh_accent_alt}}
regular6={{nh_cyan}}
regular7={{nh_fg}}

bright0={{nh_b_black}}
bright1={{nh_b_red}}
bright2={{nh_b_green}}
bright3={{nh_b_yellow}}
bright4={{nh_b_blue}}
bright5={{nh_b_purple}}
bright6={{nh_b_cyan}}
bright7={{nh_b_white}}
"""


# -------------------------------------------------------------------- mako ---
MAKO_CONFIG = """
# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

font={{font_mono}} 10
background-color={{bg_panel}}ee
text-color={{fg}}
border-color={{border}}
border-size=1
border-radius=8
padding=10
margin=8
width=340
default-timeout=5000
max-visible=3
anchor=top-right

[urgency=critical]
border-color={{red}}
default-timeout=0
"""


# --------------------------------------------------------------- fastfetch ---
FASTFETCH_CONFIG = """
// GENERATED by ~/.config/theme/render.py -- do not edit by hand.
// Source of truth: ~/.config/theme/palette.json
{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/master/doc/json_schema.json",
  "logo": {
    "type": "file",
    "source": "~/.config/fastfetch/axyl.txt",
    "padding": { "right": 2 },
    "color": { "1": "{{accent}}", "2": "{{accent_alt}}" }
  },
  "display": {
    "separator": "  ",
    "key": { "type": "both-1", "width": 13 },
    "color": {
      "keys": "{{accent}}",
      "title": "{{accent}}",
      "output": "{{fg}}",
      "separator": "{{fg_muted}}"
    }
  },
  "modules": [
    { "type": "title", "color": { "user": "{{accent}}", "at": "{{fg_muted}}", "host": "{{accent}}" } },
    "break",
    "os",
    "host",
    "kernel",
    "uptime",
    "packages",
    { "type": "wm", "key": "WM" },
    "terminal",
    "shell",
    "cpu",
    "gpu",
    "memory",
    { "type": "localip", "key": "IP", "showPrefixLen": false },
    "battery"
  ]
}
"""


# ------------------------------------------------------------------ waybar ---
WAYBAR_DEFINES = """
/* GENERATED by ~/.config/theme/render.py -- do not edit by hand. */
/* Source of truth: ~/.config/theme/palette.json (+ layout) */

@define-color bg         {{bg}};
@define-color bg_panel   {{bg_panel}};
@define-color bg_elem    {{bg_elem}};
@define-color border     {{border}};
@define-color fg         {{fg}};
@define-color fg_muted   {{fg_muted}};
@define-color accent     {{accent}};
@define-color accent_alt {{accent_alt}};
@define-color red        {{red}};
@define-color green      {{green}};
@define-color yellow     {{yellow}};
@define-color orange     {{orange}};
@define-color cyan       {{cyan}};

* {
  font-family: "{{font_mono}}", "{{font_icon}}", sans-serif;
  font-size: 12px;
  color: @fg;
  border: none;
  border-radius: 0;
  min-height: 0;
}

/* Workspaces */
#workspaces {
  padding: 0 4px;
}

#workspaces button {
  padding: 0 8px;
  margin: 0 1px;
  color: @fg_muted;
  background: transparent;
}

#workspaces button.active {
  background: @accent;
  color: @bg;
  border-radius: 999px;
}

#workspaces button:hover {
  color: @fg;
}

#workspaces button.urgent {
  color: @red;
}

#custom-logo {
  font-weight: 700;
  padding: 0 8px;
}

/* Right-hand, center and optional modules */
#clock, #cpu, #memory, #backlight, #pulseaudio, #network,
#custom-battery-internal, #custom-battery-external,
#custom-axyl, #custom-osk, #custom-rotation, #custom-battery,
#custom-power, #custom-sensors, #custom-gpu, #custom-updates,
#disk, #bluetooth, #language, #submap, #window, #mpris, #tray {
  padding: 0 8px;
}

#clock {
  font-weight: 600;
}

#cpu, #memory {
  color: @fg_muted;
}

#tray {
  padding: 0 4px;
}

#pulseaudio.muted {
  color: @fg_muted;
}

#network.disconnected {
  color: @red;
}

/* Rotation lock: yellow while auto-rotate is held */
#custom-rotation.locked {
  color: @yellow;
}

/* Battery: BAT0 = internal, BAT1 = external, Deck profile = custom/battery */
#custom-battery-internal.charging,
#custom-battery-external.charging,
#custom-battery.charging {
  color: @green;
}

#custom-battery-internal.warning,
#custom-battery-external.warning,
#custom-battery.warning {
  color: @yellow;
}

#custom-battery-internal.critical,
#custom-battery-external.critical,
#custom-battery.critical {
  color: @red;
}

/* Optional modules: power, sensors, GPU, media, peripherals */
#custom-power, #custom-sensors, #custom-gpu, #custom-updates,
#disk, #bluetooth, #language, #window, #mpris {
  color: @fg_muted;
}

#custom-power.charging {
  color: @green;
}

#custom-sensors.warning, #custom-gpu.warning {
  color: @yellow;
}

#custom-sensors.critical, #custom-gpu.critical, #custom-power.critical {
  color: @red;
}

#custom-updates.pending {
  color: @yellow;
}

#bluetooth.connected {
  color: @accent;
}

#bluetooth.disabled, #bluetooth.off, #bluetooth.no-controller {
  color: @fg_muted;
}

#mpris.paused {
  color: @fg_muted;
}

#submap {
  color: @accent;
}
"""

WAYBAR_STYLES = {
    "islands": """
/* Islands: floating pill modules on a transparent bar */
window#waybar {
  background: transparent;
}

#custom-logo, #workspaces, #clock, #cpu, #memory, #backlight, #pulseaudio,
#network, #custom-battery-internal, #custom-battery-external,
#custom-axyl, #custom-osk, #custom-battery, #custom-power,
#custom-sensors, #custom-gpu, #custom-updates, #disk, #bluetooth,
#language, #submap, #window, #mpris, #tray {
  background-color: {{bg_panel_rgba}};
  border: 1px solid @border;
  border-radius: {{lay_bar_radius}}px;
  margin: 4px 3px;
  padding: 0 10px;
  box-shadow: 0 6px 18px rgba(0, 0, 0, 0.45);
}

#custom-logo {
  background: @accent;
  color: @bg;
  padding: 0 11px;
  box-shadow: 0 0 14px {{accent_rgba}};
}

#clock {
  border-color: {{accent_rgba}};
}

#workspaces button.active {
  box-shadow: 0 0 14px {{accent_rgba}};
}
""",
    "flat": """
/* Flat: full-width surface, accent hairline, no blur */
window#waybar {
  background: linear-gradient(180deg, @bg_panel, alpha(@bg_panel, 0.86));
  border-bottom: 1px solid @border;
  box-shadow: inset 0 -1px 0 {{accent_rgba}};
}

#workspaces button.active {
  border-radius: 6px;
}
""",
    "chunky": """
/* Chunky: solid slab with an accent rule */
window#waybar {
  background: linear-gradient(180deg, shade(@bg_panel, 1.14), @bg_panel);
  border-bottom: 2px solid @accent;
  box-shadow: inset 0 2px 0 {{accent_rgba}};
}

#workspaces button {
  background: rgba(255, 255, 255, 0.04);
  border-radius: 4px;
}

#workspaces button.active {
  border-radius: 4px;
  color: @bg;
}

#clock {
  color: @accent;
}
""",
    "dock": """
/* Dock: floating glass bar at the bottom */
window#waybar {
  background: linear-gradient(180deg, alpha(@bg_panel, 0.95), alpha(@bg_panel, 0.82));
  border: 1px solid @border;
  border-radius: {{lay_bar_radius}}px;
  box-shadow: 0 10px 30px rgba(0, 0, 0, 0.55);
  padding: 0 8px;
}

#workspaces button.active {
  box-shadow: 0 0 16px {{accent_rgba}};
}
""",
}


WAYBAR_DEFAULTS = {
    "all": {
        "left": ["custom/logo", "hyprland/workspaces"],
        "center": ["clock"],
        "right": [
            "cpu", "memory", "backlight", "pulseaudio", "network",
            "custom/battery-internal", "custom/battery-external", "tray",
        ],
    },
    "hypr": {
        "left": ["hyprland/workspaces"],
        "center": ["clock"],
        "right": [
            "custom/axyl", "custom/osk", "custom/rotation", "backlight",
            "pulseaudio", "network", "custom/battery", "tray",
        ],
    },
}

# Fixed placement/order for every module a profile can show. The defaults
# above are a subset of these lists, so enabling an optional module only adds
# it to the generated module arrays and leaves the default layout untouched.
WAYBAR_ORDER = {
    "all": {
        "left": ["custom/logo", "hyprland/workspaces", "hyprland/window"],
        "center": ["clock"],
        "right": [
            "cpu", "memory",
            "custom/power", "custom/sensors", "custom/gpu", "disk",
            "bluetooth", "hyprland/language", "hyprland/submap",
            "mpris", "custom/updates",
            "backlight", "pulseaudio", "network",
            "custom/battery-internal", "custom/battery-external", "tray",
        ],
    },
    "hypr": {
        "left": ["hyprland/workspaces", "hyprland/window"],
        "center": ["clock"],
        "right": [
            "custom/axyl", "custom/osk", "custom/rotation",
            "custom/power", "custom/sensors", "custom/gpu", "disk",
            "bluetooth", "hyprland/language", "hyprland/submap",
            "mpris", "custom/updates",
            "backlight", "pulseaudio", "network", "custom/battery", "tray",
        ],
    },
}

# module id -> (rofi label, availability command or None)
WAYBAR_INFO = {
    "custom/logo": ("Axyl logo", None),
    "hyprland/workspaces": ("Workspaces", None),
    "hyprland/window": ("Window title", None),
    "clock": ("Clock", None),
    "cpu": ("CPU usage", None),
    "memory": ("Memory usage", None),
    "backlight": ("Brightness", None),
    "pulseaudio": ("Volume", None),
    "network": ("Network", None),
    "custom/battery-internal": ("Battery (internal)", None),
    "custom/battery-external": ("Battery (external)", None),
    "tray": ("System tray", None),
    "custom/axyl": ("Axyl Deck", None),
    "custom/osk": ("On-screen keyboard", None),
    "custom/rotation": ("Auto-rotation", None),
    "custom/battery": ("Battery", None),
    "custom/power": (
        "Power meter",
        ["$HOME/.local/bin/waybar-power", "--available"],
    ),
    "custom/sensors": (
        "Temperatures & fan",
        ["$HOME/.local/bin/waybar-sensors", "--available"],
    ),
    "custom/gpu": (
        "GPU usage",
        ["$HOME/.local/bin/waybar-gpu", "--available"],
    ),
    "disk": ("Disk usage", None),
    "bluetooth": ("Bluetooth", None),
    "hyprland/language": ("Keyboard layout", None),
    "hyprland/submap": ("Resize mode", None),
    "mpris": ("Media player", None),
    "custom/updates": (
        "Pending updates",
        ["$HOME/.local/bin/waybar-updates", "--available"],
    ),
}

WAYBAR_OPTIONAL_CONFIG = {
    "custom/power": {
        "exec": "$HOME/.local/bin/waybar-power",
        "return-type": "json",
        "interval": 5,
        "tooltip": True,
    },
    "custom/sensors": {
        "exec": "$HOME/.local/bin/waybar-sensors",
        "return-type": "json",
        "interval": 5,
        "tooltip": True,
    },
    "custom/gpu": {
        "exec": "$HOME/.local/bin/waybar-gpu",
        "return-type": "json",
        "interval": 5,
        "tooltip": True,
    },
    "disk": {
        "path": "/",
        "format": "\uf0a0 {percentage_used}%",
        "tooltip": True,
        "tooltip-format": "{path}: {used} / {total} ({percentage_used}%)",
        "interval": 30,
    },
    "bluetooth": {
        "format": "\uf293",
        "format-connected": "\uf293 {device_alias}",
        "format-off": "\uf294",
        "format-disabled": "\uf294",
        "format-no-controller": "\uf294",
        "tooltip": True,
        "tooltip-format": "{controller_alias} \u00b7 {status}",
        "tooltip-format-connected": "{controller_alias} \u00b7 {device_alias}",
    },
    "hyprland/language": {
        "format": "\uf11c {short}",
        "tooltip": True,
        "tooltip-format": "{long}",
    },
    "hyprland/submap": {
        "format": "{}",
        "tooltip": False,
    },
    "hyprland/window": {
        "format": "{}",
        "max-length": 36,
        "separate-outputs": True,
        "tooltip": False,
    },
    "mpris": {
        "format": "\uf001 {artist} - {title}",
        "format-paused": "\uf04c {artist} - {title}",
        "max-length": 32,
        "tooltip": True,
        "tooltip-format": "{player} \u00b7 {title} \u2014 {artist}",
        "on-click": "playerctl play-pause",
        "on-click-right": "playerctl next",
    },
    "custom/updates": {
        "exec": "$HOME/.local/bin/waybar-updates",
        "return-type": "json",
        "interval": 1800,
        "tooltip": True,
    },
}

WAYBAR_STATE = CONFIG / "waybar" / "modules.json"


def waybar_profile(compact: bool) -> str:
    return "hypr" if compact else "all"


def waybar_default_modules(compact: bool) -> set[str]:
    groups = WAYBAR_DEFAULTS[waybar_profile(compact)]
    return {module for side in ("left", "center", "right") for module in groups[side]}


def waybar_state_read() -> dict:
    try:
        data = json.loads(WAYBAR_STATE.read_text())
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def waybar_enabled(compact: bool) -> set[str]:
    value = waybar_state_read().get(waybar_profile(compact))
    if isinstance(value, list):
        return {str(item) for item in value}
    return waybar_default_modules(compact)


def waybar_menu_modules(compact: bool) -> list[str]:
    groups = WAYBAR_ORDER[waybar_profile(compact)]
    return [
        module
        for side in ("left", "center", "right")
        for module in groups[side]
        if module in WAYBAR_INFO
    ]


def waybar_state_write(compact: bool, enabled: set[str]) -> None:
    profile = waybar_profile(compact)
    data = waybar_state_read()
    order = waybar_menu_modules(compact)
    data[profile] = [module for module in order if module in enabled]
    WAYBAR_STATE.parent.mkdir(parents=True, exist_ok=True)
    WAYBAR_STATE.write_text(json.dumps(data, indent=2) + "\n")


def waybar_available(module: str) -> bool:
    command = WAYBAR_INFO.get(module, ("", None))[1]
    if not command:
        return True
    argv = [part.replace("$HOME", str(Path.home())) for part in command]
    if not Path(argv[0]).is_file():
        return False
    try:
        return subprocess.run(
            argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3
        ).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def waybar_css(tokens: dict) -> str:
    style = tokens.get("lay_bar_style", "flat")
    return WAYBAR_DEFINES + WAYBAR_STYLES.get(style, WAYBAR_STYLES["flat"])


def waybar_config(
    layout: dict, compact: bool = False, enabled: set[str] | None = None
) -> str:
    style = layout["bar_style"]
    margin = int(layout["bar_margin"])
    side = margin if style in ("islands", "dock") else 0
    top = margin if style == "islands" else 0
    bottom = margin if style == "dock" else 0
    if enabled is None:
        enabled = waybar_enabled(compact)
    config = {
        "layer": "top",
        "position": layout["bar_position"],
        "height": int(layout["bar_height"]),
        "margin-top": top,
        "margin-bottom": bottom,
        "margin-left": side,
        "margin-right": side,
        "reload_style_on_change": True,
        "modules-left": ["custom/logo", "hyprland/workspaces"],
        "modules-center": ["clock"],
        "modules-right": [
            "cpu", "memory", "backlight", "pulseaudio", "network",
            "custom/battery-internal", "custom/battery-external", "tray",
        ],
        "custom/logo": {
            "exec": "printf 'A'",
            "interval": "once",
            "format": "{}",
            "tooltip": False,
            "on-click": "pkill -x rofi 2>/dev/null || rofi -show drun",
            "on-click-right": "$HOME/.config/rofi/waybar.sh",
        },
        "hyprland/workspaces": {
            "format": "{icon}",
            "format-icons": {
                "1": "\uf120", "2": "\uf269", "3": "\uf121", "4": "\uf07b",
                "5": "\uf03e", "6": "\uf001", "7": "\uf1bc", "8": "\uf086",
                "9": "\uf095", "10": "\uf013",
            },
        },
        "clock": {
            "format": "{:%H:%M  %a %d %b}",
            "tooltip-format": "<big>{:%Y-%m-%d %H:%M}</big>",
            "interval": 10,
        },
        "cpu": {
            "format": "\U000f035b {usage}%",
            "tooltip-format": "CPU {usage}% \u00b7 {avg_frequency} GHz",
            "interval": 5,
        },
        "memory": {
            "format": "\U000f061a {used:0.1f}G",
            "tooltip-format": "RAM {used:0.1f} / {total:0.1f} GiB",
            "interval": 5,
        },
        "tray": {"icon-size": 14, "spacing": 6},
        "backlight": {"format": "\u263c {percent}%", "tooltip": False, "interval": 5},
        "pulseaudio": {
            "format": "\uf028 {volume}%",
            "format-muted": "\uf131 MUTE",
            "max-volume": 100,
            "interval": 5,
        },
        "network": {
            "format-wifi": "\uf1eb {essid}",
            "format-ethernet": "\uf0ac {ipaddr}",
            "format-disconnected": "\uf071",
            "tooltip-format": "{ifname} \u00b7 {ipaddr}/{cidr} \u00b7 {signalStrength}%",
            "interval": 5,
        },
        "custom/battery-internal": {
            "exec": "$HOME/.local/bin/waybar-battery BAT0",
            "return-type": "json",
            "interval": 10,
            "tooltip": True,
        },
        "custom/battery-external": {
            "exec": "$HOME/.local/bin/waybar-battery BAT1",
            "return-type": "json",
            "interval": 10,
            "tooltip": True,
        },
    }
    if compact:
        # The Deck's 1280x800 panel cannot hold the desktop module set, so the
        # compact profile keeps numeric workspaces and only the essentials. The
        # Deck battery is a single auto-detected pill, not the Int/Ext pair.
        for module in ("custom/logo", "cpu", "memory",
                       "custom/battery-internal", "custom/battery-external"):
            config.pop(module, None)
        config.update({
            "height": min(int(layout["bar_height"]), 34),
            "modules-left": ["hyprland/workspaces"],
            "modules-right": [
                "custom/axyl", "custom/osk", "custom/rotation", "backlight", "pulseaudio",
                "network", "custom/battery", "tray",
            ],
            "hyprland/workspaces": {
                "format": "{icon}",
                "format-icons": {str(i): str(i) for i in range(1, 11)},
            },
            "clock": {
                "format": "{:%H:%M}",
                "tooltip-format": "<big>{:%A, %d %B %Y}</big>",
                "interval": 10,
            },
            "backlight": {"format": "B {percent}%", "tooltip": False, "interval": 5},
            "pulseaudio": {
                "format": "V {volume}%",
                "format-muted": "V muted",
                "max-volume": 100,
                "interval": 5,
            },
            "network": {
                "format-wifi": "W {essid}",
                "format-ethernet": "E {ipaddr}",
                "format-disconnected": "offline",
                "tooltip-format": "{ifname} - {ipaddr}/{cidr} - {signalStrength}%",
                "interval": 10,
            },
            "custom/axyl": {
                "format": "Axyl",
                "tooltip": True,
                "tooltip-format": "Axyl Deck: switch session and controls",
                "on-click": "axyl-switch gui",
            },
            "custom/osk": {
                "format": "KB",
                "tooltip": True,
                "tooltip-format": "On-screen keyboard",
                "on-click": "axyl-osk toggle",
            },
            "custom/rotation": {
                "exec": "$HOME/.config/hypr/scripts/auto-rotate status",
                "return-type": "json",
                "interval": "once",
                "signal": 12,
                "tooltip": True,
                "on-click": "$HOME/.config/hypr/scripts/auto-rotate toggle",
            },
            "custom/battery": {
                "exec": "$HOME/.local/bin/waybar-battery auto",
                "return-type": "json",
                "interval": 10,
                "tooltip": True,
            },
            "tray": {"icon-size": 16, "spacing": 8},
        })
    for module, module_config in WAYBAR_OPTIONAL_CONFIG.items():
        if module in enabled:
            config[module] = module_config
    groups = WAYBAR_ORDER[waybar_profile(compact)]
    for side in ("left", "center", "right"):
        config[f"modules-{side}"] = [
            module for module in groups[side] if module in enabled
        ]
    header = (
        "// GENERATED by ~/.config/theme/render.py -- do not edit by hand.\n"
        "// Source of truth: ~/.config/theme/palette.json (layout block)\n"
    )
    return header + json.dumps(config, indent=2, ensure_ascii=False)


# -------------------------------------------------------------------- rofi ---
ROFI_STYLE = """
/* GENERATED by ~/.config/theme/render.py -- do not edit by hand. */
/* Source of truth: ~/.config/theme/palette.json */

* {
  background-color: transparent;
  text-color: {{fg}};
  font: "{{font_mono}} 12";
  border-radius: 10px;
  margin: 0;
  padding: 0;
  spacing: 0;
}

window {
  width: {{rofi_width}}px;
  background-color: {{bg_rgba}};
  border: 1px solid;
  border-color: {{border}};
  border-radius: {{rofi_radius}}px;
  padding: 10px;
}

mainbox {
  background-color: transparent;
  spacing: 8px;
}

inputbar {
  background-color: {{bg_panel}};
  border-radius: {{rofi_elem_radius}}px;
  padding: 10px;
  children: [entry];
}

entry {
  text-color: {{fg}};
  placeholder: "Search…";
  placeholder-color: {{fg_muted}};
}

prompt {
  enabled: false;
}

listview {
  background-color: transparent;
  lines: 8;
  spacing: 4px;
  scrollbar: false;
}

element {
  padding: 8px;
  border-radius: {{rofi_elem_radius}}px;
  text-color: {{fg}};
}

element selected {
  background-color: {{accent}};
  text-color: {{bg}};
}

element-icon {
  size: 1.2em;
}
"""

ROFI_POWER = """
/* GENERATED by ~/.config/theme/render.py -- do not edit by hand. */
/* Source of truth: ~/.config/theme/palette.json */

* {
  background-color: transparent;
  text-color: {{fg}};
  font: "{{font_mono}} 14";
  border-radius: 10px;
  margin: 0;
  padding: 0;
  spacing: 0;
}

window {
  width: 320px;
  background-color: {{bg_rgba}};
  border: 1px solid;
  border-color: {{border}};
  padding: 10px;
}

mainbox {
  background-color: transparent;
  spacing: 8px;
}

inputbar {
  background-color: {{bg_panel}};
  border-radius: {{rofi_elem_radius}}px;
  padding: 8px 10px;
  children: [prompt, entry];
}

prompt {
  text-color: {{fg_muted}};
}

entry {
  text-color: {{fg}};
}

listview {
  background-color: transparent;
  lines: 5;
  spacing: 8px;
  fixed-height: true;
}

element {
  padding: 10px;
  border-radius: 8px;
  text-color: {{fg}};
}

element selected {
  background-color: {{accent}};
  text-color: {{bg}};
}
"""


# ---------------------------------------------------------------- starship ---
STARSHIP = """# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

format = '''$directory$git_branch$git_status$cmd_duration$character'''
add_newline = false
command_timeout = 1000

[directory]
style = "bold {{accent}}"
truncation_length = 3
truncate_to_repo = true
format = "[$path]($style)[$read_only]($read_only_style) "
read_only_style = "{{red}}"

[git_branch]
style = "{{accent_alt}}"
symbol = " "
format = "[$symbol$branch]($style) "

[git_status]
style = "{{red}}"
format = "[$all_status$ahead_behind]($style) "

[cmd_duration]
min_time = 500
style = "{{fg_muted}}"
format = "took [$duration]($style) "

[character]
success_symbol = "[\\u276f](bold {{green}})"
error_symbol = "[\\u276f](bold {{red}})"
vimcmd_symbol = "[\\u276e](bold {{yellow}})"

[nodejs]
style = "{{green}}"
symbol = " "
format = "[$symbol($version )]($style)"

[python]
style = "{{yellow}}"
symbol = " "
format = "[$symbol($version )]($style)"
"""


# ------------------------------------------------------------------- nvim ----
NVIM_COLORSCHEME = """
-- GENERATED by ~/.config/theme/render.py -- do not edit by hand.
-- Source of truth: ~/.config/theme/palette.json
-- opencode dark theme for Neovim.

if vim.g.colors_name then
  vim.cmd("hi clear")
end
if vim.fn.exists("syntax_on") == 1 then
  vim.cmd("syntax reset")
end
vim.o.termguicolors = true
vim.g.colors_name = "opencode"

local p = {
  bg         = "{{bg}}",
  bg_panel   = "{{bg_panel}}",
  bg_elem    = "{{bg_elem}}",
  overlay    = "{{overlay}}",
  border     = "{{border}}",
  scrollbar  = "{{scrollbar}}",
  fg         = "{{fg}}",
  fg_muted   = "{{fg_muted}}",
  accent     = "{{accent}}",
  secondary  = "{{secondary}}",
  accent_alt = "{{accent_alt}}",
  red        = "{{red}}",
  green      = "{{green}}",
  yellow     = "{{yellow}}",
  orange     = "{{orange}}",
  cyan       = "{{cyan}}",
}

local function hl(group, opts)
  vim.api.nvim_set_hl(0, group, opts)
end

-- Editor UI
hl("Normal",        { fg = p.fg, bg = p.bg })
hl("NormalFloat",   { fg = p.fg, bg = p.bg_panel })
hl("NormalNC",      { fg = p.fg, bg = p.bg })
hl("FloatBorder",   { fg = p.border, bg = p.bg_panel })
hl("FloatTitle",    { fg = p.accent, bg = p.bg_panel, bold = true })
hl("LineNr",        { fg = p.fg_muted, bg = p.bg })
hl("CursorLineNr",  { fg = p.accent, bold = true })
hl("CursorLine",    { bg = p.bg_panel })
hl("CursorColumn",  { bg = p.bg_panel })
hl("ColorColumn",   { bg = p.bg_panel })
hl("SignColumn",    { fg = p.fg_muted, bg = p.bg })
hl("Folded",        { fg = p.fg_muted, bg = p.bg_panel })
hl("FoldColumn",    { fg = p.fg_muted, bg = p.bg })
hl("NonText",       { fg = p.bg_elem })
hl("SpecialKey",    { fg = p.bg_elem })
hl("Whitespace",    { fg = p.bg_elem })
hl("Visual",        { bg = p.bg_elem })
hl("VisualNOS",     { bg = p.bg_elem })
hl("Search",        { fg = p.bg, bg = p.yellow })
hl("IncSearch",     { fg = p.bg, bg = p.accent })
hl("CurSearch",     { fg = p.bg, bg = p.accent, bold = true })
hl("MatchParen",    { fg = p.accent, bold = true })
hl("Pmenu",         { fg = p.fg, bg = p.bg_panel })
hl("PmenuSel",      { fg = p.bg, bg = p.accent })
hl("PmenuSbar",     { bg = p.bg_elem })
hl("PmenuThumb",    { bg = p.overlay })
hl("StatusLine",    { fg = p.fg, bg = p.bg_panel })
hl("StatusLineNC",  { fg = p.fg_muted, bg = p.bg_panel })
hl("WinSeparator",  { fg = p.border })
hl("VertSplit",     { fg = p.border })
hl("TabLine",       { fg = p.fg_muted, bg = p.bg_panel })
hl("TabLineSel",    { fg = p.bg, bg = p.accent })
hl("TabLineFill",   { bg = p.bg_panel })
hl("Directory",     { fg = p.secondary })
hl("Title",         { fg = p.accent, bold = true })
hl("ErrorMsg",      { fg = p.red })
hl("WarningMsg",    { fg = p.orange })
hl("ModeMsg",       { fg = p.green, bold = true })
hl("MoreMsg",       { fg = p.green })
hl("Question",      { fg = p.green })
hl("Todo",          { fg = p.bg, bg = p.yellow, bold = true })
hl("SpellBad",      { undercurl = true, sp = p.red })
hl("SpellCap",      { undercurl = true, sp = p.orange })
hl("SpellLocal",    { undercurl = true, sp = p.cyan })
hl("SpellRare",     { undercurl = true, sp = p.accent_alt })

-- Syntax
hl("Comment",       { fg = p.fg_muted, italic = true })
hl("Constant",      { fg = p.orange })
hl("String",        { fg = p.green })
hl("Character",     { fg = p.green })
hl("Number",        { fg = p.orange })
hl("Boolean",       { fg = p.orange })
hl("Float",         { fg = p.orange })
hl("Identifier",    { fg = p.fg })
hl("Function",      { fg = p.accent })
hl("Statement",     { fg = p.accent_alt })
hl("Conditional",   { fg = p.accent_alt })
hl("Repeat",        { fg = p.accent_alt })
hl("Label",         { fg = p.accent_alt })
hl("Operator",      { fg = p.cyan })
hl("Keyword",       { fg = p.accent_alt })
hl("Exception",     { fg = p.accent_alt })
hl("PreProc",       { fg = p.secondary })
hl("Include",       { fg = p.secondary })
hl("Define",        { fg = p.secondary })
hl("Macro",         { fg = p.secondary })
hl("PreCondit",     { fg = p.secondary })
hl("Type",          { fg = p.yellow })
hl("StorageClass",  { fg = p.yellow })
hl("Structure",     { fg = p.yellow })
hl("Typedef",       { fg = p.yellow })
hl("Special",       { fg = p.cyan })
hl("SpecialChar",   { fg = p.cyan })
hl("SpecialComment",{ fg = p.fg_muted, bold = true })
hl("Delimiter",     { fg = p.fg })
hl("Underlined",    { underline = true })
hl("Ignore",        { fg = p.bg_elem })
hl("Error",         { fg = p.red })
hl("Debug",         { fg = p.orange })

-- Diagnostics
hl("DiagnosticError", { fg = p.red })
hl("DiagnosticWarn",  { fg = p.orange })
hl("DiagnosticInfo",  { fg = p.secondary })
hl("DiagnosticHint",  { fg = p.cyan })
hl("DiagnosticOk",    { fg = p.green })
hl("DiagnosticUnderlineError", { undercurl = true, sp = p.red })
hl("DiagnosticUnderlineWarn",  { undercurl = true, sp = p.orange })
hl("DiagnosticUnderlineInfo",  { undercurl = true, sp = p.secondary })
hl("DiagnosticUnderlineHint",  { undercurl = true, sp = p.cyan })

-- Diffs
hl("DiffAdd",    { fg = p.green, bg = p.bg_panel })
hl("DiffChange", { fg = p.orange, bg = p.bg_panel })
hl("DiffDelete", { fg = p.red, bg = p.bg_panel })
hl("DiffText",   { fg = p.bg, bg = p.orange })

-- Treesitter (link to the groups above)
local ts = {
  ["@comment"]             = "Comment",
  ["@error"]               = "Error",
  ["@punctuation.delimiter"] = "Delimiter",
  ["@punctuation.bracket"] = "Delimiter",
  ["@punctuation.special"] = "Special",
  ["@constant"]            = "Constant",
  ["@constant.builtin"]    = "Constant",
  ["@constant.macro"]      = "Macro",
  ["@string"]              = "String",
  ["@string.escape"]       = "SpecialChar",
  ["@string.special"]      = "SpecialChar",
  ["@number"]              = "Number",
  ["@boolean"]             = "Boolean",
  ["@identifier"]          = "Identifier",
  ["@function"]            = "Function",
  ["@function.builtin"]    = "Function",
  ["@function.call"]       = "Function",
  ["@function.macro"]      = "Macro",
  ["@parameter"]           = "Identifier",
  ["@variable"]            = "Identifier",
  ["@variable.builtin"]    = "Special",
  ["@keyword"]             = "Keyword",
  ["@keyword.function"]    = "Keyword",
  ["@keyword.operator"]    = "Operator",
  ["@keyword.return"]      = "Keyword",
  ["@conditional"]         = "Conditional",
  ["@repeat"]              = "Repeat",
  ["@operator"]            = "Operator",
  ["@type"]                = "Type",
  ["@type.builtin"]        = "Type",
  ["@type.qualifier"]      = "Keyword",
  ["@constructor"]         = "Type",
  ["@property"]            = "Identifier",
  ["@field"]               = "Identifier",
  ["@attribute"]           = "PreProc",
  ["@namespace"]           = "Identifier",
  ["@label"]               = "Label",
  ["@include"]             = "Include",
  ["@text"]                = "Normal",
  ["@text.title"]          = "Title",
  ["@text.literal"]        = "String",
  ["@text.uri"]            = "Underlined",
  ["@text.reference"]      = "Identifier",
  ["@markup.link"]         = "Underlined",
  ["@markup.link.label"]   = "Special",
  ["@markup.raw"]          = "String",
  ["@markup.heading"]      = "Title",
  ["@markup.italic"]       = { italic = true },
  ["@markup.bold"]         = { bold = true },
  ["@diff.plus"]           = "DiffAdd",
  ["@diff.minus"]          = "DiffDelete",
  ["@diff.delta"]          = "DiffChange",
}
for group, target in pairs(ts) do
  if type(target) == "string" then
    hl(group, { link = target })
  else
    hl(group, target)
  end
end
"""


# -------------------------------------------------------------------- cava ---
def write_cava(p: dict) -> None:
    path = CONFIG / "cava/config"
    if not path.exists():
        return
    lines = path.read_text().splitlines()

    out, skipping = [], False
    for line in lines:
        stripped = line.strip()
        if stripped == CAVA_BEGIN:
            skipping = True
            continue
        if stripped == CAVA_END:
            skipping = False
            continue
        if not skipping:
            out.append(line)

    try:
        start = next(i for i, l in enumerate(out) if l.strip() == "[color]")
    except StopIteration:
        return

    end = len(out)
    for i in range(start + 1, len(out)):
        s = out[i].strip()
        if s.startswith("[") and s.endswith("]"):
            end = i
            break

    managed = re.compile(r"^\s*(foreground|background|gradient|gradient_count|gradient_color_\d+)\s*=")
    keep = [l for i, l in enumerate(out) if not (start < i < end and managed.match(l))]

    block = [
        CAVA_BEGIN,
        'foreground = "%s"' % p["accent"],
        'background = "%s"' % p["bg"],
        "gradient = 1",
        "gradient_count = 3",
        'gradient_color_1 = "%s"' % p["accent"],
        'gradient_color_2 = "%s"' % p["accent_alt"],
        'gradient_color_3 = "%s"' % p["cyan"],
        CAVA_END,
    ]
    idx = next(i for i, l in enumerate(keep) if l.strip() == "[color]")
    head = keep[: idx + 1]
    tail = keep[idx + 1:]
    while head and not head[-1].strip():
        head.pop()
    while tail and not tail[0].strip():
        tail.pop(0)
    path.write_text("\n".join(head + [""] + block + [""] + tail) + "\n")


# ---------------------------------------------------------------- KDE / Qt ---
def rgb(value: str) -> str:
    """KDE/.colors want decimal R,G,B triples."""
    return ",".join(str(c) for c in hex_to_rgb(value))


def kde_color_sections(p: dict) -> list[str]:
    """The [Colors:*] groups shared by kdeglobals and a .colors scheme file."""

    def section(name: str, bg: str, bg_alt: str, fg: str) -> list[str]:
        return [
            "[Colors:%s]" % name,
            "BackgroundAlternate=%s" % rgb(bg_alt),
            "BackgroundNormal=%s" % rgb(bg),
            "DecorationFocus=%s" % rgb(p["accent"]),
            "DecorationHover=%s" % rgb(p["accent"]),
            "ForegroundActive=%s" % rgb(p["accent"]),
            "ForegroundInactive=%s" % rgb(p["fg_muted"]),
            "ForegroundLink=%s" % rgb(p["secondary"]),
            "ForegroundNegative=%s" % rgb(p["red"]),
            "ForegroundNeutral=%s" % rgb(p["yellow"]),
            "ForegroundNormal=%s" % rgb(fg),
            "ForegroundPositive=%s" % rgb(p["green"]),
            "ForegroundVisited=%s" % rgb(p["accent_alt"]),
            "",
        ]

    lines: list[str] = []
    lines += section("Window", p["bg_panel"], p["bg"], p["fg"])
    lines += section("View", p["bg"], p["bg_panel"], p["fg"])
    lines += section("Button", p["bg_elem"], p["bg_panel"], p["fg"])
    lines += section("Selection", p["accent"], p["accent"], p["bg"])
    lines += section("Tooltip", p["bg_elem"], p["bg_elem"], p["fg"])
    lines += section("Complementary", p["bg_panel"], p["bg"], p["fg"])
    lines += section("Header", p["bg_panel"], p["bg"], p["fg"])
    return lines


KDE_HEADER = """# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

[General]
ColorScheme=opencode
Name=opencode
shadeSortColumn=true

[ColorEffects:Disabled]
Color=%s
ColorAmount=0
ColorEffect=0
ContrastAmount=0.65
ContrastEffect=1
IntensityAmount=0.1
IntensityEffect=0

[ColorEffects:Inactive]
Color=%s
ColorAmount=0.025
ColorEffect=2
ContrastAmount=0.1
ContrastEffect=2
Enable=true
IntensityAmount=0
IntensityEffect=0
"""


# KColorSchemeManager (Dolphin and other KF6 apps) reads [UiSettings] ColorScheme
# and, when it is empty, force-applies Breeze Light based on
# QStyleHints::colorScheme(). That light palette overrides the platform theme and
# leaves dark text on Kvantum's dark background. Pointing it at our scheme keeps
# the dark palette. The value is the scheme id (~/.local/share/color-schemes/<id>.colors).
KDE_UISETTINGS = """
[UiSettings]
ColorScheme=opencode
"""


def write_kde(p: dict) -> None:
    body = KDE_HEADER % (rgb(p["fg_muted"]), rgb(p["fg_muted"]))
    body += "\n" + "\n".join(kde_color_sections(p)).rstrip() + "\n"
    # kdeglobals drives KF6 apps (Dolphin); the .colors file makes the scheme
    # selectable in System Settings.
    write(CONFIG / "kdeglobals", body + KDE_UISETTINGS)
    write(Path.home() / ".local/share/color-schemes/opencode.colors", body)


# qt6ct stores its palette as one flat list of #AARRGGBB colours, in this order.
QT6CT_ROLES = [
    "WindowText", "Button", "Light", "Midlight", "Dark", "Mid", "Text",
    "BrightText", "ButtonText", "Base", "Window", "Shadow", "Highlight",
    "HighlightedText", "Link", "LinkVisited", "AlternateBase", "ToolTipBase",
    "ToolTipText", "PlaceholderText", "Accent",
]


def qt6ct_colors(p: dict) -> list[str]:
    roles = {
        "WindowText": p["fg"],
        "Button": p["bg_elem"],
        "Light": p["overlay"],
        "Midlight": p["border"],
        "Dark": p["bg"],
        "Mid": p["bg_panel"],
        "Text": p["fg"],
        "BrightText": p["bright"]["white"],
        "ButtonText": p["fg"],
        "Base": p["bg"],
        "Window": p["bg_panel"],
        "Shadow": p["overlay"],
        "Highlight": p["accent"],
        "HighlightedText": p["bg"],
        "Link": p["secondary"],
        "LinkVisited": p["accent_alt"],
        "AlternateBase": p["bg_panel"],
        "ToolTipBase": p["bg_elem"],
        "ToolTipText": p["fg"],
        "PlaceholderText": p["fg_muted"],
        "Accent": p["accent"],
    }
    return ["#ff" + roles[r].lstrip("#") for r in QT6CT_ROLES]


QT6CT_SCHEME = """# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

[ColorScheme]
active_colors=%s
disabled_colors=%s
inactive_colors=%s
"""


def write_qt6ct(p: dict) -> None:
    active = qt6ct_colors(p)
    disabled = list(active)
    for role in ("WindowText", "Text", "ButtonText", "BrightText"):
        disabled[QT6CT_ROLES.index(role)] = "#ff" + p["fg_muted"].lstrip("#")
    write(
        CONFIG / "qt6ct/colors/opencode.conf",
        QT6CT_SCHEME % (", ".join(active), ", ".join(disabled), ", ".join(active)),
    )


# ------------------------------------------------------------------- GTK -----
GTK_SETTINGS = """# GENERATED by ~/.config/theme/render.py -- do not edit by hand.
# Source of truth: ~/.config/theme/palette.json

[Settings]
gtk-theme-name=Adwaita
gtk-icon-theme-name=Papirus-Dark
gtk-font-name=Sans 10
gtk-cursor-theme-name=Adwaita
gtk-cursor-theme-size=24
gtk-application-prefer-dark-theme=1
"""

GTK_CSS = """/* GENERATED by ~/.config/theme/render.py -- do not edit by hand. */
/* Source of truth: ~/.config/theme/palette.json */

@define-color theme_bg_color        {{bg_panel}};
@define-color theme_base_color      {{bg}};
@define-color theme_fg_color        {{fg}};
@define-color theme_text_color      {{fg}};
@define-color theme_selected_bg_color {{accent}};
@define-color theme_selected_fg_color {{bg}};
@define-color theme_unfocused_bg_color {{bg_panel}};
@define-color theme_unfocused_base_color {{bg_panel}};
@define-color theme_unfocused_fg_color {{fg_muted}};
@define-color theme_unfocused_text_color {{fg_muted}};
@define-color insensitive_bg_color  {{bg_panel}};
@define-color insensitive_base_color {{bg}};
@define-color insensitive_fg_color  {{fg_muted}};
@define-color insensitive_text_color {{fg_muted}};
@define-color borders               {{border}};
@define-color unfocused_borders     {{border}};
@define-color content_view_bg       {{bg}};
@define-color view_bg_color         {{bg}};
@define-color view_fg_color         {{fg}};
@define-color window_bg_color       {{bg_panel}};
@define-color window_fg_color       {{fg}};
@define-color headerbar_bg_color    {{bg_panel}};
@define-color headerbar_fg_color    {{fg}};
@define-color card_bg_color         {{bg_elem}};
@define-color card_fg_color         {{fg}};
@define-color popover_bg_color      {{bg_elem}};
@define-color popover_fg_color      {{fg}};
@define-color accent_color          {{accent}};
@define-color accent_bg_color       {{accent}};
@define-color accent_fg_color       {{bg}};
@define-color destructive_color     {{red}};
@define-color error_color           {{red}};
@define-color warning_color         {{yellow}};
@define-color success_color         {{green}};
"""


def write_gtk(p: dict) -> None:
    for ver in ("gtk-3.0", "gtk-4.0"):
        write(CONFIG / ver / "settings.ini", GTK_SETTINGS)
        write(CONFIG / ver / "gtk.css", fill(GTK_CSS, build_tokens(p)))


def apply_gsettings() -> None:
    if not shutil.which("gsettings"):
        return
    subprocess.run(
        ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme", "prefer-dark"],
        capture_output=True,
    )


# ------------------------------------------------------------------- main ----
def reload_apps() -> None:
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl"):
        subprocess.run(["hyprctl", "reload"], capture_output=True)
    if shutil.which("pkill"):
        subprocess.run(["pkill", "-USR1", "kitty"], capture_output=True)
        subprocess.run(["pkill", "-SIGUSR2", "waybar"], capture_output=True)


def render_waybar(compact: bool | None = None) -> None:
    palette = json.loads(PALETTE.read_text())
    layout = layout_of(palette)
    tokens = build_tokens(palette, layout)
    if compact is None:
        compact = SCOPE == "hypr"
    write(CONFIG / "waybar/config", waybar_config(layout, compact=compact))
    write(CONFIG / "waybar/style.css", fill(waybar_css(tokens), tokens))


def reload_waybar() -> None:
    if shutil.which("pkill"):
        subprocess.run(["pkill", "-SIGUSR2", "waybar"], capture_output=True)


def waybar_cli_list() -> int:
    compact = SCOPE == "hypr"
    enabled = waybar_enabled(compact)
    for module in waybar_menu_modules(compact):
        label = WAYBAR_INFO[module][0]
        state = "on" if module in enabled else "off"
        available = "1" if waybar_available(module) else "0"
        print(f"{module}\t{label}\t{state}\t{available}")
    return 0


def waybar_cli_toggle(module: str) -> int:
    compact = SCOPE == "hypr"
    if module not in waybar_menu_modules(compact):
        print(f"unknown waybar module: {module}", file=sys.stderr)
        return 2
    enabled = set(waybar_enabled(compact))
    if module in enabled:
        enabled.remove(module)
    else:
        enabled.add(module)
    waybar_state_write(compact, enabled)
    render_waybar(compact)
    reload_waybar()
    print(f"waybar {module}: {'on' if module in enabled else 'off'}")
    return 0


def waybar_cli_reset() -> int:
    compact = SCOPE == "hypr"
    profile = waybar_profile(compact)
    data = waybar_state_read()
    if profile in data:
        data.pop(profile, None)
        WAYBAR_STATE.parent.mkdir(parents=True, exist_ok=True)
        WAYBAR_STATE.write_text(json.dumps(data, indent=2) + "\n")
    render_waybar(compact)
    reload_waybar()
    print(f"waybar modules reset ({profile})")
    return 0


def main() -> int:
    args = sys.argv[1:]
    if "--waybar-list" in args:
        return waybar_cli_list()
    if "--waybar-toggle" in args:
        index = args.index("--waybar-toggle")
        if index + 1 >= len(args):
            print("usage: render.py --waybar-toggle <module>", file=sys.stderr)
            return 2
        return waybar_cli_toggle(args[index + 1])
    if "--waybar-reset" in args:
        return waybar_cli_reset()

    palette = json.loads(PALETTE.read_text())
    layout = layout_of(palette)
    tokens = build_tokens(palette, layout)

    write_hypr_palette(palette)
    write(CONFIG / "hypr/hyprlock.conf", fill(HYPRLOCK, tokens))
    write(CONFIG / "kitty/colors.conf", fill(KITTY_COLORS, tokens))
    write(CONFIG / "foot/colors.ini", fill(FOOT_COLORS, tokens))
    write(CONFIG / "mako/config", fill(MAKO_CONFIG, tokens))
    write(CONFIG / "fastfetch/config.jsonc", fill(FASTFETCH_CONFIG, tokens))
    write(CONFIG / "waybar/config", waybar_config(layout, compact=SCOPE == "hypr"))
    write(CONFIG / "waybar/style.css", fill(waybar_css(tokens), tokens))
    write_hypr_design(layout)
    write(CONFIG / "rofi/style.rasi", fill(ROFI_STYLE, tokens))
    write(CONFIG / "rofi/powermenu.rasi", fill(ROFI_POWER, tokens))
    write(CONFIG / "starship.toml", fill(STARSHIP, tokens))
    write(CONFIG / "nvim/colors/opencode.lua", fill(NVIM_COLORSCHEME, tokens))
    if SCOPE != "hypr":
        write_kde(palette)
        write_qt6ct(palette)
        write_gtk(palette)
        apply_gsettings()
    write_cava(palette)

    print("rendered from %s (scope=%s)" % (PALETTE, SCOPE))
    outputs = [
        "hypr/conf/palette.lua", "hypr/conf/design.lua", "hypr/hyprlock.conf",
        "kitty/colors.conf",
        "foot/colors.ini", "mako/config", "fastfetch/config.jsonc",
        "waybar/config", "waybar/style.css",
        "rofi/style.rasi", "rofi/powermenu.rasi",
        "starship.toml", "nvim/colors/opencode.lua", "cava/config",
    ]
    if SCOPE != "hypr":
        outputs += [
            "kdeglobals", "qt6ct/colors/opencode.conf",
            "gtk-3.0/settings.ini", "gtk-3.0/gtk.css",
            "gtk-4.0/settings.ini", "gtk-4.0/gtk.css",
        ]
    for rel in outputs:
        print("  ~/.config/%s" % rel)
    if SCOPE != "hypr":
        print("  ~/.local/share/color-schemes/opencode.colors")

    if "--reload" in args:
        reload_apps()
        print("reloaded running apps")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
