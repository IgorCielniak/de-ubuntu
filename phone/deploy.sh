#!/usr/bin/env bash
# deploy.sh (run on the laptop) — install/update the phone's user services: call-watch (calls on the laptop),
# wake-watch (wake from the laptop), vpn-watch (VPN watchdog). One SSH connection; restarts what changed.
# Secrets stay on the phone (~/.config/call-watch/); first-time setup of those: see call-watch / phone-call.
#   bash ~/de-ubuntu/phone/deploy.sh
set -euo pipefail
cd "$(dirname "$0")"
export SSH_AUTH_SOCK=${SSH_AUTH_SOCK:-/run/user/$(id -u)/gcr/ssh}
S=(call-watch wake-watch vpn-watch)
tar -cf - "${S[@]}" $(printf '%s.service ' "${S[@]}") | ssh phone '
    set -e; t=$(mktemp -d); tar -xf - -C "$t"; mkdir -p ~/.local/bin ~/.config/systemd/user; changed=""
    for s in '"${S[*]}"'; do
        if ! cmp -s "$t/$s" ~/.local/bin/$s || ! cmp -s "$t/$s.service" ~/.config/systemd/user/$s.service; then
            install -m 755 "$t/$s" ~/.local/bin/$s; install -m 644 "$t/$s.service" ~/.config/systemd/user/; changed="$changed $s"
        fi
    done
    rm -rf "$t"; systemctl --user daemon-reload
    for s in '"${S[*]}"'; do
        systemctl --user enable "$s" >/dev/null 2>&1
        case " $changed " in *" $s "*) systemctl --user restart "$s";; *) systemctl --user start "$s";; esac
        printf "%-11s %s%s\n" "$s" "$(systemctl --user is-active $s)" "$(case " $changed " in *" $s "*) echo " (updated)";; esac)"
    done'
