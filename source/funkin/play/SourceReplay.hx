package funkin.play;

import funkin.modding.PsychModHandler;
import funkin.play.Replay.FrameSave;
import funkin.play.Replay.StateRecord;
import funkin.play.Replay.ReplaySave;

/**
 * Psych Engine 源码模式 / Codename Engine 源码模式共用的回放桥接。
 *
 * 前端 PlayState 已经负责自己的回放录制/播放；源码两套 PlayState 各自有独立的输入系统，
 * 这里提供一层与两边都无关的轻量状态机：
 * - `begin()` 在源码 PlayState.create() 调用：若 `funkin.play.PlayState.replayMode` 为真
 *   且 `Replay.preparedPath` 有值，则读入帧序列进入「播放」模式；否则进入「录制」模式。
 * - 播放：每帧 `update(songPosition)` 把到点的按下/松开转换成轨道状态，
 *   两边 PlayState 各自把 `isPressed/isJustPressed/isJustReleased` 合并进自己的输入。
 * - 录制：两边在玩家按键/松开时调用 `record(lane, pressed, songPosition)`。
 * - 结束：`finish(...)` 在歌曲结束时把成绩与帧写成 `.rsd`（回放模式则只清理状态）。
 */
class SourceReplay
{
  public static var active(get, never):Bool;
  public static var recording(get, never):Bool;

  static var _active:Bool = false;
  static var _recording:Bool = false;

  static var frames:Array<FrameSave> = [];
  static var frameIndex:Int = 0;
  static var recordFrames:Array<FrameSave> = [];
  static var pendingFrames:Array<FrameSave> = [];

  static var down:Array<Bool> = [false, false, false, false];
  static var justDown:Array<Bool> = [false, false, false, false];
  static var justUp:Array<Bool> = [false, false, false, false];

  static function get_active():Bool return _active;
  static function get_recording():Bool return _recording;

  public static function isReplayRequested():Bool
  {
    return funkin.play.PlayState.replayMode && Replay.preparedPath != null && Replay.preparedPath.length > 0;
  }

  public static function begin():Void
  {
    clearState();

    if (isReplayRequested())
    {
      frames = ReplaySave.loadPlayRecord();
      frames.sort(function(a:FrameSave, b:FrameSave):Int return Reflect.compare(a.time, b.time));
      frameIndex = 0;
      _active = true;
      _recording = false;
    }
    else
    {
      _active = false;
      _recording = true;
    }
  }

  static function clearState():Void
  {
    _active = false;
    _recording = false;
    frames = [];
    frameIndex = 0;
    recordFrames = [];
    pendingFrames = [];
    down = [false, false, false, false];
    justDown = [false, false, false, false];
    justUp = [false, false, false, false];
  }

  /** 清空回放状态并释放前端回放标记（退出源码歌曲 / 死亡重开时调用）。 */
  public static function reset():Void
  {
    clearState();
    funkin.play.PlayState.replayMode = false;
    Replay.preparedPath = null;
  }

  /** 录制一次玩家按键。`lane` 为 0~3（左/下/上/右）。 */
  public static function record(lane:Int, pressed:Bool, songPosition:Float):Void
  {
    if (!_recording) return;
    if (lane < 0 || lane > 3) return;
    if (songPosition < 0) return;

    final laneKey:String = Std.string(lane);
    if (pendingFrames.length > 0)
    {
      final last:FrameSave = pendingFrames[pendingFrames.length - 1];
      if (Math.abs(last.time - songPosition) < 1.0 / 120.0)
      {
        if (pressed)
        {
          if (!last.pressKey.contains(laneKey)) last.pressKey.push(laneKey);
        }
        else
        {
          if (!last.releaseKey.contains(laneKey)) last.releaseKey.push(laneKey);
        }
        return;
      }
    }

    final frame:FrameSave = {
      time: songPosition,
      songSpeed: 1.0,
      playbackRate: 1.0,
      pressKey: pressed ? [laneKey] : [],
      releaseKey: pressed ? [] : [laneKey]
    };
    pendingFrames.push(frame);
    recordFrames.push(frame);
  }

  /** 每帧喂入歌曲时间，更新各轨道的按下边沿状态。 */
  public static function update(songPosition:Float):Void
  {
    for (i in 0...4)
    {
      justDown[i] = false;
      justUp[i] = false;
    }
    if (!_active) return;
    if (songPosition < 0) return;

    while (frameIndex < frames.length)
    {
      final frame:FrameSave = frames[frameIndex];
      if (frame.time > songPosition + 1.0) break;

      for (key in frame.pressKey)
      {
        final lane:Int = laneFromKey(key);
        if (lane >= 0 && !down[lane])
        {
          down[lane] = true;
          justDown[lane] = true;
        }
      }
      for (key in frame.releaseKey)
      {
        final lane:Int = laneFromKey(key);
        if (lane >= 0 && down[lane])
        {
          down[lane] = false;
          justUp[lane] = true;
        }
      }
      frameIndex++;
    }
  }

  public static function isPressed(lane:Int):Bool
    return lane >= 0 && lane <= 3 && _active && down[lane];

  public static function isJustPressed(lane:Int):Bool
    return lane >= 0 && lane <= 3 && _active && justDown[lane];

  public static function isJustReleased(lane:Int):Bool
    return lane >= 0 && lane <= 3 && _active && justUp[lane];

  static function laneFromKey(key:String):Int
  {
    if (key == null) return -1;
    final k:String = StringTools.trim(key).toLowerCase();
    if (k == 'left') return 0;
    if (k == 'down') return 1;
    if (k == 'up') return 2;
    if (k == 'right') return 3;
    final parsed:Null<Int> = Std.parseInt(k);
    if (parsed == null) return -1;
    return parsed >= 0 && parsed <= 3 ? parsed : -1;
  }

  /**
   * 歌曲结束：录制模式下落盘一份回放；回放模式或无效局只清理状态。
   * `percent` 为 0~1 的小数准确率。
   */
  public static function finish(songId:String, songName:String, difficulty:String, variation:String, songLength:Float, songSpeed:Float, playbackRate:Float,
      songScore:Int, percent:Float, ratingFC:String, songHits:Int, maxCombo:Int, songMisses:Int, sick:Int, good:Int, bad:Int, shit:Int):Void
  {
    if (_active || !_recording)
    {
      reset();
      return;
    }

    var finalId:String = (songId != null && songId.length > 0) ? songId : ((songName != null) ? songName : 'unknown');
    final finalName:String = (songName != null && songName.length > 0) ? songName : finalId;
    final finalDiff:String = (difficulty != null && difficulty.length > 0) ? difficulty : 'normal';

    // 直接走 Psych / Codename 原生菜单进歌时，用原生曲名反查前端 Song.id，
    // 这样回放会落在前端选歌详情页所查询的目录下。
    try
    {
      final resolvedId:Null<String> = funkin.system.ScoreSync.resolveFrontendSongId(finalId, finalName);
      if (resolvedId != null && resolvedId.length > 0) finalId = resolvedId;
    }
    catch (e:Dynamic) {}

    var modDir:String = 'originFunkin';
    try
    {
      final resolved:Null<String> = PsychModHandler.psychSongModFolder(finalId);
      if (resolved != null && resolved.length > 0) modDir = resolved;
    }
    catch (e:Dynamic) {}

    var pct:Float = percent;
    if (Math.isNaN(pct)) pct = 0;
    if (pct > 1) pct = 1;
    if (pct < 0) pct = 0;

    final record:StateRecord = {
      songId: finalId,
      songName: finalName,
      difficulty: finalDiff,
      variation: (variation != null && variation.length > 0) ? variation : 'default',
      playDate: Date.now().toString(),
      modDir: modDir,
      songLength: songLength > 0 ? songLength : 0,
      songSpeed: songSpeed > 0 ? songSpeed : 1.0,
      playbackRate: playbackRate > 0 ? playbackRate : 1.0,
      healthGain: 1.0,
      healthLoss: 1.0,
      cpuControlled: false,
      practiceMode: false,
      instakillOnMiss: false,
      playOpponent: false,
      flipChart: false,
      songScore: songScore,
      ratingPercent: pct,
      ratingFC: (ratingFC != null && ratingFC.length > 0) ? ratingFC : 'N/A',
      songHits: songHits,
      highestCombo: maxCombo,
      songMisses: songMisses,
      hitMapTime: [],
      hitMapMs: [],
      replayVersion: 2,
      sickCount: sick,
      goodCount: good,
      badCount: bad,
      shitCount: shit,
      mania: 4,
      safeFrames: 10,
      ratingOffset: 0,
      noteOffset: 0,
      botPlay: false,
      gameplaySettingsJson: ''
    };

    ReplaySave.savePlayRecord(recordFrames, record);
    reset();
  }
}
