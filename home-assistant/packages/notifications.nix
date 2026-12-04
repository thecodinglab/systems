{
  lib,
  entities,
  ordered,
  jinjaList,
  template,
  call,
  notify,
  clearNotification,
  startScript,
  ...
}:
let
  inherit (entities) scripts;

  skipNextWakeUp = "input_boolean.bedroom_wake_up_skip_next";

  # what the buttons on actionable notifications do, by their action; the
  # Roborock maintenance reminders send ROBOROCK_RESET:<button> on top
  notificationActions = {
    CLOSE_WINDOW = [ (call "cover.close_cover" entities.window) ];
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

  # devices worth a notification when they have been offline for a while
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
      description = "Daily check of all battery-powered devices (except the iPhone and the Roborock, which recharge themselves). Sends one summary while any battery is below 20%.";
      triggers = [
        {
          trigger = "time";
          at = "18:07:00";
        }
      ];
      conditions = [ (template "{{ low | count > 0 }}") ];
      actions = [
        (notify {
          title = "Low battery";
          message = "{{ low | join(\"\\n\") }}";
          tag = "low-battery";
        })
      ];
      mode = "single";
      variables = ordered [
        { threshold = 20; }
        {
          low = "{% set ns = namespace(low=[]) %}{% for s in states.sensor | selectattr(\"attributes.device_class\", \"defined\") | selectattr(\"attributes.device_class\", \"eq\", \"battery\") %}{% if not (s.entity_id is search(\"iphone|roborock\")) and s.state | is_number and s.state | float < threshold %}{% set ns.low = ns.low + [(area_name(s.entity_id) ~ \" \" ~ device_name(s.entity_id)) | trim ~ \": \" ~ s.state | int ~ \"%\"] %}{% endif %}{% endfor %}{% for s in states.binary_sensor | selectattr(\"attributes.device_class\", \"defined\") | selectattr(\"attributes.device_class\", \"eq\", \"battery\") | selectattr(\"state\", \"eq\", \"on\") %}{% set ns.low = ns.low + [(area_name(s.entity_id) ~ \" \" ~ device_name(s.entity_id)) | trim ~ \": low\"] %}{% endfor %}{{ ns.low }}";
        }
      ];
    }
    {
      id = "1792500000007";
      alias = "Notifications: Handle Actions";
      description = "Handles the buttons on actionable notifications: close the window, skip or un-skip tomorrow's wake-up light, raise the blinds / set them to Privacy, send the Roborock to the dock, start the upstairs clean or count it as cleaned by hand and reset Roborock consumables.";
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
      description = "Notifies when an important device has been offline for 30 minutes (and clears it when it is back), when an automatic backup fails or none succeeded for 2 days, and when the Raspberry Pi reports a power problem.";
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
          trigger = "time";
          at = "09:00:00";
          id = "backup_check";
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
                  (notify {
                    title = "Device offline";
                    message = "{{ name }} ({{ area_name(trigger.entity_id) or 'no area' }}) has been offline for 30 minutes.";
                    tag = "{{ tag }}";
                  })
                ]
              )
              (on "back" [ ] [ (clearNotification "{{ tag }}") ])
              (on "backup_failed"
                [ ]
                [
                  (notify {
                    title = "Backup failed";
                    message = "The automatic backup failed: {{ state_attr('event.backup_automatic_backup', 'failed_reason') or 'unknown reason' }}.";
                    tag = "backup";
                  })
                ]
              )
              (on "backup_check"
                [
                  (template "{% set last = states('sensor.backup_last_successful_automatic_backup') | as_datetime(none) %} {{ last is none or now() - last > timedelta(days=2) }}")
                ]
                [
                  (notify {
                    title = "Backup overdue";
                    message = "No automatic backup has succeeded in the last 2 days.";
                    tag = "backup";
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
        { tag = "{{ 'offline-' ~ trigger.entity_id if trigger.entity_id | default(none) else 'system' }}"; }
      ];
      mode = "queued";
      max = 20;
    }
  ];
}
