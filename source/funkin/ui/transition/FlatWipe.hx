package funkin.ui.transition;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxState;
import flixel.addons.transition.FlxTransitionableState;
import flixel.group.FlxGroup;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.tweens.FlxEase;
import flixel.util.FlxColor;
import funkin.Preferences;
import funkin.ui.flat.FlatTheme;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.display.Stage;

/**
 * 扁平帘幕转场：一块斜切的纯色板从右往左扫过整个画面。
 *
 * 视觉上跟设置页 / `FlatDialog` 是同一套语言——纯色、无描边、一条强调色带，
 * 配色全部读 {@link FlatUI}，所以亮暗主题切换后转场也跟着变。
 *
 * ## 为什么不用 flixel 自带的 `Transition`
 *
 * `FlxTransitionableState` 的 `transIn/transOut` 只在 **State 切换**时生效，而主菜单 → Freeplay
 * 是 `openSubState()`，同一进程内不切 State，那套转场压根不会跑。这条路径以前是「菜单滑出、
 * Freeplay 直接出现」，中间什么都没有——也就是玩家眼里最生硬的那一下。
 *
 * ## 为什么自己驱动，不用 FlxTween / FlxTimer
 *
 * 项目里多处 `FlxTween.globalManager.clear()` / `FlxTimer.globalManager.clear()`
 * （Freeplay 的 `goBack()` 一进门就清、主菜单返回时也清）。转场被清掉就是「帘子停在半空
 * 再也不动」，比没有转场更糟。所以这里挂在 `FlxG.signals.preUpdate` 上按 `FlxG.elapsed` 自驱，
 * 不依赖任何会被清掉的全局管理器。
 *
 * ## 用法
 *
 * ```haxe
 * FlatWipe.cover(0.26, () -> openSubState(new FreeplayState(...)));  // 盖上，然后干活
 * // …目标界面 create() 结束后
 * FlatWipe.reveal(0.34);                                            // 继续往左扫出去
 * ```
 *
 * `cover` 完成后帘子**保持盖住**，等 `reveal()` 接手；如果调用方忘了 reveal
 * （比如流程中途被拦下来了），`cover` 会在 {@link HOLD_TIMEOUT} 秒后自动收掉，不会把玩家
 * 永久锁在一块色板后面。
 */
@:nullSafety
class FlatWipe
{
  // ---- 形制 ----
  /** 帘子的倾斜角（度）。负值 = 左上倾，和扁平 UI 的圆角面板气质更搭。 */
  static inline final ANGLE:Float = -7;

  /** 主板宽度相对视口的倍数。要够宽，旋转后仍能整屏盖住。 */
  static inline final PLATE_W_RATIO:Float = 1.1;

  /** 主板高度相对视口的倍数（旋转后纵向也要盖满）。 */
  static inline final PLATE_H_RATIO:Float = 1.3;

  /** 前沿那条强调色带的宽度。 */
  static inline final ACCENT_W:Int = 12;

  /** 前沿外侧第一层拖尾的宽度 / alpha。 */
  static inline final TRAIL_NEAR_W:Int = 30;
  static inline final TRAIL_NEAR_ALPHA:Float = 0.32;

  /** 第二层（更远更淡）拖尾。 */
  static inline final TRAIL_FAR_W:Int = 86;
  static inline final TRAIL_FAR_ALPHA:Float = 0.13;

  /** 帘子完全离开视口时额外多走的距离，避免边缘露一条缝。 */
  static inline final OFFSCREEN_PAD:Float = 140;

  /** 每条色带的**实际贴图**边长（像素）。纯色板靠 `scale` 拉成真实尺寸，见 {@link addBar}。 */
  static inline final TILE:Int = 4;

  // ---- 时长 ----
  static inline final DEFAULT_COVER:Float = 0.26;
  static inline final DEFAULT_REVEAL:Float = 0.34;

  /**
   * `cover` 之后等多久没等到 `reveal` 就自行收掉（秒）。
   *
   * 这是「漏了 reveal」的最后一道保险，正常路径永远不该触发。给到 8 秒是因为最慢的一条
   * 是 `coverState()` → `PersonalizationState`：它的 `create()` 要建一批模组素材预览，
   * 在慢盘上可能一两秒才回来。阈值太紧的后果是「界面还没搭完帘子就自己收了」，
   * 玩家看到的是半成品闪一下——比多盖几秒糟得多。
   */
  static inline final HOLD_TIMEOUT:Float = 8.0;

  /**
   * 跨 State 那一路的保险：目标界面 `create()` 返回后再等几帧，还没人掀就自己掀。
   *
   * 基类的收口（`MusicBeatState` / `MusicBeatSubState` / `FlatUIState`）依赖**子类记得
   * `super.update()`** —— 这件事编译器保证不了（`ResultState.update()` 就没调）。漏了就是
   * 「8 秒黑屏等 `HOLD_TIMEOUT`」。`postStateSwitch` 在目标 State 的 `create()` **返回之后**
   * 才派发（`FlxGame.switchState()` 末尾），拿它当基准数帧，2 帧够覆盖 `FlatUIState` 的
   * 第二帧收口，又远早于 `HOLD_TIMEOUT`。
   */
  static inline final STATE_FALLBACK_FRAMES:Int = 2;

  // ---- 运行时状态 ----
  static var cam:Null<FlxCamera> = null;
  static var hostRef:Null<FlxGroup> = null;
  static var bars:Array<FlxSprite> = [];
  /** 每根条相对「帘子中心」的横向偏移。 */
  static var barOffsets:Map<FlxSprite, Float> = [];

  // ---- Stage 模式（跨 State）----
  /**
   * `true` = 这一趟转场画在 `FlxG.stage` 上，而不是挂在某个 State / SubState 里。
   *
   * 只有跨 State 的切换需要它：`FlxG.switchState()` 会 `FlxG.cameras.reset()`，并且销毁旧
   * State 的全部成员——挂在里面的帘子会跟着消失。stage 层的对象不受这两件事影响。
   */
  static var stageMode:Bool = false;
  static var stageRoot:Null<Sprite> = null;
  static var stageBars:Array<Shape> = [];
  static var stageOffsets:Map<Shape, Float> = new Map<Shape, Float>();

  static var plateW:Float = 0;
  static var plateH:Float = 0;

  /**
   * 跨 State 兜底的倒计时帧数（`-1` = 没在数）。
   *
   * 由 `postStateSwitch` 起算（那是目标 State `create()` 已经返回的时刻），`tick()` 递减。
   */
  static var fallbackFrames:Int = -1;

  /** 是否正在扫动。 */
  static var running:Bool = false;
  /** 已经扫完但还没 reveal 的状态（帘子挂在屏幕上）。 */
  static var holding:Bool = false;

  static var elapsed:Float = 0;
  static var duration:Float = 0;
  static var fromX:Float = 0;
  static var toX:Float = 0;
  static var easeFn:Float->Float = t -> t;
  static var holdTime:Float = 0;
  static var pendingCallback:Null<Void->Void> = null;
  /** `cover()` 扫完之后是否要留在屏幕上等 `reveal()`。 */
  static var holdArmed:Bool = false;

  static var hooked:Bool = false;
  /**
   * 下一帧再拆。
   *
   * `tick()` 是在 `FlxG.signals.preUpdate` 的派发过程中执行的，直接在里面 `unhook()` +
   * `destroy()` 会把信号监听表改到一半。延后一帧是无害的（帘子已经扫完、看不见了），
   * 但能避开「派发中修改监听器」这一类隐蔽问题。
   */
  static var pendingTeardown:Bool = false;

  /**
   * 帘子是否已经盖住、正在等 `reveal()`。
   *
   * Freeplay 的入场收尾（`onDJIntroDone`）靠它判断「这一趟是不是从主菜单过来的」——
   * 从结算界面 / 角色选择回来时不该画帘子。
   */
  public static function isHolding():Bool
  {
    return holding || running;
  }

  /**
   * 帘子从右侧扫入，盖满画面。
   *
   * @param duration     扫入时长（秒）。`0` 表示瞬间盖上。
   * @param onComplete   完全盖住时回调。目标界面的 `openSubState()` 应该放在这里，
   *                     这样它的同步 `create()` 卡顿发生在画面被遮住的时候。
   */
  public static function cover(duration:Float = DEFAULT_COVER, ?onComplete:Null<Void->Void>):Void
  {
    finishPrevious();

    build();

    // 起手位置在屏幕右缘之外，终点让主板正好居中盖住视口。
    startSweep(FlxG.width * 0.5 + plateW + OFFSCREEN_PAD, FlxG.width * 0.5, duration * speedScale(), FlxEase.cubeIn, true, onComplete);
  }

  /**
   * 跨 State 的帘幕：盖上画面，然后由调用方 `FlxG.switchState()`。
   *
   * 和 {@link cover} 的区别只有一个：画在 `FlxG.stage` 上，而不是当前 State 里。
   * `switchState()` 会 `FlxG.cameras.reset()` 并销毁旧 State 的所有成员，挂在里面的帘子会
   * 跟着一起没——那样盖上去的色板会在切换瞬间消失，露出一帧旧画面。
   *
   * 揭开由基类统一负责（`MusicBeatState` / `MusicBeatSubState` 的第一帧，`FlatUIState` 的第二帧）。
   * 万一某个目标 State 忘了调 `super.update()`，`postStateSwitch` 起的帧计数兜底会掀开。
   */
  public static function coverState(duration:Float = DEFAULT_COVER, ?onComplete:Null<Void->Void>):Void
  {
    finishPrevious();

    stageMode = true;
    buildStage();

    // 目标 State 的 `create()` 返回之后才会派发，从这里开始数帧才准（见 `STATE_FALLBACK_FRAMES`）。
    fallbackFrames = -1;
    FlxG.signals.postStateSwitch.addOnce(onTargetStateReady);

    startSweep(FlxG.width * 0.5 + plateW + OFFSCREEN_PAD, FlxG.width * 0.5, duration * speedScale(), FlxEase.cubeIn, true, onComplete);
  }

  /**
   * 把帘幕时长挂到用户设置里的「转场速度」档位上。
   *
   * 那个选项原本只管 flixel 的黑场（`FlxTransitionableState` 的 `transIn/transOut`），
   * 帘幕是后加的一层，不受它影响 —— 结果就是「把转场速度设成『关』，进出 Freeplay 照样
   * 扫一道帘子」。这里跟 `Preferences.transitionDuration()` 用同一套倍率，保证一个开关
   * 管住全部转场。
   *
   * `Off` 返回 `0`：`startSweep()` 对 `duration <= 0.0001` 有专门的瞬时分支，直接落位并
   * **同步**执行回调 —— 正好保住「重活仍然发生在帘子盖住的时候」这个性质，只是没有动画。
   */
  static function speedScale():Float
  {
    return switch (Preferences.transitionSpeed)
    {
      case 'Off': 0.0;
      case 'Fast': 0.55;
      case 'Slow': 1.6;
      default: 1.0;
    }
  }

  /**
   * 让**下一个创建出来的 State** 跳过 `transIn` 黑场 —— 但只在它真的是
   * `FlxTransitionableState` 时才设。
   *
   * 为什么需要它：`skipNextTransIn` 是**静态**标记，只被 `FlxTransitionableState.create()`
   * 里的 `transitionIn()` 消费。目标是 `MusicBeatSubState` 系（`PlayState` / `FreeplayState` /
   * `StickerSubState`）时没人消费，标记会一路漏给之后某个界面，随机吃掉它的黑场淡入。
   *
   * 调用点还拿不到目标类型时用这个（例如 `StickerSubState` 的 `targetState(this)` 回调）：
   * `FlxG.signals.preStateCreate` 在 `_state.create()` **之前**派发（`FlxGame.switchState()`），
   * 那时已经能拿到真正的实例，判断最准，也就绝不会漏。
   *
   * 注意：`transOut` 在这个时候已经跑过了，改不了 —— 要跳过 `transOut` 必须在
   * `switchState()` 之前设，而那时又不知道目标类型。实践中 `transOut` 都发生在帘幕底下
   * （盖子已经压上来），不跳过只是多花一点时间，不影响观感，所以不处理。
   */
  public static function skipTransInForNextState():Void
  {
    FlxG.signals.preStateCreate.addOnce(function(next:FlxState):Void
    {
      if (Std.isOfType(next, FlxTransitionableState)) FlxTransitionableState.skipNextTransIn = true;
    });
  }

  /**
   * 「从某个界面离开，去下一个 State」的标准写法：
   * 帘幕盖满 → 按目标类型决定要不要跳过它的 `transIn` → `switchState()`。
   *
   * 为什么收成一个函数：这个动作在项目里有十几处（主菜单各入口、设置页各出口、
   * 模组菜单、名单、个性化、结算、暂停重开……）。手写容易漏 `skipNextTransIn`
   * ——目标是 `MusicBeatState` 时漏了会看到「帘子扫过去、后面还是黑的」；
   * 目标是子状态/HaxeUI 页面时多写了又会把这个静态标记漏给下一个界面。
   * 交给 `skipTransInForNextState()` 按真实类型判断，两种情况都不会错。
   */
  public static function leaveTo(next:Void->FlxState, duration:Float = DEFAULT_COVER):Void
  {
    coverState(duration, () ->
    {
      skipTransInForNextState();

      // ★ 帘子**盖满之后**才收掉旧 State 的持久化标记。
      //
      // 主菜单打开 Freeplay 时把自己设成 `persistentDraw = true`（当背景用），正常退出靠
      // Freeplay 的 `close()` 复位；但 `switchState()` 不经过 `close()` —— 留着 true，
      // Flixel 会在切换后继续绘制旧 State，叠在新界面上（「歌曲预览和铺面编辑器两个画面重合」）。
      //
      // 必须放在这个回调里，而不是各调用点调 `leaveTo` **之前**：
      // 1. 帘子板是 1.1 倍屏宽、从右往左扫，扫的过程中左边还是旧画面 —— 提前关掉
      //    `persistentDraw` 会让那半边先变黑，转场看起来像闪了一下；
      // 2. 所有走 `leaveTo` 的切换都自动受益，不用每处各写一遍（漏一处就复现一次）。
      final currentState:Null<FlxState> = FlxG.state;

      if (currentState != null)
      {
        currentState.persistentUpdate = false;
        currentState.persistentDraw = false;
      }

      FlxG.switchState(next);
    });
  }

  static function onTargetStateReady():Void
  {
    // 帘子已经被别人收掉了（`cancel()` / 已经 reveal 完），不用再数。
    if (!stageMode) return;
    fallbackFrames = STATE_FALLBACK_FRAMES;
  }

  /**
   * 帘子从盖满状态继续往左扫出，露出下面的界面。
   *
   * @param duration     扫出时长（秒）。
   * @param onComplete   完全露出时回调（此时相机与精灵已经拆掉了）。
   */
  public static function reveal(duration:Float = DEFAULT_REVEAL, ?onComplete:Null<Void->Void>):Void
  {
    // 没有前置 `cover()` 就什么都不做。
    // 以前这里会「自己补一次 cover(0) 再扫出去」——但 `MusicBeatState.update()` 的第一帧
    // 会无条件尝试 reveal，那样每次进任意界面都会凭空画一道帘子。调用方都必须自己守卫
    // `isHolding()`（`FreeplayState.onDJIntroDone()` 和 `MusicBeatState.update()` 都是这么写的）。
    if (!isHolding()) return;

    startSweep(FlxG.width * 0.5, FlxG.width * 0.5 - plateW - OFFSCREEN_PAD, duration * speedScale(), FlxEase.quartOut, false, onComplete);
  }

  /**
   * 立刻撤掉帘子（不做动画）。用在「转场被打断」的兜底路径上。
   */
  public static function cancel():Void
  {
    running = false;
    holding = false;
    elapsed = 0;
    holdTime = 0;
    pendingCallback = null;
    pendingTeardown = false;
    fallbackFrames = -1;
    teardown();
  }

  // ------------------------------------------------------------------
  // 扫动驱动
  // ------------------------------------------------------------------

  static function startSweep(from:Float, to:Float, dur:Float, ease:Float->Float, willHold:Bool, ?onComplete:Null<Void->Void>):Void
  {
    fromX = from;
    toX = to;
    duration = Math.max(0, dur);
    easeFn = ease;
    elapsed = 0;
    holdTime = 0;
    pendingCallback = onComplete;
    holdArmed = willHold;
    // 先按起点摆好，否则第一帧会闪一下终点位置。
    applyLayout(from);

    if (duration <= 0.0001)
    {
      // 瞬时模式：直接落到终点，回调同步执行。
      applyLayout(to);
      running = false;
      holding = willHold;
      final cb:Null<Void->Void> = pendingCallback;
      pendingCallback = null;
      if (cb != null) cb();
      if (!willHold) teardown();
      return;
    }

    // `willHold` 时帘子扫完要留在屏幕上等 reveal。
    holding = false;
    running = true;
    hook();
  }

  /**
   * 每帧推进。挂在 `FlxG.signals.preUpdate` 上，所以 State / SubState 切换都不会把它清掉。
   */
  static function tick():Void
  {
    if (pendingTeardown)
    {
      pendingTeardown = false;
      teardown();
      return;
    }

    // 兜底：钩子还挂着但帘子已经不存在了（宿主 State 被销毁、sprite 跟着没了），
    // 说明有人漏掉 `cancel()`。这里自我摘钩子——绝不能再碰已销毁的对象。
    if (bars.length == 0 && stageBars.length == 0)
    {
      running = false;
      holding = false;
      unhook();
      return;
    }

    if (!running)
    {
      // 跨 State 兜底：目标界面 `create()` 之后数几帧，还没人掀就自己掀。
      if (fallbackFrames >= 0)
      {
        fallbackFrames--;
        if (fallbackFrames < 0)
        {
          fallbackFrames = -1;
          if (holding)
          {
            trace(' [FlatWipe] WARNING: 目标界面没有揭开跨 State 的帘幕（漏了 super.update()？），兜底掀开。');
            reveal();
            return;
          }
        }
      }

      // 盖住状态：计时兜底，避免 `cover()` 之后没人调 `reveal()` 把玩家永远锁住。
      if (holding && holdArmed)
      {
        holdTime += FlxG.elapsed;
        if (holdTime >= HOLD_TIMEOUT)
        {
          trace(' [FlatWipe] WARNING: reveal() never arrived, dropping the curtain.');
          cancel();
        }
      }
      return;
    }

    elapsed += FlxG.elapsed;

    final t:Float = duration <= 0 ? 1.0 : Math.min(1.0, elapsed / duration);
    final eased:Float = easeFn(t);
    applyLayout(fromX + (toX - fromX) * eased);

    if (t >= 1.0)
    {
      running = false;
      holding = holdArmed;
      holdTime = 0;

      final cb:Null<Void->Void> = pendingCallback;
      pendingCallback = null;
      // 回调里可能会 `openSubState()` 甚至切 State，放在最后执行。
      if (cb != null) cb();
      if (!holdArmed) pendingTeardown = true;
    }
  }

  static function hook():Void
  {
    if (hooked) return;
    FlxG.signals.preUpdate.add(tick);
    hooked = true;
  }

  static function unhook():Void
  {
    if (!hooked) return;
    FlxG.signals.preUpdate.remove(tick);
    hooked = false;
  }

  // ------------------------------------------------------------------
  // 构建 / 摆放 / 拆除
  // ------------------------------------------------------------------

  /**
   * 在 `FlxG.stage` 上搭帘幕（跨 State 模式）。
   *
   * 坐标换算和 `NotificationLayer.relayout()` 是同一套：用一个容器承担 letterbox 的
   * 缩放与居中，容器内部一律用**逻辑坐标**（`FlxG.width` / `FlxG.height`）作图，
   * 这样 `applyLayout()` 两种模式才能共用一套数值。
   */
  static function buildStage():Void
  {
    // ⚠ `teardown()` 会把 `stageMode` 复位成 false，所以必须在它**之后**再打开。
    teardown();
    stageMode = true;

    final stage:Null<Stage> = FlxG.stage;
    if (stage == null)
    {
      // 没有 stage 时退回普通模式，至少不会什么都不发生。
      build();
      return;
    }

    plateW = FlxG.width * PLATE_W_RATIO;
    plateH = FlxG.height * PLATE_H_RATIO;

    stageRoot = new Sprite();

    var boxScale:Float = 1.0;
    if (stage.stageWidth > 0 && stage.stageHeight > 0 && FlxG.width > 0 && FlxG.height > 0)
    {
      boxScale = Math.min(stage.stageWidth / FlxG.width, stage.stageHeight / FlxG.height);
    }
    stageRoot.scaleX = boxScale;
    stageRoot.scaleY = boxScale;
    stageRoot.x = (stage.stageWidth - FlxG.width * boxScale) * 0.5;
    stageRoot.y = (stage.stageHeight - FlxG.height * boxScale) * 0.5;

    // 加在最后 = 画在 flixel 的画布和 toast 层之上。
    stage.addChild(stageRoot);

    final halfPlate:Float = plateW * 0.5;

    addStageBar(plateW, plateH, plateColor(), 0);
    addStageBar(ACCENT_W, plateH, accentColor(), -halfPlate + ACCENT_W * 0.5 + 14);
    addStageBar(TRAIL_NEAR_W, plateH, accentColor(), -halfPlate - TRAIL_NEAR_W * 0.5 - 2, TRAIL_NEAR_ALPHA);
    addStageBar(TRAIL_FAR_W, plateH, accentColor(), -halfPlate - TRAIL_NEAR_W - TRAIL_FAR_W * 0.5 - 2, TRAIL_FAR_ALPHA);

    hook();
  }

  /**
   * Stage 模式下的一条色带。
   *
   * 这里不用贴图：`Shape.graphics` 是矢量的，`drawRect` 以**原点为中心**画，于是
   * `rotation` 天然绕中心转，`x/y` 直接就是几何中心——比 flixel 那边还要算 `origin` /
   * `offset` / `scale` 省事。四个矩形每帧重绘的代价可以忽略。
   */
  static function addStageBar(w:Float, h:Float, color:Int, relX:Float, alpha:Float = 1.0):Void
  {
    final root:Null<Sprite> = stageRoot;
    if (root == null) return;

    final bar:Shape = new Shape();
    bar.graphics.beginFill(opaque(color), alpha);
    bar.graphics.drawRect(-Math.max(1, w) * 0.5, -Math.max(1, h) * 0.5, Math.max(1, w), Math.max(1, h));
    bar.graphics.endFill();

    bar.rotation = ANGLE;
    bar.y = FlxG.height * 0.5;

    root.addChild(bar);
    stageBars.push(bar);
    stageOffsets.set(bar, relX);
  }

  static function build():Void
  {
    teardown();
    stageMode = false;

    plateW = FlxG.width * PLATE_W_RATIO;
    plateH = FlxG.height * PLATE_H_RATIO;

    cam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
    cam.bgColor = FlxColor.TRANSPARENT;
    // `false` = 最后加入，绘制在所有已有相机之上。Freeplay 自己的 `funnyCam` / `rankCamera`
    // 是它 create() 时才 add 的，所以每次转场都必须重新建一台，不能复用。
    FlxG.cameras.add(cam, false);

    hostRef = currentHost();

    // 拖尾在**前沿**（左侧），因为帘子往左走。
    final halfPlate:Float = plateW * 0.5;

    addBar(plateW, plateH, plateColor(), 0);
    addBar(ACCENT_W, plateH, accentColor(), -halfPlate + ACCENT_W * 0.5 + 14);
    addBar(TRAIL_NEAR_W, plateH, accentColor(), -halfPlate - TRAIL_NEAR_W * 0.5 - 2, TRAIL_NEAR_ALPHA);
    addBar(TRAIL_FAR_W, plateH, accentColor(), -halfPlate - TRAIL_NEAR_W - TRAIL_FAR_W * 0.5 - 2, TRAIL_FAR_ALPHA);

    hook();
  }

  /**
   * 一条帘幕色带。
   *
   * **贴图只有 `TILE×TILE`，靠 `scale` 拉成目标尺寸**：这些板都是纯色，放大不会有任何画质损失，
   * 而按真实尺寸 `makeGraphic()` 的话主板就是 1408×936×4B ≈ 5MB，一次转场（cover + reveal）
   * 要分配又释放 11MB 临时位图 —— 安卓上很可能正好在转场中间来一次 GC 停顿，
   * 恰好砸在这次要优化的东西上。
   *
   * 摆放公式不受影响：`origin` 取贴图中心（`TILE/2`），于是视觉中心 = `x + TILE/2`，
   * 而 {@link applyLayout} 用的 `x = centerX + relX - bar.width * 0.5` 里 `bar.width` 就是
   * `TILE`，两处天然一致。
   */
  static function addBar(w:Float, h:Float, color:Int, relX:Float, alpha:Float = 1.0):Void
  {
    final bar:FlxSprite = new FlxSprite(0, 0);
    bar.makeGraphic(TILE, TILE, opaque(color));
    bar.alpha = alpha;
    // 绕中心旋转/缩放：`origin` 取贴图中心，`offset` 必须显式归零，否则 flixel 会再加一次偏移。
    bar.origin.set(TILE * 0.5, TILE * 0.5);
    bar.offset.set(0, 0);
    bar.scale.set(Math.max(1, w) / TILE, Math.max(1, h) / TILE);
    bar.angle = ANGLE;
    bar.scrollFactor.set(0, 0);
    bar.active = false;
    bar.y = FlxG.height * 0.5 - TILE * 0.5;

    // ⚠ add 之后再指定相机：`FlxSubState.add()` 会把子状态自己的 `cameras` 灌给新成员。
    final ownCam:Null<FlxCamera> = cam;
    if (hostRef != null) hostRef.add(bar);
    if (ownCam != null) bar.cameras = [ownCam];

    bars.push(bar);
    barOffsets.set(bar, relX);
  }

  /**
   * 按「帘子中心 x」摆好所有条。
   */
  static function applyLayout(centerX:Float):Void
  {
    if (stageMode)
    {
      for (bar in stageBars)
      {
        if (bar == null) continue;
        // Shape 的原点在它的几何中心（`drawRect` 是以中心为基准画的），所以这里不用再减半个宽度。
        bar.x = centerX + (stageOffsets.get(bar) ?? 0);
      }
      return;
    }

    for (bar in bars)
    {
      if (bar == null) continue;
      final relX:Null<Float> = barOffsets.get(bar);
      bar.x = centerX + (relX ?? 0) - bar.width * 0.5;
    }
  }

  static function teardown():Void
  {
    pendingTeardown = false;

    for (bar in bars)
    {
      if (bar == null) continue;
      if (hostRef != null) hostRef.remove(bar, true);
      bar.destroy();
    }
    bars = [];
    barOffsets = new Map<FlxSprite, Float>();

    if (cam != null)
    {
      // 默认 `Destroy = true`：这台相机是本次转场临时造的，必须回收，
      // 否则每走一次主菜单 ⇄ Freeplay 就多一台全屏相机。
      FlxG.cameras.remove(cam);
      cam = null;
    }

    // ---- Stage 模式 ----
    if (stageRoot != null)
    {
      final parent = stageRoot.parent;
      if (parent != null) parent.removeChild(stageRoot);
      stageRoot = null;
    }
    // `stageRoot` 被摘掉后，子 Shape 也就跟着不在显示列表里了，但静态数组要自己清空，
    // 否则 `tick()` 会以为帘子还在。
    stageBars = [];
    stageOffsets = new Map<Shape, Float>();
    stageMode = false;
    fallbackFrames = -1;

    hostRef = null;
    plateW = 0;
    plateH = 0;

    if (!running) unhook();
  }

  /** 上一次没接完的转场（比如连点两下），先清干净再开新的。 */
  static function finishPrevious():Void
  {
    running = false;
    holding = false;
    holdArmed = false;
    pendingCallback = null;
    teardown();
  }

  /**
   * 精灵挂在哪：有子状态就挂子状态（Freeplay 会关掉父 State 的 `persistentDraw`，
   * 挂在父 State 上的帘子会跟着一起不画），否则挂当前 State。
   */
  static function currentHost():FlxGroup
  {
    final sub:Null<FlxSubState> = FlxG.state.subState;
    if (sub != null) return sub;
    return FlxG.state;
  }

  // ---- 配色 ----

  static inline function opaque(color:Int):Int
  {
    return 0xFF000000 | (color & 0xFFFFFF);
  }

  /** 主板：比纯黑亮一档，暗色主题下像一块深色玻璃板，亮色主题下当作不透明的浅板。 */
  static function plateColor():Int
  {
    return FlatTheme.isDark ? mix(FlatTheme.BG, FlatTheme.PANEL, 0.6) : FlatTheme.BG;
  }

  static function accentColor():Int
  {
    return FlatTheme.ACCENT;
  }

  /** 逐通道线性插值。`FlatUI` 的值不含 alpha，这里也不处理 alpha。 */
  static function mix(a:Int, b:Int, ratio:Float):Int
  {
    final r:Int = Std.int(((a >> 16) & 0xFF) + ((((b >> 16) & 0xFF) - ((a >> 16) & 0xFF)) * ratio));
    final g:Int = Std.int(((a >> 8) & 0xFF) + ((((b >> 8) & 0xFF) - ((a >> 8) & 0xFF)) * ratio));
    final bl:Int = Std.int((a & 0xFF) + (((b & 0xFF) - (a & 0xFF)) * ratio));
    return (r << 16) | (g << 8) | bl;
  }
}
