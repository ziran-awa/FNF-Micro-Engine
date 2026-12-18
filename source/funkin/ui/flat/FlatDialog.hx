package funkin.ui.flat;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.ui.MusicBeatSubState;
import funkin.ui.freeplay.RoundRectArt;
import funkin.util.HapticUtil;
import funkin.util.TouchUtil;

/**
 * 一个弹窗上的动作按钮。
 *
 * `accent` 的那一个是「主按钮」（实底强调色），回车 / 手柄确认默认触发它；
 * 没有 `accent` 时最后一个是主按钮。`callback` 先关窗再执行，所以里面可以放心
 * `openSubState()` 开下一个界面。
 */
typedef FlatDialogAction = {
  var label:String;
  var ?accent:Bool;
  var ?callback:Void->Void;
}

private typedef FlatDialogButton = {
  var action:FlatDialogAction;
  /// 常态底、悬停底（两张缓存位图，切换 `visible` 比每帧重建省事）。
  var base:FlxSprite;
  var hover:FlxSprite;
  var label:FlxText;
  var x:Float;
  var y:Float;
  var w:Float;
}

/**
 * 现代化扁平弹窗：纯色 + 圆角 + 一档强调色，没有任何渐变 / 描边 / 阴影。
 *
 * 配色**不在这里定义**，全部读 {@link FlatUI} 的静态字段（`applyThemePreference()` 切换主题时
 * 那套值会整体换掉）。这样设置页、Mod 菜单（HaxeUI + `FlatUI`）和这里的弹窗是同一套视觉语言，
 * 亮色主题下也不会出现「白底上的深色弹窗」。
 *
 * 三层用法，从小到大：
 *
 * 1. **只用文字**：`FlatDialog.info('标题', '正文')` —— 主菜单缺内容提示走这条；
 * 2. **带按钮**：`new FlatDialog(title, body, [{label:'取消'}, {label:'确定', accent:true, callback: ...}])`；
 * 3. **带自定义内容**：继承本类，覆写 {@link contentHeight} 与 {@link buildContent}，
 *    往内容区里塞自己的控件（`SongSettingsSubState` 的加减速就是这条）。
 *
 * 几个必须踩住的点（都是本项目的旧坑）：
 *
 * - **弹窗要有自己的相机**。Freeplay 自己开了 `funnyCam` / `rankCamera`，它们排在
 *   `FlxG.cameras.list` 的后面；子状态默认画在主相机上，会被 Freeplay 的界面整个盖住 ——
 *   现象就是「弹窗不置顶 / 点不中按钮」。这里 `FlxG.cameras.add(popupCam, false)` 最后加入
 *   并把本状态的所有成员都绑到它上面。
 * - **触摸判定必须用同一台相机**。传 `FlxG.camera` 会差着一个相机的位置，按钮点不中。
 * - **开窗后要等一小会儿再收输入**。开窗那次点击的 `justReleased` 还在，立刻处理会被
 *   当成「点了面板外面的空白处」，弹窗一闪就没。
 */
class FlatDialog extends MusicBeatSubState
{
  // ---- 布局 ----
  static inline final PAD:Float = 26;
  static inline final GAP_TITLE_BODY:Float = 8;
  static inline final GAP_CONTENT:Float = 20;
  static inline final GAP_FOOTER:Float = 24;
  static inline final RADIUS:Int = 18;
  static inline final BUTTON_H:Int = 38;
  static inline final BUTTON_MIN_W:Float = 108;
  static inline final BUTTON_PAD:Float = 20;
  static inline final BUTTON_GAP:Float = 10;
  static inline final EDGE_MARGIN:Float = 24;

  static inline final MIN_WIDTH:Int = 360;
  static inline final MAX_WIDTH:Int = 600;
  static inline final DEFAULT_WIDTH:Int = 460;

  static inline final TITLE_SIZE:Int = 21;
  static inline final BODY_SIZE:Int = 14;
  static inline final BUTTON_TEXT_SIZE:Int = 15;

  // ---- 演出 ----
  static inline final ENTER_DURATION:Float = 0.18;
  static inline final ENTER_RISE:Float = 10;

  /** 开窗后这段时间内忽略输入（躲开「打开弹窗的那一次点击」）。 */
  static inline final INPUT_DELAY:Float = 0.16;

  static inline final DIM_COLOR:Int = 0xB3000000;

  final dialogTitle:String;
  final dialogBody:String;
  final actions:Array<FlatDialogAction>;
  final preferredWidth:Int;

  var popupCam:FlxCamera;

  var dim:FlxSprite;
  var panel:FlxSprite;
  var border:FlxSprite;

  var panelW:Int = DEFAULT_WIDTH;
  var panelH:Int = 0;
  var panelX:Float = 0;
  var panelY:Float = 0;
  var contentWidth:Float = 0;

  var titleText:Null<FlxText> = null;
  var bodyText:Null<FlxText> = null;

  var buttons:Array<FlatDialogButton> = [];

  /// 参与「淡入 + 上浮」的元素（遮罩单独处理）。
  var riseTargets:Array<FlxSprite> = [];

  var openTime:Float = 0;

  public function new(title:String, body:String, ?actions:Array<FlatDialogAction>, ?width:Int)
  {
    super();

    this.dialogTitle = title != null ? title : '';
    this.dialogBody = body != null ? body : '';
    this.actions = (actions != null && actions.length > 0) ? actions : [{label: '知道了'}];
    this.preferredWidth = width != null ? width : DEFAULT_WIDTH;
  }

  // ------------------------------------------------------------------
  // 现成的两种用法
  // ------------------------------------------------------------------

  /** 只有一个「知道了」按钮的提示窗。 */
  public static function info(title:String, body:String, ?label:String = '知道了'):FlatDialog
  {
    return new FlatDialog(title, body, [{label: label}], DEFAULT_WIDTH);
  }

  /** 两按钮确认窗（取消在左、确定在右，确定是主按钮）。 */
  public static function confirm(title:String, body:String, onConfirm:Null<Void->Void>, ?onCancel:Null<Void->Void>, ?confirmLabel:String = '确定',
      ?cancelLabel:String = '取消'):FlatDialog
  {
    return new FlatDialog(title, body, [
      {
        label: cancelLabel,
        callback: onCancel
      },
      {
        label: confirmLabel,
        accent: true,
        callback: onConfirm
      }
    ], DEFAULT_WIDTH);
  }

  // ------------------------------------------------------------------
  // 生命周期
  // ------------------------------------------------------------------

  override function create():Void
  {
    super.create();

    // 先挂相机：`cameras` 一旦设好，之后 add() 进来的成员就只画在这台相机上。
    // 后加入 `FlxG.cameras` ⇒ 永远画在 Freeplay 的 funnyCam / rankCamera 之上。
    popupCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
    popupCam.bgColor = FlxColor.TRANSPARENT;
    FlxG.cameras.add(popupCam, false);
    cameras = [popupCam];

    panelW = Std.int(Math.min(MAX_WIDTH, Math.max(MIN_WIDTH, preferredWidth)));
    contentWidth = panelW - PAD * 2;

    buildLayout();
    animateIn();

    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    openTime += elapsed;
    if (openTime < INPUT_DELAY) return;

    if (controls.BACK)
    {
      dismiss();
      return;
    }

    if (handleCustomKeyboard()) return;

    if (controls.ACCEPT_P)
    {
      trigger(primaryIndex());
      return;
    }

    handlePointer();
  }

  override function close():Void
  {
    releaseCamera();
    super.close();
  }

  override function destroy():Void
  {
    releaseCamera();
    super.destroy();
  }

  /** 把弹窗的相机摘掉；`close()` 与 `destroy()` 都可能走到，所以自己判空。 */
  function releaseCamera():Void
  {
    if (popupCam == null) return;

    FlxG.cameras.remove(popupCam);
    popupCam = null;
    cameras = null;
  }

  // ------------------------------------------------------------------
  // 布局
  // ------------------------------------------------------------------

  /**
   * 量出面板尺寸再往里摆东西。
   *
   * 顺序必须是「量标题 → 量正文 → 问子类要内容区高度 → 算出面板高 → 定面板位置 →
   * 才按绝对坐标建子类内容」。子类的内容位置依赖面板位置，所以不能反过来。
   */
  function buildLayout():Void
  {
    var titleH:Float = 0;
    if (dialogTitle.length > 0)
    {
      titleText = makeText(TITLE_SIZE, FlatTheme.TEXT, contentWidth);
      titleText.text = dialogTitle;
      titleH = titleText.height;
    }

    var bodyH:Float = 0;
    if (dialogBody.length > 0)
    {
      bodyText = makeText(BODY_SIZE, FlatTheme.TEXT_DIM, contentWidth);
      bodyText.wordWrap = true;
      bodyText.text = dialogBody;
      bodyH = bodyText.height;
    }

    final rawContentH:Float = contentHeight();
    final hasButtons:Bool = actions.length > 0;
    final footerH:Float = hasButtons ? GAP_FOOTER + BUTTON_H : 0;

    var cursor:Float = PAD;
    final titleY:Float = cursor;
    cursor += titleH;

    var bodyY:Float = 0;
    if (bodyH > 0)
    {
      cursor += GAP_TITLE_BODY;
      bodyY = cursor;
      cursor += bodyH;
    }

    var contentY:Float = 0;
    if (rawContentH > 0)
    {
      cursor += GAP_CONTENT;
      contentY = cursor;
      cursor += rawContentH;
    }

    cursor += footerH;
    panelH = Std.int(cursor + PAD);

    panelX = Math.round((FlxG.width - panelW) * 0.5);
    panelY = Math.max(EDGE_MARGIN, Math.round((FlxG.height - panelH) * 0.5));

    // 遮罩：不进 `riseTargets`，它只淡入，不跟着面板上浮。
    dim = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, DIM_COLOR);
    dim.scrollFactor.set(0, 0);
    dim.active = false;
    add(dim);

    panel = new FlxSprite(panelX, panelY, RoundRectArt.getFill(panelW, panelH, RADIUS, opaque(FlatTheme.PANEL)));
    panel.scrollFactor.set(0, 0);
    panel.active = false;
    addRise(panel);

    border = new FlxSprite(panelX, panelY, RoundRectArt.getOutline(panelW, panelH, RADIUS, 1, edgeColor()));
    border.scrollFactor.set(0, 0);
    border.active = false;
    addRise(border);

    // 文字必须在面板之后 add，否则被面板盖住。
    if (titleText != null)
    {
      titleText.setPosition(panelX + PAD, panelY + titleY);
      addRise(titleText);
    }

    if (bodyText != null)
    {
      bodyText.setPosition(panelX + PAD, panelY + bodyY);
      addRise(bodyText);
    }

    if (rawContentH > 0) buildContent(panelX + PAD, panelY + contentY, contentWidth);

    if (hasButtons) buildButtons(panelY + panelH - PAD - BUTTON_H);
  }

  /**
   * 子类内容区的高度（0 表示没有自定义内容）。
   *
   * 固定值而不是「先建再量」：面板高度必须在建内容**之前**定下来，否则定不了绝对坐标。
   */
  function contentHeight():Float
  {
    return 0;
  }

  /**
   * 在给定矩形里建子类自己的控件（坐标已是屏幕/世界坐标）。
   *
   * 往本状态里加东西请一律走 {@link addRise}，这样才能跟着面板一起淡入上浮。
   */
  function buildContent(x:Float, y:Float, width:Float):Void {}

  function buildButtons(buttonY:Float):Void
  {
    // 先按文字量宽度，再整体右对齐：宽度固定会让「取消」显得很空，「恢复了默认设置」又放不下。
    var widths:Array<Float> = [];
    var labels:Array<FlxText> = [];

    for (action in actions)
    {
      final label:FlxText = makeText(BUTTON_TEXT_SIZE, FlatTheme.TEXT, 0);
      label.text = action.label;
      labels.push(label);
      widths.push(Math.max(BUTTON_MIN_W, label.textField.textWidth + BUTTON_PAD * 2));
    }

    var total:Float = BUTTON_GAP * (actions.length - 1);
    for (w in widths) total += w;

    var x:Float = panelX + panelW - PAD - total;

    for (index in 0...actions.length)
    {
      final action:FlatDialogAction = actions[index];
      final w:Float = widths[index];

      final fill:Int = action.accent == true ? opaque(FlatTheme.ACCENT) : opaque(FlatTheme.RAISED);
      final hoverFill:Int = action.accent == true
        ? opaque(mix(FlatTheme.ACCENT, 0xFFFFFF, 0.14))
        : opaque(FlatTheme.ROW_HOVER);

      final base:FlxSprite = new FlxSprite(x, buttonY, RoundRectArt.getFill(Std.int(w), BUTTON_H, 9, fill));
      base.scrollFactor.set(0, 0);
      base.active = false;
      addRise(base);

      final hover:FlxSprite = new FlxSprite(x, buttonY, RoundRectArt.getFill(Std.int(w), BUTTON_H, 9, hoverFill));
      hover.scrollFactor.set(0, 0);
      hover.active = false;
      hover.visible = false;
      addRise(hover);

      final label:FlxText = labels[index];
      label.color = action.accent == true ? FlxColor.WHITE : FlatTheme.TEXT_BODY;
      label.fieldWidth = w;
      label.alignment = 'center';
      label.y = buttonY + Math.round((BUTTON_H - label.height) * 0.5);
      label.x = x;
      addRise(label);

      buttons.push({
        action: action,
        base: base,
        hover: hover,
        label: label,
        x: x,
        y: buttonY,
        w: w
      });

      x += w + BUTTON_GAP;
    }
  }

  /**
   * 让元素跟着弹窗一起淡入 + 上浮。
   *
   * 不套 `FlxSpriteGroup`：组会在 `preAdd` 时把组坐标加进子对象、并把组 alpha 乘进子对象
   * 当时的 alpha，之后再改组 alpha 不会传导 —— 展开 / 收起动画很容易只生效一半。
   */
  function addRise(sprite:FlxSprite):Void
  {
    add(sprite);
    riseTargets.push(sprite);
  }

  function animateIn():Void
  {
    if (dim != null)
    {
      dim.alpha = 0;
      FlxTween.tween(dim, {alpha: 1}, ENTER_DURATION, {ease: FlxEase.quadOut});
    }

    for (target in riseTargets)
    {
      final settleY:Float = target.y - ENTER_RISE;
      target.alpha = 0;
      FlxTween.tween(target, {alpha: 1, y: settleY}, ENTER_DURATION + 0.04, {ease: FlxEase.quadOut});
    }
  }

  // ------------------------------------------------------------------
  // 输入
  // ------------------------------------------------------------------

  /** 子类先吃掉键盘事件时返回 true（`← →` 调数值之类）。 */
  function handleCustomKeyboard():Bool
  {
    return false;
  }

  /** 子类先吃掉一次点击时返回 true（自己的按钮 / 滑块）。 */
  function handleCustomPointer():Bool
  {
    return false;
  }

  function handlePointer():Void
  {
    final pointerX:Float = pointerScreenX();
    final pointerY:Float = pointerScreenY();

    #if FLX_MOUSE
    updateHover(pointerX, pointerY);
    #end

    if (!TouchUtil.pressAction()) return;

    // 子类自己的控件优先：对话框按钮永远在最下面，重叠概率也低，但先判更直观。
    if (handleCustomPointer()) return;

    for (button in buttons)
    {
      if (pointInButton(button, pointerX, pointerY))
      {
        trigger(buttons.indexOf(button));
        return;
      }
    }

    // 点面板外面 = 关掉（移动端没有 ESC，只能靠这个退出）。
    if (!pointInPanel(pointerX, pointerY)) dismiss();
  }

  /**
   * 指针的屏幕坐标。
   *
   * 桌面读鼠标、移动端读第一根手指 —— 统一走这两个函数，别在别处写 `FlxG.mouse.x`：
   * 安卓上 `FlxG.mouse` 恒在 (0,0)，拿它判命中的结果是「所有按钮都点不中」。
   *
   * 弹窗相机固定在 (0,0)、缩放 1，所以屏幕坐标就是这台相机上的世界坐标。
   */
  function pointerScreenX():Float
  {
    // 和 `TouchUtil.pressAction()` 用同一个来源：移动端是「第一根手指」，桌面是鼠标。
    // 各写一套的话，「按下」用触摸、「命中」用鼠标，两边的坐标根本不是一个东西。
    final pointer = TouchUtil.touch;
    return pointer != null ? pointer.x : -1;
  }

  function pointerScreenY():Float
  {
    final pointer = TouchUtil.touch;
    return pointer != null ? pointer.y : -1;
  }

  function updateHover(pointerX:Float, pointerY:Float):Void
  {
    for (index in 0...buttons.length)
    {
      final button:FlatDialogButton = buttons[index];
      final isHover:Bool = pointInButton(button, pointerX, pointerY);
      // 只在变化时切 visible，避免每帧重置造成闪烁。
      if (button.hover.visible != isHover)
      {
        button.hover.visible = isHover;
        button.label.alpha = isHover ? 1.0 : 0.96;
      }
    }
  }

  function pointInButton(button:FlatDialogButton, pointerX:Float, pointerY:Float):Bool
  {
    return pointerX >= button.x && pointerX <= button.x + button.w && pointerY >= button.y && pointerY <= button.y + BUTTON_H;
  }

  function pointInPanel(pointerX:Float, pointerY:Float):Bool
  {
    return pointerX >= panelX && pointerX <= panelX + panelW && pointerY >= panelY && pointerY <= panelY + panelH;
  }

  /** 主按钮下标：标了 `accent` 的那个，没有就是最后一个。 */
  function primaryIndex():Int
  {
    if (buttons.length == 0) return -1;

    for (index in 0...buttons.length)
    {
      if (buttons[index].action.accent == true) return index;
    }

    return buttons.length - 1;
  }

  /** 取消按钮下标：第一个没标 `accent` 的，没有就退回主按钮。 */
  function cancelIndex():Int
  {
    for (index in 0...buttons.length)
    {
      if (buttons[index].action.accent != true) return index;
    }

    return primaryIndex();
  }

  /**
   * 点按钮 / 按确认。
   *
   * **先关窗再回调**：回调里经常要 `openSubState()` 开下一个界面，而 flixel 同一帧只认
   * 一个子状态，先关后开会把它顶掉。回调再推一帧，躲开 `closeSubState()` 的同帧时序。
   */
  function trigger(index:Int):Void
  {
    if (index < 0 || index >= buttons.length) return;

    finish(buttons[index].action, Paths.sound('confirmMenu'), 0.5);
  }

  /** ESC / 返回键 / 点空白处：优先走「取消」那个按钮的回调。 */
  function dismiss():Void
  {
    if (buttons.length == 0)
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.5);
      close();
      return;
    }

    finish(buttons[cancelIndex()].action, Paths.sound('cancelMenu'), 0.5);
  }

  /**
   * 收尾：音效 → 关窗 → 回调。
   *
   * `close()` 走的是 `_parentState.closeSubState()`，它会把本状态 `destroy()` 掉，
   * 所以**回调必须先取到局部变量**，关窗之后只剩它能用。
   *
   * 回调直接同步调、不挂 `FlxTimer`：项目里好几处会 `FlxTimer.globalManager.clear()`
   * （Freeplay 退场、主菜单返回），排进全局计时器队列的回调可能永远不执行 ——
   * 表现是「点了确定，弹窗关了，但什么都没发生」。
   */
  function finish(action:FlatDialogAction, sound:String, volume:Float):Void
  {
    final callback:Null<Void->Void> = action.callback;

    FunkinSound.playOnce(sound, volume);
    HapticUtil.vibrate(0, 0.02, 0.4);

    close();

    if (callback != null) callback();
  }

  // ------------------------------------------------------------------
  // 建控件的零件（子类也用这几个）
  // ------------------------------------------------------------------

  /**
   * 一段文字。`fieldWidth` 传 0 表示不换行、宽度随内容。
   *
   * 字体统一走 `Paths.UI_FONT_PATH`（MiSans），和 HaxeUI 那边的 `FlatUI.FONT` 是同一个文件。
   */
  function makeText(size:Int, color:Int, fieldWidth:Float = 0):FlxText
  {
    final text:FlxText = new FlxText(0, 0, fieldWidth, '', size);
    text.font = Paths.UI_FONT_PATH;
    text.color = color;
    text.active = false;
    text.scrollFactor.set(0, 0);
    return text;
  }

  /** 一块纯色圆角底（子类做按钮/滑块底座用）。 */
  function makePlate(width:Int, height:Int, radius:Int, color:Int):FlxSprite
  {
    final plate:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getFill(width, height, radius, color));
    plate.scrollFactor.set(0, 0);
    plate.active = false;
    return plate;
  }

  /** 弹窗相机：子类做触摸判定时必须用它，不能传 `FlxG.camera`。 */
  function dialogCamera():FlxCamera
  {
    return popupCam;
  }

  // ------------------------------------------------------------------
  // 颜色工具
  // ------------------------------------------------------------------

  /** `FlatUI` 的配色是 `0xRRGGBB`（没有 alpha），直接给位图会变成全透明。 */
  static inline function opaque(color:Int):Int
  {
    return 0xFF000000 | (color & 0xFFFFFF);
  }

  static function edgeColor():Int
  {
    return FlatTheme.isDark ? 0x24FFFFFF : 0x14000000;
  }

  /** 两色按比例混合（`ratio` = 0 取 a，1 取 b）。 */
  static function mix(a:Int, b:Int, ratio:Float):Int
  {
    final r:Int = Std.int(((a >> 16) & 0xFF) * (1 - ratio) + ((b >> 16) & 0xFF) * ratio);
    final g:Int = Std.int(((a >> 8) & 0xFF) * (1 - ratio) + ((b >> 8) & 0xFF) * ratio);
    final bl:Int = Std.int((a & 0xFF) * (1 - ratio) + (b & 0xFF) * ratio);
    return (r << 16) | (g << 8) | bl;
  }
}
