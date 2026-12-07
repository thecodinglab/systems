{
  entities,
  dialSwitch,
  motionLight,
  ...
}:
{
  automation = [
    (dialSwitch {
      id = "1791906312244";
      alias = "Kitchen: Dial Switch";
      description = "Hue tap dial. 1: toggle (time-of-day preset) / long: all lights off (20:00-05:00: Goodnight). 2: Bright. 3: Relax. 4: Night / long: room off. Rotary: dim (turns on if off).";
      device = entities.dialSwitches.kitchen;
      light = entities.lights.kitchen;
    })
    (motionLight {
      id = "1792500000021";
      alias = "Kitchen: Light On With Motion";
      description = "Turns the kitchen lights on with the time-of-day preset on motion when it is dark and they are off. Only on, they are turned off by hand. Not while night mode is on, nobody is home or the Roborock is out.";
      sensor = entities.motionSensors.kitchen;
      # night mode ends on motion in the kitchen
      onNightModeEnd = true;
      light = entities.lights.kitchen;
      # first guess, the sensor reads 0-1 lx at dusk
      dark = 40;
    })
  ];
}
