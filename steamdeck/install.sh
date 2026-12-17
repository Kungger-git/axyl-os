#!/usr/bin/env bash
# Install the Axyl Hyprland desktop on stock SteamOS (Steam Deck).
#
# Safe by design:
#   * packages come from the SteamOS repos with --needed (no -Syu, no downgrade)
#   * the KDE/GTK/Qt configuration is never touched
#   * switching sessions stays one-shot; DefaultLoginMode is unchanged
#   * every overwritten user file is backed up under ~/.local/state/axyl-deck
#
# Usage:
#   ./install.sh                 full install (asks for sudo via the terminal)
#   ./install.sh --yes           same, no confirmation prompts
#   ./install.sh --repair        re-apply packages, files and the session entry
#   ./install.sh --user-only     only write the user configuration
#   ./install.sh --no-packages   skip pacman (files and session entry only)
#   ./install.sh --wifi          install the patched rtw88 driver for an
#                                RTL8811CU/8821CU USB Wi-Fi dongle
#   ./install.sh --no-wifi       skip the Wi-Fi driver (default: auto-detect)
#   ./install.sh --user NAME     target user (needed when run as root/pkexec)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

YES=0
REPAIR=0
USER_ONLY=0
SKIP_PACKAGES=0
WIFI_MODE=auto
TARGET_USER="${SUDO_USER:-$(id -un)}"

usage() {
    sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while (($#)); do
    case "$1" in
        --yes|-y)       YES=1 ;;
        --repair)       REPAIR=1 ;;
        --user-only)    USER_ONLY=1 ;;
        --no-packages)  SKIP_PACKAGES=1 ;;
        --wifi)         WIFI_MODE=yes ;;
        --no-wifi)      WIFI_MODE=no ;;
        --user)         shift; TARGET_USER="${1:-}" ;;
        -h|--help)      usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

[[ -n "$TARGET_USER" && "$TARGET_USER" != root ]] || {
    echo "error: run as your desktop user, or pass --user <name>" >&2
    exit 1
}

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
[[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || {
    echo "error: no home directory for user $TARGET_USER" >&2
    exit 1
}
TARGET_GROUP="$(id -gn "$TARGET_USER")"
STATE="$TARGET_HOME/.local/state/axyl-deck"
# Persistent on purpose: a repair after a SteamOS update can reuse the packages
# without downloading them again.
CACHE="$TARGET_HOME/.local/share/axyl-deck/pkgcache"
# Outside /usr so a SteamOS update cannot remove them. /var is its own
# persistent filesystem and /etc is an overlay whose upperdir lives on /var.
SESSION_DIR="/var/lib/axyl-deck/share/wayland-sessions"
SDDM_CONFIG="/etc/sddm.conf.d/99-axyl-deck.conf"
DISCOVERY_DROPIN="/etc/systemd/user/steamos-manager.service.d/50-axyl-deck.conf"

wifi_dongle_present() {
    local dev vendor product id
    for dev in /sys/bus/usb/devices/*; do
        [[ -r "$dev/idVendor" && -r "$dev/idProduct" ]] || continue
        vendor="$(<"$dev/idVendor")"
        product="$(<"$dev/idProduct")"
        for id in 0bda:c811 0bda:1a2b; do
            [[ "$vendor:$product" == "$id" ]] && return 0
        done
    done
    return 1
}

# Auto-detect so a plugged dongle keeps working across repairs. The RTL8811CU
# ids cover both the mass-storage mode (1a2b, before usb_modeswitch) and the
# network mode (c811).
if [[ $WIFI_MODE == auto ]]; then
    if wifi_dongle_present; then
        WIFI_MODE=yes
    else
        WIFI_MODE=no
    fi
fi
WIFI_ENABLED=0
if [[ $WIFI_MODE == yes ]]; then
    WIFI_ENABLED=1
fi

log()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

as_root() {
    if [[ $EUID -eq 0 ]]; then "$@"; else sudo "$@"; fi
}

READONLY_CHANGED=0

disable_readonly() {
    command -v steamos-readonly >/dev/null 2>&1 || return 0
    if steamos-readonly status >/dev/null 2>&1; then
        log "Temporarily disabling the SteamOS read-only root"
        as_root steamos-readonly disable
        READONLY_CHANGED=1
    fi
}

restore_readonly() {
    ((READONLY_CHANGED)) || return 0
    log "Re-enabling the SteamOS read-only root"
    if [[ $EUID -eq 0 ]]; then
        steamos-readonly enable \
            || warn "could not re-enable the read-only root"
    else
        sudo -n steamos-readonly enable \
            || warn "run 'sudo steamos-readonly enable' to restore the read-only root"
    fi
    READONLY_CHANGED=0
}

# ------------------------------------------------------------------ packages ---
install_packages() {
    log "Installing SteamOS packages (this can take a few minutes)"
    local avail_kb
    avail_kb=$(df -Pk / | awk 'NR==2 {print $4}')
    if (( avail_kb < 350 * 1024 )); then
        die "only $((avail_kb / 1024)) MB free on /; free space and re-run"
    fi
    (( avail_kb < 600 * 1024 )) && warn "only $((avail_kb / 1024)) MB free on /"

    command -v pacman >/dev/null 2>&1 || die "pacman is not available"

    # A SteamOS update replaces /usr, which also resets pacman's database under
    # /usr/lib/holo/pacmandb. Without a sync the packages no longer resolve.
    if ! pacman -Si hyprland >/dev/null 2>&1; then
        log "Refreshing the SteamOS package database"
        as_root pacman -Sy --noconfirm \
            || warn "pacman -Sy failed; the package transaction may fail"
    fi

    # The update also leaves the keyring initialized but empty, so pacman
    # cannot verify the downloaded packages.
    local keys
    keys="$(as_root pacman-key --list-keys 2>/dev/null || true)"
    if ! grep -q '^pub' <<<"$keys"; then
        log "Initializing the pacman keyring"
        as_root pacman-key --init
    fi
    as_root pacman-key --populate archlinux holo >/dev/null 2>&1 \
        || warn "could not populate the pacman keyring"

    local desired=(
        hyprland waybar foot rofi mako hyprlock hypridle
        grim slurp wl-clipboard cliphist hyprpicker rofi-emoji
        brightnessctl playerctl
        xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
        squeekboard
        ttf-jetbrains-mono ttf-nerd-fonts-symbols
        polkit-kde-agent
    )
    local pkgs=() p
    for p in "${desired[@]}"; do
        if pacman -Si "$p" >/dev/null 2>&1 || pacman -Q "$p" >/dev/null 2>&1; then
            pkgs+=("$p")
        else
            warn "package not available on this SteamOS image: $p"
        fi
    done
    ((${#pkgs[@]})) || die "none of the required packages are available"

    as_root install -d -o "$TARGET_USER" -g "$TARGET_GROUP" "$CACHE"
    if ! as_root pacman -S --needed --noconfirm --cachedir "$CACHE" "${pkgs[@]}"; then
        warn "package transaction failed; if the sync database is missing run:"
        warn "  sudo pacman -Sy"
        die "pacman failed"
    fi
    log "Packages kept in $CACHE so a later repair can work offline"
}

# ---------------------------------------------------------------------- wifi ---
install_wifi() {
    ((WIFI_ENABLED)) || return 0
    # Rebuilding takes a few minutes and repeatedly installing and removing the
    # headers; only do it when the running kernel has no patched module yet.
    if modinfo -k "$(uname -r)" rtw_8821cu >/dev/null 2>&1; then
        log "The patched rtw88 driver is already installed for $(uname -r)"
        return 0
    fi
    if ((SKIP_PACKAGES)); then
        warn "skipping the Wi-Fi driver because --no-packages was given"
        return 0
    fi
    local avail_kb
    avail_kb=$(df -Pk / | awk 'NR==2 {print $4}')
    if (( avail_kb < 400 * 1024 )); then
        warn "only $((avail_kb / 1024)) MB free on /; skipping the Wi-Fi driver build"
        warn "free space and run 'axyl-wifi install'"
        return 0
    fi
    log "Building the patched rtw88 driver for the USB Wi-Fi dongle"
    if ! AXYL_WIFI_ASSETS="$SCRIPT_DIR/wifi" \
            "$SCRIPT_DIR/bin/axyl-wifi" install --pkgcache "$CACHE"; then
        warn "the Wi-Fi driver could not be installed; the dongle stays unusable"
        warn "until 'axyl-wifi install' succeeds"
    fi
}

# --------------------------------------------------------------- gestures ---
install_gestures() {
    # Optional: without the plugins the session still runs, the bottom edge
    # swipe just opens the Rofi window list instead of the overview.
    local args=() runner=()
    ((SKIP_PACKAGES)) && args+=(--no-packages)
    [[ $EUID -eq 0 ]] || runner=(sudo)
    log "Building the touch gesture plugins (hyprgrass, hymission)"
    if "${runner[@]}" env AXYL_TARGET_USER="$TARGET_USER" AXYL_TARGET_HOME="$TARGET_HOME" \
            "$SCRIPT_DIR/bin/axyl-deck-gesture-plugins" ensure "${args[@]}"; then
        log "Touch gestures are ready"
    else
        warn "the touch gesture plugins could not be built"
        warn "the desktop still works; retry with: sudo axyl-deck-gesture-plugins build"
    fi
}

# -------------------------------------------------------------------- system ---
install_sddm_config() {
    # SDDM only looks in /usr/local/share/wayland-sessions and
    # /usr/share/wayland-sessions by default, and both live in the /usr image
    # that a SteamOS update replaces. Add the persistent /var directory.
    local dirs="$SESSION_DIR,/usr/local/share/wayland-sessions"
    dirs+=",/usr/share/wayland-sessions"
    local rendered
    rendered="$(mktemp)"
    cat >"$rendered" <<EOF
# Installed by the Axyl Deck installer. The session lives in /var so a SteamOS
# update cannot remove it.
[Wayland]
SessionDir=$dirs
EOF
    as_root install -d /etc/sddm.conf.d
    as_root install -m644 "$rendered" "$SDDM_CONFIG"
    rm -f "$rendered"
}

reload_user_manager() {
    # Only needed right away; the drop-in is read at the next login anyway.
    local uid bus
    uid="$(id -u "$TARGET_USER")"
    bus="/run/user/$uid/bus"
    [[ -S "$bus" ]] || return 0
    local session_env=(XDG_RUNTIME_DIR="/run/user/$uid"
                       DBUS_SESSION_BUS_ADDRESS="unix:path=$bus")
    as_root runuser -u "$TARGET_USER" -- env "${session_env[@]}" \
        systemctl --user daemon-reload \
        || warn "could not reload the user manager; log in again"
    as_root runuser -u "$TARGET_USER" -- env "${session_env[@]}" \
        systemctl --user try-restart steamos-manager.service \
        || warn "could not restart steamos-manager.service; log in again"
}

install_session_discovery() {
    # steamosctl asks steamos-manager for the session list, and that daemon
    # scans XDG_DATA_DIRS (not the user's data home). Its stock list is
    # entirely under /usr, which an update replaces, so add our /var directory.
    local data="${SESSION_DIR%/wayland-sessions}"
    local rendered
    rendered="$(mktemp)"
    cat >"$rendered" <<EOF
[Service]
Environment=XDG_DATA_DIRS=$data:/usr/local/share:/usr/share
EOF
    as_root install -d /etc/systemd/user/steamos-manager.service.d
    as_root install -m644 "$rendered" "$DISCOVERY_DROPIN"
    rm -f "$rendered"
    reload_user_manager
}

install_repair_service() {
    # The boot unit lives in /etc so a SteamOS update cannot remove it. It only
    # fires when the update replaced /usr and took the packaged binaries with
    # it; the staged installer then rebuilds the desktop before SDDM starts.
    local installer="$STATE/tree/steamdeck/install.sh"
    local script unit
    script="$(mktemp)"
    unit="$(mktemp)"

    cat >"$script" <<'EOF'
#!/usr/bin/env bash
# Rebuild the Axyl Deck after a SteamOS update replaced /usr.
# Written by steamdeck/install.sh; /etc survives SteamOS updates.
set -uo pipefail

TARGET_USER="@TARGET_USER@"
TARGET_HOME="@TARGET_HOME@"
STATE="$TARGET_HOME/.local/state/axyl-deck"
LOG="$STATE/repair.log"

mkdir -p "$STATE"
exec >>"$LOG" 2>&1
echo "=== axyl-deck-repair $(date -Is) ==="

WIFI_CONF=/etc/modprobe.d/axyl-rtw88.conf
WIFI_MISSING=0

# The gesture plugins are ABI-locked to Hyprland. An update that keeps the
# packages but changes the compositor leaves them unloadable, so compare the
# built ABI with the new one and repair when they differ. A build that already
# failed for this exact ABI is not retried on every boot.
GESTURE_PLUGINS="$TARGET_HOME/.local/share/axyl-deck/plugins"
GESTURES_STALE=0
# This unit runs as root, and Hyprland aborts before main() without
# XDG_RUNTIME_DIR, so give it a throwaway one.
hyprland_json() {
    local runtime
    runtime="$(mktemp -d "${TMPDIR:-/tmp}/axyl-hypr-version.XXXXXX")" || return 0
    XDG_RUNTIME_DIR="$runtime" Hyprland --version-json 2>/dev/null || true
    rm -rf "$runtime"
}
if command -v Hyprland >/dev/null 2>&1; then
    CURRENT_ABI="$(hyprland_json \
        | sed -n 's/.*"abiHash": *"\([^"]*\)".*/\1/p' | head -1)"
    BUILT_ABI="$(head -1 "$GESTURE_PLUGINS/abi" 2>/dev/null || true)"
    FAILED_ABI="$(head -1 "$GESTURE_PLUGINS/abi-failed" 2>/dev/null || true)"
    if [[ -n "$CURRENT_ABI" && "$FAILED_ABI" != "$CURRENT_ABI" \
          && ( "$CURRENT_ABI" != "$BUILT_ABI" || ! -f "$GESTURE_PLUGINS/hyprgrass.so" ) ]]; then
        echo "gesture plugins are not built for $CURRENT_ABI (built: ${BUILT_ABI:-never})"
        GESTURES_STALE=1
    fi
fi

# A SteamOS update replaces /usr and takes the out-of-tree rtw88 modules with
# it, but the blacklist in /etc survives. Without this the Deck boots with no
# Wi-Fi at all, so drop the blacklist and use the in-kernel driver until the
# installer has rebuilt the patched one.
if [[ -f "$WIFI_CONF" ]] && ! modinfo -k "$(uname -r)" rtw_8821cu >/dev/null 2>&1; then
    echo "out-of-tree rtw88 is missing; falling back to the in-kernel driver"
    mv "$WIFI_CONF" "$WIFI_CONF.disabled" 2>/dev/null || true
    modprobe rtw88_8822ce 2>/dev/null || true
    WIFI_MISSING=1
fi

if command -v Hyprland >/dev/null 2>&1 || command -v start-hyprland >/dev/null 2>&1; then
    if [[ $WIFI_MISSING -eq 0 && $GESTURES_STALE -eq 0 ]]; then
        echo "packages are present; nothing to repair"
        exit 0
    fi
    echo "the Wi-Fi driver or the gesture plugins need a rebuild; continuing"
fi

if command -v nm-online >/dev/null 2>&1; then
    nm-online -q --timeout=120 && echo "network is online" \
        || echo "network is not online; trying anyway"
fi

INSTALLER="@INSTALLER@"
if [[ ! -x "$INSTALLER" ]]; then
    echo "missing repair copy: $INSTALLER"
    exit 0
fi

"$INSTALLER" --repair --yes --user "$TARGET_USER"
rc=$?
echo "=== finished rc=$rc $(date -Is) ==="
exit "$rc"
EOF

    cat >"$unit" <<EOF
[Unit]
Description=Repair the Axyl Deck desktop after a SteamOS update
After=NetworkManager.service local-fs.target
Wants=NetworkManager.service
RequiresMountsFor=$TARGET_HOME
Before=sddm.service

[Service]
Type=oneshot
ExecStart=/etc/axyl-deck/repair.sh
# Rebuilding the Hyprland headers for the gesture plugins is the slow part.
TimeoutStartSec=2400
Nice=10

[Install]
WantedBy=multi-user.target
EOF

    sed -i \
        -e "s|@TARGET_USER@|$TARGET_USER|g" \
        -e "s|@TARGET_HOME@|$TARGET_HOME|g" \
        -e "s|@INSTALLER@|$installer|g" "$script"

    as_root install -d /etc/axyl-deck
    as_root install -m755 "$script" /etc/axyl-deck/repair.sh
    as_root install -m644 "$unit" /etc/systemd/system/axyl-deck-repair.service
    rm -f "$script" "$unit"

    if command -v systemctl >/dev/null 2>&1; then
        as_root systemctl daemon-reload || warn "could not reload systemd"
        as_root systemctl enable axyl-deck-repair.service >/dev/null 2>&1 \
            || warn "could not enable axyl-deck-repair.service"
    fi
}

remove_legacy_entries() {
    # Older versions installed into /usr, and one intermediate build used the
    # user's XDG data dir, which steamos-manager never scans. Drop those copies
    # so SDDM does not list the same session twice. /usr can be read-only, so
    # never abort on it.
    as_root rm -f /usr/share/wayland-sessions/axyl-hyprland.desktop \
        || warn "could not remove the legacy /usr session entry"
    as_root rm -f "$TARGET_HOME/.local/share/wayland-sessions/axyl-hyprland.desktop" \
        || warn "could not remove the legacy home session entry"
    as_root rmdir "$TARGET_HOME/.local/share/wayland-sessions" 2>/dev/null || true
    local name link
    for name in axyl-hyprland-session axyl-switch axyl-deck axyl-osk \
                axyl-powerd axyl-deck-input axyl-deck-launch axyl-wifi \
                axyl-deck-gesture axyl-deck-gesture-watch \
                axyl-deck-steam axyl-deck-steam-library \
                axyl-deck-gesture-plugins; do
        link="/usr/local/bin/$name"
        [[ -L "$link" ]] || continue
        [[ "$(readlink "$link")" == "$TARGET_HOME"/* ]] || continue
        as_root rm -f "$link" || warn "could not remove the legacy $link"
    done
}

install_system() {
    log "Installing the session entry, SDDM search path and repair service"
    local rendered
    remove_legacy_entries
    as_root install -d -m755 "$SESSION_DIR"
    # The root phase creates this for the package cache, and the user phase
    # writes the Steam artwork into it; without the ownership fix the artwork
    # step would fail on a root-owned directory.
    as_root install -d -o "$TARGET_USER" -g "$TARGET_GROUP" -m755 \
        "$TARGET_HOME/.local/share/axyl-deck"
    rendered="$(mktemp)"
    # SDDM does not expand $HOME in Exec, so render the absolute path.
    sed "s|^Exec=.*|Exec=$TARGET_HOME/.local/bin/axyl-hyprland-session|" \
        "$SCRIPT_DIR/system/wayland-sessions/axyl-hyprland.desktop" >"$rendered"
    as_root install -m644 "$rendered" "$SESSION_DIR/axyl-hyprland.desktop"
    rm -f "$rendered"

    install_sddm_config
    install_session_discovery
    install_repair_service
}

# ---------------------------------------------------------------------- user ---
backup_user() {
    [[ $REPAIR -eq 1 ]] && return 0
    local backup="$STATE/backup-$(date -u +%Y%m%dT%H%M%SZ)"
    local paths=() rel
    for rel in \
        .config/hypr .config/waybar .config/rofi .config/foot .config/theme \
        .config/mako .config/fastfetch .config/kitty \
        .local/bin/axyl-switch .local/bin/axyl-deck .local/bin/axyl-osk \
        .local/bin/axyl-powerd .local/bin/axyl-deck-launch \
        .local/bin/axyl-deck-input \
        .local/bin/axyl-deck-gesture .local/bin/axyl-deck-gesture-watch \
        .local/bin/axyl-deck-gesture-plugins \
        .local/bin/axyl-hyprland-session .local/bin/screenshot \
        .local/bin/start-audio.sh .local/bin/waybar-battery \
        .local/bin/waybar-power .local/bin/waybar-sensors \
        .local/bin/waybar-gpu .local/bin/waybar-updates \
        .local/bin/hypr-effects .local/bin/timer \
        .local/bin/axyl-deck-steam .local/bin/axyl-deck-steam-library \
        .local/share/axyl-deck/grid \
        .local/share/squeekboard/keyboards \
        "Desktop/Axyl Deck.desktop" \
        .local/share/applications/axyl-switch.desktop \
        .local/share/applications/axyl-deck-steam.desktop \
        .local/share/icons/hicolor/scalable/apps/axyl-deck.svg; do
        [[ -e "$TARGET_HOME/$rel" ]] && paths+=("$rel")
    done
    if ((${#paths[@]})); then
        mkdir -p "$backup"
        tar -C "$TARGET_HOME" -cf "$backup/user-config.tar" "${paths[@]}"
        log "Existing user files backed up to $backup"
    fi
    pacman -Q >"$STATE/packages-before.txt" 2>/dev/null || true
}

copy_configs() {
    log "Installing Hyprland, Waybar, Rofi, Foot and theme configuration"
    local dest="$TARGET_HOME/.config" dir
    mkdir -p "$dest"
    for dir in hypr waybar rofi foot theme mako fastfetch kitty; do
        [[ -d "$REPO_ROOT/skel/.config/$dir" ]] || continue
        mkdir -p "$dest/$dir"
        cp -a "$REPO_ROOT/skel/.config/$dir/." "$dest/$dir/"
    done
    # Deck-specific overlay: monitor/input/Steam config and the 1280x800
    # Foot/Rofi profiles. render.py adds the compact Waybar afterwards.
    cp -a "$SCRIPT_DIR/config/." "$dest/"

    local bin_dir="$TARGET_HOME/.local/bin"
    mkdir -p "$bin_dir"
    local helper
    for helper in screenshot start-audio.sh waybar-battery \
        waybar-power waybar-sensors waybar-gpu waybar-updates \
        battery-guard hypr-effects timer; do
        [[ -f "$REPO_ROOT/skel/.local/bin/$helper" ]] || continue
        install -m755 "$REPO_ROOT/skel/.local/bin/$helper" "$bin_dir/$helper"
    done
    for helper in "$SCRIPT_DIR"/bin/*; do
        [[ -f "$helper" ]] || continue
        install -m755 "$helper" "$bin_dir/$(basename "$helper")"
    done

    chmod 755 "$dest"/rofi/*.sh "$dest"/theme/*.py 2>/dev/null || true
    chmod 755 "$bin_dir"/axyl-* 2>/dev/null || true
}

install_keyboard_layout() {
    # The SteamOS squeekboard package ships the binary without its layout data,
    # so the keyboard stays blank unless we provide a layout ourselves.
    local src="$SCRIPT_DIR/share/squeekboard/us.yaml"
    [[ -f "$src" ]] || return 0
    local dest="$TARGET_HOME/.local/share/squeekboard/keyboards"
    mkdir -p "$dest"
    install -m644 "$src" "$dest/us.yaml"
}

install_desktop_entry() {
    local apps="$TARGET_HOME/.local/share/applications"
    local icons="$TARGET_HOME/.local/share/icons/hicolor/scalable/apps"
    local launcher="$TARGET_HOME/.local/bin/axyl-deck-launch"
    local src="$SCRIPT_DIR/system/applications/axyl-switch.desktop"
    local rendered
    mkdir -p "$apps" "$icons" "$TARGET_HOME/Desktop"
    # The desktop entry must not depend on ~/.local/bin being in PATH: KDE
    # starts it with the session's PATH, which does not include it everywhere.
    rendered="$(mktemp)"
    sed "s|^Exec=.*|Exec=\"$launcher\"|" "$src" >"$rendered"
    install -m644 "$rendered" "$apps/axyl-switch.desktop"
    install -m644 "$SCRIPT_DIR/system/axyl-deck.svg" "$icons/axyl-deck.svg"
    install -m755 "$rendered" "$TARGET_HOME/Desktop/Axyl Deck.desktop"
    rm -f "$rendered"

    if command -v gio >/dev/null 2>&1; then
        gio set "$TARGET_HOME/Desktop/Axyl Deck.desktop" metadata::trusted true \
            >/dev/null 2>&1 || true
    fi
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$apps" >/dev/null 2>&1 || true
    fi
}

install_steam_shortcut() {
    # The Steam library entry that hands Game Mode to this session. Steam is
    # normally running in Desktop Mode, so the helper hands the entry to the
    # running client through Valve's own steam://addnonsteamgame URL; with
    # Steam closed it rewrites shortcuts.vdf itself. Either way the entry is
    # re-checked and re-added by every repair.
    local art="$TARGET_HOME/.local/share/axyl-deck/grid"
    local file helper rc=0
    if ! install -d "$art" 2>/dev/null; then
        warn "cannot write $art; the library entry will have no artwork"
    fi
    for file in "$SCRIPT_DIR"/system/grid/*.png; do
        [[ -f "$file" ]] || continue
        install -m644 "$file" "$art/$(basename "$file")" 2>/dev/null \
            || warn "could not install $(basename "$file")"
    done

    helper="$TARGET_HOME/.local/bin/axyl-deck-steam-library"
    if [[ ! -x "$helper" ]]; then
        warn "the Steam library helper is missing; skipping the library entry"
        return 0
    fi
    log "Adding Axyl Deck to the Steam library"
    "$helper" add || rc=$?
    case "$rc" in
        0)  log "Axyl Deck is in the Steam library" ;;
        3)  log "Steam is running; the library entry was handed to Steam" ;;
        *)  warn "could not add the Steam library entry; see $STATE/steam.log" ;;
    esac
}

render_theme() {
    local render="$TARGET_HOME/.config/theme/render.py"
    [[ -x "$render" ]] || return 0
    # Persist the scope so a later manual `render.py` cannot repaint KDE.
    printf 'hypr\n' >"$TARGET_HOME/.config/theme/scope"
    log "Rendering the opencode palette (Hyprland files only)"
    AXYL_RENDER_SCOPE=hypr \
    AXYL_FONT_MONO="JetBrains Mono" \
    AXYL_FONT_ICON="Symbols Nerd Font" \
        "$render" || warn "render.py failed; the session will retry it"
}

stage_tree() {
    local stage="$STATE/tree"
    if [[ "$(readlink -f "$REPO_ROOT")" == "$(readlink -f "$stage" 2>/dev/null || true)" ]]; then
        return 0
    fi
    rm -rf "$stage"
    mkdir -p "$stage/skel/.config" "$stage/skel/.local/bin"
    local dir
    for dir in hypr waybar rofi foot theme mako fastfetch kitty; do
        [[ -d "$REPO_ROOT/skel/.config/$dir" ]] || continue
        cp -a "$REPO_ROOT/skel/.config/$dir" "$stage/skel/.config/"
    done
    local helper
    for helper in screenshot start-audio.sh waybar-battery \
        waybar-power waybar-sensors waybar-gpu waybar-updates \
        battery-guard hypr-effects timer; do
        [[ -f "$REPO_ROOT/skel/.local/bin/$helper" ]] || continue
        cp -a "$REPO_ROOT/skel/.local/bin/$helper" "$stage/skel/.local/bin/"
    done
    cp -a "$SCRIPT_DIR" "$stage/steamdeck"
    log "Repair copy staged at $stage"
}

validate() {
    local missing=()
    [[ -x "$TARGET_HOME/.local/bin/axyl-switch" ]] || missing+=("axyl-switch")
    [[ -x "$TARGET_HOME/.local/bin/axyl-powerd" ]] || missing+=("axyl-powerd")
    [[ -x "$TARGET_HOME/.local/bin/axyl-deck-input" ]] || missing+=("axyl-deck-input")
    [[ -x "$TARGET_HOME/.local/bin/axyl-deck-launch" ]] || missing+=("axyl-deck-launch")
    [[ -x "$TARGET_HOME/.local/bin/axyl-wifi" ]] || missing+=("axyl-wifi")
    [[ -x "$TARGET_HOME/.local/bin/axyl-deck-steam" ]] || missing+=("axyl-deck-steam")
    [[ -x "$TARGET_HOME/.local/bin/axyl-deck-steam-library" ]] \
        || missing+=("axyl-deck-steam-library")
    [[ -x "$TARGET_HOME/.local/bin/axyl-deck-gesture" ]] || missing+=("axyl-deck-gesture")
    [[ -x "$TARGET_HOME/.local/bin/axyl-deck-gesture-watch" ]] \
        || missing+=("axyl-deck-gesture-watch")
    [[ -f "$TARGET_HOME/.local/share/axyl-deck/plugins/hyprgrass.so" ]] \
        || warn "touch gestures are not built; run: sudo axyl-deck-gesture-plugins build"
    [[ -x "$TARGET_HOME/.config/rofi/powermenu.sh" ]] || missing+=("powermenu.sh")
    [[ -x "$TARGET_HOME/.config/rofi/display-sleep.sh" ]] || missing+=("display-sleep.sh")
    [[ -x "$TARGET_HOME/.config/rofi/waybar.sh" ]] || missing+=("waybar.sh")
    [[ -f "$TARGET_HOME/.config/hypr/hyprland.lua" ]] || missing+=("hyprland.lua")
    [[ -f "$TARGET_HOME/.config/hypr/conf/device.lua" ]] || missing+=("device.lua")
    [[ -x "$TARGET_HOME/.config/hypr/scripts/auto-rotate" ]] || missing+=("auto-rotate")
    [[ -f "$SESSION_DIR/axyl-hyprland.desktop" ]] || missing+=("session entry")
    [[ -f "$SDDM_CONFIG" ]] || missing+=("SDDM session dir")
    [[ -f "$DISCOVERY_DROPIN" ]] || missing+=("session discovery")
    [[ -f /etc/systemd/system/axyl-deck-repair.service ]] \
        || missing+=("repair service")
    [[ -x /etc/axyl-deck/repair.sh ]] || missing+=("repair script")
    if command -v Hyprland >/dev/null 2>&1 || command -v start-hyprland >/dev/null 2>&1; then :; else
        missing+=("hyprland binary")
    fi

    if ! command -v steamosctl >/dev/null 2>&1; then
        warn "steamosctl not found; session switching will not work"
    elif ! steamosctl get-valid-desktop-sessions 2>/dev/null | grep -q 'axyl-hyprland.desktop'; then
        warn "SteamOS does not list axyl-hyprland.desktop yet."
        warn "A reboot or 'sudo systemctl restart sddm' may be required."
    fi

    # Only a warning: Game Mode is still reachable from the app and the Power
    # menu, and the entry is re-added on the next repair.
    if [[ -x "$TARGET_HOME/.local/bin/axyl-deck-steam-library" ]]; then
        local library_rc=0
        "$TARGET_HOME/.local/bin/axyl-deck-steam-library" status >/dev/null 2>&1 \
            || library_rc=$?
        ((library_rc == 1)) \
            && warn "the Axyl Deck Steam library entry is missing; a repair adds it"
    fi

    if ((${#missing[@]})); then
        warn "missing after install: ${missing[*]}"
        return 1
    fi
    return 0
}

user_phase() {
    mkdir -p "$STATE"
    backup_user
    copy_configs
    install_keyboard_layout
    install_desktop_entry
    install_steam_shortcut
    render_theme
    stage_tree
    log "Setup complete"
    if validate; then
        echo
        echo "Switch now with:  axyl-switch hyprland"
        echo "Or open the app:  axyl-switch"
        echo "Return to Game Mode: axyl-switch game  (or reboot)"
    fi
}

# ---------------------------------------------------------------------- main ---
[[ -d "$REPO_ROOT/skel/.config" ]] || die "skel/.config not found in $REPO_ROOT"
[[ -d "$SCRIPT_DIR/config" ]] || die "steamdeck/config not found"

if [[ $EUID -eq 0 ]]; then
    if [[ "${AXYL_USER_PHASE:-0}" != "1" ]]; then
        [[ $USER_ONLY -eq 0 ]] || die "--user-only cannot be used as root without --user handling"
        if [[ $SKIP_PACKAGES -eq 0 ]]; then
            disable_readonly
            trap restore_readonly EXIT
            install_packages
        fi
        install_system
        install_wifi
        install_gestures
        log "Switching to $TARGET_USER for the user configuration"
        user_args=(--user-only --yes --user "$TARGET_USER")
        [[ $REPAIR -eq 1 ]] && user_args+=(--repair)
        if [[ $WIFI_MODE == yes ]]; then
            user_args+=(--wifi)
        else
            user_args+=(--no-wifi)
        fi
        rc=0
        runuser -u "$TARGET_USER" -- \
            env HOME="$TARGET_HOME" AXYL_USER_PHASE=1 \
            "$0" "${user_args[@]}" || rc=$?
        exit "$rc"
    fi
    user_phase
    exit 0
fi

if [[ $USER_ONLY -eq 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "sudo is required for packages and the session entry"
    if [[ $SKIP_PACKAGES -eq 0 ]]; then
        disable_readonly
        trap restore_readonly EXIT
        install_packages
    fi
    install_system
    install_wifi
    install_gestures
fi

user_phase
