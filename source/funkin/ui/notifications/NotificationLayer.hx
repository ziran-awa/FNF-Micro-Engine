package funkin.ui.notifications;

import flixel.FlxG;
import openfl.display.Sprite;
import openfl.display.Stage;

/**
 * Bottom-right stack of toasts, parented to `FlxG.stage` so it survives state transitions.
 *
 * Layout is done in game units (1280x720) and the whole layer is scaled to the window, which
 * matches how the rest of the game is drawn.
 *
 * **动画自己数时间，不用 `FlxTween` / `FlxTimer`。** toasts 要跨场景存活，而这两个工具用的是
 * Flixel 的*全局* manager：本项目在切场景时会显式 `FlxTween.globalManager.clear()` /
 * `FlxTimer.globalManager.clear()`（`InitState`、`PlayState`、`FreeplayState`、`ResultState`
 * 都有），一旦玩家在 toast 显示期间切场景，滑入动效会停在半路、倒计时永远不结束 ——
 * 卡片就永久钉在屏幕上。这里改成在 `preUpdate` 里用 `FlxG.elapsed` 推进（这个信号挂在
 * `FlxG.signals` 上，切场景不会清），与场景生命周期完全解耦。
 */
class NotificationLayer extends Sprite
{
  static inline final MARGIN:Float = 12;
  static inline final GAP:Float = 8;

  /**
   * 单帧最多推进多少秒。
   *
   * 加载大文件、切场景、窗口被拖动之后，`FlxG.elapsed` 可能出现几秒甚至几十秒的尖峰；
   * 直接拿来推进动画会让卡片"瞬间闪过"。钳在 0.1s（相当于 10fps 步长）既不会卡动画，
   * 也不会因为一次长帧把倒计时整段吃掉。
   */
  static inline final MAX_STEP:Float = 0.1;

  /**
   * How many toasts are on screen at once. extras wait in `pending`.
   */
  public static inline final MAX_VISIBLE:Int = 3;

  /** Newest first; index 0 sits closest to the bottom edge. */
  var toasts:Array<NotificationToast> = [];

  /**
   * 正在滑出的卡片。
   *
   * 它们已经从 `toasts` 里移除了（位置/槽位要立刻让给下一张），但动画还得有人推 ——
   * 不用 `FlxTween` 之后，驱动者就是本层，所以必须单独记一份，否则卡片会定格在屏幕上永不消失。
   */
  var exiting:Array<NotificationToast> = [];

  var pending:Array<NotificationData> = [];

  var stageWidth:Float = 0;
  var stageHeight:Float = 0;
  var gameWidth:Float = 0;
  var gameHeight:Float = 0;

  public function new():Void
  {
    super();

    mouseEnabled = false;
    mouseChildren = false;

    relayout();
    FlxG.signals.preUpdate.add(onPreUpdate);
  }

  /**
   * Add a notification, or queue it if the screen is already full.
   */
  public function push(data:NotificationData):Void
  {
    // Spam protection: the same message already queued or visible is dropped instead of stacking
    // up five identical cards (mod load errors tend to repeat).
    if (isDuplicate(data)) return;

    if (toasts.length >= MAX_VISIBLE)
    {
      pending.push(data);
      return;
    }

    spawn(data);
  }

  /**
   * Remove every toast immediately, including queued ones.
   */
  public function clear():Void
  {
    pending = [];

    for (toast in toasts.copy())
    {
      if (toast.parent == this) removeChild(toast);
      toast.dispose();
    }

    toasts = [];

    // 滑出中的也一并摘掉，否则它们会留在显示列表上（已经没人在推动画了）。
    for (toast in exiting.copy())
    {
      if (toast.parent == this) removeChild(toast);
      toast.dispose();
    }

    exiting = [];
  }

  /**
   * Stop listening for frame updates. Only used when the layer is thrown away.
   */
  public function dispose():Void
  {
    FlxG.signals.preUpdate.remove(onPreUpdate);
    clear();
  }

  function isDuplicate(data:NotificationData):Bool
  {
    for (toast in toasts)
    {
      if (toast.data.title == data.title && toast.data.body == data.body) return true;
    }

    for (queued in pending)
    {
      if (queued.title == data.title && queued.body == data.body) return true;
    }

    return false;
  }

  function spawn(data:NotificationData):Void
  {
    var toast:NotificationToast = new NotificationToast(data);
    toasts.unshift(toast);
    addChild(toast);

    // 先按槽位放好 y（新卡在最下面一格），再让它从屏幕右外滑进来。
    toast.y = slotY(0, toast);

    // Push the older cards up before this one slides in, so they never overlap.
    reflow();

    var targetX:Float = FlxG.width - NotificationToast.WIDTH - MARGIN;
    toast.playEnter(FlxG.width + 24, targetX, data.duration);
  }

  function dismiss(toast:NotificationToast):Void
  {
    if (toast == null || !toasts.contains(toast)) return;
    if (toast.exiting) return;

    toasts.remove(toast);
    reflow();

    exiting.push(toast);

    toast.playExit(function():Void
    {
      exiting.remove(toast);
      if (toast.parent == this) removeChild(toast);
      toast.dispose();
      pump();
    });
  }

  /**
   * Pull one queued notification in after another one left.
   */
  function pump():Void
  {
    while (pending.length > 0 && toasts.length < MAX_VISIBLE)
    {
      var next:NotificationData = pending.shift();
      if (next != null) spawn(next);
    }
  }

  /**
   * Vertical position of the toast at `index` (0 = bottom).
   */
  function slotY(index:Int, toast:NotificationToast):Float
  {
    var y:Float = FlxG.height - MARGIN;

    for (i in 0...index)
    {
      var other:Null<NotificationToast> = toasts[i];
      if (other != null) y -= other.contentHeight + GAP;
    }

    return y - toast.contentHeight;
  }

  /**
   * Tween every toast to its slot. Also used as a plain relayout when `instant` is true.
   */
  function reflow(instant:Bool = false):Void
  {
    for (i in 0...toasts.length)
    {
      var toast:NotificationToast = toasts[i];
      if (toast == null) continue;

      var target:Float = slotY(i, toast);
      toast.slideTo(target, instant ? 0 : 0.28);
    }
  }

  /**
   * Recompute the layer's scale when the window changes size.
   */
  public function relayout():Void
  {
    var stage:Null<Stage> = FlxG.stage;
    if (stage == null) return;

    stageWidth = stage.stageWidth;
    stageHeight = stage.stageHeight;
    gameWidth = FlxG.width;
    gameHeight = FlxG.height;

    var scale:Float = 1.0;
    if (stageWidth > 0 && stageHeight > 0 && FlxG.width > 0 && FlxG.height > 0)
    {
      scale = Math.min(stageWidth / FlxG.width, stageHeight / FlxG.height);
    }

    this.scaleX = scale;
    this.scaleY = scale;

    // Same letterbox maths flixel uses: centre the logical area inside the window.
    this.x = (stageWidth - FlxG.width * scale) * 0.5;
    this.y = (stageHeight - FlxG.height * scale) * 0.5;

    reflow(true);
  }

  function onPreUpdate():Void
  {
    var stage:Null<Stage> = FlxG.stage;
    if (stage == null) return;

    // The layer can be built before `FlxGame` sets the logical size (a notification posted from
    // the preloader), in which case `FlxG.width/height` were still the 640x480 default and the
    // scale would be wrong forever. Watch both the window and the game size.
    if (stage.stageWidth != stageWidth || stage.stageHeight != stageHeight || FlxG.width != gameWidth || FlxG.height != gameHeight)
    {
      relayout();
    }

    // 推进所有卡片。倒计时到点的先滑出，滑出结束的回调里会把它摘掉。
    var step:Float = FlxG.elapsed;
    if (step <= 0) step = 1 / 60;
    if (step > MAX_STEP) step = MAX_STEP;

    for (toast in toasts.copy())
    {
      if (toast == null) continue;

      toast.update(step);

      if (toast.lifeExpired && !toast.exiting) dismiss(toast);
    }

    // 滑出中的卡片不属于 `toasts` 了，仍然要推进（回调里会把它摘掉）。
    for (toast in exiting.copy())
    {
      if (toast != null) toast.update(step);
    }
  }
}
