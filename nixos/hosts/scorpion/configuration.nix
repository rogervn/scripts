{
  config,
  lib,
  userName,
  hostName,
  pkgs,
  ...
}:
{
  imports = [ ../../modules/tailscale.nix ];

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # allow nix-copy to live system
    trusted-users = [ userName ];
  };

  time.timeZone = "Europe/London";

  boot = {
    loader.raspberry-pi.bootloader = "kernel";
    # Out-of-tree zfs module pulled in by the sd-image profile; not needed and breaks on kernel bumps.
    supportedFilesystems.zfs = lib.mkForce false;
  };

  # Wired only; skip linux-firmware, the Pi 5 needs none of it.
  hardware = {
    enableRedistributableFirmware = lib.mkForce false;
    raspberry-pi.config.all.dt-overlays = {
      disable-wifi = {
        enable = true;
        params = { };
      };
      disable-bt = {
        enable = true;
        params = { };
      };
    };
  };

  # Compressed swap in RAM only; no swap file to wear the SD card.
  zramSwap.enable = true;

  networking = {
    inherit hostName;
    useNetworkd = true;
    firewall.allowedTCPPorts = [ 22 ];
  };

  age.secrets = {
    # Own OAuth client, revocable without touching pikachu
    tailscale_auth_key = {
      file = ../../modules/secrets/scorpion_tailscale_auth_key.age;
      mode = "400";
    };
    cloudflare_ddns_token = {
      file = ../../modules/secrets/cloudflare_ddns_token.age;
      mode = "400";
    };
    # CLOUDFLARE_DOMAINS=<fqdn>, kept out of the repo
    cloudflare_ddns_env_file = {
      file = ../../modules/secrets/scorpion_cloudflare_ddns_env_file.age;
      mode = "400";
    };
  };

  # Publishes the site's public IPv4 and scorpion's IPv6
  services.cloudflare-dyndns = {
    enable = true;
    apiTokenFile = config.age.secrets.cloudflare_ddns_token.path;
    ipv4 = true;
    ipv6 = true;
  };

  myServices.tailscale.advertiseRoutes = [ "192.168.15.0/24" ];

  systemd.services = {
    # Overrides the module's empty CLOUDFLARE_DOMAINS
    cloudflare-dyndns.serviceConfig.EnvironmentFile = config.age.secrets.cloudflare_ddns_env_file.path;
    # No RTC battery: wait for NTP so tailscale's TLS sees the real date.
    chrony-wait = {
      description = "Wait for chrony to synchronise the clock";
      after = [ "chronyd.service" ];
      requires = [ "chronyd.service" ];
      before = [ "time-sync.target" ];
      wants = [ "time-sync.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.chrony}/bin/chronyc waitsync 18 0.1";
        TimeoutStartSec = 200;
      };
    };
    # Runs `tailscale up` once at boot; needs the network and a valid clock for TLS.
    tailscaled-autoconnect = {
      after = [
        "network-online.target"
        "time-sync.target"
      ];
      wants = [
        "network-online.target"
        "time-sync.target"
      ];
    };
    systemd-networkd.stopIfChanged = false;
    systemd-resolved.stopIfChanged = false;
  };

  # Lets serveruser `poweroff` over SSH without sudo.
  security.polkit = {
    enable = true;
    extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (subject.user == "${userName}" &&
            (action.id == "org.freedesktop.login1.power-off" ||
             action.id == "org.freedesktop.login1.power-off-multiple-sessions")) {
          return polkit.Result.YES;
        }
      });
    '';
  };

  system.stateVersion = "26.05";
}
