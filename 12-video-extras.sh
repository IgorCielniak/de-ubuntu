#!/usr/bin/env bash
# Phase 12: hardware video decoding (Firefox/mpv use the GPU: ~2-4 W less while watching video),
# plus the updated backup-x280 (status works without sudo).
# Run:  sudo bash ~/de-ubuntu/12-video-extras.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
D=$(cd "$(dirname "$0")" && pwd)
apt-get install -y intel-media-va-driver vainfo >/dev/null
U=${SUDO_USER:-}; [[ -n $U ]] && sudo -u "$U" DISPLAY="${DISPLAY:-:0}" vainfo 2>&1 | grep -E "Driver version|VAProfileH264Main|VAProfileHEVCMain |VAProfileVP9Profile0" | head -4
install -m755 "$D/backup/backup-x280" /usr/local/sbin/backup-x280
echo -e "\nPhase 12 done. Restart Firefox; check about:support -> Media -> Hardware video decoding."
