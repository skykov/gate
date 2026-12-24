#!/usr/bin/env bash
# One probe namespace with its own route out, so a node's tunnel can be tested
# without touching the host's routing, DNS or firewall defaults.
#
# Usage: setup_probe_ns.sh [namespace]
#   gateprobe  -> 10.200.0.0/24, veth-p/veth-g (the original layout)
#   gateprobeN -> 10.(200+N).0.0/24, vpN/vgN (N = 1..9, extra sweep workers)
set -euo pipefail
ns="${1:-gateprobe}"
index="${ns#gateprobe}"
if [ -z "$index" ]; then
  index=0
fi
case "$index" in
  *[!0-9]*) echo "usage: $0 [gateprobe|gateprobe<N>]" >&2; exit 2 ;;
esac
if [ "$index" -gt 9 ]; then
  echo "namespace index must be 0..9" >&2
  exit 2
fi
wan="$(ip route show default | awk '{print $5; exit}')"
octet=$((200 + index))
subnet="10.${octet}.0.0/24"
host_ip="10.${octet}.0.1"
guest_ip="10.${octet}.0.2"
if [ "$index" -eq 0 ]; then
  veth_host=veth-p
  veth_guest=veth-g
else
  veth_host="vp$index"
  veth_guest="vg$index"
fi

ip netns add "$ns" 2>/dev/null || true
if ! ip netns list | awk '{print $1}' | grep -Fxq "$ns"; then
  echo "failed to create namespace $ns" >&2
  exit 1
fi
# A previous run may have been interrupted between creating the namespace and
# moving the veth peer into it. Rebuild the pair unless both ends are present.
if ! ip link show "$veth_host" >/dev/null 2>&1 \
  || ! ip netns exec "$ns" ip link show "$veth_guest" >/dev/null 2>&1; then
  ip link del "$veth_host" 2>/dev/null || true
  ip link add "$veth_host" type veth peer name "$veth_guest"
  ip link set "$veth_guest" netns "$ns"
fi
ip addr add "$host_ip/24" dev "$veth_host" 2>/dev/null || true
ip link set "$veth_host" up
ip netns exec "$ns" ip addr add "$guest_ip/24" dev "$veth_guest" 2>/dev/null || true
ip netns exec "$ns" ip link set "$veth_guest" up
ip netns exec "$ns" ip link set lo up
ip netns exec "$ns" ip route replace default via "$host_ip"
mkdir -p /etc/netns/"$ns"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/netns/"$ns"/resolv.conf

sysctl -qw net.ipv4.ip_forward=1
iptables -t nat -C POSTROUTING -s "$subnet" -o "$wan" -j MASQUERADE 2>/dev/null \
  || iptables -t nat -A POSTROUTING -s "$subnet" -o "$wan" -j MASQUERADE

# The Oracle image ends its FORWARD chain with a REJECT, so an appended ACCEPT
# would sit behind it and never match. Insert at the top instead.
iptables -C FORWARD -i "$veth_host" -o "$wan" -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD 1 -i "$veth_host" -o "$wan" -j ACCEPT
iptables -C FORWARD -i "$wan" -o "$veth_host" -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD 1 -i "$wan" -o "$veth_host" -m state --state RELATED,ESTABLISHED -j ACCEPT

echo "ns=$ns wan=$wan subnet=$subnet"
ip netns exec "$ns" ip -4 addr show "$veth_guest" | grep inet
ip netns exec "$ns" curl -sS --max-time 8 https://api.ipify.org || echo "namespace has no route"
