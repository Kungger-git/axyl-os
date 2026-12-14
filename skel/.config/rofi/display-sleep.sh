#!/usr/bin/env bash
# ~/.config/rofi/display-sleep.sh
# Rofi menu for the hypridle display-off timeout, bound to SUPER + SHIFT + I.
#
# Only the listener that runs the DPMS "disable" action is rewritten, so the
# auto-lock and auto-suspend listeners (normally commented out) are untouched.
#
#   ~/.config/rofi/display-sleep.sh            # open the menu
#   ~/.config/rofi/display-sleep.sh --list     # print the menu
#   ~/.config/rofi/display-sleep.sh --status   # print the current timeout
#   ~/.config/rofi/display-sleep.sh --set 10   # 1/5/10/15/30/60 or never

set -euo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hypridle.conf"
THEME="$HOME/.config/rofi/powermenu.rasi"
VALUES=(1 5 10 15 30 60 never)

die() { printf 'display-sleep: %s\n' "$*" >&2; exit 1; }

notify() {
    command -v notify-send >/dev/null 2>&1 || return 0
    notify-send -a "Display Sleep" "$1" "${2:-}" 2>/dev/null || true
}

format_seconds() {
    local seconds=$1
    if (( seconds % 3600 == 0 )); then
        local hours=$((seconds / 3600))
        (( hours == 1 )) && echo "1 hour" || echo "$hours hours"
    elif (( seconds % 60 == 0 )); then
        local minutes=$((seconds / 60))
        (( minutes == 1 )) && echo "1 minute" || echo "$minutes minutes"
    else
        echo "$((seconds / 60))m $((seconds % 60))s"
    fi
}

value_label() {
    case "$1" in
        1)     echo "1 minute" ;;
        5)     echo "5 minutes" ;;
        10)    echo "10 minutes" ;;
        15)    echo "15 minutes" ;;
        30)    echo "30 minutes" ;;
        60)    echo "1 hour" ;;
        never) echo "Never (keep the display on)" ;;
        *)     return 1 ;;
    esac
}

timeout_for() {
    case "$1" in
        1|5|10|15|30|60) echo $(( $1 * 60 )) ;;
        never)           echo 0 ;;
        *)               return 1 ;;
    esac
}

# Print every active listener block that turns the display off. The config is
# small, so the block is kept as text and matched afterwards.
display_listener() {
    [[ -f "$CONFIG" ]] || return 0
    awk '
        /^[[:space:]]*listener[[:space:]]*\{/ { in_listener = 1; block = "" }
        in_listener { block = block $0 "\n" }
        in_listener && /^[[:space:]]*\}/ {
            if (block ~ /dpms/ && block ~ /(disable|off)/) print block
            in_listener = 0
        }
    ' "$CONFIG"
}

# Seconds as an integer, or "never" when no display listener exists.
current_seconds() {
    local block timeout
    block="$(display_listener)"
    if [[ -z "$block" ]]; then
        echo never
        return 0
    fi
    timeout="$(awk -F= '/^[[:space:]]*timeout[[:space:]]*=/{gsub(/[^0-9]/, "", $2); print $2; exit}' <<<"$block")"
    [[ -n "$timeout" ]] && echo "$timeout" || echo never
}

current_label() {
    local seconds
    seconds="$(current_seconds)"
    if [[ "$seconds" == never ]]; then
        echo "never"
    else
        format_seconds "$seconds"
    fi
}

menu() {
    local current value label marker icon seconds
    current="$(current_seconds)"
    for value in "${VALUES[@]}"; do
        label="$(value_label "$value")"
        if [[ "$value" == never ]]; then
            icon='\uf254'
        else
            icon='\uf017'
            seconds="$(timeout_for "$value")"
        fi
        if [[ "$current" == never && "$value" == never ]]; then
            marker='\uf00c'
        elif [[ "$current" != never && "$value" != never && "$current" == "$seconds" ]]; then
            marker='\uf00c'
        else
            marker=' '
        fi
        printf '%b\n' "$marker $icon  $label"
    done
}

restart_hypridle() {
    command -v hypridle >/dev/null 2>&1 || return 0
    pkill -x hypridle 2>/dev/null || true
    local _i
    for _i in {1..20}; do
        pgrep -x hypridle >/dev/null 2>&1 || break
        sleep 0.05
    done
    if command -v setsid >/dev/null 2>&1; then
        setsid -f hypridle >/dev/null 2>&1 || true
    else
        nohup hypridle >/dev/null 2>&1 &
    fi
}

apply_timeout() {
    local value=$1 seconds label block tmp
    seconds="$(timeout_for "$value")" || die "unknown timeout: $value"
    [[ -f "$CONFIG" ]] || die "$CONFIG does not exist"
    label="$(value_label "$value")"

    if [[ "$value" == never ]]; then
        block=""
    else
        block="# Display sleep managed by ~/.config/rofi/display-sleep.sh: off after $label.
listener {
    timeout    = $seconds
    on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = \"disable\" })'
    on-resume  = hyprctl dispatch 'hl.dsp.dpms({ action = \"enable\" })'
}"
    fi

    tmp="$(mktemp "${CONFIG}.XXXXXX")"
    trap 'rm -f "$tmp"' RETURN
    awk -v block="$block" '
        function finish() {
            if (buf ~ /dpms/ && buf ~ /(disable|off)/) {
                if (block != "" && emitted == 0) { print block; emitted = 1 }
            } else {
                printf "%s", buf
            }
            buf = ""
        }
        BEGIN { in_listener = 0; emitted = 0 }
        {
            if (in_listener == 0 && $0 ~ /^# Display sleep managed by ~\/.config\/rofi\/display-sleep\.sh:/) next
            if (in_listener == 0 && $0 ~ /^[[:space:]]*listener[[:space:]]*\{/) {
                in_listener = 1
                buf = $0 "\n"
                next
            }
            if (in_listener) {
                buf = buf $0 "\n"
                if ($0 ~ /^[[:space:]]*\}/) {
                    in_listener = 0
                    finish()
                }
                next
            }
            print
        }
        END {
            if (in_listener) finish()
            if (block != "" && emitted == 0) print block
        }
    ' "$CONFIG" >"$tmp"
    chmod --reference="$CONFIG" "$tmp" 2>/dev/null || chmod 644 "$tmp"
    mv -f "$tmp" "$CONFIG"
    trap - RETURN

    restart_hypridle
    if [[ "$value" == never ]]; then
        notify "Display sleep disabled" "The display will stay on until you change this."
    else
        notify "Display sleep: $label" "Displays turn off after $label of inactivity."
    fi
}

usage() {
    sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

open_menu() {
    local choice
    choice="$(menu | rofi -dmenu -no-custom -p "  Display Sleep (now $(current_label))" \
        -theme "$THEME" \
        -theme-str 'listview { lines: 7; }' \
        -hover-select -me-select-entry '' -me-accept-entry MousePrimary)" || exit 0
    [[ -n "$choice" ]] || exit 0

    case "$choice" in
        *"Never (keep the display on)"*) apply_timeout never ;;
        *"1 hour"*)                      apply_timeout 60 ;;
        *"5 minutes"*)                   apply_timeout 5 ;;
        *"10 minutes"*)                  apply_timeout 10 ;;
        *"15 minutes"*)                  apply_timeout 15 ;;
        *"30 minutes"*)                  apply_timeout 30 ;;
        *"1 minute"*)                    apply_timeout 1 ;;
    esac
}

case "${1:-}" in
    "")        open_menu ;;
    --list)    menu ;;
    --status)  current_seconds ;;
    --set)
        [[ $# -ge 2 ]] || die "usage: $0 --set {1|5|10|15|30|60|never}"
        apply_timeout "$2"
        ;;
    --set=*)   apply_timeout "${1#--set=}" ;;
    -h|--help) usage ;;
    *)         die "unknown option: $1" ;;
esac
