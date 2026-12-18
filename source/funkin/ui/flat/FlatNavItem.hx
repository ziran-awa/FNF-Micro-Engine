package funkin.ui.flat;

import haxe.ui.components.Label;
import haxe.ui.containers.HBox;
import haxe.ui.events.MouseEvent;

/**
 * 侧栏导航项：`[名称] …… [›]`。
 *
 * 只有一块带圆角的**半透明**底色 + 一行文字，没有图标块：
 * 图标要占掉近 40px 横向空间，而分类名本身已经是中文短词，去掉图标后文字能大一号、
 * 行也能高一点，可读性反而更好（参考图里的分组列表也是纯文字为主）。
 *
 * 底色走 `backgroundOpacity` 而不是把颜色调暗：半透明会让底下的背景图透出来一点，
 * 列表因此不像一块贴死的色板；选中项用同色系的半透明蓝，层级仍然清楚。
 */
class FlatNavItem extends HBox
{
  /// 默认行高（与设置页 `SIDEBAR_SLOT - 行间缝` 对齐）。
  public static inline final DEFAULT_HEIGHT:Float = 58;

  static inline final RADIUS:Float = 14;
  static inline final TEXT_SIZE:Int = 20;

  // ---- 状态配色：底色半透明，让背景图透出一点，列表才不像一整块贴死的色板 ----
  static inline final FILL_NORMAL:Int = 0x2E2E3A;
  static inline final OPACITY_NORMAL:Float = 0.55;
  static inline final FILL_HOVER:Int = 0x3A3A48;
  static inline final OPACITY_HOVER:Float = 0.68;
  /// 选中态：强调蓝 + 半透明，像一层薄薄的高亮。
  static inline final OPACITY_SELECTED:Float = 0.55;

  var caption:Label;
  var arrow:Label;

  var hovered:Bool = false;

  var _selected:Bool = false;

  public var selected(get, set):Bool;

  public function new(label:String, itemHeight:Float = DEFAULT_HEIGHT)
  {
    super();

    percentWidth = 100;
    height = itemHeight;
    paddingLeft = 24;
    paddingRight = 18;
    paddingTop = 0;
    paddingBottom = 0;
    customStyle.borderRadius = RADIUS;

    caption = FlatUI.caption(label, TEXT_SIZE, FlatUI.TEXT_BODY);
    caption.customStyle.fontName = FlatUI.FONT;
    addComponent(caption);

    // 占满剩余宽度，把箭头推到最右侧。
    addComponent(FlatUI.stretch());

    arrow = FlatUI.caption('›', 22, FlatUI.TEXT_DIM);
    arrow.customStyle.fontName = FlatUI.FONT;
    arrow.verticalAlign = 'center';
    addComponent(arrow);

    onMouseOver = function(_:MouseEvent)
    {
      hovered = true;
      refresh();
    };
    onMouseOut = function(_:MouseEvent)
    {
      hovered = false;
      refresh();
    };

    refresh();
  }

  function get_selected():Bool
  {
    return _selected;
  }

  function set_selected(value:Bool):Bool
  {
    if (_selected == value) return value;

    _selected = value;
    refresh();
    return value;
  }

  function refresh():Void
  {
    var fill:Int = _selected ? FlatUI.ACCENT : (hovered ? FILL_HOVER : FILL_NORMAL);
    var opacity:Float = _selected ? OPACITY_SELECTED : (hovered ? OPACITY_HOVER : OPACITY_NORMAL);

    customStyle.backgroundColor = fill;
    customStyle.backgroundOpacity = opacity;
    // 圆角 + 半透明：后端改走 OpenFL 的圆角绘制，必须重建样式位图。
    // 用 `FlatUI.repaint`（非 force）—— force 会把 `_style` 置空一帧，撞上后端延迟执行的
    // `applyFilters(style)` 就会空指针，见 `FlatUI.repaint` 的注释。
    FlatUI.repaint(this);

    caption.color = _selected ? FlatUI.TEXT : FlatUI.TEXT_BODY;
    FlatUI.repaint(caption);

    arrow.color = _selected ? FlatUI.TEXT : FlatUI.TEXT_DIM;
    FlatUI.repaint(arrow);
  }
}
