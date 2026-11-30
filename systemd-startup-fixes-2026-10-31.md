# Systemd Startup Audit & Fixes — 2026-10-31

Reference notes for the systemd boot audit performed on this machine.
**Documentation only** — no automation is driven from this file.

## Environment

| Item | Value |
|---|---|
| Distro | Axyl (Arch-based) |
| systemd | 262.1-1-arch |
| Kernel | 7.2.14-arch1-1 |
| Boot loader | systemd-boot on vfat ESP mounted at `/boot` |
| Root | ext4 on `/dev/sdb2` |
| Machine | Lenovo ThinkPad (UEFI, Secure Boot off, no TPM2) |
| Session | getty on tty1 → login → `start-hyprland` (no display manager) |

## Baseline (before fixes)

- Total boot: **16.693 s**
  - firmware 6.589 s, loader 1.424 s, kernel 2.464 s, userspace **6.214 s**
- No failed systemd units.
- Critical chain: `getty@tty1 → systemd-user-sessions → network.target → NetworkManager (3.47 s)`.
  The 3.47 s is NetworkManager initialising two Wi-Fi adapters; normal, not a fault.
- Boot log warnings investigated:
  - old CPU microcode (`revision 0x1c`), `TSC_DEADLINE`, `SRBDS`, `MDS`
  - `bootctl`: `/boot` and `random-seed` world-accessible
  - `systemd-timesyncd` disabled / clock not synchronised
  - `upower.service` disabled
  - `set-wireless-regdom` exited 1
  - `dbus-org.freedesktop.resolve1.service` activation failed
  - `dbus-org.freedesktop.home1.service` activation failed (benign)
  - `display-manager.service` in state `bad` (dangling symlink)
  - mako/dolphin D-Bus service-file naming warnings (cosmetic)

## Fixes applied

### 1. CPU microcode

**Symptom:** `Running old microcode`, revision `0x1c`; `TSC_DEADLINE disabled`;
`SRBDS: Vulnerable: No microcode`; `MDS: Vulnerable`.

**Cause:** `intel-ucode` was not installed and the `microcode` mkinitcpio hook
was not in `HOOKS`.

**Changes:**
- Installed `intel-ucode` 20260925-1.
- `/etc/mkinitcpio.conf`:
  - before: `HOOKS=(base udev autodetect modconf block filesystems)`
  - after:  `HOOKS=(base udev autodetect microcode modconf block filesystems)`
- Rebuilt initramfs: `mkinitcpio -P`.
- Verified the image contains `kernel/x86/microcode/GenuineIntel.bin`.
- `intel-ucode.img` is also present at `/boot/intel-ucode.img` (not referenced by
  the boot entry; the hook embeds microcode in the initramfs).

**Post-reboot verification:**
```bash
journalctl -k -b | grep -i microcode   # expect revision >= 0x20
journalctl -k -b | grep -Ei 'SRBDS|MDS|TSC_DEADLINE'
```

### 2. Stale systemd-boot on the ESP

**Symptom:** ESP bootloader `systemd-boot 257.5-2-arch`; userspace `systemd 262.1-1`.

**Fix:** `bootctl update`.

Result:
- `/boot/EFI/systemd/systemd-bootx64.efi` → 262.1-1-arch
- `/boot/EFI/BOOT/BOOTX64.EFI` → 262.1-1-arch
- Old loader retained as `/boot/EFI/systemd/systemd-boot-fallbackx64.efi` (257.5)
- EFI entries `Linux Boot Manager` and `Fallback Linux Boot Manager` (re)created

**Post-reboot verification:** `bootctl status` should report
`Product: systemd-boot 262.1-1-arch`.

### 3. `/boot` permissions

**Symptom:** `bootctl` warned that `/boot` and `/boot/loader/random-seed` were
world-accessible.

**Cause:** vfat ESP mounted with `fmask=0022,dmask=0022` (mode 755).

**Changes:**
- `/etc/fstab`, `/boot` line:
  - before: `fmask=0022,dmask=0022`
  - after:  `fmask=0077,dmask=0077`
- Remounted `/boot` (`umount /boot && mount /boot`; a plain remount did not
  reapply vfat masks).

Result: `/boot` and `random-seed` are now root-only (700), no warning.
Note: with `/boot` at 700, non-root `bootctl` cannot read the ESP; run it as root.

### 4. Time synchronisation

**Symptom:** `System clock synchronized: no`, `NTP service: inactive`,
`systemd-timesyncd` disabled.

**Fix:** `systemctl enable --now systemd-timesyncd`.
Result: service enabled/active, clock synchronised.
No NTP server overrides; defaults in `/etc/systemd/timesyncd.conf`.

### 5. UPower

**Symptom:** `upower.service` disabled; WirePlumber logged
`Failed to get percentage from UPower: NameHasNoOwner`.

**Fix:** `systemctl enable --now upower`.
Result: enabled/active. The WirePlumber warning should disappear next boot.

### 6. Wireless regulatory domain

**Symptom:** udev: `cfg80211: Process '/usr/bin/set-wireless-regdom' failed
with exit code 1`.

**Cause:** `/etc/conf.d/wireless-regdom` had every value commented out, so the
script exited 1.

**Fix:**
- Appended to `/etc/conf.d/wireless-regdom`:
  ```
  # Set during systemd startup audit 2026-10-31
  WIRELESS_REGDOM="PH"
  ```
- Applied immediately with `iw reg set PH`.

Result: `iw reg get` reports `country PH: DFS-FCC`.
**Assumption:** PH chosen because the system timezone is `Asia/Manila`.
Change the value if the machine is used elsewhere.

### 7. Dangling `display-manager.service`

**Symptom:** `display-manager.service` in state `bad`; symlink pointed to
`/usr/lib/systemd/system/ly.service`, which no longer exists. ly 1.4.1 provides
`ly@.service` / `/usr/bin/ly-dm` instead.

**Decision:** Option A — keep the current getty + `start-hyprland` flow.
- Removed `/etc/systemd/system/display-manager.service`.
- `systemctl daemon-reload`.

The `ly` package remains installed but unused. If it is ever enabled:
- point `display-manager.service` at `ly@tty1.service` (not `ly.service`);
- set `allow_empty_password = false` in `/etc/ly/config.ini` (currently `true`).

**Note on `graphical.target`:** the stock unit still declares
`Wants=display-manager.service`, so `systemctl show graphical.target -p Wants`
lists it even though the unit no longer exists. This is harmless: `Wants=` is a
weak dependency, so systemd simply logs that it cannot find the unit and boots
on without it. It does not appear as a failed unit and `list-unit-files --state=bad`
is empty.

Do **not** try to clear it with an empty `Wants=` drop-in
(`/etc/systemd/system/graphical.target.d/*.conf`). Dependency lists are merged,
not reset, by an empty assignment, so the drop-in has no effect. Such a drop-in
was tested and then removed. The only ways to remove the line are to enable a
real display manager (which creates the unit) or to leave it as-is; the latter
is the chosen state.

### 8. `nsswitch.conf` vs disabled resolver

**Symptom:** `Activation request for 'org.freedesktop.resolve1' failed` at
session start; `systemd-resolved` is disabled and NetworkManager manages DNS.

**Change:** `/etc/nsswitch.conf`
- before: `hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns`
- after:  `hosts: files mymachines myhostname dns`

Result: `getent hosts archlinux.org` works; DNS still comes from
NetworkManager (`/etc/resolv.conf` → 192.168.1.1).
Alternative not taken: enable `systemd-resolved` and set NM
`dns=systemd-resolved` (more invasive).

## Files changed

| File | Change |
|---|---|
| `/etc/mkinitcpio.conf` | added `microcode` hook |
| `/boot/initramfs-linux.img` | rebuilt with microcode |
| `/etc/fstab` | `/boot` masks `0022` → `0077` |
| `/etc/nsswitch.conf` | removed `resolve` from `hosts` |
| `/etc/conf.d/wireless-regdom` | `WIRELESS_REGDOM="PH"` |
| `/etc/systemd/system/display-manager.service` | removed (dangling) |
| systemd enablement | `systemd-timesyncd`, `upower` enabled |
| ESP | `bootctl update` (systemd-boot 262.1) |
| package | `intel-ucode` installed |

## Backups

`/var/backups/systemd-fixes-20261031/` contains:
- `fstab`, `mkinitcpio.conf`, `nsswitch.conf`, `wireless-regdom`
- `config.ini` (`/etc/ly/config.ini`)
- `arch.conf` (boot entry)
- `display-manager.service` (the removed symlink) and `display-manager.link.txt`
- `unit-files-before.txt`, `bootctl-before.txt`, `journal-warnings-before.txt`

## Post-reboot checklist

```bash
systemctl --failed
systemd-analyze time
systemd-analyze blame | head -20
bootctl status | grep -E 'Product|world accessible'
timedatectl | grep -E 'synchronized|NTP'
iw reg get | head -3
journalctl -k -b | grep -i microcode
journalctl -b -p warning | grep -Ei 'resolve1|UPower|set-wireless-regdom|world accessible'
stat -c '%a %n' /boot /boot/loader/random-seed   # needs root now
```

Expected after reboot:
- microcode revision >= `0x20`; SRBDS/MDS/TSC_DEADLINE warnings gone
- bootloader reports 262.1
- no `/boot` world-accessible warning
- clock synchronised, NTP active
- `country PH`
- no `resolve1` / UPower / set-wireless-regdom warnings
- `org.freedesktop.home1` warning may remain (benign)
- `graphical.target` still lists `display-manager.service` in `Wants=` (stock unit; benign, see §7)

## Deferred / optional (not changed)

- **Fallback initramfs:** `/etc/mkinitcpio.d/linux.preset` has only
  `PRESETS=('default')`; no fallback image or boot entry. Consider enabling the
  fallback preset for recovery resilience.
- **NetworkManager boot time (~3.5 s):** mostly Wi-Fi adapter init. Persistently
  disabling the internal `wlp3s0` at boot could save ~1.5 s, but must be
  coordinated with the `services.sh` rofi toggle.
- **mako/dolphin D-Bus warnings:** package-level service files not named after
  their D-Bus names; cosmetic. Can be overridden per-user in
  `~/.local/share/dbus-1/services/`.
- **rtw88 DKMS:** `rtw88/0.6` is installed manually (unowned by pacman) at
  `/usr/src/rtw88-0.6` with `/etc/modprobe.d/rtw88.conf`. The DKMS pacman hook
  rebuilds it on kernel upgrades, but keep the source/package available.
- **ly security:** `allow_empty_password = true` in `/etc/ly/config.ini` if ly is
  ever put back into service.
- **Firmware-only warnings:** ACPI thermal “No valid trip points”, `_DSM`
  failures, EFI memory-map fixes, HPET — not actionable in userspace.
- **Secure Boot / TPM2:** currently disabled/absent; optional hardening.

## Benign boot messages (no action)

- `org.freedesktop.home1` activation failed — systemd-homed is not used.
- NetworkManager p2p IPv4-forwarding warnings.
- `wpa_supplicant`: `multicast RX registrations are not supported`.
- Kernel tainted by the out-of-tree/unsigned `rtw88` module.

---
*Reference only. Reboot required for microcode and bootloader changes to take
effect.*
