{
  pkgs,
  inputs,
}:
let
  deps = import ../_sources/generated.nix {
    inherit (pkgs)
      fetchgit
      fetchurl
      fetchFromGitHub
      dockerTools
      ;
  };

  callPackage = input: (args: pkgs.callPackage input ({ inherit deps; } // args));

  mkPrefix =
    prefix: attrs:
    builtins.listToAttrs (
      inputs.nixpkgs.lib.mapAttrsToList (name: value: {
        name = "${prefix}-${name}";
        inherit value;
      }) attrs
    );
in
{
  zen-browser = callPackage ./zen-browser.nix { };
  helium = callPackage ./helium.nix { };
  claude-desktop = callPackage ./claude-desktop.nix { };
  claude-code = callPackage ./claude-code.nix { };
  codex = callPackage ./codex.nix { };
  # claude code skill, the repository is the skill directory
  apple-design-skill = deps.apple-design-skill.src;
  cliproxyapi-management-center = pkgs.callPackage ./cliproxyapi-management-center.nix { };
  # signed on the macs (lib/codesign), so the Full Disk Access granted to its
  # server once holds for every later build; the package as is elsewhere
  devtools = pkgs.signDarwinApp {
    package = inputs.devtools.packages.${pkgs.stdenv.hostPlatform.system}.default;
    bundleId = "ch.florian-walter.devtools";
  };
}
// mkPrefix "neovim" (
  import ./neovim/package.nix {
    inherit pkgs;
    inherit (inputs) nixvim;
  }
)
// import ./fonts/san-francisco.nix { inherit pkgs; }
