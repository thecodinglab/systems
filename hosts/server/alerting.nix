{ config, pkgs, ... }:
let
  inherit (config.services.prometheus) exporters;

  # where the node exporter's textfile collector picks up extra metrics
  textfileDir = "/var/lib/prometheus-node-exporter-text";

  # the incus containers, scraped across the router (see hosts/containers/common.nix)
  containers = {
    hermes = "172.16.0.132";
    apollo = "172.16.0.233";
    hestia = "172.16.0.92";
  };

  # alert rules, as JSON (a subset of YAML)
  rules = builtins.toJSON {
    groups = [
      {
        name = "server";
        rules = [
          {
            alert = "InstanceDown";
            expr = "up == 0";
            "for" = "5m";
            annotations.summary = "{{ $labels.instance }} ({{ $labels.job }}) is unreachable";
          }
          {
            alert = "SystemdUnitFailed";
            expr = ''node_systemd_unit_state{state="failed"} == 1'';
            "for" = "5m";
            annotations.summary = "{{ $labels.name }} failed on {{ $labels.instance }}";
          }
          {
            alert = "FilesystemAlmostFull";
            # the server also sees the container volumes under /var/lib/incus,
            # those are reported by the containers' own exporters
            expr = ''
              node_filesystem_avail_bytes{fstype=~"ext4|btrfs|xfs|vfat", mountpoint!~"/var/lib/incus/.*"}
                / node_filesystem_size_bytes{fstype=~"ext4|btrfs|xfs|vfat", mountpoint!~"/var/lib/incus/.*"} < 0.10
            '';
            "for" = "15m";
            annotations.summary = "{{ $labels.mountpoint }} on {{ $labels.instance }} has {{ $value | humanizePercentage }} left";
          }
          {
            # the container volumes are overcommitted on the thin pool; when it
            # fills up, every container's writes fail at once
            alert = "ThinPoolAlmostFull";
            expr = "node_lvm_thin_data_percent > 85 or node_lvm_thin_metadata_percent > 80";
            "for" = "15m";
            annotations.summary = "thin pool {{ $labels.vg }}/{{ $labels.lv }} is {{ $value }}% full";
          }
          {
            # lvm-thin-metrics keeps the last good file when lvs fails, so a
            # missing or stale value means the collection itself is broken
            alert = "ThinPoolMetricsMissing";
            expr = ''absent(node_lvm_thin_data_percent) or time() - node_textfile_mtime_seconds{file=~".*lvm.prom"} > 600'';
            "for" = "10m";
            annotations.summary = "thin pool usage hasn't been collected for 10 minutes (see lvm-thin-metrics.service)";
          }
          {
            alert = "SmartFailing";
            expr = "smartctl_device_smart_status != 1 or smartctl_device_critical_warning > 0";
            "for" = "5m";
            annotations.summary = "SMART reports a failing disk: {{ $labels.device }}";
          }
          {
            alert = "SsdWornOut";
            expr = "smartctl_device_percentage_used > 90";
            annotations.summary = "{{ $labels.device }} has used {{ $value }}% of its rated endurance";
          }
        ];
      }
    ];
  };
in
{
  # LoadCredential copies the secret at start, so a new webhook needs a restart
  sops.secrets.alertmanager_discord_webhook.restartUnits = [ "alertmanager.service" ];

  services.prometheus = {
    ruleFiles = [ (pkgs.writeText "server-alerts.json" rules) ];

    alertmanagers = [
      {
        static_configs = [
          { targets = [ "localhost:${toString config.services.prometheus.alertmanager.port}" ]; }
        ];
      }
    ];

    scrapeConfigs = [
      {
        job_name = "smartctl";
        static_configs = [
          {
            targets = [ "localhost:${toString exporters.smartctl.port}" ];
            labels.instance = "server";
          }
        ];
      }
      {
        job_name = "containers";
        static_configs = map (name: {
          targets = [ "${containers.${name}}:9100" ];
          labels.instance = name;
        }) (builtins.attrNames containers);
      }
    ];

    exporters = {
      smartctl.enable = true;
      node.extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];
    };

    alertmanager = {
      enable = true;
      listenAddress = "localhost";
      # single instance, no gossip with peers
      extraFlags = [ "--cluster.listen-address=" ];

      configuration = {
        route = {
          receiver = "discord";
          group_by = [
            "alertname"
            "instance"
          ];
          group_wait = "30s";
          group_interval = "5m";
          repeat_interval = "12h";
        };
        receivers = [
          {
            name = "discord";
            discord_configs = [
              {
                webhook_url_file = "/run/credentials/alertmanager.service/discord-webhook";
                send_resolved = true;
              }
            ];
          }
        ];
      };
    };
  };

  # alertmanager runs as a DynamicUser, so hand it the webhook as a credential
  # instead of making the sops secret readable
  systemd.services.alertmanager.serviceConfig.LoadCredential = [
    "discord-webhook:${config.sops.secrets.alertmanager_discord_webhook.path}"
  ];

  # thin pool usage for the node exporter's textfile collector
  systemd.tmpfiles.rules = [ "d ${textfileDir} 0755 root root -" ];
  systemd.services.lvm-thin-metrics = {
    path = [
      pkgs.lvm2
      pkgs.gawk
    ];
    serviceConfig.Type = "oneshot";
    environment.LC_ALL = "C";
    # on failure the previous file stays in place and goes stale, which
    # ThinPoolMetricsMissing picks up
    script = ''
      set -o pipefail
      lvs --noheadings --separator ' ' -o vg_name,lv_name,lv_attr,data_percent,metadata_percent \
        | awk '$3 ~ /^t/ {
            if ($4 !~ /^[0-9.]+$/ || $5 !~ /^[0-9.]+$/) exit 1
            printf "node_lvm_thin_data_percent{vg=\"%s\",lv=\"%s\"} %s\n", $1, $2, $4
            printf "node_lvm_thin_metadata_percent{vg=\"%s\",lv=\"%s\"} %s\n", $1, $2, $5
          }' > ${textfileDir}/lvm.prom.tmp
      test -s ${textfileDir}/lvm.prom.tmp
      mv ${textfileDir}/lvm.prom.tmp ${textfileDir}/lvm.prom
    '';
  };
  systemd.timers.lvm-thin-metrics = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1m";
      OnUnitActiveSec = "1m";
    };
  };
}
