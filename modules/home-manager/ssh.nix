# ssh client: keys come from the 1password agent, hosts shared by all
# machines live here, machine specific ones in hosts/<name>/home.nix
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.custom.ssh;
  hub = cfg.forwardedAgents;
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  home = config.home.homeDirectory;

  root = hostname: {
    HostName = hostname;
    User = "root";
  };
  florian = hostname: {
    HostName = hostname;
    User = "florian";
  };

  # 1password's agent on this machine
  onePasswordAgent =
    if isDarwin then
      "${home}/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
    else
      "${home}/.1password/agent.sock";

  # Logged in over ssh, a key should come from the machine in front of you, so
  # its 1password asks there, not the one here, which may be locked. The panes
  # of the devtools server (and on macOS of the tmux server) are started by
  # launchd/systemd and don't inherit a login's SSH_AUTH_SOCK. So the devtools
  # server hands out an agent at a fixed path, which everything here uses: it
  # passes each connection to the agent of the devtools window you worked in
  # last (the agent a window's ssh login forwards, for a window of another
  # machine), and to the local 1password for a window of this machine or when
  # no window has one. See "The ssh agent" in the devtools README.

  # what ssh and git use here, and what a login from here forwards
  agent = if hub.enable then hub.socket else onePasswordAgent;
in
{
  options.custom.ssh = {
    enable = lib.mkEnableOption "enable ssh";

    forwardedAgents = {
      enable = lib.mkEnableOption ''
        taking ssh keys from the agent of the devtools window worked in last,
        the agent its ssh login forwards for a window of another machine, the
        local 1password agent for a window here and when no window has one
      '';
      socket = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = "${home}/.ssh/agent.sock";
        description = ''
          The socket of the devtools server's agent, for SSH_AUTH_SOCK in
          environments that don't get the session variables (launchd agents,
          systemd user services).
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        programs.ssh = {
          enable = true;
          # the old defaults only restate what openssh does anyway
          enableDefaultConfig = false;

          # the hosts of the xcloud clusters, with their host keys
          includes = [ "${inputs.xcloud.packages.${pkgs.stdenv.hostPlatform.system}.ssh-config}" ];

          settings = {
            "*".IdentityAgent = ''"${agent}"'';

            # workstations; the agent is forwarded so the keys come from the
            # machine in front of you, see forwardedAgents. A machine with
            # forwarded agents forwards the agent of its devtools server, so
            # the keys follow a chain (macbook -> desktop -> mini), but two
            # such machines must never forward to each other: each would hand
            # the connection to the other, round and round. Hence the mini
            # takes agents from everyone (devtools bridge drops the agent of a
            # login of the mini to itself), the desktop only from machines
            # without forwarded agents (the macbook)
            desktop =
              florian "192.168.48.10" // lib.optionalAttrs (!hub.enable) { ForwardAgent = ''"${agent}"''; };
            macbook = florian "192.168.48.11";
            macmini = florian "192.168.48.124" // {
              ForwardAgent = ''"${agent}"'';
            };

            server = {
              HostName = "192.168.1.113";
              User = "nix";
            };

            # incus containers on the server, see hosts/containers and infra/
            hermes = root "172.16.0.132";
            apollo = root "172.16.0.233";
            hestia = root "172.16.0.92";
            aphrodite = root "172.16.0.52";

            localhost.StrictHostKeyChecking = false;
          };
        };
      }

      (lib.mkIf hub.enable {
        # not inside an ssh login, which keeps the agent it forwards itself
        home.sessionVariablesExtra = ''
          [ -n "''${SSH_CONNECTION-}" ] || export SSH_AUTH_SOCK=${lib.escapeShellArg hub.socket}
        '';

        # the devtools server hands the agent out; with lingering (hosts/desktop)
        # its service is up from boot, before anyone logs in. The panes get it
        # as SSH_AUTH_SOCK from the module.
        programs.devtools.sshAgent = {
          enable = true;
          inherit (hub) socket;
          fallback = onePasswordAgent;
        };
      })
    ]
  );
}
