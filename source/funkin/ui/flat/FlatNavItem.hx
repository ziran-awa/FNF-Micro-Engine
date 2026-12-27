package funkin.ui.flat;

import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.events.MouseEvent;

/**
 * 侧栏成员项（仿 source-nf `NaviMember`）：
 * - 透明底、纯文字；悬停/选中背景改用 PNG 贴图（`nav_hover.png` / `nav_selected.png`）；
 * - 选中时左侧出现一条主题色竖条贴图（`accent_bar.png`）；
 * - 位于深色侧栏底板上，文字固定用浅色以保证亮/暗主题都可读。
 */
class FlatNavItem extends HBox
{
  static inline final TEXT_SIZE:Int = 16;
  static inline final TEXT_NORMAL:Int = 0xD6DCE8;
  static inline final TEXT_SELECTED:Int = 0xFFFFFF;

  var caption:Label;
  var marker:Box;
  var hovered:Bool = false;
  var _selected:Bool = false;

  /**
   * 由外部统一绘制「选中框」（设置页的滑动高亮）时设成 true：
   * 选中项自己不再贴 nav_selected 皮肤，避免和新加的滑动选中框叠两层。
   */
  public var externalSelection(default, set):Bool = false;

  function set_externalSelection(value:Bool):Bool
  {
    if (externalSelection == value) return value;
    externalSelection = value;
    refresh();
    return value;
  }

  public var selected(get, set):Bool;

  public function new(label:String, itemHeight:Float = 44)
  {
    super();

    percentWidth = 100;
    height = itemHeight;
    paddingLeft = 16;
    paddingRight = 10;
    paddingTop = 0;
    paddingBottom = 0;
    horizontalSpacing = 10;

    marker = new Box();
    marker.width = 4;
    marker.height = Math.round(itemHeight * 0.55);
    marker.verticalAlign = 'center';
    FlatUI.applySkin(marker, 'accent_bar');
    marker.hidden = true;
    marker.visible = false;
    addComponent(marker);

    caption = FlatUI.caption(label, TEXT_SIZE, TEXT_NORMAL);
    caption.customStyle.fontName = FlatUI.FONT;
    caption.verticalAlign = 'center';
    addComponent(caption);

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
    if (_selected)
    {
      if (externalSelection) FlatUI.clearSkin(this);
      else FlatUI.applySkin(this, 'nav_selected', 8, 8, 24, 24);
    }
    else if (hovered)
    {
      FlatUI.applySkin(this, 'nav_hover', 8, 8, 24, 24);
    }
    else
    {
      FlatUI.clearSkin(this);
    }
    FlatUI.repaint(this);

    // `externalSelection` 时蓝色竖条由设置页的滑动高亮层统一绘制（和选中底一起缓动过去）；
    // 其它使用 FlatNavItem 的页面仍在每一项内部直接显示。
    //
    // 必须用 HaxeUI 的 `hidden`，不能只写 `visible`：haxeui-flixel 的 ComponentImpl 在
    // 组件就绪后的第二次 update 会按 `hidden == false` 调 `applyVisibility(true)` 把
    // `visible` 强制改回 true —— 初始化时就会把每一项的蓝色竖条全画出来。
    final showMarker:Bool = _selected && !externalSelection;
    marker.hidden = !showMarker;
    marker.visible = showMarker;
    caption.color = _selected ? TEXT_SELECTED : TEXT_NORMAL;
    FlatUI.repaint(caption);
  }
}
