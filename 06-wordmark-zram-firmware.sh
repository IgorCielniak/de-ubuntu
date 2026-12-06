#!/usr/bin/env bash
# Phase 6: "Linux" boot wordmark, compressed RAM swap (zram), firmware update notifications.
# Run from your i3 session:  sudo bash ~/de-ubuntu/06-wordmark-zram-firmware.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"; H=$(getent passwd "$U" | cut -d: -f6); UID_=$(id -u "$U")
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }
asuser() { sudo -u "$U" HOME="$H" XDG_RUNTIME_DIR="/run/user/$UID_" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_/bus" "$@"; }
divert() { [[ -n $(dpkg-divert --list "$1") ]] || dpkg-divert --local --rename --divert "$1.ubuntu" --add "$1"; }
D=$(cd "$(dirname "$0")" && pwd)

if ask "Boot screen: \"Linux\" in JetBrains Mono, dark purple, instead of the Ubuntu logo (also installs the JetBrains Mono font; rebuilds initramfs ~1 min)?"; then
  apt-get install -y fonts-jetbrains-mono
  F=/usr/share/plymouth/themes/spinner/bgrt-fallback.png
  divert "$F"
  install -m644 "$D/linux-wordmark.png" "$F"
  update-initramfs -u -k all 2>&1 | grep -E "Generating|^E" || true
fi

if ask "zram: compressed swap in RAM (zstd, up to half of RAM = ~7.5 GB, used before the 4 GB swap file)?"; then
  apt-get install -y systemd-zram-generator
  cat > /etc/systemd/zram-generator.conf <<'EOF'
# compressed swap in RAM; /swap.img stays as a low-priority overflow
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
swap-priority = 100
EOF
  # zram is cheap to swap to: let the kernel use it early instead of dropping file cache
  # (values from Fedora / Pop!_OS zram defaults); replaces Phase 1's swappiness=10
  cat > /etc/sysctl.d/99-tune.conf <<'EOF'
# tuned for zram swap (see /etc/systemd/zram-generator.conf)
vm.swappiness = 180
vm.page-cluster = 0
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
EOF
  systemctl daemon-reload
  systemctl start systemd-zram-setup@zram0.service
  sysctl -q --system
  swapon --show
  echo "swappiness: $(cat /proc/sys/vm/swappiness)"
fi

if ask "Firmware: weekly check that shows a notification when Lenovo/LVFS has an update (BIOS, EC, SSD, sensor)?"; then
  mkdir -p "$H/.config/systemd/user"
  cat > "$H/.config/systemd/user/firmware-notify.service" <<'EOF'
[Unit]
Description=Notify about firmware updates (fwupd/LVFS)
[Service]
Type=oneshot
# fwupdmgr get-updates exits 0 when updates exist, 2 when there are none
ExecStart=/bin/sh -c 'if fwupdmgr get-updates --no-unreported-check --no-metadata-check >/dev/null 2>&1; then notify-send -i software-update-available "Firmware updates available" "Install with: fwupdmgr update"; fi'
EOF
  cat > "$H/.config/systemd/user/firmware-notify.timer" <<'EOF'
[Unit]
Description=Weekly firmware update check
[Timer]
OnCalendar=weekly
OnBootSec=10min
Persistent=true
RandomizedDelaySec=1h
[Install]
WantedBy=timers.target
EOF
  chown -R "$U:" "$H/.config/systemd/user"
  asuser systemctl --user daemon-reload
  asuser systemctl --user enable --now firmware-notify.timer
  asuser systemctl --user list-timers firmware-notify.timer --no-pager | head -2
fi
echo -e "\nPhase 6 done."
