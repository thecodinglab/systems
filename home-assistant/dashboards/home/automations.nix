{ entities, ... }:
let
  inherit (import ./cards.nix)
    section
    heading
    markdown
    half
    full
    onTap
    performAction
    ;

  # a helper that is changed right on the tile
  setting =
    icon: name: entity:
    full { inherit icon name entity; };

  roborock =
    icon: name: part:
    half {
      inherit icon name;
      entity = "sensor.living_room_roborock_${part}_time_left";
    };
in
{
  title = "Automations";
  path = "automations";
  icon = "mdi:robot";
  type = "sections";
  max_columns = 3;
  sections = [
    (section [
      (heading "mdi:text-box-check-outline" "Evening digest")
      (markdown "Everything that isn't urgent goes into one push in the evening, written up by Claude: batteries, Roborock parts, the upstairs clean, rooms too cold, devices offline, backups, failed automations and what the house did on its own. It goes out at the digest time while you are home (or when you get home, until 21:00), at most once a day and only with something in it.")
      (setting "mdi:clock-outline" "Digest time" "input_datetime.digest_time")
      (setting "mdi:text-box-outline" "Lines waiting" "sensor.digest_notes")
      (full (
        {
          entity = "script.evening_digest";
          name = "Send now";
          icon = "mdi:send";
          hide_state = true;
        }
        // onTap (performAction "script.evening_digest" { data.again = true; })
      ))
    ])
    (section [
      (heading "mdi:palette" "Light presets")
      (markdown "The **auto** preset (button 1 and the dial) is Bright during the day, Relax from sunset or the relax time (whichever comes first) and Night from the night time until the bright time. Lights still on Bright fade to Relax once in the evening. **Night mode** comes on with Goodnight, or by itself after the night time once every lamp has been off for 15 min and nobody is in the living room or at the desk. It ends once someone is up after the bright time (kitchen motion, a downstairs dial, 10 min at the desk), at noon at the latest. While it is on, the motion and presence lights stay off and the sensor at the bathroom door only turns the bedroom Ökensand on at 3 % for a few minutes.")
      (setting "mdi:white-balance-sunny" "Bright from" "input_datetime.lights_bright_from")
      (setting "mdi:weather-sunset-down" "Relax from (at the latest)" "input_datetime.lights_relax_from")
      (setting "mdi:weather-night" "Night from" "input_datetime.lights_night_from")
      (setting "mdi:weather-night" "Night mode" entities.nightMode)
    ])
    (section [
      (heading "mdi:blinds" "Blinds & window")
      (markdown "The external venetian blinds are on the south-west façade, which gets direct sun from late morning (about 10:00 in winter, 12:00 in summer) until sunset. They go to Privacy (top up, bottom blades at 35 %) once the sun is up, but not before the time below, and close fully at dusk. The bottom pair stays at Privacy during the day (the house opposite shades it, the pavement is in front of it). On days forecast at or above the sun protection temperature, or above 25 °C at the bathroom door upstairs, only the top pair goes to Shade while the sun is on the façade (with **sun tracking slats**, its blades follow the sun's height instead of 50 %; to be tuned in summer); in the cool season the sun is left in to warm the room and the plants. Storm protection raises all blinds and closes the window on gusts at or above the threshold (measured nearby, or forecast for the hour in progress), thunder or hail in that hour, or an official MeteoSwiss red wind warning or orange+ thunderstorm warning, and blocks lowering them until it has been calm for 45 min.")
      (setting "mdi:blinds-open" "Open top blinds after" "input_datetime.blinds_open_after")
      (setting "mdi:thermometer-high" "Sun protection from" "input_number.sun_protection_temperature")
      (setting "mdi:angle-acute" "Sun tracking slats" "input_boolean.sun_tracking_slats")
      (setting "mdi:window-open-variant" "Keep window open" entities.windowKeepOpen)
      (setting "mdi:sun-angle-outline" "Sun on the blinds" "binary_sensor.living_room_sun_on_blinds")
      (setting "mdi:weather-windy-variant" "Storm gust threshold" "input_number.storm_gust_threshold")
      (setting "mdi:weather-windy" "Storm protection active" "input_boolean.storm_protection")
      (setting "mdi:weather-lightning" "Last storm detected" "input_datetime.storm_last_detected")
    ])
    (section [
      (heading "mdi:radiator" "Heating & airing")
      (markdown "In the heating period (below 15 °C outside) the living room window opens fully for 5-10 min at each airing time while you are home or were home within the last 48 h, unless it rains, storm protection is on or the window was just open. **Air now** opens it whatever the weather. After 45 min open below 12 °C outside the window closes itself, unless **Keep window open** is on. A room averaging below 19 °C over 3 days goes into the evening digest with a prepared email to Wincasa.")
      (setting "mdi:window-open-variant" "Automatic airing" "automation.heating_airing_reminder")
      (setting "mdi:play" "Air now" "script.airing")
      (setting "mdi:weather-sunset-up" "Morning" "input_datetime.airing_time_morning")
      (setting "mdi:white-balance-sunny" "Midday" "input_datetime.airing_time_midday")
      (setting "mdi:weather-sunset-down" "Evening" "input_datetime.airing_time_evening")
      (setting "mdi:bed-outline" "Bedroom, 3 day mean" "sensor.bedroom_temperature_3_day_mean")
      (setting "mdi:countertop-outline" "Kitchen, 3 day mean" "sensor.kitchen_temperature_3_day_mean")
    ])
    (section [
      (heading "mdi:robot-vacuum" "Roborock")
      (markdown "Cleans downstairs once a day after you have been away for 10 min (09:00-19:00), or at the fallback time if it has not run yet. Mops on Mondays and Thursdays, vacuums only on the other days. **Upstairs** on the home view washes the mop, then guides you through carrying it up and back down, and empties the dustbin and washes the mop once it is on the dock again. When someone comes home while it is cleaning, it goes back to the dock. A week after the last upstairs clean, and when parts need cleaning, the evening digest says so, with buttons to start the upstairs clean or reset a counter.")
      (setting "mdi:clock-outline" "Fallback time" "input_datetime.roborock_fallback_time")
      (setting "mdi:stairs-up" "Upstairs last cleaned" "sensor.upstairs_last_cleaned")
      (roborock "mdi:eye-outline" "Sensors" "sensor")
      (roborock "mdi:brush" "Side brush" "side_brush")
      (roborock "mdi:brush-variant" "Main brush" "main_brush")
      (roborock "mdi:air-filter" "Filter" "filter")
      (roborock "mdi:filter-outline" "Dock strainer" "dock_strainer")
      (roborock "mdi:brush-outline" "Dock brush" "dock_maintenance_brush")
    ])
  ];
}
