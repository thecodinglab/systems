{
  lib,
  entities,
  ordered,
  jinjaList,
  changed,
  state,
  template,
  isHome,
  call,
  lightPreset,
  startScript,
  timeOfDay,
  dialSwitch,
  motionLight,
  ...
}:
let
  inherit (entities) lights twilight scripts;

  days = [
    "monday"
    "tuesday"
    "wednesday"
    "thursday"
    "friday"
    "saturday"
    "sunday"
  ];

  # one helper per weekday, bedroom_wake_up_<day><suffix>
  perDay =
    suffix: helper:
    lib.genAttrs' days (
      day: lib.nameValuePair "bedroom_wake_up_${day}${suffix}" (helper (lib.toSentenceCase day))
    );

  stopSunrise = call "script.turn_off" scripts.sunrise;

  # waits, and ends the sunrise if the bedroom lights get turned off meanwhile
  waitUnlessOff = minutes: [
    {
      wait_for_trigger = [
        {
          trigger = "state";
          entity_id = lights.bedroom;
          to = "off";
        }
      ];
      timeout = { inherit minutes; };
      continue_on_timeout = true;
    }
    {
      "if" = [ (template "{{ wait.trigger is not none }}") ];
      "then" = [ { stop = "Bedroom lights were turned off"; } ];
    }
  ];

  fadeOff = call "light.turn_off" lights.bedroom // {
    data.transition = 30;
  };

  # the night light: the Ökensand, away from the bed, at its Night preset
  motion = entities.motionSensors.bedroom.motion;
  nightLight = entities.okensand.bedroom.group;
  # on while the night light is the one this turned on and nobody has touched
  # it since ("Bedroom: Night Light Taken Over"), so a lamp someone set by
  # hand is never turned off by it
  nightLightOn = "input_boolean.bedroom_night_light_on";
in
{
  automation = [
    (dialSwitch {
      id = "1791906313030";
      alias = "Bedroom: Dial Switch";
      description = "Hue tap dial. 1: toggle (Relax, also late at night) / long: all lights off (20:00-05:00: Goodnight). 2: Bright. 3: Relax. 4: Cozy (candlelight on the back lights) / long: room off. Rotary: dim (turns on if off).";
      device = entities.dialSwitches.bedroom;
      light = lights.bedroom;
      goodnight = startScript scripts.goodnight { from_bedroom = true; };
      before = [ stopSunrise ];
      # Night is left to the bedside lamps' own buttons
      presets.button_4 = "cozy";
    })
    {
      id = "1791906313824";
      alias = "Bedroom: Twilight Buttons";
      description = "Button 1: toggle that lamp (main + ambiance, time-of-day preset). Button 2: toggle only that lamp's ambiance light. Long press either: whole bedroom off.";
      triggers =
        lib.concatMap
          (
            side:
            map (button: changed "event.bedroom_twilight_${side}_${button}" { id = "${side}_${button}"; }) [
              "button_1"
              "button_2"
            ]
          )
          [
            "left"
            "right"
          ];
      actions = [
        stopSunrise
        {
          choose = [
            {
              conditions = [ (template "{{ event_type == \"long_press\" }}") ];
              sequence = [ (call "light.turn_off" lights.bedroom) ];
            }
            {
              conditions = [
                (template "{{ event_type == \"short_release\" and trigger.id.endswith(\"_1\") }}")
              ];
              sequence = [
                {
                  "if" = [ (template "{{ is_state(main, \"on\") or is_state(ambiance, \"on\") }}") ];
                  "then" = [
                    (call "light.turn_off" [
                      "{{ main }}"
                      "{{ ambiance }}"
                    ])
                  ];
                  "else" = [
                    (lightPreset {
                      lights = [
                        "{{ main }}"
                        "{{ ambiance }}"
                      ];
                      preset = "auto";
                    })
                  ];
                }
              ];
            }
            {
              conditions = [
                (template "{{ event_type == \"short_release\" and trigger.id.endswith(\"_2\") }}")
              ];
              sequence = [
                {
                  "if" = [ (template "{{ is_state(ambiance, \"on\") }}") ];
                  "then" = [ (call "light.turn_off" "{{ ambiance }}") ];
                  "else" = [
                    (lightPreset {
                      lights = "{{ ambiance }}";
                      preset = "auto";
                    })
                  ];
                }
              ];
            }
          ];
        }
      ];
      mode = "queued";
      max = 5;
      max_exceeded = "silent";
      variables = ordered [
        { side = "{{ trigger.id.split(\"_\")[0] }}"; }
        { button = "{{ trigger.id.split(\"_\")[-1] }}"; }
        { event_type = "{{ trigger.to_state.attributes.event_type }}"; }
        { main = "light.bedroom_twilight_{{ side }}_main"; }
        { ambiance = "light.bedroom_twilight_{{ side }}_ambiance"; }
      ];
    }
    {
      id = "1792500000031";
      alias = "Bedroom: Night Light";
      description = "While night mode is on, motion at the bathroom door turns the bedroom Ökensand on at the Night preset (3 %), so one can see the way without waking the other, and off again 3 minutes after the last motion. Left alone when a bedside lamp is on, and stays on once someone changes it themselves.";
      triggers = [
        {
          trigger = "state";
          entity_id = motion;
          from = "off";
          to = "on";
        }
      ];
      conditions = [ (state entities.nightMode "on") ];
      actions = [
        {
          "if" = [ (state nightLight "off") ];
          "then" = [
            {
              "if" = [ (template "{{ ${jinjaList twilight.all} | select('is_state', 'on') | list | count > 0 }}") ];
              "then" = [ { stop = "A bedside lamp is on"; } ];
            }
            (lightPreset {
              lights = nightLight;
              preset = "night";
              transition = 1;
            })
            (call "input_boolean.turn_on" nightLightOn)
          ];
          # on already: only carry on if it is ours and still at night level
          "else" = [
            {
              "if" = [ (template "{{ is_state('${nightLightOn}', 'off') }}") ];
              "then" = [
                (call "input_boolean.turn_off" nightLightOn)
                { stop = "Turned on or up by hand"; }
              ];
            }
          ];
        }
        {
          wait_template = "{{ is_state('${motion}', 'off') and now() - states['${motion}'].last_changed > timedelta(minutes=3) }}";
          timeout.minutes = 30;
          continue_on_timeout = true;
        }
        {
          "if" = [ (template "{{ is_state('${nightLightOn}', 'on') and is_state('${nightLight}', 'on') }}") ];
          "then" = [ (call "light.turn_off" nightLight // { data.transition = 3; }) ];
        }
        (call "input_boolean.turn_off" nightLightOn)
      ];
      # new motion starts the 3 minutes over
      mode = "restart";
    }
    {
      id = "1792500000037";
      alias = "Bedroom: Night Light Taken Over";
      description = "Once someone changes the night light themselves (a change that doesn't come from an automation or script, more than 10 seconds after it came on: the Hue app, a switch, the dashboard), it is theirs: the night light automation no longer turns it off.";
      triggers = [
        {
          trigger = "state";
          entity_id = nightLight;
        }
      ];
      conditions = [
        (state nightLightOn "on")
        (template ''
          {{ trigger.to_state.context.parent_id is none
             and now() - states['${nightLightOn}'].last_changed > timedelta(seconds=10) }}''
          // {
            alias = "Changed by someone, not by the night light coming on";
          }
        )
      ];
      actions = [ (call "input_boolean.turn_off" nightLightOn) ];
      mode = "queued";
    }
    (motionLight {
      id = "1792500000020";
      alias = "Bedroom: Light On With Motion";
      description = "Turns the bedroom lights on with the time-of-day preset (always Relax in the bedroom) on motion at the bathroom door upstairs when it is dark and they are off, at any time of day. Only on, they are turned off by hand. Not while night mode is on (the night light takes over then), nobody is home or the Roborock is out.";
      # next to the bathroom door, between the bed and the office
      sensor = entities.motionSensors.bedroom;
      light = lights.bedroom;
      # first guess, the sensor reads 0-1 lx at dusk
      dark = 40;
    })
    {
      id = "1791906314051";
      alias = "Bedroom: Wake-up Light";
      description = "Starts the 30 min sunrise before the wake-up time configured for that weekday. Only when the master toggle and the day are enabled, you are home, and the bedroom lights are off. Skips one morning when Wake-up Skip Next is on, then resets it.";
      triggers = map (day: {
        trigger = "time";
        at = {
          entity_id = "input_datetime.bedroom_wake_up_${day}_time";
          offset = "-00:30:00";
        };
        id = day;
      }) days;
      conditions = [
        (state "input_boolean.bedroom_wake_up_light" "on")
        (template "{{ trigger.id == (now() + timedelta(minutes=30)).strftime(\"%A\") | lower }}")
        (template "{{ is_state(\"input_boolean.bedroom_wake_up_\" ~ trigger.id, \"on\") }}")
      ];
      actions = [
        {
          "if" = [ (state "input_boolean.bedroom_wake_up_skip_next" "on") ];
          "then" = [
            (call "input_boolean.turn_off" "input_boolean.bedroom_wake_up_skip_next")
            { stop = "Skipped once"; }
          ];
        }
        isHome
        (state lights.bedroom "off")
        (call "script.turn_on" scripts.sunrise)
      ];
      mode = "single";
    }
  ];
  # the three Ökensand bulbs as one lamp, the bulbs themselves are hidden in the
  # entity registry
  light = [
    {
      platform = "group";
      name = "Bedroom Ökensand";
      unique_id = "bedroom_okensand";
      entities = entities.okensand.bedroom.bulbs;
    }
  ];
  input_boolean = {
    bedroom_night_light_on = {
      icon = "mdi:lightbulb-night-outline";
      name = "Bedroom Night Light On";
    };
    bedroom_wake_up_light = {
      icon = "mdi:weather-sunset-up";
      name = "Wake-up Light";
    };
    bedroom_wake_up_skip_next = {
      icon = "mdi:alarm-off";
      name = "Bedroom Wake-up Skip Next";
    };
  }
  // perDay "" (day: {
    icon = "mdi:calendar-check";
    name = "Wake-up ${day}";
  });
  input_datetime = perDay "_time" (
    day:
    timeOfDay {
      icon = "mdi:alarm";
      name = "Wake-up ${day} Time";
    }
  );
  script = {
    bedroom_sunrise = {
      alias = "Bedroom: Sunrise";
      description = "30 min sunrise: the back lights glow deep red-orange on the wall, turn amber and then warm white over 15 min, then the downlights join and everything ends warm-bright (3500 K). Stops if the bedroom lights get turned off. Afterwards the bedroom fades off once you are up (office occupied or a downstairs dial pressed), or after 90 min at the latest. Any bedroom button stops the script, so a light you pick by hand stays on.";
      icon = "mdi:weather-sunset-up";
      mode = "restart";
      sequence = [
        {
          variables = ordered [
            { ambiance = twilight.ambiance; }
            { main = twilight.main; }
          ];
        }
        (
          call "light.turn_on" "{{ ambiance }}"
          // {
            alias = "Dawn on the wall, deep red-orange back light like the sun below the horizon";
            data = {
              brightness_pct = 1;
              xy_color = [
                0.64
                0.35
              ];
              effect = "off";
            };
          }
        )
        { delay.seconds = 2; }
        (
          call "light.turn_on" "{{ ambiance }}"
          // {
            data = {
              brightness_pct = 35;
              xy_color = [
                0.56
                0.405
              ];
              transition = 600;
            };
          }
        )
      ]
      ++ waitUnlessOff 10
      ++ [
        (
          call "light.turn_on" "{{ ambiance }}"
          // {
            alias = "Amber turns into warm white";
            data = {
              brightness_pct = 70;
              color_temp_kelvin = 2700;
              transition = 300;
            };
          }
        )
      ]
      ++ waitUnlessOff 5
      ++ [
        (
          call "light.turn_on" "{{ main }}"
          // {
            alias = "Downlights join, everything ends warm-bright rather than cold daylight";
            data = {
              brightness_pct = 1;
              color_temp_kelvin = 2200;
              effect = "off";
            };
          }
        )
        { delay.seconds = 2; }
        (
          call "light.turn_on" "{{ main }}"
          // {
            data = {
              brightness_pct = 100;
              color_temp_kelvin = 3500;
              transition = 900;
            };
          }
        )
        (
          call "light.turn_on" "{{ ambiance }}"
          // {
            data = {
              brightness_pct = 85;
              color_temp_kelvin = 3000;
              transition = 900;
            };
          }
        )
      ]
      ++ waitUnlessOff 15
      ++ [
        {
          "if" = [ (state entities.officePresence "on") ];
          "then" = [
            fadeOff
            { stop = "Already up and in the office"; }
          ];
        }
        {
          wait_for_trigger = [
            {
              trigger = "state";
              entity_id = lights.bedroom;
              to = "off";
              id = "lights_off";
            }
            {
              trigger = "state";
              entity_id = entities.officePresence;
              to = "on";
            }
            # any downstairs dial button
            (changed (lib.concatMap
              (device: map (button: "${device}_button_${toString button}") (lib.range 1 4))
              [
                entities.dialSwitches.kitchen
                entities.dialSwitches.livingRoom
              ]
            ) { })
          ];
          timeout.minutes = 90;
          continue_on_timeout = true;
        }
        {
          "if" = [
            (template "{{ wait.trigger is none or wait.trigger.id != 'lights_off' }}")
            (state lights.bedroom "on")
          ];
          "then" = [ fadeOff ];
        }
      ];
    };
  };
}
