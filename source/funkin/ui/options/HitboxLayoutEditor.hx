package funkin.ui.options;

// 按键布局编辑器：移动端进歌后用，桌面端也能从设置里打开调试布局
// （`virtual_controls` 宏，见 project.hxp）。两端的依赖完全相同 ——
// `Preferences` 的 controlsScheme / hitbox* 字段和 `FunkinHitbox` 都按同一条件放开。
#if (mobile || virtual_controls)

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.graphics.FlxGraphic;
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
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;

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
  static final SLOT_NAMES:Array<String> = ['左', '下', '上', '右'];
  static inline final ACCENT:Int = 0xFF4DA3FF;

  /**
   * The hitbox being edited.
   */
  var hitbox:FunkinHitbox;

  var title:FlxText;
  var help:FlxText;
  var doneButton:FlxText;
  var infoText:FlxText;
  var dragRing:FlxSprite;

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

    // 深色渐变背景，比纯色底更有层次感，也不抢按键的视觉焦点。
    add(makeGradientBackdrop(FlxG.width, FlxG.height, 0xFF1A1D2E, 0xFF0A0B12));

    // 安全区域外框：帮助玩家判断按键离屏幕边缘的距离。
    final safeFrame:FlxSprite = makeRoundedSprite(FlxG.width - 48, FlxG.height - 48, 26, 0x00000000, 0x33FFFFFF, 2);
    safeFrame.setPosition(24, 24);
    safeFrame.scrollFactor.set();
    add(safeFrame);

    // 淡淡的十字辅助线，比四等分线更干净。
    add(guideLine(0, FlxG.height * 0.5, FlxG.width, 1, 0x22FFFFFF));
    add(guideLine(FlxG.width * 0.5, 0, 1, FlxG.height, 0x22FFFFFF));
    add(guideLine(FlxG.width * 0.25, 0, 1, FlxG.height, 0x10FFFFFF));
    add(guideLine(FlxG.width * 0.75, 0, 1, FlxG.height, 0x10FFFFFF));
    add(guideLine(0, FlxG.height * 0.25, FlxG.width, 1, 0x10FFFFFF));
    add(guideLine(0, FlxG.height * 0.75, FlxG.width, 1, 0x10FFFFFF));

    hitbox = new FunkinHitbox(Preferences.controlsScheme, true);
    add(hitbox);

    // Dragging is pointless if the buttons are invisible, so ignore the opacity preference here.
    for (hint in hitbox.members)
    {
      if (hint == null) continue;
      hint.applyAlphaMultiplier(1.0);
    }

    // 拖动中的选中框（随手指移动到被拖的按键上）。
    dragRing = makeRoundedSprite(104, 104, 28, 0x00000000, ACCENT, 3);
    dragRing.setPosition(-999, -999);
    dragRing.visible = false;
    dragRing.scrollFactor.set();
    dragRing.zIndex = 250;
    add(dragRing);

    // 标题胶囊底。
    final titlePill:FlxSprite = makeRoundedSprite(360, 56, 28, 0xCC1E2438, 0x334DA3FF, 1);
    titlePill.setPosition((FlxG.width - titlePill.width) * 0.5, 28);
    titlePill.scrollFactor.set();
    add(titlePill);

    title = new FlxText(0, 36, FlxG.width, '拖动摆放按键', 30);
    title.setFormat(Paths.uiFont(), 30, FlxColor.WHITE, FlxTextAlign.CENTER);
    title.scrollFactor.set();
    title.zIndex = 10;
    add(title);

    // 底部提示条 + 当前按键数值。
    final bottomBar:FlxSprite = makeRoundedSprite(FlxG.width - 80, 116, 26, 0xD91A1E30, 0x223F4A6B, 1);
    bottomBar.setPosition(40, FlxG.height - 146);
    bottomBar.scrollFactor.set();
    add(bottomBar);

    help = new FlxText(60, FlxG.height - 136, FlxG.width - 120, '按住一个按键拖到想要的位置，松手即保存。', 20);
    help.setFormat(Paths.uiFont(), 20, 0xFFD8DCEB, FlxTextAlign.CENTER);
    help.scrollFactor.set();
    add(help);

    infoText = new FlxText(60, FlxG.height - 104, FlxG.width - 120, '', 17);
    infoText.setFormat(Paths.uiFont(), 17, ACCENT, FlxTextAlign.CENTER);
    infoText.scrollFactor.set();
    add(infoText);

    // 完成按钮：圆角胶囊 + 放大触摸区。
    final donePill:FlxSprite = makeRoundedSprite(168, 46, 23, ACCENT, 0xFF9AC8FF, 2);
    donePill.setPosition((FlxG.width - donePill.width) * 0.5, FlxG.height - 64);
    donePill.scrollFactor.set();
    add(donePill);

    doneButton = new FlxText(0, FlxG.height - 58, FlxG.width, '完成', 24);
    doneButton.setFormat(Paths.uiFont(), 24, FlxColor.WHITE, FlxTextAlign.CENTER);
    doneButton.scrollFactor.set();
    doneButton.zIndex = 10;
    add(doneButton);

    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows)
    {
      // Those hints follow the strum line every frame, so any position set here is overwritten.
      help.text = '「箭头」方案的按键跟随判定线，不能拖动。请先在设置里换一个方案。';
      infoText.text = '';
    }
    else
    {
      infoText.text = '拖动时这里会显示当前按键的 X / Y 偏移';
    }
  }

  /** 生成一张圆角矩形贴图（深色卡片 / 胶囊按钮 / 描边选中框共用）。 */
  function makeRoundedSprite(width:Int, height:Int, radius:Float, fillColor:Int, borderColor:Int, borderSize:Int):FlxSprite
  {
    final w:Int = width < 1 ? 1 : width;
    final h:Int = height < 1 ? 1 : height;
    final shape:Shape = new Shape();
    if ((fillColor >>> 24) > 0)
    {
      shape.graphics.beginFill(fillColor & 0xFFFFFF, ((fillColor >>> 24) & 0xFF) / 255);
    }
    if (borderSize > 0 && ((borderColor >>> 24) & 0xFF) > 0)
    {
      shape.graphics.lineStyle(borderSize, borderColor & 0xFFFFFF, ((borderColor >>> 24) & 0xFF) / 255);
    }
    final r:Float = Math.min(radius, Math.min(w, h) * 0.5);
    shape.graphics.drawRoundRect(borderSize * 0.5, borderSize * 0.5, w - borderSize, h - borderSize, r * 2, r * 2);
    if ((fillColor >>> 24) > 0) shape.graphics.endFill();

    final data:BitmapData = new BitmapData(w, h, true, 0);
    data.draw(shape);
    final graphic:FlxGraphic = FlxGraphic.fromBitmapData(data, false, null, false);
    final sprite:FlxSprite = new FlxSprite();
    sprite.loadGraphic(graphic);
    return sprite;
  }

  /** 垂直渐变背景。 */
  function makeGradientBackdrop(width:Int, height:Int, topColor:Int, bottomColor:Int):FlxSprite
  {
    final shape:Shape = new Shape();
    final matrix:Matrix = new Matrix();
    matrix.createGradientBox(width, height, Math.PI / 2, 0, 0);
    shape.graphics.beginGradientFill(GradientType.LINEAR, [topColor, bottomColor], [1, 1], [0, 255], matrix);
    shape.graphics.drawRect(0, 0, width, height);
    shape.graphics.endFill();

    final data:BitmapData = new BitmapData(width, height, true, 0);
    data.draw(shape);
    final sprite:FlxSprite = new FlxSprite();
    sprite.loadGraphic(FlxGraphic.fromBitmapData(data, false, null, false));
    sprite.scrollFactor.set();
    return sprite;
  }

  function guideLine(x:Float, y:Float, width:Float, height:Float, color:Int = 0x18FFFFFF):FlxSprite
  {
    var line:FlxSprite = new FlxSprite(x, y).makeGraphic(Std.int(width), Std.int(height), color);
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
        updateDragVisuals(Math.round(offsetX), Math.round(offsetY));
      }
      else
      {
        dragging = null;
        dragRing.visible = false;
        Save.instance.flush();
        infoText.text = '已保存，可继续拖动其它按键或点「完成」返回。';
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

  /** 选中框跟随被拖的按键，并刷新底部的 X / Y 偏移读数。 */
  function updateDragVisuals(offsetX:Int, offsetY:Int):Void
  {
    if (dragging != null && dragRing != null)
    {
      dragRing.visible = true;
      final size:Float = Math.max(dragging.width, dragging.height) + 26;
      dragRing.setGraphicSize(Std.int(size), Std.int(size));
      dragRing.updateHitbox();
      dragRing.setPosition(dragging.x + dragging.width * 0.5 - dragRing.width * 0.5, dragging.y + dragging.height * 0.5 - dragRing.height * 0.5);
    }
    final signX:String = offsetX >= 0 ? '+' : '';
    final signY:String = offsetY >= 0 ? '+' : '';
    infoText.text = '${SLOT_NAMES[dragSlot % SLOT_NAMES.length]}键   X: $signX$offsetX   Y: $signY$offsetY';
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
    updateDragVisuals(Math.round(dragBaseOffsetX), Math.round(dragBaseOffsetY));
  }

  function isOverDoneButton(x:Float, y:Float):Bool
  {
    if (doneButton == null) return false;

    return x >= doneButton.x && x <= doneButton.x + doneButton.width && y >= doneButton.y - 12 && y <= doneButton.y + doneButton.height + 16;
  }
}

#end
