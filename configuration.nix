{ config, lib, pkgs, ... }:

{
  # ====================================================================
  # --- Core System ---
  # ====================================================================

  imports = [ 
    ./hardware-configuration.nix
    ./modules/homelab.nix

    ./secrets/sops.nix

    ./services/backup.nix
    ./services/claude-windows.nix
    ./services/dashboard.nix
    ./services/health.nix
    ./services/infrastructure.nix
    ./services/media.nix
    ./services/media-cleanup.nix
    ./services/network.nix
    ./services/sites.nix
    ./services/utilities.nix
  ];

  # --- NixOS Configuration ---

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  hardware.enableRedistributableFirmware = true;
  programs.nix-ld.enable = true;
  boot.loader.systemd-boot.enable = true;
  # /boot is 512 MB: keep the last generations only (each one holds a kernel).
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "server1-nixos";
  system.stateVersion = "25.11"; 

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-compute-runtime
      intel-media-driver
      intel-vaapi-driver
      vpl-gpu-rt
    ];
  };

  environment.variables = {
    LIBVA_DRIVER_NAME = "iHD";
  };

  # --- Time & Locales ---

  time.timeZone = "Europe/Paris";

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "fr_FR.UTF-8";
    LC_IDENTIFICATION = "fr_FR.UTF-8";
    LC_MEASUREMENT = "fr_FR.UTF-8";
    LC_MONETARY = "fr_FR.UTF-8";
    LC_NAME = "fr_FR.UTF-8";
    LC_NUMERIC = "fr_FR.UTF-8";
    LC_PAPER = "fr_FR.UTF-8";
    LC_TELEPHONE = "fr_FR.UTF-8";
    LC_TIME = "fr_FR.UTF-8";
  };
  console.keyMap = "fr";

  services.xserver.xkb.layout = "fr";  


  # ====================================================================
  # --- File system & Hardware Optimization ---
  # ====================================================================

  powerManagement.cpuFreqGovernor = "powersave";
  services.fstrim.enable = true;

  fileSystems."/".options = [ "noatime" ];

  fileSystems."/mnt/disk1" = {
    device = "/dev/disk/by-uuid/ad63b57f-116b-436d-98f5-31710d49d418"; 
    fsType = "ext4";
    options = [ 
      "users"     
      "nofail"
      "noatime"
    ];
  };

  # 120 = 10 min inactivty before stopping disk (legacy from old complex time attribution)
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_UUID}=="5acaa5dd-a82b-4021-baad-629ef73c692c", RUN+="${pkgs.hdparm}/bin/hdparm -S 120 /dev/disk/by-uuid/5acaa5dd-a82b-4021-baad-629ef73c692c"
  '';

  # Limitation of the logs to limit writing
  services.journald.settings = {
    Journal = {
      SystemMaxUse = "500M";
      MaxRetentionSec = "1month";
    };
  };

    # --- File Systems & Storage ---

  # Enables zRAM swap, which creates a compressed swap device directly in RAM.
  zramSwap = {
    enable = true;
    # Sets the maximum compression ratio or limit. 
    # By default, NixOS uses a sensible percentage of total RAM.
    memoryPercent = 50; 
    # Highest priority for using zram instead of swapfile if possible.
    priority = 100;
  };

  # Configures a dedicated swap file to prevent Out-Of-Memory (OOM) errors 
  # during heavy system usage. 
  # Unlike a physical partition, a swap file can be easily adjusted or removed later.
  swapDevices = [ {
    device = "/var/lib/swapfile";
    # Allocates 8GiB of swap space. This is a safe value for most systems 
    # to handle heavy multitasking comfortably.
    size = 8 * 1024; 
  } ];



  # ====================================================================
  # --- User & Programs ---
  # ====================================================================
  
  nix.settings.trusted-users = [ "root" "@wheel" ];

  users.users.ben = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO8w0K1NT6NTmJd3mWJFCJ94zyWJaEkXGRJNCYOKyblG NixOs"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM66hTYZVuVKYEHQjebXBpKmgsHqSZF9fHBDs9r4igY+ laptop1"
    ];
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  environment.systemPackages = with pkgs; [
    curl
    git
    jq
    kopia
    neovim 
    wget
    wol
  ];

  # --- Bash ---

  programs.bash = {
    shellAliases = {
      ll = "ls -l";
      updates = "sudo cd /etc/nixos && git add . && nixos-rebuild switch --flake .#server1-nixos";
      wold = "wol 2c:f0:5d:aa:98:13";
    };
    
    interactiveShellInit = ''
      export HISTCONTROL=ignoredups:erasedups
    '';
  };
  
}