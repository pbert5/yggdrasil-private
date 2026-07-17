{
  name = "network/yggdrasil-private";
  kind = "sub-dendrite";
  maturity = "stable";
  provides = [
    "private-yggdrasil-mesh"
    "inventory-driven-overlay"
  ];
  requires = [ "network" ];
  conflicts = [ ];
  cheatsheets.fileRegex = "^cheats/.*\\.cheat$";
  sleepSensitiveServices = [ "yggdrasil" ];
  identityRequirements = [
    {
      service = "yggdrasil";
      generator = "yggdrasil";
      sourceLedger = "state/identity-services/yggdrasil.nix";
      custody = "host-local-generated";
    }
  ];
}
