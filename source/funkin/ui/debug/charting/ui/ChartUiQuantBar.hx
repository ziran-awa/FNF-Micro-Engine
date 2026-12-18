package funkin.ui.debug.charting.ui;

/**
 * Codename 风格的吸附精度按钮条。
 *
 * Codename 把吸附精度做成**一排按钮**（4 / 8 / 12 / 16 …），当前那个高亮。
 * 这比我们原来靠「左/右方向键循环 + 播放条上一个只读标签」好用得多：
 * 想跳到 192 不用连按十次，也一眼能看出当前是哪一档。
 *
 * 每档的宽度按数字位数算（`1/4` 比 `1/192` 窄），总宽在构造时定下来。
 */
class ChartUiQuantBar extends ChartUiWidget
{
  public static inline final BUTTON_MIN_W:Int = 34;

  /** 当前选中的档位索引（对应 `ChartEditorState.SNAP_QUANTS`）。 */
  public var selectedIndex(default, set):Int = 0;

  /** 点了某一档。参数是索引。 */
  public var onSelect:Null<Int->Void> = null;

  var buttons:Array<ChartUiButton> = [];

  public function new(x:Float, y:Float, quants:Array<Int>)
  {
    super(x, y);

    canBeHovered = false;

    var cursorX:Float = x;

    for (i in 0...quants.length)
    {
      final label:String = '1/${quants[i]}';
      // 位数越多按钮越宽，避免 "1/192" 被压成 "1/19"。
      final w:Int = Std.int(Math.max(BUTTON_MIN_W, 12 + label.length * 7));

      final button = new ChartUiButton(cursorX, y, w, ChartUiTheme.BUTTON_H, label, () -> _select(i));
      addChild(button);

      buttons.push(button);
      cursorX += w + ChartUiTheme.GAP;
    }

    width = cursorX - x - ChartUiTheme.GAP;
    height = ChartUiTheme.BUTTON_H;

    selectedIndex = 0;
    _updateActive();
  }

  function _select(index:Int):Void
  {
    if (index == selectedIndex) return;

    selectedIndex = index;

    if (onSelect != null) onSelect(index);
  }

  function set_selectedIndex(value:Int):Int
  {
    selectedIndex = value;
    _updateActive();
    return value;
  }

  function _updateActive():Void
  {
    for (i in 0...buttons.length)
    {
      buttons[i].isActive = (i == selectedIndex);
    }
  }
}
