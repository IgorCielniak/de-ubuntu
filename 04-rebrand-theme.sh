#!/usr/bin/env bash
# Phase 4: the system calls itself "Linux", no Ubuntu logo at boot, Dracula look everywhere.
# Run from your i3 session:  sudo bash ~/de-ubuntu/04-rebrand-theme.sh
#
# Underneath it is still Ubuntu 26.04: ID=ubuntu and the codename stay in os-release, because
# apt tooling, PPAs, do-release-upgrade, Docker's scripts and lpm --native read them.
#
# Undo the branding:
#   sudo rm /etc/os-release /etc/apt/apt.conf.d/99linux-branding /usr/local/sbin/linux-branding
#   sudo dpkg-divert --rename --remove /etc/os-release   (same for /etc/issue, /etc/issue.net,
#   /usr/share/plymouth/themes/spinner/watermark.png after deleting the replacement file)
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
U="${SUDO_USER:?run via sudo from your user}"; H=$(getent passwd "$U" | cut -d: -f6); UID_=$(id -u "$U")
ask() {  # DEUBUNTU_AUTO=1 (rebuild.sh): yes, except prompts matching DEUBUNTU_DECLINE
  if [[ ${DEUBUNTU_AUTO:-} == 1 ]]; then
    if [[ -n ${DEUBUNTU_DECLINE:-} && $1 =~ $DEUBUNTU_DECLINE ]]; then echo "==> $1 [auto: no]"; return 1; fi
    echo "==> $1 [auto: yes]"; return 0
  fi
  read -rp $'\n'"==> $1 [y/N] " a; [[ $a == [yY]* ]]; }
asuser() { sudo -u "$U" HOME="$H" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_/bus" "$@"; }
divert() { [[ -n $(dpkg-divert --list "$1") ]] || dpkg-divert --local --rename --divert "$1.ubuntu" --add "$1"; }
TS=$(date +%F-%H%M%S)-$(basename "$0" .sh)
BK=/root/de-ubuntu-backup-$TS; mkdir -p "$BK"; cp -a /etc "$BK/etc"; echo "System backup: $BK"

if ask "Name the system \"Linux\" (os-release, console login banner), regenerated after every apt run?"; then
  cat > /usr/local/sbin/linux-branding <<'EOF'
#!/bin/sh
# Writes /etc/os-release from the distribution's /usr/lib/os-release with our own name, keeping
# ID, ID_LIKE, VERSION_ID and the codenames that tools depend on. Run by apt after every dpkg run.
src=/usr/lib/os-release dst=/etc/os-release
[ -f "$src" ] || exit 0
[ -L "$dst" ] && exit 0   # not diverted (branding removed): never write through the symlink
tmp=$(mktemp /etc/.os-release.XXXXXX)
{
  echo 'NAME="Linux"'
  echo 'PRETTY_NAME="Linux"'
  . "$src"; echo "VERSION=\"$VERSION_ID\""
  echo 'LOGO=tux'
  grep -E '^(ID|ID_LIKE|VERSION_ID|VERSION_CODENAME|UBUNTU_CODENAME)=' "$src"
} > "$tmp"
chmod 644 "$tmp"
if cmp -s "$tmp" "$dst"; then rm -f "$tmp"; else mv -f "$tmp" "$dst"; fi
EOF
  chmod 755 /usr/local/sbin/linux-branding
  echo 'DPkg::Post-Invoke { "[ -x /usr/local/sbin/linux-branding ] && /usr/local/sbin/linux-branding || true"; };' \
    > /etc/apt/apt.conf.d/99linux-branding
  divert /etc/os-release
  /usr/local/sbin/linux-branding
  divert /etc/issue;     printf 'Linux \\r (\\l)\n\n' > /etc/issue
  divert /etc/issue.net; printf 'Linux\n' > /etc/issue.net
  echo "--- /etc/os-release:"; cat /etc/os-release
fi

if ask "GRUB menu: entries say \"GNU/Linux\" instead of \"Ubuntu\" (EFI boot files stay where they are)?"; then
  # grub-mkconfig (menu titles) sets grub_mkconfig_dir before it reads this file; grub-install does not,
  # and it names the EFI directory after GRUB_DISTRIBUTOR, so it keeps getting "Ubuntu" -> EFI/ubuntu.
  sed -i 's/^GRUB_DISTRIBUTOR=.*/# titles: "GNU\/Linux"; grub-install keeps using EFI\/ubuntu\nif [ -n "${grub_mkconfig_dir:-}" ]; then GRUB_DISTRIBUTOR=""; else GRUB_DISTRIBUTOR=Ubuntu; fi/' /etc/default/grub
  got=$(sh -c '. /etc/default/grub; echo "$GRUB_DISTRIBUTOR"')
  [[ $got == Ubuntu ]] || { echo "unexpected GRUB_DISTRIBUTOR for grub-install: '$got', restoring"; cp "$BK/etc/default/grub" /etc/default/grub; exit 1; }
  update-grub 2>&1 | tail -3
  grep -oE "^menuentry '[^']*'" /boot/grub/grub.cfg | head -2
fi

if ask "Boot splash: remove the Ubuntu logo (Lenovo logo + spinner stay), rebuild initramfs (~1 min)?"; then
  # watermark = "ubuntu" text; bgrt-fallback = Ubuntu logo, shown when the firmware has no
  # boot logo of its own (the X280 has none), so both become transparent: spinner only
  W=/usr/share/plymouth/themes/spinner/watermark.png
  command -v convert >/dev/null || apt-get install -y imagemagick >/dev/null
  divert "$W"; convert -size 1x1 xc:none "png32:$W"
  # the X280 firmware has no boot logo, so the "fallback" is what you see: a "Linux" wordmark
  F=/usr/share/plymouth/themes/spinner/bgrt-fallback.png
  divert "$F"
  apt-get install -y fonts-jetbrains-mono >/dev/null
  convert -background none -fill '#8257d6' -font /usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-ExtraBold.ttf \
    -pointsize 72 label:Linux -trim +repage -bordercolor none -border 8 "png32:$F"
  update-initramfs -u -k all 2>&1 | grep -E "Generating|^E" || true
fi

if ask "Dracula theme: GTK theme + cursors (github dracula/gtk v4.0.0, checksum-pinned), Papirus-Dark icons, for GTK 2/3/4, Firefox and the portal?"; then
  apt-get install -y papirus-icon-theme
  T=$(mktemp -d); chown "$U" "$T"
  asuser mkdir -p "$H/.local/share/themes" "$H/.local/share/icons"
  for f in "Dracula.tar.xz 199bd4051b243fddadc625038686c7e8a91d4e8098868aadb4ca4c0c80911b6f" \
           "Dracula-cursors.tar.xz 81780e218fdda616016aedf42e731c86ed16290b9753a21616642023821b85f5"; do
    set -- $f
    asuser curl -fsSLo "$T/$1" "https://github.com/dracula/gtk/releases/download/v4.0.0/$1"
    echo "$2  $T/$1" | sha256sum -c --quiet
  done
  asuser tar xJf "$T/Dracula.tar.xz" -C "$H/.local/share/themes" Dracula
  asuser tar xJf "$T/Dracula-cursors.tar.xz" -C "$H/.local/share/icons"
  rm -rf "$T"

  FONT="Adwaita Sans 11"
  for v in 3.0 4.0; do
    f="$H/.config/gtk-$v/settings.ini"
    [[ -f $f ]] && asuser cp -a "$f" "$f.pre-dracula-$TS"
    asuser mkdir -p "$(dirname "$f")"
    printf '[Settings]\ngtk-theme-name=Dracula\ngtk-icon-theme-name=Papirus-Dark\ngtk-cursor-theme-name=Dracula-cursors\ngtk-cursor-theme-size=24\ngtk-font-name=%s\ngtk-application-prefer-dark-theme=1\n' "$FONT" \
      | asuser tee "$f" >/dev/null
  done
  # GTK 4 also needs the theme's CSS in ~/.config/gtk-4.0; your own gtk.css (menu colours) is kept
  # and loaded after Dracula's.
  G4="$H/.config/gtk-4.0"
  if [[ -f $G4/gtk.css && ! -f $G4/user.css ]]; then asuser mv "$G4/gtk.css" "$G4/user.css"; fi
  printf '@import url("file://%s/.local/share/themes/Dracula/gtk-4.0/gtk-dark.css");\n@import url("user.css");\n' "$H" | asuser tee "$G4/gtk.css" >/dev/null

  [[ -f $H/.gtkrc-2.0 ]] && asuser cp -a "$H/.gtkrc-2.0" "$H/.gtkrc-2.0.pre-dracula-$TS"
  printf 'gtk-theme-name="Dracula"\ngtk-icon-theme-name="Papirus-Dark"\ngtk-cursor-theme-name="Dracula-cursors"\ngtk-cursor-theme-size=24\ngtk-font-name="%s"\n' "$FONT" \
    | asuser tee "$H/.gtkrc-2.0" >/dev/null
  # X cursor (desktop background, i3 borders) and apps that ask the settings portal
  asuser mkdir -p "$H/.local/share/icons/default"
  printf '[Icon Theme]\nInherits=Dracula-cursors\n' | asuser tee "$H/.local/share/icons/default/index.theme" >/dev/null
  touch "$H/.Xresources"; chown "$U:" "$H/.Xresources"
  grep -q '^Xcursor.theme' "$H/.Xresources" || printf 'Xcursor.theme: Dracula-cursors\nXcursor.size: 24\n' >> "$H/.Xresources"
  asuser gsettings set org.gnome.desktop.interface gtk-theme Dracula
  asuser gsettings set org.gnome.desktop.interface icon-theme Papirus-Dark
  asuser gsettings set org.gnome.desktop.interface cursor-theme Dracula-cursors
  asuser gsettings set org.gnome.desktop.interface color-scheme prefer-dark
  # fastfetch: Tux instead of the Ubuntu logo (it picks the logo from ID, which stays ubuntu)
  FF="$H/.config/fastfetch/config.jsonc"
  if [[ ! -f $FF ]]; then
    asuser mkdir -p "$(dirname "$FF")"
    # a config without "modules" shows only the logo: start from fastfetch's full default
    asuser fastfetch --gen-config "$FF" >/dev/null
    asuser sed -i '0,/"modules": \[/s//"logo": { "source": "linux" },\n  "modules": [/' "$FF"
  fi
  echo "Theme installed. Log out and back in (or restart apps) to see it everywhere."
fi

if ask "ly login screen in Dracula colours (purple border, light text, red errors)?"; then
  C=/etc/ly/config.ini
  sed -i -E 's/^fg = .*/fg = 0x00F8F8F2/; s/^border_fg = .*/border_fg = 0x00BD93F9/; s/^error_fg = .*/error_fg = 0x01FF5555/' "$C"
  if ask "  ...and a slow colour-mix background animation in Dracula purple/cyan (uses a little CPU while ly is shown)?"; then
    sed -i -E 's/^animation = .*/animation = colormix/; s/^colormix_col1 = .*/colormix_col1 = 0x00BD93F9/; s/^colormix_col2 = .*/colormix_col2 = 0x008BE9FD/' "$C"
  fi
  grep -E "^(fg|border_fg|error_fg|animation|colormix_col[12]) " "$C"
  echo "Seen at the next login screen (log out, or reboot)."
fi

echo -e "\nPhase 4 done."
