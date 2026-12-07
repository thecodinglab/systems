{
  lib,
  entities,
  ordered,
  state,
  template,
  anyoneHome,
  changed,
  call,
  notify,
  lightPreset,
  closeWindow,
  ...
}:
let
  inherit (entities) lights nightMode;

  # every lamp, without the Aqara relays that drive the window and the blinds
  # (they are lights too)
  lamps = "states.light | rejectattr('entity_id', 'search', '_relay$')";
  allLampsOff = "${lamps} | selectattr('state', 'eq', 'on') | list | count == 0";

  # someone in the living room or at the desk, maybe in the dark
  presence = [
    entities.livingRoomPresence
    entities.officePresence
  ];

  # the time a preset starts, from its helper or the default
  bright = "input_datetime.lights_bright_from";
  night = "input_datetime.lights_night_from";
in
{
  automation = [
    {
      id = "1792500000030";
      alias = "Night Mode: Start When Everyone Is in Bed";
      description = "Switches night mode on without Goodnight: between \"Lights Night From\" and \"Lights Bright From\", while someone is home, every lamp has been off for 15 minutes and nobody is in the living room or at the desk. Night mode keeps the motion and presence lights off (the bedroom gets the night light instead), and the airing and other automations quiet until someone is up.";
      triggers = [
        {
          trigger = "template";
          value_template = "{{ ${allLampsOff} }}";
          for.minutes = 15;
        }
        {
          trigger = "state";
          entity_id = presence;
          to = "off";
          for.minutes = 5;
        }
        {
          trigger = "time";
          at = night;
        }
        # again later, e.g. when a lamp dropping off the network briefly made
        # the 15 minutes start over
        {
          trigger = "time_pattern";
          minutes = "/15";
        }
      ];
      conditions = [
        (state nightMode "off")
        {
          condition = "time";
          after = night;
          before = bright;
        }
        anyoneHome
        (
          template ''
            {{ ${allLampsOff}
               and (${lamps} | map(attribute='last_changed') | max) < now() - timedelta(minutes=15) }}''
          // {
            alias = "Every lamp off for 15 minutes";
          }
        )
        (state presence "off")
      ];
      actions = [ (call "input_boolean.turn_on" nightMode) ];
      mode = "single";
    }
    {
      id = "1792500000003";
      alias = "Night Mode: End When Someone Is Up";
      description = "Turns night mode off once someone is really up, from \"Lights Bright From\" on: motion in the kitchen, a press on the kitchen or living room dial, or 10 minutes at the desk. The sensor at the bathroom door doesn't count (trips to the toilet), and nothing counts before \"Lights Bright From\" (someone coming home late or getting a glass of water). At 12:00 at the latest.";
      triggers = [
        {
          trigger = "state";
          entity_id = entities.motionSensors.kitchen.motion;
          from = "off";
          to = "on";
        }
        (changed (lib.concatMap
          (device: map (button: "${device}_button_${toString button}") (lib.range 1 4))
          [
            entities.dialSwitches.kitchen
            entities.dialSwitches.livingRoom
          ]
        ) { id = "dial"; })
        {
          trigger = "state";
          entity_id = entities.officePresence;
          to = "on";
          for.minutes = 10;
        }
        # at the desk since before "Lights Bright From"
        {
          trigger = "time";
          at = bright;
          id = "bright";
        }
        {
          trigger = "time";
          at = "12:00:00";
          id = "noon";
        }
      ];
      conditions = [
        (state nightMode "on")
        {
          condition = "or";
          conditions = [
            {
              condition = "trigger";
              id = "noon";
            }
            {
              condition = "time";
              after = bright;
              before = "12:00:00";
            }
          ];
        }
        (template ''
          {{ trigger.id != 'bright'
             or (is_state('${entities.officePresence}', 'on')
                 and now() - states['${entities.officePresence}'].last_changed >= timedelta(minutes=10)) }}''
          // {
            alias = "At \"Lights Bright From\": at the desk for 10 minutes already";
          }
        )
      ];
      actions = [
        # a dial lights the room itself; the presence lights catching up on
        # night mode ending would otherwise race it (and its toggle)
        {
          "if" = [
            {
              condition = "trigger";
              id = "dial";
            }
          ];
          "then" = [ { delay.seconds = 5; } ];
        }
        (call "input_boolean.turn_off" nightMode)
      ];
      mode = "single";
    }
  ];
  input_boolean = {
    night_mode = {
      icon = "mdi:weather-night";
      name = "Night Mode";
    };
  };
  script = {
    goodnight = {
      alias = "Goodnight";
      description = "Bedtime in one step: switches on night mode (it also comes on by itself once every lamp is off at night), turns off downstairs and the office, closes the living room window with a full run, turns the bedroom on with the evening preset if it is off (left as it is when called from the bedroom dial), and shows tomorrow's wake-up light with a button to skip it.";
      icon = "mdi:weather-night";
      mode = "single";
      fields = ordered [
        {
          from_bedroom = {
            name = "Called from the bedroom";
            description = "Leave the bedroom lights as they are instead of turning them on.";
            default = false;
            selector.boolean = null;
          };
        }
      ];
      sequence = [
        (call "input_boolean.turn_on" nightMode)
        (
          call "light.turn_off" [
            lights.kitchen
            lights.livingRoom
            lights.office
          ]
          // {
            data.transition = 3;
          }
        )
        {
          "if" = [
            (template "{{ not (from_bedroom | default(false)) }}")
            (state lights.bedroom "off")
          ];
          "then" = [
            (lightPreset {
              lights = lights.bedroom;
              preset = "auto";
              transition = 2;
            })
          ];
        }
        closeWindow
        {
          variables = ordered [
            { day = "{{ (now() + timedelta(days=0 if now().hour < 5 else 1)).strftime('%A') | lower }}"; }
            {
              scheduled = ''
                {{ is_state('input_boolean.bedroom_wake_up_light', 'on')
                   and is_state('input_boolean.bedroom_wake_up_' ~ day, 'on') }}'';
            }
            { skipped = "{{ is_state('input_boolean.bedroom_wake_up_skip_next', 'on') }}"; }
            { wake_time = "{{ states('input_datetime.bedroom_wake_up_' ~ day ~ '_time')[:5] }}"; }
          ];
        }
        {
          "if" = [ (template "{{ scheduled }}") ];
          "then" = [
            (notify {
              title = "Goodnight";
              message = ''
                {{ 'Wake-up light is skipped tomorrow.' if skipped
                   else 'Wake-up light tomorrow at ' ~ wake_time ~ '.' }}'';
              tag = "wake-up-tomorrow";
              actions = [
                {
                  action = "{{ 'WAKEUP_UNSKIP' if skipped else 'WAKEUP_SKIP_NEXT' }}";
                  title = "{{ 'Wake me after all' if skipped else 'Skip tomorrow' }}";
                }
              ];
            })
          ];
        }
      ];
    };
  };
}
