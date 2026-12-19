package funkin.ui.freeplay;

import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Matrix;

/**
 * 斜切圆角矩形位图工厂（纯 Flixel / OpenFL，不依赖 HaxeUI）。
 *
 * 仿 source-nf 的 `SkewRoundRect` 与 `SkewSegmentGradientRoundRect`：
 * 先生成一张圆角矩形，再用剪切矩阵（skewX）把它斜切。结果按「尺寸 + 圆角 + 斜角 + 颜色/渐变」
 * 缓存并 `persist = true`，避免被切场景时的贴图回收清掉。
 *
 * 约定：`skewXDeg` 为负时，**顶边相对底边右移**（与截图里底栏按钮、左上标题块的倾向一致）。
 */
class SkewArt
{
  static var cache:Map<String, Null<FlxGraphic>> = new Map<String, Null<FlxGraphic>>();

  /**
   * 实心斜切圆角矩形。
   *
   * @param width     未斜切前的宽度。
   * @param height    高度。
   * @param radius    圆角半径（高/2 就是胶囊形）。
   * @param skewXDeg  横向剪切角（度）。
   * @param color     颜色，含 alpha（`0xAARRGGBB`）。
   */
  public static function getFill(width:Float, height:Float, radius:Float, skewXDeg:Float, color:Int):Null<FlxGraphic>
  {
    if (width <= 0 || height <= 0) return null;

    final key:String = 'skewFill:${Std.int(width)}x${Std.int(height)}:r${Std.int(radius)}:s${Std.int(skewXDeg)}:c${Std.string(color)}';
    final cached:Null<FlxGraphic> = cache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;
    if (cache.exists(key) && cached == null) return null;

    var result:Null<FlxGraphic> = null;

    try
    {
      final matrix:Matrix = skewMatrix(skewXDeg, height);
      final targetW:Int = Math.ceil(width + Math.abs(Math.tan(skewXDeg * Math.PI / 180) * height));
      final targetH:Int = Math.ceil(height);
      if (targetW <= 0 || targetH <= 0) return null;

      final shape:Shape = new Shape();
      shape.graphics.beginFill(color & 0xFFFFFF, ((color >>> 24) & 0xFF) / 255);
      shape.graphics.drawRoundRect(0, 0, width, height, radius, radius);
      shape.graphics.endFill();

      final bitmap:BitmapData = new BitmapData(targetW, targetH, true, 0x00000000);
      bitmap.draw(shape, matrix, null, null, null, true);

      result = FlxGraphic.fromBitmapData(bitmap, false, key);
      if (result != null) result.persist = true;
    }
    catch (e:Dynamic)
    {
      trace('[SkewArt] 生成斜切圆角矩形失败 ($key): $e');
    }

    cache.set(key, result);
    return result;
  }

  /**
   * 斜切圆角矩形的「白色剪影 + 透明度渐变」贴图。
   *
   * 像素是白色、alpha 由线段渐变决定，所以调用方用 `sprite.color` 染成任意颜色、
   * 再配合 `sprite.alpha` 做整体淡入淡出。
   *
   * @param pairs `[起点, 终点]`，每个点是 `[x, y, alpha]`：
   *              `x/y` 在 0~1 之间按比例换算到像素坐标；超过 1 则按像素继续往右/往下走
   *              （和 source-nf 的 `SkewSegmentGradientRoundRect` 完全一致）。
   * @param alphaMul 整体透明度倍率。
   */
  public static function getGradient(width:Float, height:Float, radius:Float, skewXDeg:Float, pairs:Array<Array<Float>>,
      ?alphaMul:Float = 1.0):Null<FlxGraphic>
  {
    if (width <= 0 || height <= 0) return null;

    final key:String = gradientKey(width, height, radius, skewXDeg, pairs, alphaMul);
    final cached:Null<FlxGraphic> = cache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;
    if (cache.exists(key) && cached == null) return null;

    var result:Null<FlxGraphic> = null;

    try
    {
      final sxd:Float = Math.tan(skewXDeg * Math.PI / 180);
      final targetW:Int = Math.ceil(width + Math.abs(sxd * height));
      final targetH:Int = Math.ceil(height);
      if (targetW <= 0 || targetH <= 0) return null;

      final matrix:Matrix = skewMatrix(skewXDeg, height);
      final maskShape:Shape = new Shape();
      maskShape.graphics.beginFill(0xFFFFFF);
      maskShape.graphics.drawRoundRect(0, 0, width, height, radius, radius);
      maskShape.graphics.endFill();

      final mask:BitmapData = new BitmapData(targetW, targetH, true, 0x00000000);
      mask.draw(maskShape, matrix, null, null, null, true);

      final s:Array<Float> = normalizePoint(targetW, targetH, pairs != null && pairs.length >= 1 ? pairs[0] : [0, 0, 0]);
      final e:Array<Float> = normalizePoint(targetW, targetH, pairs != null && pairs.length >= 2 ? pairs[1] : [1, 0, 1]);

      final bitmap:BitmapData = new BitmapData(targetW, targetH, true, 0x00000000);
      for (y in 0...targetH)
      {
        for (x in 0...targetW)
        {
          final ma:Int = (mask.getPixel32(x, y) >>> 24) & 0xFF;
          if (ma == 0) continue;

          var a:Float = alphaAlongSegment(x, y, s[0], s[1], s[2], e[0], e[1], e[2]);
          a = clamp01(a * alphaMul);
          final ab:Int = Std.int(a * ma) & 0xFF;
          bitmap.setPixel32(x, y, (ab << 24) | 0xFFFFFF);
        }
      }

      result = FlxGraphic.fromBitmapData(bitmap, false, key);
      if (result != null) result.persist = true;
    }
    catch (e:Dynamic)
    {
      trace('[SkewArt] 生成斜切渐变失败 ($key): $e');
    }

    cache.set(key, result);
    return result;
  }

  public static function skewMatrix(skewXDeg:Float, height:Float):Matrix
  {
    final sx:Float = Math.tan(skewXDeg * Math.PI / 180);
    final m:Matrix = new Matrix();
    m.a = 1;
    m.b = 0;
    m.c = sx;
    m.d = 1;
    m.tx = sx < 0 ? -sx * height : 0;
    m.ty = 0;
    return m;
  }

  /** 顶边相对底边右移了多少（skewXDeg < 0 时为正），用来把斜切图形的左上角对齐。 */
  public static function topInset(skewXDeg:Float, height:Float):Float
  {
    final sx:Float = Math.tan(skewXDeg * Math.PI / 180);
    return sx < 0 ? -sx * height : 0;
  }

  static function gradientKey(w:Float, h:Float, rw:Float, sxDeg:Float, pairs:Array<Array<Float>>, a:Float):String
  {
    final s:Array<Float> = pairs != null && pairs.length >= 1 ? pairs[0] : [0.0, 0.0, 0.0];
    final e:Array<Float> = pairs != null && pairs.length >= 2 ? pairs[1] : [1.0, 0.0, 1.0];
    return 'skewGrad:${Std.int(w)}x${Std.int(h)}:r${Std.int(rw)}:s${Std.int(sxDeg)}:a${Std.int(a * 1000)}'
      + ':s${Std.int(s[0] * 1000)},${Std.int(s[1] * 1000)},${Std.int(s[2] * 1000)}'
      + ':e${Std.int(e[0] * 1000)},${Std.int(e[1] * 1000)},${Std.int(e[2] * 1000)}';
  }

  static function normalizePoint(w:Int, h:Int, p:Array<Float>):Array<Float>
  {
    var sx:Float = p != null && p.length > 0 ? p[0] : 0;
    var sy:Float = p != null && p.length > 1 ? p[1] : 0;
    var sa:Float = p != null && p.length > 2 ? p[2] : 1;

    if (sx >= 0 && sx <= 1) sx *= (w - 1);
    if (sy >= 0 && sy <= 1) sy *= (h - 1);
    if (sx < 0) sx = 0;
    if (sy < 0) sy = 0;
    if (sx > w - 1) sx = w - 1;
    if (sy > h - 1) sy = h - 1;

    sa = clamp01(sa);
    return [sx, sy, sa];
  }

  static function alphaAlongSegment(px:Float, py:Float, sx:Float, sy:Float, sa:Float, ex:Float, ey:Float, ea:Float):Float
  {
    final dx:Float = ex - sx;
    final dy:Float = ey - sy;
    final len2:Float = dx * dx + dy * dy;
    if (len2 <= 0.000001) return sa;

    final tRaw:Float = ((px - sx) * dx + (py - sy) * dy) / len2;
    if (tRaw <= 0) return sa;
    if (tRaw >= 1) return ea;
    return clamp01(sa + tRaw * (ea - sa));
  }

  static inline function clamp01(v:Float):Float
  {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
  }
}
