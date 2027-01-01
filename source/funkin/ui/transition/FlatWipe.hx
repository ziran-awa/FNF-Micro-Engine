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
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.display.Stage;

/**
 * 扁平淡出淡入转场：整屏先淡出到黑，再淡入下一个界面。
 *
 * 保留原来的公开 API（`cover` / `coverState` / `reveal` / `leaveTo` / `cancel` / `isHolding`），
 * 所有调用点无需改动，但视觉由斜切帘幕改为经典的淡出 → 淡入。
 *
 * ## 为什么自己驱动，不用 FlxTween / FlxTimer
 *
 * 项目里多处 `FlxTween.globalManager.clear()` / `FlxTimer.globalManager.clear()`
 * （Freeplay 的 `goBack()` 一进门就清、主菜单返回时也清）。转场被清掉就是「黑幕停在半空
 * 再也不动」，比没有转场更糟。所以这里挂在 `FlxG.signals.preUpdate` 上按 `FlxG.elapsed` 自驱，
 * 不依赖任何会被清掉的全局管理器。
 *
 * ## 用法
 *
 * ```haxe
 * FlatWipe.cover(0.26, () -> openSubState(new FreeplayState(...)));  // 淡出到黑，然后干活
 * // …目标界面 create() 结束后
 * FlatWipe.reveal(0.34);                                            // 从黑幕淡入新界面
 * ```
 *
 * `cover` 完成后黑幕**保持全黑**，等 `reveal()` 接手；如果调用方忘了 reveal
 * （比如流程中途被拦下来了），`cover` 会在 {@link HOLD_TIMEOUT} 秒后自动收掉，不会把玩家
 * 永久锁在黑幕后面。
 */
@:nullSafety
class FlatWipe
{
  /** 纯黑遮罩的实际贴图边长；运行时用 scale 铺满整屏，避免分配整屏位图。 */
  static inline final TILE:Int = 4;

  static inline final FADE_COLOR:Int = 0xFF000000;

  // ---- 时长 ----
  static inline final DEFAULT_COVER:Float = 0.26;
  static inline final DEFAULT_REVEAL:Float = 0.34;

  /**
   * `cover` 之后等多久没等到 `reveal` 就自行收掉（秒）。
   *
   * 这是「漏了 reveal」的最后一道保险，正常路径永远不该触发。给到 8 秒是因为最慢的一条
   * 是 `coverState()` → `PersonalizationState`：它的 `create()` 要建一批模组素材预览，
   * 在慢盘上可能一两秒才回来。阈值太紧的后果是「界面还没搭完黑幕就自己收了」，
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
  static var veil:Null<FlxSprite> = null;

  // ---- Stage 模式（跨 State）----
  /**
   * `true` = 这一趟转场画在 `FlxG.stage` 上，而不是挂在某个 State / SubState 里。
   *
   * 只有跨 State 的切换需要它：`FlxG.switchState()` 会 `FlxG.cameras.reset()`，并且销毁旧
   * State 的全部成员——挂在里面的黑幕会跟着消失。stage 层的对象不受这两件事影响。
   */
  static var stageMode:Bool = false;
  static var stageRoot:Null<Sprite> = null;
  static var stageVeil:Null<Shape> = null;

  static var fallbackFrames:Int = -1;

  /** 是否正在播放淡出/淡入动画。 */
  static var running:Bool = false;
  /** 已经淡出到全黑、尚未 reveal 的状态。 */
  static var holding:Bool = false;
  /** 是否正在淡入（reveal）。 */
  static var revealing:Bool = false;

  static var elapsed:Float = 0;
  static var duration:Float = 0;
  static var fromAlpha:Float = 0;
  static var toAlpha:Float = 0;
  static var currentAlpha:Float = 0;
  static var easeFn:Float->Float = t -> t;
  static var holdTime:Float = 0;
  static var pendingCallback:Null<Void->Void> = null;
  /** `cover()` 淡出之后是否要留在全黑等 `reveal()`。 */
  static var holdArmed:Bool = false;

  static var hooked:Bool = false;
  /**
   * 下一帧再拆。
   *
   * `tick()` 是在 `FlxG.signals.preUpdate` 的派发过程中执行的，直接在里面 `unhook()` +
   * `teardown()` 会把信号监听表改到一半。延后一帧是无害的（黑幕已经透明、看不见了），
   * 但能避开「派发中修改监听器」这一类隐蔽问题。
   */
  static var pendingTeardown:Bool = false;

  /**
   * 黑幕是否已经盖住、正在等 `reveal()`。
   *
   * Freeplay 的入场收尾（`onDJIntroDone`）靠它判断「这一趟是不是从主菜单过来的」——
   * 从结算界面 / 角色选择回来时不该出现黑幕。
   */
  public static function isHolding():Bool
  {
    return holding || running;
  }

  /**
   * 当前画面淡出到黑。
   *
   * @param duration     淡出时长（秒）。`0` 表示瞬间盖上。
   * @param onComplete   完全变黑时回调。目标界面的 `openSubState()` 应该放在这里，
   *                     这样它的同步 `create()` 卡顿发生在画面被遮住的时候。
   */
  public static function cover(duration:Float = DEFAULT_COVER, ?onComplete:Null<Void->Void>):Void
  {
    finishPrevious();
    buildOverlay(false);
    startFade(0.0, 1.0, duration * speedScale(), FlxEase.cubeIn, true, onComplete);
  }

  /**
   * 跨 State 的黑幕：先淡出到黑，然后由调用方 `FlxG.switchState()`，新界面再淡入。
   *
   * 和 {@link cover} 的区别只有一个：画在 `FlxG.stage` 上，而不是当前 State 里。
   * `switchState()` 会 `FlxG.cameras.reset()` 并销毁旧 State 的所有成员，挂在里面的黑幕会
   * 跟着一起没——那样盖上去的黑幕会在切换瞬间消失，露出一帧旧画面。
   *
   * 淡入由基类统一负责（`MusicBeatState` / `MusicBeatSubState` 的第一帧，`FlatUIState` 的第二帧）。
   * 万一某个目标 State 忘了调 `super.update()`，`postStateSwitch` 起的帧计数兜底会揭开。
   */
  public static function coverState(duration:Float = DEFAULT_COVER, ?onComplete:Null<Void->Void>):Void
  {
    finishPrevious();

    stageMode = true;
    buildOverlay(true);

    // 目标 State 的 `create()` 返回之后才会派发，从这里开始数帧才准（见 `STATE_FALLBACK_FRAMES`）。
    fallbackFrames = -1;
    FlxG.signals.postStateSwitch.addOnce(onTargetStateReady);

    startFade(0.0, 1.0, duration * speedScale(), FlxEase.cubeIn, true, onComplete);
  }

  /**
   * 把黑幕时长挂到用户设置里的「转场速度」档位上。
   *
   * `Off` 返回 `0`：`startFade()` 对 `duration <= 0.0001` 有专门的瞬时分支，直接落位并
   * **同步**执行回调 —— 正好保住「重活仍然发生在黑幕遮住的时候」这个性质，只是没有动画。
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
   * 黑幕淡出到全黑 → 按目标类型决定要不要跳过它的 `transIn` → `switchState()`。
   */
  /**
   * 让**当前 State** 立即结束 `startOutro()`，不再播放 `transOut` 瓦片黑场。
   *
   * `FlxG.switchState()` 默认会先走 `FlxTransitionableState.startOutro()`（开一个 `Transition`
   * 子状态播 `transOut`，播完才设 `_nextState`）。我们已经用帘幕盖住屏幕了，再播一层 `transOut`
   * 只会平白多等一截时间。注意 `hasTransOut == false` 时 `startOutro` 不会消费
   * `skipNextTransOut` 标记，所以必须只在 `hasTransOut` 为真时才设，避免泄漏给下一个 State。
   */
  public static function skipOutroForCurrentState():Void
  {
    final current:Null<FlxState> = FlxG.state;
    if (current != null && Std.isOfType(current, FlxTransitionableState))
    {
      final ts:FlxTransitionableState = cast current;
      if (ts.hasTransOut) FlxTransitionableState.skipNextTransOut = true;
    }
  }

  public static function leaveTo(next:Void->FlxState, duration:Float = DEFAULT_COVER):Void
  {
    coverState(duration, () ->
    {
      skipTransInForNextState();
      skipOutroForCurrentState();

      // ★ 黑幕完全盖住之后才收掉旧 State 的持久化标记。
      // 主菜单打开 Freeplay 时把自己设成 `persistentDraw = true`（当背景用），正常退出靠
      // Freeplay 的 `close()` 复位；但 `switchState()` 不经过 `close()` —— 留着 true，
      // Flixel 会在切换后继续绘制旧 State，叠在新界面上。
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
    // 黑幕已经被别人收掉了（`cancel()` / 已经 reveal 完），不用再数。
    if (!stageMode) return;
    fallbackFrames = STATE_FALLBACK_FRAMES;
  }

  /**
   * 从全黑淡入，露出下面的界面。
   *
   * @param duration     淡入时长（秒）。
   * @param onComplete   完全露出时回调（此时相机与精灵已经拆掉了）。
   */
  public static function reveal(duration:Float = DEFAULT_REVEAL, ?onComplete:Null<Void->Void>):Void
  {
    // 没有前置 `cover()` 就什么都不做；已经在淡入中也不重复启动。
    if (!isHolding() || revealing) return;

    revealing = true;
    holding = false;
    holdArmed = false;
    startFade(currentAlpha, 0.0, duration * speedScale(), FlxEase.cubeOut, false, onComplete);
  }

  /**
   * 立刻撤掉黑幕（不做动画）。用在「转场被打断」的兜底路径上。
   */
  public static function cancel():Void
  {
    running = false;
    holding = false;
    revealing = false;
    elapsed = 0;
    holdTime = 0;
    pendingCallback = null;
    pendingTeardown = false;
    fallbackFrames = -1;
    teardown();
  }

  // ------------------------------------------------------------------
  // 淡入淡出驱动
  // ------------------------------------------------------------------

  static function startFade(from:Float, to:Float, dur:Float, ease:Float->Float, willHold:Bool, ?onComplete:Null<Void->Void>):Void
  {
    fromAlpha = from;
    toAlpha = to;
    duration = Math.max(0, dur);
    easeFn = ease;
    elapsed = 0;
    holdTime = 0;
    pendingCallback = onComplete;
    holdArmed = willHold;
    revealing = !willHold;
    applyAlpha(from);

    if (duration <= 0.0001)
    {
      // 瞬时模式：直接落到终点，回调同步执行。
      applyAlpha(to);
      running = false;
      holding = willHold;
      revealing = false;
      final cb:Null<Void->Void> = pendingCallback;
      pendingCallback = null;
      if (cb != null) cb();
      if (!willHold) teardown() else hook();
      return;
    }

    // `willHold` 时淡出完成后留在全黑等 reveal。
    holding = false;
    running = true;
    hook();
  }

  static function overlayExists():Bool
  {
    if (stageMode) return stageVeil != null;
    return veil != null && veil.exists;
  }

  static function applyAlpha(value:Float):Void
  {
    currentAlpha = Math.max(0, Math.min(1, value));
    if (stageMode)
    {
      if (stageVeil != null) stageVeil.alpha = currentAlpha;
      return;
    }
    if (veil != null) veil.alpha = currentAlpha;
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

    // 兜底：钩子还挂着但黑幕已经不存在了（宿主 State 被销毁、sprite 跟着没了），
    // 说明有人漏掉 `cancel()`。这里自我摘钩子——绝不能再碰已销毁的对象。
    if (!overlayExists())
    {
      running = false;
      holding = false;
      revealing = false;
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
            trace(' [FlatWipe] WARNING: 目标界面没有揭开跨 State 的黑幕（漏了 super.update()？），兜底掀开。');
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
    applyAlpha(fromAlpha + (toAlpha - fromAlpha) * eased);

    if (t >= 1.0)
    {
      applyAlpha(toAlpha);
      running = false;
      holding = holdArmed;
      revealing = false;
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
  // 构建 / 拆除
  // ------------------------------------------------------------------

  /**
   * 在 `FlxG.stage` 上搭全屏黑幕（跨 State 模式）。
   * 直接按物理 stage 尺寸铺满，不依赖 flixel 相机缩放。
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

    final w:Float = Math.max(1, stage.stageWidth);
    final h:Float = Math.max(1, stage.stageHeight);

    stageRoot = new Sprite();
    // 加在最后 = 画在 flixel 的画布和 toast 层之上。
    stage.addChild(stageRoot);

    final shape:Shape = new Shape();
    shape.graphics.beginFill(FADE_COLOR, 1);
    shape.graphics.drawRect(0, 0, w, h);
    shape.graphics.endFill();
    shape.alpha = 0;
    stageRoot.addChild(shape);
    stageVeil = shape;

    hook();
  }

  static function build():Void
  {
    teardown();
    stageMode = false;

    cam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
    cam.bgColor = FlxColor.TRANSPARENT;
    // `false` = 最后加入，绘制在所有已有相机之上。Freeplay 自己的 `funnyCam` / `rankCamera`
    // 是它 create() 时才 add 的，所以每次转场都必须重新建一台，不能复用。
    FlxG.cameras.add(cam, false);

    hostRef = currentHost();

    final sprite:FlxSprite = new FlxSprite(0, 0);
    sprite.makeGraphic(TILE, TILE, FADE_COLOR);
    sprite.origin.set(0, 0);
    sprite.offset.set(0, 0);
    sprite.scale.set(Math.max(1, FlxG.width) / TILE, Math.max(1, FlxG.height) / TILE);
    sprite.scrollFactor.set(0, 0);
    sprite.active = false;
    sprite.alpha = 0;

    // ⚠ add 之后再指定相机：`FlxSubState.add()` 会把子状态自己的 `cameras` 灌给新成员。
    if (hostRef != null) hostRef.add(sprite);
    sprite.cameras = [cam];
    veil = sprite;

    hook();
  }

  static function buildOverlay(forStage:Bool):Void
  {
    if (forStage) buildStage() else build();
  }

  static function teardown():Void
  {
    pendingTeardown = false;

    if (veil != null)
    {
      if (hostRef != null) hostRef.remove(veil, true);
      veil.destroy();
      veil = null;
    }

    if (cam != null)
    {
      // 默认 `Destroy = true`：这台相机是本次转场临时造的，必须回收，
      // 否则每走一次转场就多一台全屏相机。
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
    stageVeil = null;
    stageMode = false;
    fallbackFrames = -1;

    hostRef = null;
    currentAlpha = 0;
    revealing = false;

    if (!running) unhook();
  }

  /** 上一次没接完的转场（比如连点两下），先清干净再开新的。 */
  static function finishPrevious():Void
  {
    running = false;
    holding = false;
    holdArmed = false;
    revealing = false;
    pendingCallback = null;
    teardown();
  }

  /**
   * 精灵挂在哪：有子状态就挂子状态（Freeplay 会关掉父 State 的 `persistentDraw`，
   * 挂在父 State 上的黑幕会跟着一起不画），否则挂当前 State。
   */
  static function currentHost():FlxGroup
  {
    final sub:Null<FlxSubState> = FlxG.state.subState;
    if (sub != null) return sub;
    return FlxG.state;
  }
}
