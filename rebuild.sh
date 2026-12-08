#!/usr/bin/env bash
# rebuild.sh — rebuild this whole setup on a FRESH Ubuntu 26.04 install (new laptop, clean reinstall).
# (Dead disk and you want everything back exactly as it was, files included? That is a restic restore of the
#  whole system instead: backup/RESTORE.md.)
#
# On the fresh install, logged in as your user, at home (or with the old VPN config at hand):
#   sudo apt install -y git && git clone https://github.com/IgorCielniak/de-ubuntu ~/de-ubuntu
#   bash ~/de-ubuntu/rebuild.sh
#
# Steps (each logged to ~/rebuild-logs/; the run can be resumed with --from STEP):
#   secrets   restore only the secrets from the last restic backup: SSH keys, Wi-Fi + VPN connections,
#             backup credentials, login keyring, Bluetooth pairings, KDE Connect pairing, atuin key, ntfy topic
#             (asks for the two backup passwords from your password manager)
#   dotfiles  ~/.dotfiles (bare repo) from Forgejo, checked out into ~ (overwritten files are kept aside)
#   lpm       lpm from its GitHub release (signature checked against the key pinned below)
#   phases    every phase in order, unattended; hands-on prompts (fingerprint, TPM, first backup) are declined
#   tools     eww (the commit the laptop runs), i3lock-color, betterlockscreen, knobs, msgs (built with lpm)
#   user      16b user setup, user services and timers enabled
# Options:
#   --yes             no questions at all (secrets step needs RESTIC_PASSWORD / RESTIC_REST_PASSWORD in the env)
#   --skip-secrets    fresh identity instead (test machines)
#   --dotfiles SRC    another dotfiles source (git URL or a git bundle file); KNOBS_SRC=… / MSGS_SRC=… likewise for knobs / msgs
#   --from STEP       start at this step (secrets dotfiles lpm phases tools user)
#   --only STEP       run just this step
# GitHub allows 60 API requests an hour without a token, and a rebuild's lpm builds use more: without one the
# tools step waits for the hourly reset when needed. GITHUB_TOKEN=… (any token, no scopes) avoids the waiting.
set -uo pipefail
[[ $EUID -ne 0 ]] || { echo "Run as your user (it uses sudo itself)."; exit 1; }

REPO=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
LOG=~/rebuild-logs; mkdir -p "$LOG"
DOTFILES=git@forge:igor/dotfiles.git
SERVER_LAN=192.168.1.205
YES=0 SKIP_SECRETS=0 FROM=secrets ONLY=""
STEPS=(secrets dotfiles lpm phases tools user)
# lpm's release key (also in lpm's own install.sh and self-update); the downloaded installer must carry it
LPM_PUBKEY='MCowBQYDK2VwAyEAmqpSVsvGhe4pgZmeWLLT2Vv3HlDFlVKoWgZseTCIAD4='
SYSTEM_PHASES=(01 02 03 04 06 07 08 09 10 11 12 13 14 15 16 18 19 20 21 22)     # 05 (fingerprint/TPM) and 17 (phone) are hands-on
DECLINE='fingerprint|[Ee]nroll|template|finger|TPM|first backup|Saved it|delete the setup copies'

while [[ $# -gt 0 ]]; do
    case $1 in
        --yes) YES=1 ;; --skip-secrets) SKIP_SECRETS=1 ;;
        --dotfiles) DOTFILES=$2; shift ;; --from) FROM=$2; shift ;; --only) ONLY=$2; shift ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        *) echo "unknown option $1"; exit 1 ;;
    esac; shift
done

declare -A RESULT
say()  { printf '\n\033[1;35m== %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m!! %s\033[0m\n' "$*"; }
want() {  # should this step run?
    [[ -n $ONLY ]] && { [[ $1 == "$ONLY" ]]; return; }
    local s seen=0; for s in "${STEPS[@]}"; do [[ $s == "$FROM" ]] && seen=1; [[ $s == "$1" ]] && return $(( !seen )); done; return 1
}

exec > >(tee -a "$LOG/rebuild-$(date +%F-%H%M).log") 2>&1
say "rebuild of the X280 setup from $REPO (logs: $LOG)"
. /etc/os-release; [[ $VERSION_ID == 26.04 ]] || warn "this is Ubuntu $VERSION_ID; the phases were written for 26.04"
sudo -n true 2>/dev/null || sudo -v || exit 1          # asks once (password or fingerprint) unless sudo is passwordless
( while true; do sudo -n true 2>/dev/null; sleep 50; done ) & KEEP=$!; trap 'kill $KEEP 2>/dev/null' EXIT
sudo apt-get update -qq && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git curl openssl restic jq >/dev/null

# ---------------------------------------------------------------- secrets
step_secrets() {
    if (( SKIP_SECRETS )); then
        say "secrets: skipped — new SSH key"
        [[ -f ~/.ssh/id_ed25519 ]] || ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/id_ed25519 -C "$USER@$(hostname)-rebuild"
        echo "public key (add it to Forgejo if this machine should push): $(cat ~/.ssh/id_ed25519.pub)"
        return 0
    fi
    say "secrets: restore from the last backup on the home server"
    curl -s -m 5 -o /dev/null "http://$SERVER_LAN:8000/" || { warn "backup server $SERVER_LAN not reachable — be at home on the LAN (or use --skip-secrets)"; return 1; }
    if [[ -z ${RESTIC_PASSWORD:-} ]]; then read -rsp "backup repository password: " RESTIC_PASSWORD; echo; fi
    if [[ -z ${RESTIC_REST_PASSWORD:-} ]]; then read -rsp "backup HTTP password (login x280): " RESTIC_REST_PASSWORD; echo; fi
    local H=/home/$USER inc=()
    for p in "$H/.ssh" "$H/.local/share/keyrings" "$H/.config/kdeconnect" "$H/.local/share/atuin/key" \
             "$H/de-ubuntu/user/ntfy-topic.txt" /etc/restic /etc/NetworkManager/system-connections /var/lib/bluetooth; do
        inc+=(--include "$p")
    done
    sudo env RESTIC_REPOSITORY="rest:http://$SERVER_LAN:8000/x280/" RESTIC_REST_USERNAME=x280 \
        RESTIC_PASSWORD="$RESTIC_PASSWORD" RESTIC_REST_PASSWORD="$RESTIC_REST_PASSWORD" \
        restic restore latest --target / "${inc[@]}" || return 1
    unset RESTIC_PASSWORD RESTIC_REST_PASSWORD
    sudo chown -R "$USER:$USER" "$H/.ssh" "$H/.local" "$H/.config" "$H/de-ubuntu/user" 2>/dev/null
    chmod 700 "$H/.ssh"; chmod 600 "$H"/.ssh/id_* 2>/dev/null
    sudo nmcli connection reload; sudo systemctl restart bluetooth 2>/dev/null
    echo "restored: SSH keys, Wi-Fi/VPN connections, backup credentials, keyring, Bluetooth + KDE Connect pairings, atuin key"
}

# ---------------------------------------------------------------- dotfiles
step_dotfiles() {
    say "dotfiles from $DOTFILES"
    local D="git --git-dir=$HOME/.dotfiles --work-tree=$HOME"
    if [[ ! -d ~/.dotfiles ]]; then
        if [[ -f $DOTFILES ]]; then git clone --bare "$DOTFILES" ~/.dotfiles || return 1
        else GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new" git clone --bare "$DOTFILES" ~/.dotfiles || return 1; fi
    fi
    $D config status.showUntrackedFiles no
    # files a fresh install already has (.bashrc, .profile, …) are moved aside, not lost
    local aside=~/.dotfiles-replaced/$(date +%F-%H%M%S) f
    while read -r f; do
        [[ -e ~/$f ]] && { mkdir -p "$aside/$(dirname "$f")"; mv ~/"$f" "$aside/$f"; }
    done < <($D ls-tree -r --name-only HEAD)
    $D checkout -f HEAD -- . && echo "checked out $($D ls-files | wc -l) files (replaced ones kept in $aside)"
}

# ---------------------------------------------------------------- lpm
lpm_sources() {  # the same sources as on the laptop; builds on Ubuntu need the "ubuntu" one
    local s
    for s in ubuntu debian alpine arch fedora void; do lpm source enable "$s" >/dev/null 2>&1 || sudo lpm source enable "$s" >/dev/null 2>&1; done
    echo "lpm sources: $(lpm source list 2>/dev/null | awk '$2=="enabled"{print $1}' | paste -sd' ')"
    say "lpm: refreshing package indexes (a few minutes the first time)"
    lpm update -q || sudo lpm update -q
}
step_lpm() {
    if command -v lpm >/dev/null; then say "lpm: already installed ($(lpm --version 2>/dev/null | head -1))"; lpm_sources; return; fi
    say "lpm from its GitHub release"
    local tmp; tmp=$(mktemp -d)
    curl -fsSL -o "$tmp/install.sh" https://github.com/IgorCielniak/lpm/releases/latest/download/install.sh || return 1
    grep -qF "$LPM_PUBKEY" "$tmp/install.sh" || { warn "the downloaded lpm installer does not carry the pinned release key — stopped"; return 1; }
    sudo env LPM_REQUIRE_SIGNATURE=1 LPM_INSTALL_DIR=/usr/bin sh "$tmp/install.sh"; local rc=$?
    rm -rf "$tmp"; (( rc == 0 )) || return $rc
    lpm_sources
}

# ---------------------------------------------------------------- phases
step_phases() {
    local p f rc failed=()
    APTYES=$(mktemp); echo 'APT::Get::Assume-Yes "true";' > "$APTYES"; chmod 644 "$APTYES"   # unattended: apt never asks
    for p in "${SYSTEM_PHASES[@]}"; do
        f=$(ls "$REPO"/"$p"-*.sh 2>/dev/null | head -1); [[ -n $f ]] || continue
        if [[ $p == 03 ]] && ! dpkg -s ly >/dev/null 2>&1; then          # phase 03 needs the ly login manager
            say "ly login manager (lpm native build, needed by phase 03)"
            lpm build codeberg:fairyglade/ly --native -y || warn "ly build failed — phase 03 will stop"
        fi
        say "phase $(basename "$f")"
        sudo DEUBUNTU_AUTO=1 DEUBUNTU_DECLINE="$DECLINE" DEBIAN_FRONTEND=noninteractive APT_CONFIG="$APTYES" \
            bash "$f" < /dev/null 2>&1 | tee "$LOG/phase-$p.log"
        rc=${PIPESTATUS[0]}; RESULT[phase-$p]=$rc
        (( rc == 0 )) || { failed+=("$p"); warn "phase $p exited $rc (log: $LOG/phase-$p.log) — continuing"; }
    done
    (( ${#failed[@]} == 0 ))
}

# ---------------------------------------------------------------- tools
step_tools() {
    command -v lpm >/dev/null || { warn "lpm missing"; return 1; }
    local rc=0
    # recipes: ~/.config/lpm/builds/github/<owner>/<repo>.toml (dotfiles); everything lands in /usr/local/bin
    # (a native .deb) and ~/.local/bin points at it, because the configs call ~/.local/bin/<tool>
    mkdir -p ~/.local/bin
    gh_wait() {  # [MIN] without a token: when fewer than MIN (10) GitHub API requests are left this hour, wait for
        waited=0  # the reset (sets waited=1)
        [[ -n ${GITHUB_TOKEN:-}${GH_TOKEN:-} ]] && return 0
        local left reset w
        read -r left reset < <(curl -fsS -m 10 https://api.github.com/rate_limit 2>/dev/null |
            python3 -c 'import json,sys; c=json.load(sys.stdin)["resources"]["core"]; print(c["remaining"], c["reset"])' 2>/dev/null) || return 0
        [[ $left =~ ^[0-9]+$ ]] && (( left < ${1:-10} )) || return 0
        w=$(( reset - $(date +%s) + 5 )); (( w > 0 )) || return 0
        say "GitHub: $left API requests left this hour (no GITHUB_TOKEN): waiting $(( w / 60 + 1 )) min for the reset"
        sleep "$w"; waited=1
    }
    tool() {  # name, lpm source
        if [[ -x ~/.local/bin/$1 && ! -L ~/.local/bin/$1 ]] || [[ -x /usr/local/bin/$1 ]]; then echo "$1: already there"
        else
            [[ $2 == github:* ]] && gh_wait
            if ! lpm build "$2" --native -y; then
                # a GitHub source that failed because the allowance ran out mid-build: wait for the reset, then once more
                if [[ $2 == github:* ]] && gh_wait 1 && (( waited )); then lpm build "$2" --native -y || { warn "$1: build failed"; rc=1; return; }
                else warn "$1: build failed"; rc=1; return; fi
            fi
        fi
        [[ -x /usr/local/bin/$1 && ! -e ~/.local/bin/$1 ]] && ln -s /usr/local/bin/"$1" ~/.local/bin/"$1"
        return 0
    }
    # the exact eww the laptop runs (`eww --version`: 0.6.0 48f5aa8b…, July 2026), not the v0.6.0 tag (April 2024,
    # which calls itself 0.5.0): the bar config is tested against this one
    say "eww (the bar, commit 48f5aa8b) — built from source, ~10 min"
    tool eww github:elkowar/eww@48f5aa8b379adf29da0b0bb9ca04164f65d8bdaa
    say "i3lock-color + betterlockscreen (the lock screen)"
    tool i3lock github:Raymo111/i3lock-color
    tool betterlockscreen github:betterlockscreen/betterlockscreen@v4.4.0
    own() {  # name, source (own repos from Forgejo, built with lpm like the rest)
        if [[ ! -d ~/programming/$1 ]]; then
            mkdir -p ~/programming
            git clone "$2" ~/programming/"$1" || { warn "$1: source not reachable ($2; needs the restored SSH key + home/VPN)"; rc=1; return; }
        fi
        tool "$1" ~/programming/"$1"
    }
    say "knobs (settings app) and msgs (SMS + WhatsApp client)"
    own knobs "${KNOBS_SRC:-git@forge:igor/knobs.git}"
    own msgs "${MSGS_SRC:-git@forge:igor/msgs.git}"
    return $rc
}

# ---------------------------------------------------------------- user
step_user() {
    say "user setup (16b) and user services"
    DEUBUNTU_AUTO=1 bash "$REPO/16b-user-setup.sh" < /dev/null || warn "16b had errors (log)"
    systemctl --user daemon-reload
    local u n=0
    for u in ~/.config/systemd/user/*.{service,timer}; do
        [[ -e $u ]] || continue
        grep -q '^\[Install\]' "$u" || continue
        [[ $u == *.service && -e ${u%.service}.timer ]] && continue        # timer-driven: enable the timer
        systemctl --user enable "$(basename "$u")" >/dev/null 2>&1 && n=$((n + 1))
    done
    echo "enabled $n user units (they start at the next login)"
}

for s in "${STEPS[@]}"; do
    want "$s" || continue
    "step_$s"; RESULT[$s]=$?
    (( RESULT[$s] == 0 )) || warn "step $s had problems (see the log)"
done

say "summary"
for k in $(printf '%s\n' "${!RESULT[@]}" | sort); do
    printf '  %-12s %s\n' "$k" "$([[ ${RESULT[$k]} == 0 ]] && echo ok || echo "FAILED (rc ${RESULT[$k]})")"
done
cat <<'EOF'

Still by hand (they need you or the hardware):
  * reboot, pick i3 in the ly login screen
  * bash ~/de-ubuntu/05-fingerprint-keyring.sh   — enroll fingerprints, keyring unlocked through the TPM
  * sudo bash ~/de-ubuntu/17-phone-lock.sh        — once the phone shows as paired in Bluetooth
  * atuin login (username igor, the key from your password manager), then: atuin sync
  * Claude Code: curl -fsSL https://claude.ai/install.sh | bash
EOF
