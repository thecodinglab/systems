# The Grafana dashboard for the server and its containers, provisioned in
# default.nix. It answers "is anything wrong, and where?" first, then shows
# the trends behind it.
#
# Conventions:
#   - every machine keeps one color on every panel (machineColors)
#   - green, orange and red only ever mean status, and the thresholds are the
#     ones in alerting.nix, so a red bar here is an alert in Discord there
#   - the containers see the host's CPU, load, disks and sensors through
#     /proc, so those are only shown for the server; memory (lxcfs), their own
#     volume, eth0 and systemd are theirs
{ lib }:
let
  datasource = {
    type = "prometheus";
    uid = "\${datasource}";
  };

  # validated as a categorical palette (CVD-safe in this order) against
  # Grafana's dark panel background
  machineColors = {
    server = "#338ced";
    hermes = "#e76624";
    apollo = "#00a888";
    hestia = "#d28e05";
    aphrodite = "#e24d8b";
  };

  colorOverrides = lib.mapAttrsToList (name: color: {
    matcher = {
      id = "byName";
      options = name;
    };
    properties = [
      {
        id = "color";
        value = {
          mode = "fixed";
          fixedColor = color;
        };
      }
    ];
  }) machineColors;

  fixedColor = color: {
    mode = "fixed";
    fixedColor = color;
  };

  # base is "nothing to report", then the alert levels
  thresholds = steps: {
    mode = "absolute";
    steps = [
      {
        color = "text";
        value = null;
      }
    ]
    ++ steps;
  };

  # usage that alerts at 90% (FilesystemAlmostFull: less than 10% left)
  filesystemThresholds = thresholds [
    {
      color = "orange";
      value = 0.8;
    }
    {
      color = "red";
      value = 0.9;
    }
  ];

  query =
    refId: expr: extra:
    { inherit refId expr datasource; } // extra;
  instant = refId: expr: query refId expr { instant = true; };
  table =
    refId: expr:
    query refId expr {
      instant = true;
      format = "table";
    };
  series =
    refId: legendFormat: expr:
    query refId expr {
      inherit legendFormat;
      range = true;
    };

  override = name: properties: {
    matcher = {
      id = "byName";
      options = name;
    };
    properties = lib.mapAttrsToList (id: value: { inherit id value; }) properties;
  };

  textMappings = values: [
    {
      type = "value";
      options = lib.mapAttrs (_: text: { inherit text; }) values;
    }
  ];

  row = title: y: {
    type = "row";
    inherit title;
    collapsed = false;
    panels = [ ];
    gridPos = {
      inherit y;
      x = 0;
      w = 24;
      h = 1;
    };
  };

  timeseries =
    {
      title,
      description ? "",
      gridPos,
      targets,
      unit,
      min ? 0,
      max ? null,
      legend ? true,
      overrides ? colorOverrides,
      transformations ? [ ],
    }:
    {
      type = "timeseries";
      inherit
        title
        description
        gridPos
        targets
        transformations
        ;
      fieldConfig = {
        defaults = {
          inherit unit min;
          color = fixedColor machineColors.server;
          custom = {
            drawStyle = "line";
            lineInterpolation = "linear";
            lineWidth = 2;
            fillOpacity = 8;
            gradientMode = "none";
            showPoints = "never";
            spanNulls = false;
            axisBorderShow = false;
            axisCenteredZero = false;
            axisPlacement = "auto";
            axisLabel = "";
            thresholdsStyle.mode = "off";
          };
        }
        // lib.optionalAttrs (max != null) { inherit max; };
        inherit overrides;
      };
      options = {
        legend = {
          showLegend = legend;
          displayMode = "list";
          placement = "bottom";
          calcs = [ ];
        };
        tooltip = {
          mode = "multi";
          sort = "desc";
        };
      };
    };

  stat =
    {
      title,
      description ? "",
      gridPos,
      targets,
      unit ? "none",
      decimals ? null,
      mappings ? [ ],
      thresholds ? {
        mode = "absolute";
        steps = [
          {
            color = "text";
            value = null;
          }
        ];
      },
      noValue ? "No data",
      textMode ? "value",
      colorMode ? "value",
      textSize ? 28,
    }:
    {
      type = "stat";
      inherit
        title
        description
        gridPos
        targets
        ;
      fieldConfig = {
        defaults = {
          inherit
            unit
            mappings
            thresholds
            noValue
            ;
          color.mode = "thresholds";
        }
        // lib.optionalAttrs (decimals != null) { inherit decimals; };
        overrides = [ ];
      };
      options = {
        reduceOptions = {
          values = false;
          calcs = [ "lastNotNull" ];
          fields = "";
        };
        inherit textMode colorMode;
        graphMode = "none";
        justifyMode = "center";
        orientation = "horizontal";
        wideLayout = true;
        showPercentChange = false;
      }
      // lib.optionalAttrs (textSize != null) {
        text = {
          titleSize = textSize;
          valueSize = textSize;
        };
      };
    };

  # joins instant table queries on one label and keeps only that label, the
  # listed labels and the query values, renamed; hidden labels are only there
  # to sort by
  joinedTable =
    {
      by,
      keep ? [ ],
      hidden ? [ ],
      columns,
      sortBy,
    }:
    [
      {
        id = "joinByField";
        options = {
          byField = by;
          mode = "outer";
        };
      }
      {
        id = "filterFieldsByName";
        options.include.names = [ by ] ++ keep ++ hidden ++ builtins.attrNames columns;
      }
      {
        id = "sortBy";
        options.sort = [ sortBy ];
      }
      {
        id = "organize";
        options = {
          indexByName = lib.listToAttrs (
            lib.imap0 (i: name: lib.nameValuePair name i) ([ by ] ++ keep ++ builtins.attrNames columns)
          );
          renameByName = columns;
          excludeByName = lib.genAttrs hidden (_: true);
        };
      }
    ];

  # One query per alert, worded like its Discord title (the summary
  # annotations in alerting.nix); anything not listed shows its name
  knownAlerts = {
    InstanceDown = "{{instance}} is unreachable";
    SystemdUnitFailed = "{{name}} failed on {{instance}}";
    FilesystemAlmostFull = "{{mountpoint}} on {{instance}} is almost full";
    ThinPoolAlmostFull = "Thin pool {{vg}}/{{lv}} is almost full";
    ThinPoolMetricsMissing = "Thin pool usage isn't being collected";
    SmartFailing = "Disk {{device}} is failing";
    SsdWornOut = "Disk {{device}} is wearing out";
  };

  # a filesystem mounted in several places (/ and /nix/store) fires once per
  # mountpoint, but it's one problem: keep / or else any one per device
  firing =
    name:
    let
      alerts = ''ALERTS{alertstate="firing", alertname="${name}"}'';
      root = ''ALERTS{alertstate="firing", alertname="${name}", mountpoint="/"}'';
    in
    if name == "FilesystemAlmostFull" then
      "${root} or (topk by (instance, device) (1, ${alerts}) unless on (instance, device) ${root})"
    else
      alerts;

  alertTargets =
    lib.imap0 (
      i: name:
      query "A${toString i}" (firing name) {
        instant = true;
        legendFormat = knownAlerts.${name};
      }
    ) (builtins.attrNames knownAlerts)
    ++ [
      (query "other"
        ''ALERTS{alertstate="firing", alertname!~"${lib.concatStringsSep "|" (builtins.attrNames knownAlerts)}"}''
        {
          instant = true;
          legendFormat = "{{alertname}}";
        }
      )
      (query "clear" ''vector(0) unless on() ALERTS{alertstate="firing"}'' {
        instant = true;
        legendFormat = "All clear";
      })
    ];

  # network interfaces that carry real traffic: the server's two ports
  # (eno2np1 is the containers' bridge) and the containers' own
  nics = ''device=~"eno1np0|eno2np1|eth0"'';

  panels = [
    #######################
    # At a glance         #
    #######################

    (stat {
      title = "Alerts";
      description = "What's firing right now, worded like the Discord messages. Pending alerts aren't shown.";
      gridPos = {
        x = 0;
        y = 0;
        w = 7;
        h = 8;
      };
      targets = alertTargets;
      textMode = "name";
      textSize = 20;
      thresholds = {
        mode = "absolute";
        steps = [
          {
            color = "green";
            value = null;
          }
          {
            color = "red";
            value = 1;
          }
        ];
      };
    })

    {
      type = "table";
      title = "Machines";
      description = "The server and its containers, now. Memory and network on the server include what its containers use.";
      gridPos = {
        x = 7;
        y = 0;
        w = 17;
        h = 8;
      };
      targets = [
        (table "A" ''max by (instance, job) (up{job=~"node|containers"})'')
        (table "B" "max by (instance) (node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes)")
        (table "C" ''max by (instance) (1 - node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})'')
        (table "D" "sum by (instance) (rate(node_network_receive_bytes_total{${nics}}[5m]) + rate(node_network_transmit_bytes_total{${nics}}[5m]))")
        (table "E" ''sum by (instance) (node_systemd_unit_state{state="failed"})'')
      ];
      # the host first, then the containers by name
      transformations = joinedTable {
        by = "instance";
        hidden = [ "job" ];
        columns = {
          "Value #A" = "State";
          "Value #B" = "Memory in use";
          "Value #C" = "Disk used";
          "Value #D" = "Network";
          "Value #E" = "Failed services";
        };
        sortBy = {
          field = "job";
          desc = true;
        };
      };
      fieldConfig = {
        defaults = {
          custom = {
            align = "auto";
            cellOptions.type = "auto";
            inspect = false;
          };
          color.mode = "thresholds";
          thresholds = thresholds [ ];
        };
        overrides = [
          (override "instance" {
            displayName = "Machine";
            "custom.width" = 140;
          })
          (override "State" {
            mappings = [
              {
                type = "value";
                options = {
                  "1" = {
                    text = "Online";
                    color = "green";
                  };
                  "0" = {
                    text = "Unreachable";
                    color = "red";
                  };
                };
              }
            ];
            "custom.cellOptions".type = "color-text";
            "custom.width" = 130;
          })
          (override "Memory in use" {
            unit = "bytes";
            decimals = 1;
          })
          (override "Disk used" {
            unit = "percentunit";
            min = 0;
            max = 1;
            decimals = 0;
            thresholds = filesystemThresholds;
            "custom.cellOptions" = {
              type = "gauge";
              mode = "basic";
              valueDisplayMode = "text";
            };
          })
          (override "Network" {
            unit = "Bps";
            decimals = 1;
          })
          (override "Failed services" {
            mappings = textMappings { "0" = "None"; };
            thresholds = thresholds [
              {
                color = "red";
                value = 1;
              }
            ];
            "custom.cellOptions".type = "color-text";
          })
        ];
      };
      options = {
        showHeader = true;
        cellHeight = "md";
        footer.show = false;
      };
    }

    #######################
    # Server              #
    #######################

    (row "Server" 8)

    (timeseries {
      title = "CPU";
      description = "Share of the 20 threads in use, shared by the server and its containers.";
      gridPos = {
        x = 0;
        y = 9;
        w = 8;
        h = 8;
      };
      targets = [
        (series "A" "Busy"
          ''1 - avg(rate(node_cpu_seconds_total{instance="server", mode="idle"}[$__rate_interval]))''
        )
      ];
      unit = "percentunit";
      max = 1;
      legend = false;
    })

    (timeseries {
      title = "Memory";
      description = "Memory in use, including the containers. The scale ends at the installed memory.";
      gridPos = {
        x = 8;
        y = 9;
        w = 8;
        h = 8;
      };
      targets = [
        (series "A" "In use"
          ''node_memory_MemTotal_bytes{instance="server"} - node_memory_MemAvailable_bytes{instance="server"}''
        )
        (series "total" "Installed" ''node_memory_MemTotal_bytes{instance="server"}'')
      ];
      # the installed memory becomes the top of the scale instead of a line
      transformations = [
        {
          id = "configFromData";
          options = {
            configRefId = "total";
            mappings = [
              {
                fieldName = "Installed";
                handlerKey = "max";
                reducerId = "lastNotNull";
              }
            ];
          };
        }
      ];
      unit = "bytes";
      legend = false;
    })

    (timeseries {
      title = "Network";
      description = "Both ports, so the containers' traffic is included. Received above the line, sent below.";
      gridPos = {
        x = 16;
        y = 9;
        w = 8;
        h = 8;
      };
      targets = [
        (series "A" "Received"
          ''sum(rate(node_network_receive_bytes_total{instance="server", device=~"eno.*"}[$__rate_interval]))''
        )
        (series "B" "Sent"
          ''sum(rate(node_network_transmit_bytes_total{instance="server", device=~"eno.*"}[$__rate_interval]))''
        )
      ];
      unit = "Bps";
      min = null;
      # same machine, same color: the line style tells them apart
      overrides = [
        (override "Sent" {
          "custom.transform" = "negative-Y";
          "custom.fillOpacity" = 0;
          "custom.lineStyle" = {
            fill = "dash";
            dash = [
              6
              4
            ];
          };
        })
      ];
    })

    #######################
    # Containers          #
    #######################

    (row "Containers" 17)

    (timeseries {
      title = "Memory";
      description = "Memory each container uses, as lxcfs reports it.";
      gridPos = {
        x = 0;
        y = 18;
        w = 12;
        h = 8;
      };
      targets = [
        (series "A" "{{instance}}"
          ''node_memory_MemTotal_bytes{job="containers"} - node_memory_MemAvailable_bytes{job="containers"}''
        )
      ];
      unit = "bytes";
    })

    (timeseries {
      title = "Network";
      description = "Sent and received combined, on each container's eth0.";
      gridPos = {
        x = 12;
        y = 18;
        w = 12;
        h = 8;
      };
      targets = [
        (series "A" "{{instance}}"
          ''sum by (instance) (rate(node_network_receive_bytes_total{job="containers", device="eth0"}[$__rate_interval]) + rate(node_network_transmit_bytes_total{job="containers", device="eth0"}[$__rate_interval]))''
        )
      ];
      unit = "Bps";
    })

    #######################
    # Storage             #
    #######################

    (row "Storage" 26)

    {
      type = "bargauge";
      title = "Space used";
      description = "Everything that can fill up. Orange and red are where the FilesystemAlmostFull and ThinPoolAlmostFull alerts sit; the container volumes share the thin pool, which is overcommitted.";
      gridPos = {
        x = 0;
        y = 27;
        w = 10;
        h = 9;
      };
      targets = [
        (query "A"
          ''1 - node_filesystem_avail_bytes{instance="server", mountpoint="/"} / node_filesystem_size_bytes{instance="server", mountpoint="/"}''
          {
            instant = true;
            legendFormat = "System disk";
          }
        )
        (query "B"
          ''1 - node_filesystem_avail_bytes{instance="server", mountpoint="/boot"} / node_filesystem_size_bytes{instance="server", mountpoint="/boot"}''
          {
            instant = true;
            legendFormat = "Boot partition";
          }
        )
        (query "C" "max(node_lvm_thin_data_percent) / 100" {
          instant = true;
          legendFormat = "Thin pool data";
        })
        (query "D" "max(node_lvm_thin_metadata_percent) / 100" {
          instant = true;
          legendFormat = "Thin pool metadata";
        })
        (query "E"
          ''1 - node_filesystem_avail_bytes{job="containers", mountpoint="/"} / node_filesystem_size_bytes{job="containers", mountpoint="/"}''
          {
            instant = true;
            legendFormat = "{{instance}}";
          }
        )
      ];
      fieldConfig = {
        defaults = {
          unit = "percentunit";
          min = 0;
          max = 1;
          decimals = 0;
          color.mode = "thresholds";
          thresholds = filesystemThresholds;
        };
        overrides = [
          (override "Thin pool data" {
            thresholds = thresholds [
              {
                color = "orange";
                value = 0.75;
              }
              {
                color = "red";
                value = 0.85;
              }
            ];
          })
          (override "Thin pool metadata" {
            thresholds = thresholds [
              {
                color = "orange";
                value = 0.7;
              }
              {
                color = "red";
                value = 0.8;
              }
            ];
          })
        ];
      };
      options = {
        reduceOptions = {
          values = false;
          calcs = [ "lastNotNull" ];
          fields = "";
        };
        orientation = "horizontal";
        displayMode = "basic";
        valueMode = "text";
        namePlacement = "left";
        showUnfilled = true;
        sizing = "manual";
        minVizHeight = 16;
        maxVizHeight = 16;
        minVizWidth = 8;
        legend.showLegend = false;
      };
    }

    {
      type = "table";
      title = "Disks";
      description = "What SMART reports for each drive. Wear is the share of rated endurance used, which only SSDs report.";
      gridPos = {
        x = 10;
        y = 27;
        w = 14;
        h = 9;
      };
      targets = [
        # the family ("Seagate IronWolf") where smartctl knows it, else the
        # model ("Samsung SSD 980 PRO 1TB")
        (table "A" ''
          max by (device, model_family) (smartctl_device{model_family!="unknown"})
            or max by (device, model_family) (label_replace(smartctl_device{model_family="unknown"}, "model_family", "$1", "model_name", "(.*)"))
        '')
        (table "B" "max by (device) (smartctl_device_capacity_bytes)")
        (table "C" ''max by (device) (smartctl_device_temperature{temperature_type="current"})'')
        (table "D" "max by (device) (smartctl_device_power_on_seconds) / 31557600")
        (table "E" "min by (device) (smartctl_device_smart_status)")
        (table "F" "max by (device) (smartctl_device_percentage_used) / 100")
      ];
      transformations = joinedTable {
        by = "device";
        keep = [ "model_family" ];
        columns = {
          "Value #B" = "Size";
          "Value #C" = "Temperature";
          "Value #D" = "Powered on";
          "Value #E" = "Health";
          "Value #F" = "Wear";
        };
        sortBy = {
          field = "device";
          desc = false;
        };
      };
      fieldConfig = {
        defaults = {
          custom = {
            align = "auto";
            cellOptions.type = "auto";
            inspect = false;
          };
          color.mode = "thresholds";
          thresholds = thresholds [ ];
        };
        overrides = [
          (override "device" {
            displayName = "Disk";
            "custom.width" = 90;
          })
          (override "model_family" { displayName = "Model"; })
          (override "Size" {
            unit = "decbytes";
            decimals = 0;
            "custom.width" = 90;
          })
          (override "Temperature" {
            unit = "celsius";
            decimals = 0;
            "custom.width" = 120;
          })
          (override "Powered on" {
            unit = "suffix: years";
            decimals = 1;
            "custom.width" = 120;
          })
          (override "Health" {
            mappings = [
              {
                type = "value";
                options = {
                  "1" = {
                    text = "Passed";
                    color = "green";
                  };
                  "0" = {
                    text = "Failing";
                    color = "red";
                  };
                };
              }
            ];
            "custom.cellOptions".type = "color-text";
            "custom.width" = 90;
          })
          # SsdWornOut fires at 90%
          (override "Wear" {
            unit = "percentunit";
            decimals = 0;
            noValue = "";
            thresholds = thresholds [
              {
                color = "orange";
                value = 0.8;
              }
              {
                color = "red";
                value = 0.9;
              }
            ];
            "custom.cellOptions".type = "color-text";
            "custom.width" = 80;
          })
        ];
      };
      options = {
        showHeader = true;
        cellHeight = "sm";
        footer.show = false;
      };
    }

    #######################
    # Power               #
    #######################

    (row "Power" 36)

    (stat {
      title = "Power source";
      description = "Where the UPS takes its power from.";
      gridPos = {
        x = 0;
        y = 37;
        w = 6;
        h = 4;
      };
      # 1 while the status starts with ONLINE, no data when the exporter is
      # down
      targets = [
        (instant "A" ''count(apcupsd_info{status=~"ONLINE.*"}) or count(apcupsd_info) * 0'')
      ];
      mappings = [
        {
          type = "value";
          options = {
            "1" = {
              text = "Mains";
              color = "green";
            };
            "0" = {
              text = "Battery";
              color = "red";
            };
          };
        }
      ];
    })

    (stat {
      title = "Battery";
      gridPos = {
        x = 6;
        y = 37;
        w = 6;
        h = 4;
      };
      targets = [ (instant "A" "apcupsd_battery_charge_percent") ];
      unit = "percent";
      decimals = 0;
    })

    (stat {
      title = "Runtime on battery";
      description = "How long the battery would last at the current load.";
      gridPos = {
        x = 12;
        y = 37;
        w = 6;
        h = 4;
      };
      targets = [ (instant "A" "apcupsd_battery_time_left_seconds") ];
      unit = "s";
      decimals = 0;
    })

    (stat {
      title = "UPS load";
      description = "Share of the UPS's rated power in use.";
      gridPos = {
        x = 18;
        y = 37;
        w = 6;
        h = 4;
      };
      targets = [ (instant "A" "apcupsd_ups_load_percent") ];
      unit = "percent";
      decimals = 0;
    })
  ];
in
{
  uid = "server";
  title = "Server";
  tags = [ ];
  timezone = "browser";
  editable = true;
  graphTooltip = 1;
  time = {
    from = "now-6h";
    to = "now";
  };
  refresh = "1m";
  schemaVersion = 41;
  links = [ ];
  annotations.list = [ ];
  templating.list = [
    {
      type = "datasource";
      name = "datasource";
      label = "Data source";
      query = "prometheus";
      hide = 2;
      current = { };
    }
  ];
  panels = lib.imap1 (id: panel: panel // { inherit id; }) panels;
}
