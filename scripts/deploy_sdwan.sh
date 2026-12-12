#!/usr/bin/env bash
set -e

echo "[1/5] Cleaning up any existing namespaces..."
for ns in wan hub br1 br2 br3; do
    sudo ip netns del $ns 2>/dev/null || true
done

echo "[2/5] Creating Hub, Branches, and WAN Core namespaces..."
for ns in wan hub br1 br2 br3; do
    sudo ip netns add $ns
    sudo ip netns exec $ns ip link set lo up
done
sudo ip netns exec wan sysctl -w net.ipv4.ip_forward=1 >/dev/null
sudo ip netns exec hub sysctl -w net.ipv4.ip_forward=1 >/dev/null
sudo ip netns exec br1 sysctl -w net.ipv4.ip_forward=1 >/dev/null
sudo ip netns exec br2 sysctl -w net.ipv4.ip_forward=1 >/dev/null

echo "[3/5] Connecting Simulated MPLS & Broadband WAN Links..."
link_ns() {
    sudo ip link add $2 type veth peer name $5
    sudo ip link set $2 netns $1
    sudo ip link set $5 netns $4
    sudo ip netns exec $1 ip addr add $3 dev $2
    sudo ip netns exec $4 ip addr add $6 dev $5
    sudo ip netns exec $1 ip link set $2 up
    sudo ip netns exec $4 ip link set $5 up
}

# Hub Underlay (MPLS: 10.10.1.0/30, Broadband: 203.0.113.0/30)
link_ns hub eth_mpls 10.10.1.1/30 wan wan_hub_mpls 10.10.1.2/30
link_ns hub eth_bb   203.0.113.1/30 wan wan_hub_bb   203.0.113.2/30

# Branch 1 Underlay
link_ns br1 eth_mpls 10.10.1.5/30 wan wan_br1_mpls 10.10.1.6/30
link_ns br1 eth_bb   203.0.113.5/30 wan wan_br1_bb   203.0.113.6/30

# Branch 2 Underlay
link_ns br2 eth_mpls 10.10.1.9/30 wan wan_br2_mpls 10.10.1.10/30
link_ns br2 eth_bb   203.0.113.9/30 wan wan_br2_bb   203.0.113.10/30

# Underlay Routes via WAN Core
sudo ip netns exec hub ip route add 10.10.1.0/24 via 10.10.1.2
sudo ip netns exec hub ip route add 203.0.113.0/24 via 203.0.113.2
sudo ip netns exec br1 ip route add 10.10.1.1/32 via 10.10.1.6
sudo ip netns exec br1 ip route add 203.0.113.1/32 via 203.0.113.6
sudo ip netns exec br2 ip route add 10.10.1.1/32 via 10.10.1.10
sudo ip netns exec br2 ip route add 203.0.113.1/32 via 203.0.113.10

echo "[4/5] Configuring Encrypted Overlay Tunnels (WireGuard)..."
wg genkey | tee /tmp/hub.key | wg pubkey > /tmp/hub.pub
wg genkey | tee /tmp/br1.key | wg pubkey > /tmp/br1.pub
HUB_PUB=$(cat /tmp/hub.pub)
BR1_PUB=$(cat /tmp/br1.pub)

# Tunnel 0 (Primary MPLS Encrypted Overlay)
sudo ip netns exec hub ip link add wg_mpls type wireguard
sudo ip netns exec hub ip addr add 172.31.1.1/30 dev wg_mpls
sudo ip netns exec hub wg set wg_mpls private-key /tmp/hub.key listen-port 51820 peer "$BR1_PUB" allowed-ips 172.31.1.2/32,10.101.0.0/24
sudo ip netns exec hub ip link set wg_mpls up

sudo ip netns exec br1 ip link add wg_mpls type wireguard
sudo ip netns exec br1 ip addr add 172.31.1.2/30 dev wg_mpls
sudo ip netns exec br1 wg set wg_mpls private-key /tmp/br1.key peer "$HUB_PUB" endpoint 10.10.1.1:51820 allowed-ips 0.0.0.0/0 persistent-keepalive 5
sudo ip netns exec br1 ip link set wg_mpls up

# Tunnel 1 (Backup Broadband Encrypted Overlay)
sudo ip netns exec hub ip link add wg_bb type wireguard
sudo ip netns exec hub ip addr add 172.31.2.1/30 dev wg_bb
sudo ip netns exec hub wg set wg_bb private-key /tmp/hub.key listen-port 51821 peer "$BR1_PUB" allowed-ips 172.31.2.2/32,10.101.0.0/24
sudo ip netns exec hub ip link set wg_bb up

sudo ip netns exec br1 ip link add wg_bb type wireguard
sudo ip netns exec br1 ip addr add 172.31.2.2/30 dev wg_bb
sudo ip netns exec br1 wg set wg_bb private-key /tmp/br1.key peer "$HUB_PUB" endpoint 203.0.113.1:51821 allowed-ips 0.0.0.0/0 persistent-keepalive 5
sudo ip netns exec br1 ip link set wg_bb up

rm -f /tmp/hub.key /tmp/hub.pub /tmp/br1.key /tmp/br1.pub

echo "[5/5] Configuring Corporate/Guest Segmentation & Stateful Firewall..."
sudo ip netns exec hub ip link add lan_corp type dummy && sudo ip netns exec hub ip link set lan_corp up
sudo ip netns exec hub ip addr add 10.100.0.1/24 dev lan_corp

sudo ip netns exec br1 ip link add lan_corp type dummy && sudo ip netns exec br1 ip link set lan_corp up
sudo ip netns exec br1 ip addr add 10.101.0.1/24 dev lan_corp

sudo ip netns exec br1 ip link add lan_guest type dummy && sudo ip netns exec br1 ip link set lan_guest up
sudo ip netns exec br1 ip addr add 192.168.101.1/24 dev lan_guest

# Overlay Routes (Prefer MPLS wg_mpls by default)
sudo ip netns exec br1 ip route add 10.100.0.0/24 via 172.31.1.1 dev wg_mpls metric 10
sudo ip netns exec br1 ip route add 10.100.0.0/24 via 172.31.2.1 dev wg_bb metric 50
sudo ip netns exec hub ip route add 10.101.0.0/24 via 172.31.1.2 dev wg_mpls

# Stateful Firewall: Drop Guest subnet attempting to reach Corporate subnet
sudo ip netns exec br1 iptables -A FORWARD -s 192.168.101.0/24 -d 10.0.0.0/8 -j DROP
sudo ip netns exec br1 iptables -A OUTPUT -s 192.168.101.0/24 -d 10.0.0.0/8 -j DROP

echo "SD-WAN Overlay Deployed Successfully!"
