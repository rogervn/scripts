{ lib, pkgs, ... }:
let
  registry = import ./service-registry.nix { inherit pkgs; };
  inherit (registry.services.adguardhome) port;
  # 26.11 deprecates `port` for `settings.http.address`; 26.05 (the Pis) overwrites http.address from `port`
  # TODO: drop useHttpAddress and keep only settings.http.address once the Pis move to 26.11
  useHttpAddress = lib.versionAtLeast lib.trivial.release "26.11";
in
{
  # free up port 53 locally
  services.resolved = {
    enable = true;
    settings.Resolve.DNSStubListener = "no";
  };

  services.adguardhome = {
    enable = true;
    openFirewall = true;
    # No host assertion: every DNS host runs an instance
    port = lib.mkIf (!useHttpAddress) port;
    settings = {
      http.address = lib.mkIf useHttpAddress "0.0.0.0:${toString port}";
      dns.upstream_dns = [
        "9.9.9.9"
        "149.112.112.112"
      ];
      filtering = {
        protection_enabled = true;
        filtering_enabled = true;
        # Public domains go to the nginx VIP
        rewrites = lib.mapAttrsToList (_: svc: {
          inherit (svc) domain;
          answer = registry.services.nginx.vip;
          enabled = true;
        }) (lib.filterAttrs (_: svc: svc ? domain) registry.services);
      };
      filters = [
        {
          enabled = true;
          url = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt";
          name = "AdGuard DNS filter";
          id = 1;
        }
      ];
    };
  };

  networking.firewall.allowedUDPPorts = [ 53 ];
}
