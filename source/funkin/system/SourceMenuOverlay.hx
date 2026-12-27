package funkin.system;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import openfl.display.BitmapData;

/**
 * 进入 / 退出 Psych / Codename 源码主菜单时的交叉淡出淡入过渡。
 *
 * 不是「先淡到黑再淡入」（那样中间会出现黑场断层），而是两套界面同时过渡：
 * 1. 切换前抓一张即将被切走的当前界面快照；
 * 2. 执行目标运行时的预加载、构造目标主菜单并切到目标 State；
 * 3. 把旧界面快照盖在最上层，同时下方是已经实时渲染好的新源码主菜单：
 *    - 旧界面快照 alpha 1 → 0 淡出；
 *    - 下方新主菜单在同一段时长内从 0 → 1 淡入（实时运行，动画/背景/音乐都在走）。
 *
 * 像素合成上等价于「即将切换的新界面淡入并覆盖旧界面」：没有黑场、没有硬切，
 * 过渡结束时露出一帧完全一致的新主菜单。
 */
class SourceMenuOverlay
{
  /** 交叉淡出淡入总时长。 */
  public static inline final DEFAULT_DURATION:Float = 0.6;

  static var snapshotSprite:Null<FlxSprite> = null;
  static var fadeTweens:Array<FlxTween> = [];

  /**
   * 抓图 → 预加载 → 切换 → 旧界面淡出 / 新界面淡入。
   *
   * @param preload 切换前执行的初始化（切换 CWD、初始化后端等）
   * @param build   构造目标 State
   * @param duration 过渡时长（秒）
   * @return 是否成功切换；预加载或构造失败时保留当前界面并返回 false
   */
  public static function switchTo(preload:Void->Void, build:Void->FlxState, ?duration:Float):Bool
  {
    final snapshot:Null<BitmapData> = captureScreen();
    try
    {
      if (preload != null) preload();
      final next:FlxState = build != null ? build() : null;
      if (next == null)
      {
        if (snapshot != null) snapshot.dispose();
        return false;
      }

      if (snapshot != null)
      {
        final total:Float = duration == null ? DEFAULT_DURATION : duration;
        FlxG.signals.postStateSwitch.addOnce(function()
        {
          beginCrossFade(snapshot, total);
        });
      }
      FlxG.switchState(next);
      return true;
    }
    catch (e:Dynamic)
    {
      trace('[SourceMenuOverlay] Failed to switch source menu: $e');
      if (snapshot != null) snapshot.dispose();
      return false;
    }
  }

  static function captureScreen():Null<BitmapData>
  {
    try
    {
      final window = FlxG.stage != null ? FlxG.stage.window : null;
      if (window == null) return null;
      final image = window.readPixels();
      if (image == null) return null;
      return BitmapData.fromImage(image);
    }
    catch (e:Dynamic)
    {
      trace('[SourceMenuOverlay] Snapshot unavailable: $e');
      return null;
    }
  }

  static function beginCrossFade(snapshot:BitmapData, duration:Float):Void
  {
    final state:FlxState = FlxG.state;
    if (state == null || snapshot == null)
    {
      if (snapshot != null) snapshot.dispose();
      return;
    }

    cleanupFade();

    // 旧界面快照覆盖在最上层：下面已经是实时渲染的新源码主菜单，旧界面淡出的同时新界面自然淡入。
    final snap:FlxSprite = new FlxSprite(0, 0);
    snap.loadGraphic(snapshot);
    snap.setGraphicSize(Math.max(1, Std.int(FlxG.width)), Math.max(1, Std.int(FlxG.height)));
    snap.updateHitbox();
    snap.origin.set(0, 0);
    snap.scrollFactor.set(0, 0);
    snap.alpha = 1;
    snap.zIndex = 100000;
    state.add(snap);
    snapshotSprite = snap;

    // 新 State 若支持按 zIndex 重排（MusicBeatState.refresh），立刻把快照顶到最上层。
    try
    {
      final refreshFn:Dynamic = Reflect.field(state, 'refresh');
      if (refreshFn != null) Reflect.callMethod(state, refreshFn, []);
    }
    catch (e:Dynamic) {}

    final safeDuration:Float = Math.max(0.05, duration);
    var tw:Null<FlxTween> = null;
    tw = FlxTween.tween(snap, {alpha: 0}, safeDuration, {
      ease: FlxEase.sineInOut,
      onComplete: function(_:FlxTween)
      {
        if (tw != null) fadeTweens.remove(tw);
        if (snapshotSprite == snap) snapshotSprite = null;
        disposeSprite(snap);
      }
    });
    if (tw != null) fadeTweens.push(tw);
  }

  static function cleanupFade():Void
  {
    for (tw in fadeTweens)
    {
      if (tw != null && tw.active) tw.cancel();
    }
    fadeTweens = [];

    if (snapshotSprite != null)
    {
      final s = snapshotSprite;
      snapshotSprite = null;
      disposeSprite(s);
    }
  }

  static function disposeSprite(sprite:FlxSprite):Void
  {
    if (sprite == null) return;
    try
    {
      if (FlxG.state != null && FlxG.state.members.contains(sprite))
        FlxG.state.remove(sprite, true);
      final graphic = sprite.graphic;
      sprite.destroy();
      if (graphic != null) FlxG.bitmap.remove(graphic);
    }
    catch (e:Dynamic) {}
  }
}
