#!/usr/bin/env bash
# One probe namespace with its own route out, so a node's tunnel can be tested
# without touching the host's routing, DNS or firewall defaults.
set -euo pipefail
ns=gateprobe
wan="$(ip route show default | awk '{print $5; exit}')"

ip netns add "$ns" 2>/dev/null || true
if ! ip link show veth-p >/dev/null 2>&1; then
  ip link add veth-p type veth peer name veth-g
fi
ip link set veth-g netns "$ns" 2>/dev/null || true
ip addr add 10.200.0.1/24 dev veth-p 2>/dev/null || true
ip link set veth-p up
ip netns exec "$ns" ip addr add 10.200.0.2/24 dev veth-g 2>/dev/null || true
ip netns exec "$ns" ip link set veth-g up
ip netns exec "$ns" ip link set lo up
ip netns exec "$ns" ip route replace default via 10.200.0.1
mkdir -p /etc/netns/"$ns"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/netns/"$ns"/resolv.conf

sysctl -qw net.ipv4.ip_forward=1
iptables -t nat -C POSTROUTING -s 10.200.0.0/24 -o "$wan" -j MASQUERADE 2>/dev/null \
  || iptables -t nat -A POSTROUTING -s 10.200.0.0/24 -o "$wan" -j MASQUERADE

# The Oracle image ends its FORWARD chain with a REJECT, so an appended ACCEPT
# would sit behind it and never match. Insert at the top instead.
iptables -C FORWARD -i veth-p -o "$wan" -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD 1 -i veth-p -o "$wan" -j ACCEPT
iptables -C FORWARD -i "$wan" -o veth-p -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD 1 -i "$wan" -o veth-p -m state --state RELATED,ESTABLISHED -j ACCEPT

echo "wan=$wan"
ip netns exec "$ns" ip -4 addr show veth-g | grep inet
ip netns exec "$ns" curl -sS --max-time 8 https://api.ipify.org || echo "namespace has no route"
