package funkin.ui.debug.charting.ui;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.util.FlxColor;

/**
 * 扁平面板：一块底色 + 可选的一条标题栏（Codename 的窗口外观）。
 *
 * ## 为什么不用九宫格
 *
 * Codename 的 `UISliceSprite` 靠一张 3 态（常态 / 悬浮 / 按下）皮肤图切九宫格。
 * 我们这边没有那套美术，硬塞一张图既不对味又要额外资源。Codename 的面板本身
 * **几乎是纯色**，所以这里直接 `makeGraphic` 一块纯色即可 —— 观感更接近，代码也短。
 *
 * ## 为什么不用 scale 拉伸 1×1
 *
 * 试过：`scale + updateHitbox` 会让 `width` / `height` 每帧被重算，取整误差累积之后
 * 命中矩形会和看得见的边差一两个像素。面板数量很少（个位数），一个面板一张位图
 * 的开销完全可以接受，换来的是「尺寸 = 字段，所见即所得」。
 */
class ChartUiPanel extends ChartUiWidget
{
  /** 标题栏高度。 */
  public static inline final HEADER_H:Int = 22;

  /** 标题文字（空 = 不画标题栏）。 */
  public var title(default, set):String = '';

  var header:Null<FlxSprite> = null;
  var titleLabel:Null<ChartUiText> = null;

  public function new(x:Float, y:Float, w:Int, h:Int, ?titleText:String = '')
  {
    super(x, y);

    width = w;
    height = h;

    canBeHovered = false;

    makeGraphic(w, h, ChartUiTheme.PANEL);

    title = titleText;
  }

  /** 改尺寸：重画底板并把标题栏宽度跟上。 */
  public function resizeTo(w:Int, h:Int):Void
  {
    if (w == Std.int(width) && h == Std.int(height)) return;

    width = w;
    height = h;

    makeGraphic(w, h, ChartUiTheme.PANEL);

    if (header != null)
    {
      header.makeGraphic(w, HEADER_H, ChartUiTheme.PANEL_HEADER);
    }
  }

  function set_title(value:String):String
  {
    title = value;

    final hasTitle:Bool = value != null && value.length > 0;

    if (!hasTitle)
    {
      if (header != null)
      {
        removeChild(header);
        header = null;
      }

      if (titleLabel != null)
      {
        removeChild(titleLabel);
        titleLabel = null;
      }

      return value;
    }

    if (header == null)
    {
      header = new FlxSprite(x, y);
      header.makeGraphic(Std.int(width), HEADER_H, ChartUiTheme.PANEL_HEADER);
      header.scrollFactor.set(0, 0);
    }

    if (titleLabel == null)
    {
      titleLabel = new ChartUiText(x + ChartUiTheme.PAD, y + 5, value, ChartUiTheme.TITLE_SIZE, ChartUiTheme.TEXT_DIM);
      addChild(titleLabel);
    }
    else
    {
      titleLabel.setText(value);
    }

    return value;
  }

  /** 内容区的左上角（跳过标题栏）。 */
  public function contentX():Float
    return x + ChartUiTheme.PAD;

  public function contentY():Float
    return y + (header != null ? HEADER_H : 0) + ChartUiTheme.PAD;

  override public function update(elapsed:Float):Void
  {
    // 面板跟着走的时候，标题栏和文字要一起跟。
    if (header != null)
    {
      header.setPosition(x, y);
      header.cameras = cameras;
    }

    super.update(elapsed);
  }

  override public function draw():Void
  {
    super.draw();

    if (header != null) header.draw();

    lastDrawCameras = getCameras().copy();
    drawMembers();
  }

  override public function destroy():Void
  {
    if (header != null)
    {
      header.destroy();
      header = null;
    }

    super.destroy();
  }
}
