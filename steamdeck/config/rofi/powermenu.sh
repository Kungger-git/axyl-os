#!/usr/bin/env bash
# Deck power menu. Opened by a short power-button press (axyl-powerd) and by
# SUPER + SHIFT + Q. Sleep, Restart and Power Off use loginctl, which works on
# SteamOS systemd; Return to Game Mode uses axyl-switch.
set -euo pipefail

STATE="$HOME/.local/state/axyl-deck"
mkdir -p "$STATE"

log() {
    printf '%s powermenu: %s\n' "$(date -Is)" "$*" >>"$STATE/power.log" 2>/dev/null || true
}

# A wake press can arrive before the panel has been turned back on. Hyprland
# parses `hyprctl dispatch` as Lua here, so use the Lua form first.
hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })' >/dev/null 2>&1 \
    || hyprctl dispatch dpms on >/dev/null 2>&1 || true

menu() {
    printf '%b\n' \
        "\uf186  Sleep" \
        "\uf021  Restart" \
        "\uf011  Power Off" \
        "\uf11b  Return to Game Mode" \
        "\uf08b  Logout" \
        "\uf00d  Cancel"
}

chosen="$(menu | rofi -dmenu -no-custom -p "  Power" \
    -theme "$HOME/.config/rofi/powermenu.rasi" \
    -theme-str 'listview { lines: 6; }' \
    -hover-select -me-select-entry '' -me-accept-entry MousePrimary)" || exit 0

[[ -n "$chosen" ]] || exit 0

case "$chosen" in
    *Sleep)   log "sleep";      loginctl suspend ;;
    *Restart) log "restart";    loginctl reboot ;;
    *Power\ Off) log "power off"; loginctl poweroff ;;
    *Game\ Mode) log "game mode"; axyl-switch game --yes ;;
    *Logout)  log "logout";     hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1 || hyprctl dispatch exit ;;
    *Cancel)  log "cancel" ;;
esac
