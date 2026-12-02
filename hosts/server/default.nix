{
  config,
  lib,
  pkgs,
  ...
}:
let
  # a directory, as grafana's provisioning expects
  serverDashboard = pkgs.writeTextDir "server.json" (
    builtins.toJSON (import ./dashboard.nix { inherit lib; })
  );
in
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
      allowedTCPPorts = [
        22 # ssh
        8443 # incus api
        3000 # grafana
        5201 # iperf
      ];
    };
  };

  # The incus module loads br_netfilter, which sends everything crossing br0
  # through this host's firewall, although br0 only carries the containers
  # (they run their own) and incus' filtering features aren't used. The
  # server reaches the containers through the router, so its own packets come
  # back in on br0 with its own address as source, and the reverse path filter
  # drops them, loose mode included. The settings are per network namespace,
  # so podman inside the containers keeps its own.
  boot.kernel.sysctl = {
    "net.bridge.bridge-nf-call-iptables" = 0;
    "net.bridge.bridge-nf-call-ip6tables" = 0;
    "net.bridge.bridge-nf-call-arptables" = 0;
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

        dashboards.default_home_dashboard_path = "${serverDashboard}/server.json";
      };

      # read-only in grafana: change dashboard.nix instead
      provision = {
        enable = true;
        dashboards.settings.providers = [
          {
            name = "systems";
            allowUiUpdates = false;
            options.path = serverDashboard;
          }
        ];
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
