# pushes the rendered packages, dashboards and cards to the home assistant os
# host over ssh (via the "Terminal & SSH" add-on), validates them through the
# api and reloads; an invalid config is rolled back before home assistant ever
# loads it
{ pkgs, config }:
let
  # scripts that wait for minutes or hours; a reload ends them halfway
  # (the window left open, the Roborock upstairs), so the deploy waits for them
  longScripts = with (import ./entities.nix).scripts; [
    airing
    roborockUpstairs
    sunrise
  ];
  # part:directory pairs, see targets in default.nix
  targets = pkgs.lib.concatStringsSep " " (
    pkgs.lib.mapAttrsToList (part: dir: "${part}:${dir}") config.targets
  );
in
pkgs.writeShellApplication {
  name = "home-assistant-deploy";

  runtimeInputs = with pkgs; [
    curl
    gnutar
    jq
    openssh
    sops
  ];

  # the snippets passed to remote are meant to expand on the host
  excludeShellChecks = [
    "SC2016"
    "SC2029"
  ];

  text = ''
    HA_URL=''${HA_URL:-https://home.florian-walter.ch}
    HA_SSH=''${HA_SSH:-root@192.168.128.100}
    HA_CONFIG_DIR=''${HA_CONFIG_DIR:-/homeassistant}

    staging="$HA_CONFIG_DIR/.nix-deploy"

    # decrypted once per boot (sops asks 1Password), then read from the
    # user's runtime dir (tmpfs, only readable by the user)
    # (no cache where there is none, e.g. macOS)
    runtime_dir=''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
    token_cache=
    if [ -d "$runtime_dir" ]; then
      token_cache="$runtime_dir/home-assistant-token"
    fi
    if [ -n "$token_cache" ] && [ -s "$token_cache" ]; then
      token=$(<"$token_cache")
    else
      token=$(sops -d --extract '["HOME_ASSISTANT_TOKEN"]' ${./secrets.yaml})
      if [ -n "$token_cache" ]; then
        (umask 077 && printf '%s' "$token" >"$token_cache") || true
      fi
    fi

    api() {
      curl -fsS -X POST \
        -H @<(printf 'Authorization: Bearer %s\n' "$token") \
        -H 'Content-Type: application/json' \
        "$HA_URL/api/$1" "''${@:2}"
    }

    remote() {
      ssh "$HA_SSH" "set -eu; config='$HA_CONFIG_DIR'; staging='$staging'; targets='${targets}'; $1"
    }

    # warnings that are not in the baseline make the upload fail, a package
    # home assistant rejects only shows up as a warning
    check() {
      local result
      result=$(api config/core/check_config) || return 1
      if [ "$(jq -r .result <<<"$result")" != valid ]; then
        jq -r '.errors // empty' <<<"$result" >&2
        return 1
      fi
      jq -r '.warnings // empty' <<<"$result"
    }

    # the long scripts running right now; fails (and so stops the deploy) when
    # home assistant can't be asked, a script it doesn't know yet isn't running
    running() {
      local script response busy=
      for script in ${pkgs.lib.concatStringsSep " " longScripts}; do
        response=$(curl -sS -w '\n%{http_code}' -H @<(printf 'Authorization: Bearer %s\n' "$token") "$HA_URL/api/states/$script") || return 1
        case "''${response##*$'\n'}" in
          200)
            case "$(jq -r .state <<<"''${response%$'\n'*}" 2>/dev/null)" in
              on) busy="$busy $script" ;;
              off) ;;
              # unavailable, or not the answer it should be
              *) return 1 ;;
            esac
            ;;
          404) ;;
          *) return 1 ;;
        esac
      done
      printf '%s' "$busy"
    }

    # a reload ends them halfway, so the deploy waits for them
    guard() {
      local busy
      busy=$(running) || { echo "could not ask home assistant which scripts are running" >&2; exit 1; }
      if [ -n "$busy" ] && [ -z "''${HA_FORCE:-}" ]; then
        echo "running:$busy; a reload would stop it halfway. Deploy once it is done, or with HA_FORCE=1" >&2
        exit 1
      fi
    }

    guard

    echo "checking the current configuration"
    baseline=$(check) || { echo "the current configuration is already invalid" >&2; exit 1; }

    remote '[ ! -e "$staging" ]' \
      || { echo "$staging is left over from an interrupted deploy, check and remove it" >&2; exit 1; }

    uploaded=
    rollback() {
      if [ -n "$uploaded" ]; then
        echo "rolling back" >&2
        # every target it can, even if one of them fails; the old files stay in
        # staging then
        remote '
          set +e
          failed=
          for target in $targets; do
            part=''${target%%:*}
            dir="$config/''${target#*:}"
            if [ -d "$staging/old/$part" ]; then
              rm -rf "$dir" && mv "$staging/old/$part" "$dir" || failed=1
            elif [ -e "$staging/old/$part.fresh" ]; then
              rm -rf "$dir" || failed=1
            fi
          done
          if [ -n "$failed" ]; then
            echo "could not roll back everything, the old files are in $staging/old" >&2
            exit 1
          fi
          rm -rf "$staging"
        '
      fi
    }
    trap rollback EXIT

    echo "uploading ${config} to $HA_SSH:$HA_CONFIG_DIR"
    uploaded=1
    tar -C ${config} --dereference --owner=0 --group=0 --mode=u+w -cf - . | remote '
      [ -f "$config/configuration.yaml" ] || { echo "no configuration.yaml in $config" >&2; exit 1; }
      rm -rf "$staging"
      mkdir -p "$staging/new" "$staging/old"
      # -m: the files get the time of the upload instead of the 1970 of the
      # store, home assistant only reads a yaml dashboard again once it is newer
      tar -m -C "$staging/new" -xf -
      for target in $targets; do
        part=''${target%%:*}
        dir="$config/''${target#*:}"
        mkdir -p "$(dirname "$dir")"
        if [ -d "$dir" ]; then mv "$dir" "$staging/old/$part"; else touch "$staging/old/$part.fresh"; fi
        mv "$staging/new/$part" "$dir"
      done
    '

    echo "checking the new configuration"
    warnings=$(check) || { echo "invalid configuration" >&2; exit 1; }
    if new=$(grep -vxF -f <(printf '%s\n' "$baseline") <<<"$warnings" | grep .); then
      printf '%s\n' "$new" >&2
      echo "the new configuration has warnings" >&2
      exit 1
    fi
    # one may have started while the upload was checked
    guard
    uploaded=
    # dashboards, frontend modules and packages/system.yaml are only read when
    # home assistant starts.
    # The new configuration is in place, a failed clean up must not keep it
    # from being reloaded (the next deploy stops at the left over staging)
    restart=$(remote '
      for file in dashboards.yaml system.yaml; do
        cmp -s "$staging/old/packages/$file" "$config/packages/nix/$file" || echo "$file"
      done
      rm -rf "$staging"
    ') || echo "could not clean up $staging" >&2

    echo "reloading"
    api services/homeassistant/reload_all -d '{}' >/dev/null
    if [ -n "$restart" ]; then
      echo "changed: ''${restart//$'\n'/ }; restart home assistant to load them"
    fi
  '';
}
