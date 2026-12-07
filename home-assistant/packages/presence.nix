{
  entities,
  ordered,
  jinjaList,
  state,
  template,
  nobodyHome,
  left,
  arrived,
  call,
  digestNote,
  closeWindow,
  lightPreset,
  ...
}:
let
  inherit (entities) lights window;

  # turned on when someone arrives after dark
  welcome = [
    lights.livingRoom
    lights.kitchen
  ];
in
{
  automation = [
    {
      id = "1767878609705";
      alias = "Presence: Leaving Home";
      description = "Two minutes after the last person left: turns off all lights, ends night mode and closes the living room window with a full run (whatever position it is thought to be in; noted in the evening digest if it was open). Uses a home -> not_home state change, so a restart (home -> unknown -> home) doesn't count as leaving; a person with location off counts as away.";
      triggers = [ (left { for.minutes = 2; }) ];
      conditions = [ nobodyHome ];
      actions = [
        (call "light.turn_off" entities.allLights)
        (call "input_boolean.turn_off" entities.nightMode)
        { variables = ordered [ { was_open = "{{ not is_state('${window}', 'closed') }}"; } ]; }
        closeWindow
        {
          "if" = [ (template "{{ was_open }}") ];
          "then" = [
            (digestNote {
              key = "window-leaving";
              text = "Everyone left at {{ now().strftime('%H:%M') }} with the living room window open, so it was closed.";
            })
          ];
        }
      ];
      mode = "single";
    }
    {
      id = "1792500000002";
      alias = "Presence: Welcome Home After Dark";
      description = "Anyone arriving home after dark turns on the living room and kitchen with the Relax preset (Bright in the early morning), whoever else is home; lights that are already on are left alone. Ignores location blips shorter than 10 minutes and the restart flip from unknown.";
      triggers = [ (arrived { }) ];
      conditions = [
        (template "{{ (trigger.to_state.last_changed - trigger.from_state.last_changed).total_seconds() > 600 }}")
        (state "sun.sun" "below_horizon")
      ];
      actions = [
        {
          variables = ordered [
            {
              targets = "{{ ${jinjaList welcome} | select('is_state', 'off') | list }}";
            }
          ];
        }
        (template "{{ targets | count > 0 }}")
        (lightPreset {
          lights = "{{ targets }}";
          preset = "{{ 'bright' if 5 <= now().hour < 12 else 'relax' }}";
          transition = 1;
        })
      ];
      mode = "single";
    }
  ];
  # on while anyone in entities.people is home, for the history of
  # sensor.home_last_48_hours (heating)
  template = [
    {
      binary_sensor = [
        {
          name = "Anyone Home";
          unique_id = "anyone_home";
          device_class = "presence";
          state = "{{ ${jinjaList entities.people} | select('is_state', 'home') | list | count > 0 }}";
        }
      ];
    }
  ];
}
