#!/usr/bin/env bash
# Phase 7: fewer services, faster boot, LTE that reconnects by itself, steadier Wi-Fi, battery care.
# Run from your i3 session:  sudo bash ~/de-ubuntu/07-services-network.sh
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
installed() { [[ $(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null) == "ii " ]]; }
TS=$(date +%F-%H%M%S)-$(basename "$0" .sh)
BK=/root/de-ubuntu-backup-$TS; mkdir -p "$BK"; cp -a /etc "$BK/etc"; echo "System backup: $BK"

# ---------------------------------------------------------------- services
PKGS=""
for p in cloud-init sssd sssd-common libpam-sss libnss-sss ubuntu-fan ubuntu-drivers-common sysstat rsyslog cups-browsed; do
  installed "$p" && PKGS+=" $p"
done
if [[ -n $PKGS ]] && ask "Purge server/cloud leftovers:$PKGS? (cloud-init: cloud VMs; sssd: corporate logins; ubuntu-fan: container networking; ubuntu-drivers: NVIDIA helper; sysstat: stats collector; rsyslog: duplicate of the journal; cups-browsed: network printer discovery, your printer is USB)"; then
  # what the desktop needs stays, even if it only came in as a dependency of ubuntu-desktop-minimal
  for k in network-manager wpasupplicant bluez pipewire wireplumber pipewire-pulse xserver-xorg i3 i3-wm tlp; do
    installed "$k" && apt-mark manual "$k" >/dev/null
  done
  apt-get ${DEUBUNTU_AUTO:+-y} purge $PKGS
  apt-get ${DEUBUNTU_AUTO:+-y} autoremove --purge
  # sanity: sudo/login must still go through pam_unix
  grep -q pam_unix /etc/pam.d/common-auth || { echo "!! common-auth lost pam_unix, restoring"; cp "$BK/etc/pam.d/common-auth" /etc/pam.d/common-auth; }
  grep -E '^(passwd|group):' /etc/nsswitch.conf
fi

if ask "Start CUPS only when something prints (socket activation) instead of at every boot; disable the unused system openvpn service (VPNs in NetworkManager are unaffected)?"; then
  systemctl disable --now cups.service >/dev/null 2>&1 || true
  systemctl enable --now cups.socket cups.path
  systemctl disable --now openvpn.service >/dev/null 2>&1 || true
  echo "cups: $(systemctl is-enabled cups.socket) (socket), openvpn: $(systemctl is-enabled openvpn.service 2>/dev/null)"
fi

if ask "Your session: stop Evolution's calendar/contacts services and the online-accounts volume monitor (nothing uses them without GNOME)?"; then
  asuser systemctl --user mask --now evolution-addressbook-factory.service evolution-calendar-factory.service \
    evolution-source-registry.service gvfs-goa-volume-monitor.service 2>&1 | grep -v "^Created symlink" || true
fi

# ---------------------------------------------------------------- boot
if ask "Boot: GRUB menu for 1 s instead of 3 (still visible; press an arrow key to stop it), no 30 s menu after an unclean shutdown?"; then
  sed -i -E 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=1/' /etc/default/grub
  grep -q '^GRUB_RECORDFAIL_TIMEOUT=' /etc/default/grub && sed -i -E 's/^GRUB_RECORDFAIL_TIMEOUT=.*/GRUB_RECORDFAIL_TIMEOUT=5/' /etc/default/grub \
    || echo 'GRUB_RECORDFAIL_TIMEOUT=5' >> /etc/default/grub
  update-grub 2>&1 | tail -1
fi

if ask "Boot: build the initramfs with only this laptop's drivers (MODULES=dep: ~83 MB -> ~30 MB, GRUB loads it seconds faster; rebuilds all kernels ~1 min)?"; then
  sed -i -E 's/^MODULES=.*/MODULES=dep/' /etc/initramfs-tools/initramfs.conf
  update-initramfs -u -k all 2>&1 | grep -E "Generating|^E" || true
  ls -la /boot/initrd.img-* | awk '{printf "  %s  %.0f MB\n", $9, $5/1048576}'
fi

if ask "ModemManager: stop probing the Intel AMT serial port (00:16.3) at every boot, it is not a modem?"; then
  cat > /etc/udev/rules.d/77-mm-ignore-amt.rules <<'EOF'
# Intel AMT serial-over-LAN port: ModemManager probes it at every boot ("Failed to find primary AT port")
SUBSYSTEM=="tty", KERNELS=="0000:00:16.3", ENV{ID_MM_DEVICE_IGNORE}="1"
EOF
  udevadm control --reload
fi

# ---------------------------------------------------------------- network
if ask "LTE: keep one mobile profile (remove 2 duplicates), connect automatically and retry forever after drops; Wi-Fi stays preferred for traffic when both are up?"; then
  KEEP=6488d258-75c4-4d46-a476-d62c09ff9f30          # the X280's LTE profile (comes back with a secrets restore)
  for u in de2a7ec3-6873-4ee6-9f0d-9b3eb7382e9f d5efc619-ebe8-4602-b0e4-8a1fa19c36b3; do
    nmcli connection delete uuid "$u" 2>/dev/null || true
  done
  nmcli -t -f UUID connection show | grep -qx "$KEEP" \
    || KEEP=$(nmcli -t -f UUID,TYPE connection show | awk -F: '$2=="gsm"{print $1; exit}')
  # retries 0 = unlimited; IPv6 off: Orange gives this APN IPv4 only ("modem IP method unsupported")
  [[ -n $KEEP ]] || echo "no mobile (LTE) profile yet — NetworkManager makes one once the modem is set up; rerun this phase then"
  [[ -n $KEEP ]] && nmcli connection modify uuid "$KEEP" connection.id "LTE" connection.autoconnect yes \
    connection.autoconnect-retries 0 ipv6.method disabled ipv4.route-metric 700
  [[ -n $KEEP ]] && nmcli -f connection.id,connection.autoconnect,connection.autoconnect-retries,gsm.apn connection show uuid "$KEEP"
  # after resume the modem sometimes comes back late or not at all: check 25 s later, restart ModemManager if gone
  cat > /usr/local/sbin/modem-check <<'EOF'
#!/bin/sh
mmcli -L 2>/dev/null | grep -q '/Modem/' && exit 0
logger -t modem-check "no modem after resume, restarting ModemManager"
systemctl restart ModemManager
EOF
  chmod 755 /usr/local/sbin/modem-check
  cat > /usr/lib/systemd/system-sleep/50-modem-check <<'EOF'
#!/bin/sh
[ "$1" = post ] && systemd-run --quiet --no-block --on-active=25 /usr/local/sbin/modem-check
exit 0
EOF
  chmod 755 /usr/lib/systemd/system-sleep/50-modem-check
fi

if ask "Wi-Fi: turn off power saving (NetworkManager + TLP); the missed-beacon drops come from it, costs ~0.1-0.3 W?"; then
  printf '[connection]\n# off: Intel 8265 drops beacons/connections with power save\nwifi.powersave = 2\n' > /etc/NetworkManager/conf.d/99-wifi-powersave-off.conf
  rm -f /etc/NetworkManager/conf.d/10-ubuntu-fan.conf   # leftover of ubuntu-fan
  if grep -qE '^#?WIFI_PWR_ON_BAT=' /etc/tlp.conf; then
    sed -i -E 's/^#?WIFI_PWR_ON_BAT=.*/WIFI_PWR_ON_BAT=off/' /etc/tlp.conf
  else
    echo 'WIFI_PWR_ON_BAT=off' >> /etc/tlp.conf
  fi
  tlp start >/dev/null 2>&1 || true
  nmcli general reload conf
  echo "power save now: $(iw dev wlp59s0 get power_save 2>/dev/null || echo '?')"
fi

# ---------------------------------------------------------------- battery
if ask "Battery: charge only to 80% (start charging below 75%) to slow wear? For a full charge before a trip: sudo tlp fullcharge"; then
  for k in START_CHARGE_THRESH_BAT0=75 STOP_CHARGE_THRESH_BAT0=80; do
    n=${k%%=*}
    if grep -qE "^#?$n=" /etc/tlp.conf; then sed -i -E "s/^#?$n=.*/$k/" /etc/tlp.conf; else echo "$k" >> /etc/tlp.conf; fi
  done
  tlp start >/dev/null 2>&1 || true
  echo "thresholds: $(cat /sys/class/power_supply/BAT0/charge_control_start_threshold) / $(cat /sys/class/power_supply/BAT0/charge_control_end_threshold)"
fi

echo -e "\nPhase 7 done. Reboot, then:  systemd-analyze   (was 30.3 s)"
