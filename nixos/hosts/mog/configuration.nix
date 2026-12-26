{
  config,
  pkgs,
  userName,
  hostName,
  nixvim,
  agenixPackage,
  ...
}:
let
  registry = import ../../modules/service-registry.nix { inherit pkgs; };
in
{
  imports = [
    ../../modules/base.nix
    ../../modules/nix-gc.nix
    ../../modules/secrets-serveruser.nix
    ../../modules/cloudflared.nix
    ../../modules/adguardhome.nix
    ../../modules/home_assistant.nix
    ../../modules/restic-backup.nix
    ../../modules/vaultwarden.nix
    ../../modules/beszel.nix
    ../../modules/nginx.nix
    ../../modules/keepalived.nix
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit nixvim; };
  };

  environment.systemPackages = [ agenixPackage ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nixpkgs.config.allowUnfree = true;

  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
    kernelPackages = pkgs.linuxPackages_latest;
  };

  time.timeZone = "Europe/London";

  nix.settings.trusted-users = [ userName ];

  hardware.bluetooth.enable = true;
  hardware.enableRedistributableFirmware = true;

  fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];

  services.kmscon = {
    enable = true;
    config.font-name = "JetbrainsMono NL Nerd Font Mono";
  };

  networking = {
    inherit hostName;
    useNetworkd = true;
    firewall = {
      enable = true;
      allowedTCPPorts = [ 22 ];
    };
  };

  systemd = {
    network = {
      networks = {
        # Tailscale sets ~. on tailscale0, overriding all DNS including .localdomain — route it back to the local DNS server
        "40-enp2s0" = {
          matchConfig.Name = "enp2s0";
          networkConfig = {
            DHCP = "yes";
            IPv6PrivacyExtensions = "kernel";
            Domains = "~localdomain";
          };
          macvlan = [ "mac-shim" ];
        };

        "50-mac-shim" = {
          matchConfig.Name = "mac-shim";
          networkConfig.LinkLocalAddressing = "no";
          linkConfig.RequiredForOnline = "no";
          routes = [
            { Destination = "${registry.services.homeassistant.hosts.getSingleHost.ip}/32"; }
          ];
        };
      };

      # Host-side macvlan to reach the HAOS macvtap address without a linux bridge
      netdevs."20-mac-shim" = {
        netdevConfig = {
          Name = "mac-shim";
          Kind = "macvlan";
        };
        macvlanConfig.Mode = "bridge";
      };
    };

    tmpfiles.rules = [
      "d /home/${userName}/.ssh 0700 ${userName} users -"
    ];
  };

  users.users.${userName} = {
    isNormalUser = true;
    hashedPasswordFile = config.age.secrets."${userName}_pass_hash".path;
    extraGroups = [
      "wheel"
      "disk"
      "libvirtd"
    ];
  };
  age.secrets."${userName}_authorized_keys" = {
    path = "/home/${userName}/.ssh/authorized_keys";
    owner = userName;
    mode = "600";
  };

  myServices = {
    smtp = {
      enable = true;
      host = "smtp-relay.brevo.com";
      port = 587;
      startTls = true;
      user = "piuk-admin@vnunes.win";
      from = "mog@vnunes.win";
      passwordSecretPath = config.age.secrets.smtp_password.path;
      recipient = "admin@vnunes.win";
    };
    resticBackup = {
      enable = true;
      repository = "sftp://backupuser@kirby.localdomain/mog";
      passwordSecretPath = config.age.secrets.mog_backup_restic_pass.path;
      # Uptime Kuma push URL hardcoded to pikachu; re-encrypt if Kuma moves or its token resets
      pushUrlFile = config.age.secrets.mog_restic_push_url.path;
      timerConfig = {
        OnCalendar = "daily";
        RandomizedDelaySec = "1h";
        Persistent = true;
      };
      extraOptions = [ ''sftp.args="-i /root/.ssh/id_ed25519 -o StrictHostKeyChecking=accept-new"'' ];
      # paths populated automatically by vaultwarden.nix
      # postgresqlBackup.enable defaults to false — mog has no postgres
    };

    beszelAgent = {
      enable = true;
      keySecretPath = config.age.secrets.beszel_hub_key_file.path;
      tokenSecretPath = config.age.secrets.mog_beszel_token_file.path;
    };
    nginx = {
      enable = true;
      cloudflareTokenFile = config.age.secrets.cloudflare_ddns_token.path;
    };
    keepalived = {
      interface = "enp2s0";
      services.nginx.enable = true;
    };
  };

  system.stateVersion = "26.05";
}
