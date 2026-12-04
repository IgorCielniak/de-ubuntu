#!/bin/bash
# home-ca.sh — private certificate authority for *.home.arpa (on server0, /root/home-ca)
#   home-ca.sh init      create the CA (once): EC P-256, 10 years, name-constrained to home.arpa
#   home-ca.sh issue     (re)issue the wildcard certificate *.home.arpa (397 days) and install it on the proxy
#   home-ca.sh renew     issue only if the certificate expires within 30 days (monthly timer)
set -euo pipefail
D=/root/home-ca; PROXY=106
umask 077; mkdir -p $D; cd $D
case ${1:-} in
init)
    [ -e ca.key ] && { echo "CA exists"; exit 0; }
    openssl ecparam -name prime256v1 -genkey -noout -out ca.key
    openssl req -x509 -new -key ca.key -sha256 -days 3650 -out ca.crt -subj "/CN=Igor home CA (home.arpa only)" \
      -addext "basicConstraints=critical,CA:TRUE,pathlen:0" -addext "keyUsage=critical,keyCertSign,cRLSign" \
      -addext "nameConstraints=critical,permitted;DNS:home.arpa,permitted;DNS:.home.arpa" \
      -addext "subjectKeyIdentifier=hash"
    chmod 644 ca.crt; echo "CA created: $(openssl x509 -in ca.crt -noout -fingerprint -sha256)" ;;
issue)
    openssl ecparam -name prime256v1 -genkey -noout -out home.key
    openssl req -new -key home.key -subj "/CN=*.home.arpa" -out home.csr
    printf "basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:*.home.arpa,DNS:home.arpa\nauthorityKeyIdentifier=keyid\nsubjectKeyIdentifier=hash\n" > home.ext
    openssl x509 -req -in home.csr -CA ca.crt -CAkey ca.key -CAcreateserial -sha256 -days 397 -extfile home.ext -out home.crt 2>/dev/null
    cat home.crt ca.crt > fullchain.crt
    pct push $PROXY fullchain.crt /etc/caddy/certs/home.crt --perms 644
    pct push $PROXY home.key /etc/caddy/certs/home.key --perms 640 --group caddy 2>/dev/null || pct push $PROXY home.key /etc/caddy/certs/home.key --perms 640
    pct exec $PROXY -- sh -c "chgrp caddy /etc/caddy/certs/home.key; cp /etc/caddy/certs/../ca.crt /dev/null 2>&1; systemctl reload caddy"
    echo "issued: $(openssl x509 -in home.crt -noout -enddate)" ;;
renew)
    openssl x509 -in home.crt -noout -checkend $((30*86400)) >/dev/null && { echo "still valid > 30 days"; exit 0; }
    exec "$0" issue ;;
*) sed -n '2,5p' "$0"; exit 2 ;;
esac
