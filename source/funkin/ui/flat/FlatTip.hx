package funkin.ui.flat;

import flixel.FlxBasic;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import haxe.ui.core.Component;

/**
 * 悬停提示（tooltip）：鼠标压在某一行上时，在该行下方弹出一块深色圆角小卡片显示这行的说明。
 *
 * **为什么不用 haxeui 自己的 tooltip**：haxeui-flixel 后端没有 ToolTip 的渲染实现，
 * `title` / `tooltip` 属性只会进样式树而不落地；而且设置行里的 `Label` 会吃掉
 * `MOUSE_OVER`（冒泡目标是行内最上层组件），事件方案很容易在子组件之间来回抖动。
 * 这里改成和 `FlatScroll` 一样的思路：**每帧自己算命中**，只比较屏幕矩形，不依赖事件冒泡。
 *
 * 绘制用 flixel 原生（`FlxSprite` + `FlxText`），不参与 haxeui 的布局：
 * 提示要盖在所有组件之上，而 haxeui 的兄弟组件是按添加顺序绘制的，只有直接挂在 State
 * 显示列表最后才能稳定置顶。
 *
 * 用法：
 * ```haxe
 * var tip = FlatTip.attach(this);   // 在 State 里建一次
 * FlatTip.bind(rowComponent, '这一行是干什么的');
 * FlatTip.tick(FlxG.mouse.x, FlxG.mouse.y);  // 每帧一次
 * FlatTip.detach(tip);              // State 销毁时清空绑定
 * ```
 */
class FlatTip extends FlxTypedGroup<FlxSprite>
{
  /// 单行文本的最大宽度；超过就换成两行。340 差不多是 26 个中文字。
  static inline final MAX_TEXT_WIDTH:Float = 316;
  static inline final FONT_SIZE:Int = 13;
  static inline final FONT:String = Paths.UI_FONT_PATH;

  static inline final PAD_X:Float = 12;
  static inline final PAD_Y:Float = 7;
  static inline final RADIUS:Float = 8;
  /// 与锚定行之间留的空隙。
  static inline final GAP:Float = 6;
  /// 离屏幕边缘至少这么远。
  static inline final EDGE:Float = 12;

  static inline final FILL:Int = 0x16161D;
  static inline final BORDER:Int = 0x3E3E4E;
  static inline final TEXT_COLOR:Int = 0xE8E8F2;

  /// 当前 State 上的实例；没有实例时 `tick` 只做清理。
  static var currentTip:Null<FlatTip> = null;
  /// 已注册的「组件 → 说明」。
  static var targets:Array<TipTarget> = [];

  /// 悬停停顿时长（秒）：鼠标快速划过列表时不该一路闪提示。
  static inline final HOVER_DELAY:Float = 0.16;
  static var hoverComp:Null<Component> = null;
  static var hoverTime:Float = 0;

  /// 当前鼠标悬停行的说明文本（供设置页底部解释条实时读取；空串表示没停在选项上）。
  static var currentText:String = '';

  /// 为 true 时不弹悬浮小卡片，只保留 `currentText`（设置页仿 source-nf，说明统一走底部条）。
  public static var suppressTooltip:Bool = false;

  public static function hoveredText():String
  {
    return currentText;
  }

  var bg:FlxSprite;
  var label:FlxText;

  /// 挂载的 State。提示层要压在所有 haxeui 组件之上，所以重排时得知道往谁身上追加。
  var ownerState:Null<FlxState> = null;

  /// 当前画出来的文本，用来避免每帧重绘位图。
  var renderedText:String = '';
  var tipWidth:Float = 0;
  var tipHeight:Float = 0;

  var shown:Bool = false;
  var tipX:Float = 0;
  var tipY:Float = 0;

  public function new()
  {
    super(2);

    bg = new FlxSprite();
    bg.scrollFactor.set(0, 0);
    bg.visible = false;
    add(bg);

    label = new FlxText(0, 0, MAX_TEXT_WIDTH, '', FONT_SIZE);
    label.setFormat(FONT, FONT_SIZE, TEXT_COLOR, FlxTextAlign.LEFT);
    label.scrollFactor.set(0, 0);
    label.visible = false;
    add(label);
  }

  // ---- 静态接口 ----

  /**
   * 在 State 里建一个提示层。必须在往界面上 `bind()` 之后仍然有效 —— 它只是把实例挂上来，
   * 不碰已注册的绑定（页面可以分批构建）。
   */
  public static function attach(state:FlxState):FlatTip
  {
    var tip:FlatTip = new FlatTip();
    tip.ownerState = state;
    currentTip = tip;
    state.add(tip);
    return tip;
  }

  /**
   * State 销毁时调用：清掉实例与它的绑定，避免切 State 后残留旧坐标。
   *
   * 只删「自己名下的」绑定：flixel 切换 State 时新 State 可能先 `create`（已经 bind 过），
   * 旧 State 后 `destroy`，直接清空会把新页面的说明一起抹掉。
   */
  public static function detach(tip:Null<FlatTip>):Void
  {
    if (tip == null) return;
    if (currentTip == tip) currentTip = null;

    var kept:Array<TipTarget> = [];
    for (entry in targets)
    {
      if (entry.owner != tip) kept.push(entry);
    }
    targets = kept;
    resetHover();
  }

  /**
   * 给一个组件挂说明文本。`FlatUI.settingRow` 会自动调用。
   */
  public static function bind(comp:Component, tipText:String):Void
  {
    if (comp == null || tipText == null || tipText == '') return;
    targets.push({
      comp: comp,
      text: tipText,
      owner: currentTip
    });
  }

  public static function clearBindings():Void
  {
    targets = [];
    resetHover();
  }

  /**
   * 每帧调用一次：找出鼠标所在的注册组件，弹出 / 更新 / 收起提示。
   *
   * `enabled = false` 用于弹窗、旧版菜单接管屏幕时直接收起。
   */
  public static function tick(mouseX:Float, mouseY:Float, enabled:Bool = true):Void
  {
    // 页面重建会把旧行从父容器摘掉，这里顺手剔除，避免坐标过期。
    var i:Int = targets.length - 1;
    while (i >= 0)
    {
      var entry:TipTarget = targets[i];
      if (entry.comp == null || entry.comp.parentComponent == null) targets.splice(i, 1);
      i--;
    }

    var tip:Null<FlatTip> = currentTip;
    if (tip == null) return;

    if (!enabled)
    {
      resetHover();
      currentText = '';
      tip.hideTip();
      return;
    }

    var hit:Null<TipTarget> = null;
    var hitArea:Float = 0;

    for (entry in targets)
    {
      var comp:Component = entry.comp;
      if (!isShown(comp)) continue;

      var w:Float = comp.width;
      var h:Float = comp.height;
      if (!(w > 0) || !(h > 0)) continue;

      var left:Float = comp.screenLeft;
      var top:Float = comp.screenTop;
      if (mouseX < left || mouseX > left + w || mouseY < top || mouseY > top + h) continue;

      // 嵌套时取面积最小的那个（最具体的一行）。
      var area:Float = w * h;
      if (hit == null || area < hitArea)
      {
        hit = entry;
        hitArea = area;
      }
    }

    if (hit == null)
    {
      resetHover();
      currentText = '';
      tip.hideTip();
      return;
    }

    // 底部解释条立刻跟着悬停行切换；悬浮小卡片仍保留 0.16s 防抖。
    currentText = hit.text;

    // 悬停要停留一小会儿再弹：鼠标快速扫过整列时不会一路闪出提示。
    if (hit.comp != hoverComp)
    {
      hoverComp = hit.comp;
      hoverTime = 0;
      tip.hideTip();
    }

    hoverTime += FlxG.elapsed;
    if (suppressTooltip)
    {
      tip.hideTip();
      return;
    }
    if (hoverTime < HOVER_DELAY) return;

    tip.showFor(hit.text, hit.comp);
  }

  static function resetHover():Void
  {
    hoverComp = null;
    hoverTime = 0;
    currentText = '';
  }

  /**
   * 组件自身与所有祖先都可见才算真的显示在屏幕上（滚动列表用 `visible` 裁掉视口外的行）。
   */
  static function isShown(comp:Component):Bool
  {
    var cur:Null<Component> = comp;
    var guard:Int = 0;
    while (cur != null && guard < 32)
    {
      if (!cur.visible || cur.hidden) return false;
      cur = cur.parentComponent;
      guard++;
    }
    return true;
  }

  // ---- 实例 ----

  function showFor(tipText:String, anchor:Component):Void
  {
    var rowLeft:Float = anchor.screenLeft;
    var rowTop:Float = anchor.screenTop;
    var rowHeight:Float = anchor.height;

    if (!(rowHeight > 0)) return;

    if (tipText != renderedText) render(tipText);

    var x:Float = rowLeft + 6;
    var y:Float = rowTop + rowHeight + GAP;

    // 默认贴在行下方；下方放不下就翻到行上方，再不行就夹在屏幕内。
    if (y + tipHeight > FlxG.height - EDGE) y = rowTop - tipHeight - GAP;
    if (y < EDGE) y = EDGE;
    if (x + tipWidth > FlxG.width - EDGE) x = FlxG.width - EDGE - tipWidth;
    if (x < EDGE) x = EDGE;

    if (x != tipX || y != tipY)
    {
      tipX = x;
      tipY = y;
      bg.setPosition(x, y);
      label.setPosition(x + PAD_X, y + PAD_Y);
    }

    if (!shown)
    {
      shown = true;
      raiseToTop();
    }

    bg.visible = true;
    label.visible = true;
  }

  function hideTip():Void
  {
    if (!shown) return;
    shown = false;
    bg.visible = false;
    label.visible = false;
  }

  /**
   * 把提示层重新排到 State 显示列表最后 —— 页面重建会往后追加新组件，
   * 不重排的话提示会被新加的卡片盖住。
   */
  function raiseToTop():Void
  {
    var parent:Null<FlxState> = ownerState;
    if (parent == null) return;
    var last:FlxBasic = parent.members[parent.length - 1];
    if (last == this) return;

    // `Splice = false`：直接摘掉，不走 `destroy()`。
    parent.remove(this, false);
    parent.add(this);
  }

  /**
   * 依据文本重算尺寸并重绘底板。宽文本自动换成两行。
   */
  function render(tipText:String):Void
  {
    renderedText = tipText;

    // 先在不换行的状态下量出单行宽度，短文本就能得到刚好包住文字的卡片。
    label.wordWrap = false;
    label.fieldWidth = 4000;
    label.text = tipText;

    var rawWidth:Float = label.textField.textWidth;
    var rawHeight:Float = label.textField.textHeight;
    if (!(rawWidth > 0)) rawWidth = 40;
    if (!(rawHeight > 0)) rawHeight = FONT_SIZE + 2;

    if (rawWidth > MAX_TEXT_WIDTH)
    {
      label.wordWrap = true;
      label.fieldWidth = MAX_TEXT_WIDTH;
      rawWidth = MAX_TEXT_WIDTH;
      rawHeight = label.textField.textHeight;
      if (!(rawHeight > 0)) rawHeight = FONT_SIZE + 2;
    }

    tipWidth = Math.ceil(rawWidth + PAD_X * 2);
    tipHeight = Math.ceil(rawHeight + PAD_Y * 2);

    // 量完之后把文本框收回到内容宽度，免得 `FlxText` 一直挂着 4000px 宽的字段。
    label.fieldWidth = Math.ceil(rawWidth);

    var bitmapWidth:Int = Std.int(tipWidth);
    var bitmapHeight:Int = Std.int(tipHeight);

    bg.makeGraphic(bitmapWidth, bitmapHeight, FlxColor.TRANSPARENT);
    // 一条调用画完「填充 + 描边」：`drawRoundRect` 内部会先清空，分两次画会把填充抹掉。
    FlxSpriteUtil.drawRoundRect(bg, 1, 1, bitmapWidth - 2, bitmapHeight - 2, RADIUS, RADIUS, FILL, {thickness: 1, color: BORDER});
    bg.alpha = 0.96;
  }
}

typedef TipTarget =
{
  comp:Component,
  text:String,
  /// 注册时的提示层实例；`detach` 靠它区分「属于哪个 State」。
  owner:Null<FlatTip>
}
