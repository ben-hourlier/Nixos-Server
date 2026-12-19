{ config, pkgs, lib, ... }:

{
  services.immich = {
    enable = true;
    port = 2283; 
    host = "127.0.0.1";
    mediaLocation = "/var/lib/immich";
    machine-learning.enable = true;
  };

  services.paperless = {
    enable = true;
    address = "127.0.0.1";
    port = 28981;
    settings = {
      PAPERLESS_URL = "https://paperless.bhr-sys.com";
      PAPERLESS_OCR_LANGUAGE = "fra"; 
      
      PAPERLESS_TIME_ZONE = "Europe/Paris";
      PAPERLESS_FILENAME_FORMAT = "{created_year}/{correspondent}/{title}";
    };
  };

  services.syncthing = {
    enable = true;
    dataDir = "/var/lib/syncthing"; 
    configDir = "/var/lib/syncthing/.config"; 
    guiAddress = "0.0.0.0:8384";

    # Override allows only devices declared in Nix
    overrideDevices = true;
    overrideFolders = true;

    settings = {
      devices = {
        "desktop1-nixos" = { id = "DBFJJQQ-A2EOXSZ-MLGN7ZX-YC7BIQC-F4BE746-P5X73OV-3FT7HMC-NXS6BAS"; };
        "laptop1-nixos" = { id = "UWV3TFY-GIWW3T5-VRTLB25-XDDUT36-64PK4FG-LTVKPMS-TEROAPL-XLAUZAO"; };
      };
    
      folders = {
        "Sync" = {
          path = "/var/lib/syncthing/Sync";
          devices = [ "desktop1-nixos" "laptop1-nixos" ];
        };
      };
    };
  };

  systemd.services.filebrowser = {
    description = "Web interface for syncthing";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.filebrowser}/bin/filebrowser -a 0.0.0.0 -p 8080 -r /var/lib/syncthing/Sync -d /var/lib/syncthing/filebrowser.db";
      Restart = "always";
      User = "syncthing";
    };
  };

  services.vaultwarden = {
    enable = true;
    config = {
      ROCKET_ADDRESS = "127.0.0.1";
      ROCKET_PORT = 8222;
      SIGNUPS_ALLOWED = false;
      DOMAIN = "https://vault.bhr-sys.com";
    };
  };

  services.actual = {
    enable = true;
    settings = {
      port = 5006;
    };
  };

  # Instances of my apps (port, domain, dashboard) are declared in sites.nix;
  # only their app-specific settings live here.

  # CV, letters and applications. Each new version of the general CV is published in
  # /var/lib/cv/public, which the site reads (and rebuilds on) below.
  services.cv = {
    enable = true;
    port = 9940;
  };

  # Public site for my tutoring students: number lines and training, no password, no database.
  services.tutoring = {
    enable = true;
    instances.default.port = 9950;
  };

  # Personal site: main is fetched and built every 5 min, Caddy serves it (publishing = git push).
  services.wip = {
    enable = true;
    domain = "wip.bhr-sys.com";
    repo = "git@github.com:ben-hourlier/wip.git";
    cvDir = "/var/lib/cv/public";
    # Through the VPN, the site also shows guide/ (workflow and example entry) as chapter 0.
    guideFrom = [ "100.64.0.0/10" "fd7a:115c:a1e0::/48" ];
  };
  # The VPN resolves the site to the tailnet address, so Caddy sees a tailnet client (as for vpn sites).
  services.headscale.settings.dns.extra_records = [
    { name = "wip.bhr-sys.com"; type = "A"; value = config.homelab.tailnetIP; }
  ];

  # ePortfolio (CAM, N7): static files, no build. A timer fetches main every 5 min and Caddy
  # serves site/ from the checkout (publishing = git push). Root uses its SSH access to GitHub.
  systemd.services.ppp-fetch = {
    description = "Fetch the ePortfolio from GitHub";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.git pkgs.openssh ];
    serviceConfig = { Type = "oneshot"; StateDirectory = "ppp"; StateDirectoryMode = "0755"; UMask = "0022"; };
    script = ''
      set -eu
      repo=/var/lib/ppp/repo
      if [ ! -d "$repo/.git" ]; then
        git clone --quiet --branch main git@github.com:ben-hourlier/ppp.git "$repo"
      else
        git -C "$repo" fetch --quiet origin main
        git -C "$repo" reset --quiet --hard FETCH_HEAD
      fi
    '';
  };
  systemd.timers.ppp-fetch = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnBootSec = "1min"; OnUnitActiveSec = "5min"; };
  };
  services.caddy.virtualHosts."ppp.bhr-sys.com".extraConfig = ''
    root * /var/lib/ppp/repo/site
    encode zstd gzip
    header {
      Content-Security-Policy "default-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
      Referrer-Policy "no-referrer"
      X-Content-Type-Options "nosniff"
      -Server
    }
    file_server
  '';

  services.webmail = {
    instances.ben = {
      accountsFile = config.sops.templates."webmail-accounts.json".path;
      accounts = {
        perso = { name = "Perso"; address = config.sops.placeholder.mail-perso-address; realName = "Ben";
          passwordFile = config.sops.secrets.mail-perso.path;
          imap.host = "imap.gmail.com"; smtp.host = "smtp.gmail.com"; };
        aen7 = { name = "AEN7"; address = config.sops.placeholder.mail-aen7-address; realName = "Benjamin Hourlier";
          passwordFile = config.sops.secrets.mail-aen7.path;
          imap.host = "imap.gmail.com"; smtp.host = "smtp.gmail.com"; };
        inp = { name = "INP"; address = config.sops.placeholder.mail-inp-address; realName = "Benjamin Hourlier";
          passwordFile = config.sops.secrets.mail-inp.path;
          imap.host = "partage.toulouse-inp.fr";
          smtp = { host = "partage.toulouse-inp.fr"; port = 587; security = "starttls"; };
          folders.archive = "Archive"; };
      };
    };
  };

  # --- Dictée: dictated mp3 -> formatted French text ---

  # whisper.cpp on CPU, local only. Same model as the desktop (small, unquantized).
  systemd.services.whisper-server = {
    description = "Whisper.cpp inference server (used by Dictée)";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.whisper-cpp}/bin/whisper-server --model ${pkgs.fetchurl {
        url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin";
        hash = "sha256-G+OpsgY4Z7k35k4ux0gzZKeZF+FX+pjF2UtcH//qmHs=";
      }} --host 127.0.0.1 --port 8178 --threads 4";
      Restart = "always";
      RestartSec = 3;
      DynamicUser = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
    };
  };

  services.dictee = {
    enable = true;
    port = 9910;
    whisperUrl = "http://127.0.0.1:8178";
  };

}