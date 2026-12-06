#!/usr/bin/env bash
# Phase 5: reliable fingerprint + keyring unlocked at every login (fingerprint or password).
# Run as YOURSELF (not with sudo), from your i3 session:  bash ~/de-ubuntu/05-fingerprint-keyring.sh
# It asks for sudo only for the driver settings.
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "Run as your user, without sudo."; exit 1; }
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }
D=$(cd "$(dirname "$0")" && pwd)

if [[ -f /etc/systemd/system/open-fprintd.service.d/no-debug.conf ]]; then
  echo "Fingerprint driver debug logging: already off."
elif ask "Fingerprint driver: turn off debug logging (it logs every sensor packet; your journal is 1.3 GB) and trim the journal to 300 MB?"; then
  for s in python3-validity open-fprintd; do
    exe=$(systemctl cat "$s" | sed -n 's/^ExecStart=//p' | head -1)
    sudo mkdir -p "/etc/systemd/system/$s.service.d"
    printf '[Service]\nExecStart=\nExecStart=%s\n' "${exe% --debug}" | sudo tee "/etc/systemd/system/$s.service.d/no-debug.conf" >/dev/null
  done
  sudo apt-mark manual python3-gi >/dev/null   # keyring-tpm needs it; keep autoremove away
  sudo systemctl daemon-reload
  sudo systemctl restart python3-validity open-fprintd
  echo -n "Waiting for the sensor"
  for _ in $(seq 20); do fprintd-list "$USER" >/dev/null 2>&1 && break; echo -n .; sleep 1; done; echo
  sudo journalctl --vacuum-size=300M | tail -1
  systemctl show -p ExecStart python3-validity | grep -o 'argv\[\]=[^;]*'
fi

enroll() {  # $1 = slot name
  echo -e "\nEnrolling into slot '$1'. Touch the sensor when asked, ~10 times. Vary it each time:"
  echo "  centre, tip, left edge, right edge, slightly rotated both ways, light and firm pressure."
  echo "  Lift fully between touches."
  fprintd-enroll -f "$1" || echo "Enrollment of $1 did not finish; you can run this script again."
}
listprints() { fprintd-list "$USER" 2>/dev/null | sed -n 's/^ - /   /p' || echo "   (could not list)"; }
echo -e "\nCurrently enrolled:"; listprints
echo "Matching fails mostly because one template covers only part of the finger. Extra templates fix that."
# This driver can only delete ALL prints at once, so starting fresh comes first.
if ask "Start fresh: delete ALL enrolled prints and enroll your right index again, more carefully? (password login keeps working)"; then
  fprintd-delete "$USER" >/dev/null || true
  enroll right-index-finger
fi
if ask "Add a SECOND template of your right index finger (stored in the 'right-middle-finger' slot)?"; then
  enroll right-middle-finger
fi
if ask "Add your left index finger (handy when the right hand is on the mouse)?"; then
  enroll left-index-finger
fi
echo -e "\nNow enrolled:"; listprints
echo "Try it:  fprintd-verify   (Ctrl+C to stop)"

if ask "Keyring: unlock it through the TPM at every login (you type your login password once now)?"; then
  install -Dm755 "$D/keyring-tpm" "$HOME/.local/bin/keyring-tpm"
  st=$("$HOME/.local/bin/keyring-tpm" status)
  if grep -q 'credential: present' <<<"$st"; then
    echo "Already set up."
  else
    "$HOME/.local/bin/keyring-tpm" setup
  fi
  X="$HOME/.xprofile"
  if ! grep -qs 'keyring-tpm' "$X"; then
    printf '\n# unlock the login keyring through the TPM (fingerprint logins pass no password to it)\n[ -x "$HOME/.local/bin/keyring-tpm" ] && timeout 15 "$HOME/.local/bin/keyring-tpm" unlock >/dev/null 2>&1\ntrue\n' >> "$X"
  fi
  "$HOME/.local/bin/keyring-tpm" status
  echo "From the next login on, the keyring is unlocked before i3 starts."
fi
echo -e "\nPhase 5 done."
