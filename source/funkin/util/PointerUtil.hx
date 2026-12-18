package funkin.util;

import flixel.FlxG;
#if mobile
import flixel.input.touch.FlxTouch;
#end

/**
 * 统一的「指针」输入源：桌面读鼠标，移动端优先读第一根手指。
 *
 * 为什么需要它：`FlxG.mouse` 在部分移动平台上**收不到触摸事件**（OpenFL 不一定把单指
 * 触摸模拟成鼠标事件）。本仓库里已经有几处踩过这个坑（`CustomControlsSubState`、
 * `HitboxLayoutEditor` 都写着「优先读第一根手指」的兜底）。凡是自己在 `update` 里轮询
 * 鼠标的 UI —— 例如 `FlatScroll` 的拖动滚动 —— 都必须走这里，否则手机上就是「点不动、滑不动」。
 *
 * 坐标空间与 `FlxG.mouse.x/y` 完全一致（都是 `FlxGame` 局部坐标），可以直接替换使用。
 */
class PointerUtil
{
  /**
   * 当前是否按住（手指压在屏幕上 或 鼠标左键按下）。
   */
  public static function pressed():Bool
  {
    #if mobile
    final touch:Null<FlxTouch> = activeTouch();
    if (touch != null) return touch.pressed;
    #end

    return FlxG.mouse.pressed;
  }

  /**
   * 本帧是否刚按下。
   */
  public static function justPressed():Bool
  {
    #if mobile
    final touch:Null<FlxTouch> = activeTouch();
    if (touch != null) return touch.justPressed;
    #end

    return FlxG.mouse.justPressed;
  }

  /**
   * 本帧是否刚松开。
   */
  public static function justReleased():Bool
  {
    #if mobile
    final touch:Null<FlxTouch> = activeTouch();
    if (touch != null) return touch.justReleased;
    #end

    return FlxG.mouse.justReleased;
  }

  /**
   * 指针的 x（与 `FlxG.mouse.x` 同一坐标空间）。
   */
  public static function x():Float
  {
    #if mobile
    final touch:Null<FlxTouch> = activeTouch();
    if (touch != null) return touch.x;
    #end

    return FlxG.mouse.x;
  }

  /**
   * 指针的 y（与 `FlxG.mouse.y` 同一坐标空间）。
   */
  public static function y():Float
  {
    #if mobile
    final touch:Null<FlxTouch> = activeTouch();
    if (touch != null) return touch.y;
    #end

    return FlxG.mouse.y;
  }

  /**
   * 是否由手指驱动（用于「拖动列表时不要触发子控件点击」之类的判断）。
   */
  public static function usingTouch():Bool
  {
    #if mobile
    return activeTouch() != null;
    #else
    return false;
    #end
  }

  #if mobile
  /**
   * 取「当前有效的那根手指」：优先按住的，其次本帧刚按下的。
   *
   * 不能直接拿 `list[0]`：`FlxG.touches.list` 里的元素在抬起后还会留几帧，
   * 拿它会让指针「粘」在上一次松手的位置。
   */
  static function activeTouch():Null<FlxTouch>
  {
    var list:Array<FlxTouch> = FlxG.touches.list;
    if (list == null || list.length == 0) return null;

    for (touch in list)
    {
      if (touch == null) continue;
      if (touch.pressed) return touch;
    }

    for (touch in list)
    {
      if (touch == null) continue;
      if (touch.justPressed) return touch;
    }

    return null;
  }
  #end
}
