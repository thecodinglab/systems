# The private key of lib/codesign on every mac, for the builds of
# pkgs.signDarwinApp: readable by root and the nix build users only. The
# builds need it before the configuration that installs it is active, hence
# `make secrets` (lib/codesign/README.md).
{ ... }:
let
  inherit (import ../../lib/codesign) keyPath;
in
{
  sops.secrets.codesign_key = {
    sopsFile = ../../secrets/codesign.yaml;
    path = keyPath;
    owner = "root";
    group = "nixbld";
    mode = "0440";
  };
}
