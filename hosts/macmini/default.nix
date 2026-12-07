{
  config,
  inputs,
  keys,
  ...
}:
let
  home = "/Users/florian";
in
{
  imports = [
    ../../profiles/darwin/workstation.nix
    inputs.kakeibo.darwinModules.default
    inputs.soba.darwinModules.default
  ];

  networking = {
    computerName = "Florian’s Mac mini";
    hostName = "Florians-Mac-Mini";
    localHostName = "Florians-Mac-Mini";
  };

  sops.defaultSopsFile = ./secrets.yaml;

  home-manager.users.florian = ./home.nix;

  # devtools dials the macbook on demand (programs.devtools.machines); the
  # desktop is known from profiles/darwin/workstation.nix. The key is
  # provisional (E5): read from the desktop user's known_hosts, not yet
  # confirmed by E5 against the macbook itself
  programs.ssh.knownHosts.macbook = {
    hostNames = [
      "macbook"
      "192.168.48.11"
    ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGHTXvGcxsLgHcVUNxTUzjasByQS8tmDLkzJz4/vWuMw";
  };

  # remote builder for the desktop (nix.buildMachines in hosts/desktop): its
  # key may only run the daemon, as a trusted user so it can build
  nix.settings.trusted-users = [ "florian" ];
  users.users.florian.openssh.authorizedKeys.keys = [
    ''restrict,command="/run/current-system/sw/bin/nix-daemon --stdio" ${keys.nixBuilders.desktop}''
  ];

  system.defaults.dock.persistent-apps = [
    "/System/Cryptexes/App/System/Applications/Safari.app"
    "/Applications/Helium.app" # managed through homebrew
    "/System/Applications/Mail.app"
    "/System/Applications/Calendar.app"

    "${home}/Applications/Home Manager Apps/Ghostty.app" # managed through home-manager

    "/Applications/1Password.app" # managed through homebrew
    "/System/Applications/System Settings.app"
  ];

  # claude code on every host goes through this (custom.claude-code.proxy in
  # home/florian/default.nix); it listens on all interfaces for the lan,
  # clients need the key. The web panel (http://127.0.0.1:8317/management.html)
  # is only reachable from the mini itself. Setup:
  #   op item create --category password --vault Private --title CLIProxyAPI --generate-password=48,letters,digits
  #   op item create --category password --vault Private --title "CLIProxyAPI Management" --generate-password=48,letters,digits
  #   install -d -m 700 ~/.config/cliproxyapi
  #   op read "op://Private/CLIProxyAPI/password" > ~/.config/cliproxyapi/api-key
  #   op read "op://Private/CLIProxyAPI Management/password" > ~/.config/cliproxyapi/management-key
  #   cliproxyapi --claude-login && cliproxyapi --codex-login
  services.cliproxyapi = {
    enable = true;
    apiKeyFile = "/Users/florian/.config/cliproxyapi/api-key";
    managementKeyFile = "/Users/florian/.config/cliproxyapi/management-key";
    settings.server.host = "";
  };

  services.cloudflared = {
    enable = true;
    tunnel = "33cc3d2d-8068-4e72-ae98-cec5f9b78779";
    credentialsFile = "/Users/florian/.config/cloudflared/macmini.json";
    ingress = {
      "kakeibo.ch".service = "http://127.0.0.1:8080";
      "home.florian-walter.ch".service = "http://192.168.128.100:8123";
    };
  };

  # soba (~/dev/soba): the market-data service kakeibo prices through
  # (services.kakeibo.sobaUrl defaults to it); loopback only, no auth. The
  # EODHD and Twelve Data keys are the sops secrets below:
  #   sops hosts/macmini/secrets.yaml   # add soba_eodhd_api_key: <key>
  #                                     # and soba_twelvedata_api_key: <key>
  sops.secrets.soba_eodhd_api_key.owner = "florian";
  sops.secrets.soba_twelvedata_api_key.owner = "florian";
  services.soba = {
    enable = true;
    user = "florian";
    dataDir = "${home}/.local/share/soba";
    credentials = {
      eodhd = config.sops.secrets.soba_eodhd_api_key.path;
      twelvedata = config.sops.secrets.soba_twelvedata_api_key.path;
    };
    settings = {
      server.listen = "127.0.0.1:8742";
      default_quote = "CHF";
    };
  };

  # kakeibo's secrets are sops secrets, so the deployment fixes them rather
  # than Settings (an env value wins over the one edited there at every start):
  # - the Anthropic key for categorization (kakeibo_llm_api_key) and the
  #   TypeSafe Jev key (kakeibo_jev_api_key)
  # - the Saxo OpenAPI connection: a LIVE app with a secret (code grant, not
  #   PKCE), registered without trading permissions; redirect URL
  #   https://kakeibo.ch/inbox/saxo/callback (kakeibo_saxo_app_key,
  #   kakeibo_saxo_app_secret, kakeibo_saxo_redirect_url)
  # - the Enable Banking connection (Revolut): a PRODUCTION app restricted to
  #   linked own accounts, with redirect URL
  #   https://kakeibo.ch/inbox/enablebanking/callback (kakeibo_enablebanking_app_id,
  #   kakeibo_enablebanking_redirect_url); its RSA key (kakeibo_enablebanking_private_key,
  #   PEM) is a file of its own, since the env file is read line by line. The
  #   self-signed certificate uploaded to Enable Banking expires 2036-12-04.
  # Edit them with `sops hosts/macmini/secrets.yaml`. They reach the server as
  # the env file below (KAKEIBO_*), never the Nix store; after changing them:
  # sudo launchctl kickstart -k system/org.nixos.kakeibo
  sops.secrets.kakeibo_llm_api_key = { };
  sops.secrets.kakeibo_jev_api_key = { };
  sops.secrets.kakeibo_saxo_app_key = { };
  sops.secrets.kakeibo_saxo_app_secret = { };
  sops.secrets.kakeibo_saxo_redirect_url = { };
  sops.secrets.kakeibo_enablebanking_app_id = { };
  sops.secrets.kakeibo_enablebanking_redirect_url = { };
  sops.secrets.kakeibo_enablebanking_private_key = {
    owner = "florian";
    mode = "0400";
  };
  sops.templates."kakeibo.env" = {
    owner = "florian";
    mode = "0400";
    content = ''
      KAKEIBO_LLM_API_KEY=${config.sops.placeholder.kakeibo_llm_api_key}
      KAKEIBO_JEV_API_KEY=${config.sops.placeholder.kakeibo_jev_api_key}
      KAKEIBO_SAXO_APP_KEY=${config.sops.placeholder.kakeibo_saxo_app_key}
      KAKEIBO_SAXO_APP_SECRET=${config.sops.placeholder.kakeibo_saxo_app_secret}
      KAKEIBO_SAXO_REDIRECT_URL=${config.sops.placeholder.kakeibo_saxo_redirect_url}
      KAKEIBO_ENABLEBANKING_APP_ID=${config.sops.placeholder.kakeibo_enablebanking_app_id}
      KAKEIBO_ENABLEBANKING_REDIRECT_URL=${config.sops.placeholder.kakeibo_enablebanking_redirect_url}
      KAKEIBO_ENABLEBANKING_KEY_FILE=${config.sops.secrets.kakeibo_enablebanking_private_key.path}
    '';
  };

  services.kakeibo = {
    enable = true;
    environmentFile = config.sops.templates."kakeibo.env".path;
    # the "unas" remote holds the SMB password, so it is created by hand:
    #   install -d -m 700 ~/.config/kakeibo && read -rs PASS && nix run nixpkgs#rclone -- config create \
    #     unas smb host=192.168.32.185 user=florian pass="$PASS" --config ~/.config/kakeibo/rclone.conf
    backup = {
      enable = true;
      remote = "unas:Personal-Drive/Backups/kakeibo";
    };
  };

  # plex (library under /Volumes/Media) and sift (nas_root) need these; the
  # password is the keychain item of UNAS-Pro._smb._tcp.local
  services.smb-mounts = {
    enable = true;
    server = "UNAS-Pro._smb._tcp.local";
    shares = [
      "Media"
      "Personal-Drive"
    ];
  };

  homebrew.casks = [ "helium-browser" ];
}
