# the greeting at the top of the home dashboard: "Greeting Facts" keeps what
# it can talk about (the weather, warnings, the window and blinds, the
# wake-up light, ...) and "Home Greeting" has Claude (the Anthropic
# integration, like the digest) write a sentence or two from them once they
# have settled for 15 minutes (the weather flips between cloudy and partly
# cloudy now and then), with the forecast for the rest of the day (or
# tomorrow, in the evening) added. If that fails, or the text has a number
# that isn't in the facts, the dashboard gets the blinds and the wake-up
# light as plain sentences instead
{
  entities,
  ordered,
  ...
}:
let
  inherit (entities) weather meteoswiss;
  factsSensor = "sensor.greeting_facts";

  # the weather conditions as words, the rest read fine as they are
  conditions = builtins.toJSON {
    clear-night = "clear";
    partlycloudy = "partly cloudy";
    lightning = "thunderstorms";
    lightning-rainy = "thunderstorms with rain";
    snowy-rainy = "sleet";
    windy-variant = "windy and cloudy";
    exceptional = "unusual weather";
  };

  # sets `blinds` and `wake`, the two sentences the dashboard always had
  blindsAndWake = ''
    {%- set ns = namespace(open=0, wake=''') -%}
    {%- for e in ${builtins.toJSON entities.blinds.all} -%}
      {%- if not is_state(e, 'closed') %}{% set ns.open = ns.open + 1 %}{% endif -%}
    {%- endfor -%}
    {%- if is_state('input_boolean.bedroom_wake_up_light', 'on') and is_state('input_boolean.bedroom_wake_up_skip_next', 'off') -%}
      {%- for d in range(8) if not ns.wake -%}
        {%- set day = now() + timedelta(days=d) -%}
        {%- set name = day.strftime('%A') | lower -%}
        {%- set t = states('input_datetime.bedroom_wake_up_' ~ name ~ '_time')[:5] -%}
        {%- if is_state('input_boolean.bedroom_wake_up_' ~ name, 'on') and (d > 0 or t > now().strftime('%H:%M')) -%}
          {%- set ns.wake = t ~ (' today' if d == 0 else ' tomorrow' if d == 1 else ' on ' ~ day.strftime('%A')) -%}
        {%- endif -%}
      {%- endfor -%}
    {%- endif -%}
    {%- set blinds = 'The blinds are closed.' if ns.open == 0 else 'The blinds are open.' if ns.open == 4 else ns.open ~ ' of 4 blinds are open.' -%}
    {%- set wake = 'Wake-up light at ' ~ ns.wake ~ '.' if ns.wake else 'The next wake-up light is skipped.' if is_state('input_boolean.bedroom_wake_up_light', 'on') else 'The wake-up light is off.' -%}'';

  # what the greeting can talk about, each a sentence. Nothing that changes
  # by the minute, every change has the greeting written again
  facts = ''
    ${blindsAndWake}
    {%- set h = now().hour -%}
    {%- set part = 'night' if h < 5 else 'morning' if h < 12 else 'afternoon' if h < 18 else 'evening' -%}
    {%- set f = namespace(l=['It is ' ~ now().strftime('%A') ~ ' ' ~ part ~ ', ' ~ now().day ~ ' ' ~ now().strftime('%B') ~ '.']) -%}
    {%- set w = states('${weather}') -%}
    {%- if w not in ['unavailable', 'unknown'] -%}
      {%- set f.l = f.l + ['Outside it is ' ~ state_attr('${weather}', 'temperature') | round(0) | int ~ ' °C and ' ~ ${conditions}.get(w, w) ~ '.'] -%}
    {%- endif -%}
    {%- if states('${meteoswiss.warningLevel}') | int(0) > 1 -%}
      {%- set kinds = (['wind'] if is_state('${meteoswiss.windWarning}', 'on') else []) + (['thunderstorms'] if is_state('${meteoswiss.thunderstormWarning}', 'on') else []) -%}
      {%- set f.l = f.l + ['MeteoSwiss has a level ' ~ states('${meteoswiss.warningLevel}') ~ ' (' ~ state_attr('${meteoswiss.warningLevel}', 'level_name') ~ ') warning out' ~ (' for ' ~ kinds | join(' and ') if kinds else ''') ~ '.'] -%}
    {%- endif -%}
    {%- if is_state('input_boolean.storm_protection', 'on') -%}
      {%- set f.l = f.l + ['Storm protection is on.'] -%}
    {%- endif -%}
    {%- if not is_state('${entities.window}', 'closed') -%}
      {%- set f.l = f.l + ['The living room window is open.'] -%}
    {%- endif -%}
    {%- set f.l = f.l + [blinds, wake] -%}
    {%- if is_state('${entities.nightMode}', 'on') -%}
      {%- set f.l = f.l + ['Night mode is on.'] -%}
    {%- endif -%}'';

  # the facts with the forecast of weather.get_forecasts (in `forecast`)
  # added: the rest of today, from 18:00 tomorrow
  withForecast = ''
    {%- set days = forecast['${weather}'].forecast if forecast is defined and forecast and '${weather}' in forecast else [] -%}
    {%- set tomorrow = now().hour >= 18 -%}
    {%- set date = (now() + timedelta(days=1 if tomorrow else 0)).date() -%}
    {%- set fc = namespace(l=[]) -%}
    {%- for d in days if not fc.l and as_local(as_datetime(d.datetime)).date() == date -%}
      {%- set rain = d.precipitation_probability | default(0) | int(0) -%}
      {%- set fc.l = [('Tomorrow' if tomorrow else 'Today') ~ ': ' ~ ${conditions}.get(d.condition, d.condition) ~ ', ' ~ d.templow | round(0) | int ~ ' to ' ~ d.temperature | round(0) | int ~ ' °C' ~ (', ' ~ rain ~ '% chance of rain or snow' if rain >= 30 else ''') ~ '.'] -%}
    {%- endfor -%}
    {%- set facts = (state_attr('${factsSensor}', 'facts') or []) + fc.l -%}'';
in
{
  template = [
    {
      sensor = [
        {
          name = "Greeting Facts";
          unique_id = "greeting_facts";
          icon = "mdi:format-list-bulleted";
          state = "${facts}{{ f.l | count }}";
          attributes = {
            facts = "${facts}{{ f.l }}";
            heading = "${facts}{{ 'Good night' if h < 5 else 'Good morning' if h < 12 else 'Good afternoon' if h < 18 else 'Good evening' }}";
            # what the dashboard shows when there is no written greeting
            plain = "${blindsAndWake}{{ blinds ~ '\\n' ~ wake }}";
          };
        }
      ];
    }
    {
      triggers = [
        {
          trigger = "state";
          entity_id = factsSensor;
          attribute = "facts";
          for.minutes = 15;
        }
        {
          trigger = "homeassistant";
          event = "start";
        }
        {
          trigger = "event";
          event_type = "event_template_reloaded";
        }
      ];
      actions = [
        {
          action = "weather.get_forecasts";
          target.entity_id = weather;
          data.type = "daily";
          response_variable = "forecast";
          continue_on_error = true;
        }
        {
          action = "ai_task.generate_data";
          data = {
            task_name = "dashboard greeting";
            entity_id = entities.aiTask;
            instructions = ''
              ${withForecast}
              You write the line of welcome at the top of a smart home's wall tablet, read in passing by the people who live there. Right above it a heading already says "{{ state_attr('${factsSensor}', 'heading') }}".
              Write one or two short sentences, at most 160 characters in all, in plain, warm English.
              Lead with anything that needs attention (a weather warning, storm protection, an open window), then the weather ahead; in the evening and at night also when the wake-up light comes on. Leave out what matters least rather than listing everything.
              Use only these facts. Don't add a greeting, advice, emojis, markdown or anything that isn't stated. Write numbers as digits and keep them and the times as given (24-hour).
              Reply with the text only.

              Facts:
              {% for f in facts %}- {{ f }}
              {% endfor %}'';
          };
          response_variable = "written";
          continue_on_error = true;
        }
      ];
      sensor = [
        {
          name = "Home Greeting";
          unique_id = "home_greeting";
          icon = "mdi:hand-wave-outline";
          device_class = "timestamp";
          state = "{{ now().isoformat() }}";
          attributes =
            let
              # the written text, empty when there is none or it has a number
              # that isn't in the facts (made up or changed)
              checked = ''
                ${withForecast}
                {%- set text = (written.data if written is defined and written and written.data is defined and written.data is string else ''') | replace('\n', ' ') | trim -%}
                {%- set ok = text | length > 0 and text | length <= 240 and text | regex_findall('[0-9]+') | reject('in', facts | join(' ') | regex_findall('[0-9]+')) | list | count == 0 -%}'';
            in
            {
              text = "${checked}{{ text if ok else state_attr('${factsSensor}', 'plain') }}";
              written = "${checked}{{ ok }}";
            };
        }
      ];
    }
  ];
}
