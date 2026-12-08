#!/usr/bin/env bash
# Phase 16: command palette (rofi), clipboard history, phone link (KDE Connect), media/calendar,
# shell history sync (atuin), prompt (starship), display profiles (autorandr), USBGuard.
# Run:  sudo bash ~/de-ubuntu/16-cool-setup.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U=${SUDO_USER:?run via sudo from your user}
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }

echo "== packages from Ubuntu"
apt-get install -y rofi rofimoji qalc xdotool xclip xsel autorandr playerctl khal vdirsyncer starship atuin usbguard \
    rofi-dev libqalculate-dev
apt-get install -y --no-install-recommends kdeconnect

echo "== firewall: KDE Connect (phone link) only from home, the home VPN and the phone's hotspot"
# (not every private range: public Wi-Fi uses them too — see docs/security-review.md, phase 22)
for net in 192.168.1.0/24 10.8.0.0/24 172.28.172.0/24; do
    ufw allow from $net to any port 1714:1764 proto tcp comment "KDE Connect" >/dev/null
    ufw allow from $net to any port 1714:1764 proto udp comment "KDE Connect" >/dev/null
done
ufw status | grep -c "KDE Connect" | sed 's/^/KDE Connect firewall rules: /'

if ask "USBGuard: allow every USB device connected now (incl. the internal camera, fingerprint reader, modem, Bluetooth) and block new ones until you allow them?"; then
    install -d -m 700 /etc/usbguard
    usbguard generate-policy > /etc/usbguard/rules.conf.new
    echo "devices allowed now: $(grep -c '^allow' /etc/usbguard/rules.conf.new)"
    mv /etc/usbguard/rules.conf.new /etc/usbguard/rules.conf; chmod 600 /etc/usbguard/rules.conf
    # your user may list/allow devices (for the notification with an "allow" action) and get events
    C=/etc/usbguard/usbguard-daemon.conf
    if grep -qE "^#?IPCAllowedUsers=" $C; then sed -i -E "s/^#?IPCAllowedUsers=.*/IPCAllowedUsers=root $U/" $C
    else echo "IPCAllowedUsers=root $U" >> $C; fi
    grep -E "^(IPCAllowedUsers|ImplicitPolicyTarget|PresentDevicePolicy)=" $C
    install -d -m 755 /etc/usbguard/IPCAccessControl.d
    install -m 600 /dev/null /etc/usbguard/IPCAccessControl.d/:$U   # usbguard refuses to start unless it is 0600
    printf 'Devices=list,modify,listen\nPolicy=list\nExceptions=listen\n' > /etc/usbguard/IPCAccessControl.d/:$U
    systemctl enable --now usbguard >/dev/null 2>&1; systemctl restart usbguard; sleep 1
    systemctl is-active usbguard; usbguard list-devices 2>/dev/null | awk '{print $2}' | sort | uniq -c
fi
echo -e "\nPhase 16 (system part) done. Now, as yourself (no sudo):"
echo "  lpm install arch:clipmenu"
echo "  lpm build github:svenstaro/rofi-calc --native"
