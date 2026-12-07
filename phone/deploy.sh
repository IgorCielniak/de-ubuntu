#!/usr/bin/env bash
# deploy.sh (run on the laptop) — install/update the phone's user services: call-watch (calls on the laptop),
# wake-watch (wake from the laptop), vpn-watch (VPN watchdog), batt-log (battery log, a 15-min timer). One SSH connection; restarts what changed.
# Secrets stay on the phone (~/.config/call-watch/); first-time setup of those: see call-watch / phone-call.
#   bash ~/de-ubuntu/phone/deploy.sh
set -euo pipefail
cd "$(dirname "$0")"
export SSH_AUTH_SOCK=${SSH_AUTH_SOCK:-/run/user/$(id -u)/gcr/ssh}
S=(call-watch wake-watch)
T=(batt-log)                     # timer-driven: script + .service + .timer
B=(l2sh l2claude)                # plain commands for the phone's terminal (~/.local/bin)
# vpn-watch runs as a ROOT system service (Sailfish lets only root/Settings switch a VPN): this copies the new version
# to ~/vpn-watch.new; installing it needs  devel-su sh ~/vpn-watch-root.sh  on the phone
cat vpn-watch-root.sh | ssh phone 'cat > ~/vpn-watch-root.sh'
cmp -s vpn-watch <(ssh phone 'cat /usr/local/sbin/vpn-watch 2>/dev/null') ||
    { ssh phone 'cat > ~/vpn-watch.new' < vpn-watch; echo "vpn-watch   changed: on the phone run  devel-su sh ~/vpn-watch-root.sh"; }
tar -cf - "${S[@]}" $(printf '%s.service ' "${S[@]}") "${B[@]}" "${T[@]}" $(printf '%s.service %s.timer ' "${T[@]}" "${T[@]}") | ssh phone '
    set -e; t=$(mktemp -d); tar -xf - -C "$t"; mkdir -p ~/.local/bin ~/.config/systemd/user; changed=""
    for s in '"${S[*]}"'; do
        if ! cmp -s "$t/$s" ~/.local/bin/$s || ! cmp -s "$t/$s.service" ~/.config/systemd/user/$s.service; then
            install -m 755 "$t/$s" ~/.local/bin/$s; install -m 644 "$t/$s.service" ~/.config/systemd/user/; changed="$changed $s"
        fi
    done
    for s in '"${B[*]}"'; do install -m 755 "$t/$s" ~/.local/bin/$s; done
    for s in '"${T[*]}"'; do
        install -m 755 "$t/$s" ~/.local/bin/$s; install -m 644 "$t/$s.service" "$t/$s.timer" ~/.config/systemd/user/
    done
    rm -rf "$t"; systemctl --user daemon-reload
    for s in '"${T[*]}"'; do
        systemctl --user enable --now "$s.timer" >/dev/null 2>&1
        printf "%-11s timer %s\n" "$s" "$(systemctl --user is-active $s.timer)"
    done
    for s in '"${S[*]}"'; do
        systemctl --user enable "$s" >/dev/null 2>&1
        case " $changed " in *" $s "*) systemctl --user restart "$s";; *) systemctl --user start "$s";; esac
        printf "%-11s %s%s\n" "$s" "$(systemctl --user is-active $s)" "$(case " $changed " in *" $s "*) echo " (updated)";; esac)"
    done'
