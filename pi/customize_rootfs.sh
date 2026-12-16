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
    axyl-display-detect.service bluetooth.service systemd-timesyncd.service \
    fstrim.timer earlyoom.service axyl-growroot.service axyl-seed.service \
    sshd.service
systemctl disable NetworkManager-wait-online.service greetd.service \
    getty@tty2.service || true
systemctl set-default graphical.target

# greetd needs its runtime user even when the package does not create it.
getent group greeter >/dev/null || groupadd -r greeter
getent passwd greeter >/dev/null \
    || useradd -r -M -d /var/lib/greetd -s /usr/bin/nologin greeter

# ── User ─────────────────────────────────────────────────────────────────────
for g in wheel audio video render input storage optical network; do
    getent group "$g" >/dev/null || groupadd "$g"
done
useradd -m -G wheel,audio,video,render,input,storage,optical,network \
    -s /bin/zsh axyl
# useradd copies /etc/skel, but the copy has been observed to miss files (the
# Pi build lost .config/hypr/hyprland.lua). Sync the tree explicitly so the
# session config is never partial.
cp -a /etc/skel/. /home/axyl/
chown -R axyl:axyl /home/axyl
[[ -f /home/axyl/.config/hypr/hyprland.lua ]] \
    || { echo "skel is missing .config/hypr/hyprland.lua" >&2; exit 1; }
printf 'axyl:axyl\n' | chpasswd
usermod -L root >/dev/null 2>&1 || true

# The image autologins with the documented password, so sudo is passwordless
# here; axyl-install writes a password-requiring rule for installed systems.
printf '%%wheel ALL=(ALL:ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/10-wheel
chmod 0440 /etc/sudoers.d/10-wheel
chown root:root /etc/sudoers.d/10-wheel

sudo -u axyl -H xdg-user-dirs-update
install -d -o axyl -g axyl /home/axyl/Pictures/Screenshots

# ── Executable bits (the overlay is copied without modes) ────────────────────
for f in \
    /usr/local/bin/start-hyprland-session \
    /usr/local/bin/chromium-wayland \
    /usr/local/bin/axyl-install \
    /usr/local/bin/axyl-setup \
    /usr/local/bin/axyl-game \
    /usr/local/bin/axyl-growroot \
    /usr/local/bin/axyl-display-detect \
    /usr/local/bin/axyl-seed \
    /usr/local/bin/axyl-mirrorlist \
    /usr/local/bin/axyl-update \
    /etc/skel/.local/bin/bt-default-sink.sh \
    /etc/skel/.local/bin/waybar-battery \
    /etc/skel/.local/bin/battery-guard \
    /etc/skel/.local/bin/start-audio.sh \
    /etc/skel/.local/bin/timer \
    /etc/skel/.local/bin/screenshot \
    /etc/skel/.local/bin/hypr-effects \
    /etc/skel/.config/rofi/powermenu.sh \
    /etc/skel/.config/rofi/services.sh \
    /etc/skel/.config/rofi/keybinds.sh \
    /etc/skel/.config/rofi/wifi.sh \
    /etc/skel/.config/theme/render.py \
    /etc/skel/.config/theme/themes.py; do
    [[ -e "$f" ]] && chmod 0755 "$f"
done

# ── Default browser ──────────────────────────────────────────────────────────
# Brave is x86_64-only, so the Pi ships Chromium; skel comes from master and
# still names brave-browser.desktop.
for f in /etc/skel/.config/mimeapps.list /home/axyl/.config/mimeapps.list; do
    [[ -f "$f" ]] && sed -i 's/brave-browser\.desktop/chromium.desktop/g' "$f"
done

# ── Per-user theme files (must run as the real user) ─────────────────────────
if [[ -x /home/axyl/.config/theme/render.py ]]; then
    sudo -Hu axyl env HOME=/home/axyl /home/axyl/.config/theme/render.py
fi

fc-cache -f >/dev/null 2>&1 || true

# ── Initramfs with the Pi module set ─────────────────────────────────────────
mkinitcpio -P

# ── Shrink the image ─────────────────────────────────────────────────────────
pacman -Scc --noconfirm
