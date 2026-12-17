#!/usr/bin/env bash
# ~/.config/rofi/waybar.sh
# Rofi menu to toggle which modules are visible on the Waybar.
# Bound to SUPER + ALT + B and to right-clicking the Axyl logo.
#
# The menu itself only reads `render.py --waybar-list`; toggling calls
# `render.py --waybar-toggle <id>`, which updates ~/.config/waybar/modules.json
# for the current profile, regenerates the bar and reloads Waybar.
#
# Run with --list to print the menu without opening rofi.

set -uo pipefail

RENDER="$HOME/.config/theme/render.py"
THEME="$HOME/.config/rofi/powermenu.rasi"
THEME_OVERRIDE='window { width: 520px; } listview { lines: 12; }'

ROWS=()
IDS=()

notify() { notify-send -a "Waybar" "$1" ${2:+"$2"} 2>/dev/null || true; }

build_menu() {
  ROWS=()
  IDS=()
  local id label state available marker suffix
  while IFS=$'\t' read -r id label state available; do
    [ -n "$id" ] || continue
    if [ "$state" = on ]; then
      marker="●"
    else
      marker="○"
    fi
    suffix=""
    [ "$available" = 0 ] && suffix="  (unavailable)"
    ROWS+=("$marker $label$suffix")
    IDS+=("$id")
  done < <("$RENDER" --waybar-list 2>/dev/null)
  ROWS+=("↺ Reset to defaults")
  IDS+=("__reset__")
}

if [ "${1:-}" = "--list" ]; then
  build_menu
  printf '%s\n' "${ROWS[@]}"
  exit 0
fi

command -v rofi >/dev/null 2>&1 || { notify "rofi is not installed"; exit 1; }
[ -x "$RENDER" ] || { notify "render.py is missing"; exit 1; }

while true; do
  build_menu
  choice="$(printf '%s\n' "${ROWS[@]}" | rofi -dmenu -i -no-custom -p "Waybar" \
    -theme "$THEME" -theme-str "$THEME_OVERRIDE" \
    -hover-select -me-select-entry '' -me-accept-entry MousePrimary)"

  [ -z "$choice" ] && exit 0

  chosen_id=""
  for i in "${!ROWS[@]}"; do
    if [ "${ROWS[$i]}" = "$choice" ]; then
      chosen_id="${IDS[$i]}"
      break
    fi
  done
  [ -n "$chosen_id" ] || exit 0

  if [ "$chosen_id" = "__reset__" ]; then
    "$RENDER" --waybar-reset >/dev/null 2>&1 || notify "Could not reset Waybar modules"
  else
    "$RENDER" --waybar-toggle "$chosen_id" >/dev/null 2>&1 \
      || notify "Could not toggle Waybar module"
  fi
done
