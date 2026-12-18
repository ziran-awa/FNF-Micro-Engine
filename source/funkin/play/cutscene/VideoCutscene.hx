package funkin.play.cutscene;

import flixel.FlxSprite;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxSignal;
import funkin.play.PlayState;
#if html5
import funkin.graphics.video.FlxVideo;
#end
#if hxvlc
import funkin.graphics.video.FunkinVideoSprite;
#end

/**
 * Assumes you are in the PlayState.
 */
class VideoCutscene
{
  #if hxvlc
  @:noCompletion
  static final DEFAULT_LANGUAGE:String = 'English';
  #end

  static var blackScreen:FlxSprite;

  static var cutsceneType:CutsceneType;

  /**
   * Whether the current video restarts when it reaches the end (Psych `startVideo(..., shouldLoop)`).
   */
  static var loopVideo:Bool = false;

  /**
   * Whether playback starts paused, for a video created with `playOnLoad = false`.
   */
  static var startPaused:Bool = false;

  #if html5
  static var vid:FlxVideo;
  #end

  #if hxvlc
  static var vid:FunkinVideoSprite;
  #end

  /**
   * Called when the video is started.
   */
  public static final onVideoStarted:FlxSignal = new FlxSignal();

  /**
   * Called if the video is paused.
   */
  public static final onVideoPaused:FlxSignal = new FlxSignal();

  /**
   * Called if the video is resumed.
   */
  public static final onVideoResumed:FlxSignal = new FlxSignal();

  /**
   * Called if the video is restarted. onVideoStarted is not called.
   */
  public static final onVideoRestarted:FlxSignal = new FlxSignal();

  /**
   * Called when the video is ended or skipped.
   */
  public static final onVideoEnded:FlxSignal = new FlxSignal();

  /**
   * Play a video cutscene.
   * TODO: Currently this is hardcoded to start the countdown after the video is done.
   * @param path The path to the video file. Use Paths.file(path) to get the correct path.
   * @param cutseneType The type of cutscene to play, determines what the game does after. Defaults to `CutsceneType.STARTING`.
   */
  public static function play(filePath:String, ?cutsceneType:CutsceneType = STARTING):Void
  {
    #if FEATURE_VIDEO_PLAYBACK
    if (!openfl.Assets.exists(filePath))
    {
      // Display a popup.
      funkin.util.WindowUtil.showError('视频播放失败', '找不到视频文件：${filePath}');
      trace('Video file does not exist: ${filePath}');

      return;
    }
    #end

    beginPlayback(filePath, cutsceneType, false);
  }

  /**
   * Play a video that is a real file on disk rather than an OpenFL library asset.
   *
   * Psych Engine mods ship cutscenes loose under `videos/<name>.mp4` in the mod folder, so the
   * `Assets.exists()` guard in {@link play} must be skipped - hxvlc opens the path directly.
   *
   * @param filePath Absolute filesystem path to the video.
   * @param cutsceneType What to do when it finishes (start the countdown, end the song, nothing).
   * @param shouldLoop Restart the video instead of finishing when the end is reached.
   * @param playOnLoad Start playing immediately. When `false` the video loads paused on frame 0.
   */
  public static function playFilePath(filePath:String, cutsceneType:CutsceneType, shouldLoop:Bool = false, playOnLoad:Bool = true):Void
  {
    beginPlayback(filePath, cutsceneType, shouldLoop, !playOnLoad);
  }

  static function beginPlayback(filePath:String, cutsceneType:CutsceneType, shouldLoop:Bool, startPaused:Bool = false):Void
  {
    if (PlayState.instance == null) return;

    // Psych drops any video still playing before starting the next one; without this a second
    // startVideo() would leak the old hxvlc player and stack a second black screen.
    if (isPlaying()) destroyVideo();

    var isMidSong:Bool = cutsceneType == MIDSONG;

    // Intro/outro videos replace the whole screen (black cover + hidden HUD, song paused). A
    // mid-song video is just an overlay: the stage, HUD and input keep running behind it, exactly
    // like Psych's `VideoSprite.new(name, isWaiting=true)` which adds no cover.
    if (!isMidSong)
    {
      PlayState.instance.isInCutscene = true;
      PlayState.instance.camHUD.visible = false;

      blackScreen = new FlxSprite(-200, -200).makeGraphic(FlxG.width * 2, FlxG.height * 2, FlxColor.BLACK);
      blackScreen.scrollFactor.set(0, 0);
      // Psych pins intro/outro videos and their black cover to `camOther` (source-p PlayState
      // startVideo), so script-driven `cameraFade('camOther', ...)` transitions cover them too.
      blackScreen.cameras = [PlayState.instance.camOther];
      PlayState.instance.add(blackScreen);
    }

    VideoCutscene.cutsceneType = cutsceneType;
    VideoCutscene.loopVideo = shouldLoop;
    VideoCutscene.startPaused = startPaused;

    #if mobile
    if (cutsceneType == ENDING)
    {
      PlayState.instance.togglePauseButton();
    }
    #end

    #if NO_FEATURE_VIDEO_PLAYBACK
    trace(" WARNING ".bold().bg_yellow() + " Video playback is not enabled. Calling video end callback instead.");
    finishVideo();
    #else
    #if html5
    playVideoHTML5(Paths.stripLibrary(filePath));
    #elseif hxvlc
    playVideoNative(filePath);
    #else
    throw "No video support for this platform!";
    #end
    #end
  }

  public static function isPlaying():Bool
  {
    #if (html5 || hxvlc)
    return vid != null;
    #else
    return false;
    #end
  }

  #if html5
  static function playVideoHTML5(filePath:String):Void
  {
    // Video displays OVER the FlxState.
    vid = new FlxVideo(filePath);

    if (vid != null)
    {
      vid.zIndex = 0;

      vid.finishCallback = finishVideo.bind(0.5);

      vid.cameras = [PlayState.instance.camOther];

      PlayState.instance.add(vid);

      PlayState.instance.refresh();

      onVideoStarted.dispatch();
    }
    else
    {
      trace('ALERT: Video is null! Could not play cutscene!');
    }
  }
  #end

  #if hxvlc
  static function playVideoNative(filePath:String):Void
  {
    // Video displays OVER the FlxState.
    vid = new FunkinVideoSprite(0, 0);

    if (vid != null)
    {
      vid.zIndex = 0;

      vid.active = false;

      // `playOnLoad=false`：现在只 load、不解码，纹理要等脚本调 play() 才建好。
      // 在那之前让它不可见，别拿空纹理去撞 GL 绘制路径（`FunkinVideoSprite.play()` 会显出来）。
      vid.visible = !startPaused;

      vid.bitmap.onFormatSetup.add(function():Void
      {
        if (vid.bitmap != null && vid.bitmap.bitmapData != null)
        {
          final scale:Float = Math.min(FlxG.width / vid.bitmap.bitmapData.width, FlxG.height / vid.bitmap.bitmapData.height);

          vid.setGraphicSize(vid.bitmap.bitmapData.width * scale, vid.bitmap.bitmapData.height * scale);
          vid.updateHitbox();
          vid.screenCenter();
        }
      });

      vid.bitmap.onEncounteredError.add(function(msg:String):Void
      {
        finishVideo(0.5);
      });

      // Psych can ask for a looping video (`startVideo(..., shouldLoop)`); restart instead of
      // finishing when the end is reached.
      vid.bitmap.onEndReached.add(function():Void
      {
        if (loopVideo && vid != null && vid.bitmap != null)
        {
          vid.bitmap.time = 0;
          vid.resume();
        }
        else
        {
          finishVideo(0.5);
        }
      });

      vid.cameras = [PlayState.instance.camOther];

      PlayState.instance.add(vid);

      PlayState.instance.refresh();

      final fileOptions:Array<String> = [];

      #if FEATURE_VIDEO_SUBTITLES
      if (Preferences.subtitles)
      {
        fileOptions.push(':sub-language=$DEFAULT_LANGUAGE');
      }
      else
      {
        fileOptions.push(':sub-language=none');
      }

      fileOptions.push(':audio-language=$DEFAULT_LANGUAGE');
      #end

      // 计时探针：日志显示歌开始的 8~10 秒尖峰与视频启动同帧，这里把 load/play 分开计时，
      // 下一份 psychlua.log 就能看出阻塞发生在哪一步。
      var videoProbeStart:Float = haxe.Timer.stamp();
      var loadOk:Bool = vid.load(filePath, fileOptions);
      var loadMs:Float = (haxe.Timer.stamp() - videoProbeStart) * 1000.0;

      if (loadOk)
      {
        var playProbeStart:Float = haxe.Timer.stamp();
        // Psych's `playOnLoad = false` only LOADS the media: source-p's `PlayState.startVideo`
        // skips `videoCutscene.play()` entirely and the script starts it later (Pibby Rescript
        // calls `callMethod('videoCutscene.play')` at step 3344). The old code called play()
        // followed immediately by pause() to "hold the first frame", which spins up libVLC's
        // decoder thread and races its pause - a native (C++) crash with NO Haxe stack and NO
        // crash-*.log, right around the first song event. Keep the player loaded but idle.
        if (!startPaused) vid.play();
        var playMs:Float = (haxe.Timer.stamp() - playProbeStart) * 1000.0;
        final playLabel:String = startPaused ? 'play deferred (playOnLoad=false)'
          : 'play ${flixel.math.FlxMath.roundDecimal(playMs, 0)}ms';
        funkin.modding.psych.PsychLuaManager.fileLog('[probe] video ${filePath.substr(filePath.lastIndexOf('/') + 1)}: '
          + 'load ${flixel.math.FlxMath.roundDecimal(loadMs, 0)}ms, $playLabel');

        onVideoStarted.dispatch();
      }
    }
    else
    {
      trace('ALERT: Video is null! Could not play cutscene!');
    }
  }
  #end

  public static function restartVideo():Void
  {
    #if html5
    if (vid != null)
    {
      vid.restartVideo();
      vid.resumeVideo();
      onVideoRestarted.dispatch();
    }
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.bitmap.time = 0;
      vid.resume();
      onVideoRestarted.dispatch();
    }
    #end
  }

  public static function pauseVideo():Void
  {
    #if html5
    if (vid != null)
    {
      vid.pauseVideo();
      onVideoPaused.dispatch();
    }
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.pause();
      onVideoPaused.dispatch();
    }
    #end
  }

  public static function hideVideo():Void
  {
    #if html5
    if (vid != null)
    {
      vid.visible = false;
      blackScreen.visible = false;
    }
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.visible = false;
      blackScreen.visible = false;
    }
    #end
  }

  public static function showVideo():Void
  {
    #if html5
    if (vid != null)
    {
      vid.visible = true;
      blackScreen.visible = false;
    }
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.visible = true;
      blackScreen.visible = false;
    }
    #end
  }

  public static function resumeVideo():Void
  {
    #if html5
    if (vid != null)
    {
      vid.resumeVideo();
      onVideoResumed.dispatch();
    }
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.resume();
      onVideoResumed.dispatch();
    }
    #end
  }

  /**
   * Finish the active video cutscene. Done when the video is finished or when the player skips the cutscene.
   * @param transitionTime The duration of the transition to the next state. Defaults to 0.5 seconds (this time is always used when cancelling the video).
   * @param finishCutscene The callback to call when the transition is finished.
   */
  public static function finishVideo(?transitionTime:Float = 0.5):Void
  {
    trace('ALERT: Finish video cutscene called!');

    var cutsceneType:CutsceneType = VideoCutscene.cutsceneType;
    loopVideo = false;
    startPaused = false;

    #if html5
    if (vid != null)
    {
      PlayState.instance.remove(vid);
    }
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.stop();
      PlayState.instance.remove(vid);
    }
    #end

    #if (html5 || hxvlc)
    vid.destroy();
    vid = null;
    #end

    PlayState.instance.camHUD.visible = true;

    if (blackScreen != null)
    {
      FlxTween.tween(blackScreen, {alpha: 0}, transitionTime, {
        ease: FlxEase.quadInOut,
        onComplete: function(twn:FlxTween)
        {
          PlayState.instance.remove(blackScreen);
          blackScreen = null;
        }
      });
    }
    FlxTween.tween(FlxG.camera, {zoom: PlayState.instance.stageZoom}, transitionTime, {
      ease: FlxEase.quadInOut,
      onComplete: function(twn:FlxTween)
      {
        onVideoEnded.dispatch();
        onCutsceneFinish(cutsceneType);
      }
    });
  }

  /**
   * The default callback used when a cutscene is finished.
   * You can specify your own callback when calling `VideoCutscene#play()`.
   */
  static function onCutsceneFinish(cutsceneType:CutsceneType):Void
  {
    switch (cutsceneType)
    {
      case CutsceneType.STARTING:
        PlayState.instance.startCountdown();
      case CutsceneType.ENDING:
        PlayState.instance.endSong(true); // true = right goddamn now
      case CutsceneType.MIDSONG:
        // Do nothing.
        // throw "Not implemented!";
    }
  }

  /**
   * Destroy the active cutscene, if any. Separate from finishVideo() so that it doesn't trigger onCutsceneFinish().
   */
  public static function destroyVideo()
  {
    #if html5
    if (vid != null) PlayState.instance.remove(vid);
    #end

    #if hxvlc
    if (vid != null)
    {
      vid.stop();
      PlayState.instance.remove(vid);
    }
    #end

    #if (html5 || hxvlc)
    if (vid != null)
    {
      vid?.destroy();
      vid = null;
    }
    #end

    if (blackScreen != null)
    {
      PlayState.instance.remove(blackScreen);
      blackScreen = null;
    }
  }

  /**
   * The video sprite currently playing (Psych's `videoCutscene` global), or `null`.
   */
  public static function currentVideoSprite():FlxSprite
  {
    #if hxvlc
    return vid;
    #elseif html5
    return vid;
    #else
    return null;
    #end
  }
}

enum CutsceneType
{
  STARTING; // The default cutscene type. Starts the countdown after the video is done.
  MIDSONG; // Does nothing.
  ENDING; // Ends the song after the video is done.
}
