#!/usr/bin/env bash
# Phase 21: file search (Super+Shift+F, ~/.local/bin/ff): fzf + fd-find + bat (coloured previews);
# powermode fix: on the charger the firmware's own power limits (29/44 W) are kept instead of being forced
# down to the battery's 15/29 W, and turbo starts from them.
# Run:  sudo bash ~/de-ubuntu/21-search-power.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
D=$(dirname "$(readlink -f "$0")")
apt-get update -qq
apt-get install -y --no-install-recommends fzf fd-find bat
echo "fzf $(fzf --version | cut -d' ' -f1) · $(fdfind --version) · $(batcat --version | cut -d' ' -f1-2)"
install -m755 -o root -g root "$D/powermode" /usr/local/bin/powermode
mode=$(/usr/local/bin/powermode get)
[[ $mode == custom ]] && mode=balanced
/usr/local/bin/powermode "$mode" >/dev/null && echo "powermode updated, $mode applied again: $(/usr/local/bin/powermode status | grep 'Power cap')"
echo "Phase 21 done. Try Super+Shift+F."
