#!/usr/bin/env bash
# Power menu. systemctl drives systemd; loginctl is the fallback for elogind
# (Artix), whose loginctl provides the power verbs that systemd's does not.

power() {
    local verb="$1"
    if command -v systemctl >/dev/null 2>&1; then
        systemctl "$verb" && return 0
    fi
    loginctl "$verb"
}

menu() {
    printf '%b\n' \
        "\uf023  Lock" \
        "\uf08b  Logout" \
        "\uf021  Reboot" \
        "\uf011  Shutdown" \
        "\uf186  Suspend"
}

chosen="$(menu | rofi -dmenu -no-custom -p "  Power Menu" \
    -theme ~/.config/rofi/powermenu.rasi \
    -hover-select -me-select-entry '' -me-accept-entry MousePrimary)"

case "$chosen" in
    *Lock)     hyprlock ;;
    *Logout)   hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1 || hyprctl dispatch exit ;;
    *Reboot)   power reboot ;;
    *Shutdown) power poweroff ;;
    *Suspend)  power suspend ;;
esac
