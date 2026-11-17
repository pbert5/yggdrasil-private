# `network/yggdrasil-private`

Inventory-driven private Yggdrasil mesh.

For runtime convergence, set `site.networks.privateYggdrasil.networkManager`
with `enable = true`, a Network Manager package, and a provider socket. In
this mode committed private peer lists are not selected; accepted,
generation-bound desired peers arrive through the provider socket. The public
sidecar/bootstrap transport, persistent keys, key pinning, and firewall
separation remain intact.

## Inbound peer admission

A configured listener requires at least one valid 32-byte hexadecimal public
key in `AllowedPublicKeys`. The module derives this list from static peer keys
(or the local router key when configured), guest keys, and
`extraAllowedPublicKeys`. With dynamic peers enabled, committed peer lists are
not selected, so explicitly configure inbound keys through
`extraAllowedPublicKeys` or the applicable router/guest inventory. Dynamic
reconciliation controls outbound peers; it does not grant or revoke inbound
authorization. Removing a desired dynamic peer alone therefore does not stop
that peer reconnecting inbound. Update the static inventory and deploy the
configuration, restarting Yggdrasil to terminate existing links and apply the
new policy. To revoke a peer completely, also remove it from static outbound
peers and dynamic desired state, as applicable; the inbound list does not block
outbound connections. Removing the last key also requires disabling the
listener or providing another authorized key. Outbound-only operation needs no
inbound keys.

Private multicast discovery is rejected: Yggdrasil multicast links bypass
`AllowedPublicKeys`. The inbound list limits direct peers, not which
nodes can route traffic through admitted peers; service access requires the
separate overlay firewall policy.

`transport.localRouter` directly peers this daemon with the local router. If
that router also peers with public Yggdrasil nodes, the daemon joins the same
routed mesh: the sidecar's `IfName = "none"`, local socket, and peer allowlist
do not make this a private network. The inbound list only restricts direct
connections; public nodes may reach this daemon through the sidecar, subject to
the host firewall. Therefore `localRouter` is rejected by default. Set
`transport.localRouter.privateMesh = true` only after independently verifying
that router and all its reachable peers are isolated from the public mesh; this
declaration does not verify the remote topology. To migrate a public sidecar
setup, use a distinct public underlay interface and pinned private-to-private
connections without directly peering the private daemons with a public router.
The pinned Yggdrasil 0.5.13 daemon rejects outbound peer addresses in
`200::/7`, so a direct peer URI over the public Yggdrasil IPv6 underlay does not
work. An isolated test establishes a pinned TLS session through a local-only
TCP relay to the remote underlay address. This module does not configure that
relay or protect its route; a deployment must arrange both separately and
ensure the underlay route cannot loop through the private interface.
The module cannot prove that arbitrary static peer URIs or dynamic desired
peers belong to an isolated mesh; their operator must enforce that boundary too.

The optional `tests/isolated-underlay.sh` check requires unprivileged user and
network namespaces, TUN, `ip`, `jq`, and `socat`. Set `YGG` to the pinned
Yggdrasil package's `bin` directory and `SOCAT` to the socat executable. It
uses only isolated namespaces and verifies both the direct-address rejection
and a pinned private session over a loopback relay and simulated public underlay.

## Purpose

Builds the private Ygg overlay from repo inventory and applies the repo's
overlay firewall policy.

## Main Effects

- enables Yggdrasil only on hosts with matching node data
- derives peer URIs from `config/networks.json`
- pins peer public keys in URIs when enrolled
- populates `AllowedPublicKeys`
- emits overlay host aliases when addresses are known
- manages overlay and listener firewall behavior

## Inventory Inputs

- A `site.networks.privateYggdrasil` attrset passed to the module.
- A `hostName` module argument.
- A `hostInventory` module argument with selected dendrites.

In `flake-devbox`, those values are derived from `config/networks.json` and
normalized inventory. Standalone consumers can pass the same shape directly via
`specialArgs`.

## Standalone Flake

This directory is also an independently usable flake:

```bash
nix flake show
nix flake check
```

Exports:

- `nixosModules.default`
- `nixosModules.yggdrasil-private`
- `checks.<system>.eval`
- `templates.default`

## Important Notes

- peer public keys live in inventory, not in host-local config
- strict peer-only contact requires enrolled peer `address` and `publicKey`
- service filtering and peering trust are separate concerns

## See Also

- `docs/repo-ops/private-overlay/README.md` in the parent flake.
- `docs/cluster-ops/bootstrap/enrollment/bootstrap-host.md` in the parent flake.
