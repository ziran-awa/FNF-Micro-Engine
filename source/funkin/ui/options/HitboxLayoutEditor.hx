package funkin.ui.options;

// 按键布局编辑器：移动端进歌后用，桌面端也能从设置里打开调试布局
// （`virtual_controls` 宏，见 project.hxp）。两端的依赖完全相同 ——
// `Preferences` 的 controlsScheme / hitbox* 字段和 `FunkinHitbox` 都按同一条件放开。
#if (mobile || virtual_controls)

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.Preferences;
import funkin.save.Save;
import funkin.mobile.ui.FunkinHitbox;
import funkin.mobile.ui.FunkinHitbox.FunkinHint;
import funkin.mobile.ui.FunkinHitbox.FunkinHitboxControlSchemes;

/**
 * 拖动摆放触屏按键的浮层。
 *
 * 打开后用当前方案重建一个 hitbox 并**全不透明**画出来（不看玩家的透明度设置，否则拖的时候看不见），
 * 按住某个键即可拖动它，松手写进存档。
 *
 * 拖的是「单键偏移」，整体位置仍由设置页的滑块负责，两者叠加生效；所以先用滑块把整排移好、
 * 再单独微调某个键，两种操作不会互相覆盖（两者的基准都是方案原始布局）。
 *
 * 为什么不复用 hitbox 自带的输入：`FunkinHitbox` 的输入是 `ControlsHandler.setupHitbox()` 绑的
 * 键盘/触屏动作，那是游玩用的；这个浮层只需要知道「哪个键被按住」，用 `overlapsPoint` 逐个判就够，
 * 也不会跟设置界面的输入抢事件。
 */
class HitboxLayoutEditor extends FlxSubState
{
  /**
   * The hitbox being edited.
   */
  var hitbox:FunkinHitbox;

  var title:FlxText;
  var help:FlxText;
  var doneButton:FlxText;

  /**
   * The hint currently being dragged, if any.
   */
  var dragging:Null<FunkinHint> = null;

  /**
   * Where the finger was when the drag started, in screen space.
   */
  var dragStartX:Float = 0;
  var dragStartY:Float = 0;

  /**
   * The dragged hint's offset at drag start, so the whole gesture is one delta from it instead of
   * feeding its own output back in.
   */
  var dragBaseOffsetX:Float = 0;
  var dragBaseOffsetY:Float = 0;

  /**
   * The dragged hint's slot (0 = left, 1 = down, 2 = up, 3 = right).
   */
  var dragSlot:Int = 0;

  /**
   * Called after the editor has been closed, so the settings page can restore its own UI and
   * rebuild the rows (the sliders then show the values the player just dragged to).
   */
  public var onClosed:Null<Void->Void> = null;

  /**
   * 打开后的输入闸门。
   *
   * 浮层是在玩家点着「拖动摆放…」的时候弹出来的，那一下的 `pressed` 会跨过浮层边界继续被
   * 这一帧读到，于是还没看清界面就已经抓起一个键开始拖了。等到一次真正的松手再开始。
   */
  var awaitingRelease:Bool = true;

  override function destroy():Void
  {
    final callback:Null<Void->Void> = onClosed;
    onClosed = null;

    super.destroy();

    if (callback != null) callback();
  }

  override function create():Void
  {
    super.create();

    var backdrop:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF101018);
    backdrop.scrollFactor.set();
    add(backdrop);

    // Faint rule-of-thirds guides, so the player can judge where a button sits on the screen
    // instead of eyeballing it against a flat colour.
    for (i in 1...4)
    {
      add(guideLine(FlxG.width / 4 * i, 0, 1, FlxG.height));
      add(guideLine(0, FlxG.height / 3 * i, FlxG.width, 1));
    }

    hitbox = new FunkinHitbox(Preferences.controlsScheme, true);
    add(hitbox);

    // Dragging is pointless if the buttons are invisible, so ignore the opacity preference here.
    for (hint in hitbox.members)
    {
      if (hint == null) continue;
      hint.applyAlphaMultiplier(1.0);
    }

    title = new FlxText(0, 24, FlxG.width, '拖动摆放按键', 34);
    title.setFormat(Paths.uiFont(), 34, FlxColor.WHITE, FlxTextAlign.CENTER);
    title.scrollFactor.set();
    add(title);

    help = new FlxText(0, FlxG.height - 100, FlxG.width, '按住一个按键拖到想要的位置，松手即保存。点「完成」返回。', 20);
    help.setFormat(Paths.uiFont(), 20, 0xFFB9B9C8, FlxTextAlign.CENTER);
    help.scrollFactor.set();
    add(help);

    doneButton = new FlxText(0, FlxG.height - 58, FlxG.width, '完成', 26);
    doneButton.setFormat(Paths.uiFont(), 26, FlxColor.WHITE, FlxTextAlign.CENTER);
    doneButton.scrollFactor.set();
    add(doneButton);

    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows)
    {
      // Those hints follow the strum line every frame, so any position set here is overwritten.
      help.text = '「箭头」方案的按键跟随判定线，不能拖动。请先在设置里换一个方案。';
    }
  }

  function guideLine(x:Float, y:Float, width:Float, height:Float):FlxSprite
  {
    var line:FlxSprite = new FlxSprite(x, y).makeGraphic(Std.int(width), Std.int(height), 0x18FFFFFF);
    line.scrollFactor.set();
    return line;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      close();
      return;
    }

    // 手机上 `FunkinButton` 走的是 `FlxG.touches`，`FlxG.mouse` 在部分平台拿不到触摸事件，
    // 所以优先读第一根手指，没有触摸时再退回鼠标。
    final pointer:FlxPoint = FlxPoint.get();
    var pressed:Bool = false;
    var justPressed:Bool = false;

    if (FlxG.touches.list.length > 0)
    {
      final touch:flixel.input.touch.FlxTouch = FlxG.touches.list[0];
      pointer.set(touch.viewX, touch.viewY);
      pressed = touch.pressed;
      justPressed = touch.justPressed;
    }
    else
    {
      pointer.set(FlxG.mouse.viewX, FlxG.mouse.viewY);
      pressed = FlxG.mouse.pressed;
      justPressed = FlxG.mouse.justPressed;
    }

    // 刚打开时那一按还没松，先等松手，否则会直接抓起手指底下的按键（见 `awaitingRelease`）。
    if (awaitingRelease)
    {
      if (!pressed)
      {
        awaitingRelease = false;
      }
      pointer.put();
      return;
    }

    if (dragging != null)
    {
      if (pressed)
      {
        var offsetX:Float = dragBaseOffsetX + (pointer.x - dragStartX);
        var offsetY:Float = dragBaseOffsetY + (pointer.y - dragStartY);
        // No flush per frame: that would rewrite the save file 60 times a second. The release
        // below writes it once.
        Preferences.setHitboxButtonOffset(dragSlot, Math.round(offsetX), Math.round(offsetY), false);
        hitbox.applyCustomisation();
      }
      else
      {
        dragging = null;
        Save.instance.flush();
      }
      pointer.put();
      return;
    }

    if (justPressed)
    {
      if (isOverDoneButton(pointer.x, pointer.y))
      {
        pointer.put();
        close();
        return;
      }

      var target:Null<FunkinHint> = hintAt(pointer.x, pointer.y);
      if (target != null) beginDrag(target, pointer.x, pointer.y);
    }

    pointer.put();
  }

  /**
   * Find the topmost hint under a screen point.
   */
  function hintAt(x:Float, y:Float):Null<FunkinHint>
  {
    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows) return null;

    var point:FlxPoint = FlxPoint.get(x, y);
    var result:Null<FunkinHint> = null;

    for (hint in hitbox.members)
    {
      if (hint == null || !hint.exists || !hint.visible) continue;
      if (hint.overlapsPoint(point, true, camera)) result = hint;
    }

    point.put();
    return result;
  }

  function beginDrag(hint:FunkinHint, pointerX:Float, pointerY:Float):Void
  {
    dragging = hint;
    dragStartX = pointerX;
    dragStartY = pointerY;

    // Slot order matches how `FunkinHitbox` creates its hints - left, down, up, right - and the
    // two-thumb schemes repeat that cycle, so both sides share one setting.
    var index:Int = 0;
    for (member in hitbox.members)
    {
      if (member == hint) break;
      index++;
    }
    dragSlot = index % 4;

    var offset:Array<Float> = Preferences.getHitboxButtonOffset(dragSlot);
    dragBaseOffsetX = offset[0];
    dragBaseOffsetY = offset[1];
  }

  function isOverDoneButton(x:Float, y:Float):Bool
  {
    if (doneButton == null) return false;

    return x >= doneButton.x && x <= doneButton.x + doneButton.width && y >= doneButton.y - 10 && y <= doneButton.y + doneButton.height + 10;
  }
}

#end
