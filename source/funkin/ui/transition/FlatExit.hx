package funkin.ui.transition;

import flixel.FlxBasic;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.group.FlxGroup;
import flixel.group.FlxGroup.FlxTypedGroup;
import funkin.Preferences;
import funkin.ui.freeplay.SongMenuItem;

/**
 * 退出 State 的扁平控件飞出（与 {@link FlatFlyIn} 入场对称）：
 *
 * - 直接移动**当前 State 自己的真实控件**（不复制、不造替身），各自朝自然方向加速滑出
 *   （`easeInCubic`，只位移，无缩放/旋转/淡变/光效/文字面板）；
 * - 全部滑出后（或到达 `minTotal`）才执行 `onDone` 切场/关闭，切换过程不会再叠黑场/面板；
 * - 挂在 `FlxG.signals.preUpdate` 自驱，不依赖会被 `FlxTween.globalManager.clear()` 清掉的管理器；
 * - 调用的 State 需在退出期间冻结自己的 `update()`（避免选中/布局缓动把位置拽回去）。
 */
typedef ExitSpec =
{
  var root:FlxBasic;
  var dx:Float;
  var dy:Float;
  var delay:Float;
  var dur:Float;
}

private typedef ExitRuntime =
{
  var root:FlxBasic;
  var dx:Float;
  var dy:Float;
  var delay:Float;
  var dur:Float;
  var curDx:Float;
  var curDy:Float;
  var baseX:Float;
  var baseY:Float;
}

class FlatExit
{
  static var active:Bool = false;
  static var elapsed:Float = 0;
  static var total:Float = 0;
  static var onDone:Null<Void->Void> = null;
  static var items:Array<ExitRuntime> = [];

  public static function isActive():Bool
  {
    return active;
  }

  static function speedScale():Float
  {
    return switch (Preferences.transitionSpeed)
    {
      case 'Off': 0.0;
      case 'Fast': 0.65;
      case 'Slow': 1.4;
      default: 1.0;
    };
  }

  /**
   * 开始退场。`specs` 为当前 State 的真实控件根对象与退出位移；`minTotal` 可指定最短停留时间
   * （秒，例如脚本 `exitMovers` 自己跑补间时保证它们不被提前销毁）。
   * 返回 `true` 表示动画已开始且稍后会调 `onDone`；`false` 表示已立刻执行了 `onDone`（转场关闭或无控件）。
   */
  public static function run(specs:Array<ExitSpec>, onDone:Void->Void, ?minTotal:Float = 0):Bool
  {
    if (onDone == null) return false;

    // 上一次没收尾的退场先直接收掉，避免两组控件同时动。
    if (active) finishNow();

    final speedMul:Float = speedScale();
    if (speedMul <= 0 || specs == null || specs.length == 0)
    {
      onDone();
      return false;
    }

    items = [];
    var maxTime:Float = 0;
    for (s in specs)
    {
      if (s == null || s.root == null) continue;
      final delay:Float = Math.max(0, s.delay) * speedMul;
      final dur:Float = Math.max(0.04, s.dur) * speedMul;
      var rx:Float = 0;
      var ry:Float = 0;
      if (Std.isOfType(s.root, SongMenuItem))
      {
        // 行卡片的权威屏幕坐标是 realX/realY（draw() 每帧会用它覆盖 x/y）。
        final row:SongMenuItem = cast s.root;
        rx = row.realX;
        ry = row.realY;
      }
      else if (Std.isOfType(s.root, FlxObject))
      {
        rx = cast(s.root, FlxObject).x;
        ry = cast(s.root, FlxObject).y;
      }
      items.push({
        root: s.root,
        dx: s.dx,
        dy: s.dy,
        delay: delay,
        dur: dur,
        curDx: 0,
        curDy: 0,
        baseX: rx,
        baseY: ry
      });
      maxTime = Math.max(maxTime, delay + dur);
    }

    if (items.length == 0)
    {
      onDone();
      return false;
    }

    total = Math.max(maxTime, Math.max(0, minTotal) * speedMul);
    elapsed = 0;
    FlatExit.onDone = onDone;
    active = true;

    FlxG.signals.preUpdate.add(tick);
    return true;
  }

  /** 直接收尾并调用回调（外部强制结束时用）。 */
  public static function finishNow():Void
  {
    if (!active) return;
    final cb:Null<Void->Void> = onDone;
    cleanup();
    if (cb != null)
    {
      try cb() catch (e:Dynamic) trace('[FlatExit] onDone error: $e');
    }
  }

  /** 静默中止（不调回调，例如 State 被外部直接销毁时）。 */
  public static function cancel():Void
  {
    cleanup();
  }

  static function cleanup():Void
  {
    if (active) FlxG.signals.preUpdate.remove(tick);
    active = false;
    onDone = null;
    items = [];
    elapsed = 0;
    total = 0;
  }

  static function tick():Void
  {
    if (!active) return;

    final dt:Float = Math.max(0.0, Math.min(0.1, FlxG.elapsed));
    elapsed += dt;

    for (w in items)
    {
      final local:Float = Math.max(0.0, Math.min(1.0, (elapsed - w.delay) / w.dur));
      final e:Float = easeInCubic(local);
      applyOffset(w, w.dx * e, w.dy * e);
    }

    if (elapsed >= total)
    {
      for (w in items) applyOffset(w, w.dx, w.dy);
      finishNow();
    }
  }

  static function easeInCubic(t:Float):Float
  {
    return t * t * t;
  }

  static function applyOffset(w:ExitRuntime, nextDx:Float, nextDy:Float):Void
  {
    // SongMenuItem.draw() 每帧会用 realX/realY 覆盖组坐标并重排子层 ⇒ 必须改根坐标。
    if (Std.isOfType(w.root, SongMenuItem))
    {
      final row:SongMenuItem = cast w.root;
      row.x = w.baseX + nextDx;
      row.y = w.baseY + nextDy;
      row.realX = row.x;
      row.realY = row.y;
      w.curDx = nextDx;
      w.curDy = nextDy;
      return;
    }

    final deltaX:Float = nextDx - w.curDx;
    final deltaY:Float = nextDy - w.curDy;
    if (deltaX != 0 || deltaY != 0) shiftLeaves(w.root, deltaX, deltaY);
    w.curDx = nextDx;
    w.curDy = nextDy;
  }

  /** 递归平移叶子 `FlxObject` 坐标（`FlxSpriteGroup` 不自动同步子坐标，绕开组偏移规则）。 */
  static function shiftLeaves(b:FlxBasic, dx:Float, dy:Float):Void
  {
    if (b == null) return;
    if (Std.isOfType(b, FlxGroup))
    {
      final g:FlxTypedGroup<FlxBasic> = cast b;
      for (m in g.members) shiftLeaves(m, dx, dy);
      return;
    }
    if (Std.isOfType(b, FlxObject))
    {
      final o:FlxObject = cast b;
      o.x += dx;
      o.y += dy;
    }
  }
}
