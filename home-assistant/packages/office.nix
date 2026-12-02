{
  entities,
  ordered,
  jinjaList,
  state,
  template,
  onePersonHome,
  nightModeOff,
  call,
  presenceLight,
  ...
}:
let
  inherit (entities) lights officePresence;

  override = state "input_boolean.office_light_override" "off";

  # turned off while working, the bedroom only during the day
  otherRooms = [
    lights.kitchen
    lights.livingRoom
  ];
in
{
  automation = [
    # like the living room; for now the office is one on/off relay, which
    # takes every preset as plain on
    (presenceLight {
      id = "1753172024868";
      alias = "Office: Light On When Occupied";
      description = "Turns the office lights on with the time-of-day preset when someone comes to the desk and it is dark enough, or when it gets dark while someone is at the desk, and they are off. Getting dark only counts once the lights have been off for 15 minutes, so turning them off by hand (which darkens the room too) doesn't turn them on again. Not while night mode is on or the Roborock is out (it can show up as presence on the radar).";
      presence = officePresence;
      illuminance = "sensor.office_presence_sensor_illuminance";
      light = lights.office;
      # the same as the living room
      dark = 150;
      override = "input_boolean.office_light_override";
    })
    {
      id = "1753172088711";
      alias = "Office: Light Off When Vacant";
      description = "Turns the office lights off after 5 minutes without presence.";
      triggers = [
        {
          trigger = "state";
          entity_id = officePresence;
          to = "off";
          for.minutes = 5;
        }
      ];
      conditions = [ override ];
      actions = [ (call "light.turn_off" lights.office) ];
      mode = "single";
    }
    {
      id = "1792500000009";
      alias = "Office: Turn Off Other Rooms While Working";
      description = "Only while one person is home (nobody else could be using the other rooms): after 15 minutes of continuous presence in the office, turns off the kitchen and living room lights, and between 08:00 and 19:00 also the bedroom (unless the wake-up sunrise is running).";
      triggers = [
        {
          trigger = "state";
          entity_id = officePresence;
          to = "on";
          for.minutes = 15;
        }
      ];
      conditions = [
        onePersonHome
        nightModeOff
      ];
      actions = [
        {
          variables = ordered [
            {
              bedroom_ok = ''
                {{ today_at('08:00') <= now() < today_at('19:00')
                   and is_state('${entities.scripts.sunrise}', 'off') }}'';
            }
            {
              targets = ''
                {{ (${jinjaList otherRooms}
                    + (['${lights.bedroom}'] if bedroom_ok else []))
                   | select('is_state', 'on') | list }}'';
            }
          ];
        }
        (template "{{ targets | count > 0 }}")
        (call "light.turn_off" "{{ targets }}" // { data.transition = 5; })
      ];
      mode = "single";
    }
  ];
  input_boolean = {
    office_light_override = {
      icon = "mdi:lightbulb-auto-outline";
      name = "Light Override";
    };
  };
}
