package funkin.ui.flat;

import funkin.util.PointerUtil;
import flixel.FlxG;
import haxe.ui.containers.Absolute;
import haxe.ui.containers.Box;
import haxe.ui.core.Component;

/**
 * 平面化列表的滚动容器。
 *
 * **为什么不用 `ScrollView`**：haxeui-flixel 后端没有 `ScrollView` 实现，也没有裁剪
 * （flixel 的显示列表没有 mask / clip，组件是各自独立绘制的 FlxSprite，父级无法截断子级），
 * 所以「内容整体上移、超出部分自然被裁掉」这条路走不通 —— 内容会直接画出面板外面。
 *
 * 这里的做法是**等槽虚拟滚动**：
 * - 每个槽固定 `SLOT`(56) 高，槽里的行高 `ROW_HEIGHT`(52)，上下各留 2px 缝；
 * - 滚动位置以「槽」为单位，永远是整数槽 —— 不会出现「半行露在边界上」；
 * - 只有落在视口槽区间内的行才 `visible = true`，其余隐藏（等于手工裁剪）。
 *
 * 代价是行高必须统一：这是设置列表、Mod 列表的天然形态，也是这次扁平化想要的节奏。
 * 需要更高的行时传 `slots = 2`，高度会变成 `2 * SLOT - 4`，仍然对齐。
 */
class FlatScroll extends Absolute
{
  /// 一个槽的默认垂直高度。行的视觉高度是 `slotHeight - 4`，那 4px 就是行间缝。
  public static inline final SLOT:Float = 56;
  /// 行间缝隙（上下各 2px）。
  static inline final GAP:Float = 4;

  /// 槽高可按页面调整（侧栏用更紧凑的 52）。
  public var slotHeight:Float = SLOT;

  static inline final BAR_WIDTH:Float = 4;
  /// 滚动条与行之间留的空隙。
  static inline final BAR_GAP:Float = 10;
  /// 一屏最多滚动几行，避免一次滚太狠。
  static inline final WHEEL_ROWS:Int = 2;

  var content:Absolute;
  var track:Box;
  var thumb:Box;

  var entries:Array<ScrollEntry> = [];

  var totalSlots:Int = 0;
  var visibleSlots:Int = 1;

  /// 当前顶部槽号的「目标值」（浮点，用于平滑滚动）。静止时等于整数槽号。
  var targetOffset:Float = 0;

  /// 当前实际渲染用的偏移（浮点，逐帧缓动逼近 `targetOffset`）。
  var renderOffset:Float = 0;

  /// 是否启用缓动（关闭则瞬间跳转，保持旧行为）。
  public var smoothing:Bool = true;

  // ---- 切页入场动画：行从侧边轻滑入位（由 FlatScroll 自己写 left，避免与布局互相覆盖） ----
  /// 入场方向：0 = 未播放，1 = 从右侧滑入（进入分组），-1 = 从左侧滑入（返回上级）。
  var introDirection:Int = 0;
  var introElapsed:Float = 0;
  var introDuration:Float = 0.34;
  var introDistance:Float = 0;
  var introStagger:Float = 0;

  /// 缓动速率（指数收敛系数，越大越快）。
  static inline final SMOOTH_RATE:Float = 16;

  /// 静止时的整数槽号（外部读取用，例如让选中项自动滚入视口）。
  public var scrollOffset(get, never):Int;

  function get_scrollOffset():Int
  {
    return Std.int(Math.round(targetOffset));
  }

  var layoutDirty:Bool = true;
  var lastWidth:Float = -1;
  var lastSlots:Int = -1;

  /// 拖拽滚动状态。
  var dragging:Bool = false;
  var dragLastY:Float = 0;
  var dragPending:Float = 0;

  public function new()
  {
    super();

    percentWidth = 100;
    percentHeight = 100;
    padding = 0;

    content = new Absolute();
    content.left = 0;
    content.top = 0;
    content.width = 100;
    addComponent(content);

    track = new Box();
    track.padding = 0;
    track.width = BAR_WIDTH;
    track.left = 0;
    track.top = 0;
    track.customStyle.backgroundColor = FlatUI.TRACK;
    track.visible = false;
    addComponent(track);

    thumb = new Box();
    thumb.padding = 0;
    thumb.width = BAR_WIDTH;
    thumb.left = 0;
    thumb.top = 0;
    thumb.customStyle.backgroundColor = FlatUI.THUMB;
    thumb.customStyle.borderRadius = BAR_WIDTH / 2;
    thumb.visible = false;
    addComponent(thumb);
  }

  /**
   * 追加一行。`slots` 支持多槽高行（两行文字、按钮组等），高度会量化到槽的整数倍。
   */
  public function addRow(view:Component, slots:Int = 1):Void
  {
    if (view == null) return;
    if (slots < 1) slots = 1;

    var entry:ScrollEntry = {
      view: view,
      slot: totalSlots,
      slots: slots
    };

    totalSlots += slots;
    entries.push(entry);

    view.height = slots * slotHeight - GAP;
    content.addComponent(view);

    layoutDirty = true;
  }

  /**
   * 在指定位置插入一行（用于「退出」之前插入运行期才出现的分类）。
   * 插入后所有行的起始槽号会重算，不会出现重叠。
   */
  public function insertRowAt(index:Int, view:Component, slots:Int = 1):Void
  {
    if (view == null) return;
    if (slots < 1) slots = 1;
    if (index < 0) index = 0;
    if (index > entries.length) index = entries.length;

    entries.insert(index, {
      view: view,
      slot: 0,
      slots: slots
    });
    view.height = slots * slotHeight - GAP;
    content.addComponent(view);

    var cursor:Int = 0;
    for (entry in entries)
    {
      entry.slot = cursor;
      cursor += entry.slots;
    }
    totalSlots = cursor;

    layoutDirty = true;
  }

  /// 屏幕坐标（游戏坐标）是否落在列表视口内。
  public function hovering(x:Float, y:Float):Bool
  {
    return width > 0 && height > 0 && x >= screenLeft && x <= screenLeft + width && y >= screenTop && y <= screenTop + height;
  }

  public function clearRows():Void
  {
    for (entry in entries)
    {
      content.removeComponent(entry.view, true);
    }

    entries = [];
    totalSlots = 0;
    targetOffset = 0;
    renderOffset = 0;
    layoutDirty = true;
  }

  public function getRowCount():Int
  {
    return entries.length;
  }

  /// 当前列表里的全部行视图（新页面淡入、行选中框等按需取用）。
  public function getRowViews():Array<Component>
  {
    var views:Array<Component> = [];
    for (entry in entries)
    {
      if (entry.view != null) views.push(entry.view);
    }
    return views;
  }

  /**
   * 播放切页入场：各行按顺序从侧边滑入最终位置。
   * `direction = 1` 从右滑入（进入分组），`-1` 从左滑入（返回设置首页）。
   */
  public function playIntro(direction:Int = 1, duration:Float = 0.34, distance:Float = 46, stagger:Float = 0.026):Void
  {
    introDirection = direction >= 0 ? 1 : -1;
    introDuration = Math.max(0.04, duration);
    introDistance = Math.max(0, distance);
    introStagger = Math.max(0, stagger);
    introElapsed = 0;
    layoutDirty = true;
  }

  public function cancelIntro():Void
  {
    if (introDirection == 0 && introDistance == 0) return;
    introDirection = 0;
    introElapsed = 0;
    layoutDirty = true;
  }

  public function scrollBy(slots:Int):Void
  {
    var maxOffset:Int = Std.int(Math.max(0, totalSlots - visibleSlots));
    var next:Int = Std.int(Math.max(0, Math.min(maxOffset, targetOffset + slots)));
    if (next == Std.int(targetOffset)) return;

    targetOffset = next;
    layoutDirty = true;
  }

  public function scrollTo(slot:Int):Void
  {
    var maxOffset:Int = Std.int(Math.max(0, totalSlots - visibleSlots));
    targetOffset = Std.int(Math.max(0, Math.min(maxOffset, slot)));
    layoutDirty = true;
  }

  public function scrollToTop():Void
  {
    targetOffset = 0;
    renderOffset = 0;
    layoutDirty = true;
  }

  /**
   * 把拖动/滚轮输入交给列表。由所属 State 每帧调用一次即可。
   *
   * 不通过 haxeui 的 `MOUSE_WHEEL` 事件：那个事件 `bubble = false`，命中目标是行内部的
   * `Label`/`Box`，事件不会冒泡到本容器，等于收不到。
   */
  public function handleInput(mouseX:Float, mouseY:Float, wheel:Int):Void
  {
    if (wheel != 0)
    {
      scrollBy(-wheel * WHEEL_ROWS);
      return;
    }

    var inside:Bool = width > 0 && height > 0 && mouseX >= screenLeft && mouseX <= screenLeft + width
      && mouseY >= screenTop && mouseY <= screenTop + height;

    // 走 `PointerUtil` 而不是直接读 `FlxG.mouse`：手机上部分平台不会把触摸模拟成鼠标，
    // 那样手指按住拖动完全收不到，列表就滑不动（设置页「触摸不了」的一半原因）。
    if (PointerUtil.justPressed() && inside)
    {
      dragging = true;
      dragLastY = mouseY;
      dragPending = 0;
    }

    if (!PointerUtil.pressed()) dragging = false;

    if (!dragging) return;

    // 拖动按像素连续移动（而不是按整槽跳），松手后由 `refresh()` 缓动归位到整数槽——
    // 这样拖起来跟手、停下时又不会卡在「半行露在边界上」。
    var dy:Float = dragLastY - mouseY;
    dragLastY = mouseY;
    targetOffset = Math.max(0, Math.min(Math.max(0, totalSlots - visibleSlots), targetOffset + dy / slotHeight));
    renderOffset = targetOffset; // 拖动时 1:1 跟手，不延迟
  }

  /**
   * 重排可见行与滚动条。`State.update()` 里每帧调一次，内部只在尺寸/位置变化时才真正计算。
   */
  public function refresh():Void
  {
    var widthNow:Float = width;
    var heightNow:Float = height;
    // 布局完成前 width/height 是 0 或 NaN，此时算不出可见槽数，等下一帧。
    if (!(widthNow > 1) || !(heightNow > 0)) return;

    // 入场动画播放期间每帧都要重排（把行从偏移位置逐步滑回 left = 0）。
    if (introDirection != 0)
    {
      introElapsed += FlxG.elapsed;
      layoutDirty = true;
    }

    var slotsNow:Int = Std.int((heightNow + 0.5) / slotHeight);
    if (slotsNow < 1) slotsNow = 1;

    var overflow:Bool = totalSlots > slotsNow;
    if (slotsNow != lastSlots)
    {
      lastSlots = slotsNow;
      visibleSlots = slotsNow;
      var maxOffset:Int = Std.int(Math.max(0, totalSlots - visibleSlots));
      if (targetOffset > maxOffset) targetOffset = maxOffset;
      if (renderOffset > maxOffset) renderOffset = maxOffset;
      layoutDirty = true;
    }

    if (!layoutDirty && widthNow == lastWidth) return;

    lastWidth = widthNow;
    layoutDirty = false;

    // 平滑滚动：让渲染偏移逐帧缓动逼近目标偏移（像素级），静止时落在整数槽上。
    // 用指数收敛，和帧率无关，松手/滚轮后几帧内自然滑停。
    if (smoothing && Math.abs(renderOffset - targetOffset) > 0.0005)
    {
      renderOffset += (targetOffset - renderOffset) * (1 - Math.exp(-FlxG.elapsed * SMOOTH_RATE));
      if (Math.abs(renderOffset - targetOffset) < 0.01) renderOffset = targetOffset;
      layoutDirty = true;
    }
    else
    {
      renderOffset = targetOffset;
      // 已静止（或关闭缓动）：这一帧就是最终布局，别让 `refresh` 每帧空跑重排。
      layoutDirty = false;
    }

    var barSpace:Float = overflow ? (BAR_WIDTH + BAR_GAP) : 0;
    var rowWidth:Float = Math.max(40, widthNow - barSpace);
    var usedHeight:Float = visibleSlots * slotHeight;

    content.width = rowWidth;
    content.height = Math.max(usedHeight, totalSlots * slotHeight);

    var introStillRunning:Bool = false;
    var introIndex:Int = 0;
    for (entry in entries)
    {
      var onScreen:Bool = (entry.slot + entry.slots > renderOffset) && (entry.slot < renderOffset + visibleSlots);

      var leftOffset:Float = 0;
      if (introDirection != 0)
      {
        final delay:Float = introIndex * introStagger;
        final t:Float = Math.max(0, Math.min(1, (introElapsed - delay) / introDuration));
        if (t < 1) introStillRunning = true;
        // quartOut：入场很快、收尾平滑，和设置页其它指数缓动一致。
        final eased:Float = 1 - Math.pow(1 - t, 4);
        leftOffset = (1 - eased) * introDistance * introDirection;
      }

      entry.view.percentWidth = null;
      entry.view.width = rowWidth;
      entry.view.height = entry.slots * slotHeight - GAP;
      entry.view.left = leftOffset;
      entry.view.top = (entry.slot - renderOffset) * slotHeight + GAP / 2;
      entry.view.visible = onScreen;
      introIndex++;
    }

    if (introDirection != 0 && !introStillRunning)
    {
      introDirection = 0;
      introDistance = 0;
      layoutDirty = true; // 下一帧把 left 归零后停止
    }
    else if (introDirection != 0)
    {
      layoutDirty = true;
    }

    updateBar(overflow, rowWidth, usedHeight);
  }

  function updateBar(overflow:Bool, rowWidth:Float, usedHeight:Float):Void
  {
    if (!overflow)
    {
      track.visible = false;
      thumb.visible = false;
      return;
    }

    var maxOffset:Int = totalSlots - visibleSlots;
    var thumbHeight:Float = Math.max(28, usedHeight * (visibleSlots / totalSlots));
    var progress:Float = (maxOffset <= 0) ? 0 : renderOffset / maxOffset;

    track.visible = true;
    track.height = usedHeight;
    track.left = width - BAR_WIDTH;
    track.top = 0;

    thumb.visible = true;
    thumb.height = thumbHeight;
    thumb.left = width - BAR_WIDTH;
    thumb.top = (usedHeight - thumbHeight) * progress;
  }
}

/**
 * 列表里的一项：`slot` 是起始槽号，`slots` 占几个槽。
 */
typedef ScrollEntry =
{
  view:Component,
  slot:Int,
  slots:Int
}
