package funkin.ui.freeplay;

import flixel.group.FlxSpriteGroup;
import funkin.graphics.FunkinSprite;
import funkin.graphics.shaders.HSVShader;

@:nullSafety
class DifficultyStars extends FlxSpriteGroup
{
  /**
   * Internal handler var for difficulty... ranges from 0... to 15
   * 0 is 1 star... 15 is 0 stars!
   */
  var curDifficulty(default, set):Int = 0;

  /**
   * Range between 0 and 15
   */
  public var difficulty(default, set):Int = 1;

  public var stars:FunkinSprite;

  public var flames:FreeplayFlames;

  var hsvShader:HSVShader;

  public function new(x:Float, y:Float)
  {
    super(x, y);

    hsvShader = new HSVShader();

    flames = new FreeplayFlames(0, 0);

    stars = FunkinSprite.createTextureAtlas(0, 0, "freeplay/freeplayStars");
    stars.anim.play("diff stars");

    add(flames);
    add(stars);

    stars.shader = hsvShader;

    for (memb in flames.members)
      memb.shader = hsvShader;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // "loops" the current animation
    // for clarity, the animation file looks like
    // frame : stars
    // 0-99: 1 star
    // 100-199: 2 stars
    // ......
    // 1300-1499: 15 stars
    // 1500 : 0 stars
    if (curDifficulty < 15 && stars.anim.curAnim.curFrame >= (curDifficulty + 1) * 100)
    {
      stars.anim.play("diff stars", true, false, curDifficulty * 100);
    }
  }

  function set_difficulty(value:Int):Int
  {
    // `value` 是谱面的 `difficultyRating`（0~15）：0 = 不显示星，1~15 = 1~15 颗星。
    // `curDifficulty` 是 0 基的动画帧序号（起始帧 = curDifficulty * 100），15 对应那个
    // 「0 颗星」的空帧。
    //
    // 原来的 `else { difficulty = 15; curDifficulty = difficulty - 1; }` **先覆盖了
    // difficulty 再拿它算 curDifficulty**，于是不管传几颗星都落到 14（15 颗星），
    // 星数看起来永远是满的。改成一律用入参 `value` 计算。
    if (value <= 0)
    {
      difficulty = 0;
      curDifficulty = 15;
    }
    else if (value >= 15)
    {
      difficulty = 15;
      curDifficulty = 14;
    }
    else
    {
      difficulty = value;
      curDifficulty = value - 1;
    }

    flameCheck();

    return difficulty;
  }

  public function flameCheck():Void
  {
    if (difficulty > 10) flames.flameCount = difficulty - 10;
    else
      flames.flameCount = 0;
  }

  /**
   * 整体缩放到指定高度（歌曲详情面板里的小号星级用）。
   *
   * `FlxSpriteGroup` 自身没有 `scale`，所以要逐个成员设；星星与火焰用同一个倍率，
   * 火焰的落点相对星星才不会跑偏。`stars` 还没取到帧（高度为 0）时直接放弃，
   * 否则会算出一个天文数字级别的倍率。
   *
   * **必须用 `frameHeight` 而不是 `height`**：`height` 是缓存的命中框
   * （`updateHitbox()` 之后 = `scale.y * frameHeight`），拿它算出来的是「上一次缩放后的高」，
   * 于是第二次调用会得到 factor = 1、把缩放还原掉 —— 一切难度就大小抖一下。
   * `frameHeight` 始终是图集帧的原始高度，跟 scale 无关。
   */
  public function scaleToHeight(targetHeight:Float):Void
  {
    final sourceHeight:Float = stars.frameHeight;
    if (sourceHeight <= 1) return;

    final factor:Float = targetHeight / sourceHeight;
    if (!Math.isFinite(factor) || factor <= 0) return;

    stars.scale.set(factor, factor);

    for (member in flames.members)
    {
      if (member == null) continue;
      member.scale.set(factor, factor);
    }
  }

  function set_curDifficulty(value:Int):Int
  {
    curDifficulty = value;

    if (curDifficulty == 15)
    {
      stars.anim.play("diff stars", true, false, 1500);
      stars.anim.pause();
    }
    else
    {
      stars.anim.curAnim.curFrame = Std.int(curDifficulty * 100);
      stars.anim.play("diff stars", true, false, curDifficulty * 100);
    }

    return curDifficulty;
  }
}
