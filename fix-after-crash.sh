#!/usr/bin/env bash
# Repairs what the kernel crash of 2026-12-04 15:20 left behind: files that were being written came out
# empty or zero-filled. Safe to run again.
# Run:  sudo bash ~/de-ubuntu/fix-after-crash.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }

echo "== dpkg: finish anything interrupted"
dpkg --configure -a
[[ -f /var/lib/dpkg/updates/tmp.i && ! -s /var/lib/dpkg/updates/tmp.i ]] && rm -f /var/lib/dpkg/updates/tmp.i
dpkg --audit && echo "dpkg: consistent"

echo "== Google Chrome signing key (was empty)"
GFP=EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
curl -fsSL -o "$T/key.pub" https://dl.google.com/linux/linux_signing_key.pub
mkdir -m700 "$T/gnupg"
prim=$(GNUPGHOME="$T/gnupg" gpg --batch --show-keys --with-colons "$T/key.pub" | awk -F: '$1=="pub"{p=1;next} p&&$1=="fpr"{print $10;p=0}')
[[ $prim == "$GFP" ]] || { echo "!! unexpected key(s) in Google's key file: ${prim:-none}"; exit 1; }
GNUPGHOME="$T/gnupg" gpg --batch --yes --dearmor -o "$T/google-chrome.gpg" "$T/key.pub"
install -m644 "$T/google-chrome.gpg" /etc/apt/keyrings/google-chrome.gpg
echo "key restored ($(stat -c %s /etc/apt/keyrings/google-chrome.gpg) bytes)"
# Chrome's own repository entry (google-chrome.sources, written by the package) uses this copy:
install -m644 /etc/apt/keyrings/google-chrome.gpg /usr/share/keyrings/google-chrome.gpg
echo "Chrome repo key: $(stat -c %s /usr/share/keyrings/google-chrome.gpg) bytes"

echo "== apt package lists: remove the empty ones, download again"
find /var/lib/apt/lists -maxdepth 1 -type f -size 0 ! -name lock -print -delete
apt-get update || echo "!! apt update reported errors (see above), continuing with the checks"
echo "updates available: $(apt list --upgradable 2>/dev/null | tail -n +2 | wc -l)"

echo "== Chrome: reinstall to regenerate its menu icons (they came out empty)"
if [[ ! -s /usr/share/icons/hicolor/48x48/apps/google-chrome.png ]]; then
  apt-get install -y --reinstall google-chrome-stable
fi
echo "icon: $(stat -c %s /usr/share/icons/hicolor/48x48/apps/google-chrome.png 2>/dev/null || echo missing) bytes"

echo "== network config (netplan): every file must parse"
for f in /etc/netplan/*.yaml; do
  if [[ ! -s $f ]] || [[ -z $(tr -d '\0' < "$f" | head -c1) ]]; then echo "!! broken: $f"; fi
done
netplan get >/dev/null && echo "netplan: all files valid"

echo "== journal and random seed"
echo "journal files failing verification: $(journalctl --verify -q 2>&1 | grep -c FAIL || true)"
systemctl restart systemd-random-seed 2>/dev/null || true

echo -e "\nDone. Then: sudo bash ~/de-ubuntu/13-home-ca.sh  (trust the home.arpa CA)"
