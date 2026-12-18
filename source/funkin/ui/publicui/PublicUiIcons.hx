package funkin.ui.publicui;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import funkin.Paths;
import openfl.display.BitmapData;

/**
 * `assets/preload/images/publicui/` 里那套线条图标的加载与上色。
 *
 * 素材是「透明底 + 纯黑描边」（48×48），而 `FlxSprite.color` 是**乘色**运算 —— 黑 × 任何颜色
 * 还是黑，所以没法用 `color` 把它染白。这里直接在 `BitmapData` 上把不透明像素的 RGB 写成目标色
 * （alpha 原样保留），再按「名字 + 颜色」缓存：一张图只处理一次，48×48 的开销可以忽略。
 *
 * 找不到素材时返回 `null`，调用方负责「没有图标也要能看」的降级（比如只显示文字）。
 */
@:nullSafety
class PublicUiIcons
{
  /** 素材的原始边长，缩放时按它算比例。 */
  public static inline final SOURCE_SIZE:Int = 48;

  /** 默认线条色（近白，深色面板上足够清楚）。 */
  public static inline final DEFAULT_COLOR:Int = 0xFFE6ECF7;

  static var cache:Map<String, FlxGraphic> = new Map();

  /**
   * 取一张图标并染成 `rgb`。
   *
   * @param name `publicui/` 下的文件名（不带扩展名）：`more` / `search` / `mods` / `modsdown` / `keys` / `themes`。
   * @param rgb  线条颜色，`0xRRGGBB`。
   * @return 上色后的贴图；素材缺失时 `null`。
   */
  public static function get(name:String, rgb:Int = DEFAULT_COLOR):Null<FlxGraphic>
  {
    if (name == null || name.length == 0) return null;

    final key:String = '$name:${rgb & 0xFFFFFF}';
    final cached:Null<FlxGraphic> = cache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;

    var source:Null<BitmapData> = null;

    try
    {
      final asset:String = Paths.image('publicui/$name');
      if (openfl.Assets.exists(asset)) source = openfl.Assets.getBitmapData(asset);
    }
    catch (e:Dynamic)
    {
      source = null;
    }

    if (source == null)
    {
      trace(' WARNING '.warning() + '[PublicUiIcons] 缺少素材 publicui/$name.png');
      return null;
    }

    final graphic:Null<FlxGraphic> = FlxG.bitmap.add(recolor(source, rgb), false, 'publicui:$key');
    if (graphic == null) return null;

    // 图标会被多个 State 复用（主菜单 / Freeplay / 侧边栏），切场景时不能被回收掉。
    graphic.persist = true;
    cache.set(key, graphic);
    return graphic;
  }

  /**
   * 建一个已经按 `size` 缩放好的图标 sprite。
   *
   * @param size 目标边长；传 0 或负数则保持原图 48px。
   * @return 缺素材时 `null`。
   */
  public static function sprite(name:String, rgb:Int = DEFAULT_COLOR, size:Float = 0, x:Float = 0, y:Float = 0):Null<FlxSprite>
  {
    final graphic:Null<FlxGraphic> = get(name, rgb);
    if (graphic == null) return null;

    final sprite:FlxSprite = new FlxSprite(x, y, graphic);
    if (size > 0)
    {
      sprite.setGraphicSize(Std.int(size), Std.int(size));
      sprite.updateHitbox();
    }
    sprite.antialiasing = true;
    // 纯装饰，别让它参与 flixel 的碰撞/点击统计。
    sprite.active = false;
    return sprite;
  }

  /** `publicui/<name>.png` 在不在（给「有图就画、没图就只写字」的分支用）。 */
  public static function exists(name:String):Bool
  {
    if (name == null || name.length == 0) return false;
    try
    {
      return openfl.Assets.exists(Paths.image('publicui/$name'));
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  /** 把不透明像素的 RGB 全部改成 `rgb`，alpha 原样保留（抗锯齿边缘不会变硬）。 */
  static function recolor(source:BitmapData, rgb:Int):BitmapData
  {
    final out:BitmapData = source.clone();
    final r:Int = (rgb >> 16) & 0xFF;
    final g:Int = (rgb >> 8) & 0xFF;
    final b:Int = rgb & 0xFF;

    for (y in 0...out.height)
    {
      for (x in 0...out.width)
      {
        final argb:Int = out.getPixel32(x, y);
        final alpha:Int = (argb >>> 24) & 0xFF;
        if (alpha == 0) continue;
        out.setPixel32(x, y, (alpha << 24) | (r << 16) | (g << 8) | b);
      }
    }

    return out;
  }
}
