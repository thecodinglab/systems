# cross-platform core of the user environment; platform and feature specific
# parts live next to it and are picked per host in hosts/<name>/home.nix
{
  config,
  lib,
  pkgs,
  ...
}:
let
  sopsKey = pkgs.writeShellScript "sops-key" ''
    case "$1:''${SOPS_AGE_RECIPIENT-}" in
      ssh:ssh-* | ssh:) exec op read "op://Private/Personal/private key?ssh-format=openssh" ;;
      age:age1* | age:) exec op read "op://Private/SOPS Age Key/password" ;;
    esac
  '';
in
{
  home.stateVersion = "23.11";

  home = {
    sessionVariables = {
      TERMINAL_BACKGROUND_TRANSPARENT = "1";

      SOPS_AGE_SSH_PRIVATE_KEY_CMD = "${sopsKey} ssh";
      SOPS_AGE_KEY_CMD = "${sopsKey} age";

      # rust-analyzer needs the std sources to resolve `std`/`core`
      RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
    };

    shell.enableZshIntegration = true;
    preferXdgDirectories = true;

    file = {
      ".claude/model-selection-report.md".source = ../../docs/ai-model-selection.md;
      ".claude/agents/openai-astra.md".source = ./claude/agents/openai-astra.md;
      ".claude/agents/openai-sol.md".source = ./claude/agents/openai-sol.md;
    };
  };

  custom = {
    fzf.enable = true;
    tmux.enable = true;
    git.enable = true;
    ssh.enable = true;
    neovim.enable = true;
    tuicr.enable = true;

    zsh.enable = true;
    ghostty.enable = true;

    claude-code = {
      enable = true;
      context = ./claude/CLAUDE.md;
      skills.apple-design = pkgs.apple-design-skill;

      settings = {
        permissions.defaultMode = "bypassPermissions";
        skipDangerousModePermissionPrompt = true;
        skipAutoPermissionPrompt = true;
        skipWorkflowUsageWarning = true;

        tui = "fullscreen";
        editorMode = "vim";
        theme = "dark";
        agentPushNotifEnabled = false;
        spinnerTipsEnabled = false;

        autoMemoryEnabled = false;
        env = {
          CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";
          CLAUDE_CODE_DISABLE_ORG_MEMORY = "1";

          DISABLE_TELEMETRY = "1";
          DISABLE_ERROR_REPORTING = "1";
        };

        effortLevel = "high";

        enabledPlugins."frontend-design@claude-plugins-official" = true;
      };

      proxy = {
        enable = true;
        url = lib.mkDefault "http://192.168.48.124:8317"; # macmini
        apiKeyCommand = lib.mkDefault ''op read "op://Private/CLIProxyAPI/password"'';
      };
    };
  };

  stylix.enable = true;

  programs.devtools = {
    enable = true;
    # signed on the macs, see pkgs/default.nix
    package = pkgs.devtools;
    # the five tokens the look takes from the palette (F11); without them
    # devtools draws with the terminal's 16 colours only
    colors =
      let
        p = import ../../modules/home-manager/theme/palette.nix;
        both = name: {
          light = "#${p.light.${name}}";
          dark = "#${p.dark.${name}}";
        };
      in
      {
        strong = both "base06";
        muted = both "base04";
        raised = both "base02";
        warning = both "base09";
        selection = {
          light = "#${p.selection.light}";
          dark = "#${p.selection.dark}";
        };
      };
    server = {
      enable = true;
      # no store paths here: the unit text must not change on updates
      environment = {
        SHELL = "${config.home.profileDirectory}/bin/zsh";
        LANG = "en_US.UTF-8";
      };
    };
  };

  programs = {
    bat.enable = true;
    btop.enable = true;
    yazi = {
      enable = true;
      shellWrapperName = "yy";
    };

    direnv = {
      enable = true;
      enableZshIntegration = true;

      nix-direnv.enable = true;
    };

    atuin = {
      enable = true;
      enableZshIntegration = true;

      flags = [ "--disable-ai" ];

      daemon.enable = false;

      settings = {
        keymap_mode = "vim-insert";
        enter_accept = true;
        ctrl_n_shortcuts = true;
      };
    };
  };

  home.packages = [
    # Utilities
    pkgs.openssl
    pkgs.jq
    pkgs.zip
    pkgs.unzip

    # AI
    pkgs.codex

    # Build Tools
    pkgs.gnumake
    pkgs.cmake

    # Git
    pkgs.git
    pkgs.gh
    pkgs.sops

    # C/C++
    pkgs.gcc

    # Golang
    pkgs.go
    pkgs.gotools

    # Rust
    pkgs.cargo
    pkgs.rustc
    pkgs.clippy
    pkgs.rustfmt
    pkgs.rust-analyzer

    # JavaScript
    pkgs.nodejs
    pkgs.bun

    # Writing
    pkgs.texliveFull
    pkgs.typst
    pkgs.obsidian
  ];

  fonts.fontconfig.enable = true;
}
