package funkin.play;

import flixel.FlxG;
import funkin.Conductor;
import funkin.Preferences;
import funkin.modding.PsychModHandler;
import haxe.Json;
import haxe.ds.ArraySort;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

typedef ReplaySaveResult =
{
  var error:Null<String>;
}

typedef NoteJudgment =
{
  var strumTime:Float;
  var noteData:Int;
  var hitDiff:Float;
  var rating:String;
  var isSustain:Bool;
}

/**
 * 回放里的一帧输入。结构沿用 source-nf 的 `Replay.FrameSave`：
 * `pressKey` / `releaseKey` 里存的是轨道号字符串（`"0"` ~ `"3"`），一行可以同时按多个键。
 */
typedef FrameSave =
{
  var time:Float;
  var songSpeed:Float;
  var playbackRate:Float;
  var pressKey:Array<String>;
  var releaseKey:Array<String>;
  @:optional var noteJudgments:Array<NoteJudgment>;
}

/**
 * 一次游玩的完整快照（成绩 + 当时的环境设置）。
 *
 * 字段名与 source-nf 保持一致，方便以后做回放数据互通；
 * 本项目的存档体系不同（没有 `ClientPrefs`），所以只填当前项目能提供的值。
 */
typedef StateRecord =
{
  var songId:String;
  var songName:String;
  var difficulty:String;
  var variation:String;
  var playDate:String;
  var modDir:String;
  var songLength:Float;

  var songSpeed:Float;
  var playbackRate:Float;
  var healthGain:Float;
  var healthLoss:Float;
  var cpuControlled:Bool;
  var practiceMode:Bool;
  var instakillOnMiss:Bool;
  var playOpponent:Bool;
  var flipChart:Bool;

  var songScore:Int;
  var ratingPercent:Float;
  var ratingFC:String;
  var songHits:Int;
  var highestCombo:Int;
  var songMisses:Int;
  var hitMapTime:Array<Float>;
  var hitMapMs:Array<Float>;
  var replayVersion:Int;
  var sickCount:Int;
  var goodCount:Int;
  var badCount:Int;
  var shitCount:Int;
  var mania:Int;
  var safeFrames:Float;
  var ratingOffset:Int;
  var noteOffset:Int;
  var botPlay:Bool;
  var gameplaySettingsJson:String;
}

enum ReplaySortMode
{
  DATE_DESC;
  DATE_ASC;
  SCORE_DESC;
  SCORE_ASC;
  ACC_DESC;
  ACC_ASC;
  COMBO_DESC;
  COMBO_ASC;
}

typedef ReplayData =
{
  var songName:String;
  var difficulty:String;
  var playDate:String;
  var songScore:Int;
  var ratingPercent:Float;
  var ratingFC:String;
  var songHits:Int;
  var highestCombo:Int;
  var songMisses:Int;
  var rsdPath:String;
  var replayVersion:Int;
  var sickCount:Int;
  var goodCount:Int;
  var badCount:Int;
  var shitCount:Int;
  var botPlay:Bool;
}

/**
 * 回放录制 / 播放器（仿 source-nf `games/backend/Replay.hx`，去掉 AES 与 ClientPrefs 依赖）。
 *
 * - 正常游玩时：每次按下/松开轨道键，`PlayState.onKeyPress/onKeyRelease` 调 `recordInput()`，
 *   把「歌曲时间 + 轨道号」写进 `frameData`；
 * - 歌曲结束时：`PlayState.endSong()` 调 `savePlayRecord()`，把快照与帧序列写到
 *   `replays/<mod>/<songId>/<difficulty>/<date>.rsd`；
 * - 播放回放时：`Replay.preparedPath` 指到 `.rsd`，`new Replay(this).load()` 读盘，
 *   `update()` 按歌曲时间把帧喂给 `PlayState.replayPress/replayRelease`。
 */
class Replay
{
  /** 待播放回放的 `.rsd` 路径；由选歌界面在进入 PlayState 前设置。 */
  public static var preparedPath:Null<String> = null;

  /** 回放播放前备份的、需要恢复的设置。 */
  public static var settingsBackup:Map<String, Dynamic> = new Map<String, Dynamic>();

  var follow:PlayState;
  var isRecording:Bool = true;
  var frameData:Array<FrameSave> = [];
  var frameIndex:Int = 0;
  var recordedSongSpeed:Float = 0;
  var recordedPlaybackRate:Float = 1;
  var songLength:Float = 0;
  var pendingFrames:Array<FrameSave> = [];

  public function new(follow:PlayState)
  {
    this.follow = follow;
  }

  public function load():Void
  {
    isRecording = false;
    frameData = ReplaySave.loadPlayRecord();
    frameData.sort(function(a, b) return Reflect.compare(a.time, b.time));
    frameIndex = 0;

    if (ReplaySave.loadedStateRecord != null)
    {
      applyRecordedSettings(ReplaySave.loadedStateRecord);
    }
  }

  function applyRecordedSettings(record:StateRecord):Void
  {
    #if sys
    try
    {
      // 备份并恢复影响回放观感的设置（每首歌的滚动速度、播放速度）。
      final speedKey:String = Preferences.songScrollSpeedKey(record.songId, record.variation);
      settingsBackup.set('speedKey', speedKey);
      settingsBackup.set('songSpeed', Preferences.getSongScrollSpeed(speedKey));
      settingsBackup.set('playbackRate', follow.playbackRate);

      if (!Math.isNaN(record.songSpeed) && record.songSpeed > 0)
      {
        Preferences.setSongScrollSpeed(speedKey, record.songSpeed, false);
      }
      if (!Math.isNaN(record.playbackRate) && record.playbackRate > 0)
      {
        follow.playbackRate = record.playbackRate;
      }
      recordedSongSpeed = record.songSpeed;
      recordedPlaybackRate = record.playbackRate;
    }
    catch (e:Dynamic)
    {
      trace('[Replay] 应用回放设置失败: $e');
    }
    #end
  }

  public static function restoreSettings():Void
  {
    if (!settingsBackup.exists('songSpeed')) return;

    try
    {
      final speedKey:Null<String> = settingsBackup.get('speedKey');
      if (speedKey != null)
      {
        Preferences.setSongScrollSpeed(speedKey, settingsBackup.get('songSpeed'), false);
      }
      if (PlayState.instance != null && settingsBackup.exists('playbackRate'))
      {
        PlayState.instance.playbackRate = settingsBackup.get('playbackRate');
      }
    }
    catch (e:Dynamic)
    {
      trace('[Replay] 恢复设置失败: $e');
    }

    settingsBackup.clear();
  }

  /** 录制一次按键事件。`lane` 是 0~3 的轨道号。 */
  public function recordInput(lane:Int, pressed:Bool, songPosition:Float):Void
  {
    if (!isRecording) return;
    // 倒计时阶段不记录，回放里只保留正式开唱后的按键。
    if (songPosition < 0) return;

    final press:Array<String> = pressed ? [Std.string(lane)] : [];
    final release:Array<String> = pressed ? [] : [Std.string(lane)];

    // 同一毫秒内的多次按键合并成一帧，和 source-nf 的每帧快照等价。
    if (pendingFrames.length > 0)
    {
      final last:FrameSave = pendingFrames[pendingFrames.length - 1];
      if (Math.abs(last.time - songPosition) < 1.0 / 120.0)
      {
        for (k in press)
          if (!last.pressKey.contains(k)) last.pressKey.push(k);
        for (k in release)
          if (!last.releaseKey.contains(k)) last.releaseKey.push(k);
        return;
      }
    }

    final frame:FrameSave = {
      time: songPosition,
      songSpeed: recordedSongSpeed > 0 ? recordedSongSpeed : currentSongSpeed(),
      playbackRate: follow.playbackRate,
      pressKey: press,
      releaseKey: release
    };

    pendingFrames.push(frame);
    frameData.push(frame);
  }

  function currentSongSpeed():Float
  {
    try
    {
      final id:Null<String> = follow.currentSong?.id;
      return Preferences.getSongScrollSpeed(Preferences.songScrollSpeedKey(id, follow.currentVariation));
    }
    catch (e:Dynamic)
    {
      return 1.0;
    }
  }

  /** 每帧由 PlayState.update 在 `processInputQueue()` 之前调用。 */
  public function update(elapsed:Float):Void
  {
    if (isRecording) return;
    if (!follow.songStartedForReplay()) return;

    final songTime:Float = Conductor.instance.songPosition;
    while (frameIndex < frameData.length)
    {
      final frame:FrameSave = frameData[frameIndex];
      if (frame.time > songTime) break;

      for (key in frame.pressKey)
      {
        final lane:Int = laneFromKey(key);
        if (lane >= 0) follow.replayPress(lane);
      }
      for (key in frame.releaseKey)
      {
        final lane:Int = laneFromKey(key);
        if (lane >= 0) follow.replayRelease(lane);
      }
      frameIndex++;
    }
  }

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

  public function recordJudgment(strumTime:Float, noteData:Int, hitDiff:Float, rating:String, isSustain:Bool):Void
  {
    // 简化版回放只录输入帧；保留接口以兼容 source-nf 的调用方式。
  }

  public function savePlayRecord(stateRecord:StateRecord):Void
  {
    if (!isRecording) return;
    ReplaySave.savePlayRecord(frameData, stateRecord);
  }
}

/**
 * 回放的磁盘读写与列表查询（对应 source-nf 的 `Replay.ReplaySave` + `ReplayRect` 静态部分）。
 *
 * 本项目没有 `EncryptUtil`，所以 `.rsd` 直接存明文 JSON（字段结构与 source-nf 一致），
 * 同时照旧写一份人类可读的 `.txt` 元数据。
 */
class ReplaySave
{
  public static var loadedStateRecord:Null<StateRecord> = null;

  /**
   * 回放根目录基准（前端游戏根目录）。
   * Psych 模式会 chdir 到 `Psych/`，相对路径 `replays/...` 必须按前端根目录解析，
   * 否则录制 / 播放会读写到 `Psych/replays` 导致前端回放列表看不到。
   */
  public static var baseDir:String = '';

  public static function resolvePath(path:Null<String>):Null<String>
  {
    if (path == null || path.length == 0) return path;
    if (baseDir == null || baseDir.length == 0) return path;
    final first:Int = StringTools.fastCodeAt(path, 0);
    final isDrive:Bool = ((first >= 'A'.code && first <= 'Z'.code) || (first >= 'a'.code && first <= 'z'.code))
      && path.length > 1 && StringTools.fastCodeAt(path, 1) == ':'.code;
    if (isDrive || first == '/'.code || first == '\\'.code) return path;
    return baseDir + '/' + path;
  }

  @:nullSafety(Off)
  public static function loadPlayRecord():Array<FrameSave>
  {
    if (Replay.preparedPath == null || Replay.preparedPath.length == 0) return [];

    #if sys
    try
    {
      final resolvedPath:String = resolvePath(Replay.preparedPath);
      if (!FileSystem.exists(resolvedPath)) return [];
      final content:String = File.getContent(resolvedPath);
      final json:Dynamic = Json.parse(content);

      loadedStateRecord = json.stateRecord != null ? parseStateRecord(json.stateRecord) : null;
      final frames:Array<Dynamic> = json.frameRecord != null ? cast json.frameRecord : [];
      final out:Array<FrameSave> = [];
      for (f in frames)
      {
        if (f == null) continue;
        out.push({
          time: toFloat(f.time, 0),
          songSpeed: toFloat(f.songSpeed, 1.0),
          playbackRate: toFloat(f.playbackRate, 1.0),
          pressKey: toStringArray(f.pressKey),
          releaseKey: toStringArray(f.releaseKey)
        });
      }
      return out;
    }
    catch (e:Dynamic)
    {
      trace('[ReplaySave] 读取回放失败: $e');
      return [];
    }
    #else
    return [];
    #end
  }

  static function toFloat(value:Dynamic, def:Float):Float
  {
    if (value == null) return def;
    final f:Float = value + 0.0;
    return Math.isNaN(f) ? def : f;
  }

  static function toInt(value:Dynamic, def:Int):Int
  {
    if (value == null) return def;
    return Std.int(value + 0.0);
  }

  static function toBool(value:Dynamic, def:Bool):Bool
  {
    if (value == null) return def;
    return value == true;
  }

  static function toStr(value:Dynamic, def:String):String
  {
    if (value == null) return def;
    return Std.string(value);
  }

  /** 把 JSON 解析出来的松散对象转成类型安全的 StateRecord（避免 hxcpp 的 Dynamic 强转问题）。 */
  static function parseStateRecord(raw:Dynamic):StateRecord
  {
    return {
      songId: toStr(raw.songId, ''),
      songName: toStr(raw.songName, ''),
      difficulty: toStr(raw.difficulty, 'normal'),
      variation: toStr(raw.variation, 'default'),
      playDate: toStr(raw.playDate, ''),
      modDir: toStr(raw.modDir, 'originFunkin'),
      songLength: toFloat(raw.songLength, 0),
      songSpeed: toFloat(raw.songSpeed, 1.0),
      playbackRate: toFloat(raw.playbackRate, 1.0),
      healthGain: toFloat(raw.healthGain, 1.0),
      healthLoss: toFloat(raw.healthLoss, 1.0),
      cpuControlled: toBool(raw.cpuControlled, false),
      practiceMode: toBool(raw.practiceMode, false),
      instakillOnMiss: toBool(raw.instakillOnMiss, false),
      playOpponent: toBool(raw.playOpponent, false),
      flipChart: toBool(raw.flipChart, false),
      songScore: toInt(raw.songScore, 0),
      ratingPercent: toFloat(raw.ratingPercent, 0),
      ratingFC: toStr(raw.ratingFC, 'N/A'),
      songHits: toInt(raw.songHits, 0),
      highestCombo: toInt(raw.highestCombo, 0),
      songMisses: toInt(raw.songMisses, 0),
      hitMapTime: [],
      hitMapMs: [],
      replayVersion: toInt(raw.replayVersion, 1),
      sickCount: toInt(raw.sickCount, 0),
      goodCount: toInt(raw.goodCount, 0),
      badCount: toInt(raw.badCount, 0),
      shitCount: toInt(raw.shitCount, 0),
      mania: toInt(raw.mania, 4),
      safeFrames: toFloat(raw.safeFrames, 10),
      ratingOffset: toInt(raw.ratingOffset, 0),
      noteOffset: toInt(raw.noteOffset, 0),
      botPlay: toBool(raw.botPlay, false),
      gameplaySettingsJson: toStr(raw.gameplaySettingsJson, '')
    };
  }

  static function toStringArray(value:Dynamic):Array<String>
  {
    final out:Array<String> = [];
    if (value == null) return out;
    if (Std.isOfType(value, Array))
    {
      for (v in cast(value, Array<Dynamic>))
      {
        if (v != null) out.push(Std.string(v));
      }
    }
    return out;
  }

  public static function savePlayRecord(frameData:Array<FrameSave>, stateRecord:StateRecord):Void
  {
    #if sys
    try
    {
      final replaysRoot:String = resolvePath('replays/');
      if (!FileSystem.exists(replaysRoot)) FileSystem.createDirectory(replaysRoot);

      final modDir:String = (stateRecord.modDir != null && stateRecord.modDir.length > 0) ? stateRecord.modDir : 'originFunkin';
      final songDir:String = formatSongPath(stateRecord.songId.length > 0 ? stateRecord.songId : stateRecord.songName);
      final diffDir:String = (stateRecord.difficulty != null && stateRecord.difficulty.length > 0) ? stateRecord.difficulty.toUpperCase() : 'NORMAL';

      var folder:String = replaysRoot;
      folder = ensureFolder(folder + modDir + '/');
      folder = ensureFolder(folder + songDir + '/');
      folder = ensureFolder(folder + diffDir + '/');

      final playDate:String = stateRecord.playDate != null && stateRecord.playDate.length > 0 ? stateRecord.playDate : Date.now().toString();
      stateRecord.playDate = playDate;

      var fileName:String = playDate + '.rsd';
      fileName = StringTools.replace(fileName, ' ', '-');
      fileName = StringTools.replace(fileName, ':', '.');
      fileName = StringTools.replace(fileName, '/', '');
      fileName = StringTools.replace(fileName, '\\', '');

      final path:String = folder + fileName;

      final json:String = Json.stringify({
        stateRecord: stateRecord,
        frameRecord: frameData
      });
      File.saveContent(path, json);

      // 人类可读的配套 txt（与 source-nf 的目录结构保持一致）。
      final txt:String = 'Song Name: ${stateRecord.songName}\n'
        + 'Difficulty: ${stateRecord.difficulty}\n'
        + 'Song Length: ${stateRecord.songLength}\n'
        + 'Date: ${stateRecord.playDate}\n'
        + 'Song Speed: ${stateRecord.songSpeed}\n'
        + 'Playback Rate: ${stateRecord.playbackRate}\n'
        + 'Score: ${stateRecord.songScore}\n'
        + 'Rating: ${stateRecord.ratingPercent} (${stateRecord.ratingFC})\n'
        + 'Hits: ${stateRecord.songHits}\n'
        + 'Highest Combo: ${stateRecord.highestCombo}\n'
        + 'Misses: ${stateRecord.songMisses}\n'
        + 'Replay Version: ${stateRecord.replayVersion}\n'
        + 'Sick Count: ${stateRecord.sickCount}\n'
        + 'Good Count: ${stateRecord.goodCount}\n'
        + 'Bad Count: ${stateRecord.badCount}\n'
        + 'Shit Count: ${stateRecord.shitCount}\n'
        + 'Bot Play: ${stateRecord.botPlay}\n';

      File.saveContent(StringTools.replace(path, '.rsd', '.txt'), txt);
    }
    catch (e:Dynamic)
    {
      trace('[ReplaySave] 保存回放失败: $e');
    }
    #end
  }

  static function ensureFolder(path:String):String
  {
    #if sys
    if (!FileSystem.exists(path)) FileSystem.createDirectory(path);
    #end
    return path;
  }

  public static function formatSongPath(name:String):String
  {
    if (name == null) return 'unknown';
    var out:String = StringTools.trim(name).toLowerCase();
    out = StringTools.replace(out, ' ', '-');
    return out.length > 0 ? out : 'unknown';
  }

  public static function loadStateRecord(rsdPath:String):Null<StateRecord>
  {
    #if sys
    try
    {
      final resolved:String = resolvePath(rsdPath);
      if (!FileSystem.exists(resolved)) return null;
      final json:Dynamic = Json.parse(File.getContent(resolved));
      if (json.stateRecord == null) return null;
      return parseStateRecord(json.stateRecord);
    }
    catch (e:Dynamic)
    {
      trace('[ReplaySave] 读取 StateRecord 失败: $e');
    }
    #end
    return null;
  }

  /**
   * 列出某首歌某难度的全部回放。
   * 优先查当前 mod 目录，再查其它 mod（对应 source-nf 的 `loadReplayData`）。
   */
  public static function loadReplayData(songName:String, difficulty:String, ?modFolder:Null<String>):Array<ReplayData>
  {
    final data:Array<ReplayData> = [];
    #if sys
    try
    {
      final replaysRoot:String = resolvePath('replays/');
      if (!FileSystem.exists(replaysRoot) || !FileSystem.isDirectory(replaysRoot)) return data;

      final songPath:String = formatSongPath(songName);
      final diffFolder:String = difficulty != null && difficulty.length > 0 ? difficulty.toUpperCase() : '';
      if (songPath.length == 0 || diffFolder.length == 0) return data;

      final modDirs:Array<String> = [];
      for (mod in FileSystem.readDirectory(replaysRoot))
      {
        if (FileSystem.isDirectory(replaysRoot + mod)) modDirs.push(mod);
      }

      final currentMod:String = (modFolder == null || modFolder.length == 0) ? 'originFunkin' : modFolder;
      final sortedMods:Array<String> = [currentMod];
      for (mod in modDirs)
      {
        if (mod != currentMod && !sortedMods.contains(mod)) sortedMods.push(mod);
      }

      final seen:Map<String, Bool> = new Map();
      for (modDir in sortedMods)
      {
        final searchDir:String = replaysRoot + '$modDir/$songPath/$diffFolder/';
        if (!FileSystem.exists(searchDir) || !FileSystem.isDirectory(searchDir)) continue;

        for (file in FileSystem.readDirectory(searchDir))
        {
          if (!StringTools.endsWith(file, '.rsd')) continue;
          if (seen.exists(file)) continue;
          seen.set(file, true);

          final rsdPath:String = searchDir + file;
          final record:Null<StateRecord> = loadStateRecord(rsdPath);
          if (record == null) continue;

          data.push({
            songName: record.songName != null ? record.songName : songName,
            difficulty: record.difficulty != null ? record.difficulty : difficulty,
            playDate: record.playDate != null ? record.playDate : '',
            songScore: record.songScore,
            ratingPercent: record.ratingPercent,
            ratingFC: record.ratingFC != null ? record.ratingFC : 'N/A',
            songHits: record.songHits,
            highestCombo: record.highestCombo,
            songMisses: record.songMisses,
            rsdPath: rsdPath,
            replayVersion: record.replayVersion,
            sickCount: record.sickCount,
            goodCount: record.goodCount,
            badCount: record.badCount,
            shitCount: record.shitCount,
            botPlay: record.botPlay
          });
        }
      }
    }
    catch (e:Dynamic)
    {
      trace('[ReplaySave] 扫描回放失败: $e');
    }
    #end
    return data;
  }

  public static function sortReplays(data:Array<ReplayData>, mode:ReplaySortMode):Array<ReplayData>
  {
    ArraySort.sort(data, function(a:ReplayData, b:ReplayData):Int
    {
      return switch (mode)
      {
        case DATE_DESC:
          Reflect.compare(b.playDate, a.playDate);
        case DATE_ASC:
          Reflect.compare(a.playDate, b.playDate);
        case SCORE_DESC:
          Reflect.compare(b.songScore, a.songScore);
        case SCORE_ASC:
          Reflect.compare(a.songScore, b.songScore);
        case ACC_DESC:
          Reflect.compare(b.ratingPercent, a.ratingPercent);
        case ACC_ASC:
          Reflect.compare(a.ratingPercent, b.ratingPercent);
        case COMBO_DESC:
          Reflect.compare(b.highestCombo, a.highestCombo);
        case COMBO_ASC:
          Reflect.compare(a.highestCombo, b.highestCombo);
      }
    });
    return data;
  }

  public static function gradeFor(percent:Float):String
  {
    final p:Float = percent * 100;
    if (p >= 100) return 'SS';
    if (p >= 95) return 'S';
    if (p >= 90) return 'A';
    if (p >= 80) return 'B';
    if (p >= 70) return 'C';
    return 'D';
  }

  public static function gradeColor(grade:String):Int
  {
    return switch (grade)
    {
      case 'SS': 0xFFFFBB33;
      case 'S': 0xFFFFDD55;
      case 'A': 0xFF88DD44;
      case 'B': 0xFF6699FF;
      case 'C': 0xFFBB88FF;
      default: 0xFFFF6666;
    }
  }
}
