#!/usr/bin/env bash
# Phase 15: VPN connects by itself away from home, turbo fix, missing GTK font, touchpad tool.
# Run:  sudo bash ~/de-ubuntu/15-auto-vpn-fixes.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
D=$(cd "$(dirname "$0")" && pwd)

echo "== automatic VPN (NetworkManager dispatcher)"
install -m 755 -o root -g root "$D/user/90-home-vpn" /etc/NetworkManager/dispatcher.d/90-home-vpn
dev=$(ip route get 1.1.1.1 | sed -n 's/.* dev \([^ ]*\).*/\1/p')
/etc/NetworkManager/dispatcher.d/90-home-vpn "$dev" up
sleep 3
echo "VPN now: $(nmcli -t -f NAME connection show --active | grep -qx home && echo on || echo off) (network: $dev)"
journalctl -t home-vpn -n 1 --no-pager -o cat 2>/dev/null || true

echo "== powermode: turbo never below the firmware's own limits"
install -m 755 -o root -g root "$D/powermode" /usr/local/bin/powermode
/usr/local/bin/powermode get

echo "== the GTK font (Adwaita Sans) and xinput (touchpad settings in knobs)"
apt-get install -y fonts-adwaita xinput
fc-list : family | grep -m1 "Adwaita Sans" || echo "!! Adwaita Sans still not found"
echo -e "\nPhase 15 done. Log out/in once for the font in all apps."
