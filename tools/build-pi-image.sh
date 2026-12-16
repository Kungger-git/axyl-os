#!/usr/bin/env bash
# Runs inside the aarch64 builder container. Creates the 8 GiB raw image,
# installs Arch Linux ARM into it, seals it, and writes it to $AXYL_OUT.
set -euo pipefail

SRC="${AXYL_SRC:-/src}"
OUT="${AXYL_OUT:-/out}"
VERSION="${AXYL_VERSION:?AXYL_VERSION is required}"
IMAGE_NAME="axyl-pi-${VERSION}-aarch64.img"
SIZE="${AXYL_IMAGE_SIZE:-8G}"
XZ_LEVEL="${AXYL_XZ_LEVEL:-6}"
RAW="/tmp/${IMAGE_NAME}"

ACCENT='\e[38;2;217;119;87m'
GREEN='\e[38;2;80;250;123m'
RED='\e[38;2;255;85;85m'
MUTED='\e[38;2;110;114;144m'
RESET='\e[0m'

info() { echo -e "${ACCENT}==> ${RESET}$*"; }
ok()   { echo -e "${GREEN} ok ${RESET}$*"; }
warn() { echo -e "${RED} !  ${RESET}$*" >&2; }
die()  { echo -e "${RED}ERR ${RESET}$*" >&2; exit 1; }
note() { echo -e "${MUTED}    $*${RESET}"; }

[[ "$(uname -m)" == "aarch64" ]] \
    || die "This build must run on aarch64 (use an arm64 host or the arm64 runner)"
[[ -f "$SRC/pi/packages" ]] || die "Missing $SRC/pi/packages"

info "Preparing the builder (keyring + build tooling)"
pacman-key --init >/dev/null 2>&1
pacman-key --populate archlinuxarm >/dev/null 2>&1
install -Dm644 "$SRC/pi/pacman.conf" /etc/pacman.conf
install -Dm644 "$SRC/pi/mirrorlist" /etc/pacman.d/mirrorlist
pacman -Sy --noconfirm >/dev/null

# Refresh the keyring before anything else: a packager key rotation after the
# tarball was cut would otherwise abort the upgrade with an unknown-key error.
pacman -S --noconfirm --needed archlinuxarm-keyring >/dev/null
pacman-key --populate archlinuxarm >/dev/null 2>&1

# The -latest tarball is a rolling snapshot that lags the repositories. A full
# upgrade is what reconciles renamed packages -- on 2026-11-10 ALARM split
# openssl into openssl (4.x) and openssl-3 (3.5 LTS), and pacman only honours
# `replaces` during an upgrade, so a plain -S dies with "exists in filesystem".
# The kernel and firmware are ignored: the builder never boots them, and their
# mkinitcpio hooks are the only fragile part of an upgrade inside a container.
pacman -Su --noconfirm --ignore linux-aarch64,linux-firmware \
    --overwrite '/usr/lib/libcrypto.so.3' \
    --overwrite '/usr/lib/libssl.so.3' >/dev/null

pacman -S --noconfirm --needed \
    arch-install-scripts dosfstools e2fsprogs parted gptfdisk cloud-utils xz \
    util-linux psmisc >/dev/null
ok "Builder ready"

WORK="$(mktemp -d /tmp/axyl-pi-build-XXXXXX)"
ROOT="$WORK/root"
LOOP=""
mkdir -p "$ROOT"

unmount_tree() {
    local target="$1" _
    for _ in {1..5}; do
        umount "$target" 2>/dev/null && return 0
        sleep 1
    done
    umount -l "$target" 2>/dev/null || true
}

cleanup() {
    set +e
    umount -R "$ROOT" 2>/dev/null
    # A leftover chroot bind mount (/proc, /sys, /dev) keeps the root busy and
    # would otherwise abort the removal of $WORK.
    mountpoint -q "$ROOT" && umount -Rl "$ROOT" 2>/dev/null
    [[ -n "$LOOP" ]] && losetup -d "$LOOP" 2>/dev/null
    rm -rf "$WORK" "$RAW"
}
trap cleanup EXIT

info "Creating a $SIZE sparse image"
truncate -s "$SIZE" "$RAW"

parted -s "$RAW" mklabel msdos
# `unit` is per-invocation in parted: without it here, "513" means 513 MB
# (decimal), which lands inside partition 1 and aborts the mkpart.
parted -s "$RAW" unit MiB mkpart primary fat32 1 513
parted -s "$RAW" set 1 boot on
parted -s "$RAW" unit MiB mkpart primary ext4 513 100%

LOOP="$(losetup -Pf --show "$RAW")"

# Docker mounts a private tmpfs over /dev, so devtmpfs never publishes the
# partition nodes even though the kernel did scan them. Create them by hand
# from the major:minor the kernel assigned.
for part in 1 2; do
    sysdev="/sys/class/block/$(basename "$LOOP")/$(basename "$LOOP")p$part/dev"
    for _ in {1..25}; do [[ -r "$sysdev" ]] && break; sleep 0.2; done
    [[ -r "$sysdev" ]] || die "Kernel did not scan partition $part of $LOOP"
    if [[ ! -e "${LOOP}p$part" ]]; then
        majmin="$(cat "$sysdev")"
        mknod "${LOOP}p$part" b "${majmin%:*}" "${majmin#*:}"
    fi
done
mkfs.fat -F32 -n AXYLBOOT "${LOOP}p1"
# No reserved blocks: the root is a fixed 7.5 GiB that grows to the card on
# first boot, so the 5% root reserve is 384 MiB of unusable space in the image.
mkfs.ext4 -F -m 0 -L AXYLROOT "${LOOP}p2"

mount "${LOOP}p2" "$ROOT"
mkdir -p "$ROOT/boot"
mount "${LOOP}p1" "$ROOT/boot"
ok "Partitioned and mounted ${LOOP}"

# ALARM mirrors for pacstrap and for the installed system.
install -Dm644 "$SRC/pi/mirrorlist" /etc/pacman.d/mirrorlist
install -Dm644 "$SRC/pi/mirrorlist" "$ROOT/etc/pacman.d/mirrorlist"

mapfile -t PKGS < <(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$SRC/pi/packages")
(( ${#PKGS[@]} > 0 )) || die "pi/packages is empty"

# pacstrap downloads into the target's own cache, and pacman's free-space check
# counts those ~1.2 GiB of package files against the 7.5 GiB root before it
# unpacks anything. Bind the builder's cache over it so the downloads stay on
# the host filesystem and the check sees the real install size.
HOST_CACHE=/var/cache/pacman/pkg
mkdir -p "$HOST_CACHE" "$ROOT/var/cache/pacman/pkg"
mount --bind "$HOST_CACHE" "$ROOT/var/cache/pacman/pkg"

info "Installing ${#PKGS[@]} packages (this takes a while)"
pacstrap -C "$SRC/pi/pacman.conf" -K "$ROOT" "${PKGS[@]}"

umount "$ROOT/var/cache/pacman/pkg"

# pacman ships its own pacman.conf/mirrorlist; keep the Axyl ones.
install -Dm644 "$SRC/pi/pacman.conf" "$ROOT/etc/pacman.conf"
install -Dm644 "$SRC/pi/mirrorlist" "$ROOT/etc/pacman.d/mirrorlist"

info "Copying skel and the Pi overlay"
# Do not let the checkout's uid/gid leak into the image. Plain cp -a would
# chown the destination / and /usr directories and follow the
# /etc/os-release symlink into /usr/lib/os-release.
cp -a --no-preserve=ownership "$SRC/skel/." "$ROOT/etc/skel/"
cp -a --no-preserve=ownership "$SRC/pi/rootfs/." "$ROOT/"
chown root:root "$ROOT" "$ROOT/usr" "$ROOT/usr/lib/os-release"
chmod 0755 "$ROOT/usr"
chmod 0644 "$ROOT/usr/lib/os-release"
chown -R root:root "$ROOT/etc" "$ROOT/usr/local"

install -Dm644 "$SRC/pi/boot/config.txt" "$ROOT/usr/local/share/axyl/config.txt"
install -Dm644 "$SRC/pi/boot/cmdline.txt" "$ROOT/usr/local/share/axyl/cmdline.txt"
install -Dm644 "$SRC/pi/packages.target" "$ROOT/usr/local/share/axyl/packages.target"
install -Dm644 "$SRC/pi/boot/overlays/axyl-waveshare35.dtbo" \
    "$ROOT/usr/local/share/axyl/axyl-waveshare35.dtbo"

install -Dm755 "$SRC/pi/customize_rootfs.sh" "$ROOT/root/customize_rootfs.sh"
info "Configuring the image (locale, user, services, initramfs)"
arch-chroot "$ROOT" /root/customize_rootfs.sh
rm -f "$ROOT/root/customize_rootfs.sh"

# The checkout uid leaking into the root filesystem breaks sshd's
# AuthorizedKeysCommand check and makes systemd-tmpfiles reject / and /usr.
for path in "$ROOT" "$ROOT/usr" "$ROOT/usr/lib/os-release" "$ROOT/etc" \
            "$ROOT/usr/local/bin"; do
    owner="$(stat -c '%u:%g' "$path")"
    [[ "$owner" == "0:0" ]] \
        || die "Non-root ownership on ${path#$ROOT}: $owner"
done
[[ "$(stat -c '%a' "$ROOT/usr")" == "755" ]] \
    || die "Unexpected mode $(stat -c '%a' "$ROOT/usr") on /usr"

# linux-aarch64 installs every vendor's device trees under /boot/dtbs, but the
# Pi firmware only looks for the board DTB at the root of the boot partition.
compgen -G "$ROOT/boot/dtbs/broadcom/*.dtb" >/dev/null \
    || die "Missing Broadcom device trees in /boot/dtbs/broadcom"
cp -f "$ROOT"/boot/dtbs/broadcom/*.dtb "$ROOT/boot/"

PARTUUID="$(blkid -s PARTUUID -o value "${LOOP}p2")"
[[ -n "$PARTUUID" ]] || die "Could not read the root PARTUUID"
BOOT_PARTUUID="$(blkid -s PARTUUID -o value "${LOOP}p1")"
[[ -n "$BOOT_PARTUUID" ]] || die "Could not read the boot PARTUUID"
cat > "$ROOT/etc/fstab" <<EOF
PARTUUID=$PARTUUID / ext4 rw,noatime 0 1
PARTUUID=$BOOT_PARTUUID /boot vfat rw,fmask=0077,dmask=0077 0 2
EOF
chmod 0644 "$ROOT/etc/fstab"
install -Dm644 "$SRC/pi/boot/config.txt" "$ROOT/boot/config.txt"
install -Dm644 "$SRC/pi/boot/overlays/axyl-waveshare35.dtbo" \
    "$ROOT/boot/overlays/axyl-waveshare35.dtbo"
sed "s/@PARTUUID@/$PARTUUID/" "$SRC/pi/boot/cmdline.txt" > "$ROOT/boot/cmdline.txt"
chmod 0644 "$ROOT/boot/cmdline.txt"
ok "Boot configuration written (PARTUUID $PARTUUID)"

# Fail the build here rather than shipping an unbootable card.
for f in Image initramfs-linux.img config.txt cmdline.txt start4.elf fixup4.dat \
         bcm2711-rpi-4-b.dtb; do
    [[ -e "$ROOT/boot/$f" ]] || die "Missing /boot/$f in the built image"
done
[[ -e "$ROOT/boot/overlays/vc4-kms-v3d.dtbo" ]] \
    || die "Missing the vc4-kms-v3d overlay (raspberrypi-overlays)"
[[ -e "$ROOT/boot/overlays/axyl-waveshare35.dtbo" ]] \
    || die "Missing the axyl-waveshare35 overlay"
[[ -e "$ROOT/boot/bcm2712-rpi-5-b.dtb" ]] \
    || warn "Pi 5 device tree missing; Pi 5 will not boot"

sync
# pacman-key leaves gpg-agent/dirmngr running inside the chroot. They keep the
# root mount open, so the umount would fail after the image is already sealed.
fuser -km "$ROOT/boot" >/dev/null 2>&1 || true
fuser -km "$ROOT" >/dev/null 2>&1 || true
unmount_tree "$ROOT/boot"
unmount_tree "$ROOT"
for _ in {1..10}; do
    losetup -d "$LOOP" 2>/dev/null && { LOOP=""; break; }
    sleep 1
done

info "Compressing with xz -$XZ_LEVEL"
mkdir -p "$OUT"
xz "-$XZ_LEVEL" -T0 -k "$RAW"
mv "$RAW.xz" "$OUT/$IMAGE_NAME.xz"
( cd "$OUT" && sha256sum "$IMAGE_NAME.xz" > "$IMAGE_NAME.xz.sha256" )

SHA="$(cut -d' ' -f1 "$OUT/$IMAGE_NAME.xz.sha256")"
cat > "$OUT/axyl-pi-manifest.txt" <<EOF
variant=pi
version=$VERSION
image=$IMAGE_NAME.xz
sha256=$SHA
arch=aarch64
built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
profile=axyl-pi
EOF

ok "Image written to $OUT/$IMAGE_NAME.xz"
note "sha256: $SHA"
