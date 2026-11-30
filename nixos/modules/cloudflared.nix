{
  config,
  pkgs,
  ...
}:
let
  registry = import ./service-registry.nix { inherit pkgs; };
  metricsPort = 20241;
  kumaIp = registry.services.uptimekuma.hosts.getSingleHost.ip;
in
{
  systemd.services.cloudflared = {
    description = "Cloudflare Tunnel";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    # Never give up after a boot-time network blip
    startLimitIntervalSec = 0;
    serviceConfig = {
      RestartSec = 5;
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared tunnel --metrics 0.0.0.0:${toString metricsPort} run --protocol quic --token-file %d/cloudflared_token";
      LoadCredential = "cloudflared_token:${config.age.secrets.cloudflared_token.path}";
      Restart = "always";
      DynamicUser = true;
    };
  };

  # Metrics port (/ready for Uptime Kuma) open to the Kuma host only
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s ${kumaIp} --dport ${toString metricsPort} -j nixos-fw-accept
  '';
}
