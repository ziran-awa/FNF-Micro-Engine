package funkin.ui.story;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import funkin.play.stage.Bopper;
import funkin.util.assets.FlxAnimationUtil;
import funkin.data.story.level.LevelData.LevelPropData;

class LevelProp extends Bopper
{
  public var propData(default, set):Null<LevelPropData> = null;

  /**
   * Whether the last self-repair attempt already failed, so `draw()` stops retrying every frame.
   */
  var repairFailed:Bool = false;

  function set_propData(value:LevelPropData):LevelPropData
  {
    // Only reset the prop if the asset path has changed.
    if (propData == null || !(thx.Dynamics.equals(value, propData)))
    {
      this.propData = value;

      this.visible = this.propData != null;
      danceEvery = this.propData?.danceEvery ?? 1.0;

      applyData();
    }

    return this.propData;
  }

  public function new(propData:LevelPropData)
  {
    super(propData.danceEvery);
    this.propData = propData;
  }

  public function playConfirm():Void
  {
    if (hasAnimation('confirm')) playAnimation('confirm', true, true);
  }

  /**
   * Whether the graphic this prop draws with has already been destroyed.
   *
   * A destroyed `FlxGraphic` makes flixel throw `Cannot queue <key>. This sprite was destroyed.`
   * from the draw phase, which kills the whole game, so it has to be caught before drawing.
   */
  public function isGraphicBroken():Bool
  {
    var graphic:Null<FlxGraphic> = this.frames == null ? null : this.frames.parent;
    return graphic == null || graphic.isDestroyed;
  }

  /**
   * 画之前兜底：贴图被销毁过就重建。
   *
   * 故事模式切周时会**复用**同一个 `LevelProp` 精灵（见 `Level.buildProps()`），而贴图是全局
   * 共享的 `FlxGraphic`：别的精灵释放它、引用计数归零时 flixel 会顺手把图销毁，这个精灵却还在
   * `levelProps` 组里继续被绘制，于是下一帧 `draw()` 直接抛
   * `Cannot queue assets/images/storymenu/props/xxx.png. This sprite was destroyed.` 并崩溃。
   * 与其猜是谁释放的，不如在自己身上判一次、重建一次：丢一帧描图远好过整个游戏退出。
   */
  override public function draw():Void
  {
    if (this.visible && this.propData != null && !repairFailed && isGraphicBroken())
    {
      repairGraphic();
    }

    super.draw();
  }

  function repairGraphic():Void
  {
    var assetPath:String = propData?.assetPath ?? '';
    trace('[LevelProp] 贴图已被销毁，正在重建道具：$assetPath');

    // 缓存里可能还躺着那个已销毁的对象（`FlxG.bitmap.add()` 会把同一个坏对象原样还回来），
    // 先把它从键表里踢掉，`Paths.getSparrowAtlas()` 才会真的重新读盘。
    var broken:Null<FlxGraphic> = this.frames == null ? null : this.frames.parent;
    if (broken != null && broken.isDestroyed) FlxG.bitmap.removeByKey(Paths.image(assetPath));

    applyData();
    pinGraphic();

    if (isGraphicBroken())
    {
      // 重建也失败（文件被删/图集损坏）：藏起来，别再带着坏贴图进绘制阶段。
      repairFailed = true;
      this.visible = false;
      trace('[LevelProp] 重建失败，已隐藏道具：$assetPath');
    }
  }

  /**
   * Pin the atlas graphic so flixel's reference counting never releases it.
   *
   * Props are few (one to three per level) and live for as long as the story menu does, but their
   * graphics are shared with every other sprite which loads the same file. Leaving them on the
   * default `destroyOnNoUse` schedule is what lets another sprite's release destroy the image
   * underneath this one.
   */
  function pinGraphic():Void
  {
    var graphic:Null<FlxGraphic> = this.frames == null ? null : this.frames.parent;
    if (graphic == null) return;

    graphic.persist = true;
    graphic.destroyOnNoUse = false;
  }

  function applyData():Void
  {
    if (propData == null)
    {
      this.visible = false;
      return;
    }
    else
    {
      this.visible = true;
    }

    // Reset animation state.
    this.shouldAlternate = null;
    // A slot reused from a static prop keeps `active = false`, which would freeze its dance.
    this.active = true;
    // A fresh asset deserves a fresh repair attempt.
    this.repairFailed = false;

    var isAnimated:Bool = propData.animations.length > 0;
    if (isAnimated)
    {
      // Initalize sprite frames.
      // Sparrow atlas only LEL.
      this.frames = Paths.getSparrowAtlas(propData.assetPath);
    }
    else
    {
      // Initalize static sprite.
      this.loadGraphic(Paths.image(propData.assetPath));

      // Disables calls to update() for a performance boost.
      this.active = false;
    }

    if (this.frames == null || this.frames.numFrames == 0)
    {
      trace('ERROR: Could not build texture for level prop (${propData.assetPath}).');
      return;
    }

    pinGraphic();

    var scale:Float = propData.scale * (propData.isPixel ? 6 : 1);
    this.scale.set(scale, scale);
    this.antialiasing = !propData.isPixel;
    this.alpha = propData.alpha;
    this.x = propData.offsets[0];
    this.y = propData.offsets[1];
    this.flipX = propData.flipX;
    this.flipY = propData.flipY;

    FlxAnimationUtil.addAtlasAnimations(this, propData.animations);
    for (propAnim in propData.animations)
    {
      this.setAnimationOffsets(propAnim.name, propAnim.offsets[0], propAnim.offsets[1]);
    }

    if (propData.startingAnimation != "" && this.hasAnimation(propData.startingAnimation))
    {
      this.playAnimation(propData.startingAnimation, true);
    }
    else
    {
      this.dance();
      this.animation.paused = true;
    }
  }

  public static function build(propData:Null<LevelPropData>):Null<LevelProp>
  {
    if (propData == null) return null;

    return new LevelProp(propData);
  }
}
