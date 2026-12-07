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
# settings: keep the ones already chosen (knobs / phone-lockctl), only set which phone
if [[ -f /etc/phone-lock.conf ]] && grep -q '^PHONE_BT=' /etc/phone-lock.conf; then
    sed -i "s/^PHONE_BT=.*/PHONE_BT=$mac/" /etc/phone-lock.conf
else
    printf '# phone-lock settings (phone-lockctl / knobs). Defaults: phone-lockctl get\nPHONE_BT=%s\n' "$mac" > /etc/phone-lock.conf
fi
chmod 644 /etc/phone-lock.conf
install -m 755 "$D/user/phone-lock" /usr/local/sbin/phone-lock
# phone-lockctl: change phone-lock's settings / pause it without a password (knobs uses it); only that program
install -m 755 -o root -g root "$D/user/phone-lockctl" /usr/local/sbin/phone-lockctl
U=${SUDO_USER:-$(logname 2>/dev/null)}
if [[ -n $U && $U != root ]]; then
    echo "$U ALL=(root) NOPASSWD: /usr/local/sbin/phone-lockctl" > /etc/sudoers.d/phone-lockctl.new
    chmod 440 /etc/sudoers.d/phone-lockctl.new
    visudo -cqf /etc/sudoers.d/phone-lockctl.new && mv /etc/sudoers.d/phone-lockctl.new /etc/sudoers.d/phone-lockctl
fi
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
echo "settings:"; /usr/local/sbin/phone-lockctl get | sed 's/^/  /'
echo -n "waiting for the phone: "
for i in $(seq 15); do sleep 1; journalctl -t phone-lock --since "-20 s" -q --no-pager | grep -q "phone in range" && { echo "in range"; break; }; done
(( i < 15 )) || echo "not seen yet (Bluetooth on, phone nearby?)"
echo "Phase 17 done. Log: journalctl -t phone-lock"
