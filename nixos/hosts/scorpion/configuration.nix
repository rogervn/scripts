{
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

  # Own OAuth client, revocable without touching pikachu
  age.secrets.tailscale_auth_key = {
    file = ../../modules/secrets/scorpion_tailscale_auth_key.age;
    mode = "400";
  };

  myServices.tailscale.advertiseRoutes = [ "192.168.15.0/24" ];

  systemd.services = {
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

  # Don't require sudo/root to `reboot` or `poweroff`.
  security.polkit.enable = true;

  system.stateVersion = "26.05";
}
