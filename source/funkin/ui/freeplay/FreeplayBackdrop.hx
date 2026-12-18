package funkin.ui.freeplay;

import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import flixel.sound.FlxSound;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.vis.dsp.SpectralAnalyzer;
import funkin.vis.dsp.SpectralAnalyzer.Bar;
import openfl.display.BitmapData;
import openfl.geom.Matrix;

/**
 * Freeplay 的背景层：一张模糊的 `menuBG` + 一排铺满屏幕宽度的音频可视化条。
 *
 * 视觉基线对齐 `source-nf/states/freeplayState`（它的 `shader/BlurFilter` 就是把背景做模糊），
 * 所以这里保留「模糊背景」而不是纯色底。
 *
 * 顺序很重要 —— 背景先加、可视化条后加，所以条子永远压在背景上；整组在 `create()` 里
 * 最先 `add()`，于是它又在详情面板和行卡片底下。
 *
 * **模糊只算一次。** 全屏跑高斯着色器每帧要采样九次纹理（安卓上直接掉帧），
 * 而这张背景是静态的，所以进界面时把 `menuBG` 缩小再放大一次，靠双线性采样拿到
 * 足够的模糊，结果按「资源 + 目标宽度」缓存，来回切界面不会重算。
 *
 * **染色**用主色去乘法混合 `bg.color`，而不是盖一层半透明色 —— 盖层会把整块画面
 * 均匀地压平，乘法混合还能留住 `menuBG` 的明暗层次。
 */
class FreeplayBackdrop extends FlxSpriteGroup
{
  /**
   * 可视化条数量。
   *
   * 30 条铺 1280 宽：槽 42.7px、条宽 ~25px，在缩放的窗口里仍然是「条」而不是头发丝。
   */
  static inline final BAR_COUNT:Int = 30;

  /** 条子最高能到屏高的多少。 */
  static inline final BAR_HEIGHT_RATIO:Float = 0.62;

  /** 静音时留一条细底线，看起来不是「坏掉了」。 */
  static inline final BAR_MIN_HEIGHT:Float = 3;

  /** 槽位里条子占的比例（剩下的当间距）。 */
  static inline final BAR_WIDTH_RATIO:Float = 0.58;

  static inline final BAR_BASE_ALPHA:Float = 0.22;

  /** 模糊后的背景图缓存（`menuBG@1536` 这种 key）。 */
  static var blurCache:Map<String, FlxGraphic> = new Map<String, FlxGraphic>();

  /** 可视化条共用的 1×1 白点。 */
  static var pixelGraphic:Null<FlxGraphic> = null;

  var bg:FlxSprite;
  var bars:Array<FlxSprite> = [];
  var barCurrent:Array<Float> = [];

  var analyzer:Null<SpectralAnalyzer> = null;
  var levels:Array<Bar> = [];

  var accent:Int = CharacterIconArt.DEFAULT_ACCENT;

  /** 正在跑的背景染色谱，换歌时先取消再开新的。 */
  var accentTween:Null<FlxTween> = null;

  public function new()
  {
    super(0, 0);

    scrollFactor.set(0, 0);

    buildBackground();
    buildBars();
  }

  // ------------------------------------------------------------------
  // 构建
  // ------------------------------------------------------------------

  function buildBackground():Void
  {
    final targetWidth:Int = Std.int(FlxG.width * 1.2);
    final graphic:Null<FlxGraphic> = blurredMenuBackground(targetWidth);

    bg = new FlxSprite(0, 0);

    if (graphic != null) bg.loadGraphic(graphic);
    else bg.loadGraphic(Paths.image('menuBG'));

    bg.setGraphicSize(targetWidth);
    bg.updateHitbox();
    bg.screenCenter();
    bg.scrollFactor.set(0, 0);
    bg.active = false;

    add(bg);
  }

  function buildBars():Void
  {
    final pixel:FlxGraphic = getPixelGraphic();
    final slot:Float = FlxG.width / BAR_COUNT;
    final barWidth:Float = Math.max(8, slot * BAR_WIDTH_RATIO);

    for (i in 0...BAR_COUNT)
    {
      final bar:FlxSprite = new FlxSprite(i * slot + (slot - barWidth) * 0.5, FlxG.height, pixel);

      // 原点钉在底边，`scale.y` 就是往上长的高度。
      bar.origin.set(0, 1);
      bar.scale.set(barWidth, BAR_MIN_HEIGHT);
      bar.scrollFactor.set(0, 0);
      bar.color = accent;
      bar.alpha = BAR_BASE_ALPHA;
      bar.active = false;

      add(bar);
      bars.push(bar);
      barCurrent.push(0);
    }
  }

  // ------------------------------------------------------------------
  // 对外接口
  // ------------------------------------------------------------------

  /**
   * 换主色调：背景往这个颜色偏，可视化条也一起换色。
   *
   * 背景色补间是「同一时间只有一条」：狂按方向键快速滚列表时，每首歌都会调一次这里，
   * 不取消上一条的话会叠出十几条 tween 抢着写 `bg.color`，画面反而乱闪。
   */
  public function setAccent(color:Int, ?animate:Bool = true):Void
  {
    accent = color;

    // 背景保留 38% 的原图明暗，其余被主色吃掉；条子反过来偏白一点，暗色角色也看得见。
    final tint:Int = FlxColor.interpolate(FlxColor.WHITE, color, 0.62);
    final barColor:Int = FlxColor.interpolate(color, FlxColor.WHITE, 0.35);

    if (accentTween != null)
    {
      accentTween.cancel();
      accentTween = null;
    }

    if (bg != null)
    {
      if (animate) accentTween = FlxTween.color(bg, 0.35, bg.color, tint);
      else bg.color = tint;
    }

    // 条子细，颜色跳一下看不出来，直接赋值比四十条 tween 便宜。
    for (bar in bars)
      bar.color = barColor;
  }

  /**
   * 挂上要分析的音轨。
   *
   * Freeplay 的预览曲是播到 `FlxG.sound.music` 里的，等它加载好再调这个。
   * 换歌时重新调用即可；传 `null` 就是关掉可视化。
   */
  public function attachMusic(snd:Null<FlxSound>):Void
  {
    analyzer = null;

    if (snd == null) return;

    try
    {
      @:privateAccess
      final source = snd._channel?.__audioSource;

      if (source == null) return;

      @:privateAccess
      analyzer = new SpectralAnalyzer(source, BAR_COUNT, 0.08, 30);

      analyzer.minFreq = 20;
      analyzer.maxFreq = 17000;
      analyzer.minDb = -62;
      analyzer.maxDb = -18;
      // 256 在低音区只剩几个 bin，512 是手机上的折中值。
      analyzer.fftN = 512;
    }
    catch (e:Dynamic)
    {
      analyzer = null;
      trace('[FreeplayBackdrop] 频谱分析器初始化失败: $e');
    }
  }

  /** 当前用的主色，调试用。 */
  public function getAccent():Int
  {
    return accent;
  }

  // ------------------------------------------------------------------
  // 每帧
  // ------------------------------------------------------------------

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    updateVisualizer(elapsed);
  }

  function updateVisualizer(elapsed:Float):Void
  {
    var hasData:Bool = false;

    final music:Null<FlxSound> = FlxG.sound.music;

    // 预览曲常常比 Freeplay 的 create() 晚一拍才进 `FlxG.sound.music`（onLoad 回调），
    // 甚至换歌时整条音轨都会换掉。挂不上就每帧再看一眼，否则条子永远不动。
    if (analyzer == null && music != null && music.playing) attachMusic(music);

    if (analyzer != null && music != null && music.playing)
    {
      try
      {
        levels = analyzer.getLevels(levels);
        hasData = true;
      }
      catch (e:Dynamic)
      {
        // 音轨被换掉时底层的 AudioSource 会失效，丢掉分析器等下一首歌重新挂。
        analyzer = null;
      }
    }

    final maxHeight:Float = FlxG.height * BAR_HEIGHT_RATIO;
    final smoothing:Float = 1 - Math.exp(-elapsed * 18);

    for (i in 0...bars.length)
    {
      var target:Float = 0;

      if (hasData && i < levels.length)
      {
        final raw:Float = Math.max(0, Math.min(1, levels[i].value));
        // 开个根号：不开的话能量全挤在最左边几根上，右边看着像死掉了。
        target = Math.sqrt(raw) * 0.85 + raw * 0.15;
      }

      barCurrent[i] += (target - barCurrent[i]) * smoothing;

      final bar:FlxSprite = bars[i];
      bar.scale.y = Math.max(BAR_MIN_HEIGHT, barCurrent[i] * maxHeight);
      bar.alpha = BAR_BASE_ALPHA + barCurrent[i] * 0.58;
      // 一直可见：静音时也留一排底线，界面看起来才像「可视化条」而不是一片空背景。
      bar.visible = true;
    }
  }

  // ------------------------------------------------------------------
  // 位图工具
  // ------------------------------------------------------------------

  /**
   * 生成（或取出缓存的）模糊背景。
   *
   * 做法：把 `menuBG` 缩到 1/8，再缩到 1/16，然后用平滑采样放大到目标尺寸。
   * 两次缩小相当于把采样窗口叠到 16px 左右，肉眼看就是一层明显的背景虚化，
   * 代价只是一次性的几毫秒，比每帧跑着色器便宜太多。
   */
  static function blurredMenuBackground(targetWidth:Int):Null<FlxGraphic>
  {
    final cacheKey:String = 'menuBG@$targetWidth';

    final cached:Null<FlxGraphic> = blurCache.get(cacheKey);
    if (cached != null && !cached.isDestroyed) return cached;

    try
    {
      final source:Null<FlxGraphic> = FlxG.bitmap.add(Paths.image('menuBG'));
      if (source == null || source.bitmap == null) return null;

      final bitmap:BitmapData = source.bitmap;
      if (bitmap.width <= 0 || bitmap.height <= 0) return null;

      final targetHeight:Int = Std.int(targetWidth * bitmap.height / bitmap.width);

      final middleWidth:Int = Std.int(Math.max(2, bitmap.width / 8));
      final middleHeight:Int = Std.int(Math.max(2, bitmap.height / 8));
      final middle:BitmapData = new BitmapData(middleWidth, middleHeight, true, 0x00000000);

      final down:Matrix = new Matrix();
      down.scale(middleWidth / bitmap.width, middleHeight / bitmap.height);
      middle.draw(bitmap, down, null, null, null, true);

      final tinyWidth:Int = Std.int(Math.max(2, middleWidth / 2));
      final tinyHeight:Int = Std.int(Math.max(2, middleHeight / 2));
      final tiny:BitmapData = new BitmapData(tinyWidth, tinyHeight, true, 0x00000000);

      final down2:Matrix = new Matrix();
      down2.scale(tinyWidth / middleWidth, tinyHeight / middleHeight);
      tiny.draw(middle, down2, null, null, null, true);
      middle.dispose();

      final blurred:BitmapData = new BitmapData(targetWidth, targetHeight, true, 0x00000000);

      final up:Matrix = new Matrix();
      up.scale(targetWidth / tinyWidth, targetHeight / tinyHeight);
      blurred.draw(tiny, up, null, null, null, true);
      tiny.dispose();

      final graphic:Null<FlxGraphic> = FlxG.bitmap.add(blurred, false, 'freeplay:bgBlur:$cacheKey');

      if (graphic != null)
      {
        graphic.persist = true;
        blurCache.set(cacheKey, graphic);
      }

      return graphic;
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayBackdrop] 背景模糊失败: $e');
      return null;
    }
  }

  static function getPixelGraphic():FlxGraphic
  {
    if (pixelGraphic != null && !pixelGraphic.isDestroyed) return pixelGraphic;

    final bitmap:BitmapData = new BitmapData(1, 1, true, 0xFFFFFFFF);
    final graphic:Null<FlxGraphic> = FlxG.bitmap.add(bitmap, false, 'freeplay:visPixel');

    if (graphic != null)
    {
      graphic.persist = true;
      pixelGraphic = graphic;
      return graphic;
    }

    // 理论上到不了这里；真到了就给个空的，别让调用方拿到 null。
    pixelGraphic = FlxGraphic.fromBitmapData(bitmap, false, 'freeplay:visPixelFallback', true);
    return pixelGraphic;
  }
}
