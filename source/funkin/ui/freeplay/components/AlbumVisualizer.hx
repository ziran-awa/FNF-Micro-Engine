package funkin.ui.freeplay.components;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.sound.FlxSound;
import funkin.vis.dsp.SpectralAnalyzer;
import openfl.display.BlendMode;

/**
 * Freeplay 专辑背后的频谱可视化条。
 * 自动绑定当前音乐（菜单曲或歌曲试听预览），音乐切换时自动重建分析器。
 */
@:nullSafety
@:privateAccess
class AlbumVisualizer extends FlxTypedSpriteGroup<FlxSprite>
{
  static final BAR_COUNT:Int = 10;

  static final BAR_COLOR:Int = 0xFFFF66CC;

  var analyzer:Null<SpectralAnalyzer> = null;
  var analyzerLevelsCache:Array<Bar> = [];

  var boundAudioSource:Dynamic = null;

  var barMaxHeight:Float;

  public function new(x:Float, y:Float, width:Float, height:Float)
  {
    super(x, y);

    barMaxHeight = height;

    final slotWidth:Float = width / BAR_COUNT;
    final barWidth:Float = slotWidth * 0.55;

    for (i in 0...BAR_COUNT)
    {
      var bar:FlxSprite = new FlxSprite(i * slotWidth + (slotWidth - barWidth) / 2, 0).makeGraphic(1, 1, BAR_COLOR);
      // 以底部中心为缩放锚点，柱子向上生长。
      bar.origin.set(0.5, 1);
      bar.scale.set(barWidth, 1);
      bar.alpha = 0.3;
      bar.blend = BlendMode.ADD;
      add(bar);
    }
  }

  override public function draw():Void
  {
    checkSoundBinding();
    drawFFT();
    super.draw();
  }

  /**
   * 当前音乐对象被替换（切歌预览 / 回菜单曲）时重建分析器。
   */
  function checkSoundBinding():Void
  {
    var music:Null<FlxSound> = FlxG.sound.music;

    if (music == null)
    {
      analyzer = null;
      boundAudioSource = null;
      return;
    }

    @:privateAccess
    var source:Dynamic = (music._channel != null && music._channel.__audioSource != null) ? music._channel.__audioSource : null;

    if (source == null)
    {
      analyzer = null;
      boundAudioSource = null;
      return;
    }

    if (boundAudioSource == source) return;

    boundAudioSource = source;
    analyzer = new SpectralAnalyzer(source, BAR_COUNT, 0.1, 40);
    // 与 ABotVis 相同的调参。
    analyzer.minDb = -65;
    analyzer.maxDb = -25;
    analyzer.minFreq = 10;
    analyzer.maxFreq = 22000;
    #if sys
    analyzer.fftN = 256;
    #end
  }

  function drawFFT():Void
  {
    analyzerLevelsCache = (analyzer != null) ? analyzer.getLevels(analyzerLevelsCache) : getDefaultLevels();

    for (i in 0...members.length)
    {
      var bar:Null<FlxSprite> = members[i];
      if (bar == null) continue;

      var level:Bar = (i < analyzerLevelsCache.length) ? analyzerLevelsCache[i] : {value: 0, peak: 0.0};
      var value:Float = (FlxG.sound.volume == 0 || FlxG.sound.muted) ? 0 : level.value;

      bar.scale.y = Math.max(1, barMaxHeight * value);
      bar.alpha = (value > 0.01) ? 0.3 : 0.15;
    }
  }

  static function getDefaultLevels():Array<Bar>
  {
    var result:Array<Bar> = [];
    for (i in 0...BAR_COUNT)
    {
      result.push({value: 0, peak: 0.0});
    }
    return result;
  }
}
