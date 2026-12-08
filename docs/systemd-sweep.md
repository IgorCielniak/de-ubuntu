# systemd sweep (2026-12-08, X280, Ubuntu 26.04, systemd 259)

Goal: no systemd; dinit (or another init) as PID 1.

## Blocker: Ubuntu has no alternative

Ubuntu 26.04's repositories have no dinit, OpenRC, sysvinit-core, runit-init, elogind, libpam-elogind, eudev or
turnstile (only seatd). `systemd-sysv` is a protected package, and `init`, `logrotate`, `friendly-recovery` and
`libpam-systemd` depend on it. On Ubuntu, every replacement would have to be self-built, and every update can pull
systemd back in. A distro with dinit (Artix-dinit; Chimera Linux, where dinit is native) avoids that. lpm already
has arch/void/alpine sources.

## systemd parts in use (all would need a replacement)

| systemd part | used by | replacement under dinit |
|---|---|---|
| PID 1, units, timers | everything below | dinit services; timers → cron (cronie) or snooze |
| systemd-logind | lid/suspend (logind.conf.d/10-lid-lock.conf), xss-lock (inhibitor + lock signal), `loginctl lock-sessions` (phone-lock), ly (pam_systemd), polkit sessions, NetworkManager | elogind (+ libpam-elogind) or seatd + turnstile |
| systemd --user | 33 user units: pipewire/pipewire-pulse/wireplumber, dbus, gcr-ssh-agent (SSH_AUTH_SOCK=/run/user/1000/gcr/ssh), gnome-keyring, dunst, xdg-desktop-portal*, gvfs, thunar, homedns, msgs, netwatch, powermode-auto, battery-notify, usb-notify, phone-ring-listener, + 11 timers (ci-check, firmware/kernel/mainline-notify, health-report, i3-session-save, nightlight, notes-sync, updates-check, vdirsyncer) | dinit user services (turnstile starts a per-user dinit), or i3 exec + cron |
| systemd-udevd (udev) | xorg, bluez, upower, udisks2, alsa, sane, initramfs, autorandr hook, tpm | systemd's udev standalone, eudev or mdevd (distro-provided) |
| systemd-resolved | NetworkManager DNS, homedns (`nmcli` + resolvectl), split DNS for *.home.arpa | NetworkManager's dnsmasq plugin, or plain resolv.conf + homedns rewritten |
| systemd-journald | knobs Diagnostics (journalctl, 5 calls), phone-lock counts in knobs, health-report, backup logs | syslog (socklog / syslog-ng) + files; knobs/health-report read files |
| systemd-timesyncd | clock (timesyncd.conf.d/10-pool.conf); knobs (timedatectl, 6 calls) | chrony or ntpd; knobs: date/chrony |
| systemd-oomd | memory pressure kills | earlyoom |
| systemd-zram-generator | zram swap (phase 06) | zramen / a dinit oneshot |
| systemd-cryptsetup | installed, not used (no LUKS/crypttab) | nothing |
| dbus-user-session | xdg-desktop-portal-gtk | dbus-launch / a dinit user dbus service |

## Our own system units (/etc/systemd/system)

backup-x280.{service,timer}, backup-x280-now.service, backup-x280-verify.{service,timer}, phone-lock.service,
powermode.service. Drop-ins: python3-validity / open-fprintd (fingerprint), autorandr, ModemManager.

## Scripts and configs calling systemd tools

- ~/.local/bin: phone-spotify (8), health-report (7), rofi-cmds (5), rofi-power (4: suspend/reboot/poweroff,
  loginctl lock-session), focus (3), eww-phone (2), battery-notify (2), homedns, eww-backup, betterlockscreen,
  l2claude (remote: container side, not affected)
- /usr/local: phone-lockctl (5), powermode (4), phone-lock, modem-check, backup-x280
- ~/.config: eww.yuck (3), i3 config (1)
- knobs (Go, 11 files): systemctl 19, timedatectl 6, journalctl 5, loginctl 2
- de-ubuntu phases: 01, 02, 03 (ly), 05 (fingerprint), 06, 07, 08, 09, 10, 11, 15, 16, 16b, 17, 19, 20, rebuild.sh

## Packages that hard-depend on systemd pieces (installed)

- systemd: bluez colord cron-daemon-common dbus-user-session dhcpcd-base libpam-systemd netplan-generator netplan.io
  network-manager-openvpn pipewire plymouth polkitd rtkit tcpdump tpm-udev udev uuid-runtime (+ systemd-* parts)
- systemd-sysv: init friendly-recovery libpam-systemd logrotate
- udev: alsa-base bluez initramfs-tools-core libsane1 netplan.io plymouth udisks2 upower xserver-xorg-core
- libsystemd0 (library only, 61 packages) and libudev1 (43): can stay installed without systemd running

Not affected: the servers (Proxmox needs systemd) and the phone (Sailfish, systemd); the l2 container.
