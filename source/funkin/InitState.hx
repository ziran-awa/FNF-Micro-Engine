package funkin;

import flixel.addons.transition.FlxTransitionableState;
import flixel.addons.transition.FlxTransitionSprite.GraphicTransTileDiamond;
import flixel.addons.transition.TransitionData;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.graphics.FlxGraphic;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.system.debug.log.LogStyle;
import flixel.util.FlxColor;
import funkin.data.song.SongRegistry;
import funkin.play.event.SongEventHelper;
import funkin.modding.module.ModuleHandler;
import funkin.play.PlayStatePlaylist;
import funkin.ui.debug.charting.ChartEditorState;
import funkin.ui.debug.stageeditor.StageEditorState;
import funkin.ui.notifications.NotificationCenter;
import funkin.ui.title.TitleState;
import funkin.ui.transition.LoadingState;
import funkin.util.CLIUtil;
import funkin.util.CLIUtil.CLIParams;
import funkin.util.macro.MacroUtil;
import funkin.util.TrackerUtil;
import funkin.util.WindowUtil;
import funkin.modding.psych.PsychLuaManager;
import openfl.display.BitmapData;
import funkin.ui.debug.playtest.ChartPlaytestMenu;
#if FEATURE_DISCORD_RPC
import funkin.api.discord.DiscordClient;
#end

/**
 * A core class which performs initialization of the game.
 * The initialization state has several functions:
 * - Calls code to set up the game, including loading saves and parsing game data.
 * - Chooses whether to start via debug or via launching normally.
 *
 * The heavy boot work (save / mods / game data / character and module caches) runs inside
 * `FunkinPreloader`'s chunked boot sequence, which shows the VFD loading screen with real
 * progress while each step runs. What remains here is the setup that needs a live `FlxG`
 * (the preloader runs before the FlxGame exists), then the game transitions to its start
 * state (`TitleState` by default).
 */
@:nullSafety
class InitState extends FlxState
{
  /**
   * Simply states whether the "core stuff" is ready or not.
   * This is used to prevent re-initialization of specific core features.
   */
  @:noCompletion
  static var _coreInitialized:Bool = false;

  /// 转场用的菱形瓦片（`FADE` 类型下其实用不到，但 `TransitionData` 需要它占位）。
  static var _transitionTileData:Null<TransitionTileData> = null;

  /**
   * 按设置里的「转场速度」档位重建默认淡入淡出。
   *
   * 原来写死淡出 0.7s / 淡入 1.0s：淡入比不少界面的入场演出还慢，按一下键要等半秒才看得见
   * 新界面，跳转多了很闷。现在时长来自 `Preferences.transitionDuration()`，缓动也换成
   * 「淡出 quadIn 收得干脆、淡入 quadOut 落得柔和」，比 flixel 默认的线性更像"推上去"。
   *
   * `setupShit()` 只跑一次，所以 `Preferences.init()` 之后要再调一次，否则选过的档位得等
   * 下次重启才生效。
   */
  public static function applyTransitionSettings():Void
  {
    FlxTransitionableState.defaultTransIn = buildTransition(true);
    FlxTransitionableState.defaultTransOut = buildTransition(false);
  }

  static function buildTransition(fadeIn:Bool):TransitionData
  {
    var duration:Float = Preferences.transitionDuration(fadeIn);
    var data:TransitionData = new TransitionData(FADE, FlxColor.BLACK, duration, new FlxPoint(0, fadeIn ? -1 : 1), _transitionTileData,
      new FlxRect(-200, -200, FlxG.width * 1.4, FlxG.height * 1.4));
    // 淡出走 `quadIn`（越走越快，像被"吸"进黑场），淡入走 `quadOut`（先快后慢，界面稳稳落位）。
    // 这是原来就有的分工，保留；但把淡出的终点时间压短（见 `transitionDuration`），
    // 所以整体观感从"慢慢黑掉"变成"干脆收掉"。
    data.tweenOptions = {ease: fadeIn ? flixel.tweens.FlxEase.quadOut : flixel.tweens.FlxEase.quadIn};
    return data;
  }

  /**
   * Perform a bunch of game setup, then start the game.
   */
  public override function create():Void
  {
    // Setup a bunch of important Flixel stuff.
    setupShit();

    // Load player options from save data.
    // Flixel has already loaded the save data, so we can just use it.
    Preferences.init();

    // 启动时异步查一次 GitHub Releases（source-nf 的 `InitState` 版本检查同款时机）。
    // 不阻塞启动：结果回来后在标题页 / 主菜单弹提示；仓库没配置时这里什么都不做。
    funkin.util.UpdateChecker.start();

    // 存档就绪后重算转场时长（`setupShit()` 里那次读不到存档，只能拿默认档位）。
    applyTransitionSettings();

    // 存档里的界面主题（暗/亮）在这里才真正可读：`Main.initHaxeUI()` 里存档还没加载，
    // 那次只能退回暗色。这里再应用一次，之后的界面（主菜单/设置/Mod 菜单）都会用对的配色。
    funkin.ui.flat.FlatUI.applyThemePreference();

    // Load controls from save data.
    PlayerSettings.init();

    // Psych Engine global scripts stay loaded for the whole session.
    // `publishGlobals` reads FlxG, so they can only load now that FlxG is live
    // (the preloader boot phase runs before the FlxGame exists).
    PsychLuaManager.loadGlobals();

    // Temporary probe: show which global Lua scripts end up loaded for a song.
    funkin.modding.PsychGlobalScopeProbe.run();

    // Temporary probe: check that `setProperty` reaches a `makeGraphic` sprite.
    funkin.modding.PsychSetPropertyProbe.run();

    // Module callbacks hook `FlxG.signals`, so they also need a live FlxG.
    ModuleHandler.buildModuleCallbacks();

    funkin.input.Cursor.hide();

    // Pre-populate the flixel asset cache with the graphics/sounds needed at all times.
    funkin.FunkinMemory.initialCache();

    // And free whatever the state we just left was holding, on every later state switch.
    // Without this the caches only ever grew: a song's stage art, its character atlases and its
    // decoded ogg stayed in RAM until the process died.
    funkin.FunkinMemory.installStateSwitchPurge();

    // Attach the global toast layer to the stage now that `FlxG` is live, so anything posted
    // during boot (mod load errors, announcements) has somewhere to go.
    NotificationCenter.init();

    // 全局「确认 / 返回」虚拟按键：手机上没有键盘，只认键盘确认的界面（例如主菜单「更多」
    // 侧边栏的快捷键）会彻底点不动。这里挂在 `postStateSwitch` 上，所以它对**每一个** State
    // 生效，包括 HaxeUI 写的设置页（那不是 MusicBeatState，注入在基类里会漏掉）。
    funkin.mobile.ui.VirtualNavBar.install();

    // 全局自定义虚拟按键（scope='global' 的那部分）：除 PlayState 外的每个界面由
    // `VirtualCustomButtons` 渲染，「仅游戏内」的仍由 FunkinHitbox 负责。
    funkin.mobile.ui.VirtualCustomButtons.install();

    // 移动端触摸 → HaxeUI 鼠标事件桥：`haxeui-flixel` 后端只监听 openfl 的 MouseEvent，
    // 而部分平台不会把单指触摸模拟成鼠标事件，结果「设置」这类纯 HaxeUI 页面整页点不动。
    #if mobile
    funkin.mobile.input.TouchMouseBridge.install();
    #end

    startGame();
  }

  /**
   * Setup a bunch of important Flixel stuff.
   */
  function setupShit():Void
  {    if (!_coreInitialized)
    {
      //
      // GAME SETUP
      //

      // Setup window events (like callbacks for onWindowClose) and fullscreen keybind setup
      WindowUtil.initWindowEvents();

      #if FEATURE_DEBUG_TRACY
      funkin.util.WindowUtil.initTracy();
      #end

      #if FEATURE_HAPTICS
      // Setup Haptic feedback
      extension.haptics.Haptic.initialize();
      #end

      #if FEATURE_MOBILE_IAR
      // Setup In-App reviews
      funkin.mobile.util.InAppReviewUtil.init();
      #end

      #if FEATURE_MOBILE_WEBVIEW
      // Setup WebView
      funkin.mobile.util.WebViewUtil.init();
      #end

      #if android
      // Setup Callback util.
      funkin.external.android.CallbackUtil.init();
      #end

      #if ios
      // Setup Audio session
      funkin.external.apple.AudioSession.initialize();
      #end

      #if mobile
      // Setup Mobile FNFC launcher.
      funkin.mobile.util.FNFCProvider.init();
      #end

      SongEventHelper.generateEaseGraphsBitmaps();

      // This ain't a pixel art game! (most of the time)
      FlxSprite.defaultAntialiasing = true;

      // Disable default keybinds for volume (we manually control volume in MusicBeatState with custom binds)
      FlxG.sound.volumeUpKeys = [];
      FlxG.sound.volumeDownKeys = [];
      FlxG.sound.muteKeys = [];

      // A small jumpstart to the soundtray, it usually sets itself to inactive (somewhere...)
      // but that makes our soundtray not show up on init if we have the game muted.
      // We set it to active so it at least calls it's update function once (see FlxGame.onEnterFrame(), it's called there)
      // and also see FunkinSoundTray.update() to see what we do and how we check if we are muted or not
      #if !mobile
      FlxG.game.soundTray.active = true;
      #end

      // Set the game to a lower frame rate while it is in the background.
      FlxG.game.focusLostFramerate = 30;

      // Persist controls inputs between states.
      // Without this, the game would release your keybinds when you switch states,
      // and then act like you released and re-pressed them the frame after.
      FlxG.inputs.resetOnStateSwitch = false;

      // Makes Flixel use frame times instead of locked movements per frame for things like tweens
      FlxG.fixedTimestep = false;

      setupFlixelDebug();

      //
      // FLIXEL TRANSITIONS
      //

      // Diamond Transition
      var diamond:FlxGraphic = FlxGraphic.fromClass(GraphicTransTileDiamond);
      diamond.persist = true;
      diamond.destroyOnNoUse = false;

      // NOTE: tileData is ignored if TransitionData.type is FADE instead of TILES.
      _transitionTileData = {asset: diamond, width: 32, height: 32};

      applyTransitionSettings();

      FlxG.signals.gameResized.add(function(width:Int, height:Int)
      {
        applyTransitionSettings();
      });

      // SDL for some reason enables VSync on focus lost/gained in Android
      // Since we don't really need VSync on Android we're gonna forcefully disable it on these signals for now
      // This is fixed on SDL3 from what I've heared but that doodoo isn't working poperly for Android
      #if android
      FlxG.signals.focusLost.add(function()
      {
        WindowUtil.setVSyncMode(lime.ui.WindowVSyncMode.OFF);
      });
      FlxG.signals.focusGained.add(function()
      {
        WindowUtil.setVSyncMode(lime.ui.WindowVSyncMode.OFF);
      });
      #end

      //
      // DISCORD API SETUP
      //
      #if FEATURE_DISCORD_RPC
      DiscordClient.instance.init();

      lime.app.Application.current.onExit.add(function(exitCode)
      {
        DiscordClient.instance.shutdown();
      });
      #end

      #if FEATURE_LOST_FOCUS_VOLUME
      FlxG.signals.focusLost.add(onLostFocus);
      FlxG.signals.focusGained.add(onGainFocus);
      #end
      //
      // ANDROID SETUP
      //
      #if android
      FlxG.android.preventDefaultKeys = [flixel.input.android.FlxAndroidKey.BACK];
      #end

      //
      // FLIXEL PLUGINS
      //
      // Plugins provide a useful interface for globally active Flixel objects,
      // that receive update events regardless of the current state.
      // TODO: Move scripted Module behavior to a Flixel plugin.
      #if FEATURE_DEBUG_FUNCTIONS
      funkin.util.plugins.MemoryGCPlugin.initialize();
      #end
      #if FEATURE_SCREENSHOTS
      funkin.util.plugins.ScreenshotPlugin.initialize();
      #end
      funkin.util.plugins.EvacuateDebugPlugin.initialize();
      funkin.util.plugins.ForceCrashPlugin.initialize();
      funkin.util.plugins.ReloadAssetsDebugPlugin.initialize();
      #if !mobile
      funkin.util.plugins.VolumePlugin.initialize();
      #end
      funkin.util.plugins.WatchPlugin.initialize();
      #if mobile
      funkin.util.plugins.TouchPointerPlugin.initialize();
      funkin.mobile.input.ControlsHandler.initInputTrackers();
      #end

      _coreInitialized = true;
    }
  }

  #if FEATURE_LOST_FOCUS_VOLUME
  @:noCompletion var _lastFocusVolume:Null<Float>;

  function onLostFocus():Void
  {
    if (FlxG.sound.muted || FlxG.sound.volume == 0 || FlxG.autoPause) return;
    _lastFocusVolume = FlxG.sound.volume;
    FlxG.sound.volume *= Constants.LOST_FOCUS_VOLUME_MULTIPLIER;
  }
  #end

  function onGainFocus():Void
  {
    #if !mobile
    if (Preferences.unlockedFramerate)
    {
      FlxG.updateFramerate = 0;
      FlxG.drawFramerate = 0;
    }
    else
    {
      FlxG.updateFramerate = Preferences.framerate;
      FlxG.drawFramerate = Preferences.independentRender ? Preferences.drawFramerate : Preferences.framerate;
    }
    #end

    #if FEATURE_LOST_FOCUS_VOLUME
    if (FlxG.sound.muted || FlxG.autoPause) return;
    if (_lastFocusVolume != null) FlxG.sound.volume = _lastFocusVolume;
    #end
  }

  /**
   * Start the game.
   *
   * By default, moves to the `TitleState`.
   * But based on compile defines, the game can start immediately on a specific song,
   * or immediately in a specific debug menu.
   */
  function startGame():Void
  {
    // Don't play transition in when entering the title state.
    FlxTransitionableState.skipNextTransIn = true;

    #if SONG
    // -DSONG=bopeebo
    startSong(defineSong(), defineDifficulty());
    #elseif LEVEL
    // -DLEVEL=week1 -DDIFFICULTY=hard
    startLevel(defineLevel(), defineDifficulty());
    #elseif FREEPLAY
    // -DFREEPLAY
    FlxG.switchState(() -> new funkin.ui.freeplay.FreeplayState());
    #elseif DIALOGUE
    // -DDIALOGUE
    FlxG.switchState(() -> new funkin.ui.debug.dialogue.ConversationDebugState());
    #elseif ANIMATE
    // -DANIMATE
    FlxG.switchState(() -> new funkin.ui.debug.anim.FlxAnimateTest());
    #elseif WAVEFORM
    // -DWAVEFORM
    FlxG.switchState(() -> new funkin.ui.debug.WaveformTestState());
    #elseif CHARTING
    // -DCHARTING
    FlxG.switchState(() -> new funkin.ui.debug.charting.ChartEditorState());
    #elseif STAGING
    // -DSTAGING
    FlxG.switchState(() -> new funkin.ui.debug.stageeditor.StageEditorState());
    #elseif STAGEBUILD
    // -DSTAGEBUILD
    FlxG.switchState(() -> new funkin.ui.debug.stage.StageBuilderState());
    #elseif RESULTS
    // -DRESULTS
    FlxG.switchState(() -> new funkin.play.ResultState({
      storyMode: true,
      title: "Cum Song Erect by Kawai Sprite",
      songId: "cum",
      characterId: "pico",
      difficultyId: "hard",
      isNewHighscore: true,
      scoreData: {
        score: 1_234_567,
        tallies: {
          sick: 130,
          good: 60,
          bad: 69,
          shit: 69,
          missed: 69,
          combo: 69,
          maxCombo: 69,
          totalNotesHit: 140,
          totalNotes: 240
        }
        // 2400 total notes = 7% = LOSS
        // 275 total notes = 69% = NICE
        // 240 total notes = 79% = GOOD
        // 230 total notes = 82% = GREAT
        // 210 total notes = 91% = EXCELLENT
        // 190 total notes = PERFECT
      },
    }));
    #elseif ANIMDEBUG
    // -DANIMDEBUG
    FlxG.switchState(() -> new funkin.ui.debug.anim.DebugBoundingState());
    #elseif LATENCY
    // -DLATENCY
    FlxG.switchState(() -> new funkin.LatencyState());
    #else
    startGameNormally();
    #end
  }

  /**
   * Start the game by moving to the title state and play the game as normal.
   */
  function startGameNormally():Void
  {
    var params:CLIParams = CLIUtil.processArgs();

    // ===== 临时调试（用完删除）：--options-test 直接进设置界面并 dump UI 树 =====
    #if sys
    if (Sys.args().indexOf('--options-test') != -1)
    {
      funkin.ui.options.OptionsState.prepareMobileEntry();
      FlxG.switchState(() -> new funkin.ui.options.OptionsState());
      return;
    }
    #end

    if (params.chart.shouldLoadChart)
    {
      #if FEATURE_CHART_EDITOR
      FlxG.switchState(() -> new ChartEditorState({
        fnfcTargetPath: params.chart.chartPath,
      }));
      #else
      FlxG.switchState(() -> new TitleState());
      #end
    }
    else if (params.stage.shouldLoadStage)
    {
      #if FEATURE_STAGE_EDITOR
      FlxG.switchState(() -> new StageEditorState({
        fnfsTargetPath: params.stage.stagePath,
      }));
      #else
      FlxG.switchState(() -> new TitleState());
      #end
    }
    else if (params.song.shouldLoadSong && params.song.songPath != null)
    {
      #if sys
      FlxG.switchState(() -> new ChartPlaytestMenu(params.song.songPath));
      #else
      FlxG.switchState(() -> new TitleState());
      #end
    }
    else
    {
      // FlxG.sound.cache(Paths.music('freakyMenu/freakyMenu'));
      #if mobile
      funkin.mobile.util.FNFCProvider.onFNFCOpen.add(function(fnfcFile:String)
      {
        flixel.tweens.FlxTween.globalManager.clear();
        flixel.util.FlxTimer.globalManager.clear();
        @:nullSafety(Off)
        if (FlxG.sound.music != null)
        {
          FlxG.sound.music.destroy();
          FlxG.sound.music = null;
        }

        FlxG.switchState(() -> new ChartPlaytestMenu(fnfcFile));
      });

      final fnfcFile = funkin.mobile.util.FNFCProvider.queryFNFC();
      if (fnfcFile != null)
      {
        trace('launching FNFC from $fnfcFile');
        FlxG.switchState(() -> new ChartPlaytestMenu(fnfcFile));
      }
      else
      {
        FlxG.switchState(() -> new TitleState());
      }
      #else
      FlxG.switchState(() -> new TitleState());
      #end
    }
  }

  /**
   * Start the game by directly loading into a specific song.
   * @param songId
   * @param difficultyId
   */
  function startSong(songId:String, difficultyId:String = 'normal'):Void
  {
    var songData:Null<funkin.play.song.Song> = funkin.data.song.SongRegistry.instance.fetchEntry(songId, {variation: Constants.DEFAULT_VARIATION});

    if (songData == null)
    {
      startGameNormally();
      return;
    }

    // TODO: Rework loading behavior so we don't have to do this.
    switch (songId)
    {
      case 'tutorial' | 'bopeebo' | 'fresh' | 'dadbattle':
        Paths.setCurrentLevel('week1');
        PlayStatePlaylist.campaignId = 'week1';
      case 'spookeez' | 'south' | 'monster':
        Paths.setCurrentLevel('week2');
        PlayStatePlaylist.campaignId = 'week2';
      case 'pico' | 'philly-nice' | 'blammed':
        Paths.setCurrentLevel('week3');
        PlayStatePlaylist.campaignId = 'week3';
      case 'high' | 'satin-panties' | 'milf':
        Paths.setCurrentLevel('week4');
        PlayStatePlaylist.campaignId = 'week4';
      case 'cocoa' | 'eggnog' | 'winter-horrorland':
        Paths.setCurrentLevel('week5');
        PlayStatePlaylist.campaignId = 'week5';
      case 'senpai' | 'roses' | 'thorns':
        Paths.setCurrentLevel('week6');
        PlayStatePlaylist.campaignId = 'week6';
      case 'ugh' | 'guns' | 'stress':
        Paths.setCurrentLevel('week7');
        PlayStatePlaylist.campaignId = 'week7';
      case 'darnell' | 'lit-up' | '2hot' | 'blazin':
        Paths.setCurrentLevel('weekend1');
        PlayStatePlaylist.campaignId = 'weekend1';
    }

    @:nullSafety(Off) // Cannot unify?
    LoadingState.loadPlayState({
      targetSong: songData,
      targetDifficulty: difficultyId,
    });
  }

  /**
   * Start the game by directly loading into a specific story mode level.
   * @param levelId
   * @param difficultyId
   */
  function startLevel(levelId:String, difficultyId:String = 'normal'):Void
  {
    var currentLevel:Null<funkin.ui.story.Level> = funkin.data.story.level.LevelRegistry.instance.fetchEntry(levelId);

    if (currentLevel == null)
    {
      startGameNormally();
      return;
    }

    // TODO: Rework loading behavior so we don't have to do this.
    Paths.setCurrentLevel(levelId);
    PlayStatePlaylist.campaignId = levelId;

    PlayStatePlaylist.playlistSongIds = currentLevel.getSongs();
    PlayStatePlaylist.isStoryMode = true;
    PlayStatePlaylist.campaignScore = 0;

    var targetSongId:Null<String> = PlayStatePlaylist.playlistSongIds.shift();

    var targetSong:Null<funkin.play.song.Song> = null;

    if (targetSongId != null) targetSong = SongRegistry.instance.fetchEntry(targetSongId, {variation: Constants.DEFAULT_VARIATION});

    if (targetSongId == null)
    {
      startGameNormally();
      return;
    }

    @:nullSafety(Off)
    LoadingState.loadPlayState({
      targetSong: targetSong,
      targetDifficulty: difficultyId,
    });
  }

  @:nullSafety(Off) // Meh, remove when flixel.system.debug.log.LogStyle is null safe
  function setupFlixelDebug():Void
  {
    //
    // FLIXEL DEBUG SETUP
    //
    #if (FEATURE_DEBUG_FUNCTIONS && !FLX_NO_DEBUG)
    trace('Initializing Flixel debugger...');

    #if !debug
    // Make errors less annoying on release builds.
    LogStyle.ERROR.openConsole = false;
    LogStyle.ERROR.errorSound = null;
    #end

    // Make errors and warnings less annoying.
    LogStyle.WARNING.openConsole = false;
    LogStyle.WARNING.errorSound = null;

    // Disable using ~ to open the console (we use that for the Editor menu)
    FlxG.debugger.toggleKeys = [F2];
    TrackerUtil.initTrackers();

    // Adds a red button to the debugger.
    // This pauses the game AND the music! This ensures the Conductor stops.
    FlxG.debugger.addButton(CENTER, new BitmapData(20, 20, true, 0xFFCC2233), function()
    {
      if (FlxG.vcr.paused)
      {
        FlxG.vcr.resume();

        for (snd in FlxG.sound.list)
        {
          snd.resume();
        }

        FlxG.sound.music.resume();
      }
      else
      {
        FlxG.vcr.pause();

        for (snd in FlxG.sound.list)
        {
          snd.pause();
        }

        FlxG.sound.music.pause();
      }
    });

    // Adds a blue button to the debugger.
    // This skips forward in the song.
    FlxG.debugger.addButton(CENTER, new BitmapData(20, 20, true, 0xFF2222CC), function()
    {
      FlxG.game.debugger.vcr.onStep();

      for (snd in FlxG.sound.list)
      {
        snd.pause();
        snd.time += FlxG.elapsed * 1000;
      }

      FlxG.sound.music.pause();
      FlxG.sound.music.time += FlxG.elapsed * 1000;
    });

    // Adds an additional Close Debugger button.
    // This big obnoxious white button is for MOBILE, so that you can press it
    // easily with your finger when debug bullshit pops up during testing lol!
    #if mobile
    FlxG.debugger.addButton(LEFT, new BitmapData(200, 200), function()
    {
      FlxG.debugger.visible = false;

      // Make errors and warnings less annoying.
      // Forcing this always since I have never been happy to have the debugger to pop up
      LogStyle.ERROR.openConsole = false;
      LogStyle.ERROR.errorSound = null;
      LogStyle.WARNING.openConsole = false;
      LogStyle.WARNING.errorSound = null;
    });
    #end // mobile big butotn crap
    #end
  }

  function defineSong():Null<String>
  {
    return MacroUtil.getDefine('SONG');
  }

  function defineLevel():Null<String>
  {
    return MacroUtil.getDefine('LEVEL');
  }

  function defineDifficulty():Null<String>
  {
    return MacroUtil.getDefine('DIFFICULTY');
  }
}
