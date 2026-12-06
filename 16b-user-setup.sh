#!/usr/bin/env bash
# Phase 16b — run as YOURSELF after 16-cool-setup.sh (lpm asks for sudo where it needs it):
#   bash ~/de-ubuntu/16b-user-setup.sh
set -uo pipefail
[[ $EUID -ne 0 ]] || { echo "Run as your user, not with sudo."; exit 1; }
: "${SSH_AUTH_SOCK:=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/gcr/ssh}"; export SSH_AUTH_SOCK
step() { echo -e "\n== $*"; }

step "lpm: clipmenu and bash-preexec from Arch, rofi-calc built against this rofi"
command -v clipmenu >/dev/null || lpm install arch:clipmenu
lpm list 2>/dev/null | grep -q bash-preexec || lpm install arch:bash-preexec
f=$(find /usr /opt /var/lib -xdev -path '*bash-preexec/bash-preexec.sh' 2>/dev/null | head -1)
if [[ -n $f ]]; then mkdir -p ~/.local/share/bash-preexec && ln -sf "$f" ~/.local/share/bash-preexec/bash-preexec.sh && echo "bash-preexec: $f"
else echo "!! bash-preexec.sh not found after install"; fi
rofi -help 2>/dev/null | grep -qw calc || lpm build github:svenstaro/rofi-calc --native
rofi -help 2>/dev/null | grep -qw calc && echo "rofi calc mode: available" || echo "!! rofi calc mode missing"

step "autorandr: this screen setup is the profile 'laptop' (default when nothing else matches)"
autorandr --save laptop --force && autorandr --default laptop && autorandr

step "calendar: Nextcloud -> ~/.local/share/calendars (vdirsyncer), shown by khal / the clock"
yes | vdirsyncer discover >/dev/null && vdirsyncer metasync && vdirsyncer sync && echo "calendars: $(ls ~/.local/share/calendars | paste -sd' ')"
systemctl --user daemon-reload; systemctl --user enable --now vdirsyncer.timer

step "atuin: shell history synced with https://atuin.home.arpa (end-to-end encrypted)"
if ! atuin status 2>/dev/null | grep -qi "username"; then
    read -rp "atuin username [igor]: " u; u=${u:-igor}
    read -rp "email (only stored on your own server): " m
    atuin register -u "$u" -e "$m"     # asks for a password
fi
atuin import bash >/dev/null 2>&1 || true
atuin sync
echo "!! Store the atuin encryption key in your password manager (needed on new machines):"
echo "   atuin key"

step "start: clipboard history, phone link"
pgrep -x clipmenud >/dev/null || i3-msg -q 'exec --no-startup-id sh -c "CM_MAX_CLIPS=50 CM_IGNORE_WINDOW=\"(Bitwarden|Vaultwarden|KeePass|pinentry|[Pp]assword)\" exec clipmenud"'
pgrep -f kdeconnectd >/dev/null || (setsid -f /usr/lib/x86_64-linux-gnu/libexec/kdeconnectd >/dev/null 2>&1 || setsid -f kdeconnectd >/dev/null 2>&1)
i3-msg -q reload; ~/.local/bin/eww reload >/dev/null 2>&1
echo -e "\nPhase 16b done. Open a new terminal for the new prompt and Ctrl+R history search."
echo "Phone link: install 'Sailfish Connect' on the phone, then pair from the phone (laptop shows up when both are on the same network or the phone VPN is on)."
