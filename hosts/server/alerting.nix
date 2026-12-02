{ config, pkgs, ... }:
let
  inherit (config.services.prometheus) exporters;

  # where the node exporter's textfile collector picks up extra metrics
  textfileDir = "/var/lib/prometheus-node-exporter-text";

  # the incus containers, scraped across the router (see hosts/containers/common.nix;
  # aphrodite lives in its own repo, its exporter is in nix/system.nix there)
  containers = {
    hermes = "172.16.0.132";
    apollo = "172.16.0.233";
    hestia = "172.16.0.92";
    aphrodite = "172.16.0.52";
  };

  # alert rules, as JSON (a subset of YAML)
  #
  # The Discord template (discordTemplate below) builds each message from
  # these annotations:
  #   summary      title while firing, a plain sentence
  #   resolved     title once it's over
  #   description  optional detail under the title
  #   command      optional first thing to run, shown as a code block
  # Commands run from a workstation: `server` and the containers are ssh hosts
  # there (modules/home-manager/ssh.nix), and nix on the server has sudo
  # without a password.
  rules = builtins.toJSON {
    groups = [
      {
        name = "server";
        rules = [
          {
            alert = "InstanceDown";
            expr = "up == 0";
            "for" = "5m";
            # the containers are scraped as a whole, the server per exporter
            annotations = {
              summary = ''{{ if eq $labels.job "containers" }}{{ $labels.instance }}{{ else }}The {{ $labels.job }} exporter on {{ $labels.instance }}{{ end }} is unreachable'';
              resolved = ''{{ if eq $labels.job "containers" }}{{ $labels.instance }}{{ else }}The {{ $labels.job }} exporter on {{ $labels.instance }}{{ end }} is reachable again'';
              description = "Until it's back, alerts that depend on its metrics can't fire.";
              command = ''{{ if eq $labels.job "containers" }}ssh server incus info {{ $labels.instance }}{{ else }}ssh server systemctl status prometheus-{{ $labels.job }}-exporter{{ end }}'';
            };
          }
          {
            alert = "SystemdUnitFailed";
            expr = ''node_systemd_unit_state{state="failed"} == 1'';
            "for" = "5m";
            annotations = {
              summary = "{{ $labels.name }} failed on {{ $labels.instance }}";
              resolved = "{{ $labels.name }} on {{ $labels.instance }} recovered";
              command = "ssh {{ $labels.instance }} journalctl -u {{ $labels.name }} -n 50";
            };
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
            annotations = {
              summary = "{{ $labels.mountpoint }} on {{ $labels.instance }} is almost full";
              resolved = "{{ $labels.mountpoint }} on {{ $labels.instance }} has space again";
              # "19.1Gi" -> "19.1 GiB"
              description = ''{{ with printf "node_filesystem_avail_bytes{instance='%s',mountpoint='%s'}" $labels.instance $labels.mountpoint | query }}{{ . | first | value | humanize1024 | reReplaceAll "^([0-9.]+)(.*)$" "$1 ''${2}B" }}{{ end }} left of {{ with printf "node_filesystem_size_bytes{instance='%s',mountpoint='%s'}" $labels.instance $labels.mountpoint | query }}{{ . | first | value | humanize1024 | reReplaceAll "^([0-9.]+)(.*)$" "$1 ''${2}B" }}{{ end }}.'';
              command = "ssh {{ $labels.instance }} '{{ if eq $labels.instance \"server\" }}sudo {{ end }}du -xh -d1 {{ $labels.mountpoint }} | sort -h | tail'";
            };
          }
          {
            # the container volumes are overcommitted on the thin pool; when it
            # fills up, every container's writes fail at once
            alert = "ThinPoolAlmostFull";
            expr = "node_lvm_thin_data_percent > 85 or node_lvm_thin_metadata_percent > 80";
            "for" = "15m";
            annotations = {
              summary = "Thin pool {{ $labels.vg }}/{{ $labels.lv }} is almost full";
              resolved = "Thin pool {{ $labels.vg }}/{{ $labels.lv }} has space again";
              description = ''Data {{ with printf "node_lvm_thin_data_percent{vg='%s',lv='%s'}" $labels.vg $labels.lv | query }}{{ . | first | value | printf "%.0f" }}{{ end }}% and metadata {{ with printf "node_lvm_thin_metadata_percent{vg='%s',lv='%s'}" $labels.vg $labels.lv | query }}{{ . | first | value | printf "%.0f" }}{{ end }}% used. Once either is full, writes fail in every container.'';
              command = "ssh server sudo lvs {{ $labels.vg }}";
            };
          }
          {
            # lvm-thin-metrics keeps the last good file when lvs fails, so a
            # missing or stale value means the collection itself is broken
            alert = "ThinPoolMetricsMissing";
            expr = ''absent(node_lvm_thin_data_percent) or time() - node_textfile_mtime_seconds{file=~".*lvm.prom"} > 600'';
            "for" = "10m";
            annotations = {
              summary = "Thin pool usage isn't being collected";
              resolved = "Thin pool usage is being collected again";
              description = "Until it is, a filling thin pool goes unnoticed.";
              command = "ssh server journalctl -u lvm-thin-metrics.service -n 50";
            };
          }
          {
            alert = "SmartFailing";
            expr = "smartctl_device_smart_status != 1 or smartctl_device_critical_warning > 0";
            "for" = "5m";
            annotations = {
              summary = "Disk {{ $labels.device }} is failing";
              resolved = "Disk {{ $labels.device }} no longer reports a failure";
              description = "SMART reports a failure. Back up what's on it and plan a replacement.";
              command = "ssh server sudo smartctl -a /dev/{{ $labels.device }}";
            };
          }
          {
            alert = "SsdWornOut";
            expr = "smartctl_device_percentage_used > 90";
            annotations = {
              summary = "Disk {{ $labels.device }} has used {{ $value }}% of its rated endurance";
              resolved = "Disk {{ $labels.device }} is below 90% of its rated endurance";
              description = "It may start failing soon. Plan a replacement.";
              command = "ssh server sudo smartctl -a /dev/{{ $labels.device }}";
            };
          }
        ];
      }
    ];
  };

  # Discord embeds: the title is plain text and alertmanager colors the stripe
  # (red firing, green resolved); the description takes markdown, where
  # <t:UNIX:R> shows as a relative time in the reader's timezone that stays
  # current
  discordTemplate = pkgs.writeText "discord.tmpl" ''
    {{ define "discord.alert.title" -}}
    {{ if eq .Status "resolved" -}}
    {{ or .Annotations.resolved (printf "Resolved: %s" (or .Annotations.summary .Labels.alertname)) }}
    {{- else -}}
    {{ or .Annotations.summary .Labels.alertname }}
    {{- end }}
    {{- end }}

    {{ define "discord.alert.body" -}}
    {{ if eq .Status "resolved" -}}
    Lasted {{ .EndsAt.Sub .StartsAt | humanizeDuration | reReplaceAll " [0-9.]+s$" "" }}, until <t:{{ .EndsAt.Unix }}:t>.
    {{- else -}}
    {{ with .Annotations.description }}{{ . }}
    {{ end -}}
    Started <t:{{ .StartsAt.Unix }}:R>
    {{- with .Annotations.command }}
    ```
    {{ . }}
    ```
    {{- end }}
    {{- end }}
    {{- end }}

    {{/* route.group_by makes it one alert per message; several are only a fallback */}}
    {{ define "discord.title" -}}
    {{ if eq (len .Alerts) 1 -}}
    {{ template "discord.alert.title" (index .Alerts 0) }}
    {{- else -}}
    {{ len .Alerts.Firing }} firing, {{ len .Alerts.Resolved }} resolved
    {{- end }}
    {{- end }}

    {{ define "discord.message" -}}
    {{ if eq (len .Alerts) 1 -}}
    {{ template "discord.alert.body" (index .Alerts 0) }}
    {{- else -}}
    {{ range $i, $alert := .Alerts }}{{ if $i }}

    {{ end }}**{{ template "discord.alert.title" $alert }}**
    {{ template "discord.alert.body" $alert }}{{ end }}
    {{- end }}
    {{- end }}
  '';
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
        templates = [ "${discordTemplate}" ];
        route = {
          receiver = "discord";
          # every alert gets its own message, so each red one is answered by
          # a green one
          group_by = [ "..." ];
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
                title = ''{{ template "discord.title" . }}'';
                message = ''{{ template "discord.message" . }}'';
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
