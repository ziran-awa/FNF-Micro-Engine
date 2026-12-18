package funkin.ui.freeplay;

import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;

/**
 * 圆角矩形位图工厂（带缓存）。
 *
 * Freeplay 的新界面（左侧信息弹窗、右侧歌曲行、搜索框、筛选胶囊）全部是纯色圆角矩形，
 * 美术上没有任何贴图可用，所以这里在运行时用 `BitmapData` 画出来并缓存：
 *
 * - key 里带 `尺寸 + 圆角 + 线宽 + 颜色`，同样的形状只画一次；
 * - 画完后立刻 `persist = true`，避免被 `FunkinMemory.purgeTextureCache()` 回收
 *   （这些位图没有对应的资源文件，purge 之后没办法重新加载）；
 * - 只在四个角上做逐像素处理，中间区域由 `BitmapData` 构造函数一次填满，代价可以忽略。
 */
class RoundRectArt
{
  /** key → 已生成的图形；值为 `null` 表示这个形状生成失败过，不必重试。 */
  static var cache:Map<String, Null<FlxGraphic>> = new Map<String, Null<FlxGraphic>>();

  /**
   * 实心圆角矩形。
   *
   * @param width 宽度（像素）。
   * @param height 高度（像素）。
   * @param radius 圆角半径。
   * @param color 颜色，含 alpha（`0xAARRGGBB`）。
   */
  public static function getFill(width:Int, height:Int, radius:Int, color:Int):Null<FlxGraphic>
  {
    if (width <= 0 || height <= 0) return null;

    final key:String = 'fill:${width}x$height:r$radius:c${Std.string(color)}';
    final cached:Null<FlxGraphic> = cache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;
    if (cache.exists(key) && cached == null) return null;

    var result:Null<FlxGraphic> = null;

    try
    {
      final bitmap:BitmapData = new BitmapData(width, height, true, color);
      clearCorners(bitmap, width, height, radius);
      result = FlxGraphic.fromBitmapData(bitmap, false, key);
      if (result != null) result.persist = true;
    }
    catch (e:Dynamic)
    {
      trace('[RoundRectArt] 生成圆角矩形失败 ($key): $e');
    }

    cache.set(key, result);
    return result;
  }

  /**
   * 空心圆角矩形（一圈描边）。
   *
   * @param thickness 线宽。
   */
  public static function getOutline(width:Int, height:Int, radius:Int, thickness:Int, color:Int):Null<FlxGraphic>
  {
    if (width <= 0 || height <= 0 || thickness <= 0) return null;

    final key:String = 'line:${width}x$height:r$radius:t$thickness:c${Std.string(color)}';
    final cached:Null<FlxGraphic> = cache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;
    if (cache.exists(key) && cached == null) return null;

    var result:Null<FlxGraphic> = null;

    try
    {
      final bitmap:BitmapData = new BitmapData(width, height, true, 0x00000000);

      final outerRadius:Float = Math.min(radius, Math.min(width, height) * 0.5);
      final innerRadius:Float = Math.max(0, outerRadius - thickness);
      final innerWidth:Float = width - thickness * 2;
      final innerHeight:Float = height - thickness * 2;

      for (y in 0...height)
      {
        for (x in 0...width)
        {
          final px:Float = x + 0.5;
          final py:Float = y + 0.5;

          if (!insideRoundedRect(px, py, width, height, outerRadius)) continue;
          if (insideRoundedRect(px - thickness, py - thickness, innerWidth, innerHeight, innerRadius)) continue;

          bitmap.setPixel32(x, y, color);
        }
      }

      result = FlxGraphic.fromBitmapData(bitmap, false, key);
      if (result != null) result.persist = true;
    }
    catch (e:Dynamic)
    {
      trace('[RoundRectArt] 生成圆角描边失败 ($key): $e');
    }

    cache.set(key, result);
    return result;
  }

  /**
   * 把四角的像素清成透明，做出圆角。
   *
   * 只遍历半径方块内的像素，中间部分不动——这是这张图唯一的逐像素开销。
   */
  static function clearCorners(bitmap:BitmapData, width:Int, height:Int, radius:Int):Void
  {
    if (radius <= 0) return;

    final r:Int = Std.int(Math.min(radius, Math.min(width, height) * 0.5));
    if (r <= 0) return;

    for (dy in 0...r)
    {
      for (dx in 0...r)
      {
        final cx:Float = r - dx - 0.5;
        final cy:Float = r - dy - 0.5;
        if (cx * cx + cy * cy <= r * r) continue;

        bitmap.setPixel32(dx, dy, 0x00000000);
        bitmap.setPixel32(width - 1 - dx, dy, 0x00000000);
        bitmap.setPixel32(dx, height - 1 - dy, 0x00000000);
        bitmap.setPixel32(width - 1 - dx, height - 1 - dy, 0x00000000);
      }
    }
  }

  /**
   * 点是否落在 (0,0,w,h)、圆角为 r 的圆角矩形内部。
   */
  static function insideRoundedRect(x:Float, y:Float, w:Float, h:Float, r:Float):Bool
  {
    if (x < 0 || y < 0 || x > w || y > h) return false;
    if (r <= 0) return true;

    var cx:Float = x;
    var cy:Float = y;

    if (x < r) cx = r;
    else if (x > w - r) cx = w - r;

    if (y < r) cy = r;
    else if (y > h - r) cy = h - r;

    final dx:Float = x - cx;
    final dy:Float = y - cy;

    return dx * dx + dy * dy <= r * r;
  }
}
