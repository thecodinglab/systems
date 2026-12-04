{ inputs }:
{
  # pkgs.signDarwinApp, see lib/codesign/README.md
  codesign = final: prev: {
    signDarwinApp = final.callPackage ../lib/codesign/sign.nix { };
  };

  additions =
    final: prev:
    import ../pkgs {
      pkgs = final;
      inherit inputs;
    };

  modifications =
    final: prev:
    let
      stable = import inputs.nixpkgs-stable {
        inherit (final.stdenv.hostPlatform) system;
        inherit (final) config;
      };

      bleeding = import inputs.nixpkgs-bleeding {
        inherit (final.stdenv.hostPlatform) system;
        inherit (final) config;
      };
    in
    {
      # stable packages

      # bleeding packages
      _1password-gui = bleeding._1password-gui;
      _1password-cli = bleeding._1password-cli;

      # external packages

      # upstream fixes
      # librepods re-selects the A2DP profile whenever the AirPods go back
      # on and ranks SBC-XQ over AAC, the codec AirPods are built around;
      # try AAC first, SBC stays as the fallback. It also decides whether to
      # resume right after re-enabling that profile, before its sink exists,
      # so playback never resumes; the patch waits for the sink instead
      librepods = prev.librepods.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./librepods-resume-after-sink.patch ];
        postPatch = (old.postPatch or "") + ''
          substituteInPlace media/mediacontroller.cpp --replace-fail \
            '{"a2dp-sink-sbc_xq", "a2dp-sink-sbc", "a2dp-sink"}' \
            '{"a2dp-sink", "a2dp-sink-sbc_xq", "a2dp-sink-sbc"}'
        '';
      });
    };
}
