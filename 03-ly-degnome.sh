#!/usr/bin/env bash
# Phase 3: ly login + GNOME removal. Run with:  sudo bash ~/de-ubuntu/03-ly-degnome.sh
# Stage A (first run):  replacement apps, polkit agent, brightness keys, switch GDM -> ly. Reboot.
# Stage B (run again after you logged in through ly):  purge GNOME, keeping everything your i3 setup needs.
# Prerequisite: ly installed natively with lpm:  lpm build codeberg:fairyglade/ly --native
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"; H=$(getent passwd "$U" | cut -d: -f6)
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }
asuser() { sudo -u "$U" "$@"; }
installed() { [[ $(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null) == "ii " ]]; }
TS=$(date +%F-%H%M%S)-$(basename "$0" .sh)

installed ly || { echo "ly is not installed. First run (as yourself):  lpm build codeberg:fairyglade/ly --native"; exit 1; }

BK=/root/de-ubuntu-backup-$TS
mkdir -p "$BK"; cp -a /etc "$BK/etc"
dpkg --get-selections > "$BK/dpkg-selections.txt"; apt-mark showmanual > "$BK/apt-manual.txt"
echo "System backup: $BK"

on_ly=false
[[ $(systemctl is-active ly@tty2.service 2>/dev/null) == active ]] && [[ $(systemctl is-active gdm.service 2>/dev/null) != active ]] && on_ly=true

if ! $on_ly; then
  echo -e "\n--- Stage A: you are not logged in through ly yet ---"

  if ask "Install replacements: Thunar (+volman, archive plugin, thumbnails), Ristretto, Zathura, Mousepad, Qalculate, xarchiver, lxpolkit, brightnessctl?"; then
    apt-get install -y thunar thunar-volman thunar-archive-plugin tumbler gvfs-backends xarchiver \
      ristretto zathura zathura-pdf-poppler mousepad qalculate-gtk lxpolkit brightnessctl
    # default apps (per user)
    asuser xdg-mime default thunar.desktop inode/directory
    asuser xdg-mime default org.pwmt.zathura.desktop application/pdf
    for m in image/png image/jpeg image/gif image/webp image/bmp image/svg+xml; do
      asuser xdg-mime default org.xfce.ristretto.desktop "$m"
    done
    asuser xdg-mime default org.xfce.mousepad.desktop text/plain
  fi

  if ask "i3: autostart lxpolkit (admin password prompts) and bind brightness keys to brightnessctl?"; then
    C="$H/.config/i3/config"
    asuser cp -a "$C" "$C.pre-degnome-$TS"
    grep -q 'lxpolkit' "$C" || printf '\n# polkit agent: password prompts for GUI admin actions\nexec --no-startup-id lxpolkit\n' | asuser tee -a "$C" >/dev/null
    grep -q 'XF86MonBrightnessUp' "$C" || printf '\n# brightness keys\nbindsym XF86MonBrightnessUp exec --no-startup-id brightnessctl set +5%%\nbindsym XF86MonBrightnessDown exec --no-startup-id brightnessctl set 5%%-\n' | asuser tee -a "$C" >/dev/null
    asuser i3-msg -q reload 2>/dev/null || true
    echo "i3 config updated (backup: $C.pre-degnome-$TS)"
  fi

  if ask "Switch login manager: disable GDM, run ly on tty2 (tty1 and tty3-6 keep a plain text login as fallback)?"; then
    systemctl disable gdm3.service gdm.service 2>/dev/null || true
    systemctl disable getty@tty2.service 2>/dev/null || true
    systemctl enable ly@tty2.service
    # ly's unit has Alias=autovt@.service: that would put ly on every VT you switch to.
    # Keep plain gettys there so a text login always works if ly breaks.
    if [[ -L /etc/systemd/system/autovt@.service ]] && [[ $(readlink -f /etc/systemd/system/autovt@.service) == *ly@.service ]]; then
      rm /etc/systemd/system/autovt@.service
    fi
    systemctl daemon-reload
    echo -e "\nReboot now. ly appears on tty2: pick i3, type your password (or press Enter on an empty"
    echo "password and touch the fingerprint reader). If anything goes wrong: Ctrl+Alt+F3, log in,"
    echo "and undo with:  sudo systemctl disable ly@tty2 && sudo systemctl enable gdm3 getty@tty2 && sudo reboot"
    echo "Once you're in i3 through ly, run this script again for stage B (GNOME removal)."
  fi
  exit 0
fi

echo -e "\n--- Stage B: logged in through ly, GDM inactive: removing GNOME ---"

# Everything the i3 setup needs, marked manual so autoremove cannot take it with GNOME.
KEEP="i3-wm xinit xserver-xorg network-manager network-manager-applet dunst alacritty flameshot variety dex
xss-lock xdotool suckless-tools pulseaudio-utils pipewire pipewire-pulse pipewire-audio pipewire-alsa wireplumber
alsa-utils alsa-base linux-sound-base bluez bluez-obexd blueman cups hplip printer-driver-hpcups
fwupd unattended-upgrades systemd-oomd software-properties-common policykit-desktop-privileges
libnotify-bin gvfs gvfs-backends gvfs-fuse udisks2 upower xdg-desktop-portal xdg-desktop-portal-gtk
xdg-user-dirs xdg-utils gnome-keyring libpam-gnome-keyring fonts-noto-color-emoji fonts-noto-cjk
dmz-cursor-theme xcursor-themes jq gdisk memtest86+ bolt tlp thermald brightnessctl lxpolkit ly
thunar thunar-volman thunar-archive-plugin tumbler xarchiver ristretto zathura zathura-pdf-poppler
mousepad qalculate-gtk firefox discord open-fprintd python3-validity fprintd libpam-fprintd
system-config-printer system-config-printer-udev cups-pk-helper"
# GNOME Settings goes away: printers (system-config-printer), displays (arandr), GTK theme/icons/fonts (lxappearance);
# network = nm-applet, bluetooth = blueman, sound = pavucontrol are already installed
apt-get install -y system-config-printer arandr lxappearance
keep=(); for p in $KEEP; do installed "$p" && keep+=("$p"); done
apt-mark manual "${keep[@]}" >/dev/null
echo "Protected ${#keep[@]} packages from autoremove."

GNOME="gdm3 gnome-shell gnome-shell-common gnome-shell-ubuntu-extensions mutter-common mutter-common-bin
gnome-session-bin gnome-session-common gnome-session-canberra ubuntu-session gnome-settings-daemon
gnome-settings-daemon-common gnome-control-center gnome-control-center-data gnome-control-center-faces
gnome-initial-setup gnome-online-accounts gnome-remote-desktop
gnome-terminal gnome-terminal-data ptyxis gnome-text-editor gnome-calculator gnome-characters gnome-clocks
gnome-logs gnome-font-viewer gnome-disk-utility baobab loupe papers nautilus nautilus-data nautilus-sendto
seahorse yelp orca gnome-user-docs gnome-menus xdg-desktop-portal-gnome gnome-bluetooth-sendto
ubuntu-desktop-minimal ubuntu-desktop yaru-theme-gnome-shell"
purge=(); for p in $GNOME; do installed "$p" && purge+=("$p"); done
# plus any other gnome-* / shell extension (Phase 2 may have marked them manual), except the keyring and themes
while read -r p; do
  case $p in gnome-keyring*|gnome-themes-extra*|gnome-icon-theme|gnome-accessibility-themes) continue ;; esac
  [[ " ${purge[*]} " == *" $p "* ]] || purge+=("$p")
done < <(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'gnome-*' 2>/dev/null | awk '$1=="ii"{print $2}')

if ask "Purge ${#purge[@]} GNOME packages, then autoremove what only they needed (apt shows the full list and asks)?"; then
  apt-get purge "${purge[@]}"
  echo -e "\nNow the leftovers. Check apt's list: none of i3, xserver-xorg, network-manager, pipewire,"
  echo "bluez, cups, ly, firefox should be in it. Answer n if they are."
  apt-get autoremove --purge
  rm -rf /var/lib/gdm3 /etc/gdm3
  echo -e "\nGNOME removed. Reboot once more to make sure everything comes up through ly."
fi
