package funkin.ui.notifications;

import flixel.FlxG;
import openfl.display.Stage;

/**
 * Global, Windows-style notification API.
 *
 * ```haxe
 * import funkin.ui.notifications.NotificationCenter;
 *
 * NotificationCenter.success('已保存', '设置已写入存档。');
 * NotificationCenter.show('模组加载完成', '3 个模组已启用。', NotificationKind.WARNING, 8);
 * ```
 *
 * The toasts live on `FlxG.stage`, not on the current state, so they keep playing across state
 * transitions (title -> menu -> gameplay) and can be posted from anywhere: states, substates,
 * gameplay code, Lua/hscript mods (which reach the class through Polymod's default imports).
 *
 * Notifications posted before the engine can draw (during preload, or from a background thread's
 * callback) are queued and flushed on the first frame the stage exists.
 */
class NotificationCenter
{
  /**
   * Default visible time of a toast, in seconds.
   */
  public static inline final DEFAULT_DURATION:Float = 5.0;

  static var layer:Null<NotificationLayer> = null;

  static var deferred:Array<NotificationData> = [];

  static var flushHooked:Bool = false;

  /**
   * Post a notification.
   *
   * @param title    Bold first line.
   * @param body     Optional wrapped body.
   * @param kind     Accent / icon: info (default), success, warning, error.
   * @param duration Seconds the toast stays fully visible (clamped to 1..30).
   */
  public static function show(title:String, body:String = '', ?kind:NotificationKind, ?duration:Float):Void
  {
    if (title == null || title.length == 0) return;

    var data:NotificationData = {
      title: title,
      body: body == null ? '' : body,
      kind: kind == null ? NotificationKind.INFO : kind,
      duration: duration == null ? DEFAULT_DURATION : Math.max(1.0, Math.min(30.0, duration))
    };

    var target:Null<NotificationLayer> = ensureLayer();
    if (target == null)
    {
      // No stage yet (preload, or a callback fired before `FlxG` was live). Keep the message and
      // let `onFrame` retry; without arming the hook here nothing would ever pick it up.
      hookFlush();
      deferred.push(data);
      return;
    }

    target.push(data);
  }

  /**
   * Create the toast layer on the current stage, if there is one.
   *
   * Not required before the first {@link show} (that creates the layer lazily), but calling it
   * early from `InitState` makes the layer's z-order relative to other stage-level children
   * predictable: it is added before the title screen instead of in the middle of it.
   */
  public static function init():Void
  {
    hookFlush();
    ensureLayer();
  }

  /**
   * Shortcut for a plain informational toast.
   */
  public static inline function info(title:String, body:String = '', duration:Float = DEFAULT_DURATION):Void
  {
    show(title, body, NotificationKind.INFO, duration);
  }

  /**
   * Shortcut for a "it worked" toast.
   */
  public static inline function success(title:String, body:String = '', duration:Float = DEFAULT_DURATION):Void
  {
    show(title, body, NotificationKind.SUCCESS, duration);
  }

  /**
   * Shortcut for something the player should notice but which is not fatal.
   */
  public static inline function warning(title:String, body:String = '', duration:Float = 6.0):Void
  {
    show(title, body, NotificationKind.WARNING, duration);
  }

  /**
   * Shortcut for a failure. Errors stay a little longer, because they usually carry details.
   */
  public static inline function error(title:String, body:String = '', duration:Float = 8.0):Void
  {
    show(title, body, NotificationKind.ERROR, duration);
  }

  /**
   * Remove every toast (visible and queued) without animation.
   */
  public static function clear():Void
  {
    deferred = [];
    layer?.clear();
  }

  /**
   * Create (or reattach) the layer, and flush anything that was posted too early.
   *
   * @return The layer, or `null` when the stage does not exist yet.
   */
  static function ensureLayer():Null<NotificationLayer>
  {
    var stage:Null<Stage> = FlxG.stage;
    // `FlxG.game` is null until `FlxGame` finishes constructing, which is exactly the window in
    // which the preloader runs. Toasts spawned then would never animate (nothing drives
    // `FlxTween` yet), so wait for the first real frame instead.
    if (stage == null || FlxG.game == null) return null;

    if (layer == null)
    {
      layer = new NotificationLayer();
      stage.addChild(layer);
      hookFlush();
    }
    else if (layer.parent != stage)
    {
      // `FlxG.resetGame()` (and window recreation) empties the stage; put the layer back on top.
      if (layer.parent != null) layer.parent.removeChild(layer);
      stage.addChild(layer);
    }

    flushDeferred();
    return layer;
  }

  /**
   * Keep retrying while notifications are waiting for a stage.
   */
  static function hookFlush():Void
  {
    if (flushHooked) return;
    flushHooked = true;
    FlxG.signals.preUpdate.add(onFrame);
  }

  static function onFrame():Void
  {
    if (deferred.length == 0) return;
    if (FlxG.stage == null || FlxG.game == null) return;

    ensureLayer();
  }

  static function flushDeferred():Void
  {
    if (deferred.length == 0 || layer == null) return;

    var items:Array<NotificationData> = deferred;
    deferred = [];

    for (item in items)
    {
      if (item != null) layer.push(item);
    }
  }
}
