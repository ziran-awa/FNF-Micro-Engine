package funkin;

#if (mobile || virtual_controls)
// 注意：导入模块不会自动把模块里的其它顶层类型带进作用域，所以 `FunkinHitboxControlSchemes`
// 必须显式再导一次（它和 `FunkinHitbox` 类在同一个文件里）。
import funkin.mobile.ui.FunkinHitbox;
import funkin.mobile.ui.FunkinHitbox.FunkinHitboxControlSchemes;
#end
import funkin.save.Save;
import funkin.util.AudioDeviceUtil;
import funkin.util.WindowUtil;
import funkin.util.HapticUtil.HapticsMode;
import funkin.ui.debug.FunkinDebugDisplay.DebugDisplayMode;
import funkin.audio.FunkinSound;
import funkin.graphics.FunkinSprite;
import flixel.FlxSprite;

/**
 * A core class which provides a store of user-configurable, globally relevant values.
 */
@:nullSafety
class Preferences
{
  /**
   * FPS
   * Always the refresh rate of the display on mobile, or 60 on web.
   * @default `60`
   */
  public static var framerate(get, set):Int;

  static function get_framerate():Int
  {
    #if web
    return 60;
    #elseif mobile
    // 移动端固定跟随屏幕刷新率（SDL 报的值，低于 60 时按 60 算）。
    return Save.displayRefreshRate();
    #else
    return Save?.instance?.options?.framerate ?? Save.displayRefreshRate();
    #end
  }

  static function set_framerate(value:Int):Int
  {
    #if web
    return 60;
    #elseif mobile
    var refreshRate:Int = FlxG.stage.window.displayMode.refreshRate;

    if (refreshRate < 60) refreshRate = 60;

    return refreshRate;
    #else
    var save:Save = Save.instance;
    save.options.framerate = value;
    Save.system.flush();

    if (!unlockedFramerate)
    {
      FlxG.updateFramerate = value;
      if (!independentRender) FlxG.drawFramerate = value;
    }

    return value;
    #end
  }

  /** 调试显示模式里大号数字显示 TPS 还是 FPS（`"TPS"` / `"FPS"`）。 */
  public static var fpsDisplayMode(get, set):String;

  static function get_fpsDisplayMode():String
  {
    final mode:Null<String> = Save?.instance?.options?.fpsDisplayMode;
    return (mode == 'FPS') ? 'FPS' : 'TPS';
  }

  static function set_fpsDisplayMode(value:String):String
  {
    final safe:String = (value == 'FPS') ? 'FPS' : 'TPS';
    final save:Save = Save.instance;
    if (save != null)
    {
      save.options.fpsDisplayMode = safe;
      Save.system.flush();
    }
    return safe;
  }

  /** 渲染独立开关：开启后 draw 与 update 各用各的帧率上限。 */
  public static var independentRender(get, set):Bool;

  static function get_independentRender():Bool
  {
    #if (mobile || web)
    return false;
    #else
    return Save?.instance?.options?.independentRender ?? true;
    #end
  }

  static function set_independentRender(value:Bool):Bool
  {
    #if (mobile || web)
    return false;
    #else
    final save:Save = Save.instance;
    save.options.independentRender = value;
    Save.system.flush();
    if (!unlockedFramerate)
    {
      FlxG.updateFramerate = framerate;
      FlxG.drawFramerate = value ? drawFramerate : framerate;
    }
    return value;
    #end
  }

  /** 渲染帧率上限（与更新帧率 `framerate` 独立）。 */
  public static var drawFramerate(get, set):Int;

  static function get_drawFramerate():Int
  {
    #if web
    return 60;
    #elseif mobile
    return Save.displayRefreshRate();
    #else
    final saved:Null<Int> = Save?.instance?.options?.drawFramerate;
    return saved ?? get_framerate();
    #end
  }

  static function set_drawFramerate(value:Int):Int
  {
    #if web
    return 60;
    #elseif mobile
    var refreshRate:Int = FlxG.stage.window.displayMode.refreshRate;
    if (refreshRate < 60) refreshRate = 60;
    return refreshRate;
    #else
    final save:Save = Save.instance;
    save.options.drawFramerate = value;
    Save.system.flush();
    if (!unlockedFramerate)
    {
      FlxG.drawFramerate = independentRender ? value : framerate;
    }
    return value;
    #end
  }

  /**
   * Whether some particularly foul language is displayed.
   * @default `true`
   */
  public static var naughtyness(get, set):Bool;

  static function get_naughtyness():Bool
  {
    #if NO_FEATURE_NAUGHTYNESS
    return false;
    #else
    return Save?.instance?.options?.naughtyness ?? true;
    #end
  }

  static function set_naughtyness(value:Bool):Bool
  {
    #if NO_FEATURE_NAUGHTYNESS
    return false;
    #else
    var save:Save = Save.instance;
    save.options.naughtyness = value;
    Save.system.flush();
    return value;
    #end
  }

  /**
   * If enabled, the strumline is at the bottom of the screen rather than the top.
   * @default `false`
   */
  public static var downscroll(get, set):Bool;

  static function get_downscroll():Bool
  {
    return Save?.instance?.options?.downscroll #if mobile ?? true #else ?? false #end;
  }

  static function set_downscroll(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.downscroll = value;
    Save.system.flush();
    return value;
  }

  /**
   * If disabled, flashing lights in the main menu and other areas will be less intense.
   * @default `true`
   */
  public static var flashingLights(get, set):Bool;

  static function get_flashingLights():Bool
  {
    return Save?.instance?.options?.flashingLights ?? true;
  }

  static function set_flashingLights(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.flashingLights = value;
    Save.system.flush();
    return value;
  }

  /**
   * If disabled, the camera bump synchronized to the beat.
   * @default `false`
   */
  public static var zoomCamera(get, set):Bool;

  static function get_zoomCamera():Bool
  {
    return Save?.instance?.options?.zoomCamera ?? true;
  }

  static function set_zoomCamera(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.zoomCamera = value;
    Save.system.flush();
    return value;
  }

  /**
   * 菜单按 BPM 节拍 bump 的强度档位：0=关，1=轻，2=标准，3=强。
   * @default `2`
   */
  public static var menuBumpIntensity(get, set):Int;

  static function get_menuBumpIntensity():Int
  {
    var value:Int = Save?.instance?.options?.menuBumpIntensity ?? 2;
    // 旧存档可能缺该字段或存了越界值，收敛到合法区间。
    if (value < 0) value = 0;
    if (value > 3) value = 3;
    return value;
  }

  static function set_menuBumpIntensity(value:Int):Int
  {
    var save:Save = Save.instance;
    save.options.menuBumpIntensity = value;
    Save.system.flush();
    return value;
  }

  /**
   * The four modes Psych offers for the in-song time bar, in display order.
   */
  public static final TIME_BAR_TYPES:Array<String> = ['Time Left', 'Time Elapsed', 'Song Name', 'Disabled'];

  /** 可选界面语言。`zh` = 简体中文（默认），`en` = English。 */
  public static final LANGUAGES:Array<String> = ['zh', 'en'];

  /**
   * 界面语言。只影响接入了 `funkin.util.L10n` 的界面（联机 / 公告 / 每日一言等），
   * 老界面文案仍是写死的中文。
   * @default `zh`
   */
  public static var language(get, set):String;

  static function get_language():String
  {
    final value:Null<String> = Save?.instance?.options?.language;
    return (value != null && LANGUAGES.contains(value)) ? value : 'zh';
  }

  static function set_language(value:String):String
  {
    if (value == null || !LANGUAGES.contains(value)) value = 'zh';

    final save:Save = Save.instance;
    save.options.language = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, PlayState shows a song progress bar.
   * Kept as a boolean shim over `timeBarType` so old saves and scripts keep working.
   * @default `true`
   */
  public static var songProgressBar(get, set):Bool;

  static function get_songProgressBar():Bool
  {
    return timeBarType != 'Disabled';
  }

  static function set_songProgressBar(value:Bool):Bool
  {
    timeBarType = value ? 'Time Left' : 'Disabled';
    return value;
  }

  /**
   * What the in-song time bar displays, matching Psych's `ClientPrefs.timeBarType`.
   * One of `Time Left` (countdown, Psych's default), `Time Elapsed`, `Song Name` or `Disabled`.
   * @default `Time Left`
   */
  public static var timeBarType(get, set):String;

  static function get_timeBarType():String
  {
    var value:Null<String> = Save?.instance?.options?.timeBarType;

    if (value == null || value.length == 0)
    {
      // Saves written before this setting existed only carry the boolean; migrate it.
      value = (Save?.instance?.options?.songProgressBar ?? true) ? 'Time Left' : 'Disabled';
    }

    return TIME_BAR_TYPES.contains(value) ? value : 'Time Left';
  }

  static function set_timeBarType(value:String):String
  {
    if (value == null || !TIME_BAR_TYPES.contains(value)) value = 'Time Left';

    var save:Save = Save.instance;
    save.options.timeBarType = value;
    // Keep the legacy flag in sync so scripts reading it do not see a stale value.
    save.options.songProgressBar = (value != 'Disabled');
    Save.system.flush();
    return value;
  }

  /**
   * 界面主题：`Dark` 或 `Light`。
   *
   * 只影响 HaxeUI / 扁平化界面（设置、Mod 菜单等）：`FlatUI` 换整套调色板，HaxeUI 换
   * `Toolkit.theme`（dark ↔ default）。游戏内 HUD 不受影响。
   * @default `Dark`
   */
  public static var uiTheme(get, set):String;

  static function get_uiTheme():String
  {
    var value:Null<String> = Save?.instance?.options?.uiTheme;

    if (value == null || value.length == 0) return 'Dark';

    return value.toLowerCase() == 'light' ? 'Light' : 'Dark';
  }

  static function set_uiTheme(value:String):String
  {
    if (value == null || value.toLowerCase() != 'light') value = 'Dark';

    var save:Save = Save.instance;
    save.options.uiTheme = value.toLowerCase();
    Save.system.flush();
    return value;
  }

  /**
   * 当前是否亮色主题（`uiTheme == Light`）。
   */
  public static inline function isLightTheme():Bool
  {
    return get_uiTheme() == 'Light';
  }

  /**
   * 全局主题色（`0xAARRGGBB`），影响进度条、toast、设置界面按钮等所有读
   * `Constants.COLOR_ACCENT` 的地方。
   *
   * 写入时同步 `Constants.COLOR_ACCENT` 并落盘；读取时用存档值，无存档则保持引擎默认。
   * @default `Constants.COLOR_ACCENT` 的默认值
   */
  public static var accentColor(get, set):Int;

  static function get_accentColor():Int
  {
    var value:Null<Int> = Save?.instance?.options?.accentColor;

    if (value == null) return Constants.COLOR_ACCENT;

    // 从存档恢复时同步到全局常量，所有引用处（进度条 / toast / 设置按钮）立刻生效。
    if (Constants.COLOR_ACCENT != value) Constants.setAccentColor(value);
    return value;
  }

  static function set_accentColor(value:Int):Int
  {
    var save:Save = Save.instance;
    save.options.accentColor = value;
    Constants.setAccentColor(value);
    // 设置界面（FlatUI）与游戏内 HUD（读 Constants.COLOR_ACCENT 的地方）同步换色。
    funkin.ui.flat.FlatUI.setAccent(value);
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, a multi-press (hitting multiple player notes at once) spawns a semi-transparent
   * copy of the player character that fades out.
   * @default `false`
   */
  public static var multiPressGhost(get, set):Bool;

  static function get_multiPressGhost():Bool
  {
    return Save?.instance?.options?.multiPressGhost ?? false;
  }

  static function set_multiPressGhost(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.multiPressGhost = value;
    Save.system.flush();
    return value;
  }

  /**
   * Ghost Tapping：判定区内没有音符时按方向键不算失误（不扣分不扣血）。
   * @default `true`
   */
  public static var ghostTapping(get, set):Bool;

  static function get_ghostTapping():Bool
  {
    return Save?.instance?.options?.ghostTapping ?? true;
  }

  static function set_ghostTapping(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.ghostTapping = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, hitting a player note plays a hit sound (`hitsound.ogg`).
   * @default `true`
   */
  public static var hitSound(get, set):Bool;

  static function get_hitSound():Bool
  {
    return Save?.instance?.options?.hitSound ?? true;
  }

  static function set_hitSound(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.hitSound = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, the pause menu plays its background music.
   * @default `true`
   */
  public static var pauseMusic(get, set):Bool;

  static function get_pauseMusic():Bool
  {
    return Save?.instance?.options?.pauseMusic ?? true;
  }

  static function set_pauseMusic(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.pauseMusic = value;
    Save.system.flush();
    return value;
  }

  /**
   * 生命条显示样式：`classic` = 原版血条；`compact` = 两侧只显示头像 + 文字血量。
   * @default `classic`
   */
  public static var healthBarStyle(get, set):String;

  static function get_healthBarStyle():String
  {
    var value:Null<String> = Save?.instance?.options?.healthBarStyle;
    // 旧存档没有该字段或写入了未知值，一律回落到原版样式。
    if (value == null) return 'classic';
    return (value == 'classic' || value == 'compact') ? value : 'classic';
  }

  static function set_healthBarStyle(value:String):String
  {
    var save:Save = Save.instance;
    save.options.healthBarStyle = (value == 'compact') ? 'compact' : 'classic';
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, an FPS and memory counter will be displayed even if this is not a debug build.
   * Always disabled on release mobile builds.
   * @default `Off`
   */
  public static var debugDisplay(get, set):DebugDisplayMode;

  static function get_debugDisplay():DebugDisplayMode
  {
    #if NO_FEATURE_DEBUG_DISPLAY
    return DebugDisplayMode.Off;
    #else
    #if hl
    // Account for when debugDisplay used to be a boolean
    var options:Null<SaveDataOptions> = Save.instance?.options;
    if (options != null && Std.isOfType(options.debugDisplay, Bool))
    {
      var convertedDebugDisplay = cast(options.debugDisplay, Bool) ? DebugDisplayMode.Simple : DebugDisplayMode.Off;
      options.debugDisplay = convertedDebugDisplay;
      Save.system.flush();
    }
    #end
    return Save?.instance?.options?.debugDisplay ?? 'Off';
    #end
  }

  static function set_debugDisplay(value:DebugDisplayMode):DebugDisplayMode
  {
    #if NO_FEATURE_DEBUG_DISPLAY
    return DebugDisplayMode.Off;
    #else
    if (value != Save.instance.options.debugDisplay) setDebugDisplayMode(value);

    var save = Save.instance;
    save.options.debugDisplay = value;
    Save.system.flush();
    return value;
    #end
  }

  /**
   * Opacity of the debug display's background.
   * @default `50`
   */
  public static var debugDisplayBGOpacity(get, set):Int;

  static function get_debugDisplayBGOpacity():Int
  {
    return Save?.instance?.options?.debugDisplayBGOpacity ?? 50;
  }

  static function set_debugDisplayBGOpacity(value:Int):Int
  {
    setDebugDisplayBGOpacity(value / 100);

    var save:Save = Save.instance;
    save.options.debugDisplayBGOpacity = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, haptic feedback will be enabled.
   * @default `All`
   */
  public static var hapticsMode(get, set):HapticsMode;

  static function get_hapticsMode():HapticsMode
  {
    var value = Save?.instance?.options?.hapticsMode ?? "All";

    return switch (value)
    {
      case "None":
        HapticsMode.NONE;
      case "Notes Only":
        HapticsMode.NOTES_ONLY;
      default:
        HapticsMode.ALL;
    };
  }

  static function set_hapticsMode(value:HapticsMode):HapticsMode
  {
    var string;

    switch (value)
    {
      case HapticsMode.NONE:
        string = "None";
      case HapticsMode.NOTES_ONLY:
        string = "Notes Only";
      default:
        string = "All";
    };

    var save:Save = Save.instance;
    save.options.hapticsMode = string;
    Save.system.flush();
    return value;
  }

  /**
   * Multiplier of intensity for all the haptic feedback effects.
   * @default `2.5`
   */
  public static var hapticsIntensityMultiplier(get, set):Float;

  static function get_hapticsIntensityMultiplier():Float
  {
    return Save?.instance?.options?.hapticsIntensityMultiplier ?? 1;
  }

  static function set_hapticsIntensityMultiplier(value:Float):Float
  {
    var save:Save = Save.instance;
    save.options.hapticsIntensityMultiplier = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, the game will automatically pause when tabbing out.
   * Always enabled on mobile.
   * @default `true`
   */
  public static var autoPause(get, set):Bool;

  static function get_autoPause():Bool
  {
    #if mobile
    return false;
    #else
    return Save?.instance?.options?.autoPause ?? true;
    #end
  }

  static function set_autoPause(value:Bool):Bool
  {
    #if mobile
    return false;
    #else
    if (value != Save.instance.options.autoPause) FlxG.autoPause = value;

    var save:Save = Save.instance;
    save.options.autoPause = value;
    Save.system.flush();
    return value;
    #end
  }

  /**
   * If enabled, the game will automatically launch in fullscreen on startup.
   * @default `true`
   */
  public static var autoFullscreen(get, set):Bool;

  static function get_autoFullscreen():Bool
  {
    return Save?.instance?.options?.autoFullscreen ?? true;
  }

  static function set_autoFullscreen(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.autoFullscreen = value;
    Save.system.flush();
    return value;
  }

  /**
   * A global audio offset in milliseconds.
   * This is used to sync the audio.
   * @default `0`
   */
  public static var globalOffset(get, set):Int;

  static function get_globalOffset():Int
  {
    return Save?.instance?.options?.globalOffset ?? 0;
  }

  static function set_globalOffset(value:Int):Int
  {
    var save:Save = Save.instance;
    save.options.globalOffset = value;
    Save.system.flush();
    return value;
  }

  // ------------------------------------------------------------------
  // 每首歌独立的滚动速度
  // ------------------------------------------------------------------
  //
  // 这个值是「这一首歌」的设置，不是全局的：存档里按 `songId` / `songId:variation` 分别存，
  // 进游戏时由 `Strumline.resetScrollSpeed()` 乘到谱面自己的 `scrollSpeed` 上。
  // 入口在 Freeplay 详情面板的「歌曲设置」里（`SongSettingsSubState`）。

  /** 可调范围，UI 的加减按钮也用这组常量夹取。 */
  public static final NOTE_SPEED_MIN:Float = 0.5;
  public static final NOTE_SPEED_MAX:Float = 3.0;
  public static final NOTE_SPEED_STEP:Float = 0.05;

  /**
   * 生成某首歌的速度存储 key。
   *
   * 变体（`erect` 之类）单独存，因为同一首歌的不同变体谱面速度常常差很多；
   * 没有变体时只用歌名，跟老存档的写法对得上。
   */
  public static function songScrollSpeedKey(songId:Null<String>, ?variation:Null<String>):String
  {
    if (songId == null || songId.length == 0) return '';

    if (variation == null || variation.length == 0) return songId;

    return '$songId:$variation';
  }

  /**
   * 读这首歌的滚动速度倍率；没设过就是 `1.0`（谱面原速）。
   */
  public static function getSongScrollSpeed(key:Null<String>):Float
  {
    if (key == null || key.length == 0) return 1.0;

    final speeds:Null<Map<String, Float>> = Save?.instance?.options?.songScrollSpeeds;
    if (speeds == null) return 1.0;

    final value:Null<Float> = speeds.get(key);
    if (value == null || !Math.isFinite(value) || value <= 0) return 1.0;

    return clampNoteSpeed(value);
  }

  /**
   * 写这首歌的滚动速度倍率。
   *
   * @param persist 是否立刻写盘。UI 上连点 `+` 时传 `false`，关闭弹窗时再 `flushSongScrollSpeeds()` 一次，
   *                免得每按一下就写几 KB 存档。
   */
  public static function setSongScrollSpeed(key:Null<String>, value:Float, persist:Bool = true):Float
  {
    final clamped:Float = clampNoteSpeed(value);
    if (key == null || key.length == 0) return clamped;

    var save:Save = Save.instance;
    if (save == null) return clamped;

    var speeds:Null<Map<String, Float>> = save.options.songScrollSpeeds;
    if (speeds == null)
    {
      speeds = new Map<String, Float>();
      save.options.songScrollSpeeds = speeds;
    }

    // 1.0 直接删掉，存档不会越滚越大，读的时候也会自然回落成默认值。
    if (Math.abs(clamped - 1.0) < 0.0001) speeds.remove(key);
    else speeds.set(key, clamped);

    if (persist) flushSongScrollSpeeds();
    return clamped;
  }

  /** 把内存里的速度表写盘。 */
  public static function flushSongScrollSpeeds():Void
  {
    flushSongSettings();
  }

  /** 把内存里的全部单曲设置写盘。 */
  public static function flushSongSettings():Void
  {
    if (Save.instance == null) return;
    Save.system.flush();
  }

  // ---- 单曲其它设置（与滚动速度共用 key） ----

  public static final SONG_TIMESCALE_MIN:Float = 0.5;
  public static final SONG_TIMESCALE_MAX:Float = 2.0;
  public static final SONG_TIMESCALE_STEP:Float = 0.05;
  public static final SONG_HEALTH_MULT_MIN:Float = 0.25;
  public static final SONG_HEALTH_MULT_MAX:Float = 4.0;
  public static final SONG_HEALTH_MULT_STEP:Float = 0.1;

  static function songFloatMap(field:String, create:Bool):Null<Map<String, Float>>
  {
    final save:Save = Save.instance;
    if (save == null) return null;
    final opts:SaveDataOptions = save.options;
    var map:Null<Map<String, Float>> = cast Reflect.field(opts, field);
    if (map == null && create)
    {
      map = new Map<String, Float>();
      Reflect.setProperty(opts, field, map);
    }
    return map;
  }

  static function songStringMap(field:String, create:Bool):Null<Map<String, String>>
  {
    final save:Save = Save.instance;
    if (save == null) return null;
    final opts:SaveDataOptions = save.options;
    var map:Null<Map<String, String>> = cast Reflect.field(opts, field);
    if (map == null && create)
    {
      map = new Map<String, String>();
      Reflect.setProperty(opts, field, map);
    }
    return map;
  }

  static function songBoolMap(field:String, create:Bool):Null<Map<String, Bool>>
  {
    final save:Save = Save.instance;
    if (save == null) return null;
    final opts:SaveDataOptions = save.options;
    var map:Null<Map<String, Bool>> = cast Reflect.field(opts, field);
    if (map == null && create)
    {
      map = new Map<String, Bool>();
      Reflect.setProperty(opts, field, map);
    }
    return map;
  }

  static inline function round2(value:Float):Float
  {
    return Math.round(value * 100) / 100;
  }

  static inline function clampFloat(value:Float, lo:Float, hi:Float, fallback:Float):Float
  {
    if (!Math.isFinite(value)) value = fallback;
    return round2(Math.max(lo, Math.min(hi, value)));
  }

  public static function getSongPlaybackRate(key:Null<String>):Float
  {
    if (key == null || key.length == 0) return 1.0;
    final map:Null<Map<String, Float>> = songFloatMap('songPlaybackRates', false);
    final value:Null<Float> = map?.get(key);
    if (value == null || !Math.isFinite(value) || value <= 0) return 1.0;
    return clampFloat(value, SONG_TIMESCALE_MIN, SONG_TIMESCALE_MAX, 1.0);
  }

  public static function setSongPlaybackRate(key:Null<String>, value:Float, persist:Bool = true):Float
  {
    final clamped:Float = clampFloat(value, SONG_TIMESCALE_MIN, SONG_TIMESCALE_MAX, 1.0);
    if (key == null || key.length == 0) return clamped;
    final map:Null<Map<String, Float>> = songFloatMap('songPlaybackRates', true);
    if (map == null) return clamped;
    if (Math.abs(clamped - 1.0) < 0.0001) map.remove(key);
    else map.set(key, clamped);
    if (persist) flushSongSettings();
    return clamped;
  }

  /** 返回空字符串表示跟随全局，`"down"` / `"up"` 为单曲覆盖。 */
  public static function getSongScrollMode(key:Null<String>):String
  {
    if (key == null || key.length == 0) return '';
    final map:Null<Map<String, String>> = songStringMap('songScrollModes', false);
    final value:Null<String> = map?.get(key);
    final mode:String = value ?? '';
    if (mode == 'down' || mode == 'up') return mode;
    return '';
  }

  public static function setSongScrollMode(key:Null<String>, mode:String, persist:Bool = true):String
  {
    final safe:String = (mode == 'down' || mode == 'up') ? mode : '';
    if (key == null || key.length == 0) return safe;
    final map:Null<Map<String, String>> = songStringMap('songScrollModes', true);
    if (map == null) return safe;
    if (safe.length == 0) map.remove(key);
    else map.set(key, safe);
    if (persist) flushSongSettings();
    return safe;
  }

  public static function getSongHealthGain(key:Null<String>):Float
  {
    if (key == null || key.length == 0) return 1.0;
    final map:Null<Map<String, Float>> = songFloatMap('songHealthGains', false);
    final value:Null<Float> = map?.get(key);
    if (value == null || !Math.isFinite(value) || value <= 0) return 1.0;
    return clampFloat(value, SONG_HEALTH_MULT_MIN, SONG_HEALTH_MULT_MAX, 1.0);
  }

  public static function setSongHealthGain(key:Null<String>, value:Float, persist:Bool = true):Float
  {
    final clamped:Float = clampFloat(value, SONG_HEALTH_MULT_MIN, SONG_HEALTH_MULT_MAX, 1.0);
    if (key == null || key.length == 0) return clamped;
    final map:Null<Map<String, Float>> = songFloatMap('songHealthGains', true);
    if (map == null) return clamped;
    if (Math.abs(clamped - 1.0) < 0.0001) map.remove(key);
    else map.set(key, clamped);
    if (persist) flushSongSettings();
    return clamped;
  }

  public static function getSongHealthLoss(key:Null<String>):Float
  {
    if (key == null || key.length == 0) return 1.0;
    final map:Null<Map<String, Float>> = songFloatMap('songHealthLosses', false);
    final value:Null<Float> = map?.get(key);
    if (value == null || !Math.isFinite(value) || value <= 0) return 1.0;
    return clampFloat(value, SONG_HEALTH_MULT_MIN, SONG_HEALTH_MULT_MAX, 1.0);
  }

  public static function setSongHealthLoss(key:Null<String>, value:Float, persist:Bool = true):Float
  {
    final clamped:Float = clampFloat(value, SONG_HEALTH_MULT_MIN, SONG_HEALTH_MULT_MAX, 1.0);
    if (key == null || key.length == 0) return clamped;
    final map:Null<Map<String, Float>> = songFloatMap('songHealthLosses', true);
    if (map == null) return clamped;
    if (Math.abs(clamped - 1.0) < 0.0001) map.remove(key);
    else map.set(key, clamped);
    if (persist) flushSongSettings();
    return clamped;
  }

  public static function getSongInstakill(key:Null<String>):Bool
  {
    if (key == null || key.length == 0) return false;
    final map:Null<Map<String, Bool>> = songBoolMap('songInstakills', false);
    return map?.get(key) ?? false;
  }

  public static function setSongInstakill(key:Null<String>, value:Bool, persist:Bool = true):Bool
  {
    if (key == null || key.length == 0) return value;
    final map:Null<Map<String, Bool>> = songBoolMap('songInstakills', true);
    if (map == null) return value;
    if (!value) map.remove(key);
    else map.set(key, true);
    if (persist) flushSongSettings();
    return value;
  }

  public static function getSongPractice(key:Null<String>):Bool
  {
    if (key == null || key.length == 0) return false;
    final map:Null<Map<String, Bool>> = songBoolMap('songPracticeModes', false);
    return map?.get(key) ?? false;
  }

  public static function setSongPractice(key:Null<String>, value:Bool, persist:Bool = true):Bool
  {
    if (key == null || key.length == 0) return value;
    final map:Null<Map<String, Bool>> = songBoolMap('songPracticeModes', true);
    if (map == null) return value;
    if (!value) map.remove(key);
    else map.set(key, true);
    if (persist) flushSongSettings();
    return value;
  }

  public static function getSongBotplay(key:Null<String>):Bool
  {
    if (key == null || key.length == 0) return false;
    final map:Null<Map<String, Bool>> = songBoolMap('songBotplays', false);
    return map?.get(key) ?? false;
  }

  public static function setSongBotplay(key:Null<String>, value:Bool, persist:Bool = true):Bool
  {
    if (key == null || key.length == 0) return value;
    final map:Null<Map<String, Bool>> = songBoolMap('songBotplays', true);
    if (map == null) return value;
    if (!value) map.remove(key);
    else map.set(key, true);
    if (persist) flushSongSettings();
    return value;
  }

  static function clampNoteSpeed(value:Float):Float
  {
    final safe:Float = (!Math.isFinite(value) || value <= 0) ? 1.0 : value;
    // 只留两位小数：0.05 的步进在浮点里会攒出 1.2000000000000002 这种值。
    return Math.round(Math.max(NOTE_SPEED_MIN, Math.min(NOTE_SPEED_MAX, safe)) * 100) / 100;
  }

  /**
   * If enabled, the game will utilize VSync (or adaptive VSync) on startup.
   * @default `OFF`
   */
  public static var vsyncMode(get, set):lime.ui.WindowVSyncMode;

  static function get_vsyncMode():lime.ui.WindowVSyncMode
  {
    #if (mobile || web)
    return lime.ui.WindowVSyncMode.OFF;
    #else
    var value = Save?.instance?.options?.vsyncMode ?? "Off";

    return switch (value)
    {
      case "Off":
        lime.ui.WindowVSyncMode.OFF;
      case "On":
        lime.ui.WindowVSyncMode.ON;
      case "Adaptive":
        lime.ui.WindowVSyncMode.ADAPTIVE;
      default:
        lime.ui.WindowVSyncMode.OFF;
    };
    #end
  }

  static function set_vsyncMode(value:lime.ui.WindowVSyncMode):lime.ui.WindowVSyncMode
  {
    #if (mobile || web)
    return lime.ui.WindowVSyncMode.OFF;
    #else
    var string;

    switch (value)
    {
      case lime.ui.WindowVSyncMode.OFF:
        string = "Off";
      case lime.ui.WindowVSyncMode.ON:
        string = "On";
      case lime.ui.WindowVSyncMode.ADAPTIVE:
        string = "Adaptive";
      default:
        string = "Off";
    };

    WindowUtil.setVSyncMode(value);

    var save:Save = Save.instance;
    save.options.vsyncMode = string;
    Save.system.flush();
    return value;
    #end
  }

  public static var unlockedFramerate(get, set):Bool;

  static function get_unlockedFramerate():Bool
  {
    #if (mobile || web)
    return false;
    #else
    return Save?.instance?.options?.unlockedFramerate ?? false;
    #end
  }

  static function set_unlockedFramerate(value:Bool):Bool
  {
    #if (mobile || web)
    return false;
    #else
    if (value != Save.instance.options.unlockedFramerate)
    {
      toggleFramerateCap(value);
    }

    var save:Save = Save.instance;
    save.options.unlockedFramerate = value;
    Save.system.flush();
    return value;
    #end
  }

  /**
   * If >0, the game will display a semi-opaque background under the notes.
   * `0` for no background, `100` for solid black if you're freaky like that
   * @default `0`
   */
  public static var strumlineBackgroundOpacity(get, set):Int;

  static function get_strumlineBackgroundOpacity():Int
  {
    return (Save?.instance?.options?.strumlineBackgroundOpacity ?? 0);
  }

  static function set_strumlineBackgroundOpacity(value:Int):Int
  {
    var save:Save = Save.instance;
    save.options.strumlineBackgroundOpacity = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, the game will hide the mouse when taking a screenshot.
   * @default `true`
   */
  public static var shouldHideMouse(get, set):Bool;

  static function get_shouldHideMouse():Bool
  {
    return Save?.instance?.options?.screenshot?.shouldHideMouse ?? true;
  }

  static function set_shouldHideMouse(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.screenshot.shouldHideMouse = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, the game will show a preview after taking a screenshot.
   * @default `true`
   */
  public static var fancyPreview(get, set):Bool;

  static function get_fancyPreview():Bool
  {
    return Save?.instance?.options?.screenshot?.fancyPreview ?? true;
  }

  static function set_fancyPreview(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.screenshot.fancyPreview = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, the game will show the preview only after a screenshot is saved.
   * @default `true`
   */
  public static var previewOnSave(get, set):Bool;

  static function get_previewOnSave():Bool
  {
    return Save?.instance?.options?.screenshot?.previewOnSave ?? true;
  }

  static function set_previewOnSave(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.screenshot.previewOnSave = value;
    Save.system.flush();
    return value;
  }

  /**
   * 图形质量预设名：`'High'` / `'Medium'` / `'Low'`。
   *
   * 它同时决定两件事：精灵的抗锯齿（`FlxSprite.defaultAntialiasing`）与纹理图集的默认滤镜质量
   * （`FunkinSprite.defaultFilterQuality`）。
   *
   * ⚠ 抗锯齿是**创建精灵时**快照下来的，所以这个设置本质上在下次创建精灵时才生效 —— 也就是
   *   「换一首歌 / 重进一个场景」就生效，不必重启游戏（`Preferences.init()` 也会再套一次）。
   *
   * @default `High`
   */
  public static var graphicsQuality(get, set):String;

  static function get_graphicsQuality():String
  {
    return Save?.instance?.options?.graphicsQuality ?? 'High';
  }

  static function set_graphicsQuality(value:String):String
  {
    final resolved:String = switch (value)
    {
      case 'Low' | 'Medium' | 'High': value;
      default: 'High';
    };

    var save:Save = Save.instance;
    save.options.graphicsQuality = resolved;
    Save.system.flush();

    applyGraphicsQuality(resolved);
    return resolved;
  }

  /**
   * 把图形质量预设套到渲染层上。
   */
  public static function applyGraphicsQuality(value:String):Void
  {
    // 像素风游戏的默认值是 true（见 InitState），低画质时关掉它换取帧率。
    FlxSprite.defaultAntialiasing = (value != 'Low');
    FunkinSprite.applyQualityPreset(value);
  }

  /**
   * 转场（切场景时的淡出 / 淡入）速度档位：`Off` / `Fast` / `Normal` / `Slow`。
   *
   * 影响两类东西：`FlxTransitionableState` 的黑场淡入淡出（`transitionDuration()`），
   * 以及 `FlatWipe` 帘幕的扫动时长（`FlatWipe.speedScale()` 读这里）。
   * 各界面自己写的整列滑出、胶囊飞入这类**内容动画**不受影响 —— 它们不是场景转场。
   * @default `Normal`
   */
  public static var transitionSpeed(get, set):String;

  static function get_transitionSpeed():String
  {
    var value:Null<String> = Save?.instance?.options?.transitionSpeed;
    if (value == null || value.length == 0) return 'Normal';

    return switch (value.toLowerCase())
    {
      case 'off' | 'none': 'Off';
      case 'fast' | 'quick': 'Fast';
      case 'slow': 'Slow';
      default: 'Normal';
    }
  }

  static function set_transitionSpeed(value:String):String
  {
    final resolved:String = switch (value == null ? '' : value.toLowerCase())
    {
      case 'off' | 'none': 'Off';
      case 'fast' | 'quick': 'Fast';
      case 'slow': 'Slow';
      default: 'Normal';
    };

    var save:Save = Save.instance;
    save.options.transitionSpeed = resolved;
    Save.system.flush();
    return resolved;
  }

  /**
   * 当前档位对应的淡出 / 淡入时长（秒）。
   *
   * `Off` 返回 0（转场立刻完成，切场景是硬切）。播放速度跟 `Constants` 里的基准值一致，
   * 所以调整档位不会改变「淡入比淡出慢一点」的手感。
   *
   * @param fadeIn `true` 取淡入时长，`false` 取淡出时长。
   */
  public static function transitionDuration(fadeIn:Bool):Float
  {
    // 淡出比淡入短三成：淡出时画面已经静止，"多停一会儿黑场"只会让返回变拖沓；
    // 淡入需要一点时间让新界面到位。原来的 0.7 / 1.0 在 Normal 档下往返要 1.7 秒，
    // 从设置页返回主菜单时手感明显迟滞。
    final baseOut:Float = 0.48;
    final baseIn:Float = 0.9;

    final multiplier:Float = switch (transitionSpeed)
    {
      // 不用 0：`TransitionFade` 走的是 `FlxTween.tween(..., duration)`，0 时长会退化成
      // 「下一帧才完成」的一个黑帧，看起来像闪一下。0.02 才是真的立刻切。
      case 'Off': 0.0001;
      case 'Fast': 0.55;
      case 'Slow': 1.6;
      default: 1.0;
    };

    return (fadeIn ? baseIn : baseOut) * multiplier;
  }

  /**
   * 主音量（0~1）。它直接映射到 `FlxG.sound.volume`，存档结构沿用 FlxSave 自带的 `volume` 字段
   * （音效托盘 `FunkinSoundTray` 写的也是它），所以这里不再另开一个存档键。
   */
  public static var masterVolume(get, set):Float;

  static function get_masterVolume():Float
  {
    return FlxG.sound.volume;
  }

  static function set_masterVolume(value:Float):Float
  {
    final clamped:Float = clampVolume(value);
    FlxG.sound.volume = clamped;
    storeVolume(clamped);
    FunkinSound.refreshAllVolumes();
    return clamped;
  }

  /**
   * 音乐音量倍率（0~1）：作用于歌曲的伴奏与声轨。
   * @default `1`
   */
  public static var musicVolume(get, set):Float;

  static function get_musicVolume():Float
  {
    return Save?.instance?.options?.musicVolume ?? 1.0;
  }

  static function set_musicVolume(value:Float):Float
  {
    final clamped:Float = clampVolume(value);

    var save:Save = Save.instance;
    save.options.musicVolume = clamped;
    Save.system.flush();

    FunkinSound.musicVolumeMultiplier = clamped;
    FunkinSound.refreshAllVolumes();
    return clamped;
  }

  /**
   * 音效音量倍率（0~1）：作用于菜单音效、打击音等一切非音乐声音。
   * @default `1`
   */
  public static var sfxVolume(get, set):Float;

  static function get_sfxVolume():Float
  {
    return Save?.instance?.options?.sfxVolume ?? 1.0;
  }

  static function set_sfxVolume(value:Float):Float
  {
    final clamped:Float = clampVolume(value);

    var save:Save = Save.instance;
    save.options.sfxVolume = clamped;
    Save.system.flush();

    FunkinSound.sfxVolumeMultiplier = clamped;
    FunkinSound.refreshAllVolumes();
    return clamped;
  }

  /**
   * 静音。持久化在 FlxSave 自带的 `mute` 字段里（和主音量同一个来源）。
   * @default `false`
   */
  public static var muted(get, set):Bool;

  static function get_muted():Bool
  {
    return FlxG.sound.muted;
  }

  static function set_muted(value:Bool):Bool
  {
    FlxG.sound.muted = value;
    storeMuted(value);
    return value;
  }

  /**
   * 音频输出设备名。空串 = 跟随系统默认设备（见 `AudioDeviceUtil`）。
   *
   * ⚠ **重启游戏后生效** —— 换设备要重建 OpenAL 上下文，而旧上下文上的音频缓冲会失效，
   *    只能在任何声音被加载之前做（`Preferences.init()`）。
   *
   * @default `''`
   */
  public static var audioOutputDevice(get, set):String;

  static function get_audioOutputDevice():String
  {
    final value:Null<String> = Save?.instance?.options?.audioOutputDevice;
    return (value == null) ? AudioDeviceUtil.DEFAULT_DEVICE : value;
  }

  static function set_audioOutputDevice(value:String):String
  {
    final resolved:String = (value == null) ? AudioDeviceUtil.DEFAULT_DEVICE : value;

    var save:Save = Save.instance;
    save.options.audioOutputDevice = resolved;
    Save.system.flush();

    return resolved;
  }

  static function clampVolume(value:Float):Float
  {
    if (Math.isNaN(value)) return 1.0;
    return Math.max(0.0, Math.min(1.0, value));
  }

  // ========================================================================
  // 个性化（用模组素材替换菜单外观）
  // ========================================================================

  /**
   * 主菜单背景：`<模组目录>/images/<文件>`，空串表示原版 `menuBG`。
   *
   * 存的是「哪个模组的哪张图」而不是合并池里的裸 key —— 多个模组都放 `menuBG.png` 时，
   * 合并池里谁先谁后由加载顺序决定，玩家选了哪个就必须读哪个。
   * @default `''`
   */
  public static var personalizedMenuBG(get, set):String;

  static function get_personalizedMenuBG():String
  {
    return readPersonalization('menuBG');
  }

  static function set_personalizedMenuBG(value:String):String
  {
    return writePersonalization('menuBG', value);
  }

  /**
   * 暂停菜单音乐：合并进资源池后的 key（`songs/breakfast/breakfast`），空串表示原版 `breakfast`。
   * @default `''`
   */
  public static var personalizedPauseMusic(get, set):String;

  static function get_personalizedPauseMusic():String
  {
    return readPersonalization('pauseMusic');
  }

  static function set_personalizedPauseMusic(value:String):String
  {
    return writePersonalization('pauseMusic', value);
  }

  /**
   * 进歌时顶替谱面玩家位的角色 id，空串表示跟随谱面。
   * @default `''`
   */
  public static var personalizedBoyfriend(get, set):String;

  static function get_personalizedBoyfriend():String
  {
    return readPersonalization('boyfriend');
  }

  static function set_personalizedBoyfriend(value:String):String
  {
    return writePersonalization('boyfriend', value);
  }

  /**
   * 进歌时顶替谱面女友位的角色 id，空串表示跟随谱面。
   *
   * 谱面把女友位留空（`gfVersion: ''`）表示「这歌不要 GF」，那种情况不会被这里覆盖。
   * @default `''`
   */
  public static var personalizedGirlfriend(get, set):String;

  static function get_personalizedGirlfriend():String
  {
    return readPersonalization('girlfriend');
  }

  static function set_personalizedGirlfriend(value:String):String
  {
    return writePersonalization('girlfriend', value);
  }

  /**
   * 标题页 logo：`<模组目录>/images/<图集名>`（Sparrow 图集，不含扩展名），空串表示原版 `logoBumpin`。
   * @default `''`
   */
  public static var personalizedTitleLogo(get, set):String;

  static function get_personalizedTitleLogo():String
  {
    return readPersonalization('titleLogo');
  }

  static function set_personalizedTitleLogo(value:String):String
  {
    return writePersonalization('titleLogo', value);
  }

  /**
   * 标题页跳舞的 GF：格式同 {@link personalizedTitleLogo}，空串表示原版 `gfDanceTitle`。
   * @default `''`
   */
  public static var personalizedTitleGirlfriend(get, set):String;

  static function get_personalizedTitleGirlfriend():String
  {
    return readPersonalization('titleGirlfriend');
  }

  static function set_personalizedTitleGirlfriend(value:String):String
  {
    return writePersonalization('titleGirlfriend', value);
  }

  /**
   * 读一项个性化设置；玩家从没配过（整块为 null）时返回空串。
   */
  static function readPersonalization(field:String):String
  {
    final block:Null<SaveDataPersonalization> = Save?.instance?.options?.personalization;
    if (block == null) return '';

    final value:Null<String> = Reflect.field(block, field);
    return (value == null) ? '' : value;
  }

  /**
   * 写一项个性化设置，缺整块时先建出来（老存档升级后第一次修改走这条路）。
   *
   * 注意 {@link SaveDataPersonalization} 是 `@:optional` 整块，老存档里根本没有
   * `titleLogo` / `titleGirlfriend` 这两个 key —— `Reflect.setField` 会补上，读的时候
   * `readPersonalization` 也已经把 `null` 当空串处理，所以不需要迁移代码。
   */
  static function writePersonalization(field:String, value:String):String
  {
    final resolved:String = (value == null) ? '' : value;

    final save:Save = Save.instance;
    var block:Null<SaveDataPersonalization> = save.options.personalization;

    if (block == null)
    {
      block = {menuBG: '', pauseMusic: '', boyfriend: '', girlfriend: '', titleLogo: '', titleGirlfriend: ''};
      save.options.personalization = block;
    }

    Reflect.setField(block, field, resolved);
    Save.system.flush();

    return resolved;
  }

  /**
   * 开发者选项：在屏幕上画出每个 `FlxObject` 的碰撞箱。
   *
   * 直接喂给 `FlxG.debugger.drawDebug`，它会跟随相机工作，所以在任何状态下都能看到实际判定框。
   *
   * @default `false`
   */
  public static var debugDrawBoxes(get, set):Bool;

  static function get_debugDrawBoxes():Bool
  {
    return Save?.instance?.options?.debugDrawBoxes ?? false;
  }

  static function set_debugDrawBoxes(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.debugDrawBoxes = value;
    Save.system.flush();

    // 立刻生效，不用重开游戏。
    FlxG.debugger.drawDebug = value;

    return value;
  }

  /**
   * 开发者选项：显示 Flixel 自带的调试浮层（统计信息 + 控制台）。
   *
   * ⚠ 和「调试信息显示」不是一回事：那个是本项目自己的 FPS/内存条，这个是 Flixel 引擎的调试器。
   *
   * @default `false`
   */
  public static var debugStatsOverlay(get, set):Bool;

  static function get_debugStatsOverlay():Bool
  {
    return Save?.instance?.options?.debugStatsOverlay ?? false;
  }

  static function set_debugStatsOverlay(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.debugStatsOverlay = value;
    Save.system.flush();

    FlxG.debugger.visible = value;

    return value;
  }

  /**
   * 读存档里的主音量。FlxSave 在 `Save.loadFromSlot()` 里已经 bind 过，所以这里可以直接读。
   */
  static function storedMasterVolume():Float
  {
    #if FLX_SAVE
    final stored:Null<Float> = FlxG.save.data.volume;
    if (stored != null) return clampVolume(stored);
    #end
    return 1.0;
  }

  static function storeVolume(value:Float):Void
  {
    #if FLX_SAVE
    if (FlxG.save.isBound)
    {
      FlxG.save.data.volume = value;
      FlxG.save.flush();
    }
    #end
  }

  static function storeMuted(value:Bool):Void
  {
    #if FLX_SAVE
    if (FlxG.save.isBound)
    {
      FlxG.save.data.mute = value;
      FlxG.save.flush();
    }
    #end
  }

  /**
   * 读存档里的静音开关。
   */
  static function storedMuted():Bool
  {
    #if FLX_SAVE
    final stored:Null<Bool> = FlxG.save.data.mute;
    if (stored != null) return stored;
    #end
    return false;
  }

  /**
   * Loads the user's preferences from the save data and apply them.
   */
  public static function init():Void
  {
    // ⚠ 音频输出设备要**最先**切：`openfl.media.Sound` 的音频缓冲绑定在当时的 OpenAL 上下文上，
    //    一旦有声音被加载过，换上下文就会让旧缓冲失效。这里（InitState 刚起来）是最后的安全时机。
    AudioDeviceUtil.applyPreferredDevice(audioOutputDevice);

    // 设备列表要在后台预热（枚举一次要跑 PowerShell），否则玩家点进「音频」页会卡一下。
    AudioDeviceUtil.preload();

    // Apply the graphics quality preset (antialiasing + texture filter quality).
    applyGraphicsQuality(graphicsQuality);

    // 主音量 / 静音：以前只写不读，这里补上恢复。
    FlxG.sound.volume = storedMasterVolume();
    FlxG.sound.muted = storedMuted();

    // 音乐 / 音效倍率。
    FunkinSound.musicVolumeMultiplier = musicVolume;
    FunkinSound.sfxVolumeMultiplier = sfxVolume;

    // Apply the autoPause setting (enables automatic pausing on focus lost).
    FlxG.autoPause = Preferences.autoPause;

    // Apply the debugDisplay setting (enables the FPS and RAM display).
    setDebugDisplayMode(Preferences.debugDisplay);
    setDebugDisplayBGOpacity(Preferences.debugDisplayBGOpacity / 100);

    // 开发者选项：碰撞箱 / Flixel 调试浮层。
    FlxG.debugger.drawDebug = Preferences.debugDrawBoxes;
    FlxG.debugger.visible = Preferences.debugStatsOverlay;

    // 老存档里存的是老版本桌面端的默认值 60，一次性抬到显示器刷新率。
    // 必须放在 toggleFramerateCap 之前，否则这一帧还是按 60 在跑。
    boostLegacyFramerate();

    toggleFramerateCap(Preferences.unlockedFramerate);

    #if mobile
    // Apply the allowScreenTimeout setting.
    lime.system.System.allowScreenTimeout = Preferences.screenTimeout;
    #end
  }

  /**
   * 把老存档的「默认 60 FPS」抬到当前显示器的刷新率。
   *
   * `FlxTween` 每帧推进一步，所以帧率上限就是所有菜单动效的顺滑度上限：120/144Hz 屏上跑 60
   * 会明显发顿。迁移完就把 `framerateBoosted` 写进存档，玩家之后自己调的值不会再被覆盖。
   *
   * 屏幕本来就是 60Hz 时不落盘（只记标记），这样换到高刷设备上还能再提一次。
   */
  static function boostLegacyFramerate():Void
  {
    #if !(mobile || web)
    var save = Save?.instance;
    if (save == null) return;

    var options = save.options;
    if (options == null) return;
    if (options.framerateBoosted == true) return;

    var target:Int = Save.displayRefreshRate();

    // 已经是刷新率或更高（玩家自己调过）：只补标记。
    if (options.framerate >= target)
    {
      options.framerateBoosted = true;
      save.flush();
      return;
    }

    // 屏幕就只有 60Hz：留着标记，等换到高刷设备再抬。
    if (target <= 60) return;

    trace('[Preferences] Framerate cap raised from ${options.framerate} to $target for smoother tweens.');
    options.framerate = target;
    options.framerateBoosted = true;
    save.flush();
    #end
  }

  static function toggleFramerateCap(unlocked:Bool):Void
  {
    #if !(mobile || web)
    FlxG.updateFramerate = unlocked ? 0 : framerate;
    FlxG.drawFramerate = unlocked ? 0 : (independentRender ? drawFramerate : framerate);
    #end
  }

  public static function setDebugDisplayMode(mode:DebugDisplayMode):Void
  {
    if (FlxG.game.parent.contains(Main.debugDisplay)) FlxG.game.parent.removeChild(Main.debugDisplay);

    if (mode == DebugDisplayMode.Off) return;

    // `mode` 的 setter 会按新模式重建面板（`isAdvanced` 只是它的布尔兼容层）。
    Main.debugDisplay.mode = mode;

    FlxG.game.parent.addChild(Main.debugDisplay);
  }

  static function setDebugDisplayBGOpacity(value:Float):Void
  {
    if (Main.debugDisplay == null) return;

    Main.debugDisplay.backgroundOpacity = value;
  }

  /**
   * If enabled, subtitles will appear during some songs and cutscenes.
   * @default `true`
   */
  public static var subtitles(get, set):Bool;

  static function get_subtitles():Bool
  {
    return Save?.instance?.options?.subtitles ?? true;
  }

  static function set_subtitles(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.subtitles = value;
    Save.system.flush();
    return value;
  }

  /**
   * If enabled, `data/announcements.json` is shown as a popup on the title screen.
   * @default `true`
   */
  public static var showAnnouncements(get, set):Bool;

  static function get_showAnnouncements():Bool
  {
    return Save?.instance?.options?.showAnnouncements ?? true;
  }

  static function set_showAnnouncements(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.showAnnouncements = value;
    Save.system.flush();
    return value;
  }

  /**
   * 光敏性癫痫警告是否已经看过。
   *
   * 只在**第一次启动游戏**时弹一次；之后无论怎么进出标题页都不再出现。
   * @default `false`
   */
  public static var seenPhotosensitivityWarning(get, set):Bool;

  static function get_seenPhotosensitivityWarning():Bool
  {
    return Save?.instance?.options?.seenPhotosensitivityWarning ?? false;
  }

  static function set_seenPhotosensitivityWarning(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.seenPhotosensitivityWarning = value;
    Save.system.flush();
    return value;
  }

  #if (mobile || virtual_controls)
  /**
   * If enabled, device will be able to sleep on its own.
   * @default `false`
   */
  public static var screenTimeout(get, set):Bool;

  static function get_screenTimeout():Bool
  {
    return Save?.instance?.mobileOptions?.screenTimeout ?? false;
  }

  static function set_screenTimeout(value:Bool):Bool
  {
    if (value != Save.instance.mobileOptions.screenTimeout) lime.system.System.allowScreenTimeout = value;

    var save:Save = Save.instance;
    save.mobileOptions.screenTimeout = value;
    Save.system.flush();
    return value;
  }

  /**
   * Controls Scheme for the hitbox.
   * @default `4 Lanes`
   */
  public static var controlsScheme(get, set):String;

  static function get_controlsScheme():String
  {
    return Save?.instance?.mobileOptions?.controlsScheme ?? FunkinHitboxControlSchemes.Arrows;
  }

  static function set_controlsScheme(value:String):String
  {
    var save:Save = Save.instance;
    save.mobileOptions.controlsScheme = value;
    Save.system.flush();
    return value;
  }

  /**
   * Whether the touch hitbox artwork is drawn.
   *
   * Hiding it keeps the touch zones live; only the buttons disappear. That is the closest thing to
   * "I know where the buttons are, get them off my screen" without losing the controls.
   *
   * @default `true`
   */
  public static var hitboxVisible(get, set):Bool;

  static function get_hitboxVisible():Bool
  {
    // `?? true` covers save files written before this option existed.
    return Save?.instance?.mobileOptions?.hitboxVisible ?? true;
  }

  static function set_hitboxVisible(value:Bool):Bool
  {
    Save.instance.mobileOptions.hitboxVisible = value;
    Save.system.flush();
    return value;
  }

  /**
   * Opacity of the resting hitbox buttons, 0..1.
   * @default `0.7`
   */
  public static var hitboxOpacity(get, set):Float;

  static function get_hitboxOpacity():Float
  {
    var value:Null<Float> = Save?.instance?.mobileOptions?.hitboxOpacity;
    if (value == null) return FunkinHitbox.DEFAULT_OPACITY;
    return value.clamp(0.1, 1.0);
  }

  static function set_hitboxOpacity(value:Float):Float
  {
    var clamped:Float = value.clamp(0.1, 1.0);
    Save.instance.mobileOptions.hitboxOpacity = clamped;
    Save.system.flush();
    return clamped;
  }

  /**
   * Global scale for the hitbox, applied on top of the scheme's own layout.
   * @default `1.0`
   */
  public static var hitboxScale(get, set):Float;

  static function get_hitboxScale():Float
  {
    var value:Null<Float> = Save?.instance?.mobileOptions?.hitboxScale;
    if (value == null) return 1.0;
    return value.clamp(0.5, 2.0);
  }

  static function set_hitboxScale(value:Float):Float
  {
    var clamped:Float = value.clamp(0.5, 2.0);
    Save.instance.mobileOptions.hitboxScale = clamped;
    Save.system.flush();
    return clamped;
  }

  /**
   * Global hitbox position offset in game pixels.
   * @default `0`
   */
  public static var hitboxOffsetX(get, set):Float;

  static function get_hitboxOffsetX():Float
  {
    return Save?.instance?.mobileOptions?.hitboxOffsetX ?? 0.0;
  }

  static function set_hitboxOffsetX(value:Float):Float
  {
    Save.instance.mobileOptions.hitboxOffsetX = value;
    Save.system.flush();
    return value;
  }

  public static var hitboxOffsetY(get, set):Float;

  static function get_hitboxOffsetY():Float
  {
    return Save?.instance?.mobileOptions?.hitboxOffsetY ?? 0.0;
  }

  static function set_hitboxOffsetY(value:Float):Float
  {
    Save.instance.mobileOptions.hitboxOffsetY = value;
    Save.system.flush();
    return value;
  }

  /**
   * Per-button offset for one direction, in game pixels.
   *
   * @param index Button index in the hitbox's own order (0 = left, 1 = down, 2 = up, 3 = right).
   * @return The `[x, y]` offset; `[0, 0]` when the player never moved that button.
   */
  public static function getHitboxButtonOffset(index:Int):Array<Float>
  {
    var offsets:Null<Array<Array<Float>>> = Save?.instance?.mobileOptions?.hitboxButtonOffsets;
    if (offsets == null || index >= offsets.length || offsets[index] == null) return [0.0, 0.0];

    var entry:Array<Float> = offsets[index];
    if (entry == null || entry.length < 2) return [0.0, 0.0];
    return [entry[0], entry[1]];
  }

  /**
   * Move one button relative to its scheme position.
   *
   * @param index Button index (0 = left, 1 = down, 2 = up, 3 = right).
   * @param flush Write the save file immediately. Pass `false` while dragging - the drag calls this
   *              every frame, and flushing rewrites the whole save file; flush once on release.
   */
  public static function setHitboxButtonOffset(index:Int, x:Float, y:Float, flush:Bool = true):Void
  {
    var options:SaveDataMobileOptions = Save.instance.mobileOptions;
    var offsets:Array<Array<Float>> = options.hitboxButtonOffsets;
    if (offsets == null)
    {
      offsets = [];
      options.hitboxButtonOffsets = offsets;
    }

    // Pad with empty entries so index N is addressable even if only the last button moved.
    while (offsets.length <= index)
    {
      offsets.push([0.0, 0.0]);
    }
    offsets[index] = [x, y];

    if (flush) Save.system.flush();
  }

  /**
   * Per-button scale multiplier.
   * @param index Button index (0 = left, 1 = down, 2 = up, 3 = right).
   */
  public static function getHitboxButtonScale(index:Int):Float
  {
    var scales:Null<Array<Float>> = Save?.instance?.mobileOptions?.hitboxButtonScales;
    if (scales == null || index < 0 || index >= scales.length) return 1.0;

    // A save written before this option existed has no entry here; `Array<Float>` cannot hold
    // null on static targets, so a zero-length array is the "unset" case, handled above.
    return scales[index].clamp(0.5, 2.0);
  }

  public static function setHitboxButtonScale(index:Int, value:Float, flush:Bool = true):Void
  {
    var options:SaveDataMobileOptions = Save.instance.mobileOptions;
    var scales:Array<Float> = options.hitboxButtonScales;
    if (scales == null)
    {
      scales = [];
      options.hitboxButtonScales = scales;
    }

    while (scales.length <= index)
    {
      scales.push(1.0);
    }
    scales[index] = value.clamp(0.5, 2.0);

    if (flush) Save.system.flush();
  }

  /**
   * Forget every hitbox customisation, returning to the scheme's own layout.
   */
  public static function resetHitboxCustomisation():Void
  {
    var options:SaveDataMobileOptions = Save.instance.mobileOptions;
    options.hitboxVisible = true;
    options.hitboxOpacity = FunkinHitbox.DEFAULT_OPACITY;
    options.hitboxScale = 1.0;
    options.hitboxOffsetX = 0.0;
    options.hitboxOffsetY = 0.0;
    options.hitboxButtonOffsets = [];
    options.hitboxButtonScales = [];
    Save.system.flush();
  }

  // ========================================================================
  // 自定义虚拟按键（「自定义」方案）
  // ========================================================================

  /** 最多能加多少个自定义按键。 */
  public static final CUSTOM_BUTTON_MAX:Int = 12;
  /** 单个按键缩放下限 / 上限。 */
  public static final CUSTOM_BUTTON_MIN_SIZE:Float = 0.5;
  public static final CUSTOM_BUTTON_MAX_SIZE:Float = 2.0;

  /** 显示范围：仅游戏内（进歌后的 PlayState，由 `FunkinHitbox` 渲染）。 */
  public static final CUSTOM_BUTTON_SCOPE_GAME:String = 'game';
  /** 显示范围：全局（除 PlayState 外的每个界面，由 `VirtualCustomButtons` 渲染）。 */
  public static final CUSTOM_BUTTON_SCOPE_GLOBAL:String = 'global';

  /**
   * 「自定义」方案的初始布局：左右各两个方向键，和双拇指方案的位置接近。
   */
  public static function defaultCustomButtons():Array<SaveDataMobileCustomButton>
  {
    return [
      {map: 'note:left', x: 0.08, y: 0.72, size: 1.0},
      {map: 'note:down', x: 0.22, y: 0.88, size: 1.0},
      {map: 'note:up', x: 0.78, y: 0.88, size: 1.0},
      {map: 'note:right', x: 0.92, y: 0.72, size: 1.0},
    ];
  }

  /**
   * 玩家的自定义按键。
   *
   * 从没配置过（老存档 / 新存档空数组）时返回默认布局的一份拷贝 —— 切到「自定义」方案至少要
   * 有能按的键，不然玩家会以为坏掉了。
   */
  public static function getCustomButtons():Array<SaveDataMobileCustomButton>
  {
    var saved:Null<Array<SaveDataMobileCustomButton>> = Save?.instance?.mobileOptions?.customButtons;
    if (saved == null || saved.length == 0) return defaultCustomButtons();

    var result:Array<SaveDataMobileCustomButton> = [];
    for (entry in saved)
    {
      if (entry == null) continue;
      result.push({
        map: entry.map ?? 'note:left',
        x: clamp01(entry.x),
        y: clamp01(entry.y),
        size: normalizeCustomButtonSize(entry.size),
        scope: normalizeCustomButtonScope(entry.scope)
      });
    }

    return result.length == 0 ? defaultCustomButtons() : result;
  }

  /**
   * 取某个显示范围的自定义按键。
   * @param scope `CUSTOM_BUTTON_SCOPE_GAME`（仅游戏内）或 `CUSTOM_BUTTON_SCOPE_GLOBAL`（全局）。
   */
  public static function getCustomButtonsFor(scope:String):Array<SaveDataMobileCustomButton>
  {
    final wanted:String = normalizeCustomButtonScope(scope);
    final result:Array<SaveDataMobileCustomButton> = [];
    for (entry in getCustomButtons())
    {
      if (normalizeCustomButtonScope(entry.scope) == wanted) result.push(entry);
    }
    return result;
  }

  /**
   * 覆盖整份自定义按键表。
   * @param flush 是否立刻写盘。拖动时传 `false`，松手时再写一次。
   */
  public static function saveCustomButtons(buttons:Array<SaveDataMobileCustomButton>, flush:Bool = true):Void
  {
    var options:SaveDataMobileOptions = Save.instance.mobileOptions;

    var cleaned:Array<SaveDataMobileCustomButton> = [];
    for (entry in buttons)
    {
      if (entry == null) continue;
      cleaned.push({
        map: entry.map ?? 'note:left',
        x: clamp01(entry.x),
        y: clamp01(entry.y),
        size: normalizeCustomButtonSize(entry.size),
        scope: normalizeCustomButtonScope(entry.scope)
      });
    }

    options.customButtons = cleaned;
    if (flush) Save.system.flush();
  }

  /**
   * 把默认布局写进存档（如果玩家还没配置过）。
   *
   * 编辑器打开时调一次：否则 `getCustomButtons()` 每次都返回一份新的默认布局，
   * 玩家看到的是这 4 个键，但存档里还是空的 —— 一「添加」就凭空多出 5 个。
   */
  public static function ensureCustomButtons():Void
  {
    var saved:Null<Array<SaveDataMobileCustomButton>> = Save?.instance?.mobileOptions?.customButtons;
    if (saved == null || saved.length == 0) saveCustomButtons(defaultCustomButtons());
  }

  /**
   * 添加一个按键，返回它的下标（加满时返回 `-1`）。
   *
   * 新按键放在屏幕中央偏下，玩家添加后立刻能在编辑器里看到并拖走。
   */
  public static function addCustomButton(?map:String = 'note:left'):Int
  {
    var buttons:Array<SaveDataMobileCustomButton> = getCustomButtons();
    if (buttons.length >= CUSTOM_BUTTON_MAX) return -1;

    buttons.push({map: map == null ? 'note:left' : map, x: 0.5, y: 0.7, size: 1.0});
    saveCustomButtons(buttons);
    return buttons.length - 1;
  }

  public static function removeCustomButton(index:Int):Void
  {
    var buttons:Array<SaveDataMobileCustomButton> = getCustomButtons();
    if (index < 0 || index >= buttons.length) return;

    buttons.splice(index, 1);
    saveCustomButtons(buttons);
  }

  /**
   * 改一个按键的任意字段（没传的保持原样）。
   * @param scope 显示范围（`CUSTOM_BUTTON_SCOPE_GAME` / `CUSTOM_BUTTON_SCOPE_GLOBAL`），不传保持原样。
   */
  public static function updateCustomButton(index:Int, ?map:String, ?x:Float, ?y:Float, ?size:Float, flush:Bool = true,
      ?scope:String):Void
  {
    var buttons:Array<SaveDataMobileCustomButton> = getCustomButtons();
    if (index < 0 || index >= buttons.length) return;

    var entry:SaveDataMobileCustomButton = buttons[index];
    if (map != null) entry.map = map;
    if (x != null) entry.x = clamp01(x);
    if (y != null) entry.y = clamp01(y);
    if (size != null) entry.size = size.clamp(CUSTOM_BUTTON_MIN_SIZE, CUSTOM_BUTTON_MAX_SIZE);
    if (scope != null) entry.scope = normalizeCustomButtonScope(scope);

    saveCustomButtons(buttons, flush);
  }

  public static function resetCustomButtons():Void
  {
    Save.instance.mobileOptions.customButtons = [];
    Save.system.flush();
  }

  static inline function clamp01(value:Null<Float>):Float
  {
    if (value == null) return 0.5;
    return value < 0 ? 0 : (value > 1 ? 1 : value);
  }

  static inline function normalizeCustomButtonSize(value:Null<Float>):Float
  {
    if (value == null || value <= 0) return 1.0;
    return value.clamp(CUSTOM_BUTTON_MIN_SIZE, CUSTOM_BUTTON_MAX_SIZE);
  }

  /**
   * 显示范围归一化：老存档（`null`）与非法值都按 `'game'` 处理，与历史行为一致。
   */
  public static inline function normalizeCustomButtonScope(?value:String):String
  {
    if (value == null || value.length == 0) return CUSTOM_BUTTON_SCOPE_GAME;
    return value.toLowerCase() == CUSTOM_BUTTON_SCOPE_GLOBAL ? CUSTOM_BUTTON_SCOPE_GLOBAL : CUSTOM_BUTTON_SCOPE_GAME;
  }

  // ========================================================================
  // 全局「确认 / 返回」虚拟按键（见 `VirtualNavBar`）
  // ========================================================================
  //
  // 这两个键不参与音符判定，只在任何界面里合成一次 ENTER / ESC 键盘事件 —— 手机上没有键盘，
  // 没有它们就点不了「更多」侧边栏之类只认键盘确认的界面。

  public static final NAV_MIN_SCALE:Float = 0.6;
  public static final NAV_MAX_SCALE:Float = 2.0;

  /// 「确认」键默认位置（归一化，按键中心）。
  public static final NAV_DEFAULT_ENTER_X:Float = 0.90;
  public static final NAV_DEFAULT_ENTER_Y:Float = 0.86;
  /// 「返回」键默认位置。
  public static final NAV_DEFAULT_BACK_X:Float = 0.075;
  public static final NAV_DEFAULT_BACK_Y:Float = 0.86;

  /**
   * 是否画出全局的「确认 / 返回」两个虚拟按键。
   */
  public static var virtualNavVisible(get, set):Bool;

  static function get_virtualNavVisible():Bool
  {
    return Save?.instance?.mobileOptions?.navVisible ?? true;
  }

  static function set_virtualNavVisible(value:Bool):Bool
  {
    Save.instance.mobileOptions.navVisible = value;
    Save.system.flush();
    return value;
  }

  public static var virtualNavScale(get, set):Float;

  static function get_virtualNavScale():Float
  {
    var value:Null<Float> = Save?.instance?.mobileOptions?.navScale;
    if (value == null || value <= 0) return 1.0;
    return value.clamp(NAV_MIN_SCALE, NAV_MAX_SCALE);
  }

  static function set_virtualNavScale(value:Float):Float
  {
    var clamped:Float = value.clamp(NAV_MIN_SCALE, NAV_MAX_SCALE);
    Save.instance.mobileOptions.navScale = clamped;
    Save.system.flush();
    return clamped;
  }

  public static var virtualNavOpacity(get, set):Float;

  static function get_virtualNavOpacity():Float
  {
    var value:Null<Float> = Save?.instance?.mobileOptions?.navOpacity;
    if (value == null) return 0.55;
    return value.clamp(0.0, 1.0);
  }

  static function set_virtualNavOpacity(value:Float):Float
  {
    var clamped:Float = value.clamp(0.0, 1.0);
    Save.instance.mobileOptions.navOpacity = clamped;
    Save.system.flush();
    return clamped;
  }

  /**
   * 按键的归一化位置：`which` 传 `'enter'` 或 `'back'`，返回 `[x, y]`（0..1，按键中心）。
   */
  public static function getVirtualNavPosition(which:String):Array<Float>
  {
    var options:Null<SaveDataMobileOptions> = Save?.instance?.mobileOptions;
    var fallbackX:Float = (which == 'enter') ? NAV_DEFAULT_ENTER_X : NAV_DEFAULT_BACK_X;
    var fallbackY:Float = (which == 'enter') ? NAV_DEFAULT_ENTER_Y : NAV_DEFAULT_BACK_Y;

    if (options == null) return [fallbackX, fallbackY];

    var x:Null<Float> = (which == 'enter') ? options.navEnterX : options.navBackX;
    var y:Null<Float> = (which == 'enter') ? options.navEnterY : options.navBackY;

    return [clamp01(x ?? fallbackX), clamp01(y ?? fallbackY)];
  }

  /**
   * 设置按键的归一化位置。拖动时每帧调，`flush` 传 `false`，松手再刷一次盘。
   */
  public static function setVirtualNavPosition(which:String, x:Float, y:Float, flush:Bool = true):Void
  {
    var options:SaveDataMobileOptions = Save.instance.mobileOptions;
    if (which == 'enter')
    {
      options.navEnterX = clamp01(x);
      options.navEnterY = clamp01(y);
    }
    else
    {
      options.navBackX = clamp01(x);
      options.navBackY = clamp01(y);
    }

    if (flush) Save.system.flush();
  }

  /**
   * 复位全局按键（显示、大小、透明度、位置全部回默认）。
   */
  public static function resetVirtualNav():Void
  {
    var options:SaveDataMobileOptions = Save.instance.mobileOptions;
    options.navVisible = true;
    options.navScale = 1.0;
    options.navOpacity = 0.55;
    options.navEnterX = NAV_DEFAULT_ENTER_X;
    options.navEnterY = NAV_DEFAULT_ENTER_Y;
    options.navBackX = NAV_DEFAULT_BACK_X;
    options.navBackY = NAV_DEFAULT_BACK_Y;
    Save.system.flush();
  }
  #end
}
