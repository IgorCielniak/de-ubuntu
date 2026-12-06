# If server0 dies

Cluster "server" (server0 192.168.1.204, server1 192.168.1.42) runs in **two-node mode**: the surviving
server keeps quorum alone (also after a cold start), so it can start/stop/change its own containers.
There is no automatic failover (that needs a third vote, a QDevice, e.g. a Raspberry Pi).

## Copies
`ct-replicate` on server0 copies CTs 101 (Forgejo), 103 (Vaultwarden), 105 (VPN), 106 (proxy) to
server1:/var/lib/vz/dump-replica every 6 h (00:15, 06:15, 12:15, 18:15), keeping 2 per CT.
Nextcloud (104) and the backup server (100) are too big for server1: they are covered by the nightly
restic copy on server1 (CT 110) instead.

## Failover (on server1, as root: `ssh proxmox1`)
1. Make sure server0 is really dead or powered off. `failover` refuses while it answers ping or is still
   a cluster member: two copies of the same service would diverge.
2. `failover --list` shows the copies; `failover 106` (proxy) and `failover 105` (VPN) first, then
   `failover 103` (Vaultwarden) and `failover 101` (Forgejo). Same IPs, so all *.home.arpa names work.
   Data since the last copy (max. 6 h) is lost.
3. Test the copies any time without touching anything: `failover --test 103`.

## Failback (server0 is back)
server0 no longer has the configs of the failed-over CTs, so it won't start them; their old disks
remain as orphans. For each CT <id> that runs on server1:
1. on server0: `lvremove pve/vm-<id>-disk-0` (the orphaned old disk; check `pct list` doesn't show <id> on server0)
2. on server1: `pct shutdown <id> && pct migrate <id> server0` (copies the current disk back)
3. on server0: `pct start <id>`
