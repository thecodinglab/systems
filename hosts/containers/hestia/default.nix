{ config, ... }:
let
  withAutoUpdate =
    container:
    container
    // {
      labels = (container.labels or { }) // {
        "io.containers.autoupdate" = "registry";
      };
    };
in
{
  system.stateVersion = "23.11";

  imports = [ ../common.nix ];

  networking.hostName = "hestia";

  custom.proxy.enable = true;

  services.nginx.virtualHosts."teslamate.thecodinglab.ch".locations = {
    "/grafana" = {
      proxyPass = "http://127.0.0.1:3000";
      proxyWebsockets = true;
    };
    "/" = {
      proxyPass = "http://127.0.0.1:4000";
      proxyWebsockets = true;
    };
  };

  # teslamate only reads the key from the environment (no _FILE variant). it
  # encrypts the tokens in private.tokens with it, so changing the key requires
  # re-encrypting them (decrypt with the old key, encrypt with the new one)
  sops = {
    secrets.teslamate_encryption_key.sopsFile = ./secrets.yaml;
    templates."teslamate-core.env" = {
      content = ''
        ENCRYPTION_KEY=${config.sops.placeholder.teslamate_encryption_key}
      '';
      restartUnits = [ "podman-teslamate-core.service" ];
    };
  };

  virtualisation.oci-containers.containers = {
    teslamate-core = withAutoUpdate {
      hostname = "teslamate-core";
      image = "docker.io/teslamate/teslamate:latest";
      autoStart = true;

      dependsOn = [
        "teslamate-postgres"
        "teslamate-mqtt"
        "teslamate-grafana"
      ];

      environmentFiles = [ config.sops.templates."teslamate-core.env".path ];
      environment = {
        DATABASE_USER = "teslamate";
        DATABASE_PASS = "teslamate";
        DATABASE_NAME = "teslamate";
        # FIXME: for some reason teslamate is unable to resolve the hostname
        #        (podman issue?)
        DATABASE_HOST = "10.88.0.4";
        MQTT_HOST = "10.88.0.3";
      };

      ports = [ "127.0.0.1:4000:4000" ];
    };

    teslamate-postgres = withAutoUpdate {
      hostname = "teslamate-postgres";
      image = "docker.io/postgres:17";
      autoStart = true;

      environment = {
        POSTGRES_USER = "teslamate";
        POSTGRES_PASSWORD = "teslamate";
        POSTGRES_DB = "teslamate";
      };
      volumes = [ "teslamate-postgres-17-data:/var/lib/postgresql/data" ];

      extraOptions = [ "--ip=10.88.0.4" ];
    };

    teslamate-grafana = withAutoUpdate {
      hostname = "teslamate-grafana";
      image = "docker.io/teslamate/grafana:latest";
      autoStart = true;

      dependsOn = [ "teslamate-postgres" ];

      environment = {
        DATABASE_USER = "teslamate";
        DATABASE_PASS = "teslamate";
        DATABASE_NAME = "teslamate";
        # FIXME: for some reason grafana is unable to resolve the hostname
        #        (podman issue?)
        DATABASE_HOST = "10.88.0.4";

        GF_AUTH_ANONYMOUS_ENABLED = "true";
        GF_SERVER_DOMAIN = "teslamate.thecodinglab.ch";
        GF_SERVER_ROOT_URL = "%(protocol)s://%(domain)s/grafana";
        GF_SERVER_SERVE_FROM_SUB_PATH = "true";
      };
      ports = [ "127.0.0.1:3000:3000" ];
      volumes = [ "teslamate-grafana-data:/var/lib/grafana" ];
    };

    teslamate-mqtt = withAutoUpdate {
      hostname = "teslamate-mqtt";
      image = "docker.io/eclipse-mosquitto:2";
      cmd = [
        "mosquitto"
        "-c"
        "/mosquitto-no-auth.conf"
      ];
      autoStart = true;

      volumes = [
        "teslamate-misquitto-config:/mosquitto/config"
        "teslamate-misquitto-data:/mosquitto/data"
      ];

      extraOptions = [ "--ip=10.88.0.3" ];
    };
  };
}
