#!/usr/bin/env bash
# Deck power menu. Opened by a short power-button press (axyl-powerd) and by
# SUPER + SHIFT + Q. Sleep, Restart and Power Off go through systemctl; the
# power verbs only exist in elogind's loginctl, so loginctl is just a fallback
# for non-systemd systems. Return to Game Mode uses axyl-switch.
set -euo pipefail

STATE="$HOME/.local/state/axyl-deck"
mkdir -p "$STATE"

log() {
    printf '%s powermenu: %s\n' "$(date -Is)" "$*" >>"$STATE/power.log" 2>/dev/null || true
}

power() {
    local label="$1" verb="$2"
    log "$label"
    if command -v systemctl >/dev/null 2>&1; then
        systemctl "$verb" 2>>"$STATE/power.log" && return 0
    fi
    loginctl "$verb" 2>>"$STATE/power.log" && return 0
    log "$label failed"
    return 1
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
    *Sleep)   power sleep suspend ;;
    *Restart) power restart reboot ;;
    *Power\ Off) power "power off" poweroff ;;
    *Game\ Mode)
        log "game mode"
        axyl-switch game --yes 2>>"$STATE/power.log" \
            || { log "game mode failed"; exit 1; }
        ;;
    *Logout)  log "logout";     hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1 || hyprctl dispatch exit ;;
    *Cancel)  log "cancel" ;;
esac
