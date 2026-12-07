{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.custom.gaming;
in
{
  options.custom.gaming = {
    enable = lib.mkEnableOption "enable gaming support";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        hardware.graphics.enable32Bit = true;

        # Kernel NT synchronisation primitives: Proton builds with ntsync
        # support otherwise fall back to fsync/esync. Neither systemd nor
        # nixpkgs ship a rule for the device node; it has to sort before
        # 73-seat-late for the uaccess ACL to also apply on hotplug.
        boot.kernelModules = [ "ntsync" ];
        services.udev.packages = [
          (pkgs.writeTextDir "lib/udev/rules.d/70-ntsync.rules" ''
            KERNEL=="ntsync", MODE="0660", TAG+="uaccess"
          '')
        ];

        programs = {
          gamemode = {
            enable = true;
            # the performance governor is always on (desktop/tuning.nix), so
            # what gamemode still adds is priority over background work like
            # nix builds
            settings.general.renice = 10;
          };

          steam = {
            enable = true;
            gamescopeSession.enable = true;
          };

          gamescope = {
            enable = true;
            capSysNice = true;
          };
        };

        security.rtkit.enable = true;
      }

      # The proprietary kernel modules with the GSP firmware off, not the open
      # modules, which cannot run without GSP. It is not about speed: games and
      # compute are the same either way, since the userspace driver is
      # identical and the open modules benchmark at parity. It is about GSP's
      # record on the desktop. It has caused Wayland stutter, and on the
      # 610/615 open drivers, RPCs to it can take seconds after an S3 resume,
      # stalling the whole desktop for hours until the GPU falls over (Xid
      # 119 -> 62 -> 154):
      #
      #   https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1473
      #
      # This machine suspends several times a day. Once that issue is fixed
      # in the driver being run, switch: set `open = true` and drop the
      # modprobe line. nixpkgs then enables kernel suspend notifiers (595+),
      # which retires nvidia-sleep.sh, its VT switch and the system-sleep hook
      # in nvidia.nix. Re-check the `after_sleep_cmd` DPMS retry in
      # home-manager/hyprland.nix against it. Re-test suspend/resume, DPMS wake
      # and cursor smoothness across the three monitors afterwards.
      (lib.mkIf config.custom.nvidia.enable {
        boot.extraModprobeConfig = ''
          options nvidia NVreg_EnableGpuFirmware=0
        '';

        hardware.nvidia = {
          open = false;
          package = config.boot.kernelPackages.nvidiaPackages.latest;
        };
      })
    ]
  );
}
