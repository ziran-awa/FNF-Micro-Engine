package funkin.ui.transition;

import flixel.FlxG;
import flixel.addons.transition.FlxTransitionableState;
import flixel.util.typeLimit.NextState;
import funkin.Paths;
import funkin.Preferences;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.text.TextField;
import openfl.text.TextFormat;

typedef CurtainConfig =
{
  /** 切场时居中的一行简短名称（例如「Psych 源码引擎」）。 */
  label:String,
  /** 纯色幕颜色（0xRRGGBB），扁平纯色不渐变。 */
  color:Int,
  /** 横向平移方向：`1` = 从右切入、向左滑出（前进）；`-1` = 从左切入、向右滑出（返回）。 */
  dir:Int
}

/**
 * 跨 State / 原地切换的扁平纯色幕转场（切换引擎、进出源码界面用）：
 *
 * 1. 整屏纯色色板横向平移切入盖住当前界面（`easeOutCubic`，约 0.16s），只带一行居中的
 *    简短名称——没有渐变/网格/扫光/卡片/进度条/百分比/滚动字幕；前进从右切入，返回从左切入；
 * 2. 完全盖满后执行 `onCovered`（切引擎、初始化后端、切 State 等）；
 * 3. 目标就绪后色板沿同方向继续滑出（`easeInCubic`，约 0.18s）露出新界面，连贯收口。
 *
 * 可靠性（与 `FlatWipe` 同源）：
 * - 挂在 `FlxG.stage` 上：`FlxG.switchState()` 重置相机、销毁旧 State 都不影响它；
 * - 挂在 `FlxG.signals.preUpdate` 自驱：不走 `FlxTween` / `FlxTimer` 全局管理器，不会被清理杀掉；
 * - 兜底：`holdUntilRevealed` 有 `MAX_HOLD` 秒超时自动揭开；`transitionSpeed = Off` 直接执行动作；
 * - 窗口尺寸变化（如手机恢复横屏）时自动重排；覆盖/停留期间拦截鼠标触摸；
 * - `isHolding()` / `scheduleReveal()` 保留给旧调用方（Freeplay 旧分支）兼容。
 */
class SwitchCurtain
{
  static inline final COVER_BASE:Float = 0.16;
  static inline final REVEAL_BASE:Float = 0.18;
  static inline final MAX_HOLD:Float = 4.5;

  static inline final PHASE_IDLE:Int = 0;
  static inline final PHASE_COVER:Int = 1;
  static inline final PHASE_HOLD:Int = 2;
  static inline final PHASE_REVEAL:Int = 3;

  static var phase:Int = PHASE_IDLE;
  static var hooked:Bool = false;

  static var cfg:CurtainConfig = null;
  static var onCovered:Null<Void->Void> = null;
  static var holdUntilRevealed:Bool = false;
  static var autoRevealDelay:Float = 0.12;
  static var speedMul:Float = 1.0;

  static var phaseTime:Float = 0;
  static var coverDur:Float = COVER_BASE;
  static var revealDur:Float = REVEAL_BASE;
  static var revealDelayPending:Float = -1;
  static var revealDelayDuration:Float = -1;

  static var switchedOnce:Bool = false;
  static var framesAfterSwitch:Int = -1;

  static var lastW:Float = -1;
  static var lastH:Float = -1;

  // ---- Stage 显示树（只有：输入拦截板 + 单块纯色色板 + 一行名称）----
  static var stageRoot:Null<Sprite> = null;
  static var blocker:Null<Sprite> = null;
  static var panel:Null<Sprite> = null;
  static var panelFill:Null<Shape> = null;
  static var labelField:Null<TextField> = null;

  static var fontFamily:String = null;
  static var fontEmbedded:Bool = false;

  // ------------------------------------------------------------------
  // 主题预设（纯色 + 简短中文名称）
  // ------------------------------------------------------------------

  /** 进出 Psych / Codename / 源码界面。`leaving` = 从源码菜单返回前端。 */
  public static function source(kind:String, ?leaving:Bool = false):CurtainConfig
  {
    switch (kind)
    {
      case 'psych':
        return {label: (leaving == true) ? '主界面' : 'Psych 源码', color: 0x6F45E8, dir: (leaving == true) ? -1 : 1};
      case 'cne':
        return {label: (leaving == true) ? '主界面' : 'Codename 源码', color: 0xD96A1F, dir: (leaving == true) ? -1 : 1};
      default:
        return {label: (leaving == true) ? '主界面' : '源码引擎', color: 0x2F6AD6, dir: (leaving == true) ? -1 : 1};
    }
  }

  /** 设置页切换全局运行引擎。 */
  public static function engineSwitch(mode:String):CurtainConfig
  {
    switch (mode)
    {
      case 'codename':
        return {label: 'Codename 引擎', color: 0xD96A1F, dir: 1};
      case 'psychsource':
        return {label: 'Psych 源码引擎', color: 0x6F45E8, dir: 1};
      default:
        return {label: '本体引擎', color: 0x2F6AD6, dir: 1};
    }
  }

  // ------------------------------------------------------------------
  // 公开 API
  // ------------------------------------------------------------------

  public static function isActive():Bool
  {
    return phase != PHASE_IDLE;
  }

  /** 色板已盖满、正在等待揭开（`reveal()` 或自动揭开）。 */
  public static function isHolding():Bool
  {
    return phase == PHASE_HOLD || phase == PHASE_REVEAL;
  }

  /**
   * 运行一次「纯色幕横向平移切入盖住 → 盖满后执行 `onCovered` → 色板沿同方向滑出揭开」转场。
   *
   * @param cfg 主题配置（纯色 + 名称）
   * @param onCovered 完全盖满时执行（切引擎 / 初始化后端 / 切 State）
   * @param holdUntilRevealed `true` = 等外部调 `reveal()`（有 `MAX_HOLD` 兜底）；
   *        `false` = 盖满执行 `onCovered` 后自动揭开（跨 State 时等目标 `create()` 完成 + 2 帧）
   * @param autoRevealDelay 自动揭开的额外延迟（秒，会乘以转场速度倍率）
   * @param speedScale 覆盖 `Preferences.transitionSpeed` 的速度倍率；不传则读用户设置
   */
  public static function run(cfg:CurtainConfig, ?onCovered:Void->Void, holdUntilRevealed:Bool = false, autoRevealDelay:Float = 0.12, ?speedScale:Null<Float>):Bool
  {
    cancel();
    if (cfg == null) return false;

    SwitchCurtain.cfg = cfg;
    SwitchCurtain.onCovered = onCovered;
    SwitchCurtain.holdUntilRevealed = holdUntilRevealed;
    SwitchCurtain.autoRevealDelay = Math.max(0.0, autoRevealDelay);

    speedMul = speedScale != null ? speedScale : preferenceSpeedScale();
    if (speedMul <= 0)
    {
      // 「转场速度 = 关闭」：不显示动画，直接执行动作，零残留。
      SwitchCurtain.cfg = null;
      SwitchCurtain.onCovered = null;
      if (onCovered != null)
      {
        try onCovered() catch (e:Dynamic) trace('[SwitchCurtain] onCovered failed (instant): $e');
      }
      return true;
    }

    coverDur = Math.max(0.06, COVER_BASE * speedMul);
    revealDur = Math.max(0.06, REVEAL_BASE * speedMul);
    phaseTime = 0;
    revealDelayPending = -1;
    revealDelayDuration = -1;
    switchedOnce = false;
    framesAfterSwitch = -1;

    buildStageObjects();
    FlxG.signals.postStateSwitch.add(onPostStateSwitch);
    phase = PHASE_COVER;
    hook();
    applyVisual();
    return true;
  }

  /** 提前排程揭开（挂在本类自己的 `preUpdate` 计时上，不会被 `FlxTimer` 清理打断）。 */
  public static function scheduleReveal(delay:Float, ?duration:Float):Void
  {
    if (phase != PHASE_HOLD) return;
    revealDelayPending = Math.max(0.0, delay);
    revealDelayDuration = duration != null ? duration : revealDur;
  }

  public static function reveal(?duration:Float):Void
  {
    if (phase == PHASE_IDLE || phase == PHASE_REVEAL) return;
    phase = PHASE_REVEAL;
    phaseTime = 0;
    revealDelayPending = -1;
    if (duration != null) revealDur = Math.max(0.05, duration);
    else revealDur = Math.max(0.06, REVEAL_BASE * speedMul);
    if (blocker != null) blocker.visible = false;
    applyVisual();
  }

  public static function cancel():Void
  {
    phase = PHASE_IDLE;
    phaseTime = 0;
    onCovered = null;
    revealDelayPending = -1;
    switchedOnce = false;
    framesAfterSwitch = -1;
    FlxG.signals.postStateSwitch.remove(onPostStateSwitch);
    teardownStageObjects();
    unhook();
  }

  /**
   * 干净的跨根 State 切换：
   * - 跳过旧 State 的 `transOut`（仅在 `hasTransOut` 为真时设 `skipNextTransOut`，避免标记泄漏）；
   * - 清掉 `persistentUpdate / persistentDraw`（`switchState()` 不走 `close()`，旧 State 留着 true 会叠画）；
   * - 按目标真实类型跳过 `transIn`（只对 `FlxTransitionableState` 设静态标记）。
   */
  public static function switchStateClean(next:NextState):Void
  {
    final current:Null<flixel.FlxState> = FlxG.state;
    if (current != null)
    {
      if (Std.isOfType(current, FlxTransitionableState))
      {
        final ts:FlxTransitionableState = cast current;
        if (ts.hasTransOut) FlxTransitionableState.skipNextTransOut = true;
      }
      current.persistentUpdate = false;
      current.persistentDraw = false;
    }

    FlxG.signals.preStateCreate.addOnce(function(created:flixel.FlxState):Void
    {
      if (Std.isOfType(created, FlxTransitionableState)) FlxTransitionableState.skipNextTransIn = true;
    });

    FlxG.switchState(next);
  }

  // ------------------------------------------------------------------
  // 驱动
  // ------------------------------------------------------------------

  static function preferenceSpeedScale():Float
  {
    final scale:Float = switch (Preferences.transitionSpeed)
    {
      case 'Off': 0.0;
      case 'Fast': 0.65;
      case 'Slow': 1.4;
      default: 1.0;
    };
    return scale;
  }

  static function onPostStateSwitch():Void
  {
    switchedOnce = true;
    framesAfterSwitch = 0;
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

  static function tick():Void
  {
    if (phase == PHASE_IDLE) return;
    final dt:Float = Math.max(0.0, Math.min(0.25, FlxG.elapsed));
    phaseTime += dt;

    if (framesAfterSwitch >= 0) framesAfterSwitch++;

    // 屏幕尺寸/旋转改变时重建舞台布局。
    final stage:Null<Stage> = FlxG.stage;
    if (stage != null)
    {
      if (Math.abs(stage.stageWidth - lastW) > 0.5 || Math.abs(stage.stageHeight - lastH) > 0.5)
      {
        buildStageObjects();
        applyVisual();
      }
    }

    switch (phase)
    {
      case PHASE_COVER:
        final t:Float = coverDur <= 0 ? 1.0 : Math.min(1.0, phaseTime / coverDur);
        applyVisual();

        if (t >= 1.0)
        {
          phase = PHASE_HOLD;
          phaseTime = 0;
          final action:Null<Void->Void> = onCovered;
          onCovered = null;
          if (action != null)
          {
            try
            {
              action();
            }
            catch (e:Dynamic)
            {
              trace('[SwitchCurtain] onCovered failed: $e');
              reveal(0.18);
            }
          }
          applyVisual();
        }

      case PHASE_HOLD:
        if (revealDelayPending >= 0)
        {
          revealDelayPending -= dt;
          if (revealDelayPending <= 0)
          {
            reveal(revealDelayDuration > 0 ? revealDelayDuration : revealDur);
            return;
          }
        }
        else if (!holdUntilRevealed)
        {
          // 跨根 State 时至少等目标 create() 完成（postStateSwitch）+ 2 帧；原地切换等 autoRevealDelay。
          final stateReady:Bool = switchedOnce ? (framesAfterSwitch >= 2) : (phaseTime >= autoRevealDelay * speedMul);
          if (stateReady && phaseTime >= autoRevealDelay * speedMul)
          {
            reveal(revealDur);
            return;
          }
        }

        if (phaseTime >= MAX_HOLD)
        {
          trace('[SwitchCurtain] Hold timeout reached, auto-revealing.');
          reveal(revealDur);
          return;
        }
        applyVisual();

      case PHASE_REVEAL:
        final t:Float = revealDur <= 0 ? 1.0 : Math.min(1.0, phaseTime / revealDur);
        applyVisual();

        if (t >= 1.0)
        {
          cancel();
        }
    }
  }

  // ------------------------------------------------------------------
  // 绘制与布局：单块纯色面板 + 一行居中名称，整屏横向平移
  // ------------------------------------------------------------------

  static function buildStageObjects():Void
  {
    final stage:Null<Stage> = FlxG.stage;
    if (stage == null)
    {
      teardownStageObjects();
      return;
    }

    if (stageRoot == null)
    {
      stageRoot = new Sprite();
      stageRoot.mouseEnabled = false;
      stageRoot.mouseChildren = true;
      stage.addChild(stageRoot);

      // 覆盖期拦截鼠标/触摸，防止连点穿透到底下的界面（`blocker` 自身有填充才会命中）。
      blocker = new Sprite();
      blocker.mouseEnabled = true;
      blocker.mouseChildren = false;
      blocker.graphics.beginFill(0x000000, 0.002);
      blocker.graphics.drawRect(0, 0, 10, 10);
      blocker.graphics.endFill();
      stageRoot.addChild(blocker);

      panel = new Sprite();
      panel.mouseEnabled = false;
      panel.mouseChildren = false;
      panelFill = new Shape();
      panel.addChild(panelFill);
      labelField = makeField('', 38, 0xFFFFFFFF, true);
      panel.addChild(labelField);
      stageRoot.addChild(panel);
    }
    else
    {
      // 尺寸变了，确保仍挂在 stage 末尾（最上层）。
      if (stageRoot.parent != stage) stage.addChild(stageRoot);
      else stage.addChild(stageRoot);
    }

    resolveFont();

    final w:Float = Math.max(1, stage.stageWidth);
    final h:Float = Math.max(1, stage.stageHeight);
    lastW = w;
    lastH = h;

    final u:Float = Math.max(0.55, Math.min(2.2, Math.min(w / 1280.0, h / 720.0)));
    final color:Int = cfg != null ? (cfg.color & 0xFFFFFF) : 0x2F6AD6;

    // 纯色整屏底色。
    final g:openfl.display.Graphics = panelFill.graphics;
    g.clear();
    g.beginFill(color, 1);
    g.drawRect(0, 0, w, h);
    g.endFill();

    labelField.defaultTextFormat = new TextFormat(fontFamily, Std.int(Math.max(20, Math.round(38 * u))), 0xFFFFFF, true);
    labelField.embedFonts = fontEmbedded;
    labelField.text = cfg != null ? cfg.label : '';
    labelField.width = w;
    labelField.height = Math.round(56 * u);
    labelField.x = 0;
    labelField.y = Math.round(h * 0.5 - labelField.height * 0.5);

    if (blocker != null)
    {
      blocker.visible = true;
      blocker.scaleX = w / 10;
      blocker.scaleY = h / 10;
    }
  }

  static function teardownStageObjects():Void
  {
    if (stageRoot != null)
    {
      if (stageRoot.parent != null) stageRoot.parent.removeChild(stageRoot);
      stageRoot = null;
    }
    blocker = null;
    panel = null;
    panelFill = null;
    labelField = null;
  }

  static function applyVisual():Void
  {
    if (stageRoot == null || panel == null) return;
    final stage:Null<Stage> = FlxG.stage;
    final w:Float = stage != null ? stage.stageWidth : 1280;
    final h:Float = stage != null ? stage.stageHeight : 720;

    final dir:Int = (cfg != null && cfg.dir != 0) ? (cfg.dir > 0 ? 1 : -1) : 1;
    var x:Float = 0;

    switch (phase)
    {
      case PHASE_COVER:
        final t:Float = coverDur <= 0 ? 1.0 : Math.min(1.0, phaseTime / coverDur);
        x = dir * (1 - easeOutCubic(t)) * w;
        if (blocker != null) blocker.visible = true;

      case PHASE_HOLD:
        x = 0;
        if (blocker != null) blocker.visible = true;

      case PHASE_REVEAL:
        final t:Float = revealDur <= 0 ? 1.0 : Math.min(1.0, phaseTime / revealDur);
        x = -dir * easeInCubic(t) * w;
        if (blocker != null) blocker.visible = false;

      default:
        x = 0;
    }

    panel.x = x;
    panel.y = 0;

    // 名称在面板内居中（不额外做透明度/缩放动画）。
    if (labelField != null)
    {
      labelField.x = 0;
      labelField.y = Math.round(h * 0.5 - labelField.height * 0.5);
      labelField.width = w;
    }
  }

  static function makeField(text:String, size:Int, color:Int, bold:Bool):TextField
  {
    resolveFont();
    final f:TextField = new TextField();
    f.selectable = false;
    f.mouseEnabled = false;
    f.embedFonts = fontEmbedded;
    f.wordWrap = false;
    f.multiline = false;
    f.defaultTextFormat = new TextFormat(fontFamily, size, color, bold);
    f.text = text;
    return f;
  }

  static function resolveFont():Void
  {
    if (fontFamily != null) return;
    fontFamily = Paths.UI_FONT_FAMILY;
    fontEmbedded = false;
    try
    {
      final font:Null<openfl.text.Font> = openfl.utils.Assets.getFont(Paths.uiFont());
      if (font != null && font.fontName != null && font.fontName.length > 0)
      {
        fontFamily = font.fontName;
        fontEmbedded = true;
      }
    }
    catch (e:Dynamic) {}
  }

  static function easeInCubic(t:Float):Float
  {
    return t * t * t;
  }

  static function easeOutCubic(t:Float):Float
  {
    final p:Float = t - 1;
    return p * p * p + 1;
  }
}
