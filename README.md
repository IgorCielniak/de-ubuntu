# de-ubuntu

Turning a ThinkPad X280 running Ubuntu 26.04 into a lean i3 system ("Linux"), in place, phase by phase.
Every phase is a script that asks before each change and backs up /etc first; run them in order with sudo
(05 as the user). Secrets are never stored here.

| Phase | What |
|---|---|
| 01 | fixes + tuning: powermode, mainline kernel, TearFree, ibus/tracker off |
| 02 | no snaps, no Ubuntu telemetry/Pro; Firefox from Mozilla APT |
| 03 | ly login manager, GNOME removed, Xfce apps |
| 04 | branding "Linux", Dracula theme |
| 05 | fingerprint reliability, keyring unlocked through the TPM (`keyring-tpm`) |
| 06 | boot wordmark, zram, firmware update notifications |
| 07 | fewer services, faster boot, LTE auto-reconnect, steady Wi-Fi, charge thresholds |
| 08 | five power modes (`powermode`), charge-to-100 % switch (`charge-limit`) |
| 09 | lid locks (never suspends), firewall, night light |
| 10 | no kernel error text on the login screen |
| 11 | daily restic backup to the home server (`backup/`, restore steps in `backup/RESTORE.md`) |
| 12 | hardware video decoding |

`user/` holds per-user scripts and units (volume keys, night light, kernel notifications, `webui`).
