# the landlord's (Wincasa) advice for the heating period: air 2-4 times a day
# for 5-10 minutes with the windows fully open instead of leaving them tilted
# (done with the living room window), and report rooms that stay well below
# 20-21 °C for several days
{
  entities,
  ordered,
  jinjaList,
  wet,
  anyoneHome,
  nightModeOff,
  notState,
  state,
  template,
  call,
  digestNote,
  closeWindow,
  hourlyForecast,
  forecastHours,
  timeOfDay,
  ...
}:
let
  inherit (entities) weather window;

  stormProtection = "input_boolean.storm_protection";
  airing = entities.scripts.airing;

  # only the scheduled airing waits for dry, calm weather; "Air now" (the
  # script on its own) always opens, and the rain guard and storm protection
  # leave the window to it while it runs
  noRainNoStorm =
    template "{{ not is_state('${weather}', ${jinjaList wet}) and is_state('${stormProtection}', 'off') }}"
    // {
      alias = "No rain and no storm protection";
    };

  # the floor heating follows the outside temperature, below this (mean over
  # the next 24 h) it is heating period
  heatingLimit = 15;

  # "well below" the usual 20-21 °C (19-20 °C in Minergie buildings)
  minimum = 19;

  # Stosslüften, shorter the colder it is
  airingMinutes = "5 if state_attr('${weather}', 'temperature') | float(10) < 5 else 10";

  # the rooms whose temperature is watched, `de` for the mail to Wincasa
  rooms = [
    {
      id = "bedroom";
      name = "Bedroom";
      de = "Schlafzimmer";
    }
    {
      id = "kitchen";
      name = "Kitchen";
      de = "Küche";
    }
  ];
  mean = room: "sensor.${room.id}_temperature_3_day_mean";

  # airing also runs while nobody is home, as long as someone was home at some
  # point within this many hours; the sensor is the time anyone was home in
  # that window, from the recorder (so a restart doesn't reset it)
  recentlyHomeHours = 48;
  recentlyHome = "sensor.home_last_48_hours";
in
{
  automation = [
    {
      id = "1792500000015";
      alias = "Heating: Air the Living Room";
      description = "In the heating period (MeteoSwiss forecast mean below ${toString heatingLimit} °C over the next 24 h) airs the living room at the three airing times: opens the window fully for 5 minutes below 5 °C outside, 10 otherwise, then closes it (script.airing). Also runs while nobody is home if someone was home at some point in the last ${toString recentlyHomeHours} h; skipped after longer absences, in night mode (the morning one then runs once someone is up, before the midday one), when it rains or storm protection is on and while the window is open or was closed less than an hour ago (just aired).";
      triggers =
        map
          (n: {
            trigger = "time";
            at = "input_datetime.airing_time_${n}";
          })
          [
            "morning"
            "midday"
            "evening"
          ]
        # the morning airing skipped because someone was still asleep, once
        # someone is up (before the midday one)
        ++ [
          {
            trigger = "state";
            entity_id = entities.nightMode;
            from = "on";
            to = "off";
            id = "wake";
          }
        ];
      conditions = [
        (template ''
          {{ trigger.id != 'wake'
             or today_at(states('input_datetime.airing_time_morning')) <= now() < today_at(states('input_datetime.airing_time_midday')) }}''
          // {
            alias = "After night mode: only between the morning and the midday airing";
          }
        )
        {
          condition = "or";
          alias = "Anyone home, or someone home at some point in the last ${toString recentlyHomeHours} h";
          conditions = [
            anyoneHome
            (template "{{ states('${recentlyHome}') | float(0) > 0 }}")
          ];
        }
        nightModeOff
        noRainNoStorm
        (
          template "{{ is_state('${window}', 'closed') and now() - states.${window}.last_changed > timedelta(hours=1) }}"
          // {
            alias = "Living room window closed for an hour (not just aired)";
          }
        )
      ];
      actions = [
        hourlyForecast
        {
          variables = ordered [
            { t_out = "{{ state_attr('${weather}', 'temperature') | float(10) }}"; }
            { upcoming = forecastHours 24; }
            {
              t_mean = "{{ (upcoming | map(attribute='temperature', default=t_out) | map('float', t_out) | list + [t_out]) | average }}";
            }
          ];
        }
        (template "{{ t_mean < ${toString heatingLimit} }}")
        {
          action = airing;
          data.close_on_rain = true;
        }
      ];
      mode = "single";
    }
    {
      id = "1792500000016";
      alias = "Heating: Rooms Too Cold";
      description = "For the evening digest: when the bedroom or kitchen has averaged below ${toString minimum} °C over the last 3 days, adds the averages with a button for a prepared email to Wincasa, who ask to be told when it stays well below 20-21 °C for several days. At most every 3 days.";
      triggers = [
        {
          trigger = "event";
          event_type = "digest_collect";
        }
      ];
      conditions = [
        (template "{{ cold | count > 0 }}")
        (template ''
          {{ this.attributes.last_triggered is none
             or now() - this.attributes.last_triggered > timedelta(days=3, minutes=-10) }}'')
      ];
      actions = [
        {
          variables = ordered [
            {
              body = ''
                Guten Tag

                Die Raumtemperatur in meiner Wohnung liegt seit mehreren Tagen deutlich unter der üblichen Temperatur von 20 bis 21 °C. Durchschnitt der letzten 3 Tage:
                {%- for r in cold %}
                - {{ r.de }}: {{ r.mean }} °C (aktuell {{ r.now }} °C)
                {%- endfor %}

                Freundliche Grüsse
                {{ state_attr('${entities.person}', 'friendly_name') }}'';
            }
          ];
        }
        (digestNote {
          key = "rooms-too-cold";
          priority = 1;
          text = "Too cold for 3 days: {% for r in cold %}{{ r.name }} {{ r.mean }} °C on average (now {{ r.now }} °C){{ ', ' if not loop.last else '' }}{% endfor %}. Wincasa asks to be told (button for a prepared email).";
          actions = [
            {
              action = "URI";
              title = "Email Wincasa";
              uri = "mailto:info@wincasa.ch?subject={{ 'Raumtemperatur zu tief' | urlencode }}&body={{ body | urlencode }}";
            }
          ];
        })
      ];
      variables = ordered [
        {
          rooms = map (room: {
            inherit (room) name de;
            mean = mean room;
            now = "sensor.${room.id}_climate_temperature";
          }) rooms;
        }
        {
          # only with (almost) 3 full days of data
          cold = ''
            {% set ns = namespace(cold=[]) %}
            {%- for r in rooms -%}
              {%- set m = states(r.mean) -%}
              {%- if m | is_number and m | float < ${toString minimum} and state_attr(r.mean, 'age_coverage_ratio') | float(0) >= 0.9 -%}
                {%- set ns.cold = ns.cold + [{'name': r.name, 'de': r.de, 'mean': m | float | round(1), 'now': states(r.now) | float(0) | round(1)}] -%}
              {%- endif -%}
            {%- endfor -%}
            {{ ns.cold }}'';
        }
      ];
      mode = "single";
    }
    {
      id = "1792500000035";
      alias = "Heating: Close the Window After a Restart";
      description = "A restart or reload of Home Assistant ends the airing script while it waits, which would leave the window open. If the window is not closed afterwards and nobody asked to keep it open, closes it with a full run and notes it in the evening digest.";
      triggers = [
        {
          trigger = "homeassistant";
          event = "start";
        }
        # a reload: on -> unavailable -> off
        {
          trigger = "state";
          entity_id = airing;
          from = "unavailable";
          to = "off";
        }
      ];
      conditions = [
        (notState window "closed")
        (state airing "off")
        (state entities.windowKeepOpen "off")
      ];
      actions = [
        closeWindow
        (digestNote {
          key = "window-restart";
          text = "The living room window was left open by a Home Assistant restart and closed at {{ now().strftime('%H:%M') }}.";
        })
      ];
      mode = "single";
    }
  ];
  input_datetime = {
    airing_time_morning = timeOfDay {
      icon = "mdi:weather-sunset-up";
      initial = "07:30:00";
      name = "Airing Time Morning";
    };
    airing_time_midday = timeOfDay {
      icon = "mdi:white-balance-sunny";
      initial = "12:30:00";
      name = "Airing Time Midday";
    };
    airing_time_evening = timeOfDay {
      icon = "mdi:weather-sunset-down";
      initial = "18:30:00";
      name = "Airing Time Evening";
    };
  };
  # time weighted mean over 3 days, loaded from the recorder after a restart;
  # the buffer holds far more than 3 days of the climate sensors' readings
  sensor = map (room: {
    platform = "statistics";
    name = "${room.name} Temperature 3 Day Mean";
    unique_id = "${room.id}_temperature_3_day_mean";
    entity_id = "sensor.${room.id}_climate_temperature";
    state_characteristic = "average_linear";
    max_age.hours = 72;
    sampling_size = 10000;
    precision = 1;
  }) rooms
  ++ [
    {
      platform = "history_stats";
      name = "Home Last 48 Hours";
      unique_id = "home_last_48_hours";
      entity_id = "binary_sensor.anyone_home";
      state = "on";
      type = "time";
      start = "{{ now() - timedelta(hours=${toString recentlyHomeHours}) }}";
      end = "{{ now() }}";
    }
  ];
  script = {
    airing = {
      alias = "Airing";
      description = "Stosslüften with the living room window: opens it fully for 5 minutes (below 5 °C outside) or 10 minutes, then closes it again with a full run (earlier if you close it yourself; the bathroom humidity automation asks for longer). \"Air now\" runs whatever the weather and the rain guard leaves the window alone while it runs; automatic airing (the schedule, the bathroom) sets \"Close on rain\" and closes it as soon as it rains. Storm protection always stops it and closes the window, and it doesn't open while storm protection is on.";
      icon = "mdi:window-open-variant";
      mode = "single";
      max_exceeded = "silent";
      fields = ordered [
        {
          duration = {
            name = "Minutes";
            description = "How long to keep it open instead of 5 or 10 minutes by the outside temperature.";
            selector.number = {
              min = 1;
              max = 60;
              unit_of_measurement = "min";
            };
          };
        }
        {
          close_on_rain = {
            name = "Close on rain";
            description = "Close the window early when it starts raining (for automatic airing).";
            default = false;
            selector.boolean = null;
          };
        }
      ];
      sequence = [
        { variables = ordered [ { minutes = "{{ duration if duration is defined and duration else (${airingMinutes}) }}"; } ]; }
        # checked here too: storm protection or rain may have started while
        # the scheduled airing waited for the forecast (and the rain trigger
        # below only sees rain starting, not rain there already)
        {
          "if" = [ (state "input_boolean.storm_protection" "on") ];
          "then" = [ { stop = "Storm protection is on"; } ];
        }
        {
          "if" = [ (template "{{ (close_on_rain | default(false)) and is_state('${weather}', ${jinjaList wet}) }}") ];
          "then" = [ { stop = "It is raining"; } ];
        }
        (call "cover.open_cover" window)
        {
          wait_for_trigger = [
            {
              trigger = "state";
              entity_id = window;
              to = "closed";
            }
            {
              trigger = "template";
              value_template = "{{ (close_on_rain | default(false)) and is_state('${weather}', ${jinjaList wet}) }}";
            }
          ];
          timeout.minutes = "{{ minutes }}";
          continue_on_timeout = true;
        }
        {
          "if" = [ (notState window "closed") ];
          "then" = [ closeWindow ];
        }
      ];
    };
  };
}
