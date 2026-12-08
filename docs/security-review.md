# Laptop security review (X280, 2026-12-08)

Read-only review: nothing was changed. Checked as the user (no sudo): disk and boot, kernel and hardening, network
exposure and firewall, root services and passwordless sudo, secrets and keys, repositories, updates, USB/Thunderbolt.

## Summary

The day-to-day protections are good: incoming connections blocked, no SSH server, USB devices need approval,
security updates install automatically, keys have passphrases, secrets are private, the repos hold no secrets.
**The weak spot is physical access.** The disk is not encrypted and the boot can be edited, so whoever has the
laptop for a few minutes has everything, and through the keyring and SSH key, the home servers too.

| # | Finding | Risk | Effort to fix |
|---|---|---|---|
| 1 | Disk not encrypted, boot can be edited (no Secure Boot / GRUB password) | **high** (theft, unattended laptop) | BIOS/GRUB passwords: 15 min · full-disk encryption: an evening |
| 2 | Stolen laptop → home servers: the SSH key's passphrase is in the keyring, the keyring opens from the TPM | **high** (follows from 1) | 30 min |
| 3 | KDE Connect + the phone ring listener accept connections from *any* private network, e.g. school/café Wi-Fi | medium | 10 min |
| 4 | Mainline kernel: no Ubuntu security patches stream, no AppArmor limit on unprivileged user namespaces; one Oops today | medium | a choice, then 10 min |
| 5 | CPU flaw "Downfall" (gather_data_sampling) shown as *Vulnerable* | low–medium | check, then a boot option |
| 6 | Smaller things | low | minutes each |

## 1. Disk not encrypted, boot not protected — high

- `nvme0n1p2` is plain ext4 (no LUKS), and `/swap.img` is plain too (anything swapped out — keys, passwords — can land there).
- Secure Boot is **disabled** (the mainline kernels are unsigned), and GRUB shows its menu with no password:
  pressing `e` and adding `init=/bin/bash` gives a root shell with no password.
- Result: taking out the SSD, or booting the laptop, gives every file: browser profiles and sessions, the restic
  credentials in /etc/restic, ~/.claude, mail and calendar data, the phone link's secret, and more (see 2).

Fixes, from quick to thorough:
1. **BIOS supervisor password** (F1 at boot → Security → Password), plus "boot order lock" and no USB/network boot
   without it. Stops booting other media and changing BIOS settings. 5 minutes, done by you at the laptop.
2. **GRUB password** for editing entries and the recovery entries (normal boot stays password-free). Stops the
   `init=/bin/bash` trick. I can write the phase script (`grub-mkpasswd-pbkdf2` hash in /etc/grub.d/40_custom,
   `--unrestricted` on the normal entries).
3. **Full-disk encryption** — the real fix for a lost/stolen laptop: LUKS2, unlocked at boot by the TPM plus a PIN
   (`systemd-cryptenroll --tpm2-with-pin`), so no long passphrase each boot. Two ways: encrypt in place
   (`cryptsetup reencrypt --encrypt --reduce-device-size 32M`, needs a live USB, a few hours, backup first), or a
   fresh install + `rebuild.sh` + restic restore (the tested path; RESTORE.md). With it, Secure Boot can be turned on
   too if you go back to signed kernels (see 4).
1 and 2 together stop the casual attack (boot it, edit GRUB); only 3 protects against the SSD being taken out.

## 2. From the laptop to the home servers — high

- `ssh-key-keyring load` (from ~/.xprofile) unlocks `~/.ssh/id_ed25519` with its passphrase stored in the login
  keyring, and `keyring-tpm` opens that keyring at login with a key sealed in the TPM. The TPM only checks that it is
  the same machine and boot state, and with Secure Boot off, a root shell on this laptop (see 1) can unseal it.
- The same key logs in as **root on both Proxmox nodes** (`proxmox`, `proxmox1`), to `server1` and to the forge. So:
  laptop for 10 minutes → root on the home servers (all containers, Vaultwarden, Nextcloud, backups).
- Backups survive it: the laptop's restic login is append-only, so it cannot delete snapshots (good).

Fixes: a **separate key for root on Proxmox** whose passphrase is *not* in the keyring (typed once per session, or
a FIDO2 key `ed25519-sk` if you get one), keep the everyday key for the forge and containers; and on the nodes
`PermitRootLogin prohibit-password` (already key-only, check) plus `from="192.168.1.0/24,10.8.0.0/24"` on the root
key in authorized_keys. Fixing 1 (encryption, Secure Boot) also closes the TPM-unseal path.

## 3. Phone link open on public Wi-Fi — medium

- Phase 16 allows KDE Connect (TCP/UDP 1714–1764) from **192.168.0.0/16, 172.16.0.0/12 and 10.0.0.0/8** — every
  private range, which includes most public Wi-Fi. Right now the laptop is on "TechniSchools" (10.7.x.x): anyone on
  that network can reach kdeconnectd (port 1716) and phone-ring-listener (1763, listening on 0.0.0.0).
- Both check who is calling (KDE Connect needs a paired device; the ring listener a secret), so this is exposure, not
  an open door — but it is attack surface (kdeconnectd's parser) offered to strangers.
- Fix: allow only home (192.168.1.0/24), the VPN (10.8.0.0/24) and the phone's hotspot subnet; the VPN covers being
  away. A 3-line change in 16-cool-setup.sh plus `ufw delete` of the six old rules (needs sudo — I'd write it).

## 4. Mainline kernel — medium (a trade-off)

- Running 7.3.7 from the kernel mainline builds. These get upstream stable fixes quickly (mainline-notify tells you),
  but **not** through apt/unattended-upgrades and without Ubuntu's own patches. One that matters: Ubuntu restricts
  unprivileged user namespaces with AppArmor (`kernel.apparmor_restrict_unprivileged_userns`); the mainline kernel
  doesn't have that setting, so any program can create user namespaces — a common first step in kernel exploits.
- It also produced an **Oops today at 09:49** (memory-accounting code, during apt) — see the health report.
- Ubuntu's kernel 7.0.0-48 is installed and gets security updates automatically. If the mainline kernel was for a
  specific reason (hardware, power), keep it and accept this; otherwise going back to 7.0 is the safer default and
  allows Secure Boot. Your call.

## 5. Downfall (GDS) shows "Vulnerable" — low–medium

- `/sys/devices/system/cpu/vulnerabilities/gather_data_sampling` says `Vulnerable` although microcode 0xf6
  (intel-microcode 3.20260210) is loaded. Normally it reads "Mitigation: Microcode". Likely the 7.3 kernel's
  default for this attack vector; worth checking with `gather_data_sampling=` / `mitigations=` options. It only
  matters against code already running on the laptop (it leaks data across processes).
- SMT is on with MDS/L1TF ("SMT vulnerable"): normal for a desktop, same local-only condition.

## 6. Smaller things — low

- **phone-lockctl pause** is allowed without a password, so any program running as you can switch the phone
  proximity lock off. Intended (knobs uses it); it doesn't affect the lid/idle/suspend locks.
- **phone-ring-listener** signs with `sha256(secret|…)` cut to 128 bits rather than HMAC. Safe as it is (the cut
  stops length extension), but `hmac.new(secret, msg, sha256)` is the textbook form — change both ends together.
- **Phone:** `~/.ssh/l2_ed25519` on the phone has no passphrase and logs in to the l2 container (CT 107) — a
  stolen, unlocked phone reaches it. The container holds only l2 work; keep it that way (no keys to other hosts there).
- **Bluetooth** is pairable (not discoverable): fine; pairing still needs confirmation.
- The **BIOS** is N20ET74P 1.59 (2025-08); check for a newer one once fwupd's metadata refresh works again.

## What is already good

- ufw: incoming denied by default, outgoing allowed; no SSH server installed; CUPS only on localhost; wsdd is
  discovery-only.
- USBGuard active (new USB devices need approval, notification with buttons); Thunderbolt in "user" mode (approval).
- Automatic security updates (unattended-upgrades on, 0 security updates waiting).
- Kernel settings: kptr_restrict 1, dmesg_restrict 1, ptrace_scope 1, unprivileged BPF off, protected links,
  no core dumps of setuid programs, syncookies; AppArmor on.
- Passwordless sudo only for four root-owned scripts that check every argument (powermode, charge-limit,
  phone-lockctl, one backup unit); sudo resets the environment, so their `PHONE_LOCK_CONF` style overrides can't be
  set from outside. Root services read their config only from /etc.
- Both SSH keys have passphrases; ~/.ssh 700, keys 600; ~ is 750; phone-call secrets 600.
- dotfiles, de-ubuntu, knobs, backupctl: private on GitHub, and no secrets in the tracked files (scanned for keys,
  tokens and passwords).
- Screen locks on lid close, before suspend, after 10 min idle, and when the phone goes away.
- Backups are append-only from the laptop (a thief or malware can't delete them) and copied to a second node.

## Suggested order

1. BIOS supervisor password + boot order lock (you, 5 min).
2. Firewall: phone link only from home / VPN / hotspot (I write it, you run it).
3. Separate key for root on Proxmox, not in the keyring (together, 30 min).
4. GRUB password for editing and recovery (I write it, you run it).
5. Decide on the kernel (mainline vs Ubuntu 7.0); then full-disk encryption with TPM + PIN when you have an evening.

## Done (2026-12-08)

- Phase 22 run: phone link firewall limited to home / VPN / hotspot; GRUB password (user `admin`) for editing and
  other kernels, recovery entries removed.
- Root on Proxmox: own key `~/.ssh/root/proxmox_ed25519`; the everyday key no longer logs in as root (backup of the
  old list: /root/authorized_keys.bak-2026-12-08 on server0). Unlocked by **fingerprint** (`rootkey`): the passphrase
  is sealed in the TPM as root, so reading it needs sudo; the key lives in its own agent for 4 h and is forgotten at
  every screen lock. Never stored in the login keyring (a program running as you can't take it silently).
- Still open: BIOS supervisor password (you, F1), kernel choice, full-disk encryption.
