# signDarwinApp: the package with its program moved into an app bundle signed
# with the identity of lib/codesign, so a privacy permission (Full Disk
# Access, Accessibility, ...) granted to the program once applies to every
# later build of it. Elsewhere than on darwin it returns the package as is.
#
#   signDarwinApp { package = pkgs.foo; bundleId = "ch.florian-walter.foo"; }
#
# Why: the linker signs each build ad hoc, a signature whose designated
# requirement is the hash of that build, and macOS (TCC) keys the grant to a
# bare executable by its path, which is a new store path on every build. For
# an app bundle TCC keys the grant by the bundle identifier instead, and the
# requirement of this signature, `identifier "<bundleId>" and certificate
# leaf = H"<certificate>"`, holds for every build signed with the same
# certificate.
#
# The bundle is $out/libexec/<name>.app, out of the way of the launchers, and
# $out/bin/<binary> links to the program in it: the kernel resolves the link,
# so the program runs as part of the bundle from wherever it is started (the
# profile, a launchd agent). The rest of the package is linked as it is.
#
# The signing reads the private key from keyPath, outside the store so it
# never enters it, which needs the darwin builds unsandboxed (the default of
# Nix on darwin). It signs with Apple's codesign from a keychain made for
# the build and deleted after it: rcodesign refuses Go programs, whose
# __DWARF segment follows __LINKEDIT.
{
  lib,
  stdenvNoCC,
  runCommand,
  writeText,
  lndir,
}:
let
  inherit (import ./.) certificate keyPath;
in
{
  package,
  # reverse DNS; the signing identifier, and what TCC lists the grant under
  bundleId,
  name ? lib.getName package,
  # the program in $out/bin that becomes the bundle's executable
  binary ? package.meta.mainProgram or name,
}:
let
  version = lib.getVersion package;

  infoPlist = writeText "${name}-Info.plist" (
    lib.generators.toPlist { escape = true; } {
      CFBundleIdentifier = bundleId;
      CFBundleName = name;
      CFBundleExecutable = binary;
      CFBundlePackageType = "APPL";
      CFBundleInfoDictionaryVersion = "6.0";
      CFBundleShortVersionString = version;
      CFBundleVersion = version;
      # a program run from a terminal or by launchd, never an app in the dock
      LSUIElement = true;
    }
  );
in
if !stdenvNoCC.hostPlatform.isDarwin then
  package
else
  runCommand "${name}-signed-${version}"
    {
      pname = name;
      inherit version;
      nativeBuildInputs = [ lndir ];
      passthru = (package.passthru or { }) // {
        unsigned = package;
      };
      meta = package.meta or { };
    }
    ''
      key=${lib.escapeShellArg keyPath}
      cert=${certificate}

      if [ ! -r "$key" ]; then
        echo "error: cannot read the code-signing key $key" >&2
        echo "it is the sops secret codesign_key (modules/darwin/codesign.nix)," >&2
        echo "readable by the nix build users; to install it before the first" >&2
        echo "switch of a mac: make secrets (see lib/codesign/README.md)" >&2
        exit 1
      fi
      if [ "$(/usr/bin/openssl x509 -in "$cert" -noout -pubkey)" \
        != "$(/usr/bin/openssl pkey -in "$key" -pubout)" ]; then
        echo "error: $key is not the key of lib/codesign/certificate.pem" >&2
        echo "the secret on this mac is older than the certificate: make secrets" >&2
        exit 1
      fi
      fingerprint=$(/usr/bin/openssl x509 -in "$cert" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')

      mkdir $out
      lndir -silent ${package} $out
      rm $out/bin/${lib.escapeShellArg binary}

      app=$out/libexec/${lib.escapeShellArg name}.app
      mkdir -p "$app/Contents/MacOS"
      cp ${infoPlist} "$app/Contents/Info.plist"
      cp ${package}/bin/${lib.escapeShellArg binary} "$app/Contents/MacOS/"
      chmod u+w "$app/Contents/MacOS/"${lib.escapeShellArg binary}
      ln -s ../libexec/${lib.escapeShellArg name}.app/Contents/MacOS/${lib.escapeShellArg binary} \
        $out/bin/${lib.escapeShellArg binary}

      # codesign only signs from a keychain: one in the build directory,
      # holding the identity for as long as the signing takes
      export HOME=$TMPDIR
      keychain=$TMPDIR/sign.keychain-db
      password=build
      trap '/usr/bin/security delete-keychain "$keychain" 2>/dev/null || true' EXIT
      /usr/bin/openssl pkcs12 -export -inkey "$key" -in "$cert" \
        -passout pass:$password -out "$TMPDIR/identity.p12"
      /usr/bin/security create-keychain -p $password "$keychain"
      /usr/bin/security unlock-keychain -p $password "$keychain"
      /usr/bin/security set-keychain-settings "$keychain"
      /usr/bin/security import "$TMPDIR/identity.p12" -k "$keychain" -P $password \
        -f pkcs12 -T /usr/bin/codesign >/dev/null
      rm "$TMPDIR/identity.p12"
      /usr/bin/security set-key-partition-list -S apple-tool:,apple: -s \
        -k $password "$keychain" >/dev/null

      /usr/bin/codesign --sign "$fingerprint" --keychain "$keychain" --force \
        --identifier ${lib.escapeShellArg bundleId} "$app"

      /usr/bin/codesign --verify --strict "$app"
      requirement="designated => identifier \"${bundleId}\" and certificate leaf = H\"$(echo "$fingerprint" | tr A-F a-f)\""
      /usr/bin/codesign --display --requirements - "$app" 2>&1 | grep -qxF "$requirement" || {
        echo "error: the designated requirement is not: $requirement" >&2
        /usr/bin/codesign --display --requirements - "$app" >&2
        exit 1
      }
    ''
