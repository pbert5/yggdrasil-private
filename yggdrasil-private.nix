{
  config,
  hostName,
  hostInventory,
  lib,
  pkgs,
  site,
  ...
}:
let
  privateYgg = lib.attrByPath [ "networks" "privateYggdrasil" ] { } site;
  transport = privateYgg.transport or { };
  firewallDefaults = privateYgg.firewall or { };
  defaults = privateYgg.defaults or { };
  nodes = privateYgg.nodes or { };
  hostNode = nodes.${hostName} or null;
  networkManager = privateYgg.networkManager or { };
  dynamicPeers = networkManager.enable or false;
  networkManagerPackage = networkManager.package or null;
  networkManagerSocket = networkManager.socket or "/run/arbor/ygg-provider.sock";
  yggControlCommand = networkManager.controlCommand or "yggdrasilctl";

  defaultScheme = transport.scheme or "tls";
  defaultPort = transport.port or 14742;
  localRouter = transport.localRouter or null;
  localRouterPeerGroup =
    if localRouter == null then null else localRouter.peerGroup or "yggdrasil-peering";
  firewallInterface = transport.interface or null;
  defaultIfName = defaults.ifName or "ygg0";
  defaultMulticastInterfaces = defaults.multicastInterfaces or [ ];
  defaultMulticastFirewallInterfaces = defaults.multicastFirewallInterfaces or [ ];
  defaultAllowClusterMulticastPeers = defaults.allowClusterMulticastPeers or false;
  defaultNodeInfoPrivacy = defaults.nodeInfoPrivacy or true;
  defaultPersistentKeys = defaults.persistentKeys or true;
  defaultOpenMulticastPort = defaults.openMulticastPort or false;
  hostDendrites = hostInventory.dendrites or [ ];
  hostFirewall =
    if hostNode == null then
      firewallDefaults
    else
      lib.recursiveUpdate firewallDefaults (hostNode.firewall or { });
  firewallEnforce = hostFirewall.enforce or true;
  firewallOverlay = hostFirewall.overlay or { };
  transportFirewall = hostFirewall.transport or { };
  openListenerFirewall = transportFirewall.openListener or transport.openFirewall or false;
  firewallCheckReversePath = hostFirewall.checkReversePath or true;

  peerHosts = if hostNode == null || dynamicPeers then [ ] else hostNode.peers or [ ];
  localRouterNetwork =
    if localRouter == null then null else localRouter.network or "publicYggdrasilPeering";
  localRouterNode =
    if localRouterNetwork == null then
      { }
    else
      lib.attrByPath [ "networks" localRouterNetwork "nodes" hostName ] { } site;
  localRouterPublicKey = localRouterNode.publicKey or null;
  localRouterUri =
    if localRouter == null then
      null
    else
      let
        scheme = localRouter.scheme or defaultScheme;
        host = localRouter.host or "127.0.0.1";
        port = localRouter.port or 14743;
        baseUri = localRouter.uri or "${scheme}://${host}:${toString port}";
        querySeparator = if lib.hasInfix "?" baseUri then "&" else "?";
        keySuffix = lib.optionalString (
          localRouterPublicKey != null && !(lib.hasPrefix "unix://" baseUri)
        ) "${querySeparator}key=${localRouterPublicKey}";
      in
      "${baseUri}${keySuffix}";

  peerNode = peerHost: nodes.${peerHost} or { };

  peerUri =
    peerHost:
    let
      peer = peerNode peerHost;
      peerScheme = peer.scheme or defaultScheme;
      peerPort = peer.port or defaultPort;
      peerHostName = peer.endpointHost or peerHost;
      peerKey = peer.publicKey or null;
      peerKeySuffix = lib.optionalString (peerKey != null) "?key=${peerKey}";
    in
    peer.uri or "${peerScheme}://${peerHostName}:${toString peerPort}${peerKeySuffix}";

  peerKeys = lib.filter (key: key != null) (
    builtins.map (peerHost: (peerNode peerHost).publicKey or null) peerHosts
  );
  clusterMulticastPeerKeys = lib.filter (key: key != null) (
    lib.mapAttrsToList (
      nodeName: node: if nodeName == hostName then null else node.publicKey or null
    ) nodes
  );
  peerAddresses = lib.filter (address: address != null) (
    builtins.map (peerHost: (peerNode peerHost).address or null) peerHosts
  );
  missingPeerAddresses = builtins.filter (
    peerHost: ((peerNode peerHost).address or null) == null
  ) peerHosts;
  missingPeerPublicKeys = builtins.filter (
    peerHost: ((peerNode peerHost).publicKey or null) == null
  ) peerHosts;
  guestAccess = lib.attrByPath [ "externalIncomingAccess" "yggdrasil" "byHost" hostName ] { } site;
  guestPeerKeys = guestAccess.publicKeys or [ ];
  guestPeerAddresses = guestAccess.sourceAddresses or [ ];

  hostListenScheme =
    if hostNode == null then defaultScheme else hostNode.listenScheme or defaultScheme;
  hostListenPort = if hostNode == null then defaultPort else hostNode.listenPort or defaultPort;
  hostListenHost = if hostNode == null then "[::]" else hostNode.listenHost or "[::]";
  hostIfName = if hostNode == null then defaultIfName else hostNode.ifName or defaultIfName;
  hostMulticastInterfaces =
    if hostNode == null then
      defaultMulticastInterfaces
    else
      hostNode.multicastInterfaces or defaultMulticastInterfaces;
  hostMulticastFirewallInterfaces =
    if hostNode == null then
      defaultMulticastFirewallInterfaces
    else
      hostNode.multicastFirewallInterfaces or defaultMulticastFirewallInterfaces;
  hostAllowClusterMulticastPeers =
    if hostNode == null then
      defaultAllowClusterMulticastPeers
    else
      hostNode.allowClusterMulticastPeers or defaultAllowClusterMulticastPeers;
  hostMulticastPorts = lib.unique (
    builtins.filter (port: builtins.isInt port && port > 0) (
      builtins.map (entry: entry.Port or 0) hostMulticastInterfaces
    )
  );
  hostMulticastEnabled = hostMulticastInterfaces != [ ];
  hostNodeInfoPrivacy =
    if hostNode == null then
      defaultNodeInfoPrivacy
    else
      hostNode.nodeInfoPrivacy or defaultNodeInfoPrivacy;
  hostPersistentKeys =
    if hostNode == null then
      defaultPersistentKeys
    else
      hostNode.persistentKeys or defaultPersistentKeys;
  hostOpenMulticastPort =
    if hostNode == null then
      defaultOpenMulticastPort
    else
      hostNode.openMulticastPort or defaultOpenMulticastPort;
  hostListenEnabled = if hostNode == null then false else hostNode.listen or false;
  hostAllowlist = lib.unique (
    (
      if localRouter == null then
        peerKeys
      else
        lib.optional (localRouterPublicKey != null) localRouterPublicKey
    )
    ++ lib.optionals hostAllowClusterMulticastPeers clusterMulticastPeerKeys
    ++ guestPeerKeys
    ++ (if hostNode == null then [ ] else hostNode.extraAllowedPublicKeys or [ ])
  );
  hostOverlayAllowedTCPPorts = firewallOverlay.allowedTCPPorts or [ ];
  hostOverlayAllowedUDPPorts = firewallOverlay.allowedUDPPorts or [ ];
  hostOverlayRestrictToPeerSources = firewallOverlay.restrictToPeerSources or false;
  hostOverlayExtraAllowedSourceAddresses = firewallOverlay.extraAllowedSourceAddresses or [ ];
  hostOverlayAllowedSourceAddresses = lib.unique (
    peerAddresses ++ guestPeerAddresses ++ hostOverlayExtraAllowedSourceAddresses
  );
  firewallBackend = config.networking.firewall.backend or "iptables";

  listenerProtocol =
    {
      tcp = "tcp";
      tls = "tcp";
      ws = "tcp";
      wss = "tcp";
      quic = "udp";
    }
    .${hostListenScheme} or null;

  hostHasOverlayInterface = hostNode != null && hostIfName != "none";
  hostShouldOpenListenerFirewall =
    firewallEnforce
    && hostListenEnabled
    && openListenerFirewall
    && firewallInterface != null
    && listenerProtocol != null;
  hostTrustedInterfaces = config.networking.firewall.trustedInterfaces or [ ];

  yggFirewallInterfaces = lib.optionalAttrs (hostHasOverlayInterface && firewallEnforce) {
    "${hostIfName}" = {
      allowedTCPPorts = hostOverlayAllowedTCPPorts;
      allowedUDPPorts = hostOverlayAllowedUDPPorts;
    };
  };

  transportFirewallInterfaces = lib.optionalAttrs hostShouldOpenListenerFirewall {
    "${firewallInterface}" =
      if listenerProtocol == "udp" then
        {
          allowedUDPPorts = [ hostListenPort ];
        }
      else
        {
          allowedTCPPorts = [ hostListenPort ];
        };
  };

  multicastFirewallInterfaces = lib.genAttrs hostMulticastFirewallInterfaces (_: {
    allowedTCPPorts = hostMulticastPorts;
    allowedUDPPorts = lib.optional hostMulticastEnabled 9001;
  });

  yggHostEntries = builtins.listToAttrs (
    lib.concatMap (
      nodeName:
      let
        node = nodes.${nodeName};
        address = node.address or null;
        aliases = lib.unique (
          [ "${nodeName}.ygg" ]
          ++ (node.aliases or [ ])
          ++ lib.optional (node.default or false) nodeName
          ++ (node.serviceAliases or [ ])
        );
      in
      lib.optional (address != null) {
        name = address;
        value = aliases;
      }
    ) (builtins.attrNames nodes)
  );

  yggPeerSourceFilterCommands =
    if
      !(
        hostHasOverlayInterface
        && firewallEnforce
        && hostOverlayRestrictToPeerSources
        && firewallBackend == "iptables"
      )
    then
      ""
    else
      let
        acceptRule = sourceAddress: ''
          ip6tables -w -I nixos-fw 1 -i ${lib.escapeShellArg hostIfName} -s ${lib.escapeShellArg sourceAddress} -j nixos-fw-accept
        '';
        dropRule = ''
          ip6tables -w -I nixos-fw 1 -i ${lib.escapeShellArg hostIfName} -j DROP
        '';
      in
      dropRule + lib.concatMapStrings acceptRule hostOverlayAllowedSourceAddresses;

in
{
  assertions = lib.optionals (hostNode != null && config.services.yggdrasil.enable) [
    {
      assertion = localRouter == null || (localRouter.privateMesh or false);
      message = "Host '${hostName}' configures a local Yggdrasil router without declaring an isolated private mesh. Peer with private nodes over public Yggdrasil IPv6 instead, or set transport.localRouter.privateMesh = true only for an isolated router.";
    }
    {
      assertion = config.services.yggdrasil.settings.MulticastInterfaces == [ ];
      message = "Host '${hostName}' enables private Yggdrasil multicast discovery, which bypasses AllowedPublicKeys; disable multicast for private peer admission.";
    }
    {
      assertion = config.services.yggdrasil.settings.Listen == [ ] || (
        config.services.yggdrasil.settings.AllowedPublicKeys != [ ]
        && builtins.all (key: builtins.isString key && builtins.match "[0-9a-fA-F]{64}" key != null) config.services.yggdrasil.settings.AllowedPublicKeys
      );
      message = "Host '${hostName}' enables a private Yggdrasil listener without a nonempty list of valid inbound public keys.";
    }
  ] ++ lib.optionals (hostNode != null && firewallEnforce) (
    [
      {
        assertion = config.networking.firewall.enable;
        message = "Host '${hostName}' enables network/yggdrasil-private but disables networking.firewall.enable; Yggdrasil overlay traffic is routable and must be protected by the host firewall.";
      }
    ]
    ++ lib.optionals hostHasOverlayInterface [
      {
        assertion = !(builtins.elem hostIfName hostTrustedInterfaces);
        message = "Host '${hostName}' enables network/yggdrasil-private but trusts firewall interface '${hostIfName}', which would bypass overlay service filtering.";
      }
    ]
    ++ lib.optionals (localRouter != null) [
      {
        assertion = localRouterPublicKey != null;
        message = "Host '${hostName}' configures a local public Yggdrasil router but ${localRouterNetwork}.nodes.${hostName}.publicKey is missing.";
      }
    ]
    ++ lib.optionals (hostMulticastEnabled && firewallEnforce) [
      {
        assertion = hostMulticastFirewallInterfaces != [ ];
        message = "Host '${hostName}' enables private Yggdrasil multicast discovery without declaring multicastFirewallInterfaces.";
      }
      {
        assertion = hostMulticastPorts != [ ];
        message = "Host '${hostName}' enables private Yggdrasil multicast discovery without a fixed positive Port; interface-scoped firewall rules require a stable listener port.";
      }
    ]
    ++ lib.optionals hostShouldOpenListenerFirewall [
      {
        assertion = !(builtins.elem firewallInterface hostTrustedInterfaces);
        message = "Host '${hostName}' enables a private Yggdrasil listener on '${firewallInterface}' but also marks that interface as trusted, bypassing listener port filtering.";
      }
    ]
    ++ lib.optionals (hostHasOverlayInterface && hostOverlayRestrictToPeerSources) [
      {
        assertion = firewallBackend == "iptables";
        message = "Host '${hostName}' enables network/yggdrasil-private peer-source filtering on '${hostIfName}', but the current firewall backend '${firewallBackend}' is not yet supported for that mode.";
      }
      {
        assertion = missingPeerAddresses == [ ];
        message = "Host '${hostName}' enables network/yggdrasil-private peer-source filtering on '${hostIfName}' but peers are missing inventory.networks.privateYggdrasil.nodes.<peer>.address: ${lib.concatStringsSep ", " missingPeerAddresses}.";
      }
      {
        assertion = missingPeerPublicKeys == [ ];
        message = "Host '${hostName}' enables network/yggdrasil-private peer-source filtering on '${hostIfName}' but peers are missing inventory.networks.privateYggdrasil.nodes.<peer>.publicKey: ${lib.concatStringsSep ", " missingPeerPublicKeys}.";
      }
    ]
    ++ lib.optionals dynamicPeers [
      {
        assertion = networkManagerPackage != null;
        message = "Host '${hostName}' enables dynamic private Ygg peers but no Network Manager package was supplied.";
      }
    ]
  );

  services.yggdrasil = {
    enable = hostNode != null;
    openMulticastPort = hostOpenMulticastPort;
    persistentKeys = hostPersistentKeys;
    settings = lib.mkIf (hostNode != null) {
      AllowedPublicKeys = hostAllowlist;
      IfName = hostIfName;
      Listen = lib.optional hostListenEnabled "${hostListenScheme}://${hostListenHost}:${toString hostListenPort}";
      MulticastInterfaces = hostMulticastInterfaces;
      NodeInfoPrivacy = hostNodeInfoPrivacy;
      Peers = if localRouterUri == null then builtins.map peerUri peerHosts else [ localRouterUri ];
    };
  };

  systemd.services.yggdrasil = lib.mkIf (hostNode != null && localRouter != null) {
    after = [ "yggdrasil-public-peering.service" ];
    wants = [ "yggdrasil-public-peering.service" ];
    serviceConfig.SupplementaryGroups = [ localRouterPeerGroup ];
  };

  systemd.services.yggdrasil-network-provider = lib.mkIf (hostNode != null && dynamicPeers) {
    description = "Arbor Network Manager Yggdrasil provider";
    wantedBy = [ "multi-user.target" ];
    after = [ "yggdrasil.service" ];
    requires = [ "yggdrasil.service" ];
    serviceConfig = {
      ExecStart = lib.escapeShellArgs [
        "${networkManagerPackage}/bin/arbor-network-provider-ygg"
        "--socket" networkManagerSocket
        "--control-command" yggControlCommand
      ];
      RuntimeDirectory = "arbor";
      Restart = "on-failure";
      RestartSec = 2;
      NoNewPrivileges = true;
      PrivateTmp = true;
    };
  };

  systemd.services.yggdrasil-route-precedence = lib.mkIf hostHasOverlayInterface {
    description = "Keep Yggdrasil routes ahead of Tailscale exit-node routes";
    wantedBy = [ "multi-user.target" ];
    after = [
      "tailscaled.service"
      "yggdrasil.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStartPre = "-${lib.getExe' pkgs.iproute2 "ip"} -6 rule del priority 5260 to 200::/7 lookup main";
      ExecStart = "${lib.getExe' pkgs.iproute2 "ip"} -6 rule add priority 5260 to 200::/7 lookup main";
      ExecStop = "-${lib.getExe' pkgs.iproute2 "ip"} -6 rule del priority 5260 to 200::/7 lookup main";
    };
  };

  networking.firewall = lib.mkIf (hostNode != null && firewallEnforce) {
    enable = lib.mkDefault true;
    checkReversePath = lib.mkDefault firewallCheckReversePath;
    interfaces = lib.foldl' lib.recursiveUpdate { } [
      yggFirewallInterfaces
      transportFirewallInterfaces
      multicastFirewallInterfaces
    ];
    extraCommands = lib.mkIf (yggPeerSourceFilterCommands != "") (
      lib.mkAfter yggPeerSourceFilterCommands
    );
  };

  networking.hosts = lib.mkIf (yggHostEntries != { }) yggHostEntries;
}
