#!/bin/sh
# vpn-watch-root.sh — run ONCE on the phone as root:  devel-su sh ~/vpn-watch-root.sh
# Switching the VPN: connman-vpnd's own Connect/Disconnect accept only connmand as caller; the supported way is
# net.connman.Service.Connect/Disconnect on the vpn_ service, which Sailfish allows only for the privileged group
# (the Settings app) and root. So vpn-watch runs as a root system service. This script:
#   1. puts the original vpn-dbus-access.conf back (from vpn-access.sh's .orig copy) and restarts connman-vpn
#   2. checks that root may switch the VPN through net.connman.Service (stops here, nothing installed, if not)
#   3. installs /usr/local/sbin/vpn-watch (root-owned copy: a root service must not run a user-writable file)
#      and /etc/systemd/system/vpn-watch.service, and starts it. Its log/state stay in /home/defaultuser/.cache.
# Later updates of vpn-watch need this script again (deploy.sh copies the new version to ~/vpn-watch.new).
set -u
[ "$(id -u)" = 0 ] || { echo "run it as root: devel-su sh $0"; exit 1; }
U=/home/defaultuser
F=/etc/connman/vpn-dbus-access.conf
S=/net/connman/service/vpn_213_156_100_120_sailfishos_org
if [ -e "$F.orig" ]; then cat "$F.orig" > "$F" && rm -f "$F.orig" && systemctl restart connman-vpn && echo "1. original VPN access rules back"; sleep 3; fi
r=$(gdbus call --system --timeout 20 --dest net.connman --object-path "$S" --method net.connman.Service.Disconnect 2>&1)
case $r in *PermissionDenied*) echo "2. root is refused too ($r): stopped, nothing installed"; exit 1 ;; esac
echo "2. root may switch the VPN (${r:-ok})"
SRC=$U/vpn-watch.new
[ -f "$SRC" ] || { [ -x /usr/local/sbin/vpn-watch ] && echo "3. no new vpn-watch to install (deploy.sh copies it to $SRC)"; exit 0; }
install -o root -g root -m 755 "$SRC" /usr/local/sbin/vpn-watch && rm -f "$SRC"
cat > /etc/systemd/system/vpn-watch.service <<'U'
[Unit]
Description=Home VPN: off on the home Wi-Fi, on elsewhere, reconnect when stuck (vpn-watch)
After=connman.service connman-vpn.service

[Service]
ExecStart=/usr/local/sbin/vpn-watch
Environment=HOME=/home/defaultuser
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
U
systemctl daemon-reload && systemctl enable vpn-watch.service >/dev/null 2>&1 && systemctl restart vpn-watch.service
echo "3. vpn-watch now runs as root: $(systemctl is-active vpn-watch.service)"
