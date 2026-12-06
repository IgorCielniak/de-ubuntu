#!/usr/bin/env bash
# Phase 17: lock the laptop when the phone leaves Bluetooth range (pair the phone first, e.g. in blueman).
# Run:  sudo bash ~/de-ubuntu/17-phone-lock.sh            (finds the paired Jolla by name)
#       sudo bash ~/de-ubuntu/17-phone-lock.sh AA:BB:...  (or give its Bluetooth address)
# Off:  sudo systemctl disable --now phone-lock
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
D=$(cd "$(dirname "$0")" && pwd)
mac=${1:-$(bluetoothctl devices Paired 2>/dev/null | grep -iE "jolla|sailfish" | awk '{print $2}' | head -1)}
[[ $mac =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]] || { echo "phone not found among paired devices; pair it first or pass its address"; exit 1; }
echo "phone: $mac ($(bluetoothctl info "$mac" | sed -n 's/^\s*Name: //p'))"
printf '# phone-lock: lock when this phone has not answered for LOCK_AFTER seconds\nPHONE_BT=%s\nLOCK_AFTER=10\nINTERVAL=2\n' "$mac" > /etc/phone-lock.conf
install -m 755 "$D/user/phone-lock" /usr/local/sbin/phone-lock
cat > /etc/systemd/system/phone-lock.service <<'EOF'
[Unit]
Description=Lock the screen when the paired phone leaves Bluetooth range
After=bluetooth.service
Requires=bluetooth.service
[Service]
ExecStart=/usr/local/sbin/phone-lock
Restart=on-failure
RestartSec=30
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload; systemctl enable phone-lock; systemctl restart phone-lock
echo -n "test ping to the phone: "; l2ping -c 1 -t 3 "$mac" >/dev/null 2>&1 && echo "answers" || echo "no answer (Bluetooth on, phone nearby?)"
echo "Phase 17 done. Log: journalctl -t phone-lock"
