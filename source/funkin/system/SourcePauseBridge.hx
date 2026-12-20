package funkin.system;

import flixel.FlxCamera;
import flixel.FlxG;
import funkin.play.PauseSubState;

/**
 * Opens the source pause menu over Psych Engine / Codename Engine PlayStates.
 * The pause UI itself stays funkin.play.PauseSubState; game specific actions are wired through
 * PauseSubState.externalHost.
 */
class SourcePauseBridge
{
  public static function openPsych(game:states.PlayState):Void
  {
    if (game == null) return;

    PauseSubState.externalHost = {
      getSongName: function():String
      {
        final song = states.PlayState.SONG;
        return (song != null && song.song != null && song.song.length > 0) ? song.song : '';
      },
      getSongArtist: function():String return '',
      getSongCharter: function():String return '',
      getDifficulty: function():String
      {
        final diff:Null<String> = PsychSourceRuntime.currentDifficulty;
        if (diff != null && diff.length > 0) return diff;
        return backend.Difficulty.getString();
      },
      getDeaths: function():Int return states.PlayState.deathCounter,
      getIsPractice: function():Bool return game.practiceMode,
      getIsBotPlay: function():Bool return game.cpuControlled,
      getEngineLabel: function():String return 'Psych Engine',
      onResume: function():Void {},
      onRestart: function():Void
      {
        game.paused = true;
        if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;
        if (game.vocals != null) game.vocals.volume = 0;
        backend.MusicBeatState.resetState();
      },
      onQuit: function():Void
      {
        states.PlayState.deathCounter = 0;
        states.PlayState.seenCutscene = false;
        game.canResync = false;
        backend.Mods.loadTopMod();
        PsychSourceRuntime.exitToFrontend();
        states.PlayState.changedDifficulty = false;
        states.PlayState.chartingMode = false;
        FlxG.camera.followLerp = 0;
      },
      onOpened: null,
      onDestroyed: null
    };

    final pause = new PauseSubState();
    pause.camera = game.camOther;
    game.openSubState(pause);
  }

  public static function openCnE(game:codename.funkin.game.PlayState):Void
  {
    if (game == null) return;

    var disabler:Null<codename.funkin.backend.utils.FunkinParentDisabler> = null;
    var pauseCam:Null<FlxCamera> = null;

    PauseSubState.externalHost = {
      getSongName: function():String
      {
        final song = codename.funkin.game.PlayState.SONG;
        if (song != null && song.meta != null)
        {
          if (song.meta.displayName != null && song.meta.displayName.length > 0) return song.meta.displayName;
          if (song.meta.name != null) return song.meta.name;
        }
        return '';
      },
      getSongArtist: function():String
      {
        final song = codename.funkin.game.PlayState.SONG;
        if (song != null && song.meta != null && song.meta.customValues != null)
        {
          final artist:Dynamic = Reflect.field(song.meta.customValues, 'artist');
          if (artist != null) return Std.string(artist);
        }
        return '';
      },
      getSongCharter: function():String
      {
        final song = codename.funkin.game.PlayState.SONG;
        if (song != null && song.meta != null && song.meta.customValues != null)
        {
          final charter:Dynamic = Reflect.field(song.meta.customValues, 'charter');
          if (charter != null) return Std.string(charter);
        }
        return '';
      },
      getDifficulty: function():String
      {
        final diff:Null<String> = codename.funkin.game.PlayState.difficulty;
        return diff != null ? diff : '';
      },
      getDeaths: function():Int return codename.funkin.game.PlayState.deathCounter,
      getIsPractice: function():Bool return false,
      getIsBotPlay: function():Bool return false,
      getEngineLabel: function():String return 'Codename Engine',
      onResume: function():Void {},
      onRestart: function():Void
      {
        if (disabler != null) disabler.reset();
        game.registerSmoothTransition();
        FlxG.resetState();
      },
      onQuit: function():Void
      {
        if (codename.funkin.editors.charter.Charter.instance != null)
          codename.funkin.editors.charter.Charter.instance.__clearStatics();
        codename.funkin.backend.utils.CoolUtil.playMenuSong();
        CneRuntime.exitToFrontend();
      },
      onOpened: function(state:PauseSubState):Void
      {
        // Match CNE's own PauseSubState order: disable the game first, then create a fresh camera.
        disabler = new codename.funkin.backend.utils.FunkinParentDisabler();
        state.add(disabler);

        pauseCam = new FlxCamera();
        pauseCam.bgColor = 0;
        FlxG.cameras.add(pauseCam, false);
        state.camera = pauseCam;
      },
      onDestroyed: function():Void
      {
        if (pauseCam != null && FlxG.cameras.list.contains(pauseCam)) FlxG.cameras.remove(pauseCam, true);
      }
    };

    final pause = new PauseSubState();
    game.openSubState(pause);
  }
}
