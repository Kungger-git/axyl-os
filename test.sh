#!/usr/bin/env bash
# test.sh -- boot a built Axyl Pi image in QEMU.
#
# This is a userspace smoke test: QEMU does not emulate the VideoCore
# firmware, so config.txt/start4.elf are bypassed. The kernel and initramfs
# are read from the image's FAT partition and booted under -M virt with the
# raw image as a virtio disk. Real firmware/Pi 5/NVMe testing needs hardware.
#
#   ./test.sh                 # newest image, serial console
#   ./test.sh --graphical     # virtio-gpu + GTK window (text console)
#   ./test.sh --dry-run       # print the QEMU command
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
IMAGE=""
GRAPHICAL=0
DRY_RUN=0
MEM=2048
CPUS=2

info() { printf '\033[36m==> \033[0m%s\n' "$*"; }
die()  { printf '\033[31mERR \033[0m%s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: ./test.sh [IMAGE] [options]

  --graphical   virtio-gpu + GTK window instead of -nographic
  --mem MB      guest RAM in MiB (default 2048)
  --cpus N      vCPU count (default 2)
  --dry-run     print the QEMU command and exit
  -h, --help    this text
EOF
}

while (($#)); do
    case "$1" in
        --graphical) GRAPHICAL=1 ;;
        --mem) MEM="${2:?}"; shift ;;
        --cpus) CPUS="${2:?}"; shift ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) usage; exit 0 ;;
        -*) die "unknown option: $1" ;;
        *) IMAGE="$1" ;;
    esac
    shift
done

if [[ -z "$IMAGE" ]]; then
    IMAGE="$(find "$REPO_DIR/axyl-out/pi" -maxdepth 1 -type f -name 'axyl-pi-*.img*' \
        -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -n1 | cut -d' ' -f2-)"
    [[ -n "$IMAGE" ]] || die "no image under axyl-out/pi -- run ./build.sh first"
fi
[[ -f "$IMAGE" ]] || die "image not found: $IMAGE"

command -v qemu-system-aarch64 >/dev/null \
    || die "qemu-system-aarch64 is missing (pacman -S qemu-system-aarch64 / apt install qemu-system-arm)"
command -v sfdisk >/dev/null || die "sfdisk is missing (util-linux)"
command -v mcopy >/dev/null || die "mtools is missing (pacman -S mtools / apt install mtools)"

WORK="$(mktemp -d /tmp/axyl-pi-test-XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if [[ "$IMAGE" == *.xz ]]; then
    info "Decompressing $IMAGE (this needs 8 GiB free)"
    xz -dc "$IMAGE" > "$WORK/disk.img"
    DISK="$WORK/disk.img"
else
    DISK="$IMAGE"
fi

START="$(sfdisk -d "$DISK" | sed -n 's/.*: *start= *\([0-9][0-9]*\).*/\1/p' | head -n1)"
[[ -n "$START" ]] || die "could not find the boot partition in $DISK"
OFFSET=$((START * 512))

info "Extracting kernel and initramfs from the FAT partition"
mcopy -n -i "$DISK@@$OFFSET" ::/Image "$WORK/Image" \
    || die "Image not found on the boot partition"
mcopy -n -i "$DISK@@$OFFSET" ::/initramfs-linux.img "$WORK/initramfs.img" \
    || die "initramfs-linux.img not found on the boot partition"

QEMU=(qemu-system-aarch64
    -M virt -cpu cortex-a72 -m "$MEM" -smp "$CPUS"
    -kernel "$WORK/Image" -initrd "$WORK/initramfs.img"
    -drive "if=none,id=root,format=raw,file=$DISK"
    -device virtio-blk-pci,drive=root)

if (( GRAPHICAL )); then
    QEMU+=(-append "root=/dev/vda2 rw rootwait quiet console=tty1"
           -device virtio-gpu-pci -display gtk,gl=on)
else
    QEMU+=(-append "root=/dev/vda2 rw rootwait console=ttyAMA0"
           -nographic)
fi

if (( DRY_RUN )); then
    printf '%q ' "${QEMU[@]}"; echo
    exit 0
fi

info "Booting the image under -M virt (userspace only; no Pi firmware)"
exec "${QEMU[@]}"
