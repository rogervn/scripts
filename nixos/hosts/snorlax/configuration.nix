{
  config,
  pkgs,
  userName,
  hostName,
  nixvim,
  agenixPackage,
  ...
}:
{
  imports = [
    ../../modules/base.nix
    ../../modules/nix-gc.nix
    ../../modules/secrets-backupuser.nix
    ../../modules/restic-backup.nix
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit nixvim; };
  };

  environment.systemPackages = [ agenixPackage ];

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [ "backupuser" ];
  };
  nixpkgs.config.allowUnfree = true;

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
    kernelPackages = pkgs.linuxPackages_latest;
  };

  time.timeZone = "Europe/London";

  hardware = {
    bluetooth.enable = true;
    enableRedistributableFirmware = true;
  };

  fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];

  services.kmscon = {
    enable = true;
    config.font-name = "JetbrainsMono NL Nerd Font Mono";
  };

  networking = {
    inherit hostName;
    networkmanager = {
      enable = true;
      wifi.backend = "iwd";
    };
    firewall = {
      enable = true;
      allowedTCPPorts = [ 22 ];
    };
  };

  users.users.${userName} = {
    isNormalUser = true;
    hashedPasswordFile = config.age.secrets."${userName}_pass_hash".path;
    extraGroups = [
      "wheel"
      "disk"
    ];
  };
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
  systemd.tmpfiles.rules = [
    "d /home/${userName}/.ssh 0700 ${userName} users -"
  ];
  age.secrets."${userName}_private_key" = {
    path = "/home/${userName}/.ssh/id_ed25519";
    owner = userName;
    mode = "600";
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
      from = "snorlax@vnunes.win";
      passwordSecretPath = config.age.secrets.smtp_password.path;
      recipient = "admin@vnunes.win";
    };
    # BIOS Auto On wakes the host Saturdays at 03:55
    repoSync = {
      enable = true;
      source = "backupuser@kirby.localdomain:/data/backup/restic/";
      destination = "/mnt/external/backup/kirby";
      sshKeyPath = "/home/backupuser/.ssh/id_ed25519";
      shutdownOnSuccess = true;
      # Uptime Kuma push URL hardcoded to pikachu; re-encrypt if Kuma moves or its token resets
      pushUrlFile = config.age.secrets.snorlax_repo_sync_push_url.path;
      timerConfig = {
        OnCalendar = "Sat *-*-* 04:00:00";
        Persistent = true;
      };
    };
  };

  system.stateVersion = "26.05";
}
