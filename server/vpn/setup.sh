#!/bin/bash
# runs inside CT 105: WireGuard server, DNS for *.home.arpa, forwarding/NAT into the home network
set -e
cd /etc/wireguard; umask 077
[ -s server.key ] || wg genkey > server.key
[ -s phone.key ] || wg genkey > phone.key
wg pubkey < server.key > server.pub; wg pubkey < phone.key > phone.pub
cat > wg0.conf <<CONF
[Interface]
Address = 10.8.0.1/24
ListenPort = 51820
PrivateKey = $(cat server.key)
# clients reach the home network as 192.168.1.209 (NAT), so nothing else on the LAN needs a route
PostUp = nft -f /etc/wireguard/nat.nft
PostDown = nft delete table ip wgnat

[Peer]
# laptop (X280)
PublicKey = +JOYjY5fr1gJQPsg48rx36bUJO9rcCBO2kmvb+5XzVc=
AllowedIPs = 10.8.0.2/32

[Peer]
# phone (Jolla)
PublicKey = $(cat phone.pub)
AllowedIPs = 10.8.0.3/32
CONF
cat > nat.nft <<'NFT'
table ip wgnat {
  chain postrouting { type nat hook postrouting priority srcnat; ip saddr 10.8.0.0/24 oifname "eth0" masquerade; }
}
NFT
umask 022
echo "net.ipv4.ip_forward = 1" > /etc/sysctl.d/90-wireguard.conf; sysctl -q -p /etc/sysctl.d/90-wireguard.conf
# DNS: *.home.arpa -> the HTTPS entry point (192.168.1.211), everything else -> the ONT
cat > /etc/dnsmasq.d/home.conf <<'DNS'
# VPN clients (10.8.0.1) and the home LAN (192.168.1.209)
listen-address=10.8.0.1,192.168.1.209
bind-dynamic
no-resolv
server=192.168.1.1
domain-needed
bogus-priv
local=/home.arpa/
address=/home.arpa/192.168.1.211
host-record=vpn.home.arpa,192.168.1.209
host-record=server0.home.arpa,192.168.1.204
host-record=server1.home.arpa,192.168.1.42
# the laptop: keep its address fixed for its Wi-Fi MAC on the router (UniFi: fixed IP)
host-record=x280.home.arpa,192.168.1.70
DNS
systemctl enable --now wg-quick@wg0 >/dev/null 2>&1; systemctl restart wg-quick@wg0
systemctl restart dnsmasq
wg show wg0 | grep -E "interface|listening|peer" | head -4
dig +short @10.8.0.1 vault.home.arpa 2>/dev/null || getent hosts vault.home.arpa
