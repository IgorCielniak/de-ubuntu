# Restoring the X280 from the home server

## Single files (laptop working)
    sudo -i
    . /etc/restic/backup.conf
    ssh -i /etc/restic/ssh_key -o UserKnownHostsFile=/etc/restic/known_hosts -N -L 127.0.0.1:18000:$TARGET \
        -p 22 x280-backup@$SERVER_LAN &        # away from home: -p 222 x280-backup@$SERVER_PUB
    export RESTIC_REPOSITORY=rest:http://127.0.0.1:18000/x280/ RESTIC_REST_USERNAME=x280 \
           RESTIC_REST_PASSWORD="$(cat /etc/restic/http.pass)" RESTIC_PASSWORD_FILE=/etc/restic/repo.pass
    restic snapshots
    restic restore latest --target /tmp/r --include /home/igor/Documents/thing.txt
    # or browse everything as folders:  mkdir /mnt/b && restic mount /mnt/b
Or on the server: `ssh proxmox`, then `backupctl` (TUI) → restore into /srv/restic/_restore.

## Whole laptop (new or wiped disk) — at home, on the LAN
Needs both passwords from your password manager (shown by 11-backups.sh): the repository
password and the HTTP password for login x280. Lost the HTTP one? Set a new one on the server:
`pct exec 100 -- htpasswd -B /etc/restic-rest-server/users.htpasswd x280`.

1. Boot an Ubuntu live USB, connect to the home Wi-Fi, `sudo -i`, `apt install restic`.
2. Partition like before: EFI 1 GB vfat (nvme0n1p1) + ext4 rest (nvme0n1p2):
       mkfs.vfat -F32 /dev/nvme0n1p1; mkfs.ext4 /dev/nvme0n1p2
       mount /dev/nvme0n1p2 /mnt; mkdir -p /mnt/boot/efi; mount /dev/nvme0n1p1 /mnt/boot/efi
3. Restore (the server is reachable directly on the LAN):
       export RESTIC_REPOSITORY=rest:http://192.168.1.205:8000/x280/ RESTIC_REST_USERNAME=x280
       export RESTIC_REST_PASSWORD=...  RESTIC_PASSWORD=...
       restic restore latest --target /mnt
4. New filesystem UUIDs: `blkid`, then fix /mnt/etc/fstab (root + /boot/efi) to the new ones.
5. Swap file and boot loader:
       fallocate -l 4G /mnt/swap.img && chmod 600 /mnt/swap.img && mkswap /mnt/swap.img
       for d in dev proc sys run sys/firmware/efi/efivars; do mount --rbind /$d /mnt/$d; done
       chroot /mnt grub-install --target=x86_64-efi --efi-directory=/boot/efi
       chroot /mnt update-initramfs -u -k all; chroot /mnt update-grub
6. Reboot. Re-enroll fingerprints (sensor data is in the sensor, not the backup) and run
   `keyring-tpm setup` (a new TPM won't unseal the old credential).
