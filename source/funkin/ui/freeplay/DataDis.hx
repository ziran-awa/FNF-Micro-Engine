package funkin.ui.freeplay;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxRect;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.Paths;

/**
 * 详情面板里的一格数值条（仿 source-nf 的 `DataDis`）。
 *
 * 结构：顶部一条细圆角轨道 + 彩色填充，下面一行名称，再下面一行 `值  [min - max]`。
 * 数值变化时用 `expoOut` 补间，颜色按百分比在绿色和红色之间插值。
 */
class DataDis extends FlxSpriteGroup
{
  static final FONT:String = Paths.UI_FONT_PATH;

  public var minValue:Float;
  public var maxValue:Float;
  public var value:Float = 0;

  public var autoMin:Bool = false;
  public var autoMax:Bool = true;

  public var allowDecimal:Bool = false;
  public var allowTweenDecimal:Bool = true;
  public var decimalPlaces:Int = 1;

  public var enableColorByPercent:Bool = true;
  public var minColor:Int = 0xFFAFFF8D;
  public var maxColor:Int = 0xFFFF7975;

  /** 值文字后面追加的后缀（例如速度行的 `×1.20`）。 */
  public var suffix:String = '';

  var baseWidth:Float;
  var baseHeight:Float;

  var track:FlxSprite;
  var fill:FlxSprite;
  var labelText:FlxText;
  var valueText:FlxText;

  var tween:Null<FlxTween> = null;

  public function new(x:Float, y:Float, width:Float, height:Float, label:String, ?minValue:Float = 0, ?maxValue:Float = 1, ?initValue:Float = 0)
  {
    super(x, y);

    baseWidth = width;
    baseHeight = height;
    this.minValue = minValue;
    this.maxValue = maxValue;
    value = initValue;

    final w:Int = Std.int(width);
    final h:Int = height > 2 ? Std.int(height) : 2;
    final r:Int = Std.int(h * 0.5);

    track = new FlxSprite(0, 0, RoundRectArt.getFill(w, h, r, 0xFFFFFFFF));
    track.color = 0xFFFFFFFF;
    track.alpha = 0.32;
    track.active = false;
    add(track);

    fill = new FlxSprite(0, 0, RoundRectArt.getFill(w, h, r, 0xFFFFFFFF));
    fill.alpha = 1;
    fill.active = false;
    add(fill);

    labelText = new FlxText(0, height + 5, 0, label, 14);
    labelText.font = FONT;
    labelText.color = 0xFFFFFFFF;
    labelText.active = false;
    add(labelText);

    valueText = new FlxText(0, height + 24, 0, '', 14);
    valueText.font = FONT;
    valueText.color = 0xFFFFFFFF;
    valueText.active = false;
    add(valueText);

    applyVisual(value, calcPercent(value, minValue, maxValue), minValue, maxValue, allowDecimal);
  }

  function calcPercent(v:Float, minV:Float, maxV:Float):Float
  {
    if (maxV <= minV) return 1;
    final p:Float = (v - minV) / (maxV - minV);
    return p < 0 ? 0 : (p > 1 ? 1 : p);
  }

  function formatValue(v:Float, decimal:Bool):String
  {
    if (!decimal) return Std.string(Math.round(v));

    final rounded:Float = Math.round(v);
    if (Math.abs(v - rounded) < 0.0001) return Std.string(Std.int(rounded));

    final p:Int = decimalPlaces > 0 ? decimalPlaces : 0;
    if (p == 0) return Std.string(Std.int(rounded));

    final mul:Float = Math.pow(10, p);
    return Std.string(Math.round(v * mul) / mul);
  }

  function applyVisual(v:Float, percent:Float, minV:Float, maxV:Float, decimal:Bool):Void
  {
    value = v;

    var clipW:Float = baseWidth * percent;
    if (clipW < 0) clipW = 0;
    if (clipW > baseWidth) clipW = baseWidth;

    fill.clipRect = new FlxRect(0, 0, clipW, baseHeight);

    if (enableColorByPercent)
    {
      fill.color = FlxColor.interpolate(minColor, maxColor, percent);
    }

    valueText.text = formatValue(v, decimal) + '  [' + formatValue(minV, decimal) + ' - ' + formatValue(maxV, decimal) + ']' + suffix;
  }

  /** 刷新当前值的显示（例如后缀变了但数值没变）。 */
  public function refresh():Void
  {
    applyVisual(value, calcPercent(value, minValue, maxValue), minValue, maxValue, allowDecimal);
  }

  public function setMinMax(minV:Float, maxV:Float, ?tweenTime:Float = 0):Void
  {
    minValue = minV;
    maxValue = maxV;
    changeData(value, tweenTime);
  }

  public function changeData(newValue:Float, ?tweenTime:Float = 0.45):Void
  {
    final oldMin:Float = minValue;
    final oldMax:Float = maxValue;

    var targetMin:Float = minValue;
    var targetMax:Float = maxValue;
    if (autoMin) targetMin = Math.min(targetMin, newValue);
    if (autoMax) targetMax = Math.max(targetMax, newValue);
    minValue = targetMin;
    maxValue = targetMax;

    final startV:Float = value;
    final endV:Float = newValue;
    final startP:Float = calcPercent(startV, oldMin, oldMax);
    final endP:Float = calcPercent(endV, targetMin, targetMax);

    if (tween != null) tween.cancel();
    if (tweenTime <= 0)
    {
      applyVisual(endV, endP, targetMin, targetMax, allowDecimal);
      return;
    }

    tween = FlxTween.num(0, 1, tweenTime, {
      ease: FlxEase.expoOut,
      onComplete: function(_)
      {
        tween = null;
        applyVisual(endV, endP, targetMin, targetMax, allowDecimal);
      }
    }, function(t:Float)
    {
      final v:Float = startV + (endV - startV) * t;
      final p:Float = startP + (endP - startP) * t;
      applyVisual(v, p, targetMin, targetMax, allowTweenDecimal);
    });
  }

}
