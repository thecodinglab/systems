# the bathroom is upstairs in the middle of the flat and has no window, only
# its extractor fan. Its air reaches the high living room window through the
# open gallery, so that is what airs it
{
  entities,
  ordered,
  jinjaList,
  wet,
  state,
  template,
  nightModeOff,
  digestNote,
  startScript,
  ...
}:
let
  inherit (entities) weather window scripts;

  humidity = "sensor.bathroom_climate_humidity";

  # absolute humidity in g/m³ from the temperature (°C) and relative humidity
  absoluteHumidity =
    t: rh:
    "{{ (6.112 * e ** ((17.67 * ${t}) / (${t} + 243.5)) * ${rh} * 2.1674 / (273.15 + ${t})) | round(1) }}";
in
{
  automation = [
    {
      id = "1792500000014";
      alias = "Bathroom: Air Out the Humidity";
      description = "Above 70 % for 20 minutes (after a shower) or above 65 % for 2 hours (damp that is not drying): when the outside air is drier (at least 1 g/m³ less water), opens the high living room window for 15 minutes (10 below 5 °C outside) through the airing script. Not when it rains (it closes as soon as it starts) or there is no valid weather reading, storm protection is on, in night mode, while airing anyway or with the window open. Damp for 2 hours also goes into the evening digest, since the extractor fan should manage that on its own.";
      triggers = [
        {
          trigger = "numeric_state";
          entity_id = humidity;
          above = 70;
          for.minutes = 20;
          id = "shower";
        }
        {
          trigger = "numeric_state";
          entity_id = humidity;
          above = 65;
          for.hours = 2;
          id = "damp";
        }
      ];
      actions = [
        {
          variables = ordered [
            { rh_in = "{{ states('${humidity}') | float(0) }}"; }
            { t_in = "{{ states('sensor.bathroom_climate_temperature') | float(21) }}"; }
            { rh_out = "{{ state_attr('${weather}', 'humidity') | float(80) }}"; }
            { t_out = "{{ state_attr('${weather}', 'temperature') | float(10) }}"; }
            { ah_in = absoluteHumidity "t_in" "rh_in"; }
            { ah_out = absoluteHumidity "t_out" "rh_out"; }
          ];
        }
        {
          "if" = [
            {
              condition = "trigger";
              id = "damp";
            }
          ];
          "then" = [
            (digestNote {
              key = "bathroom-damp";
              text = "The bathroom stayed above 65 % humidity for 2 hours (now {{ rh_in | round(0) | int }} %). If that keeps happening, check the extractor fan.";
            })
          ];
        }
        (template ''
          {{ has_value('${weather}') and state_attr('${weather}', 'humidity') | is_number
             and state_attr('${weather}', 'temperature') | is_number and has_value('${humidity}') }}''
          // {
            alias = "Valid weather and humidity readings";
          }
        )
        (template "{{ ah_out < ah_in - 1 }}" // { alias = "The outside air is drier"; })
        (template "{{ not is_state('${weather}', ${jinjaList wet}) }}" // { alias = "No rain"; })
        (state "input_boolean.storm_protection" "off")
        nightModeOff
        (state scripts.airing "off")
        (state window "closed")
        (startScript scripts.airing {
          duration = "{{ 10 if t_out < 5 else 15 }}";
          close_on_rain = true;
        })
      ];
      mode = "single";
      max_exceeded = "silent";
    }
  ];
}
