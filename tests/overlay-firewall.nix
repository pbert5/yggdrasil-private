{ pkgs, module }:
pkgs.testers.runNixOSTest {
  name = "private-ygg-overlay-firewall";
  nodes = {
    server = { ... }: {
      imports = [ module ];
      _module.args = {
        hostName = "server";
        hostInventory = { };
        site.networks.privateYggdrasil = {
          transport = {
            interface = "eth2";
            openFirewall = true;
          };
          firewall.overlay = {
            restrictToPeerSources = true;
            allowedTCPPorts = [ 18080 ];
            allowedUDPPorts = [ 18081 ];
            extraAllowedSourceAddresses = [ "200:1111::2" ];
          };
          nodes.server = {
            ifName = "eth1";
            listen = true;
            extraAllowedPublicKeys = [ "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ];
          };
        };
      };
      systemd.services.yggdrasil.enable = false;
      virtualisation.vlans = [
        1
        2
      ];
      networking.interfaces.eth1.ipv6.addresses = [
        {
          address = "200:1111::1";
          prefixLength = 64;
        }
      ];
      networking.interfaces.eth2.ipv6.addresses = [
        {
          address = "200:2222::1";
          prefixLength = 64;
        }
      ];
      networking.firewall.allowedTCPPorts = [ 18082 ];
      networking.firewall.allowedUDPPorts = [ 18082 ];
      environment.systemPackages = [ pkgs.socat ];
    };
    empty = { ... }: {
      imports = [ module ];
      _module.args = {
        hostName = "empty";
        hostInventory = { };
        site.networks.privateYggdrasil = {
          firewall.overlay = {
            restrictToPeerSources = true;
            extraAllowedSourceAddresses = [ "200:1111::2" ];
          };
          nodes.empty = {
            ifName = "eth1";
          };
        };
      };
      systemd.services.yggdrasil.enable = false;
      virtualisation.vlans = [ 1 ];
      networking.interfaces.eth1.ipv6.addresses = [
        {
          address = "200:1111::4";
          prefixLength = 64;
        }
      ];
      networking.firewall.allowedTCPPorts = [ 18082 ];
      environment.systemPackages = [ pkgs.socat ];
    };
    noSource = { ... }: {
      imports = [ module ];
      _module.args = {
        hostName = "noSource";
        hostInventory = { };
        site.networks.privateYggdrasil = {
          firewall.overlay = {
            restrictToPeerSources = true;
            allowedTCPPorts = [ 18082 ];
          };
          nodes.noSource.ifName = "eth1";
        };
      };
      systemd.services.yggdrasil.enable = false;
      virtualisation.vlans = [ 1 ];
      networking.interfaces.eth1.ipv6.addresses = [
        {
          address = "200:1111::5";
          prefixLength = 64;
        }
      ];
      environment.systemPackages = [ pkgs.socat ];
    };
    client = { ... }: {
      systemd.services.yggdrasil.enable = false;
      virtualisation.vlans = [
        1
        2
      ];
      networking.firewall.enable = false;
      networking.interfaces.eth1.ipv6.addresses = [
        {
          address = "200:1111::2";
          prefixLength = 64;
        }
        {
          address = "200:1111::3";
          prefixLength = 64;
        }
      ];
      networking.interfaces.eth2.ipv6.addresses = [
        {
          address = "200:2222::2";
          prefixLength = 64;
        }
      ];
      environment.systemPackages = [ pkgs.socat ];
    };
  };
  testScript = ''
    start_all()
    for machine in (server, empty, noSource, client):
        machine.wait_for_unit("multi-user.target")
    for machine in (server, empty, noSource):
        machine.wait_for_unit("firewall.service")
    server.succeed("socat TCP6-LISTEN:18080,reuseaddr,fork EXEC:cat >/dev/null 2>&1 & socat UDP6-RECVFROM:18081,reuseaddr,fork EXEC:cat >/dev/null 2>&1 & socat TCP6-LISTEN:18082,reuseaddr,fork EXEC:cat >/dev/null 2>&1 & socat UDP6-RECVFROM:18082,reuseaddr,fork EXEC:cat >/dev/null 2>&1 & socat TCP6-LISTEN:14742,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    empty.succeed("socat TCP6-LISTEN:18082,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    noSource.succeed("socat TCP6-LISTEN:18082,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    client.succeed("socat TCP6-LISTEN:18083,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    server.wait_for_open_port(18080)
    empty.wait_for_open_port(18082)
    noSource.wait_for_open_port(18082)
    server.wait_for_open_port(18082)
    server.wait_for_open_port(14742)
    server.wait_until_succeeds("ss -uln | grep -q :18081")
    server.wait_until_succeeds("ss -uln | grep -q :18082")
    client.wait_for_open_port(18083)
    def tcp(source, destination, port):
        return f"echo test | timeout 3 socat - TCP6:[{destination}]:{port},bind=[{source}] | grep -q test"
    def udp(source, destination, port):
        return f"echo test | timeout 3 socat -T1 - UDP6:[{destination}]:{port},bind=[{source}] | grep -q test"
    client.succeed(tcp("200:1111::2", "200:1111::1", 18080))
    client.fail(tcp("200:1111::3", "200:1111::1", 18080))
    client.succeed(udp("200:1111::2", "200:1111::1", 18081))
    client.fail(udp("200:1111::3", "200:1111::1", 18081))
    client.fail(tcp("200:1111::2", "200:1111::1", 18082))
    client.fail(udp("200:1111::2", "200:1111::1", 18082))
    client.fail(tcp("200:1111::2", "200:1111::4", 18082))
    client.fail(tcp("200:1111::2", "200:1111::5", 18082))
    client.succeed(tcp("200:2222::2", "200:2222::1", 18082))
    client.succeed(tcp("200:2222::2", "200:2222::1", 14742))
    client.succeed("ping -6 -I 200:1111::3 -c 1 -W 3 200:1111::1")
    server.succeed(tcp("200:1111::1", "200:1111::2", 18083))
    server.succeed(tcp("200:1111::1", "200:1111::3", 18083))
  '';
}
