{
  config,
  pkgs,
  keys,
  inputs,
  ...
}:
let
  xcloudCluster = inputs.xcloud.xcloudClusterConfigs.local;
  xcloudHost = xcloudCluster.hosts.desktop;

  xcloudProfile =
    name:
    { pkgs, ... }@args:
    import "${inputs.xcloud.outPath}/nix/profiles/${name}.nix" (
      args
      // {
        self = inputs.xcloud;
        cluster = xcloudCluster;
        host = xcloudHost;
      }
    );
in
{
  system.stateVersion = "23.11";

  imports = [
    ./hardware.nix
    ./storage.nix
    ./input/wooting.nix
    ./input/zsa.nix
  ]
  ++ map xcloudProfile ([ "base" ] ++ xcloudHost.roles)
  ++ [ inputs.xcloud.nixosModules.otel-collector ];

  sops = {
    defaultSopsFile = ./secrets.yaml;
    secrets.wifi_home_psk = { };
    templates.wifi-secrets = {
      # wpa_supplicant runs as its own unprivileged user
      owner = "wpa_supplicant";
      content = ''
        home_psk=${config.sops.placeholder.wifi_home_psk}
      '';
    };
  };

  custom = {
    audio.enable = true;
    dynamic-brightness.enable = false;

    nvidia.enable = true;
    gaming.enable = true;
    desktop.enable = true;
    backup.enable = false;
  };

  #######################
  # Low-Level Stuff     #
  #######################

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # the menu wait was almost all of the 5s loader phase; 1s still leaves time to
  # pick an older generation
  boot.loader.timeout = 1;

  console.useXkbConfig = true;

  security.pam.loginLimits = [
    {
      domain = "*";
      type = "soft";
      item = "nofile";
      value = "unlimited";
    }
  ];

  networking = {
    useDHCP = false;
    hostName = "florian-nixos";

    interfaces.enp13s0 = {
      useDHCP = true;
      mtu = 9000;
      wakeOnLan.enable = true;
    };

    interfaces.wlp11s0.useDHCP = true;

    wireless = {
      enable = true;
      interfaces = [ "wlp11s0" ];
      secretsFile = config.sops.templates.wifi-secrets.path;
      networks."☕".pskRaw = "ext:home_psk";
    };

    firewall = {
      allowedTCPPorts = [
        22 # ssh
      ];

      # everything on the home LAN may reach any port (dev environments,
      # iperf, ...); podman bridges stay filtered
      trustedInterfaces = [
        "enp13s0"
        "wlp11s0"
      ];
    };
  };

  # Both NICs are on the same LAN and DHCP gives both default routes the same
  # metric, so flows randomly go over the slower Wi-Fi. Prefer the wire and
  # keep Wi-Fi as fallback. Merges into the units from networking.interfaces.
  systemd.network.networks = {
    "40-enp13s0" = {
      dhcpV4Config.RouteMetric = 100;
      ipv6AcceptRAConfig.RouteMetric = 100;
    };
    "40-wlp11s0" = {
      dhcpV4Config.RouteMetric = 600;
      ipv6AcceptRAConfig.RouteMetric = 600;
    };
  };

  #######################
  # Programs & Services #
  #######################

  hardware.bluetooth = {
    enable = true;
  };

  # talks Apple's accessory protocol to the AirPods: ear detection pauses
  # the player and drops the audio profile, so they can go to sleep instead
  # of being streamed to; the wrapper lets the librepods group scan for
  # their BLE adverts, started by the user service in home.nix
  programs.librepods.enable = true;

  services = {
    gnome.gnome-keyring.enable = true;

    printing = {
      # disabled due to security issue: https://dev.to/snyk/zero-day-rce-vulnerability-found-in-cups-common-unix-printing-system-flj
      enable = false;
      drivers = [ pkgs.splix ];
    };
  };

  programs = {
    _1password.enable = true;
    _1password-gui.enable = true;
  };

  # custom 1password browser integration
  environment.etc."1password/custom_allowed_browsers" = {
    mode = "0755";
    text = ''
      helium
    '';
  };

  virtualisation = {
    # daemonless and rootless; `docker` is an alias for podman, and
    # `docker compose` runs docker-compose against podman's API socket
    podman = {
      enable = true;
      dockerCompat = true;
    };
    vswitch.enable = true;
  };

  # `podman compose` (and `docker compose` through the alias) delegates to
  # this provider
  environment.systemPackages = [
    pkgs.docker-compose
    pkgs.nh
  ];

  # tools that talk to the docker API directly (docker-compose, testcontainers,
  # ...) use the rootless podman socket; it is socket activated per user
  environment.variables.DOCKER_HOST = "unix://$XDG_RUNTIME_DIR/podman/podman.sock";

  # allow running non nix-packaged applications
  programs.nix-ld.enable = true;

  security.sudo.wheelNeedsPassword = false;

  #######################
  # Users               #
  #######################

  users.users.florian = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "plugdev"
      "librepods"

      "xcloud"
    ];
    initialPassword = "changeme";

    shell = pkgs.zsh;

    # the devtools server is a user unit wanted by default.target: without
    # lingering it would start at the first login and end with the last
    linger = true;

    openssh.authorizedKeys.keys = [
      keys.personal
    ]
    # the macs' x86_64-linux builds come here (profiles/darwin/workstation.nix):
    # their daemons' keys may only run the daemon, as a trusted user so they
    # can build
    ++ map (key: ''restrict,command="/run/current-system/sw/bin/nix-daemon --stdio" ${key}'') (
      builtins.attrValues (removeAttrs keys.nixBuilders [ "desktop" ])
    );
  };

  nix.settings.trusted-users = [ "florian" ];

  # darwin builds go to the mac mini. The daemon connects as root, which has
  # neither ~/.ssh/config nor the 1password agent, hence its own key (only
  # allowed to run nix-daemon there, see hosts/macmini) and host entry.
  sops.secrets.nix_builder_ssh_key = { };
  nix = {
    distributedBuilds = true;
    settings.builders-use-substitutes = true;
    buildMachines = [
      {
        hostName = "macmini";
        protocol = "ssh-ng";
        sshUser = "florian";
        sshKey = config.sops.secrets.nix_builder_ssh_key.path;
        system = "aarch64-darwin";
        maxJobs = 4;
        speedFactor = 2;
        supportedFeatures = [ "big-parallel" ];
      }
    ];
  };
  programs.ssh = {
    extraConfig = ''
      Host macmini
        HostName 192.168.48.124
    '';
    knownHosts.macmini = {
      hostNames = [
        "macmini"
        "192.168.48.124"
      ];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICrxTjFdOR/HM9EnaHa5DUDbcLN3MbDnPIvK4LVh7TwV";
    };
    # devtools dials the macbook on demand (programs.devtools.machines). The
    # key is provisional (E5): read from this user's known_hosts, not yet
    # confirmed by E5 against the macbook itself
    knownHosts.macbook = {
      hostNames = [
        "macbook"
        "192.168.48.11"
      ];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGHTXvGcxsLgHcVUNxTUzjasByQS8tmDLkzJz4/vWuMw";
    };
  };

  home-manager.users.florian = ./home.nix;
}
