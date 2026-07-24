# `network/yggdrasil-private`

Inventory-driven private Yggdrasil mesh.

## Purpose

Builds the private Ygg overlay from repo inventory and applies the repo's
overlay firewall policy.

## Main Effects

- enables Yggdrasil only on hosts with matching node data
- derives peer URIs from `config/canonical/networks.json`
- pins peer public keys in URIs when enrolled
- populates `AllowedPublicKeys`
- emits overlay host aliases when addresses are known
- manages overlay and listener firewall behavior

## Inventory Inputs

- `config/canonical/networks.json`
- `inventory/private-yggdrasil-identities.nix`

## Important Notes

- peer public keys live in inventory, not in host-local config
- strict peer-only contact requires enrolled peer `address` and `publicKey`
- service filtering and peering trust are separate concerns

## See Also

- [`docs/repo-ops/private-overlay/README.md`](/home/ash/flake/docs/repo-ops/private-overlay/README.md)
- [`docs/cluster-ops/bootstrap/enrollment/bootstrap-host.md`](/home/ash/flake/docs/cluster-ops/bootstrap/enrollment/bootstrap-host.md)
