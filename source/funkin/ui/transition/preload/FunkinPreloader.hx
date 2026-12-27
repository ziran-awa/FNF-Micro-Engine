package funkin.ui.transition.preload;

import funkin.util.L10n;
import openfl.events.MouseEvent;
import flash.display.Bitmap;
import flash.display.BitmapData;
import flash.display.Sprite;
import flash.Lib;
import flixel.system.FlxBasePreloader;
import funkin.util.MathUtil;
import funkin.save.Save;
import funkin.modding.PolymodHandler;
import funkin.modding.module.ModuleHandler;
import funkin.data.event.SongEventRegistry;
import funkin.data.song.SongRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.data.freeplay.player.PlayerRegistry;
import funkin.data.dialogue.ConversationRegistry;
import funkin.data.dialogue.DialogueBoxRegistry;
import funkin.data.dialogue.SpeakerRegistry;
import funkin.data.freeplay.style.FreeplayStyleRegistry;
import funkin.data.freeplay.album.AlbumRegistry;
import funkin.data.stage.StageRegistry;
import funkin.data.stickers.StickerRegistry;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.play.notes.notekind.NoteKindManager;
import openfl.display.Sprite;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;

using StringTools;

/** 一个启动步骤：显示文字 + 阻塞执行体（分帧执行，动画在步骤之间真实前进）。 */
typedef BootStep =
{
  var label:String;
  var run:Void->Void;
}

// Annotation embeds the asset in the executable for faster loading.
// Polymod can't override this, so we can't use this technique elsewhere.
#if FEATURE_TOUCH_HERE_TO_PLAY
@:bitmap('art/touchHereToPlay.png')
class TouchHereToPlayImage extends BitmapData
{
}
#end

/**
 * This preloader displays a VFD-esque display while the game downloads assets.
 */
class FunkinPreloader extends FlxBasePreloader
{
  /**
   * The width at the base resolution.
   * Scaled up/down appropriately as needed.
   */
  static final BASE_WIDTH:Float = 1280;

  /**
   * Margin at the sides and bottom, around the loading bar.
   */
  static final BAR_PADDING:Float = 20;

  /**
   * Display takes this long (in seconds) to fade in.
   */
  static final FADE_TIME:Float = 2.5;

  // Ratio between window size and BASE_WIDTH
  var ratio:Float = 0;

  var currentState:FunkinPreloaderState = FunkinPreloaderState.NotStarted;

  // private var downloadingAssetsStartTime:Float = -1;
  private var downloadingAssetsPercent:Float = -1;
  private var downloadingAssetsComplete:Bool = false;

  private var preloadingPlayAssetsPercent:Float = -1;
  private var preloadingPlayAssetsStartTime:Float = -1;
  private var preloadingPlayAssetsComplete:Bool = false;

  private var cachingGraphicsPercent:Float = -1;
  private var cachingGraphicsStartTime:Float = -1;
  private var cachingGraphicsComplete:Bool = false;

  private var cachingAudioPercent:Float = -1;
  private var cachingAudioStartTime:Float = -1;
  private var cachingAudioComplete:Bool = false;

  private var cachingDataPercent:Float = -1;
  private var cachingDataStartTime:Float = -1;
  private var cachingDataComplete:Bool = false;

  private var parsingSpritesheetsPercent:Float = -1;
  private var parsingSpritesheetsStartTime:Float = -1;
  private var parsingSpritesheetsComplete:Bool = false;

  private var parsingStagesPercent:Float = -1;
  private var parsingStagesStartTime:Float = -1;
  private var parsingStagesComplete:Bool = false;

  private var parsingCharactersPercent:Float = -1;
  private var parsingCharactersStartTime:Float = -1;
  private var parsingCharactersComplete:Bool = false;

  private var parsingSongsPercent:Float = -1;
  private var parsingSongsStartTime:Float = -1;
  private var parsingSongsComplete:Bool = false;

  private var initializingScriptsPercent:Float = -1;

  private var cachingCoreAssetsPercent:Float = -1;

  // ---- 分帧启动序列 ----
  // 重量级启动步骤（存档 / mod 加载 / 数据解析 / 角色与模块缓存）从 InitState 的加载屏挪到这里，
  // 由预加载屏直接展示真实进度。preloader 阶段 FlxGame 尚未创建（FlxG 不可用），
  // 但这些步骤只依赖 openfl Assets / 文件系统 / 存档，可以安全执行。

  /** 待执行的启动步骤队列（进入 LoadingMods 阶段时构建）。 */
  var bootSteps:Array<BootStep> = [];

  /** 当前步骤序号（已完成数）。 */
  var bootStepIndex:Int = 0;

  /** 当前步骤名是否已提前一帧上屏：每个步骤先渲染一帧它的名字，再在下一帧阻塞执行它。 */
  var bootLabelArmed:Bool = false;

  // 供 enum `FunkinPreloaderState.getProgressLeftText` 读取（enum 无法访问实例字段）。
  /**
   * 当前 boot 步骤的标题。
   *
   * ★ 初值**不能**是 `L10n.t(...)`：预加载器本身就是注册资源库的那个，静态初始化时库还没好。
   * 空串在第一步 `run()` 之前不会显示，`updateState()` 会立刻把它赋成步骤标题。
   */
  public static var bootStepLabel:String = '';
  public static var bootStepNumber:Int = 0;
  public static var bootStepTotal:Int = 0;

  /**
   * The timestamp when the other steps completed and the `Finishing up` step started.
   */
  private var completeTime:Float = -1;

  // Graphics
  #if FEATURE_TOUCH_HERE_TO_PLAY
  var touchHereToPlay:Bitmap;
  var touchHereSprite:Sprite;
  #end
  var progressLeftText:TextField;

  /**
   * 预加载屏用的字体**族名**。
   *
   * `openfl.text.TextFormat` 走的是 `TextEngine.findFont()`，只认族名；以前这里传的是
   * `Paths.UI_FONT_PATH`（`assets/fonts/Atlas.ttf` 这个路径），它既不是族名也不会触发
   * `Assets.getFont()` 的注册，于是静默回退到系统默认字体 —— 安卓上那套字体没有 CJK 字形，
   * 中文状态文字就整行空白，看起来像「预加载时没有文字」。
   */
  static var preloadFontFamily:Null<String> = null;
  static var preloadFontEmbedded:Bool = false;

  var vfdShader:VFDOverlay;
  var vfdBitmap:Bitmap;

  // 中间旋转加载动画（8 点圆环）
  var spinner:openfl.display.Sprite;
  // 加载完成时的对勾
  var checkMark:openfl.display.Sprite;
  inline static var SPINNER_DOT_COUNT:Int = 8;
  inline static var SPINNER_DOT_RADIUS:Float = 6;
  inline static var SPINNER_RING_RADIUS:Float = 40;
  inline static var SPINNER_SPEED:Float = 360.0; // 度/秒
  inline static var CHECK_FADE_TIME:Float = 0.3;

  public function new()
  {
    super(Constants.PRELOADER_MIN_STAGE_TIME);

    trace(' PRELOADER '.bold().bg_note_left() + ' Starting custom preloader...');
  }

  override function create():Void
  {
    // Nothing happens in the base preloader.
    super.create();

    // Background color.
    Lib.current.stage.color = Constants.COLOR_PRELOADER_BG;

    // Width and height of the preloader.
    // Reference: Mobile resolution actually spits out smaller number
    // this._width is 893 on iPhone 14 Pro
    // and this._height is 393
    // so a few lines lower
    // ratio = 893 / 1280 / 2.0 = ~0.3 on iPhone
    // ratio = 1280 / 1280 / 2.0 = 0.5 on desktop
    // However on Android, this._width/_height are the devices actual resolution.
    this._width = Lib.current.stage.stageWidth;
    this._height = Lib.current.stage.stageHeight;

    trace(' PRELOADER '.bold().bg_note_left() + ' Resolution: ${this._width}x${this._height}');

    // Scale assets to the screen size.
    // Desktop is always 1:1 scale, mobile needs DPI normalization for consistent positioning
    #if mobile
    var display = Lib.current.stage.window.display;
    var dpiScale = display.dpi / 160.0; // 160 is Android's baseline DPI
    var normalizedWidth = this._width / dpiScale;
    ratio = normalizedWidth / BASE_WIDTH;
    #else
    ratio = 1.0; // Desktop is always 1:1 scale
    #end

    // 中间旋转加载动画（8 点圆环）
    spinner = new openfl.display.Sprite();
    for (i in 0...SPINNER_DOT_COUNT)
    {
      var dot:openfl.display.Sprite = new openfl.display.Sprite();
      dot.graphics.beginFill(Constants.COLOR_PRELOADER_BAR, 0.15 + (i / SPINNER_DOT_COUNT) * 0.85);
      dot.graphics.drawCircle(0, 0, SPINNER_DOT_RADIUS);
      dot.graphics.endFill();
      var angle:Float = i * (Math.PI * 2 / SPINNER_DOT_COUNT);
      dot.x = Math.cos(angle) * SPINNER_RING_RADIUS;
      dot.y = Math.sin(angle) * SPINNER_RING_RADIUS;
      spinner.addChild(dot);
    }
    spinner.x = this._width / 2;
    spinner.y = this._height / 2 - 30;
    addChild(spinner);

    // 加载完成时的对勾（初始隐藏，Complete 后淡入替换圆环）
    checkMark = new openfl.display.Sprite();
    checkMark.graphics.lineStyle(8, Constants.COLOR_PRELOADER_BAR, 1);
    checkMark.graphics.moveTo(-22, 0);
    checkMark.graphics.lineTo(-6, 16);
    checkMark.graphics.lineTo(24, -14);
    checkMark.x = this._width / 2;
    checkMark.y = this._height / 2 - 30;
    checkMark.alpha = 0.0;
    addChild(checkMark);

    // 圆环底下居中状态文字：MiSans（Atlas.ttf），必须先解析出族名再建 TextFormat。
    resolvePreloadFont();
    trace(' PRELOADER '.bold().bg_note_left() + ' Text font: "' + preloadFontFamily + '" (embedded=' + preloadFontEmbedded + ')');
    final fontSize:Int = Std.int(Math.max(12, 32 * ratio));
    progressLeftText = makeText(0, spinner.y + SPINNER_RING_RADIUS + 24 * ratio, '', Constants.COLOR_PRELOADER_BAR);
    progressLeftText.embedFonts = preloadFontEmbedded;
    progressLeftText.defaultTextFormat = makeTextFormat(fontSize);
    progressLeftText.width = this._width;
    addChild(progressLeftText);

    vfdBitmap = new Bitmap(new BitmapData(this._width, this._height, true, 0xFFFFFFFF));
    addChild(vfdBitmap);

    vfdShader = new VFDOverlay();
    vfdBitmap.shader = vfdShader;

    #if FEATURE_TOUCH_HERE_TO_PLAY
    touchHereToPlay = createBitmap(TouchHereToPlayImage, function(bmp:Bitmap)
    {
      // Scale and center the touch to start image.
      // We have to do this inside the async call, after the image size is known.
      bmp.scaleX = bmp.scaleY = ratio * 0.5;
      bmp.x = (this._width - bmp.width) / 2;
      bmp.y = (this._height - bmp.height) / 2;
    });
    touchHereToPlay.alpha = 0.0;

    touchHereSprite = new Sprite();
    touchHereSprite.buttonMode = false;
    touchHereSprite.addChild(touchHereToPlay);
    addChild(touchHereSprite);
    #end
  }

  /**
   * 解析 MiSans 的族名，并顺手把嵌入字体注册给 OpenFL。
   *
   * 预加载屏跑在 `FlxGame` 之前，用不了 `FlxText.set_font()`（它会自己把资产路径换算成族名），
   * 所以这里得自己走 `openfl.utils.Assets.getFont()`。`ApplicationMain.create()` 里
   * `ManifestResources.init()` 在 preloader 之前执行，asset 表与字体此时已经就绪。
   * 万一某个 target 上还没就绪，再退回 lime 生成的 `@:font` 类自行 `registerFont()`；
   * 两条都失败才用裸族名 + 系统字体（至少英文能显示，不会整行消失）。
   */
  static function resolvePreloadFont():Void
  {
    if (preloadFontFamily != null) return;

    try
    {
      final font:Null<openfl.text.Font> = openfl.utils.Assets.getFont(Paths.uiFont());
      if (font != null && font.fontName != null && font.fontName.length > 0)
      {
        preloadFontFamily = font.fontName;
        preloadFontEmbedded = true;
        return;
      }
    }
    catch (e:Dynamic)
    {
      trace(' PRELOADER '.bold().bg_note_left() + ' UI font asset not ready: ' + Std.string(e));
    }

    // lime 按 target 分支生成的类名不一样，两个都试。
    for (name in ['__ASSET__OPENFL__assets_fonts_atlas_ttf', '__ASSET__assets_fonts_atlas_ttf'])
    {
      try
      {
        final cls:Null<Class<Dynamic>> = Type.resolveClass(name);
        if (cls == null) continue;

        openfl.text.Font.registerFont(cast cls);
        final font:openfl.text.Font = Type.createInstance(cls, []);
        if (font != null && font.fontName != null && font.fontName.length > 0)
        {
          preloadFontFamily = font.fontName;
          preloadFontEmbedded = true;
          return;
        }
      }
      catch (e:Dynamic) {}
    }

    // 兜底：族名来自 TTF 的 name ID 1（`MiSans`）。不 embed，让系统字体接手。
    preloadFontFamily = Paths.UI_FONT_FAMILY;
    preloadFontEmbedded = false;
  }

  static function makeTextFormat(fontSize:Int):TextFormat
  {
    final format:TextFormat = new TextFormat(preloadFontFamily ?? Paths.UI_FONT_FAMILY, fontSize, Constants.COLOR_PRELOADER_BAR, true);
    format.align = TextFormatAlign.CENTER;
    return format;
  }

  function makeText(txtX:Float, txtY:Float, txt:String, color:Int):TextField
  {
    var text:TextField = new TextField();
    text.selectable = false;
    text.width = this._width - BAR_PADDING * 2;
    text.x = txtX;
    text.y = txtY;
    text.text = txt;
    text.textColor = color;
    return text;
  }

  var lastElapsed:Float = 0.0;

  override function update(percent:Float):Void
  {
    var elapsed:Float = (#if hl Sys.time() * 1000.0 #else Date.now().getTime() #end - this._startTime) / 1000.0;

    vfdShader.update(elapsed * 100);

    // 旋转中间加载动画
    if (spinner != null) spinner.rotation = elapsed * SPINNER_SPEED;

    downloadingAssetsPercent = percent;
    var loadPercent:Float = updateState(percent, elapsed);
    updateGraphics(loadPercent, elapsed);

    lastElapsed = elapsed;
  }

  function updateState(percent:Float, elapsed:Float):Float
  {
    switch (currentState)
    {
      case FunkinPreloaderState.NotStarted:
        if (downloadingAssetsPercent > 0.0) currentState = FunkinPreloaderState.DownloadingAssets;

        return percent;

      case FunkinPreloaderState.DownloadingAssets:
        // Sometimes percent doesn't go to 100%, it's a floating point error.
        if (downloadingAssetsPercent >= 1.0
          || (elapsed > Constants.PRELOADER_MIN_STAGE_TIME
            && downloadingAssetsComplete)) currentState = FunkinPreloaderState.PreloadingPlayAssets;

        return percent;

      case FunkinPreloaderState.PreloadingPlayAssets:
        if (preloadingPlayAssetsPercent < 0.0)
        {
          preloadingPlayAssetsStartTime = elapsed;
          preloadingPlayAssetsPercent = 0.0;

          // This is quick enough to do synchronously.
          // Assets.initialize();

          /*
            // Make a future to retrieve the manifest
            var future:Future<lime.utils.AssetLibrary> = Assets.preloadLibrary('gameplay');

            future.onProgress((loaded:Int, total:Int) -> {
              preloadingPlayAssetsPercent = loaded / total;
            });
            future.onComplete((library:lime.utils.AssetLibrary) -> {
            });
           */

          // TODO: Reimplement this.
          preloadingPlayAssetsPercent = 1.0;
          preloadingPlayAssetsComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedPreloadingPlayAssets:Float = elapsed - preloadingPlayAssetsStartTime;
          if (preloadingPlayAssetsComplete && elapsedPreloadingPlayAssets >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.InitializingScripts;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (preloadingPlayAssetsPercent < (elapsedPreloadingPlayAssets / Constants.PRELOADER_MIN_STAGE_TIME)) return preloadingPlayAssetsPercent;
            else
              return elapsedPreloadingPlayAssets / Constants.PRELOADER_MIN_STAGE_TIME;
          }
        }
        else
        {
          if (preloadingPlayAssetsComplete) currentState = FunkinPreloaderState.InitializingScripts;
        }

        return preloadingPlayAssetsPercent;

      case FunkinPreloaderState.InitializingScripts:
        if (initializingScriptsPercent < 0.0)
        {
          initializingScriptsPercent = 0.0;

          /*
            var future:Future<Array<String>> = []; // PolymodHandler.loadNoModsAsync();

            future.onProgress((loaded:Int, total:Int) -> {
              trace('PolymodHandler.loadNoModsAsync() progress: ' + loaded + '/' + total);
              initializingScriptsPercent = loaded / total;
            });
            future.onComplete((result:Array<String>) -> {
              trace('Completed initializing scripts: ' + result);
            });
           */

          initializingScriptsPercent = 1.0;
          currentState = FunkinPreloaderState.CachingGraphics;
          return 0.0;
        }

        return initializingScriptsPercent;

      case CachingGraphics:
        if (cachingGraphicsPercent < 0)
        {
          cachingGraphicsPercent = 0.0;
          cachingGraphicsStartTime = elapsed;

          /*
            var assetsToCache:Array<String> = []; // Assets.listGraphics('core');

            var future:Future<Array<String>> = []; // Assets.cacheAssets(assetsToCache);
            future.onProgress((loaded:Int, total:Int) -> {
              cachingGraphicsPercent = loaded / total;
            });
            future.onComplete((_result) -> {
              trace('Completed caching graphics.');
            });
           */

          // TODO: Reimplement this.
          cachingGraphicsPercent = 1.0;
          cachingGraphicsComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedCachingGraphics:Float = elapsed - cachingGraphicsStartTime;
          if (cachingGraphicsComplete && elapsedCachingGraphics >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.CachingAudio;
            return 0.0;
          }
          else
          {
            if (cachingGraphicsPercent < (elapsedCachingGraphics / Constants.PRELOADER_MIN_STAGE_TIME))
            {
              // Return real progress if it's lower.
              return cachingGraphicsPercent;
            }
            else
            {
              // Return simulated progress if it's higher.
              return elapsedCachingGraphics / Constants.PRELOADER_MIN_STAGE_TIME;
            }
          }
        }
        else
        {
          if (cachingGraphicsComplete)
          {
            currentState = FunkinPreloaderState.CachingAudio;
            return 0.0;
          }
          else
          {
            return cachingGraphicsPercent;
          }
        }

      case CachingAudio:
        if (cachingAudioPercent < 0)
        {
          cachingAudioPercent = 0.0;
          cachingAudioStartTime = elapsed;

          var assetsToCache:Array<String> = []; // Assets.listSound('core');

          /*
            var future:Future<Array<String>> = []; // Assets.cacheAssets(assetsToCache);

            future.onProgress((loaded:Int, total:Int) -> {
              cachingAudioPercent = loaded / total;
            });
            future.onComplete((_result) -> {
              trace('Completed caching audio.');
            });
           */

          // TODO: Reimplement this.
          cachingAudioPercent = 1.0;
          cachingAudioComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedCachingAudio:Float = elapsed - cachingAudioStartTime;
          if (cachingAudioComplete && elapsedCachingAudio >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.CachingData;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (cachingAudioPercent < (elapsedCachingAudio / Constants.PRELOADER_MIN_STAGE_TIME))
            {
              return cachingAudioPercent;
            }
            else
            {
              return elapsedCachingAudio / Constants.PRELOADER_MIN_STAGE_TIME;
            }
          }
        }
        else
        {
          if (cachingAudioComplete)
          {
            currentState = FunkinPreloaderState.CachingData;
            return 0.0;
          }
          else
          {
            return cachingAudioPercent;
          }
        }

      case CachingData:
        if (cachingDataPercent < 0)
        {
          cachingDataPercent = 0.0;
          cachingDataStartTime = elapsed;

          var assetsToCache:Array<String> = [];
          var sparrowFramesToCache:Array<String> = [];

          // Core files
          // assetsToCache = assetsToCache.concat(Assets.listText('core'));
          // assetsToCache = assetsToCache.concat(Assets.listJSON('core'));
          // Core spritesheets
          // assetsToCache = assetsToCache.concat(Assets.listXML('core'));

          // Gameplay files
          // assetsToCache = assetsToCache.concat(Assets.listText('gameplay'));
          // assetsToCache = assetsToCache.concat(Assets.listJSON('gameplay'));
          // We're not caching gameplay spritesheets here because they're fetched on demand.

          /*
            var future:Future<Array<String>> = [];
            // Assets.cacheAssets(assetsToCache, true);
            future.onProgress((loaded:Int, total:Int) -> {
              cachingDataPercent = loaded / total;
            });
            future.onComplete((_result) -> {
              trace('Completed caching data.');
            });
           */
          cachingDataPercent = 1.0;
          cachingDataComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedCachingData:Float = elapsed - cachingDataStartTime;
          if (cachingDataComplete && elapsedCachingData >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.ParsingSpritesheets;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (cachingDataPercent < (elapsedCachingData / Constants.PRELOADER_MIN_STAGE_TIME)) return cachingDataPercent;
            else
              return elapsedCachingData / Constants.PRELOADER_MIN_STAGE_TIME;
          }
        }
        else
        {
          if (cachingDataComplete)
          {
            currentState = FunkinPreloaderState.ParsingSpritesheets;
            return 0.0;
          }
        }

        return cachingDataPercent;

      case ParsingSpritesheets:
        if (parsingSpritesheetsPercent < 0)
        {
          parsingSpritesheetsPercent = 0.0;
          parsingSpritesheetsStartTime = elapsed;

          // Core spritesheets
          var sparrowFramesToCache = []; // Assets.listXML('core').map((xml:String) -> xml.replace('.xml', '').replace('core:assets/core/', ''));
          // We're not caching gameplay spritesheets here because they're fetched on demand.

          /*
            var future:Future<Array<String>> = []; // Assets.cacheSparrowFrames(sparrowFramesToCache, true);
            future.onProgress((loaded:Int, total:Int) -> {
              parsingSpritesheetsPercent = loaded / total;
            });
            future.onComplete((_result) -> {
              trace('Completed parsing spritesheets.');
            });
           */
          parsingSpritesheetsPercent = 1.0;
          parsingSpritesheetsComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedParsingSpritesheets:Float = elapsed - parsingSpritesheetsStartTime;
          if (parsingSpritesheetsComplete && elapsedParsingSpritesheets >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.ParsingStages;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (parsingSpritesheetsPercent < (elapsedParsingSpritesheets / Constants.PRELOADER_MIN_STAGE_TIME)) return parsingSpritesheetsPercent;
            else
              return elapsedParsingSpritesheets / Constants.PRELOADER_MIN_STAGE_TIME;
          }
        }
        else
        {
          if (parsingSpritesheetsComplete)
          {
            currentState = FunkinPreloaderState.ParsingStages;
            return 0.0;
          }
        }

        return parsingSpritesheetsPercent;

      case ParsingStages:
        if (parsingStagesPercent < 0)
        {
          parsingStagesPercent = 0.0;
          parsingStagesStartTime = elapsed;

          /*
            // TODO: Reimplement this.
            var future:Future<Array<String>> = []; // StageDataParser.loadStageCacheAsync();

            future.onProgress((loaded:Int, total:Int) -> {
              parsingStagesPercent = loaded / total;
            });

            future.onComplete((_result) -> {
              trace('Completed parsing stages.');
            });
           */

          parsingStagesPercent = 1.0;
          parsingStagesComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedParsingStages:Float = elapsed - parsingStagesStartTime;
          if (parsingStagesComplete && elapsedParsingStages >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.ParsingCharacters;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (parsingStagesPercent < (elapsedParsingStages / Constants.PRELOADER_MIN_STAGE_TIME)) return parsingStagesPercent;
            else
              return elapsedParsingStages / Constants.PRELOADER_MIN_STAGE_TIME;
          }
        }
        else
        {
          if (parsingStagesComplete)
          {
            currentState = FunkinPreloaderState.ParsingCharacters;
            return 0.0;
          }
        }

        return parsingStagesPercent;

      case ParsingCharacters:
        if (parsingCharactersPercent < 0)
        {
          parsingCharactersPercent = 0.0;
          parsingCharactersStartTime = elapsed;

          /*
            // TODO: Reimplement this.
            var future:Future<Array<String>> = []; // CharacterDataParser.loadCharacterCacheAsync();

            future.onProgress((loaded:Int, total:Int) -> {
              parsingCharactersPercent = loaded / total;
            });

            future.onComplete((_result) -> {
              trace('Completed parsing characters.');
            });
           */

          parsingCharactersPercent = 1.0;
          parsingCharactersComplete = true;
          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedParsingCharacters:Float = elapsed - parsingCharactersStartTime;
          if (parsingCharactersComplete && elapsedParsingCharacters >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.ParsingSongs;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (parsingCharactersPercent < (elapsedParsingCharacters / Constants.PRELOADER_MIN_STAGE_TIME)) return parsingCharactersPercent;
            else
              return elapsedParsingCharacters / Constants.PRELOADER_MIN_STAGE_TIME;
          }
        }
        else
        {
          if (parsingStagesComplete)
          {
            currentState = FunkinPreloaderState.ParsingSongs;
            return 0.0;
          }
        }

        return parsingCharactersPercent;

      case ParsingSongs:
        if (parsingSongsPercent < 0)
        {
          parsingSongsPercent = 0.0;
          parsingSongsStartTime = elapsed;

          /*
            // TODO: Reimplement this.
            var future:Future<Array<String>> = ;
            // SongDataParser.loadSongCacheAsync();

            future.onProgress((loaded:Int, total:Int) -> {
              parsingSongsPercent = loaded / total;
            });

            future.onComplete((_result) -> {
              trace('Completed parsing songs.');
            });
           */

          parsingSongsPercent = 1.0;
          parsingSongsComplete = true;

          return 0.0;
        }
        else if (Constants.PRELOADER_MIN_STAGE_TIME > 0)
        {
          var elapsedParsingSongs:Float = elapsed - parsingSongsStartTime;
          if (parsingSongsComplete && elapsedParsingSongs >= Constants.PRELOADER_MIN_STAGE_TIME)
          {
            currentState = FunkinPreloaderState.LoadingMods;
            return 0.0;
          }
          else
          {
            // We need to return SIMULATED progress here.
            if (parsingSongsPercent < (elapsedParsingSongs / Constants.PRELOADER_MIN_STAGE_TIME))
            {
              return parsingSongsPercent;
            }
            else
            {
              return elapsedParsingSongs / Constants.PRELOADER_MIN_STAGE_TIME;
            }
          }
        }
        else
        {
          if (parsingSongsComplete)
          {
            currentState = FunkinPreloaderState.LoadingMods;
            return 0.0;
          }
          else
          {
            return parsingSongsPercent;
          }
        }
      case LoadingMods:
        // 分帧启动序列：每帧先上屏下一步的名字（arm 一帧返回），下一帧执行该阻塞步骤；
        // 步骤之间 VFD 动画真实前进，进度按已完成步骤数计算。
        if (bootSteps.length == 0)
        {
          bootSteps = buildBootSteps();
          bootStepIndex = 0;
          bootStepTotal = bootSteps.length;
          bootLabelArmed = false;
        }

        if (bootStepIndex < bootStepTotal)
        {
          if (!bootLabelArmed)
          {
            bootStepLabel = bootSteps[bootStepIndex].label;
            bootStepNumber = bootStepIndex;
            bootLabelArmed = true;
            return bootStepIndex / bootStepTotal;
          }

          var step:BootStep = bootSteps[bootStepIndex];
          bootStepIndex++;
          bootStepNumber = bootStepIndex;
          bootLabelArmed = false;
          step.run();
          return bootStepIndex / bootStepTotal;
        }

        // 资源库与 Polymod 合并池到这里都已就绪。主动读一次语言包：
        // 首个界面（标题页 / 公告弹窗）不必等 `t()` 第一次调用来触发加载，
        // 日志里也能直接看到 `[L10n] Loaded zh (N strings)`。
        funkin.util.L10n.preload();

        currentState = FunkinPreloaderState.Complete;
        return 1.0;

      case FunkinPreloaderState.Complete:
        if (completeTime <= 0)
        {
          completeTime = elapsed;
        }

        return 1.0;
      #if FEATURE_TOUCH_HERE_TO_PLAY
      case FunkinPreloaderState.TouchHereToPlay:
        if (completeTime < 0)
        {
          completeTime = elapsed;
        }

        if (touchHereToPlay.alpha < 1.0)
        {
          touchHereSprite.buttonMode = true;
          touchHereToPlay.alpha = 1.0;
          removeChild(vfdBitmap);

          addEventListener(MouseEvent.CLICK, onTouchHereToPlay);
          touchHereSprite.addEventListener(MouseEvent.MOUSE_OVER, overTouchHereToPlay);
          touchHereSprite.addEventListener(MouseEvent.MOUSE_DOWN, mouseDownTouchHereToPlay);
          touchHereSprite.addEventListener(MouseEvent.MOUSE_OUT, outTouchHereToPlay);
        }

        return 1.0;
      #end

      default:
        // Do nothing.
    }

    return 0.0;
  }

  /**
   * 构建分帧启动步骤队列。
   * 顺序与原 InitState 的 boot 序列一致：mod 必须先于数据解析，注册表必须先于角色缓存与模块。
   * 全部步骤不依赖 FlxG（本阶段 FlxGame 尚未创建）；需要 FlxG 的工作
   * （Psych 全局脚本、模块回调、FunkinMemory.initialCache）仍留在 InitState。
   */
  function buildBootSteps():Array<BootStep>
  {
    final steps:Array<BootStep> = [{
      label: L10n.t('preload.ui_加载存档_3e4afb'),
      run: function()
      {
        // Preloader 阶段早于 Main.setupGame()，先加载存档，后续 mod 列表配置才能被读取。
        Save.load();
      }
    }, {
      label: L10n.t('preload.ui_加载模组_3d837a'),
      run: function()
      {
        // Load mods to override assets.
        // Mods can be toggled from the Mods menu in the main menu; when the player has never
        // configured their mod list, this loads every installed mod, same as it always did.
        PolymodHandler.loadEnabledMods();

        // Psych Engine mods live in the same `mods/` folder but use their own metadata and
        // layout, so read them separately once Polymod has finished with the directory.
        PolymodHandler.scanPsychMods();

        // MicroMod 是第三种独立格式（识别标志 `project.json`），与上面两类互斥。
        // 这一步只做识别与摘要，不加载内容，因此放在这里最安全。
        funkin.modding.micromod.MicroModHandler.scan();

        // 本引擎自有的资源扩展包（`assetsmod.json`）。它靠 Polymod 把 `data/` 与
        // `shared/images/` 合并进资源池，所以这里只做「装得对不对」的校验：包里混进
        // UI / 舞台这类必需资源时，玩家一关包就会缺东西，只记日志（做包的人看）。
        funkin.modding.AssetsModHandler.validateInstalledPacks();

        // 本引擎自有的**基础内容包**（`basegame.json`）：整个游戏的内容层。装得对不对同样是
        // 「做包的人看日志」，缺包/被关掉则由下面的 `reportMissing()` 给玩家一条提示。
        funkin.modding.BaseGameHandler.validateInstalled();
      }
    }, {
      label: L10n.t('preload.ui_解析歌曲与关卡数据_06b88d'),
      run: function()
      {
        SongEventRegistry.loadEventCache(); // SongEventRegistry is structured differently so it's not a BaseRegistry.
        SongRegistry.instance.loadEntries();
        LevelRegistry.instance.loadEntries();
      }
    }, {
      label: L10n.t('preload.ui_解析样式与舞台数据_650a4b'),
      run: function()
      {
        NoteStyleRegistry.instance.loadEntries();
        PlayerRegistry.instance.loadEntries();
        ConversationRegistry.instance.loadEntries();
        DialogueBoxRegistry.instance.loadEntries();
        SpeakerRegistry.instance.loadEntries();
        FreeplayStyleRegistry.instance.loadEntries();
        AlbumRegistry.instance.loadEntries();
        StageRegistry.instance.loadEntries();
        StickerRegistry.instance.loadEntries();
      }
    }, {
      label: L10n.t('preload.ui_解析角色与模块_044bbb'),
      run: function()
      {
        // TODO: CharacterDataParser doesn't use json2object, so it's way slower than the other parsers and more prone to syntax errors.
        // Move it to use a BaseRegistry.
        CharacterDataParser.loadCharacterCache();

        // 角色全都解析完之后，再集中报一次「哪个按周拆分的角色包没生效」。
        // 放在这里是因为 `NotificationCenter` 的队列会自动等到有 stage 再弹。
        funkin.modding.AssetsModHandler.reportMissingPacks();

        // 内容包缺失/被关掉/是空包：只弹一条 toast（没有可玩的曲目），并把原因写进日志。
        // 放在这里的原因和上面一样 —— 这时 `ModRegistry` 已经扫完，`NotificationCenter`
        // 也已经挂到 stage 上了。
        funkin.modding.BaseGameHandler.reportMissing();

        NoteKindManager.initialize();

        ModuleHandler.loadModuleCache();
        ModuleHandler.callOnCreate();
      }
    },];

    #if android
    // 把 APK 里打包好的 Psych / CodeName 资源释放到 mods 同级的共享目录，供移动端源码引擎读取。
    steps.insert(2, {
      label: '准备 Psych / Codename 资源',
      run: function()
      {
        funkin.system.MobileSourceAssets.ensureAll();
        funkin.system.EngineMode.detect(true);
      }
    });
    #end

    return steps;
  }

  #if FEATURE_TOUCH_HERE_TO_PLAY
  function overTouchHereToPlay(e:MouseEvent):Void
  {
    scaleAndCenter(touchHereToPlay, ratio * 1.1 * 0.5);
  }

  function outTouchHereToPlay(e:MouseEvent):Void
  {
    scaleAndCenter(touchHereToPlay, ratio * 0.5);
  }

  function mouseDownTouchHereToPlay(e:MouseEvent):Void
  {
    touchHereToPlay.y += 10;
  }

  function onTouchHereToPlay(e:MouseEvent):Void
  {
    scaleAndCenter(touchHereToPlay, ratio * 0.5);

    removeEventListener(MouseEvent.CLICK, onTouchHereToPlay);
    touchHereSprite.removeEventListener(MouseEvent.MOUSE_OVER, overTouchHereToPlay);
    touchHereSprite.removeEventListener(MouseEvent.MOUSE_OUT, outTouchHereToPlay);
    touchHereSprite.removeEventListener(MouseEvent.MOUSE_DOWN, mouseDownTouchHereToPlay);

    // This is the actual thing that makes the game load.
    immediatelyStartGame();
  }

  function scaleAndCenter(bmp:Bitmap, scale:Float)
  {
    bmp.scaleX = bmp.scaleY = scale;
    bmp.x = (this._width - bmp.width) / 2;
    bmp.y = (this._height - bmp.height) / 2;
  }
  #end

  public static final TOTAL_STEPS:Int = 12;
  static final ELLIPSIS_TIME:Float = 0.5;

  function updateGraphics(percent:Float, elapsed:Float):Void
  {
    // 加载完成：圆环换成对勾
    if (completeTime > 0.0)
    {
      if (spinner != null) spinner.visible = false;
      if (checkMark != null)
      {
        checkMark.alpha = Math.min(1.0, (elapsed - completeTime) / CHECK_FADE_TIME);
      }
    }

    // Render display (including transition out)
    if (completeTime > 0.0)
    {
      var elapsedFinished:Float = renderDisplayFadeOut(elapsed);
      if (elapsedFinished > FADE_TIME)
      {
        #if FEATURE_TOUCH_HERE_TO_PLAY
        // The display has faded out, but we're not quite done yet.
        // In order to prevent autoplay issues, we need the user to click after the loading finishes.
        currentState = FunkinPreloaderState.TouchHereToPlay;
        #else
        immediatelyStartGame();
        #end
      }
    }

    // Cycle ellipsis count to show loading
    var ellipsisCount:Int = Std.int(elapsed / ELLIPSIS_TIME) % 3 + 1;
    var ellipsis:String = '';
    for (_ in 0...ellipsisCount)
      ellipsis += '.';

    // Render status text
    updateProgressLeftText(currentState.getProgressLeftText(TOTAL_STEPS, ellipsis));

    if (currentState.getProgressLeftText() != null)
    {
      var percentage:Int = Math.floor(percent * 100);
      trace(' PRELOADER '.bold().bg_note_left() + ' $currentState ($percentage%, $elapsed sec)');
    }

    super.update(percent);
  }

  function updateProgressLeftText(text:Null<String>):Void
  {
    if (progressLeftText == null) return;

    if (text == null)
    {
      progressLeftText.alpha = 0.0;
      return;
    }

    if (progressLeftText.text != text)
    {
      // 字体可能要过一两帧才注册好，每次换文案都把格式重设一遍。
      // 注意这里必须用「族名」而不是资产路径，且 embedFonts 要跟着打开，
      // 否则 openfl 会静默退回安卓上那个没有中文的默认字体。
      progressLeftText.embedFonts = preloadFontEmbedded;
      final format:TextFormat = makeTextFormat(Std.int(Math.max(12, 32 * ratio)));
      progressLeftText.defaultTextFormat = format;
      progressLeftText.text = text;
      progressLeftText.setTextFormat(format);
    }

    // TouchHereToPlay 会把 alpha 清 0；回到有文案的状态时要放回来（淡出阶段除外）。
    if (completeTime <= 0.0 && progressLeftText.alpha < 1.0) progressLeftText.alpha = 1.0;
  }

  /**
   * Whether or not we are in flipped landscape device rotation,
   * generally for mobile to accomodate the device notch!
   * @return Bool
   */
  function isLandscapeFlipped():Bool
  {
    return lime.system.System.getDisplayOrientation(lime.app.Application.current.window.display) == DISPLAY_ORIENTATION_LANDSCAPE_FLIPPED;
  }

  function immediatelyStartGame():Void
  {
    _loaded = true;
  }

  /**
   * Fade out the VFD display pieces.
   * @param	elapsed Elapsed time since the preloader started.
   * @return	Elapsed time since the preloader pieces started fading out.
   */
  function renderDisplayFadeOut(elapsed:Float):Float
  {
    // Fade-out takes FADE_TIME seconds.
    var elapsedFinished:Float = elapsed - completeTime;
    var alphaToFade:Float = 1.0 - MathUtil.easeInOutCirc(elapsedFinished / FADE_TIME);

    // Fade out progress bar too.
    progressLeftText.alpha = alphaToFade;
    if (spinner != null) spinner.alpha = alphaToFade;
    if (checkMark != null) checkMark.alpha = Math.min(checkMark.alpha, alphaToFade);

    return elapsedFinished;
  }

  override function destroy():Void
  {
    // Ensure the graphics are properly destroyed and GC'd.
    super.destroy();
  }

  override function onLoaded():Void
  {
    super.onLoaded();
    // We're not ACTUALLY finished.
    // This function gets called when the DownloadingAssets step is done.
    // We need to wait for the other steps, then the display to fade out.
    _loaded = false;
    downloadingAssetsComplete = true;
  }
}

enum abstract FunkinPreloaderState(String) to String
{
  /**
   * The state before downloading has begun.
   * Moves to either `DownloadingAssets` or `CachingGraphics` based on platform.
   */
  var NotStarted;

  /**
   * Downloading assets.
   * On HTML5, Lime will do this for us, before calling `onLoaded`.
   * On Native, this step will be completed immediately, and we'll go straight to `CachingGraphics`.
   */
  var DownloadingAssets;

  /**
   * Preloading play assets.
   * Loads the `manifest.json` for the `gameplay` library.
   * If we make the base preloader do this, it will download all the assets as well,
   * so we have to do it ourselves.
   */
  var PreloadingPlayAssets;

  /**
   * Loading FireTongue, loading Polymod, parsing and instantiating module scripts.
   */
  var InitializingScripts;

  /**
   * Loading all graphics from the `core` library to the cache.
   */
  var CachingGraphics;

  /**
   * Loading all audio from the `core` library to the cache.
   */
  var CachingAudio;

  /**
   * Loading all data files from the `core` library to the cache.
   */
  var CachingData;

  /**
   * Parsing all XML files from the `core` library into FlxFramesCollections and caching them.
   */
  var ParsingSpritesheets;

  /**
   * Parsing stage data and scripts.
   */
  var ParsingStages;

  /**
   * Parsing character data and scripts.
   */
  var ParsingCharacters;

  /**
   * Parsing song data and scripts.
   */
  var ParsingSongs;

  /**
   * 分帧执行重量级启动步骤（存档 / mod 加载 / 数据解析 / 角色与模块缓存）。
   */
  var LoadingMods;

  /**
   * Finishing up.
   */
  var Complete;

  #if FEATURE_TOUCH_HERE_TO_PLAY
  /**
   * Touch Here to Play is displayed.
   */
  var TouchHereToPlay;
  #end

  /**
   * Formats the status text for progress bar display.
   * @param steps The total number of steps. Defaults to `FunkinPreloader.TOTAL_STEPS`.
   * @param suffix What to append to the end of the text, usually those dynamic ellipsis. Defaults to an empty string.
   * @return String 'Loading \n0/$steps $suffix' for example
   */
  public function getProgressLeftText(?steps:Int, ?suffix:String):String
  {
    steps = steps ?? FunkinPreloader.TOTAL_STEPS;
    suffix = suffix ?? '';
    switch (this)
    {
      case NotStarted:
        return L10n.t('preload.ui_加载中n0stepssu_8bef12', [steps, suffix]);
      case DownloadingAssets:
        return L10n.t('preload.ui_下载资源n1stepss_8067ac', [steps, suffix]);
      case PreloadingPlayAssets:
        return L10n.t('preload.ui_预加载资源n2steps_bbc724', [steps, suffix]);
      case InitializingScripts:
        return L10n.t('preload.ui_初始化脚本n3steps_76b1d1', [steps, suffix]);
      case CachingGraphics:
        return L10n.t('preload.ui_缓存图形n4stepss_a71b48', [steps, suffix]);
      case CachingAudio:
        return L10n.t('preload.ui_缓存音频n5stepss_a7ebe3', [steps, suffix]);
      case CachingData:
        return L10n.t('preload.ui_缓存数据n6stepss_b243db', [steps, suffix]);
      case ParsingSpritesheets:
        return L10n.t('preload.ui_解析精灵表n7steps_7b7988', [steps, suffix]);
      case ParsingStages:
        return L10n.t('preload.ui_解析关卡n8stepss_d92f52', [steps, suffix]);
      case ParsingCharacters:
        return L10n.t('preload.ui_解析角色n9stepss_01279d', [steps, suffix]);
      case ParsingSongs:
        return L10n.t('preload.ui_解析歌曲n10steps_53c143', [steps, suffix]);
      case LoadingMods:
        return '${FunkinPreloader.bootStepLabel} \n${FunkinPreloader.bootStepNumber}/$steps $suffix';
      case Complete:
        return L10n.t('preload.ui_完成nstepsstep_92238a', [steps, steps, suffix]);
      #if FEATURE_TOUCH_HERE_TO_PLAY
      case TouchHereToPlay:
        return null; // return null here to hide the text
      #end
      default:
        return null;
    }
  }
}
