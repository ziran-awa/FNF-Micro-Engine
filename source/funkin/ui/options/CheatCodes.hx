package funkin.ui.options;

import funkin.data.song.SongRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.play.scoring.Scoring;
import funkin.play.song.Song;
import funkin.play.song.Song.SongDifficulty;
import funkin.save.Save;
import funkin.save.Save.SaveLevelScoreEntry;
import funkin.save.Save.SaveScoreData;
import funkin.save.Save.SaveSongScoreEntry;
import funkin.ui.story.Level;
import funkin.util.Constants;

/**
 * The text codes accepted by the "???" box in the settings screen.
 *
 * These are cheats, so they write real save data rather than keeping a runtime flag: the player
 * expects unlocked weeks to stay unlocked and perfect ranks to survive a restart. Every write
 * goes through the batched `Save` methods, because a per-entry flush would rewrite the whole save
 * file a few hundred times.
 */
class CheatCodes
{
  /**
   * Unlock every week: `allweek`.
   */
  public static inline final ALL_WEEK:String = 'allweek';

  /**
   * Give every song a perfect score: `allperfect`.
   */
  public static inline final ALL_PERFECT:String = 'allperfect';

  /**
   * Note count used when a chart cannot be loaded.
   *
   * Only the ratio `sick / totalNotes` is visible (a perfect score is `sick == totalNotes`), so a
   * reasonable stand-in keeps the saved data self-consistent instead of leaving zeros behind.
   */
  static inline final ASSUMED_NOTE_COUNT:Int = 750;

  /**
   * The difficulties `Save.hasBeatenLevel()` checks when it is called without a list.
   *
   * A Psych week may ship only `nightmare`, but the mod that gates content on it still calls
   * `hasBeatenLevel('ItsWeek')` — with the stock list. Writing those keys as well is what makes
   * such a week read as cleared.
   */
  static final STOCK_DIFFICULTIES:Array<String> = ['easy', 'normal', 'hard'];

  /**
   * Mark every week as cleared.
   *
   * This fork has no "weeks unlocked" field in the save file; a week unlocks by being beaten, and
   * a mod's `Level` subclass decides that with `Save.instance.hasBeatenLevel()` (see e.g. the
   * QT mod's `QTWeek`, which only lists its second song after the first is cleared). A level
   * counts as beaten as soon as it has a score above zero on a difficulty, so writing a clear for
   * every week and difficulty is the same key the game itself turns.
   *
   * Difficulties which already have a score are left untouched, so a real clear is never
   * overwritten by the placeholder.
   *
   * @return A message describing what was written.
   */
  public static function unlockAllWeeks():String
  {
    var levelIds:Array<String> = [];
    try
    {
      levelIds = LevelRegistry.instance.listAllLevelIds();
    }
    catch (e:Dynamic)
    {
      trace('[CheatCodes] Could not list the weeks: $e');
      return '读取周列表失败，请查看日志。';
    }

    var entries:Array<SaveLevelScoreEntry> = [];
    var clearedLevels:Int = 0;

    for (levelId in levelIds)
    {
      var level:Null<Level> = null;
      try
      {
        level = LevelRegistry.instance.fetchEntry(levelId);
      }
      catch (e:Dynamic)
      {
        trace('[CheatCodes] Could not read week "$levelId": $e');
        continue;
      }

      if (level == null) continue;

      // The week's own difficulties first, then the stock names `hasBeatenLevel()` looks for.
      var difficulties:Array<String> = [];
      try
      {
        for (difficulty in level.getDifficulties())
        {
          if (difficulty != null && !difficulties.contains(difficulty)) difficulties.push(difficulty);
        }
      }
      catch (e:Dynamic)
      {
        trace('[CheatCodes] Could not read the difficulties of week "$levelId": $e');
      }

      if (difficulties.length == 0) difficulties.push(Constants.DEFAULT_DIFFICULTY);

      for (stockDifficulty in STOCK_DIFFICULTIES)
      {
        if (!difficulties.contains(stockDifficulty)) difficulties.push(stockDifficulty);
      }

      var wroteSomething:Bool = false;
      for (difficulty in difficulties)
      {
        var existing:Null<SaveScoreData> = Save.instance.getLevelScore(levelId, difficulty);
        if (existing != null && existing.score > 0) continue;

        entries.push({
          levelId: levelId,
          difficultyId: difficulty,
          score: perfectScore(ASSUMED_NOTE_COUNT)
        });
        wroteSomething = true;
      }

      if (wroteSomething) clearedLevels++;
    }

    var written:Int = 0;
    try
    {
      written = Save.instance.setLevelScores(entries);
    }
    catch (e:Dynamic)
    {
      trace('[CheatCodes] Could not write the week scores: $e');
      return '写入存档失败，请查看日志。';
    }

    trace('[CheatCodes] Unlocked $clearedLevels week(s) by writing $written score record(s).');

    if (clearedLevels == 0) return '所有周目都已经通关过了。';
    return '已解锁 $clearedLevels 个周目（写入 $written 条记录），回到故事模式即可查看。';
  }

  /**
   * Start a job which gives every song a perfect score.
   *
   * Chart parsing is what makes a perfect clear look real (the note count decides the score), so
   * the work is spread over frames instead of freezing the settings screen.
   *
   * @return The job to tick from `update()`.
   */
  public static function createAllPerfectJob():AllPerfectJob
  {
    return new AllPerfectJob();
  }

  /**
   * Build a score record which the game grades as a perfect (gold) clear.
   *
   * @param noteCount How many notes the chart has.
   */
  public static function perfectScore(noteCount:Int):SaveScoreData
  {
    var notes:Int = noteCount > 0 ? noteCount : ASSUMED_NOTE_COUNT;

    return {
      score: notes * Scoring.PBOT1_MAX_SCORE,
      tallies: {
        sick: notes,
        good: 0,
        bad: 0,
        shit: 0,
        missed: 0,
        // A perfect clear never drops the combo.
        combo: notes,
        maxCombo: notes,
        totalNotesHit: notes,
        totalNotes: notes
      }
    };
  }
}

/**
 * Gives every song in the registry a perfect score, a chunk at a time.
 *
 * Usage: call `step()` once per frame until `done` is `true`.
 */
class AllPerfectJob
{
  /**
   * Whether every song has been processed and the save file written.
   */
  public var done(default, null):Bool = false;

  /**
   * A message describing the result. Only meaningful once `done` is `true`.
   */
  public var summary(default, null):String = '';

  /**
   * Progress line to show while the job runs.
   */
  public var progress(get, never):String;

  function get_progress():String
  {
    return '正在处理 ${index}/${songIds.length} 首歌曲…';
  }

  var songIds:Array<String> = [];
  var index:Int = 0;
  var entries:Array<SaveSongScoreEntry> = [];
  var failedSongs:Int = 0;

  public function new()
  {
    try
    {
      songIds = SongRegistry.instance.listEntryIds();
    }
    catch (e:Dynamic)
    {
      trace('[CheatCodes] Could not list the songs: $e');
      songIds = [];
    }
  }

  /**
   * Process songs until the time budget runs out, then write everything on the last call.
   *
   * @param budgetSeconds Roughly how long to spend before returning, so the game keeps rendering.
   */
  public function step(budgetSeconds:Float = 0.012):Void
  {
    if (done) return;

    var startedAt:Float = haxe.Timer.stamp();

    while (index < songIds.length)
    {
      readSong(songIds[index]);
      index++;

      if (haxe.Timer.stamp() - startedAt >= budgetSeconds) return;
    }

    finish();
  }

  function readSong(songId:String):Void
  {
    var song:Null<Song> = null;
    try
    {
      song = SongRegistry.instance.fetchEntry(songId);
    }
    catch (e:Dynamic)
    {
      trace('[CheatCodes] Could not read song "$songId": $e');
      failedSongs++;
      return;
    }

    if (song == null)
    {
      failedSongs++;
      return;
    }

    // The note count only exists once the chart is parsed. Mods which ship no readable chart keep
    // `notes == null`, in which case the placeholder count is used.
    //
    // Whether the charts were already in memory matters: charts loaded by someone else must not
    // be thrown away afterwards (a Psych Engine song's charts are *never* reloaded by
    // `cacheCharts()`, so clearing those would leave the song with no notes to play).
    var hadCharts:Bool = hasLoadedCharts(song);

    try
    {
      song.cacheCharts();
    }
    catch (e:Dynamic)
    {
      trace('[CheatCodes] Could not load the charts of "$songId": $e');
    }

    for (variation in song.variations)
    {
      var difficulties:Array<String> = [];
      try
      {
        // `showHidden` as well: charts unlocked by clearing the song should be marked too.
        difficulties = song.listDifficulties(variation, null, true, true);
      }
      catch (e:Dynamic)
      {
        trace('[CheatCodes] Could not read the difficulties of "$songId" ($variation): $e');
        continue;
      }

      for (difficulty in difficulties)
      {
        if (difficulty == null) continue;

        var notes:Int = 0;
        try
        {
          var chart:Null<SongDifficulty> = song.getDifficulty(difficulty, variation);
          if (chart?.notes != null) notes = chart.notes.length;
        }
        catch (e:Dynamic)
        {
          trace('[CheatCodes] Could not read the note count of "$songId" ($difficulty/$variation): $e');
        }

        entries.push({
          songId: songId,
          key: scoreKey(difficulty, variation),
          score: CheatCodes.perfectScore(notes)
        });
      }
    }

    // Only release the charts this job loaded itself; anything that was already in memory
    // belongs to somebody else.
    if (!hadCharts)
    {
      try
      {
        song.clearCharts();
      }
      catch (e:Dynamic)
      {
      }
    }
  }

  /**
   * Whether any of the song's charts are already parsed.
   */
  static function hasLoadedCharts(song:Song):Bool
  {
    for (variation in song.variations)
    {
      var difficulties:Array<String> = [];
      try
      {
        difficulties = song.listDifficulties(variation, null, true, true);
      }
      catch (e:Dynamic)
      {
        continue;
      }

      for (difficulty in difficulties)
      {
        if (song.getDifficulty(difficulty, variation)?.notes != null) return true;
      }
    }

    return false;
  }

  /**
   * The map key `Save.getSongScore()` uses for a difficulty in a variation.
   *
   * `default` and `erect` variations are stored without a suffix; everything else as
   * `difficulty-variation`.
   */
  static function scoreKey(difficulty:String, variation:String):String
  {
    if (variation == null || variation.length == 0) return difficulty;
    if (variation == Constants.DEFAULT_VARIATION || variation == 'erect') return difficulty;
    return '${difficulty}-${variation}';
  }

  function finish():Void
  {
    var written:Int = 0;
    try
    {
      written = Save.instance.setSongScores(entries);
    }
    catch (e:Dynamic)
    {
      trace('[CheatCodes] Could not write the song scores: $e');
      done = true;
      summary = '写入存档失败，请查看日志。';
      return;
    }

    done = true;
    summary = '已把 $written 条成绩设为 PERFECT（共 ${songIds.length} 首歌曲）';
    if (failedSongs > 0) summary += '，$failedSongs 首读取失败';

    trace('[CheatCodes] Wrote $written perfect score(s) for ${songIds.length} song(s), $failedSongs failed.');
  }
}
