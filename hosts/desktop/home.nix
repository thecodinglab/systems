{ pkgs, ... }:
{
  imports = [
    ../../home/florian
    ../../home/florian/linux.nix
    ../../home/florian/dev.nix
    ../../home/florian/writing.nix
  ];

  # the other machines, by ssh alias (F12): a permanent connection to the
  # mini, the macbook dialled on demand
  programs.devtools.machines = {
    macmini.connect = true;
    macbook = { };
  };

  # ssh keys come from the machine you log in from, also in the devtools
  # panes, see the ssh module: from the macbook this one may well be locked
  custom.ssh.forwardedAgents.enable = true;

  # btop reads the RTX 3080 through libnvidia-ml, which it only finds with
  # the driver runpath that cudaSupport adds; without it, btop shows only the
  # idle iGPU
  programs.btop.package = pkgs.btop.override { cudaSupport = true; };

  # AirPods Max, toggled with Super+B
  custom.hyprland.headphones = "90:62:3F:9B:23:F7";

  # ear detection and noise control for the AirPods, see programs.librepods
  # in default.nix; the bar has no tray, so the window opens by launching
  # LibrePods again, which reaches this instance
  systemd.user.services.librepods = {
    Unit = {
      Description = "LibrePods, AirPods ear detection and controls";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "/run/wrappers/bin/librepods --hide";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # LanguageTool account for ltex, see home/florian/writing.nix
  custom.writing.languageTool.enable = true;
}
