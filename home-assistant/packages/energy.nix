{
  lib,
  entities,
  ordered,
  jinjaList,
  changed,
  template,
  call,
  notify,
  ...
}:
let
  inherit (entities) electricity energyMeters;

  # plugs that are only there to measure, they should never be off
  plugs = [
    entities.desktop
    entities.serverRack
  ];

  # sets `price` (CHF/kWh with VAT), `peak` and `season` for the local time
  # `t` (a jinja expression), from entities.electricity
  setPrice =
    t:
    let
      rp =
        season:
        "(${toString electricity.${season}.peak} if peak else ${toString electricity.${season}.offPeak})";
      peakHours = lib.concatMapStringsSep " or " (
        hours: "${toString (lib.elemAt hours 0)} <= t.hour < ${toString (lib.elemAt hours 1)}"
      ) electricity.peakHours;
    in
    ''
      {%- set t = ${t} -%}
      {%- set peak = t.weekday() < 5 and (${peakHours}) -%}
      {%- set season = 'summer' if 4 <= t.month <= 9 else 'winter' -%}
      {%- set price = (${rp "summer"} if season == 'summer' else ${rp "winter"}) * ${
        toString (1 + electricity.vat / 100)
      } / 100 -%}
    '';

  # the energy a reading of the plug's counter adds to the running cost: sets
  # `used` (kWh since the reading before, kept in the `kwh` attribute) and
  # `baseline` (the reading to keep). A drop of more than a tenth is the
  # counter starting over, everything on it is new; a smaller one is noise
  # and ignored
  setUsed = ''
    {%- set kwh = trigger.to_state.state | float(none) -%}
    {%- set last = this.attributes.kwh | default(none) | float(none) -%}
    {%- set known = kwh is not none and last is not none -%}
    {%- set reset = known and kwh < 0.9 * last -%}
    {%- set used = kwh if reset else ([kwh - last, 0] | max if known else 0) -%}
    {%- set baseline = kwh if reset or last is none else ([kwh, last] | max if kwh is not none else last) -%}
  '';

  # the projections look at the last full days
  days = 30;
  # the rows of a statistic in the get_statistics response `stats`
  rows =
    id:
    "(stats.statistics['${id}'] if stats is defined and stats.statistics is defined and '${id}' in stats.statistics else [])";
  total = id: "(${rows id} | map(attribute='change') | map('float', 0) | sum)";
in
{
  automation = [
    {
      id = "1791906314268";
      alias = "Energy: Keep Desktop and Server Rack Powered";
      description = "The Eve plugs are energy monitors only. If one ever reports off, switch it back on immediately and notify.";
      triggers = [
        {
          trigger = "state";
          entity_id = plugs;
          to = "off";
        }
        {
          trigger = "homeassistant";
          event = "start";
        }
      ];
      actions = [
        {
          variables = ordered [
            { off_plugs = "{{ ${jinjaList plugs} | select(\"is_state\", \"off\") | list }}"; }
          ];
        }
        (template "{{ off_plugs | count > 0 }}")
        (call "switch.turn_on" "{{ off_plugs }}")
        (notify {
          title = "Power restored";
          message = "{{ off_plugs | map(\"state_attr\", \"friendly_name\") | join(\" and \") }} was switched off and has been turned back on.";
          tag = "power-restored";
          interruptionLevel = "time-sensitive";
        })
      ];
      mode = "queued";
    }
  ];

  template = [
    # what a kWh costs right now
    {
      sensor = [
        {
          name = "Electricity Price";
          unique_id = "electricity_price";
          icon = "mdi:cash-clock";
          unit_of_measurement = "CHF/kWh";
          state_class = "measurement";
          state = "${setPrice "now()"}{{ price | round(4) }}";
          attributes = {
            tariff = "${setPrice "now()"}{{ 'Peak' if peak else 'Off-peak' }}";
            season = "${setPrice "now()"}{{ season | capitalize }}";
            plan = electricity.plan;
          };
        }
      ];
    }
  ]
  # the running cost of each plug: every new reading of its energy counter
  # is priced at the tariff of that moment. Only ever goes up, so its
  # long-term statistics (change per day, month, ...) are the cost of that
  # period; the time before these sensors existed was imported from the
  # hourly energy statistics at the same tariff
  ++ map (meter: {
    triggers = [ (changed meter.energy { }) ];
    sensor = [
      {
        name = "${meter.device} Energy Cost";
        unique_id = "${meter.id}_energy_cost";
        icon = "mdi:cash";
        unit_of_measurement = "CHF";
        device_class = "monetary";
        state_class = "total";
        state = "${setPrice "now()"}${setUsed}{{ ((this.state | float(0)) + used * price) | round(4) }}";
        attributes.kwh = "${setUsed}{{ baseline }}";
      }
    ];
  }) energyMeters
  ++ [
    # what each plug costs a year and draws on average, going by the last
    # `days` full days of long-term statistics
    {
      triggers = [
        {
          trigger = "time_pattern";
          minutes = 7;
        }
        {
          trigger = "homeassistant";
          event = "start";
        }
        {
          trigger = "event";
          event_type = "event_template_reloaded";
        }
      ];
      actions = [
        {
          action = "recorder.get_statistics";
          data = {
            statistic_ids = lib.concatMap (meter: [
              meter.cost
              meter.energy
            ]) energyMeters;
            start_time = "{{ (today_at() - timedelta(days=${toString days})).isoformat() }}";
            # a row that starts at end_time is in the response, so today's
            # (unfinished) one would be without the second
            end_time = "{{ (today_at() - timedelta(seconds=1)).isoformat() }}";
            period = "day";
            types = [ "change" ];
          };
          response_variable = "stats";
        }
      ];
      sensor = lib.concatMap (meter: [
        {
          name = "${meter.device} Energy Cost per Year";
          unique_id = "${meter.id}_energy_cost_per_year";
          icon = "mdi:calendar-sync";
          unit_of_measurement = "CHF";
          device_class = "monetary";
          availability = "{{ ${rows meter.cost} | count > 0 }}";
          state = "{{ (${total meter.cost} / (${rows meter.cost} | count) * 365) | round(0) }}";
          attributes.days = "{{ ${rows meter.cost} | count }}";
        }
        {
          name = "${meter.device} Average Power";
          unique_id = "${meter.id}_average_power";
          icon = "mdi:chart-bell-curve-cumulative";
          unit_of_measurement = "W";
          device_class = "power";
          availability = "{{ ${rows meter.energy} | count > 0 }}";
          state = "{{ (${total meter.energy} * 1000 / ((${rows meter.energy} | count) * 24)) | round(0) }}";
          attributes.days = "{{ ${rows meter.energy} | count }}";
        }
      ]) energyMeters;
    }
  ];
}
