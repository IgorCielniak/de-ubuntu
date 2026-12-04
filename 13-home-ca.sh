#!/usr/bin/env bash
# Phase 13: trust our own certificate authority (only valid for *.home.arpa) in the system and Firefox.
# Run:  sudo bash ~/de-ubuntu/13-home-ca.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
D=$(cd "$(dirname "$0")" && pwd); C="$D/server/home-ca.crt"
fp=$(openssl x509 -in "$C" -noout -fingerprint -sha256 | cut -d= -f2)
[[ $fp == 89:D0:E3:F6:62:E6:DE:A8:7A:85:1E:E9:AE:7B:09:3B:40:77:A4:9A:3D:68:A1:FA:10:C4:8E:E0:D7:FE:84:D5 ]] || { echo "unexpected CA fingerprint $fp"; exit 1; }
grep "DNS:home.arpa" <<<"$(openssl x509 -in "$C" -noout -text)" >/dev/null || { echo "CA has no home.arpa name constraint"; exit 1; }
install -m644 "$C" /usr/local/share/ca-certificates/home-ca.crt
update-ca-certificates 2>&1 | tail -1
# Firefox keeps its own certificate store: install the CA through a system policy (all profiles)
install -d /etc/firefox/policies
if [[ -f /etc/firefox/policies/policies.json ]] && ! grep -q home-ca /etc/firefox/policies/policies.json; then
  echo "!! /etc/firefox/policies/policies.json exists already, add the CA by hand"; else
  printf '{\n  "policies": {\n    "Certificates": { "Install": ["/usr/local/share/ca-certificates/home-ca.crt"] }\n  }\n}\n' > /etc/firefox/policies/policies.json
fi
echo "Phase 13 done. Restart Firefox; https://*.home.arpa is trusted (only those names)."
