package funkin.modding.script;

import flixel.FlxG;
import funkin.modding.psych.PsychMods;
import funkin.ui.notifications.NotificationCenter;
import funkin.util.logging.ErrorText;

/**
 * Shows a toast when a mod script misbehaves during a song.
 *
 * Until now a broken script was only ever written to `logs/current.log`. In a windowed exe and on
 * Android that is invisible while playing: the song just looks wrong, and nothing says why. This
 * posts the same information into {@link NotificationCenter}, which is parented to `FlxG.stage` and
 * therefore survives the state switch into gameplay.
 *
 * Three rules keep it from becoming its own problem:
 *
 * - **Coalesced per song.** One broken scriptchart can produce hundreds of errors; the player gets
 *   at most {@link MAX_TOASTS_PER_SONG} cards, and every further error only bumps a counter that
 *   the next card mentions ("另有 N 个错误").
 * - **De-duplicated.** The same file + callback + message never posts twice, which also covers the
 *   per-frame `onUpdate` case where the rate limiter in `PsychLuaManager` reports at 1/10/100.
 * - **Off during gameplay is not an option, off for noise is.** Note kinds and event names are
 *   *probed* for scripts and miss all the time in a normal mod; those never reach here, because only
 *   a file that was actually found and then failed to load or run calls in.
 */
@:nullSafety
class ScriptErrorNotifier
{
  /** How many separate cards one song may show. Three fits on screen without covering the strums. */
  public static inline final MAX_TOASTS_PER_SONG:Int = 3;

  /** Longest message put into a card; the log keeps the whole thing. */
  public static inline final MAX_MESSAGE_CHARS:Int = 160;

  /** Keys already shown this song, so a repeating failure only costs one card. */
  static var _shown:Map<String, Bool> = new Map<String, Bool>();

  /** How many cards have been posted this song. */
  static var _posted:Int = 0;

  /** Errors suppressed after {@link MAX_TOASTS_PER_SONG} cards were used. */
  static var _suppressed:Int = 0;

  /**
   * Report a script which was found but failed to load.
   *
   * Only a script that actually exists gets here. A `MISSING` report - the normal outcome of
   * probing `custom_notetypes/<kind>.lua` for a note kind that has no script - stays in the log
   * where it belongs.
   *
   * @param path The mod-relative path of the script.
   * @param detail The parser message.
   */
  public static function reportLoadFailure(path:String, detail:String):Void
  {
    if (path == null || path.length == 0) return;

    var name:String = haxe.io.Path.withoutDirectory(path);
    var mod:String = modOfScript(path);

    var lines:Array<String> = [];
    if (mod.length > 0) lines.push('来自 $mod');
    // 解析器给的是英文（Lua 的 `attempt to index a nil value` 之类），卡片要给玩家看。
    var detail:String = shorten(ErrorText.localize(detail));
    if (detail.length > 0) lines.push(detail);

    // The file name leads the title: it is the thing the player can go and open.
    show('FAILED|$path', '脚本加载失败：$name', lines.join('\n'), 'error');
  }

  /**
   * Report a callback which threw while the song was playing.
   *
   * @param fileName The script's file name.
   * @param callback The callback that threw.
   * @param message The error message.
   */
  public static function reportRuntimeError(fileName:String, callback:String, message:String):Void
  {
    if (fileName == null || fileName.length == 0) return;

    var lines:Array<String> = [];

    if (callback != null && callback.length > 0) lines.push('$callback() 出错');
    var mod:String = modOfScript(fileName);
    if (mod.length > 0) lines.push('来自 $mod');

    var detail:String = shorten(ErrorText.localize(message));
    if (detail.length > 0) lines.push(detail);

    show('RUNTIME|$fileName|$callback|$message', '歌曲中脚本出错：$fileName', lines.join('\n'), 'error');
  }

  /**
   * Post one card, if this song still has room and this exact problem has not been shown.
   *
   * @param key The de-duplication key.
   * @param title The bold first line.
   * @param body The wrapped body.
   * @param kind The notification kind.
   */
  static function show(key:String, title:String, body:String, kind:String):Void
  {
    if (_shown.exists(key)) return;
    _shown.set(key, true);

    if (_posted >= MAX_TOASTS_PER_SONG)
    {
      // Past the budget every extra card is replaced by the count on the next one, so the player
      // learns "there is more than this" instead of a screen full of cards.
      _suppressed++;
      return;
    }

    _posted++;

    var lines:Array<String> = [];
    if (body != null && body.length > 0) lines.push(body);
    if (_suppressed > 0) lines.push('另有 $_suppressed 个错误，详见 logs/current.log。');

    enqueue({title: title, body: lines.join('\n'), kind: kind});
  }

  /* ===================== deferred delivery ===================== */

  /** Cards waiting for the next frame. */
  static var _queue:Array<PendingToast> = [];

  /** Whether the flush hook is already on the update signal. */
  static var _hooked:Bool = false;

  /**
   * Queue a card for the next frame instead of posting it right now.
   *
   * This is not laziness, it is the only safe point. The two places scripts fail are:
   *
   * - inside `Lua.pcall`, i.e. a C function invoked *from* Lua. `PsychLuaScript` runs the error
   *   branch there and its comment spells out why it writes straight to stdout: re-entering Haxe's
   *   trace system from a C callback is not safe. Building a `TextField` and resolving an embedded
   *   font from the same place is several steps further in the same direction.
   * - inside `onCreate`, part way through the load, with half the HUD not built yet.
   *
   * Flushing from `FlxG.signals.preUpdate` fixes both: it runs early in `FlxGame.update`, with no
   * Lua frame on the stack and the previous frame fully finished. Cards are therefore one frame
   * late, which is invisible - but never lost, which matters when the next thing the script does
   * is crash the song.
   */
  static function enqueue(toast:PendingToast):Void
  {
    _queue.push(toast);
    hookFlush();
  }

  static function hookFlush():Void
  {
    if (_hooked) return;
    _hooked = true;
    FlxG.signals.preUpdate.add(flush);
  }

  static function flush():Void
  {
    if (_queue.length == 0) return;

    var items:Array<PendingToast> = _queue;
    _queue = [];

    // One card per frame. Two scripts can both blow up on the same frame, and the layer happily
    // stacks cards until the playfield is covered; the rest of the batch becomes a count on the
    // next card instead, so the player is told "there is more" without losing the playfield.
    var first:Null<PendingToast> = null;
    var folded:Int = 0;

    for (item in items)
    {
      if (item == null) continue;
      if (first == null) first = item else folded++;
    }

    if (first == null) return;

    var body:String = first.body;

    if (folded > 0)
    {
      body = (body == null || body.length == 0) ? '' : body + '\n';
      body += '同一帧另有 $folded 个错误，详见 logs/current.log。';
    }

    try
    {
      NotificationCenter.show(first.title, body, first.kind, 9.0);
    }
    catch (e:Dynamic)
    {
      // A toast is a convenience. If the notification layer itself cannot be built, the log line
      // the caller already wrote is still the source of truth, so swallowing here loses nothing.
      trace(' WARNING '.warning() + '[ScriptErrorNotifier] could not show a toast: $e');
    }
  }

  /**
   * Work out which mod a script belongs to, for the card body.
   *
   * @param path A mod-relative path (`scripts/x.lua`) or a bare file name (what a Lua error carries).
   * @return The mod folder, or an empty string when it cannot be decided.
   */
  static function modOfScript(path:String):String
  {
    if (path == null || path.length == 0) return '';

    // An absolute path (what `HScriptScript` stores) - take the segment under `mods/`.
    var root:Null<String> = PsychMods.modsRoot();
    if (root != null && path.startsWith(root))
    {
      var rest:String = path.substr(root.length);
      while (rest.length > 0 && (rest.charAt(0) == '/' || rest.charAt(0) == '\\'))
        rest = rest.substr(1);

      var slash:Int = rest.indexOf('/');
      if (slash < 0) slash = rest.indexOf('\\');
      return slash <= 0 ? '' : rest.substring(0, slash);
    }

    // A bare file name: we cannot tell the mod from it, so leave the line out rather than guess.
    if (path.indexOf('/') < 0 && path.indexOf('\\') < 0) return '';

    return PsychMods.currentMod();
  }

  /**
   * Trim a message so the card does not cover the playfield.
   */
  static function shorten(message:String):String
  {
    if (message == null) return '';

    var trimmed:String = StringTools.trim(message);
    if (trimmed.length <= MAX_MESSAGE_CHARS) return trimmed;

    return trimmed.substr(0, MAX_MESSAGE_CHARS - 1) + '…';
  }

  /**
   * Forget everything shown, so the next song starts with a fresh budget.
   *
   * Called from `PsychLuaManager.beginForSong` next to the script teardown.
   */
  public static function resetForSong():Void
  {
    _shown.clear();
    _posted = 0;
    _suppressed = 0;

    // Keep cards already queued: they describe the song that just ended, and dropping them would
    // silently lose the only notice the player gets for a script that broke on its last frame.
  }
}

/**
 * A toast waiting for the next frame.
 */
private typedef PendingToast =
{
  var title:String;
  var body:String;
  var kind:String;
}
