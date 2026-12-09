#!/usr/bin/env bash
# Phase 1: fix + tune. Run with:  sudo bash ~/de-ubuntu/01-fix-and-tune.sh
# Every section asks before doing anything. A backup of /etc and package lists is made first.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"; H=$(getent passwd "$U" | cut -d: -f6)
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }
asuser() { sudo -u "$U" "$@"; }

BK=/root/de-ubuntu-backup-$(date +%F-%H%M%S)-01
mkdir -p "$BK"
cp -a /etc "$BK/etc"
dpkg --get-selections > "$BK/dpkg-selections.txt"
apt-mark showmanual   > "$BK/apt-manual.txt"
snap list > "$BK/snaps.txt" 2>/dev/null || true
echo "Backup written to $BK"

# 1. CPU: TLP was forcing EPP=power (~800 MHz) at boot and on every AC change/resume,
#    overriding powermode while the bar still showed "balanced". Make powermode the only owner.
DIR=$(dirname "$(readlink -f "$0")")
if ask "CPU: stop TLP touching EPP, install fixed powermode, apply 'balanced' at every boot?"; then
  # Empty value = TLP leaves EPP alone (tlp.conf is read last, so it must be set there).
  # TLP does the battery care (charge thresholds, charge-limit); a fresh install has power-profiles-daemon instead
  dpkg -s tlp >/dev/null 2>&1 || apt-get install -y tlp >/dev/null
  if [[ -f /etc/tlp.conf ]]; then
    sed -i '/^CPU_ENERGY_PERF_POLICY_ON_\(AC\|BAT\)=/d' /etc/tlp.conf
    printf '\n# EPP is managed by /usr/local/bin/powermode\nCPU_ENERGY_PERF_POLICY_ON_AC=""\nCPU_ENERGY_PERF_POLICY_ON_BAT=""\n' >> /etc/tlp.conf
  fi
  install -m 755 -o root -g root "$DIR/powermode" /usr/local/bin/powermode
  cat > /etc/systemd/system/powermode.service <<'EOF'
[Unit]
Description=Set default CPU power mode (powermode balanced)
After=tlp.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/powermode balanced

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now powermode.service || echo "!! powermode.service did not start (no CPU power controls, e.g. a VM?) — continuing"
  command -v tlp >/dev/null && tlp start >/dev/null
  /usr/local/bin/powermode status || echo "!! powermode status failed (no CPU power controls here?)"
fi

# 2. Kernel: newest stable mainline (7.3.7) as default.
#    Fallbacks kept in GRUB "Advanced options": mainline 7.3.4 (current, known-good) and Ubuntu 7.0.0-44.
if ask "Kernel: install mainline 7.3.7 as default, show GRUB menu 3s, remove 7.1.5/7.2.6/7.3.1 + Ubuntu 7.0.0-43 + old kernel leftovers?"; then
  K=linux-image-unsigned-7.3.7-070307-generic
  installed() { [[ $(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) == "install ok installed" ]]; }
  installed $K || mainline install 7.3.7 || true
  # Mainline *-generic headers are built against libssl4, which 26.04 doesn't have -> left half-installed,
  # which blocks apt. They're only needed for DKMS (none here), so purge them.
  BROKEN=$(dpkg -l | awk '$1!="ii" && $1!="rc" && $2 ~ /^linux-headers-[0-9].*-generic$/ {print $2}')
  [[ -n $BROKEN ]] && dpkg --purge $BROKEN
  installed $K || { echo "!! 7.3.7 not installed, stopping."; exit 1; }
  # Future kernel updates: 'sudo kernel-update' = install latest stable + same headers cleanup.
  cat > /usr/local/bin/kernel-update <<'EOF'
#!/usr/bin/env bash
# Install newest stable mainline kernel, then drop the -generic headers that can't configure on 26.04.
set -eu
[[ $EUID -eq 0 ]] || exec sudo "$0" "$@"
mainline install-latest --exclude-rc || true
for p in $(dpkg -l | awk '$1!="ii" && $1!="rc" && $2 ~ /^linux-headers-[0-9].*-generic$/ {print $2}'); do
  dpkg --purge "$p"
done
apt-get check && echo "Kernels installed:" && ls /boot/vmlinuz-*
EOF
  chmod 755 /usr/local/bin/kernel-update
  sed -i -e 's/^GRUB_DEFAULT=.*/GRUB_DEFAULT=0/' \
         -e 's/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/' \
         -e 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=3/' /etc/default/grub
  OLD=$(dpkg -l | awk '$1=="ii"{print $2}' | grep -E '070105|070206|070301|7\.0\.0-43-generic' || true)
  [[ -n $OLD ]] && apt-get purge -y $OLD
  RC=$(dpkg -l | awk '$1=="rc" && $2 ~ /^linux-(image|modules|headers)/ {print $2}' || true)
  [[ -n $RC ]] && dpkg --purge $RC
  update-grub
  # mainline kernels don't auto-update: get a desktop notification when a new stable point release lands.
  asuser python3 -I - "$H/.config/mainline/config.json" <<'PY'
import json,sys; p=sys.argv[1]; c=json.load(open(p))
c.update(notify_minor=True, notify_major=True, hide_unstable=True); json.dump(c,open(p,"w"),indent=2)
PY
  asuser mkdir -p "$H/.config/systemd/user/timers.target.wants"
  asuser tee "$H/.config/systemd/user/mainline-notify.service" >/dev/null <<'EOF'
[Unit]
Description=Check for a new mainline kernel (notification + bar marker: ~/.local/bin/kernel-notify)
Wants=network-online.target
After=network-online.target
[Service]
Type=oneshot
# not `mainline notify`: its notification helper runs in the background and systemd kills it before it shows
ExecStart=%h/.local/bin/kernel-notify check
EOF
  asuser tee "$H/.config/systemd/user/mainline-notify.timer" >/dev/null <<'EOF'
[Unit]
Description=Daily mainline kernel check
[Timer]
OnBootSec=5min
OnUnitActiveSec=1d
Persistent=true
[Install]
WantedBy=timers.target
EOF
  asuser ln -sf ../mainline-notify.timer "$H/.config/systemd/user/timers.target.wants/mainline-notify.timer"
  echo "After reboot, once 7.3.7 is fine:  sudo mainline uninstall 7.3.4"
fi

# 3. Graphics: i3 has no compositor -> tearing/stutter. Enable TearFree in the modesetting driver.
if ask "Graphics: enable TearFree for Intel (modesetting) to fix tearing/stutter?"; then
  mkdir -p /etc/X11/xorg.conf.d
  cat > /etc/X11/xorg.conf.d/20-intel.conf <<'EOF'
Section "Device"
    Identifier "Intel Graphics"
    Driver     "modesetting"
    Option     "TearFree" "true"
EndSection
EOF
  echo "Takes effect at next login. Undo: rm /etc/X11/xorg.conf.d/20-intel.conf"
fi

# 4. ibus: you only use the plain 'pl' xkb layout, ibus burns ~10% CPU for nothing.
if ask "Disable ibus input method (keyboard layout 'pl' keeps working via X)?"; then
  asuser im-config -n none && echo "ibus disabled from next login. Undo: im-config -n ibus"
fi

# 5. Tracker file indexer: timed out at login, causes IO stutter, not needed under i3.
if ask "Disable Tracker file indexer?"; then
  for s in tracker-miner-fs-3.service tracker-miner-fs-control-3.service tracker-extract-3.service; do
    asuser mkdir -p "$H/.config/systemd/user"; asuser ln -sf /dev/null "$H/.config/systemd/user/$s"
  done
  asuser tracker3 reset -s -r >/dev/null 2>&1 || true
  echo "Tracker masked. Undo: rm ~/.config/systemd/user/tracker-*"
fi

# 6. Boot speed: services that delay boot or run unused.
if ask "Boot: disable NetworkManager-wait-online (6s), start Docker on demand instead of at boot?"; then
  systemctl disable NetworkManager-wait-online.service || true
  systemctl disable docker.service containerd.service || true
  systemctl enable docker.socket || true
fi

# 7. Time sync: ntp.ubuntu.com times out -> use pool.ntp.org.
if ask "Time sync: use pool.ntp.org instead of ntp.ubuntu.com?"; then
  mkdir -p /etc/systemd/timesyncd.conf.d
  printf '[Time]\nNTP=0.pool.ntp.org 1.pool.ntp.org 2.pool.ntp.org\nFallbackNTP=time.cloudflare.com\n' > /etc/systemd/timesyncd.conf.d/10-pool.conf
  systemctl restart systemd-timesyncd
fi

# 8. Memory: 14 GB RAM, swap rarely needed -> less eager swapping keeps desktop snappy.
if ask "Memory: set swappiness 10?"; then
  echo 'vm.swappiness=10' > /etc/sysctl.d/99-tune.conf && sysctl -q --system
fi

echo -e "\nDone. Backup: $BK\nReboot, then check:  uname -r  (should be 7.3.7-...)  and  powermode status"
echo "If anything is wrong, pick 7.3.4 or 7.0.0-44 under 'Advanced options' in the GRUB menu."
