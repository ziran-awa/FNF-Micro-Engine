package funkin.mobile.input;

#if mobile
import flixel.FlxG;
import openfl.events.MouseEvent;
import openfl.events.TouchEvent;

/**
 * 把移动端的手指触摸补成 HaxeUI 能认的鼠标事件。
 *
 * ## 为什么需要
 * `haxeui-flixel` 后端的输入全部来自 `FlxG.stage` 上的 openfl `MouseEvent`
 * （见 `haxe.ui.backend.flixel.MouseHelper`），它**完全不认识 `TouchEvent`**。
 * 而部分移动平台/后端组合不会把单指触摸模拟成鼠标事件（本仓库另外几处也踩过：
 * `CustomControlsSubState`、`HitboxLayoutEditor` 都手写了「优先读第一根手指」的兜底）。
 * 结果就是纯 HaxeUI 写的页面 —— 最典型的是「设置」—— 在手机上**整页点不动**，
 * 而主菜单 / Freeplay 走 `FlxG.touches`，看起来一切正常。
 *
 * ## 怎么补才安全
 * 只有在**真的收不到系统鼠标事件**时才补发。合成事件不立即派发，而是压缩到
 * `FlxG.signals.postUpdate` 统一处理：那一帧里若已经收到过系统的 `MOUSE_DOWN/UP/MOVE`，
 * 说明平台自带模拟，直接丢弃合成事件，避免一次点击被处理两次（开关会「点了没变」）。
 */
class TouchMouseBridge
{
  static var installed:Bool = false;

  /** 本帧是否收到过系统给的（真实）鼠标事件。 */
  static var sawRealMouse:Bool = false;

  /** 本帧待补发的合成事件。 */
  static var pending:Array<MouseEvent> = [];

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

    // 用捕获阶段：万一以后有人给某个显示对象加了 `stopPropagation`，桥也还能收到。
    FlxG.stage.addEventListener(TouchEvent.TOUCH_BEGIN, onTouchBegin, true);
    FlxG.stage.addEventListener(TouchEvent.TOUCH_MOVE, onTouchMove, true);
    FlxG.stage.addEventListener(TouchEvent.TOUCH_END, onTouchEnd, true);

    FlxG.signals.postUpdate.add(flush);
  }

  static function onRealMouse(_:MouseEvent):Void
  {
    sawRealMouse = true;
  }

  static function onTouchBegin(event:TouchEvent):Void
  {
    if (event == null) return;
    // 先给一个 MOVE：HaxeUI 的 hover / 命中目标判断依赖「移动过」。
    pending.push(makeMouse(MouseEvent.MOUSE_MOVE, event.stageX, event.stageY, true));
    pending.push(makeMouse(MouseEvent.MOUSE_DOWN, event.stageX, event.stageY, true));
  }

  static function onTouchMove(event:TouchEvent):Void
  {
    if (event == null) return;
    pending.push(makeMouse(MouseEvent.MOUSE_MOVE, event.stageX, event.stageY, true));
  }

  static function onTouchEnd(event:TouchEvent):Void
  {
    if (event == null) return;
    pending.push(makeMouse(MouseEvent.MOUSE_MOVE, event.stageX, event.stageY, false));
    pending.push(makeMouse(MouseEvent.MOUSE_UP, event.stageX, event.stageY, false));
  }

  /**
   * 每帧末尾统一处理：平台自己有鼠标模拟就丢弃，没有才补发。
   */
  static function flush():Void
  {
    if (pending.length > 0 && !sawRealMouse)
    {
      final queue:Array<MouseEvent> = pending;
      pending = [];

      // HaxeUI 的 `MouseHelper` 是自己监听 `FlxG.stage` 的，dispatch 到 stage 即可命中。
      for (event in queue)
      {
        FlxG.stage.dispatchEvent(event);
      }
    }
    else
    {
      pending = [];
    }

    sawRealMouse = false;
  }

  static function makeMouse(type:String, stageX:Float, stageY:Float, buttonDown:Bool):MouseEvent
  {
    final event:MouseEvent = new MouseEvent(type, true, true, stageX, stageY, null, false, false, false, buttonDown);
    // `MouseHelper` 只读 `stageX/stageY`，构造函数只写 localX/localY，这里一并写死，
    // 免得 `dispatchEvent` 之后又被 target 的变换重算一遍。
    event.stageX = stageX;
    event.stageY = stageY;
    return event;
  }
}
#end
