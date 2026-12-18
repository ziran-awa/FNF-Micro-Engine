package funkin.ui.options;

#if (mobile || virtual_controls)
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import flixel.util.FlxTimer;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Matrix;
import funkin.Preferences;
import funkin.input.Cursor;
import funkin.mobile.input.VirtualKeys;
import funkin.mobile.ui.FunkinHitbox;
import funkin.mobile.ui.FunkinHitbox.FunkinHitboxControlSchemes;
import funkin.mobile.ui.VirtualCustomButtons;
import funkin.play.notes.NoteDirection;
import funkin.save.Save.SaveDataMobileCustomButton;
import funkin.ui.MusicBeatSubState;

/**
 * 自定义触屏按键的编辑界面。
 *
 * ## 为什么是 `FlxSubState` 而不是独立 State
 *
 * 入口在设置页里，而设置页是 HaxeUI 的 `FlatUIState`。从 HaxeUI 页面 `switchState()` 到一个
 * 纯 flixel 的 State，两端对鼠标/触摸的判定各有各的一套（HaxeUI 那侧还会在切换时补一次
 * MOUSE_UP/MOUSE_MOVE），表现就是玩家看到的「点了没反应」「闪一下又回到设置页」。
 * 改成浮层就完全没有状态切换：父 State 还在，`close()` 回去即可，和同一页里的
 * 「拖动摆放」（`HitboxLayoutEditor`）走同一条路子。
 *
 * 打开时父 State 会把自己的 HaxeUI root 藏起来（`OptionsState.openCustomHitboxEditor`），
 * 免得它盖在浮层底下继续吃点击。
 *
 * ## 界面
 *
 * ```
 * ┌──────────────────────────────────────────────┐
 * │ 自定义按键                                   │  标题
 * │ 第 1/4 个 · 左 · 位置 8%, 72% · 大小 100%     │  当前选中
 * │                                              │
 * │        ( 左 )        ( 下 )                  │  预览：按游戏里的
 * │              ( 上 )        ( 右 )            │  圆心/半径 1:1 画出
 * │                                              │
 * ├──────────────────────────────────────────────┤
 * │ [上一个]  [下一个]  [− 缩小]  [+ 放大]        │
 * │ [改映射]  [+ 添加]  [删除]                    │
 * │ [恢复默认]              [返回设置]            │
 * └──────────────────────────────────────────────┘
 * ```
 *
 * 预览用的圆心与半径直接调 `FunkinHitbox.customButtonRadius()`，和游戏里点击判定完全同一份
 * 算法，所以「编辑时看到的位置」就是「游戏里按下去的位置」。手指按住任意一个圆即可拖动。
 */
class CustomControlsSubState extends MusicBeatSubState
{
  // ---- 模式 ----
  static inline final MODE_LAYOUT:Int = 0;
  static inline final MODE_MAP:Int = 1;

  // ---- 尺寸 ----
  static inline final PAD:Float = 16;
  static inline final TOOL_H:Float = 46;
  static inline final TOOL_GAP:Float = 8;
  static inline final TITLE_H:Float = 52;
  /// 底部四排工具栏占掉的高度（第 4 排是位置微调）。
  static inline final BOTTOM_H:Float = 230;
  static inline final MAP_CELL_H:Float = 40;
  static inline final MAP_COLUMNS:Int = 8;

  // ---- 配色 ----
  /// 整页背景：接近游戏深色基调。
  static inline final COLOR_BG:FlxColor = 0xFF15151C;
  /// 工具栏普通按钮（圆角矩形）。
  static inline final COLOR_TOOL:FlxColor = 0xFF2B2B36;
  /// 强调色：与游戏里键盘虚拟键的紫色一致（见 `VirtualKeys.KEY_COLOR`）。
  static inline final COLOR_ACCENT:FlxColor = 0xFF8A7BFF;
  /// 危险操作（重置确认）色。
  static inline final COLOR_DANGER:FlxColor = 0xFF9E3348;
  /// 选中键外圈高亮（暖黄，和紫色强调、彩色键都分得开）。
  static inline final COLOR_SELECTED:FlxColor = 0xFFFFE066;
  /// 半透明圆角「控制面板」卡片（叠在背景上的一层薄光）。
  static inline final COLOR_PANEL:FlxColor = 0x22FFFFFF;
  /// 细高光 / 分隔线用的半透明白。
  static inline final COLOR_HAIRLINE:FlxColor = 0x33FFFFFF;
  static inline final COLOR_TEXT:FlxColor = 0xFFF2F2F7;
  static inline final COLOR_TEXT_DIM:FlxColor = 0xFFA8A8B8;

  /// 实际逻辑分辨率。安卓上 `FullScreenScaleMode` 会把宽高改掉，所以每次进来都重读。
  var vw:Float = 1280;
  var vh:Float = 720;

  var mode:Int = MODE_LAYOUT;
  /// 当前选中的键（下标与 `Preferences.getCustomButtons()` 一致）。
  var selected:Int = 0;

  // ---- 显示对象 ----
  /// 预览区里每个键的圆。
  var keySprites:Array<FlxSprite> = [];
  /// 每个圆下方的文字（引用，销毁由 `clearUi()` 统一负责）。
  var keyLabels:Array<FlxText> = [];
  /// 工具栏/映射面板的所有精灵与文字。
  var uiSprites:Array<FlxSprite> = [];
  /// 可点击区域（纯数据，跟绘制分开，命中判定不受绘制顺序影响）。
  var taps:Array<TapTarget> = [];

  var hint:Null<FlxText> = null;
  var subtitle:Null<FlxText> = null;
  /// 背景/标题/提示行单独一组：换页重画（`rebuild`）不能把它们一起销毁。
  var backdropSprites:Array<FlxSprite> = [];

  // ---- 拖动 ----
  var dragging:Bool = false;
  var dragOffsetX:Float = 0;
  var dragOffsetY:Float = 0;

  // ---- 状态 ----
  var resetArmed:Bool = false;
  var stateAlive:Bool = true;
  /**
   * 打开后的输入闸门。
   *
   * 浮层是在玩家点着按钮的时候弹出来的，那一下的 `pressed` 会跟着跨进来。不等到松手就处理
   * 点击，第一帧可能直接命中「返回设置」（或者马上开始拖某个键），玩家看到的就是
   * 「刚打开就自己关了」。
   */
  var awaitingRelease:Bool = true;
  /// 闸门计时：一旦 `pressed` 卡在 true（部分平台触摸上报异常），0.5s 后强制放行，不永远锁死输入。
  var gateTimer:Float = 0;
  /// 临时提示的计时器（「已达上限」之类），2 秒后自动回到常规信息行。
  var flashTimer:Null<FlxTimer> = null;

  /// 专用相机：整页成员都画在这台上，不再依赖会被 `FlxG.cameras.reset()` 顶掉的全局默认相机。
  /// 主菜单用 `FlxG.cameras.reset('mainMenu')`，而 `FullScreenScaleMode` 又会在缩放/旋转时再
  /// reset 一次（`source/funkin/ui/FullScreenScaleMode.hx:181`），把默认相机整个换掉甚至销毁。
  /// substate 里 `cameras=null` 的成员跟着 `FlxCamera._defaultCameras` 走，一旦被顶掉就整页画
  /// 不出来（表现成「构建成功、却什么都没有」）。自己开一台相机最稳。
  var cam:Null<funkin.graphics.FunkinCamera> = null;

  public function new()
  {
    super();
  }

  // 一次性诊断：确认 substate 到底有没有被画、画的时候 members 与相机情况。
  // 若日志里出现这一行但界面仍空白，说明「画了但相机/坐标不对」；若不出现，说明 draw 根本没被调用。
  var drawTraced:Bool = false;

  override function draw():Void
  {
    super.draw();

    if (!drawTraced)
    {
      drawTraced = true;
      final first:Null<flixel.FlxBasic> = members.length > 0 ? members[0] : null;
      final info:String = if (first != null) 'first.exists=' + first.exists + ' first.visible=' + first.visible else 'no-members';
      final camInfo:String = if (cam != null) Std.int(cam.width) + 'x' + Std.int(cam.height) + ' zoom=' + cam.zoom else 'none';
      trace('[CustomControlsSubState] draw 成员数=' + members.length + ' 相机=' + camInfo + ' | ' + info);
    }
  }

  /**
   * 所有加入的显示对象都强制绑到本页专属相机 `cam`：这样「渲染用的相机」和「输入命中用的相机」
   * 是同一台，坐标绝不会偏移（过去用 `viewX/viewY` 依赖全局默认相机，自定相机后它对不上，
   * 表现成「鼠标看得见按钮却点不到」）。
   */
  override function add(basic:flixel.FlxBasic):flixel.FlxBasic
  {
    if (cam != null)
    {
      final camRef:flixel.FlxCamera = cam;
      basic.cameras = [camRef];
    }
    return super.add(basic);
  }

  // ========================================================================
  // 生命周期
  // ========================================================================

  override function create():Void
  {
    // 整个构建过程包在 try 里：宁可画一行错误信息，也不要让 FlxGame 的主循环
    // 在 create() 里抛出去（那样表现成「点了没反应 + 整个游戏卡住」，最难查）。
    // 注意 `super.create()` 也包进来——`MusicBeatSubState.create()` 里会建水印文字，
    // 若它抛异常（在原本的 try 之外）会让整个 SubState 半初始化、只剩背景。
    try
    {
      super.create();

      // 本页不需要左下角调试水印（MusicBeatSubState 会自动建），藏掉免得压住底部工具栏。
      if (leftWatermarkText != null) leftWatermarkText.visible = false;
      if (rightWatermarkText != null) rightWatermarkText.visible = false;

      // 专用相机：见上方 `cam` 字段注释。`FlxG.cameras.reset()`（主菜单 + FullScreenScaleMode）
      // 会在 substate 生命周期里把默认相机换掉，用全局默认相机会整页画不出来。
      // 用 `add(cam, false)` —— 不进 `defaults`，避免主菜单也被绑到这台相机上重复绘制；
      // 本页成员靠 `this.cameras = [cam]` 显式绑定，不受全局默认相机影响。
      cam = new funkin.graphics.FunkinCamera('customKeysCam');
      cam.bgColor = FlxColor.TRANSPARENT;
      FlxG.cameras.add(cam, false);
      this.cameras = [cam];

      vw = FlxG.width > 0 ? FlxG.width : 1280;
      vh = FlxG.height > 0 ? FlxG.height : 720;

      Cursor.show();

      // 进到这里说明玩家就是要用自定义方案，顺手锁定，免得改完按键游戏里还在跑别的方案。
      // 但 Hitbox 模式是另一套四块大区域：玩家已经选了它时别改掉，否则切过去之后
      // 随手点一次「虚拟按键」又被悄悄改回自定义按键（下一个按钮可来回切）。
      final scheme:String = Preferences.controlsScheme;
      if (scheme != FunkinHitboxControlSchemes.Custom && scheme != FunkinHitboxControlSchemes.Hitbox)
      {
        Preferences.controlsScheme = FunkinHitboxControlSchemes.Custom;
      }

      // 第一次进来把默认布局落盘，否则「添加」会凭空多出一整套默认键。
      Preferences.ensureCustomButtons();

      // 编辑期间摘掉「全局」自定义按键浮层（VirtualCustomButtons）：它挂在父 State 上，
      // 编辑器全屏盖住后看不见，但万一父 State 还在更新就会在底下吃触摸。
      VirtualCustomButtons.setEditingMode(true);

      selected = clampIndex(selected, Preferences.getCustomButtons().length);

      buildBackdrop();
      rebuild();

      // 进场淡入：避免面板「啪」地弹出，和全局 FADE 转场风格统一。
      if (cam != null) cam.fade(FlxColor.BLACK, 0.35, true);

      // 诊断：create 完整跑完时打一行，包含坐标与 sprite 计数。
      // 若日志里出现这一行但界面仍「只剩背景」，说明 UI 建出来了却没渲染（相机/坐标问题）；
      // 若不出现，说明 create 中途崩了（看上面的「构建失败」/「buildKeys 失败」trace）。
      trace('[CustomControlsSubState] 构建完成 vw=' + vw + ' vh=' + vh
        + ' keySprites=' + keySprites.length + ' uiSprites=' + uiSprites.length
        + ' cameras=' + FlxG.cameras.list.length);

      // 安卓上旋转屏幕 / 刘海屏重算会让 `FlxG.width/height` 变掉，而这一页所有坐标
      // 都是按 `vw/vh` 推出来的 —— 不重建就会整体错位（按键跑到屏幕外、工具栏偏一半）。
      FlxG.signals.gameResized.add(onGameResized);
    }
    catch (e:Dynamic)
    {
      trace('[CustomControlsSubState] 构建失败: ' + Std.string(e));
      showFatal(Std.string(e));
    }
  }

  /// 关闭后通知调用方（设置页据此把 UI 放回来并重建那一行）。
  public var onClosed:Null<Void->Void> = null;

  /**
   * 右下角「返回」按钮的文案。从主菜单进来时是「返回主菜单」，从设置页进来时是「返回设置」——
   * 浮层 `close()` 之后都会回到直接父 State，所以文案要跟着入口走，别写死。
   */
  public var returnLabel:String = '返回设置';

  override function destroy():Void
  {
    stateAlive = false;

    FlxG.signals.gameResized.remove(onGameResized);

    // 编辑结束：按最新布局重建「全局」自定义按键浮层（scope 改动 / 位置改动立即生效）。
    VirtualCustomButtons.setEditingMode(false);

    if (cam != null)
    {
      FlxG.cameras.remove(cam);
      cam = null;
    }

    final callback:Null<Void->Void> = onClosed;
    onClosed = null;

    if (flashTimer != null)
    {
      flashTimer.cancel();
      flashTimer = null;
    }

    // 键映射成键盘键时走的是 `VirtualKeys.press/release`（合成的真实按键事件），
    // 如果玩家按着键就退回设置页，那个键会一直处在「按下」状态。
    VirtualKeys.releaseAll();
    super.destroy();

    if (callback != null) callback();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      if (mode == MODE_MAP)
      {
        mode = MODE_LAYOUT;
        rebuild();
      }
      else
      {
        exitToOptions();
      }
      return;
    }

    // 坐标统一用「相对本页相机 `cam` 的世界坐标」：`getWorldPosition(cam)` 会把屏幕坐标
    // 按相机变换换算好，渲染与命中用的是同一台相机，绝不会偏移——过去用 `viewX/viewY`
    // 依赖全局默认相机，自定相机后它对不上，表现成「鼠标看得见按钮却点不到」。
    var pointerX:Float = FlxG.mouse.x;
    var pointerY:Float = FlxG.mouse.y;
    var pressed:Bool = FlxG.mouse.pressed;
    var justPressed:Bool = FlxG.mouse.justPressed;
    var justReleased:Bool = FlxG.mouse.justReleased;

    if (cam != null)
    {
      final mp:flixel.math.FlxPoint = FlxG.mouse.getWorldPosition(cam);
      pointerX = mp.x;
      pointerY = mp.y;
    }

    // 手机上 `FlxG.mouse` 在部分平台拿不到触摸事件，优先读第一根手指。
    if (FlxG.touches.list.length > 0)
    {
      final touch:flixel.input.touch.FlxTouch = FlxG.touches.list[0];
      pointerX = touch.x;
      pointerY = touch.y;
      pressed = touch.pressed;
      justPressed = touch.justPressed;
      justReleased = touch.justReleased;

      if (cam != null)
      {
        final tp:flixel.math.FlxPoint = touch.getWorldPosition(cam);
        pointerX = tp.x;
        pointerY = tp.y;
      }
    }

    // 键盘兜底：鼠标/触摸失效时，方向键切键 + 上下缩放，保证「控件」一定可用。
    // 按住 Shift 方向键变成位置微调（一格 1%，与第 4 排微调按钮同一步长）。
    if (FlxG.keys.justPressed.LEFT)
    {
      if (FlxG.keys.pressed.SHIFT) nudgeSelected(-0.01, 0); else selectRelative(-1);
      return;
    }
    if (FlxG.keys.justPressed.RIGHT)
    {
      if (FlxG.keys.pressed.SHIFT) nudgeSelected(0.01, 0); else selectRelative(1);
      return;
    }
    if (FlxG.keys.justPressed.UP)
    {
      if (FlxG.keys.pressed.SHIFT) nudgeSelected(0, -0.01); else scaleSelected(0.1);
      return;
    }
    if (FlxG.keys.justPressed.DOWN)
    {
      if (FlxG.keys.pressed.SHIFT) nudgeSelected(0, 0.01); else scaleSelected(-0.1);
      return;
    }

    // 刚打开时玩家的手指/鼠标多半还按着（就是刚才点「虚拟按键」的那一下），
    // 而这一下会跨过浮层的边界继续被这一帧当成 `justPressed` —— 于是可能直接命中底部的
    // 「返回设置」，表现成「页面一闪就回去」。先等到一次真正的松手再开始接受输入；
    // 同时加 0.5s 兜底：万一 `pressed` 卡在 true，也不至于永远锁死输入。
    if (awaitingRelease)
    {
      gateTimer += elapsed;
      if (!pressed || gateTimer > 0.5)
      {
        awaitingRelease = false;
        gateTimer = 0;
      }
      return;
    }

    // ---- 按下：先判工具栏，再判按键 ----
    if (justPressed)
    {
      for (tap in taps)
      {
        if (tap.contains(pointerX, pointerY))
        {
          tap.action();
          return;
        }
      }

      if (mode == MODE_LAYOUT)
      {
        final hit:Int = keyAt(pointerX, pointerY);
        if (hit >= 0)
        {
          selected = hit;
          dragging = true;

          // 记住抓手位置：拖动时圆心跟着手指走，而不是让圆心瞬间跳到手指底下。
          final entry:SaveDataMobileCustomButton = Preferences.getCustomButtons()[hit];
          dragOffsetX = entry.x * vw - pointerX;
          dragOffsetY = entry.y * vh - pointerY;

          rebuild();
        }
      }
      return;
    }

    // ---- 松手：落盘 ----
    if (justReleased)
    {
      if (dragging)
      {
        dragging = false;
        Preferences.saveCustomButtons(Preferences.getCustomButtons(), true);
      }
      return;
    }

    // ---- 拖动中 ----
    if (dragging && pressed && mode == MODE_LAYOUT)
    {
      final normalizedX:Float = FlxMath.bound((pointerX + dragOffsetX) / vw, 0, 1);
      final normalizedY:Float = FlxMath.bound((pointerY + dragOffsetY) / vh, 0, 1);

      // 拖动时只更新内存（flush = false）：每帧 `Save.system.flush()` 是同步写文件，
      // 手指划一下能写几十次，安卓上直接卡成幻灯片。
      Preferences.updateCustomButton(selected, null, normalizedX, normalizedY, null, false);
      moveKeySprite(selected, normalizedX, normalizedY);
      refreshHint();
    }
  }

  // ========================================================================
  // 构建
  // ========================================================================

  function buildBackdrop():Void
  {
    final background:FlxSprite = new FlxSprite(0, 0).makeGraphic(Std.int(vw), Std.int(vh), COLOR_BG);
    background.scrollFactor.set();
    add(background);
    backdropSprites.push(background);

    subtitle = new FlxText(PAD, 10, vw - PAD * 2, '自定义按键', 28);
    subtitle.setFormat(funkin.Paths.uiFont(), 28, COLOR_TEXT, flixel.text.FlxTextAlign.CENTER);
    subtitle.scrollFactor.set();
    add(subtitle);
    backdropSprites.push(subtitle);

    hint = new FlxText(PAD, TITLE_H - 8, vw - PAD * 2, '', 16);
    hint.setFormat(funkin.Paths.uiFont(), 16, COLOR_TEXT_DIM, flixel.text.FlxTextAlign.CENTER);
    hint.scrollFactor.set();
    add(hint);
    backdropSprites.push(hint);

    // 标题下的细分隔线，把「标题区」和「预览区」在视觉上分开，和游戏其它面板的留白一致。
    final sep:FlxSprite = new FlxSprite(PAD, 64).makeGraphic(Std.int(vw - PAD * 2), 2, COLOR_HAIRLINE);
    sep.scrollFactor.set();
    add(sep);
    backdropSprites.push(sep);
  }

  /**
   * 生成一个和游戏里虚拟按键**一模一样**的圆形贴图：先填底色，再用「提亮一档」的颜色描一圈边。
   *
   * 直接复刻 `funkin.mobile.ui.FunkinHitbox.createHintCircleGraphic` 的算法，这样编辑器里
   * 看到的圆 = 游戏里按下去的圆（同样的圆心、半径、配色），不会「编辑器里一个样、游戏里另一个样」。
   *
   * @param radius 按键半径（用的是 `FunkinHitbox.customButtonRadius` 的同一份值）。
   * @param baseColor 按键底色（`VirtualKeys.colorOf` 取来的方向色 / 键盘紫色）。
   */
  function makeKeyGraphic(radius:Float, baseColor:FlxColor):FlxGraphic
  {
    var brightColor:FlxColor = baseColor;
    brightColor.brightness += 0.6;

    if (baseColor.brightness >= 0.75) baseColor.alphaFloat -= baseColor.brightness * 0.35;

    final outline:Int = Std.int(Math.max(3, radius * 0.09));

    final shape:Shape = new Shape();
    shape.graphics.beginFill(baseColor.rgb, baseColor.alphaFloat);
    shape.graphics.lineStyle(outline, brightColor.rgb, brightColor.alpha);
    shape.graphics.drawCircle(radius, radius, radius);
    shape.graphics.endFill();

    final matrix:Matrix = new Matrix();
    matrix.translate(outline, outline);

    final graphicData:BitmapData = new BitmapData(Math.floor((radius + outline) * 2), Math.floor((radius + outline) * 2), true, 0);
    graphicData.draw(shape, matrix, true);
    return FlxGraphic.fromBitmapData(graphicData, false, null, false);
  }

  /**
   * 分辨率变了：`vw/vh` 重取，整页连背景一起重画。
   *
   * 只重建按键和工具栏是不够的 —— 背景板是按 `vw × vh` 画的，标题行宽度也是按 `vw` 算的，
   * 不一起换会留下一条没铺到的黑边和一行错位的文字。
   */
  function onGameResized(width:Int, height:Int):Void
  {
    if (!stateAlive || width <= 0 || height <= 0) return;
    if (Math.abs(width - vw) < 1 && Math.abs(height - vh) < 1) return;

    // 桌面端窗口缩放时 `FullScreenScaleMode` 会 `FlxG.cameras.reset()`，把我们这台专用相机也销毁了，
    // 这里兜底重建并重新绑定，否则缩放后整页又会变空白。
    if (cam == null || !FlxG.cameras.list.contains(cam))
    {
      cam = new funkin.graphics.FunkinCamera('customKeysCam');
      cam.bgColor = FlxColor.TRANSPARENT;
      FlxG.cameras.add(cam, false);
      this.cameras = [cam];

      // 已存在的显示对象（含 MusicBeatSubState 建的水印）重新绑到新相机，否则会停在旧相机上不渲染。
      for (member in members)
      {
        if (member != null) member.cameras = [cam];
      }
    }

    vw = width;
    vh = height;

    // 尺寸一变，手指的落点就和之前记住的拖动偏移对不上了，直接结束这次拖动。
    dragging = false;

    clearKeys();
    clearUi();
    clearBackdrop();

    buildBackdrop();
    rebuild();
  }

  /**
   * 整页重画：预览区 + 工具栏（或映射面板）。
   *
   * 全量重画而不是局部更新，是因为这一页的控件数量最多也就十几个，
   * 而局部更新要维护「哪几个精灵对应哪个键、哪个按钮现在是选中态」的一堆映射，
   * 反而更容易出错。
   */
  function rebuild():Void
  {
    clearKeys();
    clearUi();

    if (mode == MODE_MAP)
    {
      buildMapPanel();
      refreshHint();
      return;
    }

    // 分块容错：buildKeys（预览圆 + 标签）和 buildTools（工具栏）互不影响，
    // 任一处抛异常都不要连累另一处 —— 否则会退化成「只有背景、什么按钮都没有」。
    try
    {
      buildKeys();
    }
    catch (ek:Dynamic)
    {
      trace('[CustomControlsSubState] buildKeys 失败: ' + Std.string(ek));
    }

    try
    {
      buildTools();
    }
    catch (et:Dynamic)
    {
      trace('[CustomControlsSubState] buildTools 失败: ' + Std.string(et));
    }

    refreshHint();
  }

  function buildKeys():Void
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();

    for (index in 0...buttons.length)
    {
      final rawEntry:Null<SaveDataMobileCustomButton> = buttons[index];
      if (rawEntry == null) continue;
      final entry:SaveDataMobileCustomButton = rawEntry;
      // 存档里某个键缺字段（老档 / mod 注入）在 release 下直接裸崩，这里全部兜底成默认值。
      final map:String = entry.map ?? 'note:left';
      final size:Float = entry.size ?? 1.0;
      final kx:Float = entry.x ?? 0.5;
      final ky:Float = entry.y ?? 0.5;
      final radius:Float = FunkinHitbox.customButtonRadius(size);
      final color:FlxColor = VirtualKeys.colorOf(map);
      final centerX:Float = kx * vw;
      final centerY:Float = ky * vh;
      final isSelected:Bool = (index == selected);

      // 选中：在键外面套一圈高亮环（透明填充 + 描边，不是实心圆），和下面按键的实心圆分层，
      // 看着像「这个被选中了」而不是「多画了一个色块」。
      if (isSelected)
      {
        final ringR:Float = radius + 5;
        final ring:FlxSprite = new FlxSprite(centerX - ringR, centerY - ringR);
        ring.makeGraphic(Std.int(ringR * 2) + 2, Std.int(ringR * 2) + 2, 0x00000000);
        FlxSpriteUtil.drawCircle(ring, ring.width * 0.5, ring.height * 0.5, ringR - 1, FlxColor.TRANSPARENT,
          {thickness: 3, color: COLOR_SELECTED});
        ring.scrollFactor.set();
        add(ring);
        uiSprites.push(ring);
      }

      // 按键本体：和游戏里虚拟按键同款（圆形填充 + 提亮描边），所见即所得。
      final graphic:FlxGraphic = makeKeyGraphic(radius, color);
      final circle:FlxSprite = new FlxSprite(centerX - graphic.width * 0.5, centerY - graphic.height * 0.5);
      circle.loadGraphic(graphic);
      circle.scrollFactor.set();
      add(circle);
      keySprites.push(circle);

      // 标签：白色字 + 半透明黑描边，保证在青/绿/粉/红各色键上都看得清（游戏 UI 通用做法）。
      final fontSize:Int = Std.int(FlxMath.bound(radius * 0.55, 12, 20));
      final label:FlxText = new FlxText(centerX - radius, centerY - fontSize * 0.5, radius * 2, VirtualKeys.describe(map), fontSize);
      label.setFormat(funkin.Paths.uiFont(), fontSize, COLOR_TEXT, flixel.text.FlxTextAlign.CENTER);
      label.setBorderStyle(FlxTextBorderStyle.OUTLINE, 0x80000000, 2);
      label.scrollFactor.set();
      add(label);
      keyLabels.push(label);
      uiSprites.push(label);
    }
  }

  function buildTools():Void
  {
    // 底部「控制面板」卡片：半透明圆角，把三排工具归到一块，和游戏里其它面板（设置、详情）的
    // 圆角卡片视觉一致，而不是三个孤零零的方块飘在屏幕底下。
    final cardY:Float = vh - BOTTOM_H;
    final cardW:Float = vw - PAD * 2;
    final cardH:Float = BOTTOM_H - PAD;
    final card:FlxSprite = new FlxSprite(Math.round(PAD), Math.round(cardY)).makeGraphic(Std.int(cardW), Std.int(cardH), 0x00000000);
    FlxSpriteUtil.drawRoundRect(card, 0, 0, cardW, cardH, 18, 18, COLOR_PANEL);
    FlxSpriteUtil.drawRoundRect(card, 0, 0, cardW, cardH, 18, 18, FlxColor.TRANSPARENT, {thickness: 1.5, color: COLOR_HAIRLINE});
    card.scrollFactor.set();
    add(card);
    uiSprites.push(card);

    final top:Float = vh - BOTTOM_H + 14;

    addToolRow(top, [
      {text: '▲ 上一个', accent: false, action: () -> selectRelative(-1)},
      {text: '▼ 下一个', accent: false, action: () -> selectRelative(1)},
      {text: '− 缩小', accent: false, action: () -> scaleSelected(-0.1)},
      {text: '+ 放大', accent: false, action: () -> scaleSelected(0.1)}
    ]);

    addToolRow(top + TOOL_H + TOOL_GAP, [
      {text: '改映射', accent: true, action: onMapPressed},
      {text: '+ 添加', accent: false, action: onAddPressed},
      {text: '删除', accent: false, action: onDeletePressed},
      {text: isHitboxMode() ? '切回自定义' : 'Hitbox 模式', accent: isHitboxMode(), action: onToggleHitboxMode}
    ]);

    addToolRow(top + (TOOL_H + TOOL_GAP) * 2, [
      {text: scopeButtonLabel(), accent: isScopeGlobal(), action: onToggleScope},
      {text: '重置此键', accent: false, action: onResetSinglePressed},
      {text: resetArmed ? '再点一次确认重置' : '恢复默认按键', accent: resetArmed, action: onResetPressed},
      {text: returnLabel, accent: true, action: exitToOptions}
    ]);

    // 第 4 排：位置微调。拖拽在大屏上很顺手，但手机小屏上圆键一旦被手指挡住，
    // 每次挪动都是「凭手感」—— 一格 1% 的按钮能精修到贴边。
    addToolRow(top + (TOOL_H + TOOL_GAP) * 3, [
      {text: '← 左移', accent: false, action: () -> nudgeSelected(-0.01, 0)},
      {text: '↑ 上移', accent: false, action: () -> nudgeSelected(0, -0.01)},
      {text: '↓ 下移', accent: false, action: () -> nudgeSelected(0, 0.01)},
      {text: '→ 右移', accent: false, action: () -> nudgeSelected(0.01, 0)}
    ]);
  }

  /**
   * 映射面板：4 个方向 + `VirtualKeys.keyChoices()` 的全部键盘键，点一下就写回。
   *
   * 不做「点屏幕上的键盘图」那套，是因为手机上没有物理键盘可点 —— 这里要的是
   * 「把这个虚拟键映射成哪个键」的枚举，格子列表比缩小版键盘直观。
   */
  function buildMapPanel():Void
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    final currentMap:String = buttons.length == 0 ? '' : buttons[clampIndex(selected, buttons.length)].map;

    final candidates:Array<{label:String, map:String}> = [];
    for (direction in [NoteDirection.LEFT, NoteDirection.DOWN, NoteDirection.UP, NoteDirection.RIGHT])
    {
      final map:String = VirtualKeys.noteMap(direction);
      candidates.push({label: VirtualKeys.describe(map), map: map});
    }
    for (key in VirtualKeys.keyChoices())
    {
      final map:String = VirtualKeys.keyMap(key);
      candidates.push({label: VirtualKeys.keyLabel(key), map: map});
    }

    final gap:Float = 6;
    final top:Float = TITLE_H + 22;
    final bottom:Float = vh - BOTTOM_H + 4;
    final cellWidth:Float = (vw - PAD * 2 - gap * (MAP_COLUMNS - 1)) / MAP_COLUMNS;

    for (index in 0...candidates.length)
    {
      final column:Int = index % MAP_COLUMNS;
      final row:Int = Std.int(index / MAP_COLUMNS);
      final x:Float = PAD + column * (cellWidth + gap);
      final y:Float = top + row * (MAP_CELL_H + gap);

      // 放不下的行直接不画（屏幕矮的时候宁少几个键，也不要叠在一起）。
      if (y + MAP_CELL_H > bottom) break;

      final candidate = candidates[index];
      final isActive:Bool = (candidate.map == currentMap);
      addTool(x, y, cellWidth, MAP_CELL_H, candidate.label, () -> applyMap(candidate.map), isActive);
    }

    addTool(PAD, bottom - MAP_CELL_H, vw - PAD * 2, MAP_CELL_H, '取消', function()
    {
      mode = MODE_LAYOUT;
      rebuild();
    }, false);
  }

  function addToolRow(y:Float, specs:Array<{text:String, accent:Bool, action:Void->Void}>):Void
  {
    if (specs.length == 0) return;

    final gap:Float = TOOL_GAP;
    final width:Float = (vw - PAD * 2 - gap * (specs.length - 1)) / specs.length;

    for (index in 0...specs.length)
    {
      final spec = specs[index];
      addTool(PAD + index * (width + gap), y, width, TOOL_H, spec.text, spec.action, spec.accent);
    }
  }

  function addTool(x:Float, y:Float, width:Float, height:Float, text:String, action:Void->Void, accent:Bool):Void
  {
    // 圆角按钮：先填圆角矩形，再叠一圈细高光描边（左上更亮的那种「浮起来」质感），
    // 跟游戏里其它按钮、胶囊是同一套语言。方角矩形会显得很突兀。
    final background:FlxSprite = new FlxSprite(Math.round(x), Math.round(y)).makeGraphic(Std.int(width), Std.int(height), 0x00000000);
    final fill:FlxColor = accent ? COLOR_ACCENT : COLOR_TOOL;
    FlxSpriteUtil.drawRoundRect(background, 0, 0, width, height, 12, 12, fill);
    FlxSpriteUtil.drawRoundRect(background, 0, 0, width, height, 12, 12, FlxColor.TRANSPARENT, {thickness: 1.5, color: COLOR_HAIRLINE});
    background.scrollFactor.set();
    add(background);
    uiSprites.push(background);

    final fontSize:Int = height >= TOOL_H ? 20 : 17;
    final label:FlxText = new FlxText(Math.round(x), Math.round(y + (height - fontSize * 1.25) * 0.5), width, text, fontSize);
    label.setFormat(funkin.Paths.uiFont(), fontSize, COLOR_TEXT, flixel.text.FlxTextAlign.CENTER);
    label.scrollFactor.set();
    add(label);
    uiSprites.push(label);

    taps.push(new TapTarget(Math.round(x), Math.round(y), Std.int(width), Std.int(height), action));
  }

  // ========================================================================
  // 交互
  // ========================================================================

  /** 命中测试：取最靠上的那个键（后画的在上层，所以从后往前找）。 */
  function keyAt(px:Float, py:Float):Int
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();

    var index:Int = buttons.length - 1;
    while (index >= 0)
    {
      final entry:SaveDataMobileCustomButton = buttons[index];
      final radius:Float = FunkinHitbox.customButtonRadius(entry.size);
      final dx:Float = px - entry.x * vw;
      final dy:Float = py - entry.y * vh;
      if (dx * dx + dy * dy <= radius * radius) return index;
      index--;
    }

    return -1;
  }

  function moveKeySprite(index:Int, normalizedX:Float, normalizedY:Float):Void
  {
    if (index < 0 || index >= keySprites.length) return;

    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (index >= buttons.length) return;

    final radius:Float = FunkinHitbox.customButtonRadius(buttons[index].size);
    final centerX:Float = normalizedX * vw;
    final centerY:Float = normalizedY * vh;

    keySprites[index].setPosition(centerX - keySprites[index].width * 0.5, centerY - keySprites[index].height * 0.5);
    if (index < keyLabels.length) keyLabels[index].setPosition(centerX - radius, centerY - 11);
  }

  function selectRelative(delta:Int):Void
  {
    final count:Int = Preferences.getCustomButtons().length;
    if (count <= 0) return;

    selected = (selected + delta) % count;
    if (selected < 0) selected += count;
    rebuild();
  }

  function scaleSelected(delta:Float):Void
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (buttons.length == 0) return;

    final index:Int = clampIndex(selected, buttons.length);
    final current:Float = buttons[index].size;
    final next:Float = FlxMath.bound(current + delta, Preferences.CUSTOM_BUTTON_MIN_SIZE, Preferences.CUSTOM_BUTTON_MAX_SIZE);

    // 已经被 clamp 顶住了就别写盘，给一句话说明，玩家不会觉得按钮失灵。
    if (Math.abs(next - current) < 0.0001)
    {
      flashMessage(delta > 0 ? '已经放到最大了。' : '已经缩到最小了。');
      return;
    }

    Preferences.updateCustomButton(index, null, null, null, next, true);
    rebuild();
  }

  function onAddPressed():Void
  {
    final index:Int = Preferences.addCustomButton();
    if (index < 0)
    {
      flashMessage('最多只能有 ${Preferences.CUSTOM_BUTTON_MAX} 个按键，先删掉几个再加。');
      return;
    }

    // `addCustomButton()` 把新键固定放在 (0.5, 0.7)。连着加几个会完全叠在一起，
    // 玩家只会看到「多了一个数不清的圆」—— 按序号横向错开一点，让它一眼能分出来。
    final count:Int = Preferences.getCustomButtons().length;
    final stagger:Float = ((count - 1) % 5) * 0.1;
    Preferences.updateCustomButton(index, null, FlxMath.bound(0.25 + stagger, 0, 1), 0.7, null, true);

    selected = index;
    rebuild();
    flashMessage('已添加第 ${index + 1} 个按键，拖动它摆到顺手的位置。');
  }

  function onDeletePressed():Void
  {
    // 至少留一个：自定义方案下没键可按等于坏档。
    if (Preferences.getCustomButtons().length <= 1)
    {
      flashMessage('至少要保留一个按键，否则自定义方案下没有东西可按。');
      return;
    }

    Preferences.removeCustomButton(clampIndex(selected, Preferences.getCustomButtons().length));
    selected = clampIndex(selected, Preferences.getCustomButtons().length);
    rebuild();
  }

  /**
   * 把当前选中的键挪一点（一格 1%）。
   *
   * 位置写成归一化坐标并立即落盘 —— 微调是单次点击，不是每帧拖动，写盘不构成性能问题。
   */
  function nudgeSelected(dx:Float, dy:Float):Void
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (buttons.length == 0) return;

    final index:Int = clampIndex(selected, buttons.length);
    final entry:SaveDataMobileCustomButton = buttons[index];
    final nextX:Float = FlxMath.bound((entry.x ?? 0.5) + dx, 0, 1);
    final nextY:Float = FlxMath.bound((entry.y ?? 0.5) + dy, 0, 1);

    Preferences.updateCustomButton(index, null, nextX, nextY, null, true);
    moveKeySprite(index, nextX, nextY);
    refreshHint();
  }

  /**
   * 「重置此键」：把选中的这一个键放回默认布局里它映射对应的位置。
   *
   * 与「恢复默认按键」的区别：那个是整套布局推倒重来（确认后执行），这个只动当前键，
   * 玩家精修完其它键之后手滑挪歪了一个，不至于全部报废。
   */
  function onResetSinglePressed():Void
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (buttons.length == 0) return;

    final index:Int = clampIndex(selected, buttons.length);
    final entry:SaveDataMobileCustomButton = buttons[index];

    // 在默认布局里找同一个映射、且当前没被别的键占掉的槽位；都占满就放回中间的安全位。
    var spot:Null<{x:Float, y:Float}> = null;
    final used:Array<String> = [];
    for (b in buttons)
    {
      if (b != null && b.map == entry.map) used.push(Std.string(b.x) + ',' + Std.string(b.y));
    }
    for (def in Preferences.defaultCustomButtons())
    {
      if (def.map != entry.map) continue;
      var key:String = Std.string(def.x) + ',' + Std.string(def.y);
      if (used.indexOf(key) < 0)
      {
        spot = {x: def.x, y: def.y};
        break;
      }
    }
    if (spot == null) spot = {x: 0.5, y: 0.7};

    Preferences.updateCustomButton(index, null, spot.x, spot.y, 1.0, true);
    selected = index;
    rebuild();
    flashMessage('已把第 ${index + 1} 个键放回默认位置。');
  }

  function onResetPressed():Void
  {
    // 二次确认，防止手滑清掉整套布局。
    if (!resetArmed)
    {
      resetArmed = true;
      rebuild();
      FlxTimer.wait(2.5, () ->
      {
        if (!stateAlive || !resetArmed) return;
        resetArmed = false;
        rebuild();
      });
      return;
    }

    resetArmed = false;
    Preferences.resetCustomButtons();
    Preferences.ensureCustomButtons();
    selected = 0;
    rebuild();
  }

  function onMapPressed():Void
  {
    if (Preferences.getCustomButtons().length == 0) return;
    mode = MODE_MAP;
    rebuild();
  }

  /// 当前选中的键是不是「全局」范围（没有按键时按 false 处理）。
  function isScopeGlobal():Bool
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (buttons.length == 0) return false;
    return Preferences.normalizeCustomButtonScope(buttons[clampIndex(selected, buttons.length)].scope)
      == Preferences.CUSTOM_BUTTON_SCOPE_GLOBAL;
  }

  /// 「范围」按钮的文案：显示的是**当前**范围，点一下切到另一个。
  function scopeButtonLabel():String
  {
    return isScopeGlobal() ? '范围：全局' : '范围：仅游戏内';
  }

  /**
   * 切换当前选中键的显示范围。
   *
   * 「仅游戏内」= 只在进歌后的游玩界面显示（由 FunkinHitbox 渲染，历史行为）；
   * 「全局」= 除游戏内以外的所有界面（主菜单、Freeplay、设置……由 VirtualCustomButtons
   * 浮层渲染）。退出本编辑器时浮层会按新范围重建，立刻能看到效果。
   */
  function onToggleScope():Void
  {
    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (buttons.length == 0) return;

    final index:Int = clampIndex(selected, buttons.length);
    final toGlobal:Bool = Preferences.normalizeCustomButtonScope(buttons[index].scope)
      != Preferences.CUSTOM_BUTTON_SCOPE_GLOBAL;

    Preferences.updateCustomButton(index, null, null, null, null, true,
      toGlobal ? Preferences.CUSTOM_BUTTON_SCOPE_GLOBAL : Preferences.CUSTOM_BUTTON_SCOPE_GAME);

    rebuild();
    flashMessage(toGlobal
      ? '已设为全局按键：除游戏内以外的所有界面都会显示。'
      : '已设为仅游戏内：只在进歌后的游玩界面显示。');
  }

  function isHitboxMode():Bool
  {
    return Preferences.controlsScheme == FunkinHitboxControlSchemes.Hitbox;
  }

  /**
   * 虚拟按键编辑器里的 hitbox 模式开关。
   *
   * Hitbox 模式用四块贴边大判定区 + 四个方向键键帽（`FunkinHitboxControlSchemes.Hitbox`），
   * 和这里编辑的圆形自定义按键是两套东西；切过去之后本页编辑的布局不会生效，
   * 所以按钮和提示文字都要把当前模式说清楚，免得玩家以为「改了没反应」。
   */
  function onToggleHitboxMode():Void
  {
    final toHitbox:Bool = !isHitboxMode();
    Preferences.controlsScheme = toHitbox ? FunkinHitboxControlSchemes.Hitbox : FunkinHitboxControlSchemes.Custom;
    Preferences.ensureCustomButtons();

    mode = MODE_LAYOUT;
    rebuild();
    flashMessage(toHitbox
      ? '已切到 Hitbox 模式：四块大判定区 + 四个方向键键帽（下一首歌生效）'
      : '已切回自定义按键（下一首歌生效）');
  }

  function applyMap(map:String):Void
  {
    if (Preferences.getCustomButtons().length == 0) return;

    Preferences.updateCustomButton(selected, map, null, null, null, true);
    mode = MODE_LAYOUT;
    rebuild();
  }

  function exitToOptions():Void
  {
    if (dragging)
    {
      dragging = false;
      Preferences.saveCustomButtons(Preferences.getCustomButtons(), true);
    }

    VirtualKeys.releaseAll();

    // 退场淡出后再关浮层，和进场淡入成对；相机为 null（极端情况）时直接关。
    if (cam != null)
    {
      cam.fade(FlxColor.BLACK, 0.25, false, function()
      {
        close();
      });
    }
    else
    {
      close();
    }
  }

  // ========================================================================
  // 杂项
  // ========================================================================

  function refreshHint():Void
  {
    if (hint == null) return;

    final buttons:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtons();
    if (buttons.length == 0)
    {
      hint.text = '还没有任何按键，点「+ 添加」开始。';
      return;
    }

    final index:Int = clampIndex(selected, buttons.length);
    final entry:SaveDataMobileCustomButton = buttons[index];

    final modeLabel:String = isHitboxMode() ? '[Hitbox 模式 · 本页布局暂不生效] ' : '';
    if (mode == MODE_MAP)
    {
      hint.text = modeLabel + '正在给第 ${index + 1} 个键选映射（当前：${VirtualKeys.describe(entry.map)}）';
      return;
    }

    final scopeLabel:String = Preferences.normalizeCustomButtonScope(entry.scope) == Preferences.CUSTOM_BUTTON_SCOPE_GLOBAL ? '全局' : '仅游戏内';
    hint.text = modeLabel + '第 ${index + 1}/${buttons.length} 个 · ${VirtualKeys.describe(entry.map)}'
      + ' · 位置 ${Std.int(entry.x * 100)}%, ${Std.int(entry.y * 100)}%'
      + ' · 大小 ${Std.int(entry.size * 100)}%'
      + ' · 范围 $scopeLabel';
  }

  /**
   * 在信息行上临时顶一句提示，2 秒后恢复常规信息。
   *
   * 用来解释「为什么按了没反应」—— 比如已经到上限还点「+ 添加」、
   * 只剩一个键还想删。静默 return 玩家只会以为界面坏了。
   */
  function flashMessage(message:String):Void
  {
    if (hint == null) return;

    hint.text = message;

    if (flashTimer != null) flashTimer.cancel();
    flashTimer = FlxTimer.wait(2.0, () ->
    {
      if (!stateAlive) return;
      flashTimer = null;
      refreshHint();
    });
  }

  function clampIndex(index:Int, count:Int):Int
  {
    if (count <= 0) return 0;
    return Std.int(FlxMath.bound(index, 0, count - 1));
  }

  function clearBackdrop():Void
  {
    for (sprite in backdropSprites)
    {
      remove(sprite, true);
    }
    backdropSprites = [];
    subtitle = null;
    hint = null;
  }

  function clearKeys():Void
  {
    for (sprite in keySprites)
    {
      remove(sprite, true);
    }
    keySprites = [];
    // 文字精灵同时挂在 `uiSprites` 里，销毁交给 `clearUi()`，这里只断开引用。
    keyLabels = [];
  }

  function clearUi():Void
  {
    for (sprite in uiSprites)
    {
      remove(sprite, true);
    }
    uiSprites = [];
    taps = [];
  }

  /**
   * `create()` / `rebuild()` 抛异常时的兜底：把原因画在屏幕上，而不是让玩家对着黑屏猜。
   *
   * 文字优先用 `uiFont`（中文可读）；万一 `uiFont` 解析失败（这恰恰是本页之前「只剩背景、
   * 连错误都看不到」的根因之一），退回默认字体，至少把英文异常原文
   * （`Null Object Reference` 之类）显示出来，方便定位。
   */
  function showFatal(message:String):Void
  {
    try
    {
      final background:FlxSprite = new FlxSprite(0, 0).makeGraphic(Std.int(vw), Std.int(vh), 0xFF101018);
      add(background);
    }
    catch (ignored:Dynamic) {}

    try
    {
      final text:FlxText = new FlxText(PAD, 48, vw - PAD * 2, '自定义按键界面构建失败\n\n' + message, 20);
      text.setFormat(funkin.Paths.uiFont(), 20, COLOR_TEXT, flixel.text.FlxTextAlign.LEFT);
      add(text);
    }
    catch (e1:Dynamic)
    {
      try
      {
        final text:FlxText = new FlxText(PAD, 48, vw - PAD * 2, 'CustomControls build failed:\n\n' + message, 18);
        text.setFormat(null, 18, COLOR_TEXT, flixel.text.FlxTextAlign.LEFT);
        add(text);
      }
      catch (e2:Dynamic) {}
    }
  }
}

/**
 * 一个可点击矩形。只存数据 + 回调，和绘制解耦：
 * 这样「重画界面」不会影响正在派发的事件，也不会因为精灵的 `zIndex` 变化而错位。
 */
private class TapTarget
{
  public final x:Float;
  public final y:Float;
  public final width:Float;
  public final height:Float;
  public final action:Void->Void;

  public function new(x:Float, y:Float, width:Float, height:Float, action:Void->Void)
  {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
    this.action = action;
  }

  public inline function contains(px:Float, py:Float):Bool
  {
    return px >= x && px <= x + width && py >= y && py <= y + height;
  }
}
#end
