# settings Home Assistant only reads when it starts, not on a reload; the
# deploy says when this file changed and a restart is needed
_: {
  # system_log only fires system_log_event with this, for "System: Automation
  # Errors" (notifications.nix)
  system_log.fire_event = true;
}
