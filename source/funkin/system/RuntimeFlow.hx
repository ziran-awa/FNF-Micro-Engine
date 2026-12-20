package funkin.system;

import flixel.FlxG;
import funkin.data.song.SongRegistry;
import funkin.play.PlayState.PlayStateParams;
import funkin.play.PlayStatePlaylist;
import funkin.save.Save;
import funkin.ui.transition.LoadingState;
import funkin.util.Constants;

/**
 * Psych / Codename 源码模式与 source 周目流程之间的桥接。
 *
 * 周选择、曲目列表仍由 source 前端读取；进入周目歌曲后，由运行时在每首歌结束后
 * 推进 `PlayStatePlaylist`，最后一首播放完毕后回到 source 的 StoryMenu。
 */
class RuntimeFlow
{
	public static inline function isStoryMode():Bool
	{
		return PlayStatePlaylist.isStoryMode;
	}

	/**
	 * 在 Psych/CNE PlayState 的结算阶段调用。
	 * 返回 true 表示已经接管后续流程（下一首或返回 StoryMenu）。
	 */
	public static function afterRuntimeSongEnded(songScore:Int, accuracy:Float, validScore:Bool):Bool
	{
		if (!PlayStatePlaylist.isStoryMode) return false;

		PlayStatePlaylist.campaignScore += Std.int(songScore);
		final nextSongId:Null<String> = PlayStatePlaylist.playlistSongIds.length > 0 ? PlayStatePlaylist.playlistSongIds.shift() : null;

		// 先恢复 source 前端环境，LoadingState 样式转场使用 source 资源。
		final mode:String = EngineMode.currentMode();
		if (mode == EngineMode.MODE_PSYCH_SOURCE)
			PsychSourceRuntime.restoreFrontend();
		else if (mode == EngineMode.MODE_CODENAME)
			CneRuntime.restoreFrontend();

		if (nextSongId == null)
		{
			saveWeekScore(validScore);
			LoadingState.transition(function()
			{
				PlayStatePlaylist.reset();
				FlxG.switchState(new funkin.ui.story.StoryMenuState());
			});
			return true;
		}

		final nextSong = SongRegistry.instance.fetchEntry(nextSongId, {variation: Constants.DEFAULT_VARIATION});
		if (nextSong == null)
		{
			saveWeekScore(validScore);
			LoadingState.transition(function()
			{
				PlayStatePlaylist.reset();
				FlxG.switchState(new funkin.ui.story.StoryMenuState());
			});
			return true;
		}

		final difficulty:String = PlayStatePlaylist.campaignDifficulty;
		final variation:String = nextSong.getFirstValidVariation(difficulty);
		final params:PlayStateParams = {
			targetSong: nextSong,
			targetDifficulty: difficulty,
			targetVariation: variation
		};

		LoadingState.transition(function()
		{
			if (mode == EngineMode.MODE_CODENAME)
			{
				CneRuntime.enterSong(params);
			}
			else if (mode == EngineMode.MODE_PSYCH_SOURCE)
			{
				if (!PsychSourceRuntime.enterSong(params))
				{
					PsychSourceRuntime.restoreFrontend();
					PlayStatePlaylist.reset();
					FlxG.switchState(new funkin.ui.story.StoryMenuState());
				}
			}
			else
			{
				PlayStatePlaylist.reset();
				FlxG.switchState(new funkin.ui.story.StoryMenuState());
			}
		});
		return true;
	}

	static function saveWeekScore(validScore:Bool):Void
	{
		if (!validScore || PlayStatePlaylist.campaignId == null) return;

		final data:SaveScoreData = {
			score: PlayStatePlaylist.campaignScore,
			tallies: {
				sick: 0,
				good: 0,
				bad: 0,
				shit: 0,
				missed: 0,
				combo: 0,
				maxCombo: 0,
				totalNotesHit: 0,
				totalNotes: 0
			}
		};

		if (Save.instance.isLevelHighScore(PlayStatePlaylist.campaignId, PlayStatePlaylist.campaignDifficulty, data))
			Save.instance.setLevelScore(PlayStatePlaylist.campaignId, PlayStatePlaylist.campaignDifficulty, data);
	}
}
