#!/usr/bin/env bash
# ~/.config/rofi/wifi.sh
# Join or leave a Wi-Fi network through NetworkManager.
# Bound to SUPER + SHIFT + N in ~/.config/hypr/conf/keybinds.lua.
#
# Run with --list to print the visible networks without opening rofi.

set -uo pipefail

THEME="$HOME/.config/rofi/style.rasi"

notify() { notify-send -a "Wi-Fi" "$1" ${2:+"$2"} 2>/dev/null || true; }

command -v nmcli >/dev/null 2>&1 || { notify "NetworkManager is not installed"; exit 1; }

radio_enabled() { [ "$(nmcli -t -f WIFI general status 2>/dev/null)" = "enabled" ]; }

active_iface() {
  nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null \
    | awk -F: '$2 == "wifi" && $3 == "connected" { print $1; exit }'
}

active_ssid() {
  local iface
  iface="$(active_iface)"
  [ -n "$iface" ] || return 0
  nmcli -t -f GENERAL.CONNECTION device show "$iface" 2>/dev/null \
    | sed -n 's/^GENERAL.CONNECTION://p' \
    | sed 's/\\:/:/g'
}

# One row per SSID: "<in-use>\t<ssid>\t<security>". nmcli escapes ':' inside
# values, so rebuild the SSID from every field between IN-USE and SECURITY.
scan() {
  local list
  list="$(nmcli -t -f IN-USE,SSID,SECURITY device wifi list 2>/dev/null)"
  if [ -z "$list" ]; then
    nmcli device wifi rescan >/dev/null 2>&1
    sleep 3
    list="$(nmcli -t -f IN-USE,SSID,SECURITY device wifi list 2>/dev/null)"
  fi
  printf '%s\n' "$list" | awk -F: '
    {
      use = $1
      sec = $NF
      ssid = $2
      for (i = 3; i < NF; i++) ssid = ssid ":" $i
      if (ssid == "" || ssid in seen) next
      seen[ssid] = 1
      printf "%s\t%s\t%s\n", use, ssid, sec
    }' | sed 's/\\:/:/g'
}

if [ "${1:-}" = "--list" ]; then
  scan | while IFS=$'\t' read -r use ssid sec; do
    [ "$sec" = "--" ] && sec="open"
    printf '%s\t%s\n' "$ssid" "$sec"
  done
  exit 0
fi

ACTIONS=()
LABELS=()
SSIDS=()
SECS=()

build_menu() {
  ACTIONS=()
  LABELS=()
  SSIDS=()
  SECS=()

  if ! radio_enabled; then
    ACTIONS+=("wifi-on")
    LABELS+=("Turn Wi-Fi on")
    SSIDS+=("")
    SECS+=("")
    return
  fi

  local current
  current="$(active_ssid)"
  if [ -n "$current" ]; then
    ACTIONS+=("disconnect")
    LABELS+=("Disconnect from $current")
    SSIDS+=("")
    SECS+=("")
  fi

  local use ssid sec label
  while IFS=$'\t' read -r use ssid sec; do
    [ -n "$ssid" ] || continue
    [ "$sec" = "--" ] && sec="open"
    label="$ssid  ($sec)"
    [ "$use" = "*" ] && label="$label  *"
    ACTIONS+=("connect")
    LABELS+=("$label")
    SSIDS+=("$ssid")
    SECS+=("$sec")
  done < <(scan)

  ACTIONS+=("rescan")
  LABELS+=("Rescan")
  SSIDS+=("")
  SECS+=("")
}

connect_ssid() {
  local ssid=$1 sec=$2 password
  if [ "$sec" != "open" ]; then
    password="$(rofi -dmenu -password -p "Password for $ssid" -theme "$THEME" </dev/null)"
    [ -n "$password" ] || return 0
    if nmcli device wifi connect "$ssid" password "$password" >/dev/null 2>&1; then
      notify "Connected to $ssid"
    else
      notify "Could not connect to $ssid"
    fi
    return
  fi
  if nmcli device wifi connect "$ssid" >/dev/null 2>&1; then
    notify "Connected to $ssid"
  else
    notify "Could not connect to $ssid"
  fi
}

while true; do
  build_menu
  idx="$(printf '%s\n' "${LABELS[@]}" \
    | rofi -dmenu -i -format i -p "Wi-Fi" -theme "$THEME")"
  [[ "${idx:-}" =~ ^[0-9]+$ ]] || exit 0

  case "${ACTIONS[$idx]}" in
    wifi-on)    nmcli radio wifi on >/dev/null 2>&1; sleep 3 ;;
    rescan)     nmcli device wifi rescan >/dev/null 2>&1; sleep 3 ;;
    disconnect) nmcli device disconnect "$(active_iface)" >/dev/null 2>&1 \
                  && notify "Disconnected" ;;
    connect)    connect_ssid "${SSIDS[$idx]}" "${SECS[$idx]}" ;;
    *)          exit 0 ;;
  esac
done
