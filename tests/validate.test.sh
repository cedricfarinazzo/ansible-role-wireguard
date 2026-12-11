#!/usr/bin/env bash
# The role's input checks: each bad input fails before anything changes, the good ones pass.
# Runs tasks/validate.yml on localhost; needs ansible-playbook on PATH, no host.
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/roles"
ln -s "$REPO" "$WORK/roles/wireguard"
# Two more inventory hosts: peer-b is in the play, outside is not
cat > "$WORK/hosts.yml" <<'INV'
all:
  hosts:
    localhost:
      ansible_connection: local
    peer-b:
      ansible_connection: local
    outside:
      ansible_connection: local
INV
cat > "$WORK/play.yml" <<'PLAY'
- name: Validate wireguard inputs
  hosts: localhost,peer-b
  gather_facts: false
  tasks:
    - name: Validate
      ansible.builtin.include_role:
        name: wireguard
        tasks_from: validate.yml
      when: inventory_hostname == 'localhost'
PLAY
fails=0
run() { ANSIBLE_ROLES_PATH=$WORK/roles ansible-playbook -i "$WORK/hosts.yml" -e "$1" "$WORK/play.yml" > "$WORK/out" 2>&1; }
good() { if run "$2"; then echo "ok   accepted: $1"; else echo "FAIL rejected a good input: $1" >&2; tail -5 "$WORK/out" >&2; fails=$((fails + 1)); fi; }
# Rejected by an assert, never by a templating crash: that would pass for the wrong reason.
# A run with a preshared key is no_log: its failure is censored.
bad() {
  if run "$2"; then echo "FAIL accepted: $1" >&2; fails=$((fails + 1))
  elif grep -qE '"assertion"|Action failed: |"censored"' "$WORK/out"; then echo "ok   rejected: $1"
  else echo "FAIL failed without an assertion: $1" >&2; grep -m3 -E 'ERROR|fatal' "$WORK/out" >&2; fails=$((fails + 1)); fi
}

K1=dGhpcyBpcyBhIHRlc3Qga2V5IGZvciB3aXJlZ3VhcmQ=
K2=YW5vdGhlciB0ZXN0IGtleSBmb3Igd2lyZWd1YXJkISE=
A='"wireguard_addresses": ["10.20.0.1/24", "fd20::1/64"]'
peer() { echo "{$A, \"wireguard_peers\": [$1]}"; }
good "defaults" '{}'
good "addresses, v4 and v6" "{$A}"
good "every interface option" "{$A, \"wireguard_interface\": \"wg-mesh0\", \"wireguard_listen_port\": 51900, \"wireguard_endpoint\": \"vpn.example.com:51900\", \"wireguard_mtu\": 1380, \"wireguard_fwmark\": 51820, \"wireguard_route_allowed_ips\": false, \"wireguard_backend\": \"wg-quick\"}"
good "no listen port, an IPv6 endpoint" "{$A, \"wireguard_listen_port\": \"\", \"wireguard_endpoint\": \"[2001:db8::1]:51820\"}"
good "an explicit peer, every key" "$(peer "{\"public_key\": \"$K1\", \"name\": \"laptop\", \"endpoint\": \"198.51.100.7:51820\", \"allowed_ips\": [\"10.20.0.9/32\", \"192.168.50.0/24\", \"fd20::9/128\"], \"persistent_keepalive\": 25, \"preshared_key\": \"$K2\"}")"
good "an inventory peer" "$(peer '{"host": "peer-b"}')"
good "an inventory peer, overridden" "$(peer '{"host": "peer-b", "endpoint": "", "allowed_ips": ["10.20.0.0/24"], "persistent_keepalive": 25}')"
good "absent ignores the addresses" '{"wireguard_state": "absent", "wireguard_addresses": "x"}'
bad "an unknown state" '{"wireguard_state": "down"}'
bad "an unknown backend" '{"wireguard_backend": "ifupdown"}'
bad "an interface name over 15 characters" '{"wireguard_interface": "wireguard-mesh-0"}'
bad "an interface name with a trailing newline" '{"wireguard_interface": "wg0\n"}'
bad "an interface name with an embedded newline" '{"wireguard_interface": "wg0\nKind=x"}'
bad "an interface name with a slash" '{"wireguard_interface": "../wg0"}'
bad "a relative key dir" '{"wireguard_key_dir": "etc/wireguard"}'
bad "a key dir with .." '{"wireguard_key_dir": "/etc/../tmp"}'
bad "generate_psk as a string" '{"wireguard_generate_psk": "yes"}'
bad "rotate as a string" '{"wireguard_rotate_key": "yes"}'
bad "addresses as a string" '{"wireguard_addresses": "10.20.0.1/24"}'
bad "an address without a prefix" '{"wireguard_addresses": ["10.20.0.1"]}'
bad "a bad IPv4 address" '{"wireguard_addresses": ["10.20.0.256/24"]}'
bad "a bad IPv4 prefix" '{"wireguard_addresses": ["10.20.0.1/33"]}'
bad "a bad IPv6 prefix" '{"wireguard_addresses": ["fd20::1/129"]}'
bad "an address with a trailing newline" '{"wireguard_addresses": ["10.20.0.1/24\n"]}'
bad "an address with an embedded newline" '{"wireguard_addresses": ["10.20.0.1\nDNS=1.1.1.1/24"]}'
bad "a duplicate address" '{"wireguard_addresses": ["10.20.0.1/24", "10.20.0.1/16"]}'
bad "a port over 65535" '{"wireguard_listen_port": 65536}'
bad "a port 0" '{"wireguard_listen_port": 0}'
bad "an endpoint without a port" '{"wireguard_endpoint": "vpn.example.com"}'
bad "an endpoint with a trailing newline" '{"wireguard_endpoint": "vpn.example.com:51820\n"}'
bad "an endpoint with an embedded newline" '{"wireguard_endpoint": "vpn.example.com\nPostUp=x:51820"}'
bad "an MTU too low" '{"wireguard_mtu": 500}'
bad "an MTU with a trailing newline" '{"wireguard_mtu": "1380\n"}'
bad "a fwmark too large" '{"wireguard_fwmark": 4294967296}'
bad "peers as a mapping" "{$A, \"wireguard_peers\": {\"host\": \"peer-b\"}}"
bad "a peer as a string" "$(peer '"peer-b"')"
bad "an unknown peer key" "$(peer '{"host": "peer-b", "keepalive": 25}')"
bad "a peer with neither host nor key" "$(peer '{"endpoint": "198.51.100.7:51820"}')"
bad "a peer with both host and key" "$(peer "{\"host\": \"peer-b\", \"public_key\": \"$K1\"}")"
bad "a short public key" "$(peer '{"public_key": "abc="}')"
bad "a public key with a trailing newline" "$(peer "{\"public_key\": \"$K1\\n\"}")"
bad "a public key with an embedded newline" "$(peer "{\"public_key\": \"dGhpcyBpcyBhIHRlc3Qga2V5\\nIGZvciB3aXJlZ3VhcmQ=\"}")"
bad "a peer endpoint with an embedded newline" "$(peer "{\"public_key\": \"$K1\", \"endpoint\": \"198.51.100.7:51820\\nEndpoint=x:1\"}")"
bad "a bad allowed_ips CIDR" "$(peer "{\"public_key\": \"$K1\", \"allowed_ips\": [\"10.20.0.0/40\"]}")"
bad "allowed_ips with a newline" "$(peer "{\"public_key\": \"$K1\", \"allowed_ips\": [\"10.20.0.9/32\\n\"]}")"
bad "allowed_ips as a string" "$(peer "{\"public_key\": \"$K1\", \"allowed_ips\": \"10.20.0.9/32\"}")"
bad "a keepalive as a string" "$(peer "{\"public_key\": \"$K1\", \"persistent_keepalive\": \"25\"}")"
bad "a keepalive over 65535" "$(peer "{\"public_key\": \"$K1\", \"persistent_keepalive\": 70000}")"
bad "a bad preshared key" "$(peer "{\"public_key\": \"$K1\", \"preshared_key\": \"secret\"}")"
bad "a peer name with a newline" "$(peer "{\"public_key\": \"$K1\", \"name\": \"laptop\\n\"}")"
bad "a duplicate public key" "$(peer "{\"public_key\": \"$K1\"}, {\"public_key\": \"$K1\"}")"
bad "one prefix for two peers" "$(peer "{\"public_key\": \"$K1\", \"allowed_ips\": [\"10.20.0.0/24\"]}, {\"public_key\": \"$K2\", \"allowed_ips\": [\"10.20.0.0/24\"]}")"
bad "an unknown inventory peer" "$(peer '{"host": "nowhere"}')"
bad "an inventory peer outside the play" "$(peer '{"host": "outside"}')"
bad "this host as its own peer" "$(peer '{"host": "localhost"}')"
bad "an inventory peer twice" "$(peer '{"host": "peer-b"}, {"host": "peer-b"}')"

if [[ $fails -gt 0 ]]; then echo "$fails case(s) failed" >&2; exit 1; fi
echo "All cases passed."
