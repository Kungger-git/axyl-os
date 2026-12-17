#!/usr/bin/env bash
# Remove the Axyl Hyprland desktop from SteamOS.
#
#   ./uninstall.sh              remove the session entry, commands and app icon
#   ./uninstall.sh --purge      also remove the Hyprland/Waybar/Rofi/Foot config
#
# Packages are left installed; SteamOS updates and other sessions may use them.
# Backups under ~/.local/state/axyl-deck/backup-* are never deleted.
set -euo pipefail

PURGE=0
TARGET_USER="${SUDO_USER:-$(id -un)}"

while (($#)); do
    case "$1" in
        --purge) PURGE=1 ;;
        --user)  shift; TARGET_USER="${1:-}" ;;
        -h|--help)
            sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
[[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || {
    echo "error: no home directory for $TARGET_USER" >&2
    exit 1
}
STATE="$TARGET_HOME/.local/state/axyl-deck"

as_root() {
    if [[ $EUID -eq 0 ]]; then "$@"; else sudo "$@"; fi
}

# The out-of-tree rtw88 driver and its modprobe blacklist are system-wide; undo
# them while the helper and the staged tree are still present.
if [[ -x "$TARGET_HOME/.local/bin/axyl-wifi" ]]; then
    echo "==> Removing the patched rtw88 Wi-Fi driver"
    "$TARGET_HOME/.local/bin/axyl-wifi" remove \
        || echo "warning: could not remove the Wi-Fi driver" >&2
fi

# Stop the power-key, controller and gesture daemons before their files are
# removed. The gesture watcher runs as `python3 <path>`, so the command-line
# patterns are what match it.
if command -v pkill >/dev/null 2>&1; then
    for daemon in axyl-powerd axyl-deck-input axyl-deck-gesture-watch; do
        pkill -u "$TARGET_USER" -f "$TARGET_HOME/.local/bin/$daemon" >/dev/null 2>&1 || true
        pkill -u "$TARGET_USER" -f "/usr/local/bin/$daemon" >/dev/null 2>&1 || true
    done
fi

echo "==> Removing the Axyl Deck Steam library entry"
library="$TARGET_HOME/.local/bin/axyl-deck-steam-library"
if [[ -x "$library" ]]; then
    # The helper refuses to write another user's Steam profile, so a root
    # uninstall hands the removal to the desktop user.
    rc=0
    if [[ $EUID -eq 0 ]]; then
        runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" \
            "$library" remove || rc=$?
    else
        "$library" remove || rc=$?
    fi
    if ((rc != 0)); then
        echo "warning: the Steam library entry was kept; close Steam and run" >&2
        echo "         '$library remove'" >&2
    fi
fi

echo "==> Removing the Axyl session entry and SDDM search path"
as_root rm -f /usr/share/wayland-sessions/axyl-hyprland.desktop
as_root rm -f /var/lib/axyl-deck/share/wayland-sessions/axyl-hyprland.desktop
as_root rmdir /var/lib/axyl-deck/share/wayland-sessions \
    /var/lib/axyl-deck/share 2>/dev/null || true
as_root rm -f "$TARGET_HOME/.local/share/wayland-sessions/axyl-hyprland.desktop"
rmdir "$TARGET_HOME/.local/share/wayland-sessions" 2>/dev/null || true
as_root rm -f /etc/sddm.conf.d/99-axyl-deck.conf
as_root rm -f /etc/systemd/user/steamos-manager.service.d/50-axyl-deck.conf
as_root rmdir /etc/systemd/user/steamos-manager.service.d 2>/dev/null || true

# Older versions linked the commands into /usr/local/bin; clean those up too.
for name in axyl-hyprland-session axyl-switch axyl-deck axyl-osk axyl-powerd axyl-deck-input axyl-deck-launch axyl-wifi axyl-deck-gesture axyl-deck-gesture-watch axyl-deck-steam axyl-deck-steam-library axyl-deck-gesture-plugins; do
    link="/usr/local/bin/$name"
    if [[ -L "$link" ]]; then
        target="$(readlink "$link")"
        if [[ "$target" == "$TARGET_HOME"/* ]]; then
            as_root rm -f "$link"
        fi
    fi
done

echo "==> Removing the boot repair service"
if command -v systemctl >/dev/null 2>&1; then
    as_root systemctl disable --now axyl-deck-repair.service >/dev/null 2>&1 || true
fi
as_root rm -f /etc/systemd/system/axyl-deck-repair.service /etc/axyl-deck/repair.sh
as_root rmdir /etc/axyl-deck 2>/dev/null || true
if command -v systemctl >/dev/null 2>&1; then
    as_root systemctl daemon-reload >/dev/null 2>&1 || true
fi

echo "==> Removing the desktop application files"
rm -f "$TARGET_HOME/.local/share/applications/axyl-switch.desktop"
rm -f "$TARGET_HOME/.local/share/applications/axyl-deck-steam.desktop"
rm -f "$TARGET_HOME/Desktop/Axyl Deck.desktop"
rm -f "$TARGET_HOME/.local/share/icons/hicolor/scalable/apps/axyl-deck.svg"
rm -rf "$TARGET_HOME/.local/share/axyl-deck/grid"
rm -rf "$STATE/tree"

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$TARGET_HOME/.local/share/applications" >/dev/null 2>&1 || true
fi

if [[ $PURGE -eq 1 ]]; then
    echo "==> Removing user configuration (backups are kept)"
    rm -rf "$TARGET_HOME/.config/hypr" \
           "$TARGET_HOME/.config/waybar" \
           "$TARGET_HOME/.config/rofi" \
           "$TARGET_HOME/.config/foot" \
           "$TARGET_HOME/.config/theme" \
           "$TARGET_HOME/.config/mako" \
           "$TARGET_HOME/.config/fastfetch" \
           "$TARGET_HOME/.config/kitty"
    rm -rf "$TARGET_HOME/.local/share/squeekboard/keyboards"
    rm -rf "$TARGET_HOME/.local/share/axyl-deck/plugins"
    rm -f "$TARGET_HOME"/.local/bin/axyl-switch \
          "$TARGET_HOME"/.local/bin/axyl-deck \
          "$TARGET_HOME"/.local/bin/axyl-osk \
          "$TARGET_HOME"/.local/bin/axyl-powerd \
          "$TARGET_HOME"/.local/bin/axyl-deck-input \
          "$TARGET_HOME"/.local/bin/axyl-deck-launch \
          "$TARGET_HOME"/.local/bin/axyl-wifi \
          "$TARGET_HOME"/.local/bin/axyl-deck-gesture \
          "$TARGET_HOME"/.local/bin/axyl-deck-gesture-watch \
          "$TARGET_HOME"/.local/bin/axyl-deck-gesture-plugins \
          "$TARGET_HOME"/.local/bin/axyl-deck-steam \
          "$TARGET_HOME"/.local/bin/axyl-deck-steam-library \
          "$TARGET_HOME"/.local/bin/hymission-search-input \
          "$TARGET_HOME"/.local/bin/axyl-hyprland-session \
          "$TARGET_HOME"/.local/bin/screenshot \
          "$TARGET_HOME"/.local/bin/start-audio.sh \
          "$TARGET_HOME"/.local/bin/waybar-battery \
          "$TARGET_HOME"/.local/bin/waybar-power \
          "$TARGET_HOME"/.local/bin/waybar-sensors \
          "$TARGET_HOME"/.local/bin/waybar-gpu \
          "$TARGET_HOME"/.local/bin/waybar-updates \
          "$TARGET_HOME"/.local/bin/hypr-effects \
          "$TARGET_HOME"/.local/bin/timer
    rm -f "$STATE"/session.log "$STATE"/switch.log "$STATE"/keyboard.log \
          "$STATE"/power.log "$STATE"/power.log.1 "$STATE"/power.lock \
          "$STATE"/input.log "$STATE"/input.log.1 "$STATE"/input.lock \
          "$STATE"/launcher.log "$STATE"/launcher.lock \
          "$STATE"/gestures.log "$STATE"/gestures "$STATE"/gesture-sensitivity \
          "$STATE"/drag "$STATE"/fullscreen "$STATE"/gesture-watch.lock \
          "$STATE"/gesture-build.log \
          "$STATE"/steam.log "$STATE"/steam-appid \
          "$STATE"/repair.log "$STATE"/packages-before.txt
fi

echo
echo "Done. Reboot to return to Steam Game Mode."
echo "Installed packages were kept:"
echo "  hyprland waybar foot rofi mako hyprlock hypridle ..."
echo "Backups: $STATE/backup-*"
