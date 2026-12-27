package funkin.system;

import funkin.save.Save;
import funkin.save.Save.SaveScoreData;

/**
 * 把 Psych Engine / Codename Engine 歌曲的结算成绩同步到 source 前端存档与选歌界面。
 *
 * 兼容两种进歌方式：
 * 1. 从前端 Freeplay / Story 进入（`enterSong` 已记录前端 Song.id / 难度 / 变体）；
 * 2. 直接进入 Psych / CNE Source 菜单，用它们自己的选歌/周目开歌（此时没有任何前端参数，
 *    需要按原生曲名 / 谱面目录反查前端 `SongRegistry` 的 id，否则前端永远看不到成绩）。
 */
class ScoreSync
{
  public static function syncPsych(game:states.PlayState):Void
  {
    if (game == null) return;
    if (states.PlayState.chartingMode || game.practiceMode || game.cpuControlled) return;

    final preferredId:Null<String> = PsychSourceRuntime.currentSongId;
    var nativeName:Null<String> = null;
    try
    {
      if (backend.Song.loadedSongName != null && backend.Song.loadedSongName.length > 0)
        nativeName = backend.Song.loadedSongName;
      else if (states.PlayState.SONG != null && states.PlayState.SONG.song != null)
        nativeName = states.PlayState.SONG.song;
    }
    catch (e:Dynamic) {}

    final songId:Null<String> = resolveFrontendSongId(preferredId, nativeName);
    if (songId == null) return;

    final preferredMatched:Bool = preferredId != null && preferredId == songId;

    var difficulty:String = null;
    try
    {
      difficulty = backend.Difficulty.getString(null, false);
    }
    catch (e:Dynamic) {}
    if (difficulty == null || difficulty.length == 0)
      difficulty = preferredMatched ? PsychSourceRuntime.currentDifficulty : null;
    difficulty = pickDifficulty(difficulty);

    var variation:String = null;
    if (preferredMatched && PsychSourceRuntime.currentVariation != null)
      variation = PsychSourceRuntime.currentVariation;
    variation = pickVariation(variation);

    var sick:Int = 0;
    var good:Int = 0;
    var bad:Int = 0;
    var shit:Int = 0;

    if (game.ratingsData != null)
    {
      for (rating in game.ratingsData)
      {
        if (rating == null || rating.name == null) continue;
        switch (rating.name.toLowerCase())
        {
          case 'sick': sick += rating.hits;
          case 'good': good += rating.hits;
          case 'bad': bad += rating.hits;
          case 'shit': shit += rating.hits;
          default:
        }
      }
      // Custom rating sets that do not use the vanilla names still map by descending severity.
      if (sick + good + bad + shit == 0 && game.ratingsData.length >= 4)
      {
        sick = game.ratingsData[0] != null ? game.ratingsData[0].hits : 0;
        good = game.ratingsData[1] != null ? game.ratingsData[1].hits : 0;
        bad = game.ratingsData[2] != null ? game.ratingsData[2].hits : 0;
        shit = game.ratingsData[3] != null ? game.ratingsData[3].hits : 0;
      }
    }

    final missed:Int = game.songMisses;
    final hits:Int = sick + good + bad + shit;
    final totalNotes:Int = Std.int(Math.max(1, hits + missed));
    final maxCombo:Int = Std.int(Math.max(game.maxCombo, game.combo));
    submit(songId, difficulty, variation, game.songScore, sick, good, bad, shit, missed, game.combo,
      maxCombo, hits, totalNotes);
  }

  public static function syncCne(game:codename.funkin.game.PlayState):Void
  {
    if (game == null || !game.validScore) return;

    final preferredId:Null<String> = CneRuntime.currentSourceSongId;
    final cneSong = codename.funkin.game.PlayState.SONG;
    final nativeName:Null<String> = (cneSong != null && cneSong.meta != null && cneSong.meta.name != null && cneSong.meta.name.length > 0)
      ? cneSong.meta.name : null;

    final songId:Null<String> = resolveFrontendSongId(preferredId, nativeName);
    if (songId == null) return;

    final preferredMatched:Bool = preferredId != null && preferredId == songId;

    var difficulty:String = codename.funkin.game.PlayState.difficulty;
    if (difficulty == null || difficulty.length == 0)
      difficulty = preferredMatched ? CneRuntime.currentSourceDifficulty : null;
    difficulty = pickDifficulty(difficulty);

    var variation:String = codename.funkin.game.PlayState.variation;
    if (variation == null || variation.length == 0)
      variation = preferredMatched ? CneRuntime.currentSourceVariation : null;
    variation = pickVariation(variation);

    var sick:Int = 0;
    var good:Int = 0;
    var bad:Int = 0;
    var shit:Int = 0;
    if (game.hits != null)
    {
      sick = (game.hits.get('sick') ?? 0) + (game.hits.get('marvelous') ?? 0) + (game.hits.get('perfect') ?? 0);
      good = game.hits.get('good') ?? 0;
      bad = game.hits.get('bad') ?? 0;
      shit = game.hits.get('shit') ?? 0;
    }

    final missed:Int = game.misses;
    final hits:Int = sick + good + bad + shit;
    final totalNotes:Int = Std.int(Math.max(1, hits + missed));
    final maxCombo:Int = Std.int(Math.max(game.maxCombo, game.combo));
    submit(songId, difficulty, variation, game.songScore, sick, good, bad, shit, missed, game.combo,
      maxCombo, hits, totalNotes);
  }

  public static function submit(songId:String, difficulty:String, variation:String, score:Int, sick:Int, good:Int, bad:Int, shit:Int, missed:Int, combo:Int,
      maxCombo:Int, totalNotesHit:Int, totalNotes:Int):Void
  {
    if (songId == null || songId.length == 0) return;

    final diff:String = pickDifficulty(difficulty);
    final varName:String = pickVariation(variation);
    final key:String = (varName.length > 0 && varName != 'default' && varName != 'erect') ? '${diff}-${varName}' : diff;

    final data:SaveScoreData = {
      score: score,
      tallies: {
        sick: sick,
        good: good,
        bad: bad,
        shit: shit,
        missed: missed,
        combo: combo,
        maxCombo: maxCombo,
        totalNotesHit: totalNotesHit,
        totalNotes: totalNotes
      }
    };

    Save.instance.applySongRank(songId, key, data);
    try Save.instance.flush() catch (e:Dynamic) {}
    trace('[ScoreSync] $songId/$key score=$score sick=$sick good=$good bad=$bad shit=$shit missed=$missed');
  }

  // ========================================================================
  // 原生歌曲 → 前端 SongRegistry id 的反查
  // ========================================================================

  /**
   * 前端进歌时 `preferredId` 就是权威的前端 Song.id；但直接走 Psych / CNE 源码菜单时
   * `preferredId` 为空，需要按原生曲名 / 谱面目录匹配 `PsychModHandler.psychSongs`。
   * 若 `preferredId` 与原生曲名明显不是同一首歌（残留的旧 id），也会回退到反查。
   */
  public static function resolveFrontendSongId(preferredId:Null<String>, nativeName:Null<String>):Null<String>
  {
    final hasNative:Bool = nativeName != null && nativeName.length > 0;
    final targetKeys:Array<String> = hasNative ? nameKeys(nativeName) : [];

    if (preferredId != null && preferredId.length > 0)
    {
      if (!hasNative) return preferredId;

      final entry = funkin.modding.PsychModHandler.psychSongs.get(preferredId);
      if (entry == null) return preferredId; // 前端其它格式歌曲，直接信任前端 id
      if (entryMatches(preferredId, entry, targetKeys)) return preferredId;
      // 否则视为残留的旧 id，继续按原生曲名反查。
    }

    if (!hasNative) return null;

    try
    {
      final songs = funkin.modding.PsychModHandler.psychSongs;
      if (songs != null)
      {
        for (id => entry in songs)
        {
          if (entry != null && entryMatches(id, entry, targetKeys)) return id;
        }
      }
    }
    catch (e:Dynamic) {}

    try
    {
      final ids = funkin.data.song.SongRegistry.instance.listEntryIds();
      for (id in ids)
      {
        if (targetKeys.contains(canonicalName(id))) return id;
      }
    }
    catch (e:Dynamic) {}

    // 兜底：没有对应前端歌曲时仍用原生 slug 记一份，至少数据不会丢。
    return targetKeys.length > 0 ? targetKeys[0] : null;
  }

  static function entryMatches(id:String, entry:funkin.modding.PsychModHandler.PsychSong, targetKeys:Array<String>):Bool
  {
    if (targetKeys.length == 0) return false;
    if (targetKeys.contains(canonicalName(id))) return true;
    if (entry == null) return false;
    if (entry.name != null && targetKeys.contains(canonicalName(entry.name))) return true;

    // 谱面所在歌曲文件夹（Psych: data/<song>/...；Codename: songs/<song>/charts/...）
    if (entry.chartPath != null && entry.chartPath.length > 0)
    {
      try
      {
        var dir:String = haxe.io.Path.directory(entry.chartPath);
        if (canonicalName(haxe.io.Path.withoutDirectory(dir)) == 'charts')
          dir = haxe.io.Path.directory(dir);
        final folderName:String = haxe.io.Path.withoutDirectory(dir);
        if (targetKeys.contains(canonicalName(folderName))) return true;
      }
      catch (e:Dynamic) {}
    }

    // Codename 的真实目录名（可能带 `-chart` 后缀，slug 与显示名不同）
    try
    {
      final folder:Null<String> = funkin.modding.CodenameModHandler.songFolder(entry.modFolder, entry.name);
      if (folder != null && targetKeys.contains(canonicalName(folder))) return true;
    }
    catch (e:Dynamic) {}

    return false;
  }

  /** 「原生曲名 / 文件夹名」可能出现的几种规范化形式（去大小写、符号、常见后缀）。 */
  static function nameKeys(raw:String):Array<String>
  {
    final keys:Array<String> = [];
    if (raw == null || raw.length == 0) return keys;
    final n:String = normalizeName(raw);
    if (n.length > 0) keys.push(n);
    final c:String = canonicalName(raw);
    if (c.length > 0 && !keys.contains(c)) keys.push(c);
    return keys;
  }

  static function normalizeName(value:String):String
  {
    if (value == null) return '';
    final lowered:String = StringTools.trim(value).toLowerCase();
    final buffer:StringBuf = new StringBuf();
    var lastDash:Bool = false;
    for (i in 0...lowered.length)
    {
      final code:Int = StringTools.fastCodeAt(lowered, i);
      final isDigit:Bool = code >= '0'.code && code <= '9'.code;
      final isLower:Bool = code >= 'a'.code && code <= 'z'.code;
      if (isDigit || isLower)
      {
        buffer.addChar(code);
        lastDash = false;
      }
      else if (!lastDash && buffer.length > 0)
      {
        buffer.addChar('-'.code);
        lastDash = true;
      }
    }
    var result:String = buffer.toString();
    while (result.length > 0 && result.charCodeAt(result.length - 1) == '-'.code)
      result = result.substr(0, result.length - 1);
    return result;
  }

  static function canonicalName(value:String):String
  {
    var n:String = normalizeName(value);
    for (suffix in ['-chart', '-song', '-inst'])
    {
      if (n.length > suffix.length && n.endsWith(suffix))
      {
        n = n.substr(0, n.length - suffix.length);
        break;
      }
    }
    return n;
  }

  static function pickDifficulty(value:Null<String>):String
  {
    if (value == null) return 'normal';
    final s:String = StringTools.trim(value).toLowerCase();
    return s.length > 0 ? s : 'normal';
  }

  static function pickVariation(value:Null<String>):String
  {
    if (value == null) return 'default';
    final s:String = StringTools.trim(value).toLowerCase();
    return s.length > 0 ? s : 'default';
  }
}
