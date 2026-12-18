package funkin.ui.options;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.Preferences;
import funkin.input.Cursor;
import funkin.mobile.ui.VirtualNavBar;
import funkin.mobile.ui.VirtualNavBar.NavButton;
import funkin.save.Save;
import funkin.util.TouchUtil;

/**
 * 「确认 / 返回」虚拟按键的拖动摆放界面。
 *
 * 打开期间把 HaxeUI 根组件藏起来（见 `OptionsState.openVirtualNavEditor`）：haxeui-flixel 的
 * `root` 就是 State 里的一个 sprite，留着它会盖在浮层上面抢触摸。
 *
 * 拖动中的位置**不写盘**（每帧 flush 会把整份存档重写一遍），松手才 `flush()`。
 * 坐标存的是归一化值（0..1，按键中心），所以换设备、转屏都不会把键挤出屏幕。
 */
class VirtualNavLayoutSubState extends FlxSubState
{
  public var onClosed:Void->Void = null;

  static inline final BACKDROP_ALPHA:Float = 0.82;
  static inline final TEXT_COLOR:Int = 0xFFFFFF;

  var bar:VirtualNavBar;
  var backdrop:FlxSprite;
  var titleText:FlxText;
  var hintText:FlxText;
  var doneText:FlxText;
  var doneButton:FlxSprite;

  /// 正在拖的键（null = 没在拖）与按下时的手指偏移。
  var dragging:Null<NavButton> = null;
  var dragOffsetX:Float = 0;
  var dragOffsetY:Float = 0;
  var dragWhich:String = '';

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    // 整屏遮罩：浮层用自己的相机画在最上面，但底下的设置页还是看得见，压暗一点更容易对齐按键。
    backdrop = new FlxSprite();
    backdrop.makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
    backdrop.alpha = BACKDROP_ALPHA;
    backdrop.scrollFactor.set(0, 0);
    add(backdrop);

    // 拖动用的按键：**关掉按键合成**，否则拖的时候会一路按着 ESC / 回车。
    bar = new VirtualNavBar();
    bar.inputEnabled = false;
    add(bar);

    titleText = new FlxText(0, 24, FlxG.width, '拖动摆放「确认 / 返回」按键', 26);
    titleText.setFormat(Paths.uiFont(), 26, TEXT_COLOR, CENTER);
    titleText.scrollFactor.set(0, 0);
    add(titleText);

    hintText = new FlxText(40, 0, FlxG.width - 80, '', 17);
    hintText.setFormat(Paths.uiFont(), 17, 0xBFBFCC, CENTER);
    hintText.scrollFactor.set(0, 0);
    hintText.text = '直接把两个圆键拖到想要的位置。松手即保存；按 ESC 也可以直接退出。';
    hintText.y = titleText.y + titleText.height + 6;
    add(hintText);

    // 「完成」按钮：右下角一块圆角底板。
    doneButton = new FlxSprite();
    doneButton.makeGraphic(200, 64, FlxColor.TRANSPARENT);
    flixel.util.FlxSpriteUtil.drawRoundRect(doneButton, 1, 1, 198, 62, 14, 14, 0xFF3B9EFF);
    doneButton.setPosition((FlxG.width - 200) * 0.5, FlxG.height - 92);
    doneButton.scrollFactor.set(0, 0);
    add(doneButton);

    doneText = new FlxText(doneButton.x, doneButton.y + 18, doneButton.width, '完成', 22);
    doneText.setFormat(Paths.uiFont(), 22, TEXT_COLOR, CENTER);
    doneText.scrollFactor.set(0, 0);
    add(doneText);

    Cursor.show();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    var touch = TouchUtil.touch;
    if (touch != null)
    {
      var px:Float = touch.viewX;
      var py:Float = touch.viewY;

      if (touch.justPressed)
      {
        if (hitsDoneButton(px, py))
        {
          close();
          return;
        }

        beginDrag(bar.backButton, 'back', px, py);
        if (dragging == null) beginDrag(bar.enterButton, 'enter', px, py);
      }
      else if (dragging != null && touch.pressed)
      {
        moveDrag(px, py);
      }
      else if (dragging != null && !touch.pressed)
      {
        endDrag();
      }
    }

    if (FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.ENTER)
    {
      close();
    }
  }

  /// 「完成」按钮命中（屏幕坐标）。
  function hitsDoneButton(px:Float, py:Float):Bool
  {
    return px >= doneButton.x && px <= doneButton.x + doneButton.width && py >= doneButton.y && py <= doneButton.y + doneButton.height;
  }

  function beginDrag(button:Null<NavButton>, which:String, px:Float, py:Float):Void
  {
    if (button == null) return;
    if (!button.hitTest(px, py)) return;

    dragging = button;
    dragWhich = which;
    // 记下"手指相对按键左上角"的偏移，拖动时按键不会突然跳到手指下面。
    dragOffsetX = px - button.x;
    dragOffsetY = py - button.y;
  }

  function moveDrag(px:Float, py:Float):Void
  {
    var button:Null<NavButton> = dragging;
    if (button == null) return;

    var half:Float = button.width * 0.5;
    var cx:Float = Math.max(half, Math.min(FlxG.width - half, px - dragOffsetX + half));
    var cy:Float = Math.max(half, Math.min(FlxG.height - half, py - dragOffsetY + half));

    button.setCenter(cx, cy);

    // 拖动中不写盘。
    Preferences.setVirtualNavPosition(dragWhich, cx / Math.max(1, FlxG.width), cy / Math.max(1, FlxG.height), false);
  }

  function endDrag():Void
  {
    if (dragging == null) return;

    dragging = null;
    // 松手才刷一次盘（整份存档重写，不能每帧做）。
    Save.instance.flush();
  }

  override function close():Void
  {
    if (dragging != null) endDrag();

    // 让全局虚拟按键按新位置重新摆一次。
    VirtualNavBar.refresh();

    if (onClosed != null) onClosed();
    super.close();
  }
}
