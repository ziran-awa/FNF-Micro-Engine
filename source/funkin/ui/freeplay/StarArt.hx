package funkin.ui.freeplay;

import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;

/**
 * 五角星位图工厂（带缓存）。
 *
 * Freeplay 的「难度星级」要画一排小星星，但美术资源里没有单独的星星图 ——
 * `freeplay/freeplayStars` 是一张「星数递增」的序列图集，直接抽一帧出来缩放会因为
 * 每帧尺寸/偏移不同而错位（2 星帧甚至只有 15×15）。所以这里跟 {@link RoundRectArt}
 * 一样，运行时用 `BitmapData` 画一颗标准五角星：
 *
 * - 10 个顶点（外半径 ： 内半径 = 1 : 0.42），2×2 超采样做抗锯齿；
 * - key 里带 `尺寸 + 颜色`，同样的星星只画一次；
 * - `persist = true`，切 State 时的 `purgeTextureCache()` 不会把它收走。
 */
class StarArt
{
  /** key → 图形；值为 `null` 表示生成失败过，不必重试。 */
  static var cache:Map<String, Null<FlxGraphic>> = new Map<String, Null<FlxGraphic>>();

  /** key（尺寸）→ 顶点表，画同尺寸不同颜色的星星时复用。 */
  static var pointCache:Map<Int, Array<{x:Float, y:Float}>> = new Map<Int, Array<{x:Float, y:Float}>>();

  /**
   * 实心五角星。
   *
   * @param size  边长（像素，正方形）。
   * @param color 颜色，含 alpha（`0xAARRGGBB`）。
   */
  public static function getStar(size:Int, color:Int):Null<FlxGraphic>
  {
    if (size <= 0) return null;

    final key:String = 'star:${size}:c${Std.string(color)}';
    final cached:Null<FlxGraphic> = cache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;
    if (cache.exists(key) && cached == null) return null;

    var result:Null<FlxGraphic> = null;

    try
    {
      final points:Array<{x:Float, y:Float}> = pointsFor(size);
      final rgb:Int = color & 0xFFFFFF;
      final baseAlpha:Int = (color >>> 24) & 0xFF;

      final bitmap:BitmapData = new BitmapData(size, size, true, 0x00000000);

      for (py in 0...size)
      {
        for (px in 0...size)
        {
          // 2×2 超采样：小尺寸下星尖才不会全是锯齿。
          var hits:Int = 0;
          for (sy in 0...2)
          {
            for (sx in 0...2)
            {
              if (contains(points, px + (sx + 0.5) * 0.5, py + (sy + 0.5) * 0.5)) hits++;
            }
          }

          if (hits == 0) continue;

          final alpha:Int = Std.int(baseAlpha * (hits / 4.0));
          if (alpha <= 0) continue;

          bitmap.setPixel32(px, py, (alpha << 24) | rgb);
        }
      }

      result = FlxGraphic.fromBitmapData(bitmap, false, key);
      if (result != null) result.persist = true;
    }
    catch (e:Dynamic)
    {
      trace('[StarArt] 生成五角星失败 ($key): $e');
    }

    cache.set(key, result);
    return result;
  }

  static function pointsFor(size:Int):Array<{x:Float, y:Float}>
  {
    final cached:Null<Array<{x:Float, y:Float}>> = pointCache.get(size);
    if (cached != null) return cached;

    final center:Float = size / 2;
    final outer:Float = size / 2 - 0.35;
    final inner:Float = outer * 0.42;

    final points:Array<{x:Float, y:Float}> = [];

    for (i in 0...10)
    {
      // 从正上方开始，每 36° 一个顶点，内外半径交替。
      final angle:Float = -Math.PI / 2 + i * Math.PI / 5;
      final radius:Float = (i % 2 == 0) ? outer : inner;
      points.push({x: center + Math.cos(angle) * radius, y: center + Math.sin(angle) * radius});
    }

    pointCache.set(size, points);
    return points;
  }

  /** 射线法判断点是否在多边形内部。 */
  static function contains(points:Array<{x:Float, y:Float}>, x:Float, y:Float):Bool
  {
    var inside:Bool = false;
    var j:Int = points.length - 1;

    for (i in 0...points.length)
    {
      final pi = points[i];
      final pj = points[j];

      if (((pi.y > y) != (pj.y > y)) && (x < (pj.x - pi.x) * (y - pi.y) / (pj.y - pi.y) + pi.x)) inside = !inside;

      j = i;
    }

    return inside;
  }
}
