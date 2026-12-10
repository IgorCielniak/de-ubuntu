#!/usr/bin/env bash
# Phase 22: security fixes from docs/security-review.md
#   1. firewall: the phone link (KDE Connect + phone-ring-listener, ports 1714-1764) only from home (192.168.1.0/24),
#      the home VPN (10.8.0.0/24) and the phone's hotspot (172.28.172.0/24) — no longer from every private network
#      (school / café Wi-Fi are private networks too)
#   2. GRUB password (asked here, typed twice): normal boot needs none; editing an entry (e), the GRUB command line,
#      "Advanced options" (other kernels) and the UEFI-settings entry need it; recovery entries are removed
#      (they boot a root shell). Skipped when run unattended (rebuild.sh) — run this script again by hand for it.
# Run:   sudo bash ~/de-ubuntu/22-security.sh
# Undo the GRUB part:  sudo bash ~/de-ubuntu/22-security.sh --undo-grub
# Only the knobs helpers (3.):  sudo bash ~/de-ubuntu/22-security.sh --knobs-helpers   (--fw-helper: the same)
#   3. knobs helpers, both read-only with passwordless sudo rules:
#      fw-status: the firewall rules (ufw keeps them root-only); no arguments ("" in the rule).
#      knobs-read VERB: AppArmor profiles, disk health (SMART), boot menu entries, TLP status; checks its arguments.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }

install_fw_helper() {
    printf '%s\n' '#!/bin/sh' \
        '# fw-status: print the firewall rules for knobs (de-ubuntu phase 22). Takes no arguments, changes nothing.' \
        'exec /usr/sbin/ufw status numbered' > /usr/local/sbin/fw-status
    chmod 755 /usr/local/sbin/fw-status
    local u=${SUDO_USER:-$(logname 2>/dev/null || true)}
    if [[ -n $u && $u != root ]]; then
        printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/fw-status ""\n' "$u" > /etc/sudoers.d/fw-status.new
        chmod 440 /etc/sudoers.d/fw-status.new
        if visudo -cqf /etc/sudoers.d/fw-status.new; then
            mv /etc/sudoers.d/fw-status.new /etc/sudoers.d/fw-status
        else
            rm -f /etc/sudoers.d/fw-status.new; echo "   !! sudo rule for fw-status rejected by visudo"; return 1
        fi
    fi
    echo "   fw-status installed (knobs → Firewall lists the rules)"
    # knobs-read: the other root-only reads (AppArmor, disk health, boot menu, TLP). Read-only by construction,
    # checks its own arguments, so the rule allows any arguments.
    install -m755 -o root -g root "$(dirname "$(readlink -f "$0")")/knobs-read" /usr/local/sbin/knobs-read
    if [[ -n $u && $u != root ]]; then
        printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/knobs-read\n' "$u" > /etc/sudoers.d/knobs-read.new
        chmod 440 /etc/sudoers.d/knobs-read.new
        if visudo -cqf /etc/sudoers.d/knobs-read.new; then
            mv /etc/sudoers.d/knobs-read.new /etc/sudoers.d/knobs-read
        else
            rm -f /etc/sudoers.d/knobs-read.new; echo "   !! sudo rule for knobs-read rejected by visudo"; return 1
        fi
    fi
    echo "   knobs-read installed ($(/usr/local/sbin/knobs-read verbs))"
}
if [[ ${1:-} == --fw-helper || ${1:-} == --knobs-helpers ]]; then
    install_fw_helper
    exit 0
fi

PWFILE=/etc/grub.d/01_password
DEFAULTS=/etc/default/grub.d/90-security.cfg
CLASS_OLD='CLASS="--class gnu-linux --class gnu --class os"'
CLASS_NEW='CLASS="--class gnu-linux --class gnu --class os --unrestricted"'

if [[ ${1:-} == --undo-grub ]]; then
    rm -f "$PWFILE" "$DEFAULTS"
    sed -i "s/^$CLASS_NEW\$/$CLASS_OLD/" /etc/grub.d/10_linux
    update-grub 2>&1 | tail -1
    echo "GRUB password removed, recovery entries back."
    exit 0
fi

echo "== 1. firewall: phone link only from home, VPN and the phone's hotspot"
NETS="192.168.1.0/24 10.8.0.0/24 172.28.172.0/24"
for net in 192.168.0.0/16 172.16.0.0/12 10.0.0.0/8; do
    for proto in tcp udp; do ufw delete allow from $net to any port 1714:1764 proto $proto >/dev/null 2>&1 || true; done
done
for net in $NETS; do
    for proto in tcp udp; do ufw allow from $net to any port 1714:1764 proto $proto comment "KDE Connect" >/dev/null; done
done
ufw status | grep "KDE Connect" | awk '{print "   " $0}'
install_fw_helper

echo "== 2. GRUB password"
if [[ -n ${DEUBUNTU_AUTO:-} || ! -t 0 ]]; then
    echo "   skipped (not run by hand): sudo bash $0"
    exit 0
fi
if [[ -e $PWFILE ]]; then
    read -rp "   A GRUB password is set already. Replace it? [y/N] " a; [[ $a == [yY]* ]] || { echo "   kept"; exit 0; }
fi
echo "   You need this password only to change boot options or boot another kernel — keep it somewhere safe"
echo "   (Vaultwarden). Normal boot asks for nothing."
while :; do
    read -rsp "   GRUB password: " p1; echo
    read -rsp "   again: " p2; echo
    [[ -n $p1 && $p1 == "$p2" ]] && break
    echo "   empty or not the same, again"
done
hash=$(printf '%s\n%s\n' "$p1" "$p2" | grub-mkpasswd-pbkdf2 --iteration-count=100000 | awk '/PBKDF2 hash/ {print $NF}')
unset p1 p2
[[ $hash == grub.pbkdf2.sha512.* ]] || { echo "   could not make the password hash — nothing changed"; exit 1; }

cat > "$PWFILE" <<EOF
#!/bin/sh
# GRUB superuser (de-ubuntu phase 22): needed to edit entries, use the command line, or boot restricted entries
cat <<'GRUB'
set superusers="admin"
password_pbkdf2 admin $hash
GRUB
EOF
chmod 700 "$PWFILE"
# the normal Ubuntu entries boot without a password (still not editable without it)
grep -qxF "$CLASS_OLD" /etc/grub.d/10_linux && sed -i "s/^$CLASS_OLD\$/$CLASS_NEW/" /etc/grub.d/10_linux
grep -qxF "$CLASS_NEW" /etc/grub.d/10_linux || { echo "   10_linux has no CLASS line to mark --unrestricted: undoing"; rm -f "$PWFILE"; exit 1; }
mkdir -p /etc/default/grub.d
echo 'GRUB_DISABLE_RECOVERY="true"   # de-ubuntu phase 22: recovery entries boot a root shell' > "$DEFAULTS"

update-grub 2>&1 | tail -1
CFG=/boot/grub/grub.cfg
grub-script-check "$CFG" || { echo "   !! grub.cfg has a syntax error: undoing"; exec bash "$0" --undo-grub; }
first=$(grep -m1 -E '^menuentry ' "$CFG")
if [[ $first != *--unrestricted* ]] || ! grep -q '^set superusers="admin"' "$CFG"; then
    echo "   !! the default entry would need the password: undoing"; exec bash "$0" --undo-grub
fi
echo "   default entry boots freely: $(sed -E "s/^menuentry '([^']*)'.*/\1/" <<<"$first")"
echo "   recovery entries: $(grep -c 'recovery mode' "$CFG")"
echo "Phase 22 done. Test at the next boot: Esc for the menu, then e on an entry should ask for user + password (user: admin)."
