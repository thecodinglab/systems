# building blocks for the packages, which get every attribute of this set (and
# nixpkgs' lib and ./entities.nix) as arguments
{ lib, entities }:
let
  inherit (entities) phone weather;
in
rec {
  # maps whose keys home assistant reads in order (variables can refer to the
  # ones before them), written as a list of single-attribute sets since nix
  # always sorts attribute names
  ordered =
    entries:
    assert lib.assertMsg (lib.all (
      entry: lib.length (lib.attrNames entry) == 1
    ) entries) "ordered: every entry needs exactly one attribute";
    {
      _type = "ordered";
      inherit entries;
    };

  # a list of entity ids as a jinja list literal, to use them in templates
  jinjaList = items: "[${lib.concatMapStringsSep ", " (item: "'${item}'") items}]";

  ## triggers

  # any state change of the entity except it going away or coming back, which
  # is what events (buttons, dials) and sensors reporting a problem need
  changed =
    entity_id: extra:
    let
      unavailable = [
        "unavailable"
        "unknown"
      ];
    in
    {
      trigger = "state";
      inherit entity_id;
      not_from = unavailable;
      not_to = unavailable;
    }
    // extra;

  ## conditions

  state = entity_id: state: {
    condition = "state";
    inherit entity_id state;
  };

  notState = entity_id: value: {
    condition = "not";
    conditions = [ (state entity_id value) ];
  };

  template = value_template: {
    condition = "template";
    inherit value_template;
  };

  isHome = state entities.person "home";
  nightModeOff = state entities.nightMode "off";

  # entities.people at home; unknown (location off) counts as away
  anyoneHome = state entities.people "home" // {
    match = "any";
  };
  nobodyHome = {
    condition = "not";
    conditions = [ anyoneHome ];
  };
  onePersonHome = template "{{ ${jinjaList entities.people} | select('is_state', 'home') | list | count == 1 }}";

  ## presence triggers, combine `left` with nobodyHome for "the last one left"

  # someone left. home -> not_home, so a restart (home -> unknown -> home)
  # doesn't count
  left =
    extra:
    {
      trigger = "state";
      entity_id = entities.people;
      from = "home";
      to = "not_home";
    }
    // extra;

  # someone came home, not counting the restart flip from unknown
  arrived =
    extra:
    {
      trigger = "state";
      entity_id = entities.people;
      from = "not_home";
      to = "home";
    }
    // extra;

  ## actions

  # an action on entities, add `data` with `//`
  call = action: entity_id: {
    inherit action;
    target = { inherit entity_id; };
  };

  # push notification to the phone; a new one with the same tag replaces the
  # old one, `actions` are buttons handled in notifications.nix
  notify =
    {
      message,
      tag,
      title ? null,
      actions ? null,
      interruptionLevel ? null,
    }:
    {
      action = phone;
      data = lib.optionalAttrs (title != null) { inherit title; } // {
        inherit message;
        data = {
          inherit tag;
        }
        // lib.optionalAttrs (actions != null) { inherit actions; }
        // lib.optionalAttrs (interruptionLevel != null) {
          push.interruption-level = interruptionLevel;
        };
      };
    };

  clearNotification = tag: {
    action = phone;
    data = {
      message = "clear_notification";
      data = { inherit tag; };
    };
  };

  # a line for the evening digest (digest.nix) instead of a push of its own.
  # A newer note with the same key replaces the older one, `actions` are
  # notification buttons like notify's; the digest offers three, those of the
  # lowest `priority` first
  digestNote =
    {
      key,
      text,
      actions ? null,
      priority ? 5,
    }:
    {
      event = "digest_note";
      event_data = {
        inherit key text priority;
      }
      // lib.optionalAttrs (actions != null) { inherit actions; };
    };

  # takes a note out of the digest again, e.g. once a problem is resolved
  dropDigestNote = key: {
    event = "digest_note";
    event_data = {
      inherit key;
      remove = true;
    };
  };

  # the time based covers only know their position by counting, so this stops
  # them and runs all the way, whatever position home assistant assumes.
  # Every automatic close of the window uses it, a wrong guess must never
  # leave it open
  fullRun = direction: entity: [
    (call "cover.stop_cover" entity)
    (
      call "cover_time_based.set_known_position" entity
      // {
        data.position = if direction == "open" then 0 else 100;
      }
    )
    (call "cover.${direction}_cover" entity)
  ];
  # closes the window with a full run, even when it is thought to be closed
  # already (the guess may be wrong). Against the end stop the motor draws no
  # power, so "Window Motor Check" is told not to take that run for a failed
  # one
  closeWindow = {
    alias = "Close the window with a full run";
    sequence = [
      {
        "if" = [ (state entities.window "closed") ];
        "then" = [ (call "input_boolean.turn_on" entities.windowEndStopRun) ];
      }
    ]
    ++ fullRun "close" entities.window;
  };

  # when night mode ends (trigger id "wake") on a dial press, the dial lights
  # the room itself; this gives it two seconds and leaves the light to it
  wakeGrace = light: {
    "if" = [ (template "{{ trigger.id == 'wake' }}") ];
    "then" = [
      { delay.seconds = 2; }
      {
        "if" = [ (state light "on") ];
        "then" = [ { stop = "Already lit (by the dial)"; } ];
      }
    ];
  };

  # runs script.light_preset and waits for it, see lights.nix
  lightPreset = data: {
    action = entities.scripts.lightPreset;
    inherit data;
  };

  # starts a script without waiting for it to finish
  startScript =
    script: variables:
    call "script.turn_on" script
    // lib.optionalAttrs (variables != { }) {
      data.variables = ordered (lib.mapAttrsToList (name: value: { ${name} = value; }) variables);
    };

  # hourly forecast into `fc`, read it with forecastHours
  hourlyForecast = call "weather.get_forecasts" weather // {
    data.type = "hourly";
    response_variable = "fc";
    continue_on_error = true;
  };
  forecastHours =
    hours:
    "{{ (fc['${weather}'].forecast if fc is defined and fc and '${weather}' in fc else [])[:${toString hours}] }}";

  # weather conditions that count as rain for the window
  wet = [
    "rainy"
    "pouring"
    "lightning-rainy"
    "snowy"
    "snowy-rainy"
    "hail"
  ];

  ## helpers

  # input_datetime holding only a time of day
  timeOfDay =
    {
      name,
      icon,
      initial ? null,
    }:
    {
      has_date = false;
      has_time = true;
      inherit name icon;
    }
    // lib.optionalAttrs (initial != null) { inherit initial; };

  ## automations

  # turns the room light on with the time-of-day preset when a hue motion
  # sensor (entities.motionSensors) sees motion while it is dark (its light
  # level below `dark` lux) and the light is off. Only on, the lights are
  # turned off by hand. Not while night mode is on, nobody is home or the
  # Roborock is out. `conditions` are extra ones. With `onNightModeEnd`, also
  # when night mode ends while the sensor sees motion (it ends on that motion,
  # which this would otherwise miss)
  motionLight =
    {
      id,
      alias,
      description,
      sensor,
      light,
      dark,
      conditions ? [ ],
      onNightModeEnd ? false,
    }:
    {
      inherit id alias description;
      triggers = [
        {
          trigger = "state";
          entity_id = sensor.motion;
          from = "off";
          to = "on";
        }
      ]
      ++ lib.optional onNightModeEnd {
        trigger = "state";
        entity_id = entities.nightMode;
        from = "on";
        to = "off";
        id = "wake";
      };
      conditions = [
        (state light "off")
        (state sensor.motion "on")
        {
          condition = "numeric_state";
          entity_id = sensor.illuminance;
          below = dark;
        }
        nightModeOff
        anyoneHome
        (notState entities.vacuum [
          "cleaning"
          "returning"
        ])
      ]
      ++ conditions;
      actions = [
        (wakeGrace light)
        (lightPreset {
          lights = light;
          preset = "auto";
          transition = 1;
        })
      ];
      mode = "single";
    };

  # turns the room light on with the time-of-day preset when someone comes
  # into the room (a presence sensor, `presence`) or it gets dark while
  # someone is in it (its light level below `dark` lux), and the light is off.
  # Getting dark only counts once the light has been off for 15 minutes, so
  # turning it off by hand (which darkens the room too) doesn't turn it on
  # again. Only on. Not while `override` (an input_boolean) or night mode is
  # on, or the Roborock is out (it can show up as presence on the radar).
  # Night mode ending while someone is in the room counts as coming in
  presenceLight =
    {
      id,
      alias,
      description,
      presence,
      illuminance,
      light,
      dark,
      override,
    }:
    {
      inherit id alias description;
      triggers = [
        {
          trigger = "state";
          entity_id = presence;
          from = "off";
          to = "on";
          id = "entered";
        }
        {
          trigger = "numeric_state";
          entity_id = illuminance;
          below = dark;
          id = "dark";
        }
        # night mode ending while someone is there (at the desk in the
        # morning) counts as coming in
        {
          trigger = "state";
          entity_id = entities.nightMode;
          from = "on";
          to = "off";
          id = "wake";
        }
      ];
      conditions = [
        (state override "off")
        (state presence "on")
        {
          condition = "numeric_state";
          entity_id = illuminance;
          below = dark;
        }
        nightModeOff
        (state light "off")
        (template ''
          {{ trigger.id != 'dark'
             or now() - states['${light}'].last_changed > timedelta(minutes=15) }}'')
        (notState entities.vacuum [
          "cleaning"
          "returning"
        ])
      ];
      actions = [
        (wakeGrace light)
        (lightPreset {
          lights = light;
          preset = "auto";
          transition = 1;
        })
      ];
      mode = "single";
    };

  # hue tap dial controlling the room light: 1 toggles it (time-of-day preset)
  # and turns all lights off on a long press (Goodnight in the evening), 2 / 3 /
  # 4 pick Bright / Relax / Night (`presets` overrides them), a long 4 turns the
  # room off and the rotary dims (turning it on if it is off). `longPress` maps
  # button_2 / button_3 to extra actions, `before` runs ahead of every press
  dialSwitch =
    {
      id,
      alias,
      description,
      device,
      light,
      goodnight ? startScript entities.scripts.goodnight { },
      before ? [ ],
      presets ? { },
      longPress ? { },
    }:
    let
      buttonPresets = {
        button_2 = "bright";
        button_3 = "relax";
        button_4 = "night";
      }
      // presets;
      press = button: event: sequence: {
        conditions = [
          (template "{{ trigger.id == '${button}' and event_type in [\"${event}\"] }}")
        ];
        inherit sequence;
      };
      preset =
        preset:
        lightPreset {
          lights = "{{ room_light }}";
          inherit preset;
        };
      turnOff = call "light.turn_off" "{{ room_light }}";
    in
    {
      inherit id alias description;
      triggers = map (button: changed "${device}_${button}" { id = button; }) [
        "button_1"
        "button_2"
        "button_3"
        "button_4"
        "rotary"
      ];
      actions = before ++ [
        {
          choose = [
            (press "button_1" "short_release" [
              {
                "if" = [ (state light "on") ];
                "then" = [ turnOff ];
                "else" = [ (preset "auto") ];
              }
            ])
            (press "button_1" "long_press" [
              {
                "if" = [ (template "{{ now().hour >= 20 or now().hour < 5 }}") ];
                "then" = [ goodnight ];
                "else" = [ (call "light.turn_off" entities.allLights) ];
              }
            ])
            (press "button_2" "short_release" [ (preset buttonPresets.button_2) ])
            (press "button_3" "short_release" [ (preset buttonPresets.button_3) ])
            (press "button_4" "short_release" [ (preset buttonPresets.button_4) ])
            (press "button_4" "long_press" [ turnOff ])
            {
              conditions = [
                {
                  condition = "trigger";
                  id = "rotary";
                }
              ];
              sequence = [
                {
                  "if" = [ (state light "off") ];
                  "then" = [
                    {
                      "if" = [ (template "{{ event_type == 'clock_wise' }}") ];
                      "then" = [ (preset "auto") ];
                    }
                  ];
                  "else" = [
                    (
                      call "light.turn_on" "{{ room_light }}"
                      // {
                        data = {
                          brightness_step_pct = "{{ ([([(steps / 4) | round(0, 'ceil') | int, 2] | max), 25] | min) * (1 if event_type == 'clock_wise' else -1) }}";
                          transition = 0.4;
                        };
                      }
                    )
                  ];
                }
              ];
            }
          ]
          ++ lib.mapAttrsToList (button: press button "long_press") longPress;
        }
      ];
      mode = "queued";
      max = 10;
      max_exceeded = "silent";
      variables = ordered [
        { room_light = light; }
        { event_type = "{{ trigger.to_state.attributes.event_type }}"; }
        { steps = "{{ trigger.to_state.attributes.steps | default(0) | int }}"; }
      ];
    };
}
