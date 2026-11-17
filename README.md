# `network/yggdrasil-private`

Inventory-driven private Yggdrasil mesh.

For runtime convergence, set `site.networks.privateYggdrasil.networkManager`
with `enable = true`, a Network Manager package, and a provider socket. In
this mode committed private peer lists are not selected; accepted,
generation-bound desired peers arrive through the provider socket. The public
sidecar/bootstrap transport, persistent keys, key pinning, multicast discovery,
and firewall separation remain intact. Discovery never grants Arbor trust.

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

When `firewall.overlay.restrictToPeerSources` is enabled, new overlay service
connections must match both an approved source address and an entry in
`allowedTCPPorts` or `allowedUDPPorts`. Empty source or port lists permit no
new service connections. Globally opened ports do not bypass this policy on
the overlay interface; established/related traffic and IPv6 control traffic
remain available. The separate transport interface keeps its usual firewall
rules. This source-restricted mode currently requires the iptables backend.
