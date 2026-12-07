#!/usr/bin/env bash
# Phase 20: monthly backup restore test (+ autorandr start-limit fix) (backup-x280 verify): restic check + 20 random unchanged files restored
# from the latest snapshot and compared with the originals. Result: /var/lib/backup-x280/verify.json
# (health report, knobs); a failure shows a critical notification.
# Run:  sudo bash ~/de-ubuntu/20-backup-verify.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
B=$(cd "$(dirname "$0")" && pwd)/backup
install -m 755 "$B/backup-x280" /usr/local/sbin/backup-x280
install -m 644 "$B/backup-x280-verify.service" "$B/backup-x280-verify.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now backup-x280-verify.timer
systemctl list-timers backup-x280-verify.timer --no-pager | sed -n 2p
# autorandr's hook is triggered several times per resume (sleep hook + lid listener): no start limit, so it
# doesn't show as "failed" after a successful run
install -d /etc/systemd/system/autorandr.service.d
printf '[Unit]\nStartLimitIntervalSec=0\n' > /etc/systemd/system/autorandr.service.d/no-start-limit.conf
systemctl daemon-reload; systemctl reset-failed autorandr.service 2>/dev/null || true

echo -e "\nFirst test now (a few minutes; skipped on mobile data unless --now):"
/usr/local/sbin/backup-x280 verify --now || true
echo "Phase 20 done. Later: sudo backup-x280 verify --now   ·   result: cat /var/lib/backup-x280/verify.json"
