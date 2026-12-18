package funkin.ui.debug.charting.ui;

import flixel.FlxBasic;
import flixel.FlxG;
import flixel.math.FlxRect;
import flixel.util.FlxDestroyUtil;

/**
 * UI 层的运行时 —— 对应 Codename 的 `UIState` 里「悬浮/点击/光标」那部分职责。
 *
 * ## 为什么需要「层」而不是每个控件自己判断鼠标
 *
 * 编辑器里控件会重叠（面板盖在画布上、按钮盖在面板上）。如果每个控件自己
 * `FlxG.mouse.justPressed` + `Cursor.setMode()`，会出两类问题：
 *
 * 1. **一次点击触发两个控件**（面板被点着，下面的画布也收到）；
 * 2. **光标来回闪**（同一帧内十几个控件轮流设光标，最后设的说了算）。
 *
 * Codename 的解法是：控件只**申报**「我的矩形在这儿」，层在帧末统一裁决 ——
 * 最后一次申报的赢（= 视觉上最上层），然后把点击事件只交给它，光标也只设一次。
 *
 * ## 执行顺序（很关键）
 *
 * ```
 * 每个控件的 update()
 *   └─ 申报矩形 → 层记下「当前最上层候选」
 * 所有控件 update 完毕
 *   └─ 执行候选的回调（onHovered）
 *   └─ 清空候选
 * ```
 *
 * 如果一边遍历一边触发回调，回调里如果又改了控件状态，遍历就会读到半新半旧的数据。
 * Codename 用 `buttonHandler` 字段把回调**延后**到 `super.tryUpdate()` 之后执行，就是为这个。
 */
class ChartUiLayer extends ChartUiWidget
{
  /** 本帧被判定为「鼠标在上面」的控件（视觉最上层）。 */
  public var hoveredWidget:Null<ChartUiWidget> = null;

  /** 本帧生效的光标形态（由最上层候选申报）。 */
  public var resolvedCursor:ChartUiCursor = ChartUiCursor.ARROW;

  /** 待执行的悬浮回调（延后到本层所有子控件 update 完之后）。 */
  var pendingCallback:Null<Void->Void> = null;

  /** 复用的矩形，避免每个控件每次都 new。 */
  static var scratchRect:FlxRect = new FlxRect();

  public function new()
  {
    super(0, 0);

    // ★ 不能设 `visible = false`。
    //
    // `FlxState.draw()` 是 `if (basic.exists && basic.visible) basic.draw();` ——
    // 层一旦不可见，它自己的 `draw()` 就不会被调用，于是**所有子控件一起消失**。
    // 层本身没有外观（`draw()` 里不调 `super.draw()`），保持 visible 才安全。
    canBeHovered = false;
    attachTo(this);
  }

  /** 控件在自己的 `updateButton()` 里调用。后申报的覆盖先申报的。 */
  public function registerHover(widget:ChartUiWidget, rect:FlxRect, callback:Void->Void):Void
  {
    scratchRect.copyFrom(rect);

    if (!widget.isOverlapping(scratchRect)) return;

    widget.hoveredByChild = true;
    hoveredWidget = widget;
    pendingCallback = callback;
    resolvedCursor = widget.cursor;
  }

  override public function update(elapsed:Float):Void
  {
    // 每帧重置悬浮候选与光标申报；真正的回调要等所有子控件 update 完再执行。
    hoveredWidget = null;
    pendingCallback = null;
    resolvedCursor = ChartUiCursor.ARROW;

    super.update(elapsed);

    // ★ 延后执行：此刻所有子控件的状态都已经更新完，回调里改状态不会影响本次遍历。
    final callback:Null<Void->Void> = pendingCallback;
    pendingCallback = null;

    if (callback != null) callback();
  }

  override public function draw():Void
  {
    // 层自己没有外观，只画子节点。
    lastDrawCameras = getCameras().copy();
    drawMembers();
  }

  /** 鼠标是否落在本层的任意控件上（给编辑器的光标逻辑用）。 */
  public function isHoveringWidget():Bool
  {
    return hoveredWidget != null;
  }

  override public function destroy():Void
  {
    hoveredWidget = null;
    pendingCallback = null;
    super.destroy();
  }
}
