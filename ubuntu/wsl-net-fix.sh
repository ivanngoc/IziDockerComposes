#!/usr/bin/env bash
# wsl-net-fix.sh - make Docker Desktop (WSL2) container IPs reachable from Windows.
#
# Why this is needed: Docker Desktop 4.7x runs dockerd inside a NESTED network
# namespace in the docker-desktop WSL distro. Windows only sees the distro's
# eth0; container/bridge IPs (172.17-31.x) live in the nested netns and are
# only relayed by com.docker.backend for PUBLISHED ports. So `ping <container>`
# and direct container-IP access fail even with a hosts-file entry.
#
# This script wires a veth pair (vhost0 <-> vdock0) across the namespace
# boundary, adds routes on both sides, and accepts the traffic in the
# dockerd netns FORWARD chain (DOCKER-FORWARD would otherwise drop it).
# The FORWARD rules are written with pure-Python nftables netlink
# (nft-forward-rule.py) - no apk/iptables download needed, works offline.
#
# Usage (git-bash, anywhere):  bash ubuntu/wsl-net-fix.sh
# Idempotent - re-run after every WSL / Docker Desktop restart.
#
# Env overrides:
#   WIN_LAN   Windows LAN subnet for the return route (default 10.100.89.0/25)
#   DOCKER_SUBNET  docker space to route (default 172.16.0.0/12)

set -uo pipefail

DOCKER_SUBNET="${DOCKER_SUBNET:-172.16.0.0/12}"
WIN_LAN="${WIN_LAN:-10.100.89.0/25}"
HOSTS=/c/Windows/System32/drivers/etc/hosts

echo "== docker-desktop VM =="
VM_IP=$(wsl.exe -d docker-desktop -- ip -o addr show eth0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1 | tr -d '\0')
[ -n "${VM_IP:-}" ] || { echo "ERROR: cannot reach docker-desktop distro - is Docker Desktop running?"; exit 1; }
echo "VM eth0: $VM_IP"

echo "== VM: veth pair + routes (idempotent) =="
WIN_LAN="$WIN_LAN" DOCKER_SUBNET="$DOCKER_SUBNET" wsl.exe -d docker-desktop -- sh <<'EOS'
set -e
DOCKERD=""
for i in 1 2 3 4 5; do DOCKERD=$(pidof dockerd | head -1); [ -n "$DOCKERD" ] && break; sleep 2; done
[ -n "$DOCKERD" ] || { echo "ERROR: dockerd not running in distro"; exit 1; }
INNER=/proc/$DOCKERD/ns/net

if ! ip link show vhost0 >/dev/null 2>&1; then
  ip link add vhost0 type veth peer name vdock0
  if ! ip link show vdock0 >/dev/null 2>&1; then
    # busybox may have named the peer differently - find it via vhost0's peer ifindex
    PI=$(ip -o link show vhost0 | sed -n 's/.*vhost0@if\([0-9]*\).*/\1/p')
    for d in /sys/class/net/*; do
      if [ "$(cat $d/ifindex 2>/dev/null)" = "$PI" ]; then PEER=$(basename $d); break; fi
    done
    [ -n "${PEER:-}" ] && ip link set "$PEER" name vdock0
  fi
  ip link set vdock0 netns $DOCKERD
  echo "created veth pair vhost0 <-> vdock0 (moved into dockerd netns)"
fi

ip addr show dev vhost0 2>/dev/null | grep -q 192.168.253.1 || ip addr add 192.168.253.1/30 dev vhost0
ip link set vhost0 up
ip route replace $DOCKER_SUBNET via 192.168.253.2 dev vhost0

nsenter --net=$INNER sh -c '
  ip addr show dev vdock0 2>/dev/null | grep -q 192.168.253.2 || ip addr add 192.168.253.2/30 dev vdock0
  ip link set vdock0 up
  ip route replace 172.25.128.0/20 via 192.168.253.1 dev vdock0   # WSL NAT / Windows vEthernet side
  ip route replace $WIN_LAN via 192.168.253.1 dev vdock0            # Windows LAN (return traffic)
'
echo "VM side ok"
EOS

echo "== dockerd netns: FORWARD accept rules (pure netlink - no network needed) =="
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if command -v cygpath >/dev/null 2>&1; then WORK_DIR="$(cygpath -w "$SCRIPT_DIR")"; else WORK_DIR="$SCRIPT_DIR"; fi
docker run --rm --net=host --cap-add=NET_ADMIN \
  -v "$WORK_DIR:/work:ro" \
  python:3.11-alpine python3 /work/nft-forward-rule.py \
  || { echo "ERROR: netlink FORWARD step failed"; exit 1; }

echo "== Windows routes (UAC prompt for each missing route) =="
add_route() {
  local net="$1" mask="$2"
  if route print | tr -d '\r' | grep -Eq "^ +${net//./\\.} +${mask//./\\.} +${VM_IP//./\\.} "; then
    echo "route $net via $VM_IP: already present"
    return
  fi
  # -p = persistent across reboots; delete any stale route to the same dest first
  powershell.exe -NoProfile -Command "Start-Process cmd -ArgumentList '/c route -p delete $net mask $mask >nul 2>&1 & route -p add $net mask $mask $VM_IP' -Verb RunAs -Wait" >/dev/null 2>&1
  echo "route $net via $VM_IP: added"
}
add_route 172.28.0.0 255.255.0.0   # ubuntu_custom_net (docker-compose.gate.yml)
add_route 172.16.0.0 240.0.0.0     # all docker bridge nets, generic

echo "== hosts file =="
if tr -d '\r' < "$HOSTS" | grep -qi ubuntu-gate; then
  echo "hosts entry for ubuntu-gate: ok"
else
  echo "WARN: add this line to $HOSTS :"
  echo "  172.28.0.10  ubuntu-gate"
fi

echo "== verify =="
ping -n 2 ubuntu-gate 2>&1 | tr -d '\0' | tail -n 4