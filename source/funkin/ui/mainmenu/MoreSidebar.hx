package funkin.ui.mainmenu;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.input.Cursor;
import funkin.ui.freeplay.RoundRectArt;
import funkin.ui.mainmenu.SidebarEntry;
import funkin.ui.publicui.PublicUiIcons;

/**
 * 主菜单「更多」按钮弹出的侧边栏。
 *
 * 主菜单原本把汉化名单 / 模组 / 个性化 / 虚拟按键 / 模组下载都摊在列表里，列表越拉越长，
 * 而这几项都是低频入口。这里把它们收进一个从右侧滑出的面板，主菜单只留高频项。
 *
 * 交互：
 * - 键盘 ↑↓ 选择、Enter 确认、Esc 关闭；
 * - 鼠标悬停选中、点击执行、点遮罩关闭；
 * - 触屏直接点行（用 `FlxG.touches`，部分安卓机型 `FlxG.mouse` 收不到触摸）。
 *
 * 纯 flixel 手绘，没走 HaxeUI：它只是个子状态浮层，用 HaxeUI 反而要处理 root 相机和伪鼠标事件。
 */
class MoreSidebar extends FlxSubState
{
  // ---- 尺寸 ----
  static inline final PANEL_WIDTH:Float = 380;
  static inline final ROW_HEIGHT:Float = 62;
  static inline final ROW_GAP:Float = 6;
  static inline final ROW_PAD:Float = 18;
  static inline final HEADER_HEIGHT:Float = 96;
  static inline final ICON_SIZE:Float = 26;
  static inline final ICON_BOX:Float = 40;
  static inline final SLIDE_DURATION:Float = 0.24;
  static inline final SLIDE_OFFSET:Float = 48;

  // ---- 配色（与公告弹窗 / 设置界面同一套扁平深色）----
  static inline final UI_PANEL:Int = 0xFF15151C;
  static inline final UI_ROW:Int = 0xFF1C1C24;
  static inline final UI_ROW_HOT:Int = 0xFF2C2C38;
  static inline final UI_ACCENT:Int = 0xFF3B9EFF;
  static inline final UI_DIVIDER:Int = 0xFF2A2A33;
  static inline final UI_TEXT:Int = 0xFFD6D6E0;
  static inline final UI_TEXT_HOT:Int = 0xFFFFFFFF;
  static inline final UI_TEXT_DIM:Int = 0xFF8A8A98;
  static inline final OVERLAY:Int = 0x8C000000;

  /** 打开后的输入闸门：按下「更多」的那一次点击不要立刻又命中侧边栏第一行。 */
  static inline final INPUT_LOCK:Float = 0.22;

  var entries:Array<SidebarEntry>;
  var title:String;

  var overlay:FlxSprite;
  var panel:FlxSprite;
  var accentBar:FlxSprite;
  var divider:FlxSprite;
  var headerIcon:Null<FlxSprite>;
  var headerText:FlxText;
  var hintText:FlxText;

  var rowPlates:Array<FlxSprite> = [];
  var rowHots:Array<FlxSprite> = [];
  var rowMarkers:Array<FlxSprite> = [];
  var rowTexts:Array<FlxText> = [];
  var rowIcons:Array<Null<FlxSprite>> = [];

  /** 参与滑动动画的元素（面板上的所有东西，遮罩单独淡出）。 */
  var movers:Array<FlxSprite> = [];

  var selected:Int = 0;
  var closing:Bool = false;
  var lock:Float = INPUT_LOCK;

  public function new(entries:Array<SidebarEntry>, ?title:String = '更多')
  {
    super();
    this.entries = entries == null ? [] : entries;
    this.title = title == null ? '更多' : title;
  }

  override function create():Void
  {
    super.create();

    // 主菜单在 `subStateOpened` 里会藏光标，侧边栏要靠鼠标点，这里开回来。
    Cursor.show();

    final panelX:Float = FlxG.width - PANEL_WIDTH;
    final panelY:Float = 0;

    overlay = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), OVERLAY);
    add(overlay);

    panel = new FlxSprite(panelX, panelY, RoundRectArt.getFill(Std.int(PANEL_WIDTH), Std.int(FlxG.height), 0, UI_PANEL));
    add(panel);
    addMover(panel);

    // 左边缘一条细高光，和背景拉开层次。整块贴右屏边，所以不用圆角。
    accentBar = new FlxSprite(panelX, panelY, RoundRectArt.getFill(2, Std.int(FlxG.height), 0, UI_ACCENT));
    add(accentBar);
    addMover(accentBar);

    // ---- 顶部标题 ----
    headerIcon = PublicUiIcons.sprite('more', PublicUiIcons.DEFAULT_COLOR, ICON_SIZE, panelX + ROW_PAD + 4, panelY + 44);
    if (headerIcon != null)
    {
      add(headerIcon);
      addMover(headerIcon);
    }

    headerText = makeText(20, UI_TEXT_HOT, 'left');
    headerText.text = title;
    headerText.x = panelX + ROW_PAD + ICON_BOX + 4;
    headerText.y = panelY + 40;
    add(headerText);
    addMover(headerText);

    divider = new FlxSprite(panelX + ROW_PAD, panelY + HEADER_HEIGHT - 12,
      RoundRectArt.getFill(Std.int(PANEL_WIDTH - ROW_PAD * 2), 1, 0, UI_DIVIDER));
    add(divider);
    addMover(divider);

    buildRows(panelX, panelY);

    hintText = makeText(12, UI_TEXT_DIM, 'left');
    hintText.text = '↑↓ 选择 · Enter 确认 · Esc 关闭';
    hintText.x = panelX + ROW_PAD + 2;
    hintText.y = FlxG.height - 34;
    add(hintText);
    addMover(hintText);

    selectRow(0);
    playSlideIn();

    lock = INPUT_LOCK;
  }

  function buildRows(panelX:Float, panelY:Float):Void
  {
    final rowWidth:Int = Std.int(PANEL_WIDTH - ROW_PAD * 2);
    final plateX:Float = panelX + ROW_PAD;
    var y:Float = panelY + HEADER_HEIGHT;

    for (i in 0...entries.length)
    {
      final entry:SidebarEntry = entries[i];

      final plate:FlxSprite = new FlxSprite(plateX, y, RoundRectArt.getFill(rowWidth, Std.int(ROW_HEIGHT), 10, UI_ROW));
      add(plate);
      addMover(plate);
      rowPlates.push(plate);

      final hot:FlxSprite = new FlxSprite(plateX, y, RoundRectArt.getFill(rowWidth, Std.int(ROW_HEIGHT), 10, UI_ROW_HOT));
      hot.visible = false;
      add(hot);
      addMover(hot);
      rowHots.push(hot);

      // 选中时左侧那条 accent 竖条，和 hot 底板一起显示。
      final marker:FlxSprite = new FlxSprite(plateX, y + 14, RoundRectArt.getFill(3, Std.int(ROW_HEIGHT) - 28, 2, UI_ACCENT));
      marker.visible = false;
      add(marker);
      addMover(marker);
      rowMarkers.push(marker);

      // 图标列固定占位：没有图标的行文字也对齐。
      final textX:Float = plateX + ROW_PAD + ICON_BOX;

      if (entry.icon != null && entry.icon.length > 0)
      {
        final icon:Null<FlxSprite> = PublicUiIcons.sprite(entry.icon, PublicUiIcons.DEFAULT_COLOR, ICON_SIZE,
          plateX + ROW_PAD + (ICON_BOX - ICON_SIZE) * 0.5, y + (ROW_HEIGHT - ICON_SIZE) * 0.5);
        if (icon != null)
        {
          add(icon);
          addMover(icon);
        }
        rowIcons.push(icon);
      }
      else
      {
        rowIcons.push(null);
      }

      final label:FlxText = makeText(20, UI_TEXT, 'left');
      label.text = entry.label;
      label.x = textX;
      label.y = y + (ROW_HEIGHT - label.height) * 0.5;
      add(label);
      addMover(label);
      rowTexts.push(label);

      y += ROW_HEIGHT + ROW_GAP;
    }
  }

  function makeText(size:Int, color:Int, align:String):FlxText
  {
    final text:FlxText = new FlxText(0, 0, 0, '', size);
    text.setFormat(Paths.uiFont(), size, color, align);
    return text;
  }

  /** 注册到滑动组：先往右推一个偏移，再由 `playSlideIn()` tween 回原位。 */
  function addMover(sprite:FlxSprite):Void
  {
    if (sprite == null) return;
    sprite.x += SLIDE_OFFSET;
    movers.push(sprite);
  }

  function playSlideIn():Void
  {
    for (mover in movers)
    {
      FlxTween.tween(mover, {x: mover.x - SLIDE_OFFSET}, SLIDE_DURATION, {ease: FlxEase.cubeOut});
    }
  }

  /**
   * 收起面板再关闭：直接 `close()` 会让整个面板「啪」地消失，和滑入不对称。
   *
   * @param onDone 面板**真的关掉之后**才执行。回调通常要切 State，在滑动途中切会把这个
   *               收尾用的 `close()` 打到一个已经销毁的父状态上。
   */
  function closeAnimated(?onDone:Void->Void):Void
  {
    if (closing) return;
    closing = true;

    FlxTween.tween(overlay, {alpha: 0}, SLIDE_DURATION * 0.8, {ease: FlxEase.quadOut});

    if (movers.length == 0)
    {
      close();
      if (onDone != null) onDone();
      return;
    }

    var remaining:Int = movers.length;
    for (mover in movers)
    {
      FlxTween.tween(mover, {x: mover.x + SLIDE_OFFSET}, SLIDE_DURATION * 0.8, {
        ease: FlxEase.cubeIn,
        onComplete: function(_:FlxTween)
        {
          remaining--;
          if (remaining > 0) return;

          close();
          if (onDone != null) onDone();
        }
      });
    }
  }

  function selectRow(index:Int):Void
  {
    if (entries.length == 0) return;

    final count:Int = entries.length;
    var next:Int = index;
    if (next < 0) next = count - 1;
    if (next >= count) next = 0;

    if (next != selected) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
    selected = next;

    for (i in 0...rowHots.length)
    {
      final hot:Bool = (i == selected);
      rowHots[i].visible = hot;
      if (i < rowMarkers.length) rowMarkers[i].visible = hot;

      if (i < rowTexts.length && rowTexts[i] != null) rowTexts[i].color = hot ? UI_TEXT_HOT : UI_TEXT;
      if (i < rowIcons.length && rowIcons[i] != null) rowIcons[i].alpha = hot ? 1.0 : 0.85;
    }
  }

  function accept():Void
  {
    if (closing) return;
    if (selected < 0 || selected >= entries.length) return;

    final entry:SidebarEntry = entries[selected];
    if (entry == null || entry.callback == null) return;

    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.7);

    // 面板滑出去之后才执行回调：回调会切 State（模组 / 个性化…），
    // 边滑边切会看到半截面板，而且收尾的 `close()` 会打到一个已经销毁的父状态上。
    closeAnimated(() -> entry.callback());
  }

  /** 鼠标 / 触摸落在哪一行；`null` 表示没命中。 */
  function rowAt(x:Float, y:Float):Null<Int>
  {
    if (rowPlates.length == 0) return null;

    final plate:FlxSprite = rowPlates[0];
    final left:Float = plate.x;
    final right:Float = left + plate.width;

    for (i in 0...rowPlates.length)
    {
      final row:FlxSprite = rowPlates[i];
      if (row == null) continue;
      if (x >= left && x <= right && y >= row.y && y <= row.y + ROW_HEIGHT) return i;
    }

    return null;
  }

  function isOnOverlay(x:Float):Bool
  {
    return panel == null || x < panel.x;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (lock > 0)
    {
      lock -= elapsed;
      return;
    }

    if (closing) return;

    // ---- 键盘 ----
    if (FlxG.keys.justPressed.UP || FlxG.keys.justPressed.W) selectRow(selected - 1);
    if (FlxG.keys.justPressed.DOWN || FlxG.keys.justPressed.S) selectRow(selected + 1);
    if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.SPACE) accept();
    if (FlxG.keys.justPressed.ESCAPE) closeAnimated();

    final gamepad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.lastActive;
    if (gamepad != null)
    {
      if (gamepad.justPressed.DPAD_UP) selectRow(selected - 1);
      if (gamepad.justPressed.DPAD_DOWN) selectRow(selected + 1);
      if (gamepad.justPressed.A) accept();
      if (gamepad.justPressed.B) closeAnimated();
    }

    // ---- 鼠标 ----
    final mouseX:Float = FlxG.mouse.viewX;
    final mouseY:Float = FlxG.mouse.viewY;

    final hovered:Null<Int> = rowAt(mouseX, mouseY);
    if (hovered != null && hovered != selected && FlxG.mouse.justMoved) selectRow(hovered);

    if (FlxG.mouse.justPressed)
    {
      if (hovered != null) accept();
      else if (isOnOverlay(mouseX)) closeAnimated();
    }

    // ---- 触屏（部分安卓机型 `FlxG.mouse` 收不到触摸）----
    for (touch in FlxG.touches.list)
    {
      if (touch == null || !touch.justReleased) continue;

      final index:Null<Int> = rowAt(touch.x, touch.y);
      if (index != null)
      {
        selectRow(index);
        accept();
      }
      else if (isOnOverlay(touch.x))
      {
        closeAnimated();
      }
      break;
    }
  }

  override function destroy():Void
  {
    Cursor.show();
    super.destroy();
  }
}
