package funkin.ui;

import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.text.FlxText;
import funkin.modding.ContentSource;
import funkin.modding.ContentSourceUtil;
import funkin.ui.freeplay.RoundRectArt;
import funkin.util.TouchUtil;
import funkin.Paths;

/**
 * 「内容来源」分页条：全部 / 原版 / Psych / V-Slice。
 *
 * Freeplay（曲目列表）与故事模式（周列表）共用同一个组件，所以判定与文案集中在
 * {@link ContentSourceUtil}，这里只管画和点。
 *
 * 用纯 flixel 精灵画的（`RoundRectArt` 圆角底 + `FlxText`），因为这两个界面都不是 HaxeUI 页面；
 * 配色沿用 Freeplay 那套深底浅字。
 *
 * ⚠ 子对象的坐标是世界坐标（`FlxSpriteGroup.preAdd()` 会把组偏移加到子对象上），
 * 所以这里**只在构造时**写一次子对象坐标；之后再改会漏掉组偏移。
 */
class ContentSourceTabs extends FlxTypedSpriteGroup<FlxSprite>
{
  static inline final CELL_HEIGHT:Int = 30;
  static inline final CELL_GAP:Int = 8;
  static inline final CELL_PAD_X:Int = 14;
  static inline final CELL_RADIUS:Int = 8;

  static inline final BG_IDLE:Int = 0x66101628;
  static inline final BG_ACTIVE:Int = 0xFF4A8CFF;
  static inline final OUTLINE:Int = 0x33FFFFFF;
  static inline final TEXT_IDLE:Int = 0xFF9FB3D4;
  static inline final TEXT_ACTIVE:Int = 0xFFFFFFFF;

  /** 点中某个分页时回调。 */
  public var onSelect:Null<ContentSource->Void> = null;

  /** 触摸 / 鼠标命中要以真正画它的那台相机为准（Freeplay 的列表画在 `funnyCam` 上）。 */
  public var assignedCamera:Null<FlxCamera> = null;

  /** 子界面打开 / 正在做入场动画时置 false，免得点击穿透。 */
  public var inputEnabled:Bool = true;

  public var current(get, never):ContentSource;

  var _current:ContentSource = ContentSource.ALL;

  var cells:Array<TabCell> = [];

  public var totalWidth(default, null):Float = 0;

  public function new(x:Float = 0, y:Float = 0, initial:ContentSource = ContentSource.ALL)
  {
    super(x, y);
    _current = initial;
    rebuild();
  }

  function get_current():ContentSource
  {
    return _current;
  }

  /**
   * 切换当前分页（不触发 {@link onSelect}，用于程序化同步）。
   */
  public function setCurrent(source:ContentSource):Void
  {
    if (source == _current) return;
    _current = source;
    applyStates();
  }

  /** 按顺序切到下一个分页，返回新的分页。 */
  public function cycle(step:Int = 1):ContentSource
  {
    final list:Array<ContentSource> = ContentSourceUtil.tabs();
    var index:Int = list.indexOf(_current);
    if (index < 0) index = 0;
    index = (index + step + list.length) % list.length;
    setCurrent(list[index]);
    return _current;
  }

  function rebuild():Void
  {
    // 清掉旧的（`clear()` 只摘成员不销毁，位图都是 `RoundRectArt` 的缓存，不用 destroy）。
    for (cell in cells)
    {
      remove(cell.bg, true);
      remove(cell.outline, true);
      remove(cell.activeBg, true);
      remove(cell.label, true);
    }
    cells = [];

    var cursor:Float = 0;

    for (source in ContentSourceUtil.tabs())
    {
      final text:String = ContentSourceUtil.label(source);

      final label:FlxText = new FlxText(0, 0, 0, text, 15);
      label.font = Paths.uiFont();
      label.color = TEXT_IDLE;
      // `FlxText.width` 要等下一次重生成贴图才更新，这里用 textField 的实测宽度排版。
      final textWidth:Float = Math.max(1, label.textField.textWidth);

      final cellWidth:Int = Std.int(textWidth + CELL_PAD_X * 2);

      final bg:FlxSprite = new FlxSprite(cursor, 0, RoundRectArt.getFill(cellWidth, CELL_HEIGHT, CELL_RADIUS, BG_IDLE));
      final activeBg:FlxSprite = new FlxSprite(cursor, 0, RoundRectArt.getFill(cellWidth, CELL_HEIGHT, CELL_RADIUS, BG_ACTIVE));
      final outline:FlxSprite = new FlxSprite(cursor, 0, RoundRectArt.getOutline(cellWidth, CELL_HEIGHT, CELL_RADIUS, 1, OUTLINE));

      label.x = cursor + (cellWidth - textWidth) * 0.5;
      label.y = (CELL_HEIGHT - 18) * 0.5;

      add(bg);
      add(outline);
      add(activeBg);
      add(label);

      cells.push({
        source: source,
        bg: bg,
        outline: outline,
        activeBg: activeBg,
        label: label,
        width: cellWidth
      });

      cursor += cellWidth + CELL_GAP;
    }

    totalWidth = Math.max(0, cursor - CELL_GAP);
    applyStates();
  }

  function applyStates():Void
  {
    for (cell in cells)
    {
      final active:Bool = cell.source == _current;
      cell.activeBg.visible = active;
      cell.label.color = active ? TEXT_ACTIVE : TEXT_IDLE;
    }
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (!inputEnabled || onSelect == null) return;

    for (cell in cells)
    {
      if (cell.source == _current) continue;

      if (TouchUtil.pressAction(cell.bg, assignedCamera))
      {
        setCurrent(cell.source);
        onSelect(cell.source);
        break;
      }
    }
  }

  override function destroy():Void
  {
    onSelect = null;
    cells = [];
    super.destroy();
  }
}

/**
 * 一页的绘制对象。`bg` 始终可见（负责命中判定），`activeBg` 只在选中时显示。
 */
private typedef TabCell =
{
  var source:ContentSource;
  var bg:FlxSprite;
  var outline:FlxSprite;
  var activeBg:FlxSprite;
  var label:FlxText;
  var width:Int;
}
