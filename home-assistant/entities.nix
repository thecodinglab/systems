# entity ids that are used by more than one automation or package, renaming a
# device in home assistant only needs a change here
rec {
  phone = "notify.mobile_app_florians_iphone_18";
  # me, the one who gets the notifications
  person = "person.florian";
  # everyone who lives here (part of the time), for the "anyone home" checks;
  # a person whose state is unknown (location off) counts as not home
  people = [
    person
    "person.charly"
  ];
  nightMode = "input_boolean.night_mode";
  # writes the evening digest and the dashboard greeting (the Anthropic
  # integration, set up in the UI)
  aiTask = "ai_task.claude_ai_task";
  weather = "weather.meteoswiss";
  # the rest of the MeteoSwiss integration (custom_components/meteoswiss): the
  # nearest station's 10-minute measurements, the forecast maxima and the
  # official warnings for the home location
  meteoswiss = {
    gust = "sensor.meteoswiss_wind_gust";
    gustMax2h = "sensor.meteoswiss_wind_gust_max_2h";
    gustMax24h = "sensor.meteoswiss_wind_gust_max_24h";
    radiation = "sensor.meteoswiss_global_radiation";
    warningLevel = "sensor.meteoswiss_warning_level";
    windWarning = "binary_sensor.meteoswiss_wind_warning";
    thunderstormWarning = "binary_sensor.meteoswiss_thunderstorm_warning";
  };

  # light groups, one per room
  lights = {
    kitchen = "light.kitchen_lights";
    livingRoom = "light.living_room_lights";
    bedroom = "light.bedroom_lights";
    office = "light.office_lights";
  };
  allLights = with lights; [
    kitchen
    livingRoom
    bedroom
    office
  ];

  datura = {
    kitchen = [
      "light.kitchen_datura_top"
      "light.kitchen_datura_bottom"
    ];
    livingRoom = [
      "light.living_room_datura_top"
      "light.living_room_datura_bottom"
    ];
  };

  # the two bedside lamps, each a main (down) and an ambiance (back) light;
  # light.bedroom_lights groups them with the Ökensand bulbs
  twilight = rec {
    left = {
      main = "light.bedroom_twilight_left_main";
      ambiance = "light.bedroom_twilight_left_ambiance";
    };
    right = {
      main = "light.bedroom_twilight_right_main";
      ambiance = "light.bedroom_twilight_right_ambiance";
    };
    main = [
      left.main
      right.main
    ];
    ambiance = [
      left.ambiance
      right.ambiance
    ];
    all = [
      left.main
      left.ambiance
      right.main
      right.ambiance
    ];
  };

  # the Ökensand lamps, each three colour temperature only bulbs (2202-6535 K)
  # behind one paper shade, controlled through the light group in the room's
  # package; the bulbs themselves are hidden in the entity registry
  okensand =
    let
      lamp = room: {
        group = "light.${room}_okensand";
        bulbs = map (bulb: "light.${room}_okensand_${bulb}") [
          "top"
          "middle"
          "bottom"
        ];
      };
    in
    {
      bedroom = lamp "bedroom";
      livingRoom = lamp "living_room";
    };

  # hue tap dials, see dialSwitch in lib.nix
  dialSwitches = {
    kitchen = "event.kitchen_dial_switch";
    livingRoom = "event.living_room_dial_switch";
    bedroom = "event.bedroom_dial_switch";
  };

  window = "cover.living_room_window";
  # keeps the window from being closed after 45 cold minutes, until it closes
  windowKeepOpen = "input_boolean.window_keep_open";
  # set right before a full close of a window thought to be closed already,
  # so "Window Motor Check" doesn't take the powerless run for a failure
  windowEndStopRun = "input_boolean.window_end_stop_run";
  blinds = rec {
    top = [
      "cover.living_room_blind_top_left"
      "cover.living_room_blind_top_right"
    ];
    bottom = [
      "cover.living_room_blind_bottom_left"
      "cover.living_room_blind_bottom_right"
    ];
    all = top ++ bottom;
  };

  officePresence = "binary_sensor.office_presence_sensor_occupancy";
  livingRoomPresence = "binary_sensor.living_room_presence_sensor_occupancy";
  # hue motion sensors with their light level, see motionLight in lib.nix.
  # The bedroom one is upstairs next to the bathroom door, between the bed
  # and the office (upstairs is one open floor), so it sees everyone on the
  # way to the bathroom; its temperature is the closest there is to one for
  # the gallery
  motionSensors =
    let
      sensor = room: {
        motion = "binary_sensor.${room}_motion_sensor_motion";
        illuminance = "sensor.${room}_motion_sensor_illuminance";
        temperature = "sensor.${room}_motion_sensor_temperature";
      };
    in
    {
      kitchen = sensor "kitchen";
      bedroom = sensor "bedroom";
    };
  desktop = "switch.office_desktop";
  serverRack = "switch.living_room_server_rack";
  vacuum = "vacuum.living_room_roborock";
  # when upstairs was last cleaned, by the robot or by hand (see
  # packages/roborock.nix)
  upstairsCleaned = "input_datetime.roborock_upstairs_cleaned";

  # the plugs that measure what is plugged into them (see packages/energy.nix
  # and the energy view). `device` is the device name, which the entity ids
  # (and the names of the sensors energy.nix adds) start with
  energyMeters =
    map
      (
        meter:
        let
          prefix = "sensor.${meter.id}";
        in
        meter
        // {
          power = "${prefix}_power";
          energy = "${prefix}_energy";
          # running cost, its long-term statistics give the cost per period
          cost = "${prefix}_energy_cost";
          costPerYear = "${prefix}_energy_cost_per_year";
          averagePower = "${prefix}_average_power";
        }
      )
      [
        {
          id = "office_desktop";
          device = "Office Desktop";
          name = "Desktop";
          icon = "mdi:desktop-tower-monitor";
        }
        {
          id = "living_room_server_rack";
          device = "Living Room Server Rack";
          name = "Server rack";
          icon = "mdi:server";
        }
      ];

  # Stadtwerk Winterthur, KlimaSilber 2027 (Kundengruppe Basic): energy, grid
  # and levies in Rp./kWh without VAT. Peak is Monday to Friday 07-13 and
  # 16-20, off-peak all other times; summer is April to September. The power
  # tariff (1.50 Fr. per kW of the month's peak) and the meter fee are for
  # the whole flat and left out
  electricity = {
    plan = "KlimaSilber 2027";
    summer = {
      peak = 25.69;
      offPeak = 22.10;
    };
    winter = {
      peak = 27.69;
      offPeak = 24.25;
    };
    # [from, to) hours of the peak tariff on weekdays
    peakHours = [
      [
        7
        13
      ]
      [
        16
        20
      ]
    ];
    vat = 8.1;
  };

  scripts = {
    airing = "script.airing";
    goodnight = "script.goodnight";
    lightPreset = "script.light_preset";
    roborockClean = "script.roborock_clean";
    roborockUpstairs = "script.roborock_upstairs";
    blindPreset = "script.blind_preset";
    sunrise = "script.bedroom_sunrise";
  };

  # defaults of the lights_*_from helpers, also the fallback while they have
  # no value
  lightTimes = {
    bright = "06:00:00";
    relax = "20:00:00";
    night = "22:30:00";
  };

  # what script.light_preset sets per preset, the dashboard uses them to tell
  # which preset a room is on. The kitchen stays at full brightness in every
  # preset and only gets warmer, the bedroom Twilight lamps have their own
  # calmer ones for the main (down) and ambiance (back) lights, and so does the
  # Ökensand lamp
  lightPresets = {
    generic = {
      bright = {
        brightness_pct = 100;
        color_temp_kelvin = 3000;
      };
      relax = {
        brightness_pct = 60;
        color_temp_kelvin = 2700;
      };
      cozy = {
        brightness_pct = 30;
        color_temp_kelvin = 2200;
      };
      night = {
        brightness_pct = 10;
        color_temp_kelvin = 2200;
      };
    };
    kitchen = {
      bright = {
        brightness_pct = 100;
        color_temp_kelvin = 3000;
      };
      relax = {
        brightness_pct = 100;
        color_temp_kelvin = 2700;
      };
      cozy = {
        brightness_pct = 100;
        color_temp_kelvin = 2400;
      };
      night = {
        brightness_pct = 100;
        color_temp_kelvin = 2200;
      };
    };
    bedroom = {
      main = {
        bright = {
          brightness_pct = 100;
          color_temp_kelvin = 3000;
          effect = "off";
        };
        relax = {
          brightness_pct = 40;
          color_temp_kelvin = 2700;
          effect = "off";
        };
        cozy = {
          brightness_pct = 15;
          color_temp_kelvin = 2200;
          effect = "off";
        };
        night = {
          brightness_pct = 3;
          color_temp_kelvin = 2000;
          effect = "off";
        };
      };
      ambiance = {
        bright = {
          brightness_pct = 70;
          color_temp_kelvin = 2700;
          effect = "off";
        };
        relax = {
          brightness_pct = 70;
          color_temp_kelvin = 2400;
          effect = "off";
        };
        cozy = {
          brightness_pct = 55;
          xy_color = [
            0.555
            0.408
          ];
          effect = "candle";
        };
        night = {
          brightness_pct = 8;
          xy_color = [
            0.575
            0.395
          ];
          effect = "off";
        };
      };
      # colour temperature only, the bulbs clamp to 2202 K
      okensand = {
        bright = {
          brightness_pct = 100;
          color_temp_kelvin = 3000;
          effect = "off";
        };
        relax = {
          brightness_pct = 45;
          color_temp_kelvin = 2700;
          effect = "off";
        };
        cozy = {
          brightness_pct = 30;
          color_temp_kelvin = 2200;
          effect = "candle";
        };
        night = {
          brightness_pct = 3;
          color_temp_kelvin = 2200;
          effect = "off";
        };
      };
    };
  };

  # the living room blind layouts of script.blind_preset, 100 is fully open
  # for both the position and the blades. The bottom pair is in the shadow of
  # the house opposite and faces the pavement, so it stays at Privacy during
  # the day; the sun (and the light for the plants) comes in at the top
  blindPresets =
    let
      pair = position: tilt: { inherit position tilt; };
    in
    {
      privacy = {
        top = pair 100 100;
        bottom = pair 0 35;
      };
      open = {
        top = pair 100 100;
        bottom = pair 100 100;
      };
      # only the top pair keeps the sun out, the bottom stays at Privacy
      shade = {
        top = pair 0 50;
        bottom = pair 0 35;
      };
      closed = {
        top = pair 0 0;
        bottom = pair 0 0;
      };
      night = {
        top = pair 0 0;
        bottom = pair 0 35;
      };
    };

  # blade tilt of the top pair that just keeps direct sun out, by the sun's
  # profile angle on the façade (its height as seen square to the façade):
  # the first step whose `below` the angle is under. Low sun comes in flat
  # and needs the blades nearly shut, high sun gets past more open ones.
  # PLACEHOLDERS until measured in summer (see PLAN.md): the tilt % at which
  # no direct sun gets through at a few sun heights
  slatSteps = [
    {
      below = 15;
      tilt = 20;
    }
    {
      below = 30;
      tilt = 35;
    }
    {
      below = 45;
      tilt = 50;
    }
    {
      below = 90;
      tilt = 65;
    }
  ];
}
