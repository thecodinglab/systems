{ lib, entities, ... }:
let
  inherit (import ./cards.nix)
    section
    heading
    markdown
    half
    full
    ;
  inherit (entities) energyMeters electricity;

  # every plug for a graph, its `key` sensor (power, energy, cost)
  series =
    key:
    map (meter: {
      entity = meter.${key};
      inherit (meter) name;
    }) energyMeters;

  # what the statistic changed by in the calendar period so far
  sofar = name: entity: period: {
    type = "statistic";
    inherit name entity;
    stat_type = "change";
    period.calendar = { inherit period; };
    grid_options.columns = 4;
  };

  bars = title: key: period: days: {
    type = "statistics-graph";
    inherit title period;
    chart_type = "bar";
    stat_types = [ "change" ];
    days_to_show = days;
    entities = series key;
    grid_options.columns = 12;
  };

  # a plug's costs, all plugs share one section so it fills the column next
  # to "Right now"
  meterCards = meter: [
    (
      heading meter.icon meter.name
      // {
        badges = [
          {
            type = "entity";
            entity = meter.power;
          }
        ];
      }
    )
    (sofar "Today" meter.cost "day")
    (sofar "This month" meter.cost "month")
    (sofar "This year" meter.cost "year")
    (half {
      entity = meter.costPerYear;
      name = "Per year";
    })
    (half {
      entity = meter.averagePower;
      name = "Average power";
    })
  ];

  # a number with `places` decimals (nix prints floats with six)
  decimals =
    places: x:
    let
      scale = lib.foldl' (n: _: n * 10) 1 (lib.range 1 places);
      scaled = builtins.floor (x * scale + 0.5);
    in
    "${toString (scaled / scale)}.${lib.fixedWidthNumber places (lib.mod scaled scale)}";

  # Rp. with VAT
  withVat = rp: decimals 2 (rp * (1 + electricity.vat / 100));

  # one line: the card breaks lines where the markdown does
  note = lib.concatStringsSep " " [
    "Per kWh, with ${decimals 1 electricity.vat} % VAT. The costs are estimates:"
    "each plug's energy at the tariff of the hour it was used, also before"
    "${electricity.plan} applied, and without the power tariff and the meter"
    "fee, which are for the whole flat. *Per year* and *Average power* go by"
    "the last 30 full days."
  ];

  hours = lib.concatMapStringsSep ", " (
    range: lib.concatMapStringsSep "–" (hour: lib.fixedWidthNumber 2 hour) range
  ) electricity.peakHours;
in
{
  title = "Energy";
  path = "energy";
  icon = "mdi:lightning-bolt-outline";
  type = "sections";
  max_columns = 3;
  sections = [
    (section (
      [ (heading "mdi:flash-outline" "Right now") ]
      ++ map (
        meter:
        half {
          entity = meter.power;
          inherit (meter) icon name;
        }
      ) energyMeters
      ++ [
        (full {
          entity = "sensor.electricity_price";
          name = "Electricity price";
          state_content = [
            "state"
            "tariff"
          ];
        })
        (half {
          entity = "sensor.electricity_maps_co2_intensity";
          icon = "mdi:molecule-co2";
          name = "Grid CO₂";
        })
        (half {
          entity = "sensor.electricity_maps_grid_fossil_fuel_percentage";
          icon = "mdi:factory";
          name = "Fossil fuels";
        })
        {
          type = "history-graph";
          title = "Last 24 hours";
          entities = series "power";
          hours_to_show = 24;
          grid_options.columns = 12;
        }
      ]
    ))
  ]
  ++ [
    (section (lib.concatMap meterCards energyMeters))
    (
      section [
        (heading "mdi:chart-bar" "Over time")
        (bars "Cost per day" "cost" "day" 30)
        (bars "Cost per month" "cost" "month" 365)
        (bars "Energy per month" "energy" "month" 365)
        {
          type = "statistics-graph";
          title = "Power, last 7 days";
          chart_type = "line";
          period = "hour";
          stat_types = [ "mean" ];
          days_to_show = 7;
          entities = series "power";
          grid_options.columns = 12;
        }
      ]
      // {
        column_span = 2;
      }
    )
    (section [
      (heading "mdi:cash-clock" "Tariff")
      (markdown (
        ''
          | ${electricity.plan} | Summer (Apr–Sep) | Winter (Oct–Mar) |
          | :-- | --: | --: |
          | Peak (Mon–Fri ${hours}) | ${withVat electricity.summer.peak} Rp. | ${withVat electricity.winter.peak} Rp. |
          | Off-peak | ${withVat electricity.summer.offPeak} Rp. | ${withVat electricity.winter.offPeak} Rp. |

        ''
        + note
      ))
    ])
  ];
}
