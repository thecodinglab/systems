{
  config,
  inputs,
  pkgs,
  lib,
  ...
}:
{
  imports = [
    inputs.home-manager.nixosModules.home-manager
    ../shared/home-manager.nix
  ];

  config = {
    nix = {
      settings = {
        auto-optimise-store = lib.mkDefault true;
        experimental-features = [
          "nix-command"
          "flakes"
        ];
      };

      gc = {
        automatic = true;
        dates = "daily";
        options = "--delete-older-than 7d";
      };
    };

    time.timeZone = "Europe/Zurich";

    i18n = {
      supportedLocales = [
        "en_US.UTF-8/UTF-8"
        "de_CH.UTF-8/UTF-8"
      ];
      defaultLocale = "en_US.UTF-8";
      extraLocaleSettings = {
        LC_NUMERIC = "de_CH.UTF-8";
        LC_TIME = "de_CH.UTF-8";
        LC_MONETARY = "de_CH.UTF-8";
        LC_MEASUREMENT = "de_CH.UTF-8";
      };
    };

    console = lib.mkIf (!config.boot.isContainer) {
      earlySetup = true;
      packages = [ pkgs.spleen ];
      font = "${pkgs.spleen}/share/consolefonts/spleen-12x24.psfu";
    };

    documentation = lib.mkIf (!config.boot.isContainer) {
      enable = lib.mkDefault true;
      dev.enable = lib.mkDefault true;
      man.enable = lib.mkDefault true;
      nixos.enable = lib.mkDefault true;
    };

    networking = {
      useNetworkd = lib.mkDefault true;
      useHostResolvConf = false;
      nftables.enable = lib.mkDefault true;
      firewall.enable = true;
    };

    environment = {
      variables = {
        EDITOR = "nvim";
        VISUAL = "nvim";
      };

      shellAliases = {
        vi = "nvim";
        vim = "nvim";
        view = "nvim -R";
        vimdiff = "nvim -d";
        ex = "nvim -e";
      };

      shells = [ pkgs.zsh ];

      systemPackages = [
        pkgs.coreutils
        pkgs.git
        pkgs.neovim-minimal
      ];

      pathsToLink = [
        # link zsh completions for system packages
        "/share/zsh"
      ];
    };

    programs.zsh.enable = true;
    services.openssh.enable = true;
    programs.mosh.enable = true;
  };
}
