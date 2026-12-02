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
    };
}
