# 🔐 Ansible Role: wireguard

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Ansible Galaxy](https://img.shields.io/badge/Ansible%20Galaxy-cedricfarinazzo.wireguard-blue)](https://galaxy.ansible.com/cedricfarinazzo/wireguard)

> **[WireGuard](https://www.wireguard.com/) interfaces on systemd-networkd or wg-quick. Each host generates its own private key, which never leaves it; peers are given by public key or by inventory host, so a mesh or a hub-and-spoke is a list of host names. Changes are applied live, without dropping the tunnels to the other peers.**

The role sets up one interface per run: a `.netdev` and a `.network` file for systemd-networkd (the default), or `/etc/wireguard/<interface>.conf` for wg-quick. The private key is created on the host by `wg genkey` and read only by the backend (`PrivateKeyFile=`, or a wg-quick `PostUp`); Ansible never fetches, templates or prints it. The public key is published as a fact, and a peer given by `host:` takes its key, endpoint and addresses from that host's facts in the same play. Firewall rules, IP forwarding and DNS are out of the role's scope.

## 🚀 Quick Start

Install from Ansible Galaxy ([cedricfarinazzo.wireguard](https://galaxy.ansible.com/cedricfarinazzo/wireguard)), pinned to a release:

```yaml
# requirements.yml
roles:
  - name: cedricfarinazzo.wireguard
    version: 1.0.0
```

```bash
ansible-galaxy role install -r requirements.yml
```

A full mesh, where each host peers with every other host of the group:

```yaml
# group_vars/mesh.yml
wireguard_addresses:
  - "10.20.0.{{ groups['mesh'].index(inventory_hostname) + 1 }}/24"
wireguard_endpoint: "{{ ansible_host }}:51820"
wireguard_peers: >-
  {{ groups['mesh'] | difference([inventory_hostname]) | map('community.general.dict_kv', 'host') | list }}
```

```yaml
- hosts: mesh
  become: true
  roles:
    - role: cedricfarinazzo.wireguard
```

`dict_kv` comes from `community.general`. A plain list such as `[{host: node1}, {host: node2}]` works as well.

The role will:
- ✅ Check every input before any change (anchored patterns, no newline in any value, IPv4 and IPv6 CIDRs, unique addresses, keys and prefixes, inventory peers that exist and are in the play); a bad value fails with a message naming it, and nothing is written
- ✅ Install `wireguard-tools`; in check mode on a fresh host, report the package instead of failing on empty APT lists
- ✅ Generate `/etc/wireguard/<interface>.key` on the host once (`umask 077`; root:systemd-network `0640` for networkd, root `0600` for wg-quick), keep it on every rerun and derive the public key there
- ✅ Publish `wireguard_public_key` and `wireguard_info` (public key, addresses, endpoint, port for each interface) as facts
- ✅ Render the interface for systemd-networkd or wg-quick, with no private key in any rendered file
- ✅ Apply peer, port and key changes live with `wg syncconf`: the sessions of unchanged peers stay up
- ✅ Remove the interface, its files and its service with `wireguard_state: absent`, and the key only on request

## 📋 Requirements

- Ansible 2.15+, `become: true`, and facts gathered when your variables use them (`ansible_facts`)
- A kernel with WireGuard (Linux 5.6+, which every supported distribution ships)
- For the networkd backend: systemd-networkd and udev, both part of systemd on Debian and Ubuntu. networkd manages only the links its files match, and the role adds files for its own interface only.
- Your firewall must let the UDP `wireguard_listen_port` in on every host that peers dial. The role opens no port.

### Supported Distributions

| Distribution | Version | Status |
|--------------|---------|--------|
| Debian       | 13 (trixie) | ✅ Tested |
| Ubuntu       | 24.04 (noble) | ✅ Tested |
| Ubuntu       | 26.04 (resolute) | ✅ Tested |

Every scenario runs on every distribution.

## ⚙️ Configuration

```yaml
wireguard_state: present              # present | absent
wireguard_backend: networkd           # networkd | wg-quick
wireguard_interface: wg0
wireguard_addresses: []               # e.g. [10.20.0.1/24, fd20::1/64]
wireguard_listen_port: 51820          # '' for a random port (dial-out only)
wireguard_endpoint: ""                # how peers reach this host; '' behind NAT
wireguard_mtu: ""                     # '' for the kernel default (1420)
wireguard_fwmark: ""
wireguard_route_allowed_ips: true
wireguard_peers: []
wireguard_key_dir: /etc/wireguard
wireguard_generate_psk: false
wireguard_rotate_key: false
wireguard_remove_key: false
wireguard_packages:
  - wireguard-tools
wireguard_networkd_dir: /etc/systemd/network
```

### Role Variables

Every value is checked before any change, and a bad one fails the run naming the input. Text values are matched to the end, so a trailing or embedded newline is refused. "Shape" means what validation accepts: the role does not resolve host names or check that an address is routable.

| Variable | Default | Allowed | What it does |
|----------|---------|---------|--------------|
| `wireguard_state` | `present` | `present`, `absent` | `absent` stops and removes the interface and both backends' files for it. Packages stay. |
| `wireguard_backend` | `networkd` | `networkd`, `wg-quick` | Which tool runs the interface. To switch an existing interface, set it `absent` first. |
| `wireguard_interface` | `wg0` | 1-15 characters of `A-Za-z0-9_=+.-` | The interface name. One interface per role run: include the role again for another. |
| `wireguard_addresses` | `[]` | list of IPv4 or IPv6 addresses with a prefix, none twice | This host's addresses on the interface. By default an inventory peer allows them as host prefixes (`/32`, `/128`). |
| `wireguard_listen_port` | `51820` | `1`-`65535`, or `''` | The UDP port. `''` picks a random port, for a host that only dials out. |
| `wireguard_endpoint` | `''` | `host:port`, `[IPv6]:port`, or `''` | How peers reach this host. Inventory peers use it as their `endpoint` for this host. With `''` (a host behind NAT) they never dial it and wait for it to dial them. |
| `wireguard_mtu` | `''` | `576`-`65535`, or `''` | The interface MTU. `''` keeps the kernel's 1420. |
| `wireguard_fwmark` | `''` | `1`-`4294967295`, or `''` | A firewall mark on the interface's outgoing packets, for policy routing. |
| `wireguard_route_allowed_ips` | `true` | boolean | `true` adds a route through the interface for each peer's `allowed_ips` (networkd `RouteTable=main`, wg-quick `Table = auto`). `false` routes only the prefixes of the addresses themselves. |
| `wireguard_peers` | `[]` | list of peer mappings, see below | This host's peers. A host lists only the peers it should have. |
| `wireguard_key_dir` | `/etc/wireguard` | absolute path, no `.` or `..` segment | Where `<interface>.key` lives. The directory is root:systemd-network `0750` for both backends, and each key file keeps its own mode. |
| `wireguard_generate_psk` | `false` | boolean | `true` gives each inventory peer pair a preshared key (a symmetric key on top of Curve25519, against a future quantum attack on the key exchange). The pair's first host in sorted inventory order makes it once with `wg genpsk`; the role copies it to the other host; both keep it in `<wireguard_key_dir>/<interface>.psk.d/` (root 0600). A rerun keeps it; delete both files to rotate. Set it on both sides of each pair (a run refuses a peer that differs); every task that holds peers is then `no_log`. An explicit `preshared_key` on a peer wins. |
| `wireguard_rotate_key` | `false` | boolean | `true` makes a new private key on this run, and on every run while it stays true. Run every peer in the same play so they take the new public key. |
| `wireguard_remove_key` | `false` | boolean | With `absent`, also removes the private key. Without it, the host keeps its identity for a later `present`. |
| `wireguard_packages` | `[wireguard-tools]` | list of package names | Installed with `present`. `[]` installs nothing. |
| `wireguard_networkd_dir` | `/etc/systemd/network` | absolute path | Where the `50-<interface>.netdev` and `.network` files go. |

#### Peer keys

Each peer has exactly one of `host` or `public_key`.

| Key | Default | Allowed | What it does |
|-----|---------|---------|--------------|
| `host` | | an inventory hostname of this play, not this host, listed once | An inventory peer. Its public key comes from the facts its own run of the role set for the same interface in this play. |
| `public_key` | | 44 base64 characters (`wg pubkey`) | An explicit peer outside Ansible: a laptop, a phone, a host of another inventory. |
| `name` | `host`, or none | label of `A-Za-z0-9_.@:-` | A comment above the peer in the rendered file. |
| `endpoint` | the inventory peer's `wireguard_endpoint`, or none | `host:port`, `[IPv6]:port`, or `''` | Where this host dials the peer. `''` never dials it, even when the peer has an endpoint. |
| `allowed_ips` | the inventory peer's addresses as host prefixes, or `[]` | list of CIDRs | What the peer may send from, and what this host sends to it. A prefix belongs to one peer only. |
| `persistent_keepalive` | `0` | `0`-`65535` seconds | Sends a keepalive to the peer every N seconds. Set it on the side behind NAT (25 is common) so the mapping stays open and the peer can reach back. |
| `preshared_key` | none | 44 base64 characters (`wg genpsk`) | A symmetric key on top of the public keys, given from a vault variable. While any peer has one, every task that holds peers is `no_log`. Both sides need the same value. |

#### Facts

| Fact | What it holds |
|------|---------------|
| `wireguard_public_key` | The public key of the interface of the last run. It is `''` after `absent`, and in check mode before the key exists. |
| `wireguard_info` | One entry for each interface the role ran on this host in this play: `public_key`, `addresses`, `host_prefixes`, `endpoint`, `listen_port`. |

### Backends and live changes

| Change | systemd-networkd | wg-quick |
|--------|------------------|----------|
| Peers, listen port, fwmark, a rotated key | `wg syncconf`, and the routes of changed `allowed_ips` set by the role: unchanged peers keep their sessions. networkd reads the new `.netdev` at its next start | `wg syncconf` and the routes, the same way |
| Addresses, MTU | `networkctl reload` and `reconfigure <interface>`: the link stays, but networkd re-applies the whole `.netdev`, so every peer handshakes again | `wg-quick@<interface>` restarts and the interface is recreated |
| `wireguard_route_allowed_ips`, `wireguard_key_dir` | Applied like a peer change | `wg-quick@<interface>` restarts |
| A new interface | `systemd-networkd` is enabled and started, and `networkctl reload` creates the interface | `wg-quick@<interface>` is enabled and started |

The role does not run `networkctl reload` for a peer change: systemd-networkd 257 and later replace every peer when they reload a changed `.netdev`, which resets every session. A `/0` prefix in `allowed_ips` (a full tunnel) is routed by the backend at interface start only; with networkd prefer `wireguard_route_allowed_ips: false` and your own policy routing for it.

`wg syncconf` needs the private key in its input. The role feeds it from the key file inside a shell pipe on the host, so the key never reaches Ansible's output or the controller.

### NAT, mesh and hub-and-spoke

A peer given by `host` takes its endpoint from that host's `wireguard_endpoint`. A host behind NAT therefore leaves `wireguard_endpoint` empty and sets `persistent_keepalive` on its own peer entries: it dials the others and keeps the mapping open, and the others never try to dial it. A public host sets `wireguard_endpoint`. Two hosts that are both behind NAT need a third, public host to relay between them: a hub that forwards, with the spokes allowing the tunnel subnet through it.

### Firewall and forwarding

The role opens no port and changes no sysctl. Let UDP `wireguard_listen_port` in on every host that has a `wireguard_endpoint`. A hub that relays between spokes needs `net.ipv4.ip_forward=1` (and `net.ipv6.conf.all.forwarding=1` for IPv6), and a firewall that allows forwarding between its peers.

### Removal

`wireguard_state: absent` stops `wg-quick@<interface>`, removes the wg-quick and networkd files of that interface, deletes the link and reloads networkd. The private key stays, so the host keeps its public key if the interface comes back; `wireguard_remove_key: true` removes it and the generated preshared keys too. `wireguard-tools` stays installed.

## 🎯 Usage Examples

### Three hosts, one behind NAT

`gw1` and `gw2` have public addresses. `laptop1` sits behind NAT and dials both, and nobody dials it.

```yaml
# inventory.yml
all:
  children:
    vpn:
      hosts:
        gw1:
          ansible_host: 203.0.113.10
          wireguard_addresses:
            - 10.20.0.1/24
          wireguard_endpoint: 203.0.113.10:51820
          wireguard_peers:
            - host: gw2
            - host: laptop1
        gw2:
          ansible_host: 198.51.100.20
          wireguard_addresses:
            - 10.20.0.2/24
          wireguard_endpoint: 198.51.100.20:51820
          wireguard_peers:
            - host: gw1
            - host: laptop1
        laptop1:
          ansible_host: 192.0.2.30
          wireguard_addresses:
            - 10.20.0.3/24
          wireguard_listen_port: ""            # dial-out only, no endpoint
          wireguard_peers:
            - host: gw1
              persistent_keepalive: 25
            - host: gw2
              persistent_keepalive: 25
```

```yaml
- hosts: vpn
  become: true
  roles:
    - role: cedricfarinazzo.wireguard
```

`gw1` gets `gw2` with `Endpoint=198.51.100.20:51820` and `laptop1` with no endpoint. `laptop1` gets both gateways with their endpoints and a 25 s keepalive. Each host allows the others' addresses as `/32`.

### Hub and spokes, spoke to spoke through the hub

```yaml
# group_vars/hub.yml
wireguard_addresses:
  - 10.30.0.1/24
wireguard_endpoint: vpn.example.com:51820
wireguard_peers: "{{ groups['spokes'] | map('community.general.dict_kv', 'host') | list }}"

# group_vars/spokes.yml
wireguard_listen_port: ""
wireguard_peers:
  - host: "{{ groups['hub'] | first }}"
    allowed_ips:
      - 10.30.0.0/24                           # the whole tunnel subnet, through the hub
    persistent_keepalive: 25
```

The hub needs IP forwarding, see Firewall and forwarding.

### A device outside Ansible, with a preshared key

```yaml
wireguard_peers:
  - name: phone
    public_key: "dGhpcyBpcyBhIHRlc3Qga2V5IGZvciB3aXJlZ3VhcmQ="
    preshared_key: "{{ vault_phone_psk }}"
    allowed_ips:
      - 10.20.0.50/32
```

For the device's own configuration, read the host's public key from the `wireguard_public_key` fact, or on the host with `wg show wg0 public-key`.

### A generated preshared key on a mesh

```yaml
# group_vars of every mesh member
wireguard_generate_psk: true
wireguard_peers:
  - host: node-b
```

Each pair gets its own key; the controller reads it from the first host and writes it to the second, without printing it.

### Two interfaces on one host

```yaml
- hosts: routers
  become: true
  tasks:
    - name: Site mesh
      ansible.builtin.include_role:
        name: cedricfarinazzo.wireguard
      vars:
        wireguard_interface: wg0
        wireguard_addresses:
          - 10.20.0.1/24
        wireguard_peers: "{{ site_peers }}"

    - name: Road warriors on wg-quick, on another port
      ansible.builtin.include_role:
        name: cedricfarinazzo.wireguard
      vars:
        wireguard_interface: wg1
        wireguard_backend: wg-quick
        wireguard_listen_port: 51821
        wireguard_addresses:
          - 10.21.0.1/24
        wireguard_peers: "{{ road_warriors }}"
```

An inventory peer on `wg1` looks up the key its host published for `wg1`.

## 🧪 Testing

```bash
./run-tests.sh                           # default scenario, Debian 13
./run-tests.sh all                       # every distribution, in parallel
./run-tests.sh -s hub-spoke ubuntu2404   # one scenario on one distribution
tests/validate.test.sh                   # the input checks
```

| Scenario | What it proves |
|----------|----------------|
| `default` | A three-node mesh on systemd-networkd, peers by inventory host. Check mode on fresh hosts before converge. Every node pings every other one over IPv4 and IPv6 in the tunnel, with a handshake per peer. Key directory root:systemd-network `0750`, key `0640`, `.netdev` and `.network` `0640`; the private key in no rendered file; MTU 1420 and port 51820. Idempotence; a rerun and check mode change nothing and the public key is kept; no private key in a `-vvv --diff` run; the facts match `wg show` |
| `wg-quick` | The same mesh on wg-quick (key and file root `0600`, `wg-quick@wg0` enabled, no networkd file), idempotence, then the peer change of `peers` |
| `peers` | A member removed from the mesh by a rerun of the others, then added back: the removed key is gone from `wg show`, the kept session is never reset (handshake time and transfer counters only grow), and the full mesh answers again |
| `hub-spoke` | Spokes with no port and no endpoint dial the hub with a keepalive. The hub's file has no endpoint, and it learns both spokes from their keepalives alone. Spoke to spoke fails with ENOKEY (no peer holds the address); a source outside a spoke's `allowed_ips` is dropped by the hub. Then, with the subnet allowed and forwarding on the hub, spoke to spoke answers through it, and only the spokes changed |
| `psk` | Three-node mesh on networkd with `wireguard_generate_psk`: every peer has a preshared key, the same on both sides of a pair and different per pair, files root 0600; handshakes; check mode, idempotence; a rerun at `-vvv --diff` changes nothing, keeps every key and prints none; a host that disagrees is refused |
| `options` | Two interfaces per node, wg0 on networkd and wg1 on wg-quick: MTU 1380 and 1300 (`ip link`); fwmark, keepalive 7 and 9, the preshared key and the ports (`wg show`); a routed subnet on wg0 and no route on wg1 with routes off; a dial-out node on wg1; handshakes on both, IPv6 on wg1; no preshared key at `-vvv --diff`. Key rotation: new keys on both interfaces, the peers take them in the same run and answer again, and a rerun keeps them |
| `absent` | One node per backend: absent removes the link, the files and the service and keeps the key; a rerun changes nothing; `wireguard_remove_key` removes the key; networkd still runs |
| `failure` | A newline in the interface name, an address, an endpoint or a key; a bad CIDR; a duplicate address; an unknown inventory peer; a peer that failed before publishing its key; a peer outside the play. Each fails naming the input, nothing changes, and the tunnel still answers |
| `check` | Fresh hosts with empty APT lists: check mode with `--diff` does not fail, reports the package and the changes, and writes nothing (no package, key, file, link or enabled service) |

`tests/validate.test.sh` feeds a good input and several bad ones (trailing and embedded newlines included) for every option. The containers are privileged, share the runner kernel's WireGuard and run udev for systemd-networkd.

## 🚢 Releases

Once CI passes on `main`, [semantic-release](https://github.com/semantic-release/semantic-release) cuts the version from [Conventional Commits](https://www.conventionalcommits.org/): `fix:` releases a patch, `feat:` a minor, a `!` or `BREAKING CHANGE:` footer a major. A squash merge lands the pull request title (checked in CI), a merge commit lands each branch commit, so both must follow the convention. Each release gets a bare semver tag (`1.2.3`) and GitHub release notes; Ansible Galaxy imports the new tag from the repository. [Renovate](https://docs.renovatebot.com/) keeps the tooling and the pinned GitHub Actions up to date.

## 📦 Dependencies

- ✅ **Ansible Core Modules** (built-in); no collection
- ✅ **OS package** `wireguard-tools`

## 👥 Authors & Contributors

**Cédric Farinazzo** ([@cedricfarinazzo](https://github.com/cedricfarinazzo)) - *Author and Maintainer*

## 📄 License

MIT, see [LICENSE](LICENSE).
