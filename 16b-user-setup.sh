#!/usr/bin/env bash
# Phase 16b — run as YOURSELF after 16-cool-setup.sh (lpm asks for sudo where it needs it):
#   bash ~/de-ubuntu/16b-user-setup.sh
set -uo pipefail
[[ $EUID -ne 0 ]] || { echo "Run as your user, not with sudo."; exit 1; }
: "${SSH_AUTH_SOCK:=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/gcr/ssh}"; export SSH_AUTH_SOCK
step() { echo -e "\n== $*"; }

step "lpm: clipmenu, bash-preexec and rofi-calc built as small native packages (build overrides in ~/.config/lpm/builds)"
# (arch:clipmenu would pull ~250 MB of Arch base for a few KB of program)
command -v clipmenud >/dev/null || lpm build github:cdown/clipmenu --native
ls /usr/share/bash-preexec/bash-preexec.sh /usr/local/share/bash-preexec/bash-preexec.sh >/dev/null 2>&1 || lpm build github:rcaloras/bash-preexec --native
rofi -help 2>/dev/null | grep -qw calc || lpm build github:svenstaro/rofi-calc --native
rofi -help 2>/dev/null | grep -qw calc && echo "rofi calc mode: available" || echo "!! rofi calc mode missing"

step "autorandr: this screen setup is the profile 'laptop' (default when nothing else matches)"
autorandr --save laptop --force && autorandr --default laptop && autorandr

step "calendar: Nextcloud -> ~/.local/share/calendars (vdirsyncer), shown by khal / the clock"
{ yes || true; } | vdirsyncer discover >/dev/null; vdirsyncer metasync && vdirsyncer sync && echo "calendars: $(ls ~/.local/share/calendars | paste -sd' ')"
systemctl --user daemon-reload; systemctl --user enable --now vdirsyncer.timer

step "atuin: shell history synced with https://atuin.home.arpa (end-to-end encrypted)"
if atuin status 2>/dev/null | grep -qi "username"; then
    export ATUIN_SESSION=${ATUIN_SESSION:-$(atuin uuid)}
    atuin import bash >/dev/null 2>&1 || true
    atuin sync
elif [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    echo "atuin: not logged in — later: atuin login -u igor (password + the key from your password manager), then atuin sync"
else
    echo "Already have an atuin account (registration is closed on the server)? Then Ctrl+C here and run: atuin login -u igor"
    read -rp "atuin username [igor]: " u; u=${u:-igor}
    read -rp "email (only stored on your own server): " m
    atuin register -u "$u" -e "$m"     # asks for a password
    export ATUIN_SESSION=${ATUIN_SESSION:-$(atuin uuid)}
    atuin import bash >/dev/null 2>&1 || true
    atuin sync
    echo "!! Store the atuin encryption key in your password manager (needed on new machines):"
    echo "   atuin key"
fi

step "start: clipboard history, phone link"
pgrep -x clipmenud >/dev/null || { command -v clipmenud >/dev/null && setsid -f clipmenud >/dev/null 2>&1; }
pgrep -f kdeconnectd >/dev/null || (setsid -f /usr/lib/x86_64-linux-gnu/libexec/kdeconnectd >/dev/null 2>&1 || setsid -f kdeconnectd >/dev/null 2>&1)
i3-msg -q reload; ~/.local/bin/eww reload >/dev/null 2>&1
echo -e "\nPhase 16b done. Open a new terminal for the new prompt and Ctrl+R history search."
echo "Phone link: install 'Sailfish Connect' on the phone, then pair from the phone (laptop shows up when both are on the same network or the phone VPN is on)."
