{
  config,
  pkgs,
  ...
}:
{
  system.stateVersion = "23.11";

  sops = {
    defaultSopsFile = ./secrets.yaml;
    secrets.grafana_secret_key.owner = "grafana";
  };

  imports = [
    # System
    ./hardware.nix
    ./storage.nix

    ./ups.nix
    ./incus.nix
    ./alerting.nix

    # User
    ./users/nix.nix
  ];

  #######################
  # General             #
  #######################

  time.timeZone = "Europe/Zurich";

  i18n = {
    supportedLocales = [ "en_US.UTF-8/UTF-8" ];
    defaultLocale = "en_US.UTF-8";
  };

  console.font = "Lat2-Terminus16";

  security.sudo = {
    wheelNeedsPassword = false;
    execWheelOnly = true;
  };

  # keys only: with passwordless sudo, a guessed password for nix would be root
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
    PermitRootLogin = "no";
  };

  #######################
  # Boot                #
  #######################

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  #######################
  # Networking          #
  #######################

  networking = {
    useNetworkd = false;
    useDHCP = false;

    hostName = "server";

    interfaces.eno1np0.useDHCP = true;

    bridges.br0.interfaces = [ "eno2np1" ];

    firewall = {
      checkReversePath = "loose";

      allowedTCPPorts = [
        22 # ssh
        8443 # incus api
        3000 # grafana
        5201 # iperf
      ];
    };
  };

  #######################
  # Applications        #
  #######################

  environment.systemPackages = [
    pkgs.bridge-utils
    pkgs.tcpdump
    pkgs.iperf
    pkgs.neovim-minimal
  ];

  #######################
  # Monitoring          #
  #######################

  services = {
    grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "0.0.0.0";
          http_port = 3000;
        };

        # encrypts the secrets stored in grafana's database, so it must keep
        # the value the database was created with; read at runtime to keep it
        # out of the nix store
        security.secret_key = "$__file{${config.sops.secrets.grafana_secret_key.path}}";
      };
    };

    prometheus = {
      enable = true;

      globalConfig.scrape_interval = "10s";

      scrapeConfigs = [
        {
          job_name = "node";
          static_configs = [
            {
              targets = [ "localhost:${toString config.services.prometheus.exporters.node.port}" ];
              labels.instance = "server";
            }
          ];
        }
        {
          job_name = "apcupsd";
          static_configs = [
            {
              targets = [ "localhost:${toString config.services.prometheus.exporters.apcupsd.port}" ];
              labels.instance = "server";
            }
          ];
        }
      ];

      exporters = {
        node = {
          enable = true;
          enabledCollectors = [
            "processes"
            "systemd"
          ];
        };
        apcupsd.enable = true;
      };
    };
  };
}
