#!/usr/bin/env bash
# Phase 9: lid close locks the screen (everything keeps running), firewall, night light + lock packages.
# Run:  sudo bash ~/de-ubuntu/09-lid-firewall-nightlight.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"; UID_=$(id -u "$U")
H=$(getent passwd "$U" | cut -d: -f6)
asuser() { sudo -u "$U" HOME="$H" DISPLAY="${DISPLAY:-:0}" XAUTHORITY="${XAUTHORITY:-/run/user/$UID_/lyxauth}" \
  XDG_RUNTIME_DIR="/run/user/$UID_" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_/bus" "$@"; }

# brightness keys: brightnessctl writes the backlight through the video group (active at next login)
usermod -aG video "$U"

# xss-lock: runs betterlockscreen when logind says "lock"; gammastep: night light
apt-get install -y xss-lock gammastep

# Lid: lock, never suspend (on battery and on the charger); with an external monitor: nothing.
# Drop-in wins over /etc/systemd/logind.conf (which says "ignore").
mkdir -p /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/10-lid-lock.conf <<'EOF'
# closing the lid only locks the screen: builds, AI jobs, downloads keep running at full speed
[Login]
HandleLidSwitch=lock
HandleLidSwitchExternalPower=lock
HandleLidSwitchDocked=ignore
EOF
systemctl reload systemd-logind 2>/dev/null || echo "(logind: active after the next reboot)"
echo "lid: $(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandleLidSwitch 2>/dev/null)"

# start the locker in the running session (i3 starts it from now on)
asuser pgrep -x xss-lock >/dev/null || asuser i3-msg -q 'exec --no-startup-id xss-lock -- betterlockscreen -l' || true

# Firewall: nothing can connect in; everything going out, mDNS replies, DHCP keep working.
# Note: ports published by Docker containers (-p) bypass ufw, as always with Docker.
ufw default deny incoming
ufw default allow outgoing
ufw logging low
ufw --force enable
ufw status verbose | head -5

# night light now (the timer switches it at 20:00 / 07:00)
asuser "$H/.local/bin/nightlight" apply && echo "night light: $(asuser "$H/.local/bin/nightlight" get)"
echo -e "\nPhase 9 done. Close the lid: the screen locks, nothing stops."
