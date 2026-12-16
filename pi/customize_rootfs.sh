#!/usr/bin/env bash
# Runs inside the aarch64 chroot after pacstrap, before the image is sealed.
set -euo pipefail

# ── Keyring (must be first) ──────────────────────────────────────────────────
pacman-key --init
pacman-key --populate archlinuxarm

# The image overlay is copied from the checkout; restore the standard root
# ownership/modes before anything relies on paths being safe for root.
chown root:root / /usr /usr/lib/os-release
chmod 0755 /usr
chmod 0644 /usr/lib/os-release

# ── Locale, timezone, hostname ───────────────────────────────────────────────
echo 'en_US.UTF-8 UTF-8' > /etc/locale.gen
locale-gen
echo 'LANG=en_US.UTF-8' > /etc/locale.conf
echo 'KEYMAP=us' > /etc/vconsole.conf
ln -sf /usr/share/zoneinfo/Asia/Manila /etc/localtime
# No RTC on the Pi; a failure here is expected and harmless.
hwclock --systohc >/dev/null 2>&1 || true

printf 'axyl\n' > /etc/hostname
cat > /etc/hosts <<'EOF'
127.0.0.1   localhost
::1         localhost
127.0.1.1   axyl.localdomain axyl
EOF

# ── Branding ─────────────────────────────────────────────────────────────────
# Arch ships /etc/os-release as a symlink to /usr/lib/os-release, so the overlay
# copy may already have written the branding into the real file; installing over
# it would then fail with "same file".
if [[ ! /etc/os-release -ef /usr/lib/os-release ]]; then
    install -Dm644 /etc/os-release /usr/lib/os-release
fi
grep -qx 'IMAGE_ID=axyl-pi' /usr/lib/os-release \
    || { echo "os-release branding missing" >&2; exit 1; }

# ── Services ─────────────────────────────────────────────────────────────────
systemctl enable NetworkManager.service getty@tty1.service \
    bluetooth.service systemd-timesyncd.service fstrim.timer \
    earlyoom.service axyl-growroot.service axyl-seed.service sshd.service
systemctl disable NetworkManager-wait-online.service getty@tty2.service \
    || true
systemctl set-default multi-user.target

# ── User ─────────────────────────────────────────────────────────────────────
for g in wheel audio video render input storage optical network; do
    getent group "$g" >/dev/null || groupadd "$g"
done
useradd -m -G wheel,audio,video,render,input,storage,optical,network \
    -s /bin/zsh axyl
# useradd copies /etc/skel, but the copy has been observed to miss files.
# Sync the tree explicitly so the shell and editor configs are complete.
cp -a /etc/skel/. /home/axyl/
chown -R axyl:axyl /home/axyl
printf 'axyl:axyl\n' | chpasswd
usermod -L root >/dev/null 2>&1 || true

# The image uses the documented password, so sudo is passwordless here;
# axyl-install writes a password-requiring rule for installed systems.
printf '%%wheel ALL=(ALL:ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/10-wheel
chmod 0440 /etc/sudoers.d/10-wheel
chown root:root /etc/sudoers.d/10-wheel

# ── Executable bits (the overlay is copied without modes) ────────────────────
for f in \
    /usr/local/bin/axyl-install \
    /usr/local/bin/axyl-setup \
    /usr/local/bin/axyl-growroot \
    /usr/local/bin/axyl-seed \
    /usr/local/bin/axyl-mirrorlist \
    /usr/local/bin/axyl-update \
    /etc/skel/.local/bin/timer; do
    [[ -e "$f" ]] && chmod 0755 "$f"
done

# ── Initramfs with the Pi module set ─────────────────────────────────────────
mkinitcpio -P

# ── Shrink the image ─────────────────────────────────────────────────────────
pacman -Scc --noconfirm
