{
  config,
  lib,
  pkgs,
  userName,
  hostName,
  nixvim,
  agenixPackage,
  ...
}:
let
  pgBackupDir = "/data/backup/postgresql";
  resticRepo = "/data/backup/restic";
  serversDir = "/data/backup/servers";
  # Samba users and their pinned UIDs
  smbUsers = {
    homeassistant = 995;
    rogervn = 989;
  };
in
{
  imports = [
    ../../modules/base.nix
    ../../modules/nix-gc.nix
    ../../modules/secrets-datauser.nix
    ../../modules/smtp.nix
    ../../modules/zfs.nix
    ../../modules/authentik.nix
    ../../modules/immich.nix
    ../../modules/paperlessngx.nix
    ../../modules/joplin_server.nix
    ../../modules/nextcloud.nix
    ../../modules/restic-backup.nix
    ../../modules/beszel.nix
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit nixvim; };
  };

  environment.systemPackages = [ agenixPackage ];

  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      substituters = [ "https://nix-community.cachix.org" ];
      trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
      trusted-users = [ userName ];
    };
  };
  nixpkgs.config.allowUnfree = true;

  fileSystems = {
    # authentik-nix hardcodes its DynamicUser StateDirectory
    "/var/lib/private/authentik" = {
      device = "/data/apps/authentik";
      fsType = "none";
      options = [
        "bind"
        "x-systemd.requires=zfs-mount.service"
      ];
    };
  };

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
    zswap.enable = true;
    # zfs-mount.service mounts all datasets; fstab entries for nested datasets race their parents
    zfs.extraPools = [ "data" ];
  };

  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 16 * 1024;
    }
  ];

  time.timeZone = "Europe/London";

  hardware.enableRedistributableFirmware = true;

  networking = {
    inherit hostName;
    hostId = "1933ff80";
    useNetworkd = true;
    firewall = {
      enable = true;
      allowedTCPPorts = [
        22
        139
        445
        2049
      ]; # SSH, SMB, NFS
      allowedUDPPorts = [
        137
        138
      ]; # SMB discovery (NetBIOS)
    };
  };

  # UIDs pinned so a reinstall keeps ownership of data on ZFS; service users pin theirs in their modules
  users = {
    users = {
      ${userName} = {
        uid = 1000;
        isNormalUser = true;
        hashedPasswordFile = config.age.secrets."${userName}_pass_hash".path;
        extraGroups = [
          "wheel"
          "disk"
        ];
      };
      # backupuser — mog SFTP-pushes here; snorlax rsync-pulls restic/
      backupuser = {
        uid = 998;
        isSystemUser = true;
        group = "backupuser";
        home = serversDir;
        shell = pkgs.bash;
      };
    }
    // lib.mapAttrs (_: uid: {
      inherit uid;
      isSystemUser = true;
      group = "nogroup";
    }) smbUsers;
    groups.backupuser.gid = 998;
  };

  systemd = {
    tmpfiles.rules = [
      "d /home/${userName}/.ssh 0700 ${userName} users -"
      "d ${pgBackupDir}          0700 postgres   postgres   -"
      "d ${resticRepo}           0750 backupuser backupuser -"
      "d ${serversDir}           0750 backupuser backupuser -"
      "d ${serversDir}/mog 0750 backupuser backupuser -"
    ];
    # restic runs as root and hardcodes 0700 on all repo dirs, ignoring umask.
    # Fix ownership and group-read after each run so backupuser can rsync-pull.
    services = {
      "restic-backups-kirby".postStart = ''
        chown -R root:backupuser ${resticRepo}
        chmod -R g+rX ${resticRepo}
      '';
      # Never initdb into the parent dataset if data/apps/postgresql isn't mounted
      postgresql.unitConfig.AssertPathIsMountPoint = "/data/apps/postgresql";
      beszel-agent = {
        path = [ pkgs.zfs ];
        serviceConfig = {
          PrivateDevices = lib.mkForce false;
          PrivateUsers = lib.mkForce false;
          DeviceAllow = [ "/dev/zfs rw" ];
        };
      };
    };
  };

  age = {
    secrets."${userName}_private_key" = {
      path = "/home/${userName}/.ssh/id_ed25519";
      owner = userName;
      mode = "600";
    };
    secrets."${userName}_authorized_keys" = {
      path = "/home/${userName}/.ssh/authorized_keys";
      owner = userName;
      mode = "600";
    };
  };

  services = {
    # ZFS dataset root; deliberately not created by tmpfiles so postgres fails if unmounted
    postgresql.dataDir = "/data/apps/postgresql";
    # NFS server
    nfs.server = {
      enable = true;
      exports = ''
        /data/share/nfs 10.0.0.0/24(rw,sync,no_subtree_check,no_root_squash)
      '';
    };
    # Samba
    samba = {
      enable = true;
      settings = {
        global = {
          workgroup = "WORKGROUP";
          "server string" = "kirby";
          "server role" = "standalone server";
          security = "user";
        };
        share = {
          path = "/data/share/smb";
          browseable = "yes";
          "read only" = "no";
          "guest ok" = "no";
          # After adding a new user to smbUsers and rebuilding, run:
          #   sudo smbpasswd -a <username>
          "valid users" = lib.concatStringsSep " " ([ userName ] ++ lib.attrNames smbUsers);
          "create mask" = "0644";
          "directory mask" = "0755";
        };
      };
    };
    samba-wsdd.enable = true;
    avahi = {
      enable = true;
      openFirewall = true;
      nssmdns4 = true;
      settings.publish = {
        disable-publishing = false;
        disable-user-service-publishing = false;
        publish-addresses = true;
      };
      # Advertise SMB via a static service file so the cached samba package can be used
      extraServiceFiles.smb = ''
        <?xml version="1.0" standalone='no'?>
        <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
        <service-group>
          <name replace-wildcards="yes">%h</name>
          <service>
            <type>_smb._tcp</type>
            <port>445</port>
          </service>
        </service-group>
      '';
    };
  };

  myServices = {
    smtp = {
      enable = true;
      host = "smtp-relay.brevo.com";
      port = 587;
      startTls = true;
      user = "piuk-admin@vnunes.win";
      from = "kirby@vnunes.win";
      passwordSecretPath = config.age.secrets.smtp_password.path;
      recipient = "admin@vnunes.win";
    };
    zfsZed.enableMail = true;
    resticBackup = {
      enable = true;
      repository = resticRepo;
      passwordSecretPath = config.age.secrets.kirby_restic_pass.path;
      # Uptime Kuma push URL hardcoded to pikachu; re-encrypt if Kuma moves or its token resets
      pushUrlFile = config.age.secrets.kirby_restic_push_url.path;
      paths = [ "/data/share" ];
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 4"
        "--keep-monthly 3"
      ];
      timerConfig = {
        OnCalendar = "*-*-* 02:00:00";
        Persistent = true;
      };
      postgresqlBackup = {
        enable = true;
        location = pgBackupDir;
        startAt = "*-*-* 01:00:00";
      };
    };
    repoSyncB2 = {
      enable = true;
      environmentSecretPath = config.age.secrets.kirby_rclone_env.path;
      # Uptime Kuma push URL hardcoded to pikachu; re-encrypt if Kuma moves or its token resets
      pushUrlFile = config.age.secrets.kirby_rclone_b2_push_url.path;
    };
    beszelHub = {
      enable = true;
      dataDir = "/data/apps/beszel";
    };
    beszelAgent = {
      enable = true;
      hubUrl = "http://127.0.0.1:8017";
      keySecretPath = config.age.secrets.beszel_hub_key_file.path;
      tokenSecretPath = config.age.secrets.kirby_beszel_token_file.path;
      smartmon = true;
    };
  };

  system.stateVersion = "26.05";
}
