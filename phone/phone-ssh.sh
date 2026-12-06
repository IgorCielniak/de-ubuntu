#!/bin/bash
# Run ON THE PHONE as root:   devel-su bash /home/defaultuser/phone-ssh.sh
# 1. SSH: key login only (the developer password stops working over the network; the laptop key keeps working)
# 2. Firewall: also allow SSH from the laptop over the home VPN (10.8.0.2), so "phone files" works anywhere
# 3. Restart connman so the firewall rule loads (network, hotspot and VPN drop for a few seconds)
# Undo: rm /etc/connman/firewall.d/20-ssh-from-laptop-vpn-firewall.conf; restore /etc/ssh/sshd_config.bak-phone-ssh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with devel-su."; exit 1; }
CFG=/etc/ssh/sshd_config
MARK="# phone-ssh.sh: key login only"

echo "== 1. SSH key login only"
[ -s /home/defaultuser/.ssh/authorized_keys ] || { echo "no authorized key for defaultuser — stopping, you would be locked out"; exit 1; }
if ! grep -qF "$MARK" "$CFG"; then
    cp -p "$CFG" "$CFG.bak-phone-ssh"
    # first match wins in sshd_config, so the settings go to the very top
    { echo "$MARK"
      echo "PasswordAuthentication no"
      echo "KbdInteractiveAuthentication no"
      echo "PermitRootLogin no"
      echo ""
      cat "$CFG.bak-phone-ssh"; } > "$CFG.new"
    chmod "$(stat -c %a "$CFG")" "$CFG.new"
    if /usr/sbin/sshd -t -f "$CFG.new"; then
        mv "$CFG.new" "$CFG"; echo "sshd: key login only"
    else
        rm -f "$CFG.new"; echo "!! the new sshd config did not validate — left unchanged"; exit 1
    fi
else
    echo "already done"
fi

echo "== 2. firewall: SSH from the laptop over the home VPN"
cat > /etc/connman/firewall.d/20-ssh-from-laptop-vpn-firewall.conf <<'EOF'
# phone-ssh.sh: SSH from the laptop (10.8.0.2) over the home WireGuard VPN only
[vpn]
IPv4.INPUT.RULES = -s 10.8.0.2/32 -p tcp -m tcp --dport 22 -j ACCEPT
EOF
echo "rule written"

echo "== 3. restarting connman (network back in a few seconds)"
sleep 2
systemctl restart connman
sleep 8
iptables -S 2>/dev/null | grep -- "--dport 22" | sed 's/^/   /'
echo "Done. On the laptop: phone-files (or the panel's Phone → files)."
