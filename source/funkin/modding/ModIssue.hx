package funkin.modding;

import funkin.ui.notifications.NotificationKind;

/**
 * One problem Polymod reported while scanning or loading mods.
 *
 * Replaces the old behaviour of popping a modal `window.alert()` for every single error
 * (see `PolymodErrorHandler`): mods with a broken metadata file used to require one click each
 * before the game would finish booting, which on a phone looks like a freeze. The issues are
 * collected here instead and summarised once, in the notification stack.
 */
typedef ModIssue =
{
  /**
   * Severity, reused as the toast's accent colour when the report is shown.
   */
  var kind:NotificationKind;

  /**
   * Short, player-readable description. Already stripped of the `mods/` prefix, see
   * `ModRegistry.toDisplayPath`.
   */
  var message:String;
}
