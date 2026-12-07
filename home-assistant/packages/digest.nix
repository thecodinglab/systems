# one push in the evening for everything that isn't urgent, instead of a push
# each. Packages add lines with `digestNote` (lib.nix), which fires a
# digest_note event; "Digest Notes" keeps them (a newer one with the same key
# replaces the older one) until the digest has gone out. Things that are
# checked rather than happen (batteries, Roborock parts, ...) add theirs when
# the digest fires digest_collect just before it goes out. Claude (the
# Anthropic integration) turns the lines into a few sentences; if that fails
# the lines go out as they are
{
  entities,
  ordered,
  template,
  isHome,
  notify,
  timeOfDay,
  ...
}:
let
  notesSensor = "sensor.digest_notes";
  digestTime = "input_datetime.digest_time";

  # a digest went out today already; the notes sensor keeps the time of the
  # last one (none before the first)
  sentToday = ''
    (state_attr('${notesSensor}', 'last_sent') is string
     and as_local(as_datetime(state_attr('${notesSensor}', 'last_sent'))).date() == now().date())'';

  # the notes after the trigger: the ones the digest sent taken out (by id,
  # a note that came in meanwhile stays), else the event's note added
  # (replacing one with the same key) or removed
  notes = ''
    {%- set old = (this.attributes.notes if this is defined and this.attributes is defined and this.attributes.notes is defined else []) | list -%}
    {%- if trigger.id == 'sent' -%}
      {%- set sent = trigger.event.data.ids | default([]) -%}
      {%- set new = old | rejectattr('id', 'in', sent) | list -%}
    {%- else -%}
      {%- set d = trigger.event.data -%}
      {%- set kept = old | rejectattr('key', 'eq', d.key) | list -%}
      {%- if d.remove | default(false) -%}
        {%- set new = kept -%}
      {%- else -%}
        {%- set new = (kept + [dict(key=d.key, id=d.key ~ '@' ~ now().isoformat(), text=d.text, actions=d.actions | default([]), priority=d.priority | default(5) | int(5), at=now().isoformat())])[-25:] -%}
      {%- endif -%}
    {%- endif -%}'';
in
{
  automation = [
    {
      id = "1792500000036";
      alias = "Digest: Evening Summary";
      description = "Sends the evening digest at \"Digest Time\" while I am home, or 10 minutes after I come home until 21:00. At most once a day (counting only digests that went out), and only when there is something in it.";
      triggers = [
        {
          trigger = "time";
          at = digestTime;
        }
        {
          trigger = "state";
          entity_id = entities.person;
          to = "home";
          for.minutes = 10;
        }
      ];
      conditions = [
        isHome
        {
          condition = "time";
          after = digestTime;
          before = "21:00:00";
        }
        (template "{{ not ${sentToday} }}" // { alias = "Not sent today"; })
      ];
      actions = [ { action = "script.evening_digest"; } ];
      mode = "single";
    }
  ];

  script.evening_digest = {
    alias = "Evening Digest";
    description = "Collects the lines for the digest (fires digest_collect and gives the checks 10 seconds), has Claude write them up in a few sentences (the lines as they are if that fails or the text seems to miss one: a number or all the longer words of a line not in it), sends them with three of their buttons (by priority) and takes the sent lines off the list. Does nothing when there are no lines, or when a digest went out today already (unless \"Again today\", which \"Send now\" on the dashboard sets).";
    icon = "mdi:text-box-check-outline";
    mode = "single";
    max_exceeded = "silent";
    fields = ordered [
      {
        again = {
          name = "Again today";
          description = "Send it even if a digest went out today already.";
          default = false;
          selector.boolean = null;
        };
      }
    ];
    sequence = [
      (template "{{ (again | default(false)) or not ${sentToday} }}" // {
        alias = "Not sent today (or asked to send again)";
      })
      { event = "digest_collect"; }
      { delay.seconds = 10; }
      {
        variables = ordered [
          { lines = "{{ state_attr('${notesSensor}', 'notes') or [] }}"; }
          { facts = "{{ lines | map(attribute='text') | list }}"; }
          { buttons = "{{ (lines | sort(attribute='priority') | map(attribute='actions') | map('default', []) | sum(start=[]))[:3] }}"; }
        ];
      }
      (template "{{ facts | count > 0 }}" // { alias = "Something to tell"; })
      {
        action = "ai_task.generate_data";
        data = {
          task_name = "evening digest";
          entity_id = entities.aiTask;
          instructions = ''
            You write the one evening push notification of a smart home for the person who lives there, shown on an iPhone lock screen.
            Turn the facts below into a few short sentences (usually two to four) in plain, friendly English, grouping related facts.
            Every fact must be in it, none may be left out.
            Start with what needs doing, then briefly what the house did on its own.
            Use only these facts. Don't add advice, greetings, emojis, markdown or anything that isn't stated. Keep numbers and times as given (24-hour).
            Reply with the notification text only.

            Facts:
            {% for f in facts %}- {{ f }}
            {% endfor %}'';
        };
        response_variable = "written";
        continue_on_error = true;
      }
      {
        variables = ordered [
          {
            message = ''
              {%- set text = written.data if written is defined and written and written.data is defined and written.data is string else ''' -%}
              {#- a line was dropped or changed, unless every number of the lines
                  and one of the longer words of each line are in the text -#}
              {%- set low = text | lower -%}
              {%- set ns = namespace(ok=text | trim | length > 0) -%}
              {%- if facts | join(' ') | regex_findall('[0-9]+') | reject('in', text | regex_findall('[0-9]+')) | list | count > 0 -%}
                {%- set ns.ok = false -%}
              {%- endif -%}
              {%- for f in facts -%}
                {%- set words = f | lower | regex_findall('[a-zäöü]{5,}') -%}
                {%- if words | count > 0 and words | select('in', low) | list | count == 0 -%}
                  {%- set ns.ok = false -%}
                {%- endif -%}
              {%- endfor -%}
              {{ text | trim if ns.ok else facts | join('\n') }}'';
          }
        ];
      }
      (notify {
        title = "Home";
        message = "{{ message }}";
        tag = "digest";
        actions = "{{ buttons }}";
      })
      {
        event = "digest_sent";
        event_data.ids = "{{ lines | map(attribute='id') | list }}";
      }
    ];
  };

  template = [
    {
      triggers = [
        {
          trigger = "event";
          event_type = "digest_note";
          id = "note";
        }
        {
          trigger = "event";
          event_type = "digest_sent";
          id = "sent";
        }
      ];
      sensor = [
        {
          name = "Digest Notes";
          unique_id = "digest_notes";
          icon = "mdi:text-box-outline";
          state = "${notes}{{ new | count }}";
          attributes = {
            notes = "${notes}{{ new }}";
            last_sent = "{{ now().isoformat() if trigger.id == 'sent' else (this.attributes.last_sent if this is defined and this.attributes is defined and this.attributes.last_sent is defined else none) }}";
          };
        }
      ];
    }
  ];

  input_datetime.digest_time = timeOfDay {
    icon = "mdi:text-box-check-outline";
    initial = "18:30:00";
    name = "Digest Time";
  };
}
