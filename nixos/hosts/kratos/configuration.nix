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
    ../../modules/secrets-rogervn.nix
    ../../modules/steam.nix
    ../../modules/hyprland_wm.nix
    ../../modules/display_manager.nix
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
      trusted-users = [ userName ];
      # Binary caches for the CachyOS kernel, the RPi vendor kernel and authentik (built here for kirby)
      extra-substituters = [
        "https://cache.lantian.pub/lantian"
        "https://nixos-raspberrypi.cachix.org"
        "https://nix-community.cachix.org"
      ];
      extra-trusted-public-keys = [
        "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
        "nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };
  nixpkgs.config = {
    allowUnfree = true;
  };

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
      # Keep the boot menu hidden; press a key during startup to show it.
      timeout = 0;
    };
    plymouth.enable = true;
    # Keep Plymouth on screen without kernel or initrd status messages until
    # the display manager takes over.
    consoleLogLevel = 3;
    kernelParams = [
      "quiet"
      "rd.udev.log_level=3"
      "rd.systemd.show_status=auto"
      # HDMI 2.1 FRL is off by default until 7.4; without it 4K120 falls back to 4:2:0. Drop once on 7.4.
      "amdgpu.dcfeaturemask=0x402"
    ];
    # amdgpu needs to load in initrd for early KMS, otherwise plymouth has no framebuffer to draw on.
    initrd.kernelModules = [ "amdgpu" ];
    kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest-x86_64-v3;
    extraModprobeConfig = ''
      options cfg80211 ieee80211_regdom="GB"
    '';
    binfmt.emulatedSystems = [ "aarch64-linux" ];
  };

  time.timeZone = "Europe/London";

  hardware = {
    wirelessRegulatoryDatabase = true;
    bluetooth.enable = true;
    enableRedistributableFirmware = true;
  };

  fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];

  services = {
    kmscon = {
      enable = true;
      config.font-name = "JetbrainsMono NL Nerd Font Mono";
    };
    pipewire = {
      enable = true;
      pulse.enable = true;
    };
  };

  myServices.noctaliaGreeter = {
    sessionDefault = "hyprland-uwsm";
    output = {
      name = "HDMI-A-2";
      width = 2560;
      height = 1440;
      scale = 1.0;
    };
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

  system.stateVersion = "26.11";
}
