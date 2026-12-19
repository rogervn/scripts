{ config, lib, ... }:
{
  options.myServices.tailscale.advertiseRoutes = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ "10.0.0.0/24" ];
    description = "LAN subnets this host routes into the tailnet";
  };

  config = {
    services.tailscale = {
      enable = true;
      port = 41641;
      authKeyFile = config.age.secrets.tailscale_auth_key.path;
      useRoutingFeatures = "server";
      extraUpFlags = [
        "--accept-routes"
        "--accept-dns=false"
        "--advertise-exit-node"
        "--advertise-tags=tag:server"
        "--advertise-routes=${lib.concatStringsSep "," config.myServices.tailscale.advertiseRoutes}"
      ];
    };
    networking.firewall.allowedUDPPorts = [ 41641 ];
  };
}
