#!/usr/bin/env bash
# Phase 11: daily whole-system backup to the home server (restic -> append-only rest-server).
# Run:  sudo bash ~/de-ubuntu/11-backups.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"; H=$(getent passwd "$U" | cut -d: -f6)
D=$(cd "$(dirname "$0")" && pwd); B=$D/backup; S=$D/secrets
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }

apt-get install -y restic >/dev/null && restic version | head -1

install -d -m 700 /etc/restic
if [[ -d $S ]]; then
  install -m 600 "$S/repo.pass" "$S/http.pass" /etc/restic/
  install -m 600 "$S/backup_key" /etc/restic/ssh_key
fi
install -m 644 "$B/excludes" "$B/known_hosts" /etc/restic/
install -m 644 "$B/backup.conf" /etc/restic/backup.conf
install -m 755 "$B/backup-x280" /usr/local/sbin/backup-x280
install -m 644 "$B/backup-x280.service" "$B/backup-x280-now.service" "$B/backup-x280.timer" "$B/backup-x280-verify.service" "$B/backup-x280-verify.timer" /etc/systemd/system/
install -d -m 755 /var/lib/backup-x280 /var/cache/restic

# the bar button may start a manual backup without a password (exactly this command)
echo "$U ALL=(root) NOPASSWD: /usr/bin/systemctl start --no-block backup-x280-now.service" > /etc/sudoers.d/backup-x280.new
chmod 440 /etc/sudoers.d/backup-x280.new
visudo -cqf /etc/sudoers.d/backup-x280.new && mv /etc/sudoers.d/backup-x280.new /etc/sudoers.d/backup-x280

systemctl daemon-reload
systemctl enable --now backup-x280.timer backup-x280-verify.timer
systemctl list-timers backup-x280.timer --no-pager | sed -n 2p

# check the repository is reachable (same connection logic as the backups)
echo -e "\nConnecting to the server..."
/usr/local/sbin/backup-x280 test || echo "!! not reachable now; backups retry daily (and: sudo backup-x280 test)"

if [[ -d $S ]]; then
  echo -e "\n================ SAVE THIS (password manager / on paper) ================"
  echo "Repository password (decrypts the backups): $(cat /etc/restic/repo.pass)"
  echo "Server login x280, HTTP password:           $(cat /etc/restic/http.pass)"
  echo "Both are needed to restore onto a new disk. The server keeps the repository password"
  echo "(container 100: /etc/backup/x280.pass) but only a hash of the HTTP one."
  echo "========================================================================="
  if ask "Saved it? Then delete the setup copies in $S"; then
    shred -u "$S"/* && rmdir "$S" && echo "removed $S"
  fi
fi

if ask "Start the first backup now? (~45 GB: only at home on Wi-Fi, NOT on the phone hotspot; the bar shows S run)"; then
  systemctl start --no-block backup-x280-now.service
  echo "Running. Follow it with:  journalctl -fu backup-x280"
fi
echo -e "\nPhase 11 done. Daily at 12:00 (or at next boot if missed). Status: backup-x280 status"
