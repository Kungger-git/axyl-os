# Pi Device Audit & Fixes — 2026-12-16

Reference notes from an audit of the running Raspberry Pi 4B (Axyl `pi` branch).
**Documentation only** — no automation is driven from this file.

## Device context

| Item | Value |
|---|---|
| Board | Raspberry Pi 4 Model B Rev 1.5 |
| Kernel | `7.3.8-1-aarch64-ARCH` |
| Root | `/dev/mmcblk0p2` ext4, 29.2 GiB (grown to card), `/dev/mmcblk0p1` vfat `/boot` |
| Display | No HDMI/DSI connected; SPI ILI9486 console panel active (`fb_ili9486` on `fb0`) |
| Session | `getty@tty1` active; `greetd` inactive because `axyl-display-detect` sees no KMS connector |
| Network | `wlan0` connected via NetworkManager; `wpa_supplicant` / `brcmfmac` |
| Packages | 754 installed; pacman sync DBs were from 2026-12-05..07 before this audit |
| Config | `/etc/axyl/variant` = `pi`, `IMAGE_ID=axyl-pi`, hostname `axyl` |

## Findings

### 1. Root filesystem ownership (critical)

`/`, `/usr`, and `/usr/lib/os-release` were owned by `1001:1001` instead of
`root:root`; `/` was mode `555`. Consequences in the journal:

- `sshd`: `Unsafe AuthorizedKeysCommand "/usr/bin/userdbctl": bad ownership or
  modes for directory /usr` on every SSH connection.
- `systemd-tmpfiles`: repeated `Detected unsafe path transition / (owned by
  1001) → /usr` warnings during boot.

Root cause: `tools/build-pi-image.sh` copied the overlay with plain
`cp -a "$SRC/pi/rootfs/." "$ROOT/"`. The checkout is owned by uid `1001` on
the builder host, so `cp -a` preserved ownership on destination directory
metadata (`/`, `/usr`) and followed the existing `/etc/os-release` symlink into
`/usr/lib/os-release`. The script only chowned `/etc` and `/usr/local`, so the
rest leaked into the image.

### 2. Mirrorlist and update state

- `/etc/pacman.d/mirrorlist` listed only 3 HTTP mirrors; `de.mirror.archlinuxarm.org`
  timed out while OCF and several official country mirrors responded quickly.
- Pacman sync DBs were ~10 days stale, so `pacman -Qu` appeared empty.
- `pacman-mirrorlist` owns `/etc/pacman.d/mirrorlist`; because Axyl overwrites
  it, an upgrade had already left `/etc/pacman.d/mirrorlist.pacnew`.

### 3. Wi-Fi power saving

`iw dev wlan0 get power_save` reported `Power save: on`. `brcmfmac` power save
adds latency and can drop frames on the Pi.

### 4. Installer template and payload drift

- `/usr/local/share/axyl/config.txt` on this Pi was the old template without
  `dtoverlay=axyl-waveshare35`, and
  `/usr/local/share/axyl/axyl-waveshare35.dtbo` was missing. A new
  `axyl-install` would therefore have written a target without the SPI panel.
- `axyl-install` did not copy itself, `axyl-seed`/its unit, or existing
  NetworkManager connection profiles to the target. The target would boot
  without Wi-Fi and without the installer needed to re-run it.
- Missing boot-chain files (`Image`, initramfs, firmware, overlays) were only
  warnings in `write_boot_config`; a broken target could be reported as a
  successful install. Payload files were also validated only after erasing the
  disk.
- Disk safety only protected the disk hosting `/`; a disk used for `/boot` or
  swap was not checked, and virtual/optical devices were not rejected in
  `--disk` mode.

### 5. Healthy items

- `axyl-growroot` succeeded (`/var/lib/axyl/grown` present, filesystem 29.2 GiB).
- zram swap active (`/dev/zram0`, zstd, 1.8 GiB), earlyoom/timesyncd/sshd/
  NetworkManager/bluetooth no failed units.
- SPI panel overlay applied (`/proc/fb` shows `fb_ili9486`).
- No HDMI/DSI attached: `greetd` inactive is the expected `axyl-display-detect`
  fallback to the tty1 console.

## Changes applied

### Repository

- `tools/build-pi-image.sh`:
  - copy `skel/` and `pi/rootfs/` with `cp -a --no-preserve=ownership`;
  - `chown root:root` on `/` and `chmod 0755` on `/usr` (`/` mode stays
    systemd's `root.conf` tmpfiles value of 555);
  - `chown root:root` + `chmod 0644` on `/usr/lib/os-release`;
  - assert `/`, `/usr`, `/usr/lib/os-release`, `/etc`, `/usr/local/bin` are
    `0:0` and `/`/`/usr` are 755 after `customize_rootfs.sh`.
- `pi/customize_rootfs.sh`: early defensive ownership/mode repair plus chmod
  entries for `axyl-mirrorlist` and `axyl-update` (the `/` mode of 555 comes
  from systemd's `/usr/lib/tmpfiles.d/root.conf`).
- `pi/rootfs/usr/local/bin/axyl-mirrorlist`: benchmarks official ALARM mirrors
  (`core.db`, parallel curl probes), writes the fastest working `--count N`
  mirrors atomically, backs up the old list to `mirrorlist.bak`, supports
  `--dry-run`, refuses to write with fewer than 2 working mirrors, removes
  stale `mirrorlist.pacnew`.
- `pi/rootfs/usr/local/bin/axyl-update`: runs `axyl-mirrorlist` then
  `pacman -Syu`; supports `--no-mirrors` and forwards extra args to pacman.
- `pi/pacman.conf`: `NoUpgrade = etc/pacman.d/mirrorlist` so
  `pacman-mirrorlist` upgrades do not overwrite the Axyl mirrorlist or create a
  new `.pacnew`.
- `pi/rootfs/etc/NetworkManager/conf.d/99-axyl-wifi-powersave.conf`:
  `[connection] wifi.powersave = 2`.
- `pi/rootfs/usr/local/bin/axyl-install`: copies `axyl-mirrorlist`,
  `axyl-update`, `axyl-install`, `axyl-seed`/unit, and the NetworkManager
  powersave conf plus existing `*.nmconnection` profiles to installed targets;
  creates `/etc/os-release` as the usual symlink; preflights every required
  payload file before partitioning; refuses disks used by `/`, `/boot` or swap
  and virtual/optical/eMMC boot devices; falls back to
  `/boot/overlays/axyl-waveshare35.dtbo` when the share copy is missing; fails
  `write_boot_config` if any required boot-chain file is absent.
- `pi/rootfs/usr/local/bin/axyl-setup`: repairs `/`/`/usr` ownership, writes the
  powersave conf, enables `axyl-seed`/`axyl-growroot` when present, and restores
  a missing `/usr/local/share/axyl/axyl-waveshare35.dtbo` from `/boot`.
- `.github/workflows/build-pi.yml`: verifies the new scripts/config and root
  ownership/modes in the built image.
- `README.md`, `CLAUDE.md`: documented the commands, layout, ownership pitfall,
  NoUpgrade, and Wi-Fi power save.

### Live device repair

```bash
sudo chown root:root / /usr /usr/lib/os-release
sudo chmod 0755 /usr
sudo chmod 0644 /usr/lib/os-release
sudo install -Dm755 pi/rootfs/usr/local/bin/axyl-mirrorlist /usr/local/bin/axyl-mirrorlist
sudo install -Dm755 pi/rootfs/usr/local/bin/axyl-update /usr/local/bin/axyl-update
sudo install -Dm644 pi/rootfs/etc/NetworkManager/conf.d/99-axyl-wifi-powersave.conf \
    /etc/NetworkManager/conf.d/99-axyl-wifi-powersave.conf
sudo install -Dm644 pi/pacman.conf /etc/pacman.conf
sudo install -Dm755 pi/rootfs/usr/local/bin/axyl-install /usr/local/bin/axyl-install
sudo install -Dm755 pi/rootfs/usr/local/bin/axyl-setup /usr/local/bin/axyl-setup
sudo install -Dm644 pi/boot/config.txt /usr/local/share/axyl/config.txt
sudo install -Dm644 pi/boot/overlays/axyl-waveshare35.dtbo \
    /usr/local/share/axyl/axyl-waveshare35.dtbo
sudo rm -f /etc/pacman.d/mirrorlist.pacnew
sudo axyl-mirrorlist
sudo pacman -Syy
iw dev wlan0 set power_save off   # persistent default comes from the NM conf
```

No full `pacman -Syu` was run during the audit; the user runs `sudo axyl-update`
when ready.

## Verification

```bash
stat -c '%u:%g %a %n' / /usr /usr/lib/os-release
# expect 0:0 555 / (systemd root.conf tmpfiles), 0:0 755 /usr,
# 0:0 644 /usr/lib/os-release

sshd -T | grep -i authorizedkeyscommand   # no unsafe-ownership error in journal
systemd-tmpfiles --create                  # no "unsafe path transition / (owned by 1001)"

sudo axyl-mirrorlist --dry-run            # ranks official ALARM mirrors
cat /etc/pacman.d/mirrorlist              # managed by axyl-mirrorlist
test ! -e /etc/pacman.d/mirrorlist.pacnew
grep -q '^NoUpgrade.*mirrorlist' /etc/pacman.conf

iw dev wlan0 get power_save               # expect "Power save: off"
bash -n pi/rootfs/usr/local/bin/axyl-mirrorlist pi/rootfs/usr/local/bin/axyl-update \
    pi/rootfs/usr/local/bin/axyl-install pi/rootfs/usr/local/bin/axyl-setup

cmp pi/boot/config.txt /usr/local/share/axyl/config.txt
cmp pi/boot/overlays/axyl-waveshare35.dtbo \
    /usr/local/share/axyl/axyl-waveshare35.dtbo
```

Remaining boot log noise that is not caused by this bug:
- `vc4-drm ... Failed to get ddc i2c adapter by node` (no HDMI attached);
- `dbus-org.freedesktop.resolve1.service` activation (systemd-resolved not
  installed);
- `wpa_supplicant` nl80211 multicast/p2p registration messages (driver limit).
