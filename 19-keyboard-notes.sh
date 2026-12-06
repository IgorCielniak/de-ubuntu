#!/usr/bin/env bash
# Phase 19: keyboard tweak (Caps Lock: tap = Esc, hold = Ctrl) with keyd, rclone for the notes sync,
# and clean-up of two services that failed during the phase 16 install.
# Run:  sudo bash ~/de-ubuntu/19-keyboard-notes.sh
# keyd emergency exit if a keyboard ever misbehaves: press Backspace + Escape + Enter together.
# Undo the keyboard part:  sudo systemctl disable --now keyd
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }

echo "== packages: keyd, rclone"
apt-get update -qq
apt-get install -y --no-install-recommends keyd rclone

echo "== keyd: Caps Lock = Esc when tapped, Ctrl when held (all keyboards)"
install -d /etc/keyd
cat > /etc/keyd/default.conf <<'EOF'
# keyd — managed by ~/de-ubuntu/19-keyboard-notes.sh
[ids]
*

[main]
# tap: Escape · hold (with another key): Control
capslock = overload(control, esc)
EOF
systemctl enable --now keyd >/dev/null 2>&1
systemctl restart keyd
keyd check /etc/keyd/default.conf 2>/dev/null && echo "keyd config ok"
echo "keyd: $(systemctl is-active keyd)"

echo "== clean up services that failed during the phase 16 install"
systemctl reset-failed autorandr.service usbguard-dbus.service 2>/dev/null || true
systemctl restart usbguard-dbus.service && echo "usbguard-dbus: $(systemctl is-active usbguard-dbus)"
echo "failed units now: $(systemctl --failed --no-legend --plain | wc -l)"

echo "Phase 19 done. Try: tap Caps Lock in vim = Esc; hold Caps Lock + C in a terminal = Ctrl+C."
