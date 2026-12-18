package funkin.ui.debug.charting.ui;

import flixel.FlxG;
import flixel.util.FlxColor;

/**
 * Codename 风格的按钮（对应 `UIButton`）。
 *
 * 三态：常态 / 悬浮 / 按下（按下比常态**更暗**，是「凹进去」的观感，不是高亮）。
 *
 * 点击逻辑照抄 Codename：按下时先记一个 `hasBeenPressed` 锁存，**在同一个按钮上松开**
 * 才触发回调。这一步不是多余的 —— 没有锁存的话「在 A 上按下、拖到 B 上松开」会触发 B，
 * 而且弹窗刚关掉那一帧的残留按下会被当成新点击。
 */
class ChartUiButton extends ChartUiWidget
{
  public var label(default, set):String = '';

  public var onClick:Null<Void->Void> = null;

  /**
   * 选中态（例如当前吸附精度）。选中时用强调色，一眼能看出「现在是哪个」。
   *
   * 名字不能叫 `active` —— `FlxBasic` 已经有同名字段（控制是否参与 update），
   * 子类重定义会被编译器拒掉，而且语义完全无关，混用会误关按钮的 update。
   */
  public var isActive(default, set):Bool = false;

  var textNode:Null<ChartUiText> = null;

  var hasBeenPressed:Bool = false;

  public function new(x:Float, y:Float, w:Int, h:Int, text:String, ?callback:Void->Void)
  {
    super(x, y);

    width = w;
    height = h;

    cursor = ChartUiCursor.CLICK;
    onClick = callback;

    makeGraphic(w, h, ChartUiTheme.BUTTON);

    label = text;
  }

  function set_label(value:String):String
  {
    label = value;

    if (textNode == null)
    {
      textNode = new ChartUiText(0, 0, value, ChartUiTheme.FONT_SIZE, ChartUiTheme.TEXT);
      textNode.setTextAlign(CENTER);
      addChild(textNode);
    }
    else
    {
      textNode.setText(value);
    }

    centreText();
    return value;
  }

  function set_isActive(value:Bool):Bool
  {
    isActive = value;
    return value;
  }

  function centreText():Void
  {
    if (textNode == null) return;

    textNode.setFixedWidth(width);
    // 垂直居中：按实际文字高度算，不同字号都不会压到边框上。
    textNode.setPosition(x, y + Std.int((height - ChartUiTheme.FONT_SIZE) / 2) - 2);
  }

  override public function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (textNode != null) textNode.setColor(ChartUiTheme.TEXT);
  }

  override public function onHovered():Void
  {
    super.onHovered();

    // 按下 → 锁存（并补一声点击音，和编辑器其它按钮一致）。
    if (FlxG.mouse.justPressed)
    {
      hasBeenPressed = true;
    }

    // 在同一个按钮上松开 → 触发。
    if (FlxG.mouse.justReleased && hasBeenPressed)
    {
      hasBeenPressed = false;
      if (onClick != null) onClick();
    }
  }

  override public function updateButton():Void
  {
    // 松开时如果鼠标已经不在按钮上（拖走了），锁存要作废，否则下次点会被吞掉。
    if (hasBeenPressed && FlxG.mouse.released && !FlxG.mouse.justReleased) hasBeenPressed = false;

    super.updateButton();
  }

  override public function draw():Void
  {
    color = isActive ? ChartUiTheme.BUTTON_ACTIVE : (hovered ? (pressed ? ChartUiTheme.BUTTON_PRESSED : ChartUiTheme.BUTTON_HOVER) : ChartUiTheme.BUTTON);

    super.draw();

    if (textNode != null) textNode.draw();

    lastDrawCameras = getCameras().copy();
  }

  override public function destroy():Void
  {
    onClick = null;
    super.destroy();
  }
}
