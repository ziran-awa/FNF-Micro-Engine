package funkin.ui.transition;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxState;
import funkin.Preferences;

/**
 * 源码界面（前端 / Psych / Codename）之间的切换转场：
 *
 * 1. 直接执行切换：同步跑 `preload()`（初始化/切换后端、切 CWD、键位）与 `build()`（构造目标 State），
 *    随即切根 State —— 没有纯色背景遮挡、没有旧界面滑出阶段；
 * 2. 新界面 `create()` 完成后，在目标 `draw()` 之前先把新界面所有相机摆到屏幕一侧，
 *    再用 `easeOutCubic` 平移切入到屏幕中央（约 0.22s）。
 *
 * 方向：`dir = +1`（前进：新界面从右侧切入）；`dir = -1`（返回：新界面从左侧切入）。
 * 失败（`build()` 返回 null 或抛异常）时保持当前界面不动，直接回调 `onFailed`。
 *
 * 实现要点：
 * - 平移的是 `FlxG.cameras.list` 中所有相机（Flixel 画面、HaxeUI-flixel 组件、Psych/CNE 源码菜单
 *   全部经相机渲染），只改 `camera.x`，不改 `scroll`/`zoom`；
 * - 跨 State 时 `cameras.reset()` 会销毁旧相机：在 `postStateSwitch`（目标 `create()` 之后、
 *   当帧 `draw()` 之前）重新记录新相机基准位置并先摆到入场起点，首帧就在屏幕外；
 * - 由 `FlxG.signals.preUpdate` 自驱，不依赖会被清掉的 `FlxTween`/`FlxTimer`。
 */
class SourceSlide
{
  static inline final PHASE_IDLE:Int = 0;
  static inline final PHASE_WAIT:Int = 1;
  static inline final PHASE_IN:Int = 2;

  static inline final IN_BASE:Float = 0.22;
  static inline final MAX_WAIT:Float = 6.0;

  static var phase:Int = PHASE_IDLE;
  static var hooked:Bool = false;
  static var dir:Int = 1;
  static var speedMul:Float = 1.0;
  static var elapsed:Float = 0;
  static var inDur:Float = IN_BASE;
  static var camBase:Map<FlxCamera, Float> = new Map();

  /**
   * 直接切换源码界面，并让新界面从侧边平移切入。
   *
   * @param direction `+1` 进入（新界面从右切入）；`-1` 返回（新界面从左切入）
   * @param preload 切换前同步执行的初始化（可空）
   * @param build 构造目标 State（返回 null 视为失败）
   * @param onFailed 失败回调（当前界面保持不变）
   * @param speedScale 速度倍率；不传读取 `Preferences.transitionSpeed`
   */
  public static function run(direction:Int, preload:Void->Void, build:Void->FlxState, ?onFailed:Void->Void, ?speedScale:Null<Float>):Bool
  {
    cancel();

    dir = direction >= 0 ? 1 : -1;
    speedMul = speedScale != null ? speedScale : preferenceSpeedScale();

    // 直接执行初始化与构造：不做滑动/遮罩过渡，失败时原界面保持不动。
    var next:Null<FlxState> = null;
    try
    {
      if (preload != null) preload();
      if (build != null) next = build();
    }
    catch (e:Dynamic)
    {
      trace('[SourceSlide] Switch failed: $e');
      next = null;
    }

    if (next == null)
    {
      if (onFailed != null)
      {
        try onFailed() catch (e:Dynamic) trace('[SourceSlide] onFailed error: $e');
      }
      return false;
    }

    if (speedMul <= 0)
    {
      // 转场速度 = 关闭：直接切，不做平移。
      SwitchCurtain.switchStateClean(() -> next);
      return true;
    }

    inDur = Math.max(0.06, IN_BASE * speedMul);
    elapsed = 0;
    camBase = new Map();

    FlxG.signals.postStateSwitch.add(onPostStateSwitch);
    hook();
    phase = PHASE_WAIT;

    SwitchCurtain.switchStateClean(() -> next);
    return true;
  }

  public static function cancel():Void
  {
    cleanup();
  }

  // ------------------------------------------------------------------
  // 流程
  // ------------------------------------------------------------------

  static function onPostStateSwitch():Void
  {
    if (phase != PHASE_WAIT) return;

    // 旧相机已被 `cameras.reset()` 销毁：重新记录新界面相机基准，并先摆到入场起点
    //（在当帧 draw 之前），避免新界面闪一帧在屏幕中央。
    camBase = new Map();
    applyOffset(dir * Math.max(1, FlxG.width));
    phase = PHASE_IN;
    elapsed = 0;
  }

  static function tick():Void
  {
    if (phase == PHASE_IDLE) return;
    final dt:Float = Math.max(0.0, Math.min(0.25, FlxG.elapsed));
    elapsed += dt;
    final w:Float = Math.max(1, FlxG.width);

    switch (phase)
    {
      case PHASE_WAIT:
        // 等待下一帧 `switchState` 完成（`postStateSwitch` 接手）；超时兜底清理。
        if (elapsed >= MAX_WAIT)
        {
          trace('[SourceSlide] Wait timeout, cancelling.');
          cleanup();
        }

      case PHASE_IN:
        final t:Float = Math.min(1.0, elapsed / Math.max(0.01, inDur));
        applyOffset(dir * w * (1 - easeOutCubic(t)));
        if (t >= 1.0)
        {
          applyOffset(0);
          cleanup();
        }
    }
  }

  static function cleanup():Void
  {
    if (hooked)
    {
      FlxG.signals.preUpdate.remove(tick);
      hooked = false;
    }
    FlxG.signals.postStateSwitch.remove(onPostStateSwitch);
    phase = PHASE_IDLE;
    elapsed = 0;

    // 还原相机 x 并清空基准表。
    for (cam in camBase.keys())
    {
      if (cam != null && FlxG.cameras.list.contains(cam))
      {
        cam.x = camBase.get(cam);
      }
    }
    camBase = new Map();
  }

  // ------------------------------------------------------------------
  // 相机平移
  // ------------------------------------------------------------------

  static function hook():Void
  {
    if (hooked) return;
    FlxG.signals.preUpdate.add(tick);
    hooked = true;
  }

  /** 把 `FlxG.cameras.list` 里所有相机设为「基准 x + offset」。 */
  static function applyOffset(offset:Float):Void
  {
    // 先给新出现的相机记基准位置（新 State 里的相机在首次遇到时记下原始 x）。
    for (cam in FlxG.cameras.list)
    {
      if (cam == null) continue;
      if (!camBase.exists(cam)) camBase.set(cam, cam.x);
    }

    for (cam in camBase.keys())
    {
      if (cam == null) continue;
      if (!FlxG.cameras.list.contains(cam)) continue;
      cam.x = camBase.get(cam) + offset;
    }
  }

  static function preferenceSpeedScale():Float
  {
    return switch (Preferences.transitionSpeed)
    {
      case 'Off': 0.0;
      case 'Fast': 0.65;
      case 'Slow': 1.4;
      default: 1.0;
    };
  }

  static function easeOutCubic(t:Float):Float
  {
    final p:Float = t - 1;
    return p * p * p + 1;
  }
}
