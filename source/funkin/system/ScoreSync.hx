package funkin.system;

import funkin.save.Save;
import funkin.save.Save.SaveScoreData;

/**
 * Writes Psych Engine / Codename Engine song results into the source save's highscore data.
 */
class ScoreSync
{
  public static function syncPsych(game:states.PlayState):Void
  {
    if (game == null) return;
    if (states.PlayState.chartingMode || game.practiceMode || game.cpuControlled) return;

    final songId:Null<String> = PsychSourceRuntime.currentSongId;
    if (songId == null || songId.length == 0) return;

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
    submit(songId, PsychSourceRuntime.currentDifficulty, PsychSourceRuntime.currentVariation, game.songScore, sick, good, bad, shit, missed, game.combo,
      maxCombo, hits, totalNotes);
  }

  public static function syncCne(game:codename.funkin.game.PlayState):Void
  {
    if (game == null || !game.validScore) return;

    var songId:Null<String> = CneRuntime.currentSourceSongId;
    final cneSong = codename.funkin.game.PlayState.SONG;
    if ((songId == null || songId.length == 0) && cneSong != null && cneSong.meta != null) songId = cneSong.meta.name;
    if (songId == null || songId.length == 0) return;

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
    submit(songId, CneRuntime.currentSourceDifficulty, CneRuntime.currentSourceVariation, game.songScore, sick, good, bad, shit, missed, game.combo,
      maxCombo, hits, totalNotes);
  }

  public static function submit(songId:String, difficulty:String, variation:String, score:Int, sick:Int, good:Int, bad:Int, shit:Int, missed:Int, combo:Int,
      maxCombo:Int, totalNotesHit:Int, totalNotes:Int):Void
  {
    if (songId == null || songId.length == 0) return;

    final diff:String = (difficulty != null && difficulty.length > 0) ? difficulty.toLowerCase() : 'normal';
    final varName:String = variation != null ? variation : 'default';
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
    trace('[ScoreSync] $songId/$key score=$score sick=$sick good=$good bad=$bad shit=$shit missed=$missed');
  }
}
