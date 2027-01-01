package funkin.system;

import flixel.FlxState;
import funkin.ui.transition.SourceSlide;
import funkin.ui.transition.SwitchCurtain;

/**
 * 进入 / 退出 Psych / Codename 源码主菜单时的切换过渡。
 *
 * 底层使用 {@link SourceSlide}（整屏相机横向平移）：
 * 1. 直接执行切换：同步跑 `preload()`（初始化/切换后端、切 CWD）与 `build()`（构造目标主菜单），
 *    随即切根 State —— 没有纯色背景遮挡、没有旧界面滑出阶段；
 * 2. 目标 State `create()` 完成后，新界面从切换方向平移切入屏幕中央
 *（`leaving=false` 从右切入、`leaving=true` 从左切入）。
 */
class SourceMenuOverlay
{
  /** 兼容保留的旧参数（秒）；现在过渡节奏由 `Preferences.transitionSpeed` 统一控制。 */
  public static inline final DEFAULT_DURATION:Float = 0.6;

  /**
   * 带主题切换源码界面。
   *
   * @param preload 盖满后、切换前执行的初始化（初始化后端、切 CWD、绑键位等）
   * @param build 构造目标 State（返回 `null` 视为失败，自动揭开并回调 `onFailed`）
   * @param duration 兼容参数（传入则按 `duration / 0.8` 作为速度倍率）
   * @param theme `'psych'` / `'cne'` / `'source'`（主题色与文案）
   * @param leaving `true` 表示从源码菜单返回前端（面板文案改为「返回前端」）
   * @param onFailed 预加载/构造失败时的回调（用来清理 `sourceMenuReturnState` 等状态）
   */
  public static function switchToThemed(preload:Void->Void, build:Void->FlxState, ?duration:Float, theme:String = 'source', leaving:Bool = false, ?onFailed:Void->Void):Bool
  {
    final speed:Null<Float> = duration != null ? Math.max(0.35, Math.min(3.0, duration / 0.8)) : null;
    final cfg = SwitchCurtain.source(theme, leaving);
    // 直接切换（无纯色遮挡）：初始化 + 构造目标界面后立即切 State，新界面从侧边平移切入。
    return SourceSlide.run(cfg.dir, preload, build, onFailed, speed);
  }

  /** 原接口（不指定主题）：默认走 Source 主题。 */
  public static function switchTo(preload:Void->Void, build:Void->FlxState, ?duration:Float):Bool
  {
    return switchToThemed(preload, build, duration, 'source', false, null);
  }
}
