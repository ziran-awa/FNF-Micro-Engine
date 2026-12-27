package funkin.play;

import funkin.Preferences;
import funkin.play.PlayState.PlayStateParams;

/**
 * 前端 source 的「歌曲设置」（Freeplay → 歌曲设置弹窗）向 Psych / Codename 源码模式同步。
 *
 * 前端按歌保存：滚动速度、游戏速度、滚动方向、生命回复/扣除倍率、失误即死、练习模式、自动游玩。
 * 这里在进入源码歌曲前读取成快照：
 * - Psych 直接写入其 `ClientPrefs.data.gameplaySettings` / `downScroll`（进入前应用，退出时还原）；
 * - Codename 的 PlayState 读取本类静态字段（滚动方向、滚动速度倍率、生命倍率、即死、练习、自动游玩、倍率）。
 */
class SourceSongSettings
{
  public static var active:Bool = false;

  public static var scrollSpeed:Float = 1.0;
  public static var playbackRate:Float = 1.0;
  /** '' = 跟随全局；'down' = 下落式；'up' = 上滚式。 */
  public static var scrollMode:String = '';
  public static var healthGain:Float = 1.0;
  public static var healthLoss:Float = 1.0;
  public static var instakill:Bool = false;
  public static var practice:Bool = false;
  public static var botplay:Bool = false;

  static var psychApplied:Bool = false;
  static var psychBackup:Map<String, Dynamic> = new Map<String, Dynamic>();
  static var psychDownScrollBackup:Null<Bool> = null;

  public static function loadFromParams(params:Null<PlayStateParams>, ?fallbackSongId:Null<String>, ?fallbackVariation:Null<String>):Void
  {
    var songId:Null<String> = fallbackSongId;
    var variation:Null<String> = fallbackVariation;
    var practiceOverride:Null<Bool> = null;
    var botplayOverride:Null<Bool> = null;
    var rateOverride:Null<Float> = null;

    if (params != null)
    {
      if (params.targetSong != null && params.targetSong.id != null && params.targetSong.id.length > 0) songId = params.targetSong.id;
      if (params.targetVariation != null && params.targetVariation.length > 0) variation = params.targetVariation;
      practiceOverride = params.practiceMode;
      botplayOverride = params.botPlayMode;
      rateOverride = params.playbackRate;
    }

    loadForSong(songId, variation, practiceOverride, botplayOverride, rateOverride);
  }

  public static function loadForSong(songId:Null<String>, ?variation:Null<String>, ?practiceOverride:Null<Bool>, ?botplayOverride:Null<Bool>, ?playbackRateOverride:Null<Float>):Void
  {
    final key:String = Preferences.songScrollSpeedKey(songId, variation);
    scrollSpeed = Preferences.getSongScrollSpeed(key);
    playbackRate = playbackRateOverride != null && playbackRateOverride > 0 ? playbackRateOverride : Preferences.getSongPlaybackRate(key);
    scrollMode = Preferences.getSongScrollMode(key);
    healthGain = Preferences.getSongHealthGain(key);
    healthLoss = Preferences.getSongHealthLoss(key);
    instakill = Preferences.getSongInstakill(key);
    practice = practiceOverride != null ? practiceOverride : Preferences.getSongPractice(key);
    botplay = botplayOverride != null ? botplayOverride : Preferences.getSongBotplay(key);
    active = true;
  }

  public static function clear():Void
  {
    active = false;
    scrollSpeed = 1.0;
    playbackRate = 1.0;
    scrollMode = '';
    healthGain = 1.0;
    healthLoss = 1.0;
    instakill = false;
    practice = false;
    botplay = false;
  }

  /** 把前端单曲设置的滚动方向套在引擎自身的滚动方向上（'' 表示沿用引擎设置）。 */
  public static function resolveDownscroll(fallback:Bool):Bool
  {
    if (!active) return fallback;
    if (scrollMode == 'down') return true;
    if (scrollMode == 'up') return false;
    return fallback;
  }

  public static function getScrollSpeedMultiplier():Float
    return (active && scrollSpeed > 0) ? scrollSpeed : 1.0;

  public static function getHealthGain():Float
    return (active && healthGain > 0) ? healthGain : 1.0;

  public static function getHealthLoss():Float
    return (active && healthLoss > 0) ? healthLoss : 1.0;

  public static function isInstakill():Bool
    return active && instakill;

  public static function getPlaybackRate():Float
    return (active && playbackRate > 0) ? playbackRate : 1.0;

  // ========================================================================
  // Psych Engine：写入 ClientPrefs.data.gameplaySettings / downScroll
  // ========================================================================

  public static function applyToPsych():Void
  {
    restorePsych();
    try
    {
      final gs = backend.ClientPrefs.data.gameplaySettings;
      if (gs == null) return;

      final keys:Array<String> = ['scrollspeed', 'songspeed', 'healthgain', 'healthloss', 'instakill', 'practice', 'botplay'];
      final values:Array<Dynamic> = [scrollSpeed, playbackRate, healthGain, healthLoss, instakill, practice, botplay];
      for (i in 0...keys.length)
      {
        final k:String = keys[i];
        psychBackup.set(k, gs.exists(k) ? gs.get(k) : null);
        gs.set(k, values[i]);
      }

      if (scrollMode == 'down' || scrollMode == 'up')
      {
        psychDownScrollBackup = backend.ClientPrefs.data.downScroll;
        backend.ClientPrefs.data.downScroll = (scrollMode == 'down');
      }

      psychApplied = true;
    }
    catch (e:Dynamic)
    {
      trace('[SourceSongSettings] 应用 Psych 单曲设置失败: $e');
    }
  }

  public static function restorePsych():Void
  {
    if (!psychApplied) return;
    psychApplied = false;
    try
    {
      final gs = backend.ClientPrefs.data.gameplaySettings;
      if (gs != null)
      {
        for (key => value in psychBackup)
        {
          if (value == null) gs.remove(key);
          else gs.set(key, value);
        }
      }
      if (psychDownScrollBackup != null)
      {
        backend.ClientPrefs.data.downScroll = psychDownScrollBackup;
      }
    }
    catch (e:Dynamic)
    {
      trace('[SourceSongSettings] 还原 Psych 单曲设置失败: $e');
    }
    psychBackup.clear();
    psychDownScrollBackup = null;
  }
}
