#!/bin/bash
# Run ON THE PHONE as root:   devel-su bash /home/defaultuser/phone-vpn-keepalive.sh
# The home WireGuard VPN gets PersistentKeepalive=25: a tiny packet every 25 s keeps the mobile network's
# NAT path open, so the laptop can reach the phone (volume keys, phone files, KDE Connect) while it sleeps.
# Costs a little battery. Undo: run it with "off".
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with devel-su."; exit 1; }
VAL=25; [ "${1:-}" = off ] && VAL=0
found=0
for f in /home/defaultuser/.local/share/system/privileged/connman-vpn/provider_*/settings \
         /var/lib/connman-vpn/provider_*/settings; do
    [ -f "$f" ] || continue
    grep -q '^Type=wireguard' "$f" || continue
    cp -p "$f" "$f.bak-keepalive"
    if grep -q '^WireGuard.PersistentKeepalive=' "$f"; then
        sed -i "s/^WireGuard.PersistentKeepalive=.*/WireGuard.PersistentKeepalive=$VAL/" "$f"
    else
        sed -i "/^Type=wireguard/a WireGuard.PersistentKeepalive=$VAL" "$f"
    fi
    echo "set PersistentKeepalive=$VAL in $(grep -m1 '^Name=' "$f" | cut -d= -f2) ($f)"
    found=1
done
[ $found = 1 ] || { echo "no WireGuard VPN found in connman-vpn's settings"; exit 1; }
echo "restarting the VPN service in 3 s (VPN reconnects by itself; an SSH session over the VPN drops)"
setsid sh -c 'sleep 3; systemctl restart connman-vpn' </dev/null >/dev/null 2>&1 &
