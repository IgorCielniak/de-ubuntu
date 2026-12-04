#!/usr/bin/env bash
# Phase 10: no kernel error lines printed over the boot splash / ly login screen.
# They still go to the journal:  journalctl -b -p err
# Run:  sudo bash ~/de-ubuntu/10-quiet-console.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }

# after boot (from ~2 s on): only critical messages on the console (Ubuntu default 4 also shows errors)
cat > /etc/sysctl.d/99-quiet-console.conf <<'EOF'
# console shows only critical kernel messages; errors stay in the journal (journalctl -p err)
kernel.printk = 3 4 1 7
EOF
sysctl -q -p /etc/sysctl.d/99-quiet-console.conf

# early boot (before sysctl runs)
if ! grep -q 'loglevel=3' /etc/default/grub; then
  sed -i -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="([^"]*)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 loglevel=3"/' /etc/default/grub
  update-grub 2>&1 | tail -1
fi
grep '^GRUB_CMDLINE_LINUX_DEFAULT' /etc/default/grub
echo "console log level: $(cut -f1 /proc/sys/kernel/printk)"
echo -e "\nPhase 10 done. Next boot: no error text on the login screen."
