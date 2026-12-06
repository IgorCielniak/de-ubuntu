#!/usr/bin/env bash
# Phase 2: fix powermode boot, move apps off snap, remove snapd + Ubuntu telemetry/Pro/livepatch/kdump.
# Run with:  sudo bash ~/de-ubuntu/02-desnap-deubuntu.sh      (close Firefox, Discord, VS Code first)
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
TS=$(date +%F-%H%M%S)-$(basename "$0" .sh)

BK=/root/de-ubuntu-backup-$TS
mkdir -p "$BK"; cp -a /etc "$BK/etc"
dpkg --get-selections > "$BK/dpkg-selections.txt"; apt-mark showmanual > "$BK/apt-manual.txt"
snap list > "$BK/snaps.txt" 2>/dev/null || true
echo "System backup: $BK"

# Keep everything Ubuntu metapackages pulled in, so removing a metapackage doesn't orphan the system.
for m in ubuntu-minimal ubuntu-standard ubuntu-desktop-minimal; do
  deps=$(apt-cache depends --installed --no-recommends --no-suggests "$m" 2>/dev/null | awk '/Depends:/{print $2}' | grep -v '<' || true)
  rec=$(apt-cache depends --installed "$m" 2>/dev/null | awk '/Recommends:/{print $2}' | grep -v '<' || true)
  [[ -n "$deps$rec" ]] && apt-mark manual $deps $rec >/dev/null 2>&1 || true
done

# 0. Fix: powermode.service formed an ordering cycle with tlp.service (tlp runs After=multi-user.target),
#    so systemd dropped it at boot. Hook it to tlp.service instead.
if ask "Fix powermode boot service (ordering cycle)?"; then
  systemctl disable powermode.service
  sed -i 's/^WantedBy=.*/WantedBy=tlp.service/' /etc/systemd/system/powermode.service
  systemctl daemon-reload && systemctl enable powermode.service
fi

for p in firefox Discord dbeaver; do
  if pgrep -u "$U" -x "$p" >/dev/null; then echo "!! Close $p first, then rerun."; exit 1; fi
done

# 1. Back up snap user data you keep (minus caches), copy Firefox + Discord data to normal locations.
#    Copilot / Gemini / Antigravity / VS Code are dropped: their data is not backed up and is deleted.
if [[ -d $H/snap ]] && ask "Back up ~/snap (Firefox, Discord, DBeaver) to ~/snap-backup-$TS and migrate Firefox + Discord data?"; then
  asuser rsync -a --exclude='.cache/' --exclude='.npm/' \
    --exclude='/copilot-cli/' --exclude='/gemini-cli/' --exclude='/antigravity-cli/' --exclude='/code/' \
    "$H/snap/" "$H/snap-backup-$TS/"
  S="$H/snap"
  [[ -e $H/.mozilla ]] && asuser mv "$H/.mozilla" "$H/.mozilla.pre-desnap-$TS"
  asuser cp -a "$S/firefox/common/.mozilla" "$H/.mozilla"
  asuser mkdir -p "$H/.config"
  [[ -e $H/.config/discord ]] || asuser cp -a "$S/discord/current/.config/discord" "$H/.config/discord"
  echo "Data migrated. Backup: $H/snap-backup-$TS"
fi

# 1b. Delete VS Code and AI CLI data (you chose to drop these).
if ask "Delete VS Code data (~/.config/Code, ~/.vscode, 3.6 GB) and Copilot data (~/.copilot)?"; then
  rm -rf "$H/.config/Code" "$H/.vscode" "$H/.copilot"
fi

# 2. Native replacements: Firefox (Mozilla APT), Discord (.deb). DBeaver comes back later via lpm.
if ask "Install Firefox (Mozilla APT) and Discord (official .deb)?"; then
  install -d -m 755 /etc/apt/keyrings
  curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg -o /etc/apt/keyrings/packages.mozilla.org.asc
  echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
    > /etc/apt/sources.list.d/mozilla.list
  # Priority 1000 so Mozilla's firefox replaces Ubuntu's snap-wrapper deb (which has a higher epoch version)
  printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' > /etc/apt/preferences.d/mozilla
  apt-get update
  apt-get install -y --allow-downgrades firefox

  DL=$(mktemp -d)
  curl -fL "https://discord.com/api/download?platform=linux&format=deb" -o "$DL/discord.deb"
  [[ $(dpkg-deb -f "$DL/discord.deb" Package) == discord ]] || { echo "!! Discord download is not a valid .deb"; exit 1; }
  apt-get install -y "$DL/discord.deb"; rm -rf "$DL"
  echo "Installed: $(command -v firefox) $(command -v discord)"
fi

# 3. Remove all snaps, then snapd itself, and block it from coming back.
if ask "Remove ALL snaps and purge snapd (apt will show the removal list and ask again)?"; then
  for round in 1 2 3 4; do
    left=$(snap list 2>/dev/null | awk 'NR>1 && $1!="snapd"{print $1}')
    [[ -z $left ]] && break
    # apps first; bases only when nothing uses them anymore
    for s in $left; do snap remove --purge "$s" 2>/dev/null && echo "removed snap: $s" || true; done
  done
  snap remove --purge snapd 2>/dev/null || true
  apt-get purge snapd
  printf 'Package: snapd\nPin: release a=*\nPin-Priority: -10\n' > /etc/apt/preferences.d/no-snapd
  rm -rf /snap /var/snap /var/lib/snapd /var/cache/snapd
  if [[ -d $H/snap-backup-$TS/firefox ]]; then rm -rf "$H/snap"; else echo "(kept ~/snap: no backup from step 1)"; fi
  echo "snapd gone and blocked. Your snap data backup: $H/snap-backup-$TS"
fi

# 4. Ubuntu telemetry, crash reporting, Pro/ESM, update-notifier GUI, kdump (frees 512 MB reserved RAM).
if ask "Purge apport, whoopsie, ubuntu-report, Pro client/ESM, update-notifier/manager, kdump-tools, ubuntu-docs (apt shows list first)?"; then
  apt-get purge apport apport-gtk apport-core-dump-handler whoopsie ubuntu-report \
    ubuntu-pro-client ubuntu-pro-client-l10n ubuntu-advantage-desktop-daemon \
    update-notifier update-notifier-common update-manager kdump-tools ubuntu-docs
  rm -f /etc/apt/sources.list.d/ubuntu-esm-*.sources /etc/apt/sources.list.d/ubuntu.sources.curtin.orig
  [[ -f /etc/default/motd-news ]] && sed -i 's/^ENABLED=.*/ENABLED=0/' /etc/default/motd-news
  systemctl disable --now motd-news.timer 2>/dev/null || true
  update-grub   # drops crashkernel= now that kdump-tools is gone
fi

# 5. Sources: brightness-controller PPA has no 26.04 build (noble only) -> drop it, keep the app.
if ask "Remove brightness-controller PPA (no 26.04 build; app stays installed)?"; then
  rm -f /etc/apt/sources.list.d/apandada1-ubuntu-brightness-controller-noble.sources
fi

apt-get update
echo -e "\nPhase 2 done. Reboot, then check:\n  systemctl status powermode --no-pager\n  firefox and discord start, still logged in"
echo "When all good:  rm -rf ~/snap-backup-$TS"
