#!/usr/bin/env bash
# Phase 8: five power modes (eco, saving, balanced, performance, turbo), modem kept awake,
# bar switch to charge to 100 % while plugged in. Safe to run again.
# Run:  sudo bash ~/de-ubuntu/08-powermodes.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"
D=$(cd "$(dirname "$0")" && pwd)

# leave turbo/eco first (old version) so the new one snapshots the normal burst limit
/usr/local/bin/powermode balanced >/dev/null 2>&1 || true
[[ -e /usr/local/bin/powermode.3modes.bak ]] || cp -a /usr/local/bin/powermode /usr/local/bin/powermode.3modes.bak
install -m755 -o root -g root "$D/powermode" /usr/local/bin/powermode
echo "powermode installed (old one: /usr/local/bin/powermode.3modes.bak)"

# turbo sets the fan to full speed; thinkpad_acpi only allows that with fan_control=1 (active after reboot)
# the module is loaded from the initramfs, so the option has to go in there too
if ! lsinitramfs "/boot/initrd.img-$(uname -r)" | grep -q 'etc/modprobe.d/thinkpad-fan.conf'; then
  echo 'options thinkpad_acpi fan_control=1' > /etc/modprobe.d/thinkpad-fan.conf
  update-initramfs -u -k all 2>&1 | grep -E "Generating|^E" || true
fi

# TLP: don't let the LTE modem USB-autosuspend (stalls / slow reconnects)
[[ -f /etc/tlp.conf ]] && sed -i -E 's/^#?USB_EXCLUDE_WWAN=.*/USB_EXCLUDE_WWAN=1/' /etc/tlp.conf

# charge to 100 % on demand (bar button while plugged in), back to 75/80 % when unplugged
install -m755 -o root -g root "$D/charge-limit" /usr/local/bin/charge-limit
echo "$U ALL=(root) NOPASSWD: /usr/local/bin/charge-limit" > /etc/sudoers.d/charge-limit.new
chmod 440 /etc/sudoers.d/charge-limit.new
visudo -cqf /etc/sudoers.d/charge-limit.new && mv /etc/sudoers.d/charge-limit.new /etc/sudoers.d/charge-limit
cat > /etc/udev/rules.d/99-charge-limit.rules <<'R'
# charger unplugged: a "charge to 100 %" from the bar ends, back to the tlp.conf thresholds
SUBSYSTEM=="power_supply", KERNEL=="AC", ATTR{online}=="0", RUN+="/usr/bin/systemd-run --no-block --quiet /usr/local/bin/charge-limit normal"
R
udevadm control --reload

tlp start >/dev/null 2>&1 || true
echo "modem USB power: $(cat /sys/bus/usb/devices/1-6/power/control 2>/dev/null || echo '?')  (want: on)"
echo "charge limit: $(/usr/local/bin/charge-limit get)  fan control: $(cat /sys/module/thinkpad_acpi/parameters/fan_control 2>/dev/null || echo n/a) (Y after reboot)"
/usr/local/bin/powermode balanced >/dev/null || echo "!! could not set balanced (no CPU power controls here?)"
/usr/local/bin/powermode status | head -1
echo -e "\nPhase 8 done."
