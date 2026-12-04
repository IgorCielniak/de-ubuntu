#!/usr/bin/env bash
# Check and repair /etc/restic after the 15:20 kernel crash (files written then came out empty/zeroed).
# Secrets are never printed. Uses your SSH access to the server (agent) to restore what's lost.
# Run:  sudo bash ~/de-ubuntu/fix-restic.sh
set -uo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U=${SUDO_USER:?}; UID_=$(id -u "$U"); B=$(cd "$(dirname "$0")" && pwd)/backup; R=/etc/restic
srv() { sudo -u "$U" SSH_AUTH_SOCK="/run/user/$UID_/gcr/ssh" ssh -o BatchMode=yes -o ConnectTimeout=40 proxmox "$@"; }
broken() { [[ ! -s $1 ]] || [[ -z $(tr -d '\0' < "$1" | head -c1) ]] || [[ $(tr -cd '\0' < "$1" | wc -c) -gt 0 ]]; }

echo "== files"
for f in known_hosts excludes backup.conf ssh_key repo.pass http.pass; do
  if broken "$R/$f"; then echo "  $f: BROKEN ($(stat -c %s "$R/$f" 2>/dev/null || echo missing) bytes)"; else echo "  $f: ok"; fi
done

echo "== non-secret files: reinstall from the repo"
install -m644 "$B/known_hosts" "$B/excludes" "$R/"; install -m644 "$B/backup.conf" "$R/backup.conf"
for h in "[213.156.100.120]:222" 192.168.1.204; do
  fp=$(ssh-keygen -F "$h" -f "$R/known_hosts" | grep -v '^#' | ssh-keygen -lf - 2>/dev/null | awk '{print $2}')
  echo "  $h -> ${fp:-NO KEY}"
done

echo "== SSH key"
if ! ssh-keygen -y -f "$R/ssh_key" >/dev/null 2>&1; then
  echo "  broken: making a new one and registering it on the server"
  rm -f "$R/ssh_key" "$R/ssh_key.pub"
  ssh-keygen -q -t ed25519 -N "" -C "x280 backup tunnel (only forwards to 192.168.1.205:8000)" -f "$R/ssh_key"
  pub=$(cat "$R/ssh_key.pub")
  srv "echo 'restrict,port-forwarding,permitopen=\"192.168.1.205:8000\" $pub' > /home/x280-backup/.ssh/authorized_keys" && echo "  new key registered"
else echo "  ok"; fi
chmod 600 "$R/ssh_key"

echo "== connection + passwords"
out=$(/usr/local/sbin/backup-x280 test 2>&1); echo "$out" | tail -2 | sed 's/^/  /'
if ! grep -q "repository OK" <<<"$out"; then
  if grep -qiE "401|unauthorized|authentication" <<<"$out$(cat /var/lib/backup-x280/restic.err 2>/dev/null)"; then
    echo "  HTTP password rejected: setting a new one on the server"
    umask 077; openssl rand -base64 48 | tr -dc A-Za-z0-9 | head -c 40 > "$R/http.pass"
    srv "pct exec 100 -- htpasswd -B -i /etc/restic-rest-server/users.htpasswd x280" < "$R/http.pass" >/dev/null 2>&1 && echo "  new HTTP password set (store it: sudo cat /etc/restic/http.pass)"
  fi
  if grep -qiE "wrong password|no key found" <<<"$out$(cat /var/lib/backup-x280/restic.err 2>/dev/null)" || broken "$R/repo.pass"; then
    echo "  repository password broken: fetching the server's copy"
    umask 077; srv "pct exec 100 -- cat /etc/backup/x280.pass" > "$R/repo.pass.new" && [[ -s $R/repo.pass.new ]] && mv "$R/repo.pass.new" "$R/repo.pass" && echo "  restored"
  fi
  out=$(/usr/local/sbin/backup-x280 test 2>&1); echo "$out" | tail -1 | sed 's/^/  retest: /'
fi
chmod 600 "$R"/*.pass "$R/ssh_key" 2>/dev/null
echo -e "\nDone. If it says repository OK: back up from the bar (click S) or wait for 12:00."
