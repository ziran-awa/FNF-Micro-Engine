package funkin.ui.notifications;

/**
 * Category of an in-game notification.
 *
 * Decides the accent colour and the icon shown in the toast. The API accepts
 * plain strings too (`NotificationCenter.show('标题', '内容', 'warning')`), so Lua/hscript mods can
 * use it without importing this type.
 *
 * The icon art lives in `assets/preload/images/microui/notice/`:
 * `info.png` (info / success), `notice.png` (warning), `error.png` (error).
 */
enum abstract NotificationKind(String) from String to String
{
  var INFO = 'info';
  var SUCCESS = 'success';
  var WARNING = 'warning';
  var ERROR = 'error';

  /**
   * Accent colour of the icon square and the progress bar, as 0xAARRGGBB.
   */
  public function accentColor():Int
  {
    return switch (cast this : String)
    {
      case 'success': 0xFF3DDC84;
      case 'warning': 0xFFFFB020;
      case 'error': 0xFFFF5A5A;
      default: 0xFF3B9EFF;
    };
  }

  /**
   * Image key (without extension) of the toast icon, passed to `Paths.image()`.
   *
   * There are only three icon files, so `success` shares the blue `info` one: it is a positive
   * notice rather than a separate severity. `warning` deliberately uses `notice.png` (the yellow
   * triangle) instead of the older `warning.png` used by the photosensitivity splash.
   *
   * `enum abstract from String` also lets mods pass bare strings, so accept the common short
   * aliases ('warn' / 'err') too.
   */
  public function iconKey():String
  {
    return switch (cast this : String)
    {
      case 'warning' | 'warn': 'microui/notice/notice';
      case 'error' | 'err': 'microui/notice/error';
      default: 'microui/notice/info';
    };
  }

  /**
   * A single character shown inside the icon square.
   *
   * Only used as a fallback when the PNG above cannot be loaded (older/incomplete asset bundles).
   * Deliberately ASCII / Latin-1: the UI font is a Chinese sans, but symbol coverage differs
   * between platforms and a missing glyph would render as a tofu box.
   */
  public function glyph():String
  {
    return switch (cast this : String)
    {
      case 'success': '+';
      case 'warning': '!';
      case 'error': '×';
      default: 'i';
    };
  }

  /**
   * Chinese label, used by the mods menu / logs when a notification needs to be described.
   */
  public function label():String
  {
    return switch (cast this : String)
    {
      case 'success': '完成';
      case 'warning': '注意';
      case 'error': '错误';
      default: '提示';
    };
  }
}
