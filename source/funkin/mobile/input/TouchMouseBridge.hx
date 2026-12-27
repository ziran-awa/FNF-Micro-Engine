package funkin.mobile.input;

#if mobile
import flixel.FlxG;
import flixel.input.touch.FlxTouch;
import haxe.ui.backend.flixel.MouseHelper;
import haxe.ui.core.Component;
import openfl.events.MouseEvent;

/**
 * 把移动端手指触摸直接桥接到 HaxeUI（鼠标事件）。
 *
 * ## 为什么不用 stage TouchEvent → 合成 MouseEvent
 * `haxeui-flixel` 后端只认 `MouseHelper` 里的鼠标流程；旧实现把 `TouchEvent.stageX/stageY`
 * 原样塞进合成 MouseEvent，再由 MouseHelper 用 `scaleMode.scale/offset` 反算世界坐标。
 * 一旦横竖屏切换 / 非等比缩放后两者的换算存在偏差，就会出现「界面显示正常，但整页点不动」。
 *
 * 现在改成每帧轮询 `FlxG.touches`：FlxTouch 的 `x/y` 已经是 HaxeFlixel 的世界坐标
 * （与 `FlxG.width/height`、HaxeUI 布局坐标一致），直接传进 `MouseHelper.onWorldMouse()`，
 * 不再经过 stage 坐标反算，横屏 / 竖屏 / 全屏拉伸下坐标都精确对应。
 *
 * 如果平台自己把触摸模拟成了真实鼠标事件，则按类型跳过合成的那一条，避免一次点击触发两次。
 */
class TouchMouseBridge
{
  static var installed:Bool = false;

  /** 本帧是否收到过系统给的（真实）鼠标事件（按类型分别记录）。 */
  static var sawRealMouseDown:Bool = false;
  static var sawRealMouseUp:Bool = false;
  static var sawRealMouseMove:Bool = false;

  static var active:Bool = false;
  static var activeTouchId:Int = -1;
  static var lastX:Float = 0;
  static var lastY:Float = 0;

  /**
   * 挂在 `InitState` 里，全局只装一次。
   */
  public static function install():Void
  {
    if (installed) return;
    installed = true;

    FlxG.stage.addEventListener(MouseEvent.MOUSE_DOWN, onRealMouse);
    FlxG.stage.addEventListener(MouseEvent.MOUSE_UP, onRealMouse);
    FlxG.stage.addEventListener(MouseEvent.MOUSE_MOVE, onRealMouse);

    FlxG.signals.postUpdate.add(pollTouches);
  }

  static function onRealMouse(event:MouseEvent):Void
  {
    if (event == null) return;
    switch (event.type)
    {
      case MouseEvent.MOUSE_DOWN:
        sawRealMouseDown = true;
      case MouseEvent.MOUSE_UP:
        sawRealMouseUp = true;
      default:
        sawRealMouseMove = true;
    }
  }

  /**
   * 每帧把当前触摸状态映射成 HaxeUI 的 MOVE / DOWN / UP / CLICK 流程。
   */
  static function pollTouches():Void
  {
    final roots:Array<Component> = @:privateAccess haxe.ui.core.Screen.instance.rootComponents;
    if (roots == null || roots.length == 0)
    {
      active = false;
      activeTouchId = -1;
      resetRealFlags();
      return;
    }

    final touch:Null<FlxTouch> = findTouch();
    if (touch == null)
    {
      if (active)
      {
        emit(MouseEvent.MOUSE_MOVE, lastX, lastY, false);
        emit(MouseEvent.MOUSE_UP, lastX, lastY, false);
        active = false;
        activeTouchId = -1;
      }
      resetRealFlags();
      return;
    }

    final x:Float = touch.x;
    final y:Float = touch.y;

    if (!active)
    {
      if (!(touch.pressed || touch.justPressed || touch.justReleased))
      {
        resetRealFlags();
        return;
      }
      active = true;
      activeTouchId = touch.touchPointID;
      lastX = x;
      lastY = y;
      // 先发 MOVE：HaxeUI 的悬停 / 命中目标判断依赖移动过。
      emit(MouseEvent.MOUSE_MOVE, x, y, true);
      emit(MouseEvent.MOUSE_DOWN, x, y, true);
      if (touch.justReleased)
      {
        emit(MouseEvent.MOUSE_MOVE, x, y, false);
        emit(MouseEvent.MOUSE_UP, x, y, false);
        active = false;
        activeTouchId = -1;
      }
      resetRealFlags();
      return;
    }

    if (Math.abs(x - lastX) >= 0.5 || Math.abs(y - lastY) >= 0.5)
    {
      lastX = x;
      lastY = y;
      emit(MouseEvent.MOUSE_MOVE, x, y, true);
    }

    if (touch.justReleased || !touch.pressed)
    {
      lastX = x;
      lastY = y;
      emit(MouseEvent.MOUSE_MOVE, x, y, false);
      emit(MouseEvent.MOUSE_UP, x, y, false);
      active = false;
      activeTouchId = -1;
    }

    resetRealFlags();
  }

  static function findTouch():Null<FlxTouch>
  {
    final list:Array<FlxTouch> = FlxG.touches.list;
    if (list == null || list.length == 0) return null;

    if (active && activeTouchId != -1)
    {
      for (t in list)
      {
        if (t != null && t.touchPointID == activeTouchId) return t;
      }
    }

    for (t in list)
    {
      if (t == null) continue;
      if (t.pressed || t.justPressed) return t;
    }

    for (t in list)
    {
      if (t == null) continue;
      if (t.justReleased) return t;
    }

    return null;
  }

  static function emit(type:String, worldX:Float, worldY:Float, buttonDown:Bool):Void
  {
    final coveredByReal:Bool = switch (type)
    {
      case MouseEvent.MOUSE_MOVE: sawRealMouseMove;
      case MouseEvent.MOUSE_DOWN: sawRealMouseDown;
      case MouseEvent.MOUSE_UP: sawRealMouseUp;
      default: false;
    };
    if (coveredByReal) return;

    MouseHelper.onWorldMouse(type, worldX, worldY, buttonDown);
  }

  static function resetRealFlags():Void
  {
    sawRealMouseDown = false;
    sawRealMouseUp = false;
    sawRealMouseMove = false;
  }
}
#end
