# CLAUDE.md — ansible-role-wireguard

Orientation for Claude Code sessions in this repository. `AGENTS.md` is a symlink to this file.

## Purpose

Public Ansible role `cedricfarinazzo.wireguard` (Ansible Galaxy): one WireGuard interface per role run, on systemd-networkd (`.netdev` + `.network`, default) or wg-quick (`/etc/wireguard/<if>.conf`, `wg-quick@<if>`). The private key is generated on the host and never read by Ansible; the public key and addresses are published as facts (`wireguard_public_key`, `wireguard_info`). Peers are explicit (`public_key`) or inventory hosts of the same play (`host`), whose key, endpoint and host prefixes come from their facts. Changes apply live with `wg syncconf`. Generic by design: no reference to any downstream project, host, user or network in code, defaults, docs or commit messages.

## Layout

- `defaults/main.yml` — every user-facing variable (`wireguard_*`), with its generic default.
- `vars/main.yml` — internal values (`__wireguard_*`): the anchored regexes, peer keys, file paths and modes, the resolved peers, the `wg syncconf` body, the wg-quick interface hash, the missing packages.
- `tasks/main.yml` — `validate.yml` (every input, before any change), then for `present`: `install.yml` (missing packages from `dpkg-query`; check mode reports them, installs nothing), `key.yml` (key directory, `wg genkey` once, modes, `wg pubkey`, facts), `peers.yml` (every inventory peer has published a key and agrees on `wireguard_generate_psk`), `psk.yml` (generated preshared keys: made once by the pair's first host, slurped by delegation, copied to the second), `networkd.yml` or `wg_quick.yml` (files, service, live apply through `sync.yml`); `absent.yml` for `absent`.
- `templates/` — `wireguard.netdev.j2`, `wireguard.network.j2`, `wg-quick.conf.j2`.
- `meta/main.yml` — Galaxy metadata; `platforms` lists exactly what CI tests.
- `molecule/shared/` — `collections.yml` (the docker driver), `prepare.yml` (tools, udev started), `converge.yml`, `destroy.yml` (5 min timeout, retried), `run.sh` and `recap.yml` (a rerun from the control node, its recap checked; a scenario's own `converge.yml` wins), `handshake.yml` (pings through an interface, a handshake per peer), `mesh_verify.yml` (the mesh, key modes, the key in no rendered file), `facts.yml` (facts against `wg show`), `peer_change.yml` (a peer removed and added back, the kept session never reset).
- `molecule/default/` — three-node mesh on systemd-networkd, IPv4 and IPv6 in the tunnel; check mode, idempotence, reruns, no key in `-vvv --diff`, facts.
- `molecule/wg-quick/` — the same mesh on wg-quick, then `peer_change.yml`.
- `molecule/peers/` — `peer_change.yml` on systemd-networkd.
- `molecule/hub-spoke/` — a hub and two dial-out spokes; ENOKEY spoke to spoke, a spoofed source dropped, then spoke to spoke through a forwarding hub.
- `molecule/options/` — two interfaces per node (wg0 networkd, wg1 wg-quick), MTU, fwmark, keepalive, preshared key, routes on and off, a dial-out node, key rotation.
- `molecule/psk/` — three-node mesh with generated preshared keys: same key per pair on both sides, handshakes, rerun keeps and never prints them, a disagreeing host refused.
- `molecule/absent/` — one node per backend: absent, rerun, key removed on request.
- `molecule/failure/` — bad inputs through real runs, nothing changed.
- `molecule/check/` — fresh hosts with empty APT lists: check mode writes nothing.
- `tests/validate.test.sh` — good and bad inputs against `tasks/validate.yml` on localhost, with two more inventory hosts.
- `run-tests.sh` / `Makefile` — local Molecule entry points; several distros or `all` run in parallel, one log each in `.molecule-logs/`.
- `requirements.yml` (none at runtime), `requirements-dev.txt` (controller tooling, exact pins), `package.json`, `bun.lock`, `.releaserc.json` (semantic-release only).
- `.github/workflows/` — `ci.yml` (lint, Galaxy description length, shellcheck, input tests, every scenario on every distribution), `pr-title.yml`, `release.yml`.
- `renovate.json` — dependency updates.

## Conventions

- **Conventional Commits** (`conventionalcommits` preset). `feat:` → minor, `fix:` / `perf:` → patch, `!` or `BREAKING CHANGE:` → major; `docs:` / `ci:` / `chore:` / `test:` / `refactor:` / `build:` release nothing. A squash merge lands the **PR title** (`pr-title.yml` checks it).
- **Breaking = a consumer must act:** dropping a platform, renaming or removing a variable or peer key, changing a default that changes the rendered files, their paths or the key location.
- **Tags are bare semver** (`1.2.3`), notes in GitHub Releases; no `CHANGELOG.md`.
- **No ruleset or branch protection on `main`:** a ruleset blocks semantic-release. Changes still go through a PR with green CI.
- **Variables:** every user-facing variable starts with `wireguard_`, is defined in `defaults/main.yml`, asserted in `tasks/validate.yml` (with a case in `tests/validate.test.sh`) and documented in `README.md` in the same PR; a new peer key also goes in `__wireguard_peer_keys` and `__wireguard_peers_resolved`. Internal values start with `__wireguard_`.
- **Every input checked before any change.** Every regex ends in `\Z`, never `$`, lives in `vars/main.yml` and its classes hold no control character; bad cases feed trailing and embedded newlines.
- **The private key never leaves the host:** generated by `wg genkey` under `umask 077`, never slurped, templated or registered; `wg syncconf` gets it inside a shell pipe from the file. networkd reads it by `PrivateKeyFile=` (root:systemd-network 0640), wg-quick by `PostUp = wg set %i private-key` (root 0600). `mesh_verify.yml` greps every rendered file for it, the `default` side effect greps `-vvv --diff`.
- **Preshared keys never printed:** with `wireguard_generate_psk` or one in any peer, every task holding peers is `no_log: "{{ __wireguard_secret }}"`; `options` greps `-vvv --diff`.
- **Live apply, no needless restart:** a changed `.netdev` on a running link, or a wg-quick peer/port: `wg syncconf` only (sessions of unchanged peers kept; `peer_change.yml` proves it by handshake time and transfer counters), then `ip route replace`/`del` for the changed `allowed_ips` (`sync.yml`; never a `proto kernel` route, never a `/0`). `networkctl reload` only for a new link or a changed `.network` (then `reconfigure <if>`). wg-quick addresses, MTU, `Table` or key path (`# iface <sha1>` line): `wg-quick@<if>` restarted, the interface recreated.
- **The key directory is backend-independent** (root:systemd-network 0750): two interfaces on different backends never flip it.
- **Examples never copy a real deployment:** made-up names, documentation and ULA addresses.
- **GitHub Actions pinned by full commit SHA**, tag in a trailing comment. Exact pins for tooling; `renovate.json` identical in the sibling roles: change them together.
- **License:** MIT.

## Supported platforms

`meta/main.yml` `platforms`, the CI matrix, the `README.md` table, `run-tests.sh --help` and the `Makefile` list the same set.

## How releases work

1. A PR is squash-merged into `main` with a Conventional Commit title.
2. When `ci.yml` passes on the push to `main`, `release.yml` runs `bunx semantic-release`: tag, GitHub Release, comments on released PRs.
3. Ansible Galaxy imports each new tag by itself.

## Commands

- Lint: `source .venv/bin/activate && yamllint . && ansible-lint && shellcheck run-tests.sh tests/*.sh molecule/shared/*.sh`
- Input tests: `tests/validate.test.sh`
- Molecule: `./run-tests.sh debian13`, `./run-tests.sh -s <scenario> debian13`, `./run-tests.sh -s <scenario> all`

## Gotchas

- `wg syncconf` without a `PrivateKey` line removes the key, without `ListenPort` picks a random port: `sync.yml` feeds both, the key from its file inside the pipe.
- systemd-networkd 255 (Ubuntu 24.04) ignores a changed `.netdev` on `networkctl reload`; 257+ (Debian 13) replaces every peer, resetting all sessions (`peers` went red on handshake time 0): peers go through `wg syncconf` on every version, no reload for a `.netdev` change on a running link; MTU sits in the `.network` (`[Link] MTUBytes=`) for `networkctl reconfigure`.
- `wg syncconf` never touches routes, and neither backend re-reads `allowed_ips` for routes before its next start: `sync.yml` adds and deletes them.
- A free-form `shell:` block with an apostrophe, even in a comment, fails with 'unbalanced jinja2 block or quotes': long scripts use `cmd:`.
- `-e name=true` passes the string `"true"`, which `is boolean` refuses: tests pass booleans as JSON (`-e '{"name": true}'`).
- networkd keeps a link `pending` until udev initialized it; a container starts no udevd: `molecule/shared/prepare.yml` installs `udev` and starts `systemd-udevd`.
- `networkctl reload` never deletes a device whose `.netdev` is gone: `absent.yml` runs `ip link delete`.
- apt under `--check` does not refresh its lists: on a fresh host an install would fail. `install.yml` reads `dpkg-query` first; check mode reports the missing packages and skips every task that needs `wg`.
- `wg show <if> dump` prints the private key on its first line: tests read `tail -n +2` and `wg show <if> public-key`.
- An inventory peer's key is a fact set in the same play: a peer that failed, sits in a later `serial` batch or is out of `--limit` has none; `validate.yml` refuses a peer outside the play, `peers.yml` one with no key.
- Role defaults are not in `hostvars` of another host: a setting a peer must share (`generate_psk`) is published in `wireguard_info` and compared there.
- `molecule/shared/converge.yml` loads the role by `../../../ansible-role-wireguard`: a worktree under another folder name tests the main checkout; copy it to a folder of that name to run Molecule.
- Docker can take over 60 s to remove a systemd container: every scenario uses `molecule/shared/destroy.yml` (`timeout: 300`, retried).

## Self Improvement Loop

Keep `CLAUDE.md` and `README.md` accurate, in the same PR as the change. Update when a variable, platform, file or convention changes, or a trap costs a debugging round (one Gotchas line: symptom, cause, fix). New fact replaces the old clause; never append a changelog.
