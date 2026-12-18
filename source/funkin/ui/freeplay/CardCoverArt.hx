package funkin.ui.freeplay;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import openfl.geom.Matrix;

/**
 * Freeplay 歌曲卡片的「封面缩略图」与「选中高光」位图工厂。
 *
 * 仿 source-nf 的 `SongRect`：卡片里要嵌一张封面小图，左侧压一层渐变让歌名能看清。
 * 这里的位图只生成一次（按 `封面 key + 尺寸 + 圆角` 缓存），之后所有卡片共用同一张
 * `FlxGraphic`，不会随着列表滚动反复解码。
 *
 * 所有坐标都来自 `freeplay/freeplayCapsule/capsule/freeplayCapsule` 图集里屏幕内区的实测位置：
 * 卡片帧 585x131，屏幕外框 x92..488 / y28..88，内区 x96..484 / y32..82。
 */
class CardCoverArt
{
  /**
   * 已生成的封面位图，key 为「资源 + 尺寸 + 圆角」。
   */
  static var coverCache:Map<String, FlxGraphic> = new Map<String, FlxGraphic>();

  /**
   * 已生成的屏幕高光描边位图，key 为「尺寸 + 圆角 + 线宽」。
   */
  static var haloCache:Map<String, FlxGraphic> = new Map<String, FlxGraphic>();

  /**
   * 横向渐变压暗层，key 为宽度（高度靠 `draw` 时拉伸）。
   */
  static var scrimCache:Map<String, BitmapData> = new Map<String, BitmapData>();

  /**
   * 生成（或取出缓存的）卡片封面：封面按 cover 方式裁切、左侧渐变压暗、四角圆角。
   *
   * @param artKey 相册封面资源 key（`AlbumData.albumArtAsset`）。
   * @param width 目标宽度（像素）。
   * @param height 目标高度（像素）。
   * @param radius 圆角半径。
   * @return 生成好的图形；资源缺失时返回 `null`，调用方应隐藏封面而不是画个空框。
   */
  public static function getCover(artKey:String, width:Int, height:Int, radius:Int):Null<FlxGraphic>
  {
    if (artKey == null || artKey.length == 0 || width <= 0 || height <= 0) return null;

    final cacheKey:String = 'freeplay:cardCover:$artKey:${width}x$height:r$radius';
    if (coverCache.exists(cacheKey))
    {
      final cached:Null<FlxGraphic> = coverCache.get(cacheKey);
      // 切歌/切 State 时 `FunkinMemory.purgeTextureCache()` 会销毁没人用的贴图，
      // 这里必须确认它没被回收，否则会拿到一张 Destroyed 的图继续画。
      if (cached != null && !cached.isDestroyed) return cached;
      coverCache.remove(cacheKey);
    }

    var result:Null<FlxGraphic> = null;

    try
    {
      final source:Null<FlxGraphic> = FlxG.bitmap.add(Paths.image(artKey));

      if (source != null && source.bitmap != null && source.width > 0 && source.height > 0)
      {
        final bitmap:BitmapData = new BitmapData(width, height, true, 0x00000000);

        // cover 裁切：短边铺满，长边居中裁掉多余部分。
        final scale:Float = Math.max(width / source.width, height / source.height);
        final drawWidth:Float = source.width * scale;
        final drawHeight:Float = source.height * scale;

        final matrix:Matrix = new Matrix();
        matrix.scale(scale, scale);
        matrix.translate((width - drawWidth) * 0.5, (height - drawHeight) * 0.5);
        bitmap.draw(source.bitmap, matrix, null, null, null, true);

        applyScrim(bitmap, width, height);
        applyRoundedCorners(bitmap, width, height, radius);

        result = FlxGraphic.fromBitmapData(bitmap, false, cacheKey);
        // 卡片封面是一小张（388x50），但会被反复复用；标成 persist 让贴图purge 跳过它，
        // 免得进一首歌再回 Freeplay 就要重新解码一轮。
        if (result != null) result.persist = true;
      }
    }
    catch (e:Dynamic)
    {
      trace('[CardCoverArt] 生成封面失败 ($artKey): $e');
    }

    coverCache.set(cacheKey, result);
    return result;
  }

  /**
   * 生成（或取出缓存的）一圈圆角描边，用来给选中卡片打高光。
   *
   * @param width 外框宽度。
   * @param height 外框高度。
   * @param radius 外框圆角半径。
   * @param thickness 线宽。
   */
  public static function getHalo(width:Int, height:Int, radius:Int, thickness:Int):Null<FlxGraphic>
  {
    if (width <= 0 || height <= 0) return null;

    final cacheKey:String = 'freeplay:cardHalo:${width}x$height:r$radius:t$thickness';
    if (haloCache.exists(cacheKey))
    {
      final cached:Null<FlxGraphic> = haloCache.get(cacheKey);
      if (cached != null && !cached.isDestroyed) return cached;
      haloCache.remove(cacheKey);
    }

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

          // 挖掉内框，只留一圈线。
          if (insideRoundedRect(px - thickness, py - thickness, innerWidth, innerHeight, innerRadius)) continue;

          bitmap.setPixel32(x, y, 0xFFFFFFFF);
        }
      }

      result = FlxGraphic.fromBitmapData(bitmap, false, cacheKey);
      if (result != null) result.persist = true;
    }
    catch (e:Dynamic)
    {
      trace('[CardCoverArt] 生成高光失败: $e');
    }

    haloCache.set(cacheKey, result);
    return result;
  }

  /**
   * 左侧压暗：从左边 86% 黑渐变到右边 20% 黑，保证叠在上面的歌名始终可读。
   */
  static function applyScrim(bitmap:BitmapData, width:Int, height:Int):Void
  {
    final key:String = 'scrim:$width';
    var gradient:Null<BitmapData> = scrimCache.get(key);

    if (gradient == null)
    {
      gradient = new BitmapData(width, 1, true, 0x00000000);

      for (x in 0...width)
      {
        final t:Float = width > 1 ? x / (width - 1) : 1.0;
        final alpha:Int = Math.round((0.86 - 0.66 * t) * 255);
        gradient.setPixel32(x, 0, (alpha << 24));
      }

      scrimCache.set(key, gradient);
    }

    final matrix:Matrix = new Matrix(1, 0, 0, height, 0, 0);
    bitmap.draw(gradient, matrix, null, null, null, false);
  }

  /**
   * 把四个角切成圆角（半径范围内、圆外的像素直接清透明）。
   */
  static function applyRoundedCorners(bitmap:BitmapData, width:Int, height:Int, radius:Int):Void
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
   * 点是否落在 (0,0,w,h)、圆角为 r 的圆角矩形内。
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
