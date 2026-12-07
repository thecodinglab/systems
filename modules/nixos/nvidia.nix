{
  config,
  lib,
  pkgs,
  ...
}:
let
  nvidia = config.hardware.nvidia;
in
{
  options.custom.nvidia = {
    enable = lib.mkEnableOption "enable nvidia configurations";
  };

  config = lib.mkIf config.custom.nvidia.enable {
    environment.variables = {
      LIBVA_DRIVER_NAME = "nvidia";
      # nvidia-vaapi-driver: talk to the kernel driver directly instead of
      # going through EGL, which is faster and works with the proprietary driver.
      NVD_BACKEND = "direct";
      # NVDEC is only reachable through CUDA, and a CUDA context pins the GPU
      # at P2, full clocks, for as long as it is open. Any video playing in
      # the browser (nvidia-vaapi-driver) or mpv (nvdec) held the 3080 at
      # ~115-125 W, where without it the same 1440p60 AV1 decodes at P5 for
      # ~52 W, still at 14x realtime flat out. It is the Linux side of the
      # "CUDA - Force P2 State" setting on Windows (driver 580.105.08+). It
      # also applies to real CUDA compute work, which nothing here runs. If
      # that changes, set it per program instead.
      CUDA_DISABLE_PERF_BOOST = "1";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    };

    services.xserver.videoDrivers = [ "nvidia" ];

    hardware = {
      # nvidia-vaapi-driver comes from hardware.nvidia.videoAcceleration and the
      # egl-wayland/egl-gbm platform libraries from the driver package itself
      graphics.enable = true;

      nvidia = {
        modesetting.enable = true;
        powerManagement.enable = true;
        videoAcceleration = true;

        nvidiaSettings = true;

        package = lib.mkDefault config.boot.kernelPackages.nvidiaPackages.stable;
      };
    };

    # Have the GPU back before anything in the session runs again.
    #
    # Without kernel suspend notifiers, nvidia-sleep.sh parks the console on
    # VT 63 and saves the video memory before suspend, and switches back once
    # it has restored it after. nixpkgs only runs the restore from
    # nvidia-resume.service, which is ordered after systemd-suspend.service,
    # and systemd-sleep thaws user.slice at the end of that. So for the few
    # seconds the restore takes, Hyprland runs with an inactive session
    # against a GPU that is not back yet. Monitors re-linking in that window
    # are dropped as disconnected, and a client tearing its surfaces down for
    # them can hang in the driver for good: the quickshell shell froze in
    # eglMakeCurrent that way on 2026-12-07.
    #
    # The driver ships a system-sleep hook that does the restore from inside
    # systemd-sleep, between its post hooks and the thaw, but nixpkgs does not
    # install it. systemd-sleep only reads /etc/systemd/system-sleep, and runs
    # hooks without kbd (chvt, fgconsole) or coreutils on PATH. The
    # nvidia-resume.service run after it then finds nothing left to do.
    #
    # The open modules on 595+ do not need any of this: nixpkgs turns on
    # kernelSuspendNotifier for them and drops the services. See gaming.nix
    # for why they are not used yet.
    environment.etc."systemd/system-sleep/nvidia" =
      lib.mkIf (nvidia.powerManagement.enable && !nvidia.powerManagement.kernelSuspendNotifier)
        {
          source = pkgs.writeShellScript "nvidia-system-sleep" ''
            export PATH=${
              lib.makeBinPath [
                pkgs.kbd
                pkgs.coreutils
              ]
            }:$PATH
            exec ${nvidia.package.out}/lib/systemd/system-sleep/nvidia "$@"
          '';
        };
  };
}
