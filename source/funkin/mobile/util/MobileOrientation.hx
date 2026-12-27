package funkin.mobile.util;

import flixel.FlxG;

/**
 * 移动端屏幕方向控制。
 *
 * 游戏主体（主菜单 / 选歌 / 游玩）保持传感器横屏；设置界面在移动端切换为竖屏，
 * 退出设置后恢复横屏。桌面端调用为空操作。
 */
class MobileOrientation
{
  /** 请求竖屏（true）或恢复横屏（false）。仅 Android 生效。 */
  public static function setPortrait(portrait:Bool):Void
  {
    #if android
    try
    {
      final setPortraitMethod:Null<Dynamic> = funkin.external.android.JNIUtil.createStaticMethod('funkin/util/ScreenUtil', 'setPortrait', '(I)V');
      if (setPortraitMethod != null) setPortraitMethod(portrait ? 1 : 0);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[MobileOrientation] Could not change orientation: $e');
    }
    #end
  }

  /** 当前游戏逻辑画布是否已经是竖屏比例（FullScreenScaleMode 下竖屏会拉高 FlxG.height）。 */
  public static function isLogicalPortrait():Bool
  {
    return FlxG.height > FlxG.width;
  }

  #if android
  private static var lastStageWidth:Int = -1;
  private static var lastStageHeight:Int = -1;
  private static var persistedMismatch:Bool = false;
  #end

  /**
   * 主动把逻辑画布同步到当前窗口的物理尺寸。
   *
   * 安卓上 `setRequestedOrientation()` 之后，SDK 窗口尺寸变化有时不会触发 FlxGame 的
   * `Event.RESIZE`（Activity 声明了 `configChanges=orientation|screenSize`，不会重建），
   * 导致物理屏已经竖过来了，`FlxG.width/height` 却还停在 16:9 横屏：
   * 设置页被居中黑边裁成中间一条，HaxeUI 的触摸坐标也全都对不上。
   * 这里比对 `stageWidth/stageHeight` 与当前逻辑画布，必要时主动走一遍
   * `scaleMode.onMeasure -> cameras.resize -> gameResized`，让布局和触摸自愈。
   *
   * @param force 即使尺寸没变也强制重新测量（等待竖屏超时后调用）。
   * @return 是否执行了重新测量。
   */
  public static function syncCanvasToStage(force:Bool = false):Bool
  {
    #if android
    final stage = FlxG.stage;
    if (stage == null || FlxG.scaleMode == null) return false;

    final sw:Int = stage.stageWidth;
    final sh:Int = stage.stageHeight;
    if (sw <= 0 || sh <= 0) return false;

    // 只自愈前端的 FullScreenScaleMode；CNE 等源码模式有自己的 ScaleMode。
    if (!Std.isOfType(FlxG.scaleMode, funkin.ui.FullScreenScaleMode)) return false;

    final stagePortrait:Bool = sh > sw;
    final logicalPortrait:Bool = FlxG.height > FlxG.width;
    final changed:Bool = sw != lastStageWidth || sh != lastStageHeight;
    final mismatch:Bool = stagePortrait != logicalPortrait;

    if (!force && !changed && (!mismatch || persistedMismatch)) return false;

    lastStageWidth = sw;
    lastStageHeight = sh;

    FlxG.resizeGame(sw, sh);
    @:privateAccess FlxG.cameras.resize();
    FlxG.signals.gameResized.dispatch(sw, sh);

    persistedMismatch = (sh > sw) != (FlxG.height > FlxG.width);
    return true;
    #else
    return false;
    #end
  }

  /**
   * 极端兜底：物理窗口已是竖屏、但 `FullScreenScaleMode` 因未知原因未能改写逻辑画布时，
   * 直接按屏幕宽高比把 `FlxG.height` 拉到竖屏，并同步 scaleMode 的缩放/偏移，
   * 保证 HaxeUI 的布局尺寸与 `MouseHelper` 的触摸坐标换算使用同一套数值。
   */
  public static function forceLogicalPortrait():Void
  {
    #if android
    final stage = FlxG.stage;
    if (stage == null) return;
    final sw:Int = stage.stageWidth;
    final sh:Int = stage.stageHeight;
    if (sw <= 0 || sh <= sw) return;

    final newHeight:Int = Math.ceil(FlxG.width * (sh / sw));
    if (newHeight <= FlxG.height) return;

    untyped FlxG.height = newHeight;

    if (FlxG.scaleMode != null)
    {
      FlxG.scaleMode.scale.set(sw / FlxG.width, sh / newHeight);
      FlxG.scaleMode.offset.set(0, 0);
    }

    if (FlxG.cameras != null && FlxG.cameras.list != null)
    {
      for (camera in FlxG.cameras.list)
      {
        if (camera != null && camera.zoom == 1) camera.setSize(FlxG.width, newHeight);
      }
    }

    @:privateAccess FlxG.cameras.resize();
    FlxG.signals.gameResized.dispatch(sw, sh);
    #end
  }
}
