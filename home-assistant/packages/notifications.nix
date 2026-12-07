{
  lib,
  entities,
  ordered,
  jinjaList,
  template,
  call,
  notify,
  digestNote,
  closeWindow,
  startScript,
  ...
}:
let
  inherit (entities) scripts;

  skipNextWakeUp = "input_boolean.bedroom_wake_up_skip_next";

  # what the buttons on actionable notifications (and the digest) do, by their
  # action; the Roborock maintenance lines send ROBOROCK_RESET:<button> on top
  notificationActions = {
    CLOSE_WINDOW = [ closeWindow ];
    WAKEUP_SKIP_NEXT = [ (call "input_boolean.turn_on" skipNextWakeUp) ];
    WAKEUP_UNSKIP = [ (call "input_boolean.turn_off" skipNextWakeUp) ];
    BLINDS_RAISE = [ (startScript scripts.blindPreset { preset = "open"; }) ];
    BLINDS_PRIVACY = [ (startScript scripts.blindPreset { preset = "privacy"; }) ];
    BLINDS_NIGHT = [ (startScript scripts.blindPreset { preset = "night"; }) ];
    ROBOROCK_DOCK = [ (call "vacuum.return_to_base" entities.vacuum) ];
    ROBOROCK_UPSTAIRS_RUN = [ (startScript scripts.roborockUpstairs { }) ];
    ROBOROCK_UPSTAIRS_CLEANED = [
      (
        call "input_datetime.set_datetime" entities.upstairsCleaned
        // {
          data.timestamp = "{{ now().timestamp() }}";
        }
      )
    ];
  };

  # devices worth a line in the digest when they have been offline for a while
  watched =
    entities.datura.kitchen
    ++ entities.datura.livingRoom
    ++ entities.twilight.main
    ++ entities.okensand.bedroom.bulbs
    ++ entities.okensand.livingRoom.bulbs
    ++ [
      "light.office_lamp"
      "light.living_room_stringlights_top"
      "light.living_room_stringlights_stairs"
      "sensor.kitchen_climate_temperature"
      "sensor.bedroom_climate_temperature"
      "sensor.bathroom_climate_temperature"
      entities.officePresence
      entities.livingRoomPresence
      entities.motionSensors.kitchen.motion
      entities.motionSensors.bedroom.motion
    ]
    ++ map (device: "${device}_button_1") (
      with entities.dialSwitches;
      [
        kitchen
        livingRoom
        bedroom
      ]
    )
    ++ [
      "light.living_room_window_open_relay"
      "light.living_room_blind_top_left_up_relay"
      "light.living_room_blind_top_right_up_relay"
      "light.living_room_blind_bottom_left_up_relay"
      "light.living_room_blind_bottom_right_up_relay"
      entities.desktop
      entities.serverRack
    ];
in
{
  automation = [
    {
      id = "1791911061283";
      alias = "Battery: Notify When Low";
      description = "For the evening digest: all battery-powered devices (except the iPhone and the Roborock, which recharge themselves) below 20 %, in one line.";
      triggers = [
        {
          trigger = "event";
          event_type = "digest_collect";
        }
      ];
      conditions = [ (template "{{ low | count > 0 }}") ];
      actions = [
        (digestNote {
          key = "low-battery";
          text = "Low battery: {{ low | join(', ') }}.";
        })
      ];
      mode = "single";
      variables = ordered [
        { threshold = 20; }
        {
          low = "{% set ns = namespace(low=[]) %}{% for s in states.sensor | selectattr(\"attributes.device_class\", \"defined\") | selectattr(\"attributes.device_class\", \"eq\", \"battery\") %}{% if not (s.entity_id is search(\"iphone|roborock\")) and s.state | is_number and s.state | float < threshold %}{% set ns.low = ns.low + [(area_name(s.entity_id) ~ \" \" ~ device_name(s.entity_id)) | trim ~ \" \" ~ s.state | int ~ \"%\"] %}{% endif %}{% endfor %}{% for s in states.binary_sensor | selectattr(\"attributes.device_class\", \"defined\") | selectattr(\"attributes.device_class\", \"eq\", \"battery\") | selectattr(\"state\", \"eq\", \"on\") %}{% set ns.low = ns.low + [(area_name(s.entity_id) ~ \" \" ~ device_name(s.entity_id)) | trim ~ \" low\"] %}{% endfor %}{{ ns.low | unique | list }}";
        }
      ];
    }
    {
      id = "1792500000007";
      alias = "Notifications: Handle Actions";
      description = "Handles the buttons on actionable notifications and the digest: close the window (full run), skip or un-skip tomorrow's wake-up light, raise the blinds / set them to Privacy, send the Roborock to the dock, start the upstairs clean or count it as cleaned by hand and reset Roborock consumables.";
      triggers = [
        {
          trigger = "event";
          event_type = "mobile_app_notification_action";
        }
      ];
      conditions = [
        (template ''
          {{ action in ${jinjaList (lib.attrNames notificationActions)}
             or action.startswith('ROBOROCK_RESET:') }}'')
      ];
      actions = [
        {
          choose =
            lib.mapAttrsToList (action: sequence: {
              conditions = "{{ action == '${action}' }}";
              inherit sequence;
            }) notificationActions
            ++ [
              {
                conditions = "{{ action.startswith('ROBOROCK_RESET:') }}";
                sequence = [ (call "button.press" "{{ action.split(':')[1] }}") ];
              }
            ];
        }
      ];
      variables = ordered [ { action = "{{ trigger.event.data.action | default('') }}"; } ];
      mode = "queued";
      max = 10;
    }
    {
      id = "1792500000013";
      alias = "System: Health Alerts";
      description = "For the evening digest: an important device offline for 30 minutes (when it went, when it came back, and in every digest while it stays offline), a failed automatic backup or none succeeded for 2 days. Only the Raspberry Pi reporting a power problem is pushed right away.";
      triggers = [
        {
          trigger = "state";
          entity_id = watched;
          to = "unavailable";
          for.minutes = 30;
          id = "offline";
        }
        {
          trigger = "state";
          entity_id = watched;
          from = "unavailable";
          id = "back";
        }
        {
          trigger = "state";
          entity_id = "event.backup_automatic_backup";
          attribute = "event_type";
          to = "failed";
          id = "backup_failed";
        }
        {
          trigger = "event";
          event_type = "digest_collect";
          id = "backup_check";
        }
        # devices still offline go into every digest (the line from when they
        # went offline is gone after the first)
        {
          trigger = "event";
          event_type = "digest_collect";
          id = "still_offline";
        }
        {
          trigger = "state";
          entity_id = "binary_sensor.raspberry_pi_power_status";
          to = "on";
          id = "power";
        }
      ];
      actions = [
        {
          choose =
            let
              on = id: conditions: sequence: {
                conditions = [
                  {
                    condition = "trigger";
                    inherit id;
                  }
                ]
                ++ conditions;
                inherit sequence;
              };
            in
            [
              (on "offline"
                [ ]
                [
                  (digestNote {
                    key = "{{ tag }}";
                    text = "{{ name }} ({{ area }}) has been offline since {{ as_local(trigger.to_state.last_changed).strftime('%H:%M') if as_local(trigger.to_state.last_changed).date() == now().date() else as_local(trigger.to_state.last_changed).strftime('%a %H:%M') }}.";
                  })
                ]
              )
              # only after a real outage, not the short ones of a reload
              (on "back"
                [
                  (template "{{ now() - trigger.from_state.last_changed >= timedelta(minutes=30) }}")
                ]
                [
                  (digestNote {
                    key = "{{ tag }}";
                    text = "{{ name }} ({{ area }}) was offline from {{ as_local(trigger.from_state.last_changed).strftime('%H:%M') }} until {{ now().strftime('%H:%M') }}.";
                  })
                ]
              )
              (on "still_offline"
                [ ]
                [
                  {
                    repeat = {
                      for_each = ''
                        {%- set ns = namespace(l=[]) -%}
                        {%- for e in ${jinjaList watched} if is_state(e, 'unavailable') and now() - states[e].last_changed >= timedelta(minutes=30) -%}
                          {%- set ns.l = ns.l + [e] -%}
                        {%- endfor -%} {{ ns.l }}'';
                      sequence = [
                        (digestNote {
                          key = "offline-{{ repeat.item }}";
                          text = "{{ device_name(repeat.item) or state_attr(repeat.item, 'friendly_name') or repeat.item }} ({{ area_name(repeat.item) or 'no area' }}) is still offline, since {{ as_local(states[repeat.item].last_changed).strftime('%a %H:%M') }}.";
                        })
                      ];
                    };
                  }
                ]
              )
              (on "backup_failed"
                [ ]
                [
                  (digestNote {
                    key = "backup";
                    text = "The automatic backup failed: {{ state_attr('event.backup_automatic_backup', 'failed_reason') or 'unknown reason' }}.";
                  })
                ]
              )
              (on "backup_check"
                [
                  (template "{% set last = states('sensor.backup_last_successful_automatic_backup') | as_datetime(none) %} {{ last is none or now() - last > timedelta(days=2) }}")
                ]
                [
                  (digestNote {
                    key = "backup";
                    text = "No automatic backup has succeeded in the last 2 days.";
                  })
                ]
              )
              (on "power"
                [ ]
                [
                  (notify {
                    title = "Raspberry Pi power";
                    message = "The Raspberry Pi reports under-voltage. Check its power supply.";
                    tag = "rpi-power";
                  })
                ]
              )
            ];
        }
      ];
      variables = ordered [
        {
          name = ''
            {{ (device_name(trigger.entity_id) or state_attr(trigger.entity_id, 'friendly_name') or trigger.entity_id)
               if trigger.entity_id | default(none) else ''' }}'';
        }
        { area = "{{ (area_name(trigger.entity_id) if trigger.entity_id | default(none) else none) or 'no area' }}"; }
        { tag = "{{ 'offline-' ~ trigger.entity_id if trigger.entity_id | default(none) else 'system' }}"; }
      ];
      mode = "queued";
      max = 20;
    }
    {
      id = "1792500000034";
      alias = "System: Automation Errors";
      description = "Collects errors of automations and scripts (from the system log) for the evening digest, one line per automation or script with its latest error.";
      triggers = [
        {
          trigger = "event";
          event_type = "system_log_event";
          event_data.level = "ERROR";
        }
      ];
      conditions = [
        (template "{{ trigger.event.data.name | default('') is search('^homeassistant[.]components[.](automation|script)[.]') }}" // {
          alias = "From an automation or script";
        })
        # its own errors would only feed themselves
        (template "{{ not trigger.event.data.name.endswith('.system_automation_errors') }}")
      ];
      actions = [
        (digestNote {
          key = "error-{{ source }}";
          text = "Error in {{ source }}: {{ message[:160] }}";
        })
      ];
      variables = ordered [
        { source = "{{ trigger.event.data.name.split('.')[3:] | join('.') or trigger.event.data.name }}"; }
        {
          message = "{{ (trigger.event.data.message if trigger.event.data.message is string else trigger.event.data.message | first) | default('') | replace('\\n', ' ') }}";
        }
      ];
      mode = "queued";
      max = 10;
      max_exceeded = "silent";
    }
  ];}
