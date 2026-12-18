package funkin.ui.debug.charting.ui;

import flixel.FlxG;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.Paths;

/**
 * Codename 风格的文字节点（对应 `UIText`）。
 *
 * 直接用 `FlxText` 而不是 HaxeUI 的 Label：这一层是**画布内**的 UI（跟着 FlxSprite 一起
 * 绘制、一起做命中测试），和 HaxeUI 那套组件树是两回事。两套混用会让「谁在上层」
 * 变得不可预测。
 */
class ChartUiText extends ChartUiWidget
{
  public var text(get, set):String;
  /** 文字颜色。名字不能叫 `color` —— `FlxSprite` 已经有同名字段，子类重定义会被拒。 */
  public var textColor(get, set):FlxColor;
  public var textAlign(get, set):FlxTextAlign;

  var label:FlxText;

  public function new(x:Float = 0, y:Float = 0, ?content:String = '', ?size:Int = ChartUiTheme.FONT_SIZE, ?col:FlxColor = ChartUiTheme.TEXT)
  {
    super(x, y);

    label = new FlxText(0, 0, 0, content, size);
    // 用全 UI 统一的那支 TTF（MiSans，含 CJK）—— 面板上的文字是中文，
    // 换成像素字体（无 CJK 覆盖）会显示成一排方块。
    label.setFormat(Paths.UI_FONT_PATH, size, col, LEFT, FlxTextBorderStyle.NONE, FlxColor.TRANSPARENT);
    label.scrollFactor.set(0, 0);

    canBeHovered = false;

    // 同步本节点的尺寸，父面板布局要用。
    width = label.width;
    height = label.height;
  }

  public function setText(content:String):ChartUiText
  {
    if (label.text == content) return this;

    label.text = content;
    width = label.width;
    height = label.height;
    return this;
  }

  public function setColor(col:FlxColor):ChartUiText
  {
    label.color = col;
    return this;
  }

  public function setFontSize(newSize:Int):ChartUiText
  {
    label.size = newSize;
    label.setFormat(Paths.UI_FONT_PATH, newSize, label.color, label.alignment, FlxTextBorderStyle.NONE, FlxColor.TRANSPARENT);
    width = label.width;
    height = label.height;
    return this;
  }

  /** 固定宽度（右对齐的时间文本需要，否则数字跳变时整行会抖）。 */
  public function setFixedWidth(w:Float):ChartUiText
  {
    label.fieldWidth = w;
    label.autoSize = false;
    width = w;
    return this;
  }

  public function setTextAlign(a:FlxTextAlign):ChartUiText
  {
    label.alignment = a;
    return this;
  }

  // ---- 访问器 ----

  function get_text():String
    return label.text;

  function set_text(value:String):String
  {
    label.text = value;
    width = label.width;
    height = label.height;
    return value;
  }

  function get_textColor():FlxColor
    return label.color;

  function set_textColor(value:FlxColor):FlxColor
    return label.color = value;

  function get_textAlign():FlxTextAlign
    return label.alignment;

  function set_textAlign(value:FlxTextAlign):FlxTextAlign
    return label.alignment = value;

  override public function update(elapsed:Float):Void
  {
    super.update(elapsed);

    label.setPosition(x, y);
    label.cameras = cameras;
  }

  override public function draw():Void
  {
    label.draw();
    lastDrawCameras = getCameras().copy();
  }

  override public function destroy():Void
  {
    if (label != null)
    {
      label.destroy();
      label = null;
    }

    super.destroy();
  }
}
