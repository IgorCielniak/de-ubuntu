#!/usr/bin/env bash
# Phase 16c — fixes after the first run of 16/16b. Run as YOURSELF (asks for the fingerprint once):
#   bash ~/de-ubuntu/16c-fixes.sh
set -uo pipefail
[[ $EUID -ne 0 ]] || { echo "Run as your user, not with sudo."; exit 1; }
step() { echo -e "\n== $*"; }

step "USBGuard: permission file must be 0600, then start"
sudo sh -c "chmod 600 '/etc/usbguard/IPCAccessControl.d/:$USER' && systemctl reset-failed usbguard && systemctl restart usbguard"
sleep 1; echo "usbguard: $(systemctl is-active usbguard)"
usbguard list-devices 2>/dev/null | awk '{print $2}' | sort | uniq -c
systemctl --user restart usb-notify.service; echo "usb-notify: $(systemctl --user is-active usb-notify)"

step "clipmenu (clipboard history) and bash-preexec, built as small native packages"
command -v clipmenud >/dev/null || lpm build github:cdown/clipmenu --native
ls /usr/share/bash-preexec/bash-preexec.sh /usr/local/share/bash-preexec/bash-preexec.sh 2>/dev/null ||
    lpm build github:rcaloras/bash-preexec --native
pgrep -x clipmenud >/dev/null || { command -v clipmenud >/dev/null && setsid -f clipmenud >/dev/null 2>&1; }
echo "clipmenud: $(pgrep -x clipmenud >/dev/null && echo running || echo 'NOT running')"

echo -e "\nPhase 16c done. Open a new terminal: starship prompt + Ctrl+R (atuin) there."
