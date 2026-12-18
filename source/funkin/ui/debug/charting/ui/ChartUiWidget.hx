package funkin.ui.debug.charting.ui;

import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.math.FlxRect;
import flixel.util.FlxDestroyUtil;

/**
 * Codename 风格 UI 的基础节点。
 *
 * 对应 `source-codename/.../editors/ui/UISprite.hx`，但按我们的需要做了减法。
 * 三个关键设计都是照抄 Codename 的，因为它们各自解决了一个**真实**问题：
 *
 * ### 1. 自带成员数组，自己更新/绘制
 *
 * Codename 的 `UISprite` 不往 state 里塞子节点，而是在自己的 `update()` / `draw()`
 * 里遍历 `members`。这样「面板」是一个整体：移动面板 = 移动一个对象，而不是
 * 手动挪十个 label。
 *
 * 代价是要处理相机继承：子节点通常没设 `cameras`，`FlxSprite.draw()` 会退到
 * `FlxCamera._defaultCameras`（一个**全局静态数组**）。所以遍历前后要临时把它换成
 * 自己的 `cameras` —— 这也是 Codename 的做法（`@:privateAccess` 那段）。
 *
 * ### 2. 悬浮/按下状态由「层」统一裁决
 *
 * 控件自己不判断鼠标，只在 `updateButton()` 里向 `ChartUiLayer` **申报**自己的矩形。
 * 层在帧末取最后一个申报的（= 视觉上最上层）作为真正的悬浮目标。
 * 这样重叠控件不会同时响应，鼠标指针也只会被设置一次。
 *
 * ### 3. 命中测试只认**画过的**相机，并且校验相机还活着
 *
 * 见 `isOverlapping()`。这一条是踩了两次崩溃换来的（`FlxCamera.destroy()` 会把
 * `scroll` 置 null 而不留标记）。
 */
class ChartUiWidget extends FlxSprite
{
  /** 子节点。坐标是**绝对**的（和 Codename 一致，不是相对父节点）。 */
  public var members:Array<FlxBasic> = [];

  /** 本帧鼠标是否在本控件上（由 `ChartUiLayer` 在 `updateButton()` 之后写入）。 */
  public var hovered:Bool = false;

  /** 本帧鼠标是否在本控件上按下过。 */
  public var pressed:Bool = false;

  /** 是否有子控件被悬浮（父面板据此决定要不要一起高亮）。 */
  public var hoveredByChild:Bool = false;

  /** 参与命中测试吗。装饰性的东西（分隔线、背景）设 false。 */
  public var canBeHovered:Bool = true;

  /** 本控件希望鼠标变成什么形态。层会统一裁决。 */
  public var cursor:ChartUiCursor = ChartUiCursor.ARROW;

  /** 所属层（由 `ChartUiLayer.add()` 回填）。 */
  var layer:Null<ChartUiLayer> = null;

  /** 上一次绘制用的相机列表 —— 命中测试只认这些（Codename 的 `__lastDrawCameras`）。 */
  var lastDrawCameras:Array<FlxCamera> = [];

  /** 命中矩形，复用避免每帧分配。 */
  var hitRect:FlxRect = new FlxRect();

  public function new(x:Float = 0, y:Float = 0)
  {
    super(x, y);
    // 这些控件都贴死在屏幕上，不随游戏相机滚动。
    scrollFactor.set(0, 0);
  }

  // ==================== 树结构 ====================

  /** 加子节点。会顺手把层的引用传下去。 */
  public function addChild<T:FlxBasic>(child:T):T
  {
    members.push(child);

    if (Std.isOfType(child, ChartUiWidget))
    {
      (cast child : ChartUiWidget).attachTo(layer);
    }

    return child;
  }

  public function removeChild<T:FlxBasic>(child:T, destroy:Bool = true):T
  {
    members.remove(child);

    if (destroy && child != null)
    {
      FlxDestroyUtil.destroy(child);
    }

    return child;
  }

  /** 层挂载/卸载时向下传播。 */
  function attachTo(newLayer:Null<ChartUiLayer>):Void
  {
    layer = newLayer;

    for (member in members)
    {
      if (Std.isOfType(member, ChartUiWidget))
      {
        (cast member : ChartUiWidget).attachTo(newLayer);
      }
    }
  }

  // ==================== 生命周期 ====================

  override public function update(elapsed:Float):Void
  {
    hovered = false;
    pressed = false;
    hoveredByChild = false;

    super.update(elapsed);

    updateButton();

    withOwnCameras(() ->
    {
      for (member in members)
      {
        if (member != null && member.exists && member.active) member.update(elapsed);
      }
    });
  }

  override public function draw():Void
  {
    super.draw();
    lastDrawCameras = getCameras().copy();

    drawMembers();
  }

  /** 只画子节点（容器自己不长样子时用）。 */
  public function drawMembers():Void
  {
    withOwnCameras(() ->
    {
      for (member in members)
      {
        if (member != null && member.exists && member.visible) member.draw();
      }
    });
  }

  /**
   * 临时把全局默认相机换成自己的，执行完再换回去。
   *
   * 子节点如果自己设了 `cameras` 就不受影响；没设的会继承父节点的 ——
   * 这正是「面板整体挂在一个相机上」想要的效果。
   */
  inline function withOwnCameras(fn:Void->Void):Void
  {
    @:privateAccess
    final previous:Array<FlxCamera> = FlxCamera._defaultCameras;

    @:privateAccess
    FlxCamera._defaultCameras = getCameras();

    try
    {
      fn();
    }
    catch (e:Dynamic)
    {
      @:privateAccess
      FlxCamera._defaultCameras = previous;
      throw e;
    }

    @:privateAccess
    FlxCamera._defaultCameras = previous;
  }

  // ==================== 命中测试 ====================

  /** 申报自己的命中矩形。子类覆写以支持非矩形形状。 */
  public function updateButton():Void
  {
    if (!canBeHovered || layer == null) return;

    hitRect.set(x, y, width, height);
    layer.registerHover(this, hitRect, onHovered);
  }

  /** 被层判定为「鼠标在我上面」时调用。 */
  public function onHovered():Void
  {
    hovered = true;

    if (FlxG.mouse.pressed) pressed = true;
  }

  /**
   * 鼠标（视图坐标）是否落在 `rect` 内。
   *
   * ★ 只测试 `lastDrawCameras`：控件只可能出现在它**上次真正被画到**的那些相机上。
   * ★ 每个相机都要校验 `scroll != null`：`FlxCamera.destroy()` 把 `scroll` 置空却不留
   * `destroyed` 标记，已销毁的相机参与坐标换算就是空引用
   * （crash-2026-12-12 那几份日志的共同点）。
   */
  public function isOverlapping(rect:FlxRect):Bool
  {
    final cams:Array<FlxCamera> = lastDrawCameras.length > 0 ? lastDrawCameras : getCameras();

    for (camera in cams)
    {
      if (camera == null || camera.scroll == null) continue;

      final mouse = FlxG.mouse.getViewPosition(camera);

      // 控件自己带 scrollFactor 时才需要按相机滚动量偏移。
      final offsetX:Float = camera.scroll.x * scrollFactor.x;
      final offsetY:Float = camera.scroll.y * scrollFactor.y;

      if (mouse.x >= rect.x - offsetX
        && mouse.x <= rect.x - offsetX + rect.width
        && mouse.y >= rect.y - offsetY
        && mouse.y <= rect.y - offsetY + rect.height)
      {
        return true;
      }
    }

    return false;
  }

  override public function destroy():Void
  {
    super.destroy();
    members = FlxDestroyUtil.destroyArray(members);
    lastDrawCameras = [];
  }
}
