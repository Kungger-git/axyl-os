#!/usr/bin/env bash
# Usage: sudo ./flash.sh [path/to/image.img.xz] [--no-verify] [--no-wifi]
# Writes an Axyl Raspberry Pi image to an SD card or USB drive. Internal disks
# are never listed, the checksum is verified, and the written data is read back.
# The host's active Wi-Fi credentials are seeded onto the boot partition so the
# Pi joins that network on first boot; --no-wifi skips that step.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_ROOT="$SCRIPT_DIR/axyl-out/pi"

ACCENT='\e[38;2;217;119;87m'
GREEN='\e[38;2;80;250;123m'
RED='\e[38;2;255;85;85m'
MUTED='\e[38;2;110;114;144m'
FG='\e[38;2;230;225;216m'
BOLD='\e[1m'
RESET='\e[0m'

info() { echo -e "${ACCENT}==> ${RESET}$*"; }
ok()   { echo -e "${GREEN} ok ${RESET}$*"; }
err()  { echo -e "${RED}ERR ${RESET}$*" >&2; exit 1; }
warn() { echo -e "${RED} !  ${RESET}$*"; }
note() { echo -e "${MUTED}    $*${RESET}"; }

VERIFY=1
WIFI=1
IMAGE=""
for arg in "$@"; do
    case "$arg" in
        --no-verify) VERIFY=0 ;;
        --no-wifi) WIFI=0 ;;
        -h|--help)
            sed -n '2,6p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        -*) err "Unknown option: $arg" ;;
        *)  IMAGE="$arg" ;;
    esac
done

[[ $EUID -eq 0 ]] || err "Run as root: sudo ./flash.sh"

# ── Select image ─────────────────────────────────────────────────────────────
if [[ -z "$IMAGE" ]]; then
    mapfile -t IMAGES < <(
        find "$IMAGE_ROOT" -maxdepth 1 -type f \( -name 'axyl-pi-*.img.xz' -o -name 'axyl-pi-*.img' \) \
            -printf '%T@ %p\n' 2>/dev/null | sort -n | cut -d' ' -f2-
    )
    [[ ${#IMAGES[@]} -gt 0 ]] || err "No Pi image found under $IMAGE_ROOT. Run ./build.sh first."
    IMAGE="${IMAGES[-1]}"
    if [[ ${#IMAGES[@]} -gt 1 ]]; then
        note "Multiple images found; using the newest: $(basename "$IMAGE")"
        note "Override with: sudo ./flash.sh /path/to/file.img.xz"
    fi
fi
[[ -f "$IMAGE" ]] || err "Image not found: $IMAGE"
IMAGE_NAME="$(basename "$IMAGE")"

if [[ "$IMAGE" == *.xz ]]; then
    IMAGE_BYTES="$(xz --robot -l "$IMAGE" | awk '$1 == "totals" { print $5 }')"
else
    IMAGE_BYTES="$(stat -c%s "$IMAGE")"
fi
[[ "$IMAGE_BYTES" =~ ^[0-9]+$ ]] || err "Could not determine the uncompressed image size"

clear
echo -e "${ACCENT}"
cat <<'BANNER'
     _   __  ____  __
    / | / / / /\ \/ /
   /  |/ / / /  \  /
  / /|  / / /___/ /
 /_/ |_/_/_____/_/
BANNER
echo -e "${MUTED}         SD Card Flasher${RESET}"
echo ""
note "Image : $IMAGE_NAME"
note "Size  : $((IMAGE_BYTES / 1024 / 1024)) MiB uncompressed"
echo ""

# ── Verify checksum ──────────────────────────────────────────────────────────
SHA_FILE="$IMAGE.sha256"
if [[ -f "$SHA_FILE" ]]; then
    info "Verifying SHA-256..."
    if (cd "$(dirname "$IMAGE")" && sha256sum -c "$(basename "$SHA_FILE")"); then
        ok "Checksum verified"
    else
        err "Checksum verification failed; refusing to flash"
    fi
else
    warn "No checksum file found next to $IMAGE_NAME; skipping verification"
fi
echo ""

# ── Never offer the live/root disk ───────────────────────────────────────────
ROOT_SOURCE="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
ROOT_DRIVE=""
if [[ -b "$ROOT_SOURCE" ]]; then
    ROOT_DRIVE="$(lsblk -no PKNAME "$ROOT_SOURCE" 2>/dev/null | head -n1 | tr -d '[:space:]')"
    [[ -n "$ROOT_DRIVE" ]] && ROOT_DRIVE="/dev/$ROOT_DRIVE" || ROOT_DRIVE="$ROOT_SOURCE"
fi

# ── Enumerate SD cards and USB disks ─────────────────────────────────────────
info "Available SD cards and USB disks:"
echo ""
printf "  ${MUTED}%-4s  %-14s  %-8s  %s${RESET}\n" "Sel" "Device" "Size" "Model"
printf "  ${MUTED}%-4s  %-14s  %-8s  %s${RESET}\n" "---" "------" "----" "-----"

declare -a TARGETS=()
while read -r name size tran type model; do
    [[ "$type" == "disk" ]] || continue
    case "$name" in loop*|sr*|zram*|nbd*|mmcblk*boot*|mmcblk*rpmb) continue ;; esac
    [[ "$tran" == "usb" || "$name" == mmcblk* ]] || continue
    dev="/dev/$name"
    [[ "$dev" == "$ROOT_DRIVE" ]] && continue
    # Empty card-reader slots report 0 bytes and can never hold the image.
    bytes="$(blockdev --getsize64 "$dev" 2>/dev/null || echo 0)"
    (( bytes > 0 )) || continue
    TARGETS+=("$dev")
    printf "  ${ACCENT}[%-2d]${RESET}  ${BOLD}%-14s${RESET}  ${FG}%-8s${RESET}  ${MUTED}%s${RESET}\n" \
        "${#TARGETS[@]}" "$dev" "$size" "${model:-Unknown}"
done < <(lsblk -dno NAME,SIZE,TRAN,TYPE,MODEL 2>/dev/null)

echo ""
[[ ${#TARGETS[@]} -gt 0 ]] \
    || err "No SD card or USB disk found. Insert the card (internal disks are never listed)."

# ── Select device ───────────────────────────────────────────────────────────
echo -ne "${ACCENT}Select target [1-${#TARGETS[@]}]: ${RESET}"
read -r choice
[[ "$choice" =~ ^[0-9]+$ ]] || err "Invalid selection"
(( choice >= 1 && choice <= ${#TARGETS[@]} )) || err "Invalid selection"

TARGET_DEV="${TARGETS[$((choice - 1))]}"
TARGET_BYTES="$(blockdev --getsize64 "$TARGET_DEV" 2>/dev/null || echo 0)"
TARGET_SIZE="$(lsblk -dno SIZE "$TARGET_DEV" | tr -d '[:space:]')"

if (( TARGET_BYTES > 0 && TARGET_BYTES < IMAGE_BYTES )); then
    err "Target is too small: image needs $((IMAGE_BYTES / 1024 / 1024)) MiB, device is $TARGET_SIZE"
fi

# ── Final confirmation ──────────────────────────────────────────────────────
echo ""
warn "This will overwrite $TARGET_DEV ($TARGET_SIZE) with $IMAGE_NAME."
echo -ne "${ACCENT}Type FLASH to continue: ${RESET}"
read -r confirmation
[[ "$confirmation" == "FLASH" ]] || err "Aborted"

info "Unmounting partitions on $TARGET_DEV..."
while IFS= read -r part; do
    [[ -n "$part" ]] || continue
    umount "/dev/$part" 2>/dev/null || true
done < <(lsblk -lno NAME "$TARGET_DEV" | tail -n +2)

echo ""
info "Writing to $TARGET_DEV -- do not remove the device..."
echo ""
if [[ "$IMAGE" == *.xz ]]; then
    xz -dc "$IMAGE" | dd of="$TARGET_DEV" bs=4M conv=fsync status=progress
else
    dd if="$IMAGE" of="$TARGET_DEV" bs=4M conv=fsync status=progress
fi
sync

if (( VERIFY )); then
    echo ""
    info "Reading back the written image (this takes a few minutes)..."
    if [[ "$IMAGE" == *.xz ]]; then
        expected="$(xz -dc "$IMAGE" | sha256sum | cut -d' ' -f1)"
    else
        expected="$(sha256sum "$IMAGE" | cut -d' ' -f1)"
    fi
    actual="$(head -c "$IMAGE_BYTES" "$TARGET_DEV" | sha256sum | cut -d' ' -f1)"
    [[ "$expected" == "$actual" ]] || err "Read-back verification failed; re-flash the card"
    ok "Read-back verified"
fi

# ── Seed the host's Wi-Fi credentials ───────────────────────────────────────
# Written after read-back verification because the seed lands inside the
# hashed region of the boot partition. axyl-seed applies it on first boot and
# deletes the file once the Pi joins the network.
seed_wifi() {
    local dev conn keymgmt ssid psk start loop mnt
    if ! command -v nmcli >/dev/null 2>&1; then
        warn "nmcli not found; the Pi will boot without Wi-Fi until you seed it"
        return 0
    fi
    dev="$(nmcli -t -f DEVICE,TYPE,STATE dev status 2>/dev/null \
        | awk -F: '$2 == "wifi" && $3 == "connected" { print $1; exit }')"
    if [[ -z "$dev" ]]; then
        warn "No active Wi-Fi connection; the Pi will boot without Wi-Fi"
        return 0
    fi
    conn="$(nmcli -g GENERAL.CONNECTION device show "$dev" 2>/dev/null | head -n1)"
    keymgmt="$(nmcli -g 802-11-wireless-security.key-mgmt connection show "$conn" 2>/dev/null || true)"
    if [[ "$keymgmt" != "wpa-psk" ]]; then
        warn "Wi-Fi profile '$conn' is not WPA-PSK; skipping the seed"
        return 0
    fi
    ssid="$(nmcli -s -g 802-11-wireless.ssid connection show "$conn" 2>/dev/null || true)"
    psk="$(nmcli -s -g 802-11-wireless-security.psk connection show "$conn" 2>/dev/null || true)"
    if [[ -z "$ssid" || -z "$psk" ]]; then
        warn "Could not read the Wi-Fi secret for '$conn'; skipping the seed"
        return 0
    fi
    start="$(sfdisk -d "$TARGET_DEV" 2>/dev/null \
        | sed -n 's/.*start= *\([0-9][0-9]*\).*/\1/p' | head -n1)"
    if [[ ! "$start" =~ ^[0-9]+$ ]]; then
        warn "Could not locate the boot partition; skipping the seed"
        return 0
    fi
    # A desktop may automount the new partitions; the loop mount below must be
    # the only writer.
    udevadm settle 2>/dev/null || true
    while IFS= read -r mp; do
        [[ -n "$mp" ]] && umount "$mp" 2>/dev/null || true
    done < <(lsblk -lno MOUNTPOINT "$TARGET_DEV" 2>/dev/null)
    mnt="$(mktemp -d)"
    if ! loop="$(losetup -f --show -o $((start * 512)) "$TARGET_DEV" 2>/dev/null)"; then
        warn "Could not attach a loop device; skipping the seed"
        rmdir "$mnt"
        return 0
    fi
    if mount -t vfat "$loop" "$mnt"; then
        printf 'ssid="%s"\npsk="%s"\n' "$ssid" "$psk" > "$mnt/wpa_supplicant.conf"
        sync
        umount "$mnt"
        ok "Wi-Fi credentials seeded for '$ssid'"
        note "The Pi joins it on first boot and deletes the seed file after."
    else
        warn "Could not mount the boot partition; skipping the seed"
    fi
    rmdir "$mnt" 2>/dev/null || true
    losetup -d "$loop" 2>/dev/null || true
}

if (( WIFI )); then
    echo ""
    info "Seeding the host's Wi-Fi credentials..."
    seed_wifi
fi

echo ""
ok "Flash complete. $TARGET_DEV is ready to boot."
note "Insert the card in the Pi and power on. First boot grows the root filesystem."
