package funkin.ui.freeplay;

import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import funkin.graphics.shaders.GaussianBlurShader;
import openfl.filters.GlowFilter;

/**
 * A FlxTypedGroup for capsules that does drawing in batches. This prevents memory leaks due to too many assets being rendered.
 *
 * ⚠ 2026-12-01 起**不再按层交叉批绘**，改回 source-nf 的模型：每行自己 `draw()`。
 *
 * 原因（这是「整列行都看不到 / 位置全错」的真根因）：
 * `SongMenuItem.draw()` 是**唯一**把 `realX/realY` 落地成 `x/y` 的地方，也是**唯一**调用
 * `syncRowLayerPositions()` 把每一层钉回「组坐标 + 局部坐标」的地方（source-nf 的
 * `SongRect.draw()` 同样是 `this.y = ...` 在绘制期落地）。
 * 而旧的批绘 `draw()` 直接调 `capsule.members[layer].draw()`，**绕过了 `SongMenuItem.draw()`**
 * ⇒ 位置永远停在 `add()` 那一刻，滚动、选中位移、入场滑入全部不生效，
 * 层坐标也不会跟着组走。表现就是「只有顶部渐隐暗带，一条行都没有」。
 *
 * 现在只是把「置顶行最后画」这一条单独保留（选中行要压在邻行上面），
 * 其余全部交给 flixel 的正常绘制路径。
 */
@:nullSafety
class SongItemGroup extends FlxTypedGroup<SongMenuItem>
{
  var rankBlurredShader:GaussianBlurShader = new GaussianBlurShader(1);
  var favIconBlurredShader:GaussianBlurShader = new GaussianBlurShader(1.2);
  var weekTextFilter:GlowFilter = new GlowFilter(0xFF1A1C24, 1, 5, 5, 3.13, 1, true, true);

  /**
   * 画在最上面的那一行（当前选中的那行）。
   *
   * 不能靠调整 `members` 顺序 —— 下标就是选中索引（`members[0]` 是随机行），动一下就全错位。
   * 这里让它在其余行之后单独再画一次，效果等于整行压在其它行上面。
   */
  public var topCapsule:Null<SongMenuItem> = null;

  /** 复用数组，避免每帧新建（`draw()` 不会重入，静态数组够用）。 */
  static var renderList:Array<SongMenuItem> = [];

  #if hl
  // What the hell is the compiler about on here?
  override function recycle(?cls:Class<Dynamic>, ?factory:Void->Dynamic, force:Bool = false, revive:Bool = true):SongMenuItem
  #else
  override function recycle(?cls:Class<SongMenuItem>, ?factory:Void->SongMenuItem, force:Bool = false, revive:Bool = true):SongMenuItem
  #end
  {
    var capsule:SongMenuItem = super.recycle(#if hl cast #end cls, factory, force, revive);

    // 关卡标签（`weekText`）是旧胶囊的装饰：行卡片模式下它每帧被压成不可见，留一层
    // 发光滤镜纯属让每帧多算一次离屏尺寸。只在不走行卡片时才挂。
    if (!SongMenuItem.ROW_MODE) capsule.weekText.filters = [weekTextFilter];

    // 行卡片模式不靠模糊滤镜区分层级（那两枚 `GaussianBlurShader` 是给旧胶囊的「选中/未选中
    // 双份叠画」用的）。留着它们等于让每行每帧多算两次离屏模糊。
    if (SongMenuItem.ROW_MODE)
    {
      // `FlxSprite.shader` 在 @:nullSafety 下不可为 null，摘滤镜只能走 reflective 赋值。
      Reflect.setProperty(capsule.fakeBlurredRanking, 'shader', null);
      Reflect.setProperty(capsule.blurredRanking, 'shader', null);
      Reflect.setProperty(capsule.favIconBlurred, 'shader', null);
    }
    else
    {
      // Apply the same shader instance to some elements so that we can use one draw call to render multiple of them.
      capsule.fakeBlurredRanking.shader = rankBlurredShader;
      capsule.blurredRanking.shader = rankBlurredShader;
      capsule.favIconBlurred.shader = favIconBlurredShader;
    }

    return capsule;
  }

  @:access(flixel.FlxCamera)
  override function draw():Void
  {
    // 子对象若没显式挂相机，`getCamerasLegacy()` 会退回 `FlxG.camera`（主菜单那台，
    // 带视差 scroll / zoom）。绘制期间把它临时换成组的相机，和 flixel 自己的
    // `FlxCamera._defaultCameras` 语义一致，画完立刻还原。
    final oldDefaultCameras = FlxCamera._defaultCameras;
    if (_cameras != null)
    {
      FlxCamera._defaultCameras = _cameras;
    }

    final top:Null<SongMenuItem> = (topCapsule != null && topCapsule.exists && topCapsule.visible) ? topCapsule : null;

    if (top == null)
    {
      super.draw();
      FlxCamera._defaultCameras = oldDefaultCameras;
      return;
    }

    final list:Array<SongMenuItem> = renderList;
    list.resize(0);
    for (capsule in this.members)
    {
      if (capsule == null || capsule == top) continue;
      if (!capsule.exists || !capsule.visible) continue;
      list.push(capsule);
    }

    for (capsule in list)
    {
      capsule.draw();
    }

    // 置顶行最后画一次 —— 每一层都压在其它行之上。
    top.draw();

    FlxCamera._defaultCameras = oldDefaultCameras;
  }
}
