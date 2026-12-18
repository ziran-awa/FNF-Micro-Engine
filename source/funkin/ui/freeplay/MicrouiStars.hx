package funkin.ui.freeplay;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import openfl.Assets;
import funkin.Paths;

/**
 * `microui` 风格的星级条。
 *
 * 一排 10 个槽位：底槽铺 `microui/freeplay/star.png`（白星 + 黑描边），评分把**前面**
 * N 个槽位换成 `microui/freeplay/bluestar.png`（同形状的蓝星）。评分超过 10 时按满星算。
 *
 * 两张图尺寸（50×50）与内容包围盒（2,4 → 48,46）完全一致，所以蓝星可以直接盖在白星同一个
 * 坐标上，不会出现"点亮之后星尖错位"的问题。
 *
 * 用法与老组件 {@link DifficultyStars} 一致：`new` 出来 `add()` 进面板，再 `setStarHeight()`
 * + `rating = n`。区别是这里不再有火焰（`FreeplayFlames`），microui 的白描边风格和那团
 * 卡通火苗放一起很别扭。
 *
 * 成员坐标是 FlxSpriteGroup 的**局部**坐标（0 起排），由 group 的 x/y 整体平移。
 */
class MicrouiStars extends FlxSpriteGroup
{
  static inline final ICON_EMPTY:String = 'microui/freeplay/star';
  static inline final ICON_FULL:String = 'microui/freeplay/bluestar';

  /** 槽位数量。评分 0~{@link SLOT_COUNT} 一一对应，超出按满星。 */
  public static inline final SLOT_COUNT:Int = 10;

  /**
   * 相邻两颗星的水平步进占单颗边长的比例。
   * 小于 1 是故意的：microui 的星四周各留了 2px 透明边，按比例收紧才不会显得稀稀拉拉。
   */
  static inline final STEP_RATIO:Float = 0.86;

  /** 资源缺失时退回代码画的星（白 / 蓝），至少能看出评分。 */
  static inline final FALLBACK_EMPTY:Int = 0xFFFFFFFF;
  static inline final FALLBACK_FULL:Int = 0xFF008EFF;

  static var emptyGraphic:Null<FlxGraphic> = null;
  static var emptyMissing:Bool = false;
  static var fullGraphic:Null<FlxGraphic> = null;
  static var fullMissing:Bool = false;

  var emptyStars:Array<FlxSprite> = [];
  var fullStars:Array<FlxSprite> = [];

  /**
   * 整条是否显示。
   *
   * 组自己的 `visible` 虽然会同步给子对象（`FlxSpriteGroup.set_visible()` 里有
   * `transformChildren`），但 {@link applyRating} 之后会按评分逐个重写成员的 `visible`，
   * 于是"组藏起来了、改一次评分又冒出来"。所以整条的显隐状态单独记一份，两边都看它。
   */
  var shown:Bool = true;

  /** 单颗星的边长（像素）。由 {@link setStarHeight} 改。 */
  var starSize:Float = 20;

  /** 评分：0 = 全白，10 = 全蓝。 */
  public var rating(default, set):Int = 0;

  public function new(x:Float = 0, y:Float = 0)
  {
    super(x, y);

    final empty:Null<FlxGraphic> = iconEmpty();
    final full:Null<FlxGraphic> = iconFull();

    if (empty == null && full == null)
    {
      trace(' WARNING '.warning() + '[MicrouiStars] 拿不到星形贴图，星级条留空。');
      return;
    }

    // 只缺一张时用另一张顶着、靠 `color` 染色区分：`FlxSprite` 的 `color` 是乘算，
    // 白色剪影染成蓝/白都不会有偏差。否则缺一张就整条只剩白星（"十颗空星"那次就是它）。
    final baseGraphic:Null<FlxGraphic> = empty != null ? empty : full;
    final litGraphic:Null<FlxGraphic> = full != null ? full : empty;

    for (i in 0...SLOT_COUNT)
    {
      // 先加白星（底槽），再加蓝星（覆盖层）：绘制顺序就是成员顺序。
      final base:FlxSprite = new FlxSprite(0, 0, baseGraphic);
      if (empty == null) base.color = 0xFFFFFFFF;
      base.active = false;
      add(base);
      emptyStars.push(base);

      final lit:FlxSprite = new FlxSprite(0, 0, litGraphic);
      if (full == null) lit.color = 0xFF008EFF;
      lit.active = false;
      lit.visible = false;
      add(lit);
      fullStars.push(lit);
    }

    setStarHeight(starSize);
    applyRating();
  }

  /**
   * 设定单颗星的高度，其余（宽度、间距、整排宽度）按比例跟着变。
   *
   * 面板会反复调用（切歌 / 面板尺寸变化），所以这里必须**用 `frameHeight` 而不是
   * `height`** —— 后者是缩放后的命中框，拿它当基准会越缩越小。
   *
   * 子对象坐标是**世界坐标**（`FlxSpriteGroup.add()` 时已经把自己的 x/y 加进去了，
   * 之后组移动也是靠 `transformChildren()` 平移子对象）。所以这里必须以 `x / y` 为基准，
   * 写成 `setPosition(i * step, 0)` 会把整排星甩到屏幕左上角。
   */
  public function setStarHeight(height:Float):Void
  {
    if (height <= 1) return;

    starSize = height;

    for (i in 0...SLOT_COUNT)
    {
      final step:Float = starSize * STEP_RATIO;

      if (i < emptyStars.length && emptyStars[i] != null)
      {
        final star:FlxSprite = emptyStars[i];
        star.setGraphicSize(Std.int(starSize), Std.int(starSize));
        star.updateHitbox();
        star.setPosition(x + i * step, y);
      }

      if (i < fullStars.length && fullStars[i] != null)
      {
        final star:FlxSprite = fullStars[i];
        star.setGraphicSize(Std.int(starSize), Std.int(starSize));
        star.updateHitbox();
        star.setPosition(x + i * step, y);
      }
    }
  }

  /**
   * 整排占的宽度（像素）。外部排版用这个，别去读 `width`（FlxSpriteGroup 没有可靠的宽度）。
   */
  public var displayWidth(get, never):Float;

  function get_displayWidth():Float
  {
    if (emptyStars.length == 0) return 0;
    return starSize + (SLOT_COUNT - 1) * (starSize * STEP_RATIO);
  }

  /** 单颗星的边长。 */
  public var starHeight(get, never):Float;

  function get_starHeight():Float
  {
    return starSize;
  }

  function set_rating(value:Int):Int
  {
    rating = Std.int(Math.max(0, Math.min(SLOT_COUNT, value)));
    applyRating();
    return rating;
  }

  function applyRating():Void
  {
    for (i in 0...SLOT_COUNT)
    {
      final lit:Bool = shown && i < rating;

      if (i < fullStars.length && fullStars[i] != null) fullStars[i].visible = lit;
      if (i < emptyStars.length && emptyStars[i] != null) emptyStars[i].visible = shown && !lit;
    }
  }

  /**
   * 显示 / 隐藏整条星。
   *
   * 和继承来的 `visible` 的区别：这里会把成员的显隐按评分重算一遍，保证"藏起来"之后
   * 再改 `rating` 也不会把星顶出来。
   */
  public function setShown(value:Bool):Void
  {
    if (shown == value) return;

    shown = value;
    visible = value;
    applyRating();
  }

  /* ===================== 贴图 ===================== */

  /** 底槽白星，外部（歌曲栏）想直接用同一张图时调这个。 */
  public static function iconEmpty():Null<FlxGraphic>
  {
    final cached:Null<FlxGraphic> = emptyGraphic;
    if (cached != null && !cached.isDestroyed) return cached;
    if (emptyMissing) return fallback(FALLBACK_EMPTY);

    emptyGraphic = loadIcon(ICON_EMPTY);
    if (emptyGraphic == null)
    {
      emptyMissing = true;
      return fallback(FALLBACK_EMPTY);
    }

    return emptyGraphic;
  }

  /** 点亮用蓝星。 */
  public static function iconFull():Null<FlxGraphic>
  {
    final cached:Null<FlxGraphic> = fullGraphic;
    if (cached != null && !cached.isDestroyed) return cached;
    if (fullMissing) return fallback(FALLBACK_FULL);

    fullGraphic = loadIcon(ICON_FULL);
    if (fullGraphic == null)
    {
      fullMissing = true;
      return fallback(FALLBACK_FULL);
    }

    return fullGraphic;
  }

  /**
   * 读一张 `microui` 贴图并钉进缓存。
   *
   * `persist = true` 必须加：切 State 时 `FunkinMemory.purgeTextureCache()` 会回收没人引用的
   * 贴图，不钉住的话第二次进 Freeplay 拿到的是已销毁的图（表现为整排星凭空消失）。
   */
  static function loadIcon(key:String):Null<FlxGraphic>
  {
    try
    {
      if (!Assets.exists(Paths.image(key)))
      {
        trace(' WARNING '.warning() + '[MicrouiStars] 找不到星级贴图 "$key"，退回代码画的星。');
        return null;
      }

      final graphic:Null<FlxGraphic> = FlxG.bitmap.add(Paths.image(key));
      if (graphic == null) return null;

      graphic.persist = true;
      return graphic;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[MicrouiStars] 读取星级贴图失败 ($key): $e');
      return null;
    }
  }

  static function fallback(color:Int):Null<FlxGraphic>
  {
    return StarArt.getStar(32, color);
  }
}
