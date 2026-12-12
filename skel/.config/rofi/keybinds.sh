#!/usr/bin/env bash
# ~/.config/rofi/keybinds.sh
# Rofi cheat sheet for the live Hyprland keybinds (reads `hyprctl binds`).
# Bound to SUPER + / in conf/keybinds.lua.

set -euo pipefail

# Hyprland 0.56 emits malformed JSON for Lua binds (`hyprctl binds -j`), so fall
# back to the plain-text listing when the JSON does not parse.
entries="$(python3 - <<'PY'
import json
import subprocess

MODS = [(1, "SHIFT"), (2, "CAPS"), (4, "CTRL"), (8, "ALT"),
        (16, "MOD2"), (32, "MOD3"), (64, "SUPER"), (128, "MOD5")]


def hyprctl(*args):
    return subprocess.run(("hyprctl",) + args, capture_output=True, text=True).stdout


def describe(modmask, key, submap, desc, mouse):
    mods = " + ".join(name for bit, name in MODS if modmask & bit)
    combo = f"{mods} + {key}".strip(" +") if (mods or key) else "?"
    if mouse:
        combo += " (mouse)"
    return (submap or "default", combo, desc)


def from_json(text):
    rows = []
    for bind in json.loads(text):
        if bind.get("catch_all"):
            continue
        desc = (bind.get("description") or "").strip()
        if not desc:
            continue
        rows.append(describe(bind.get("modmask", 0), bind.get("key") or "",
                             bind.get("submap") or "", desc, bool(bind.get("mouse"))))
    return rows


def from_text(text):
    rows = []
    for block in text.split("\n\n"):
        fields = {}
        for line in block.splitlines():
            line = line.strip()
            if ":" not in line:
                continue
            name, _, value = line.partition(":")
            fields[name] = value.strip()
        desc = fields.get("description", "")
        if not desc or fields.get("catchall") == "true":
            continue
        try:
            modmask = int(fields.get("modmask", "0"))
        except ValueError:
            modmask = 0
        key = fields.get("key", "")
        rows.append(describe(modmask, key, fields.get("submap", ""), desc, key.startswith("mouse")))
    return rows


try:
    rows = from_json(hyprctl("binds", "-j"))
except (json.JSONDecodeError, TypeError, ValueError):
    rows = from_text(hyprctl("binds"))

rows.sort(key=lambda row: (row[0] != "default", row[0], row[1].lower()))

for sub, combo, desc in rows:
    label = combo if sub == "default" else f"[{sub}] {combo}"
    print(f"{label:<34} {desc}")
PY
)"

if [ -z "$entries" ]; then
  echo "No described keybinds found."
  exit 0
fi

if [ "${1:-}" = "--list" ]; then
  printf '%s\n' "$entries"
  exit 0
fi

printf '%s\n' "$entries" \
  | rofi -dmenu -i -no-custom -p "Keybinds" -theme ~/.config/rofi/style.rasi
