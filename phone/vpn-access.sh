#!/bin/sh
# vpn-access.sh — run ONCE on the phone as root:  devel-su sh ~/vpn-access.sh
# Sailfish lets only the "privileged" group (the Settings app) connect or disconnect a VPN
# (/etc/connman/vpn-dbus-access.conf), so vpn-watch, running as defaultuser, gets "Permission denied".
# This adds defaultuser (uid 100000: a user name in the rule silently never matched) for exactly those two calls on VPN connections (nothing else changes), keeps the original as
# vpn-dbus-access.conf.orig and restarts connman-vpn (a running VPN drops for a moment).
# Undo: cp /etc/connman/vpn-dbus-access.conf.orig /etc/connman/vpn-dbus-access.conf; systemctl restart connman-vpn
F=/etc/connman/vpn-dbus-access.conf
[ "$(id -u)" = 0 ] || { echo "run it as root: devel-su sh $0"; exit 1; }
if grep -q "user(100000)" "$F"; then echo "already allowed"; exit 0; fi
[ -e "$F.orig" ] || cp -p "$F" "$F.orig"
awk '{ print }
     /^\[net\.connman\.vpn\.Connection\]/ {
         print "Connect = 1; * = deny; group(privileged) = allow; user(100000) = allow"
         print "Disconnect = 1; * = deny; group(privileged) = allow; user(100000) = allow" }' "$F.orig" > "$F.new" &&
    grep -q "user(100000)" "$F.new" && cat "$F.new" > "$F" && rm -f "$F.new" || { echo "failed, nothing changed"; rm -f "$F.new"; exit 1; }
systemctl restart connman-vpn && echo "done: vpn-watch may now switch the VPN on and off"
