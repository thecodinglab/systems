# Code signing on the macs

`pkgs.signDarwinApp` signs a program with one identity shared by every mac,
so a privacy permission granted to it once (Full Disk Access, Accessibility,
...) survives every rebuild:

```nix
programs.foo.package = pkgs.signDarwinApp {
  package = pkgs.foo;
  bundleId = "ch.florian-walter.foo";
};
```

Off darwin it returns the package unchanged, so the line can sit in
cross-platform configuration (as devtools does in `home/florian/default.nix`).

## Why

The linker signs every build ad hoc: the signature's designated requirement
is the hash of that build. macOS (TCC) records a grant against that
requirement and, for a bare executable, its path, which in the store is new
with every build. So each rebuild looked like a new program and asked again.

`signDarwinApp` fixes both:

- **Identity.** It signs with the certificate here, so the requirement becomes
  `identifier "<bundleId>" and certificate leaf = H"<certificate>"`, the same
  for every build.
- **Path.** It moves the program into `$out/libexec/<name>.app`, with
  `$out/bin/<name>` linking to it. TCC keys a bundle's grant by its bundle
  identifier, not by where it is. The kernel resolves the link, so the
  program runs as the bundle whether it starts from the profile, a terminal
  or a launchd agent.

No activation script, no stable install path.

## Pieces

| What | Where |
| --- | --- |
| certificate (self-signed, CN "systems code signing", until 2036-12-02) | `lib/codesign/certificate.pem` |
| private key, sops secret `codesign_key` | `secrets/codesign.yaml` |
| who can decrypt it | `.sops.yaml`: personal key and age key (both in 1Password), each mac's host key |
| installs it, root:nixbld 0440 | `modules/darwin/codesign.nix` (every mac) |
| path the builds read | `/run/secrets/codesign_key` (`keyPath` in `default.nix`) |
| the signing | `sign.nix`, `pkgs.signDarwinApp` (overlay `codesign`) |

The build reads the key from outside the store, so it never enters the store
or a cache. That needs unsandboxed darwin builds, which is Nix's default
there. It signs with Apple's `codesign` from a keychain created for the build
and deleted afterwards. rcodesign, which xcloud uses, refuses Go programs:
their `__DWARF` segment follows `__LINKEDIT`. The build checks that the key
pairs with the certificate and that the signature has the requirement above.

## Granting a permission

Once per program, on each mac: System Settings → Privacy & Security → the
permission → `+`, then pick the bundle. It sits in the store; to show it in
Finder:

```sh
open -R "$(readlink -f "$(command -v devtools)" | sed 's|/Contents/MacOS/.*||')"
```

Drag it into the list, or use Cmd-Shift-G in the `+` dialog with that path.
A running program, such as the devtools server, may need a restart to see
the grant.

## A new mac

1. Add its host key to `.sops.yaml`
   (`ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub`) under the rule for
   `secrets/codesign.yaml`, then `sops updatekeys secrets/codesign.yaml`.
2. `make switch`. The first time, it sees there is no key and runs
   `make secrets` first. That installs the configuration's sops secrets
   (sops-nix' own installer, as on activation) before the build needs them.

## Rotating the key

Rotation replaces the certificate, so every program has to be granted again.
The certificate is valid until 2036, so this should rarely be needed.

1. Generate a key and a self-signed certificate with the code-signing
   extended key usage. For example, with `ext.cnf` holding
   `basicConstraints = critical, CA:false`,
   `keyUsage = critical, digitalSignature` and
   `extendedKeyUsage = critical, codeSigning` in an `[ext]` section:
   `openssl req -new -x509 -newkey rsa:3072 -nodes -days 3653 -subj "/CN=systems code signing" -config ext.cnf -extensions ext ...`
2. Replace `certificate.pem` and put the key in `secrets/codesign.yaml`
   (`sops secrets/codesign.yaml`).
3. On each mac, `make secrets`, then `make switch`. Until then, builds stop
   with a message saying the installed key does not pair with the
   certificate.
