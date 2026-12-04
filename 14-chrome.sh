#!/usr/bin/env bash
# Phase 14: Google Chrome from Google's signed APT repo (for the Claude in Chrome extension),
# trusting our home.arpa CA. Firefox stays the default browser.
# Run:  sudo bash ~/de-ubuntu/14-chrome.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U=${SUDO_USER:-}; [[ -n $U && $U != root ]] || { echo "Run with sudo from your user account."; exit 1; }
UH=$(getent passwd "$U" | cut -d: -f6)
D=$(cd "$(dirname "$0")" && pwd); C="$D/server/home-ca.crt"
GFP=EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796   # Google Inc. (Linux Packages Signing Authority)
SRC=/etc/apt/sources.list.d
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# check the CA before changing anything
fp=$(openssl x509 -in "$C" -noout -fingerprint -sha256 | cut -d= -f2)
[[ $fp == 89:D0:E3:F6:62:E6:DE:A8:7A:85:1E:E9:AE:7B:09:3B:40:77:A4:9A:3D:68:A1:FA:10:C4:8E:E0:D7:FE:84:D5 ]] || { echo "unexpected CA fingerprint $fp"; exit 1; }
grep "DNS:home.arpa" <<<"$(openssl x509 -in "$C" -noout -text)" >/dev/null || { echo "CA has no home.arpa name constraint"; exit 1; }

# Google's signing key: the file must hold exactly one primary key, Google's
curl -fsSL -o "$T/key.pub" https://dl.google.com/linux/linux_signing_key.pub
install -d -m700 "$T/gnupg"
prim=$(GNUPGHOME="$T/gnupg" gpg --batch --show-keys --with-colons "$T/key.pub" | awk -F: '$1=="pub"{p=1;next} p&&$1=="fpr"{print $10;p=0}')
[[ $prim == "$GFP" ]] || { echo "unexpected key(s) in Google's key file: ${prim:-none}"; exit 1; }
install -d -m755 /etc/apt/keyrings
GNUPGHOME="$T/gnupg" gpg --batch --yes --dearmor -o "$T/google-chrome.gpg" "$T/key.pub"
install -m644 "$T/google-chrome.gpg" /etc/apt/keyrings/google-chrome.gpg
echo "Google key OK: $GFP"

# Bootstrap source. Chrome's postinst (and its daily cron job) rewrites this same file with its
# own deb822 entry and its own copy of this key (/usr/share/keyrings/google-chrome.gpg, refreshed on
# every upgrade, so new Google subkeys keep working). Same file name = never a duplicate source.
# Recent packages no longer write google-chrome.list; drop one if an old install left it behind.
rm -f "$SRC/google-chrome.list"
cat > "$SRC/google-chrome.sources" <<EOF
Types: deb
URIs: https://dl.google.com/linux/chrome/deb/
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/google-chrome.gpg
EOF
chmod 644 "$SRC/google-chrome.sources"

# other sources (PPAs) may fail, Google's must work
apt-get update || echo "!! some sources failed to update, continuing if Google's worked"
# (no "grep -q" in pipes here: it stops reading early, and with pipefail that counts as failure)
pol=$(apt-cache policy google-chrome-stable)
grep 'Candidate: [0-9]' <<<"$pol" >/dev/null || { echo "google-chrome-stable not found, Google repo failed"; exit 1; }
apt-get install -y google-chrome-stable libnss3-tools

# Chrome registers itself as x-www-browser with priority 200: keep Firefox
for a in x-www-browser gnome-www-browser; do
  alts=$(update-alternatives --list "$a" 2>/dev/null || true)
  grep -x /usr/bin/firefox <<<"$alts" >/dev/null && update-alternatives --set "$a" /usr/bin/firefox
done

# check what the package left: Google's key in its keyring, exactly one Google source
pk=/usr/share/keyrings/google-chrome.gpg
if [[ -f $pk ]]; then
  keys=$(GNUPGHOME="$T/gnupg" gpg --batch --show-keys --with-colons "$pk")
  grep "^fpr:::::::::$GFP:" <<<"$keys" >/dev/null || echo "!! $pk does not hold Google's key, check it"
fi
rm -f "$SRC/google-chrome.list"
mapfile -t g < <(grep -rlsE 'dl\.google\.com/linux/chrome' /etc/apt/sources.list "$SRC" || true)
[[ ${#g[@]} -le 1 ]] || echo "!! more than one Google Chrome source: ${g[*]}"
apt-get update || echo "!! some sources failed to update"

# Chrome reads user-trusted roots from ~/.pki/nssdb ("C,," = TLS servers only)
as_user() { runuser -u "$U" -- "$@"; }
DB="$UH/.pki/nssdb"
as_user mkdir -p "$UH/.pki"; as_user mkdir -p -m700 "$DB"
[[ -f $DB/cert9.db ]] || as_user certutil -N --empty-password -d "sql:$DB"
if as_user certutil -L -d "sql:$DB" -n "Igor home CA" >/dev/null 2>&1; then
  echo "home CA already in $DB"
else
  as_user certutil -A -n "Igor home CA" -t "C,," -i "$C" -d "sql:$DB"
  echo "home CA added to $DB"
fi

echo "Installed: google-chrome-stable $(dpkg-query -W -f='${Version}' google-chrome-stable)"
echo -e "\nPhase 14 done. Start Chrome with: google-chrome   then install the extension from the Chrome Web Store (search \"Claude\")."
