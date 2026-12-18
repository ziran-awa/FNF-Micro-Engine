package funkin.ui.notifications;

/**
 * One queued notification.
 *
 * Plain data so it can be created before the engine is ready to draw it (the layer defers
 * anything posted during preload, see `NotificationCenter`).
 */
typedef NotificationData =
{
  /**
   * Bold first line, e.g. "已解锁 12 个周目".
   */
  var title:String;

  /**
   * Optional body text, wrapped across several lines. Empty string = title only.
   */
  var body:String;

  /**
   * Drives the accent colour and icon glyph.
   */
  var kind:NotificationKind;

  /**
   * How long the toast stays fully visible, in seconds. Does not include the slide in/out.
   */
  var duration:Float;
}
