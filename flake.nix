{
  description = "Inventory-driven private Yggdrasil NixOS module";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
  inputs.arbor-network-manager.url = "github:pbert5/arbor-network-manager";

  outputs =
    {
      self,
      nixpkgs,
      arbor-network-manager,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      eachSystem =
        f:
        builtins.listToAttrs (
          map (system: {
            name = system;
            value = f system;
          }) systems
        );
      module = ./yggdrasil-private.nix;
    in
    {
      nixosModules.default = module;
      nixosModules.yggdrasil-private = module;

      checks = eachSystem (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          lib = pkgs.lib;
          site = {
            networks.privateYggdrasil = {
              transport = {
                scheme = "tls";
                interface = "eth0";
                port = 14742;
                openFirewall = true;
              };
              firewall = {
                enforce = true;
                checkReversePath = true;
                transport.openListener = true;
                overlay.allowedTCPPorts = [ 18080 ];
                overlay.restrictToPeerSources = true;
              };
              defaults = {
                ifName = "ygg0";
                multicastInterfaces = [ ];
                nodeInfoPrivacy = true;
                openMulticastPort = false;
                persistentKeys = true;
              };
              nodes = {
                alpha = {
                  address = "200:1111:2222:3333::1";
                  endpointHost = "alpha.example.test";
                  publicKey = "alpha-public-key";
                  listen = true;
                  peers = [ "beta" ];
                };
                beta = {
                  address = "200:1111:2222:3333::2";
                  endpointHost = "beta.example.test";
                  publicKey = "beta-public-key";
                  listen = false;
                  peers = [ "alpha" ];
                };
              };
            };
          };
          eval = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              module
              {
                _module.args = {
                  inherit site;
                  hostName = "alpha";
                  hostInventory.dendrites = [ "network/yggdrasil-private" ];
                  networkManagerPackage = arbor-network-manager.packages.${system}.default;
                };
                system.stateVersion = "26.05";
              }
            ];
          };
          dynamicEval = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              module
              {
                _module.args = {
                  site = lib.recursiveUpdate site {
                    networks.privateYggdrasil.networkManager = {
                      enable = true;
                      package = arbor-network-manager.packages.${system}.default;
                    };
                  };
                  hostName = "alpha";
                  hostInventory.dendrites = [ "network/yggdrasil-private" ];
                };
                system.stateVersion = "26.05";
              }
            ];
          };
        in
        {
          admission = import ./admission-check.nix {
            inherit
              nixpkgs
              pkgs
              system
              module
              ;
          };
          eval = pkgs.runCommand "yggdrasil-private-eval" { } ''
            test ${lib.escapeShellArg (builtins.toJSON eval.config.services.yggdrasil.enable)} = true
            test ${lib.escapeShellArg (builtins.elemAt eval.config.services.yggdrasil.settings.AllowedPublicKeys 0)} = beta-public-key
            test ${lib.escapeShellArg (builtins.toJSON dynamicEval.config.systemd.services.yggdrasil-network-provider.enable)} = true
            touch "$out"
          '';
        }
      );

      templates.default = {
        path = ./.;
        description = "Private Yggdrasil dendrite and NixOS module";
      };
    };
}
