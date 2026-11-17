{
  nixpkgs,
  pkgs,
  system,
  module,
}:
let
  lib = pkgs.lib;
  key = builtins.concatStringsSep "" (builtins.genList (_: "a") 64);
  mkHost =
    {
      listen ? false,
      keys ? [ ],
      multicast ? [ ],
      dynamic ? false,
      peers ? [ ],
      router ? null,
    }:
    (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        module
        {
          _module.args = {
            hostName = "alpha";
            hostInventory = { };
            site.networks.privateYggdrasil = {
              firewall.enforce = false;
              transport = lib.optionalAttrs (router != null) { localRouter = router; };
              networkManager = {
                enable = dynamic;
                package = pkgs.hello;
              };
              nodes.alpha = {
                inherit listen peers;
                extraAllowedPublicKeys = keys;
                multicastInterfaces = multicast;
              };
              nodes.beta = {
                publicKey = key;
                endpointHost = "[200:1234::1]";
              };
            };
            site.networks.publicYggdrasilPeering.nodes.alpha.publicKey = key;
          };
          boot.isContainer = true;
          fileSystems."/" = {
            device = "none";
            fsType = "tmpfs";
          };
          system.stateVersion = "26.05";
        }
      ];
    }).config;
  valid = config: builtins.all (a: a.assertion) config.assertions;
  outbound = mkHost { };
  empty = mkHost { listen = true; };
  configured = mkHost {
    listen = true;
    keys = [ key ];
  };
  staticPeer = mkHost {
    listen = true;
    peers = [ "beta" ];
  };
  dynamicEmpty = mkHost {
    listen = true;
    dynamic = true;
    peers = [ "beta" ];
  };
  dynamicConfigured = mkHost {
    listen = true;
    dynamic = true;
    keys = [ key ];
  };
  malformed = mkHost {
    listen = true;
    keys = [ "" ];
  };
  multicast = mkHost {
    multicast = [
      {
        Regex = ".*";
        Beacon = true;
        Listen = true;
      }
    ];
  };
  publicRouter = mkHost {
    router = {
      uri = "unix:///run/public.sock";
    };
  };
  privateRouter = mkHost {
    router = {
      uri = "unix:///run/private.sock";
      privateMesh = true;
    };
  };
in
assert valid outbound;
assert !(valid empty);
assert valid configured;
assert valid staticPeer;
assert staticPeer.services.yggdrasil.settings.Peers == [ "tls://[200:1234::1]:14742?key=${key}" ];
assert !(valid dynamicEmpty);
assert valid dynamicConfigured;
assert dynamicConfigured.services.yggdrasil.settings.AllowedPublicKeys == [ key ];
assert dynamicConfigured.services.yggdrasil.settings.Peers == [ ];
assert !(valid malformed);
assert !(valid multicast);
assert !(valid publicRouter);
assert valid privateRouter;
pkgs.runCommand "private-admission-check" { } ''touch "$out"''
