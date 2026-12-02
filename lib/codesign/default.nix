# The code-signing identity of every mac (see README.md): the certificate is
# public and lives here, its private key is the sops secret codesign_key
# (secrets/codesign.yaml), installed by modules/darwin/codesign.nix at
# keyPath, where the builds of signDarwinApp (sign.nix) read it.
{
  certificate = ./certificate.pem;

  # sops-nix' default path for the secret codesign_key; the Makefile checks
  # the same path before it builds a mac
  keyPath = "/run/secrets/codesign_key";
}
