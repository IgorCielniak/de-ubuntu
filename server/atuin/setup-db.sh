#!/bin/bash
# CT 108: PostgreSQL database for the atuin server (the password never leaves this container)
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
dpkg -s postgresql >/dev/null 2>&1 || apt-get -qq -y install postgresql >/dev/null
P=$(head -c 48 /dev/urandom | base64 | tr -dc A-Za-z0-9 | head -c 32)
psqlq() { su postgres -c "psql -qtA" <<<"$1"; }
if [ -z "$(psqlq "SELECT 1 FROM pg_roles WHERE rolname='atuin'")" ]; then psqlq "CREATE ROLE atuin LOGIN PASSWORD '$P'"; else psqlq "ALTER ROLE atuin PASSWORD '$P'"; fi
[ -n "$(psqlq "SELECT 1 FROM pg_database WHERE datname='atuin'")" ] || su postgres -c "createdb -O atuin atuin"
python3 - "$P" <<'PY'
import re, sys
p = "/etc/atuin/server.toml"; s = open(p).read()
s = re.sub(r'^db_uri = .*$', f'db_uri = "postgres://atuin:{sys.argv[1]}@127.0.0.1/atuin"', s, flags=re.M)
open(p, "w").write(s)
PY
unset P
systemctl restart atuin-server; sleep 4
echo "atuin-server: $(systemctl is-active atuin-server)"
curl -s -m 5 http://127.0.0.1:8888/ | head -c 200; echo
