package funkin.play;

import funkin.util.L10n;
import flixel.FlxState;
import funkin.ui.story.StoryMenuState;
import funkin.data.freeplay.player.PlayerRegistry;
import flixel.FlxG;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxInputText;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.audio.FunkinSound;
import funkin.data.song.SongRegistry;
import funkin.data.song.ChartEngine;
import funkin.ui.freeplay.FreeplayState;
import funkin.graphics.FunkinSprite;
import funkin.play.cutscene.VideoCutscene;
import funkin.ui.AtlasText;
import flixel.util.FlxTimer;
import funkin.ui.MusicBeatSubState;
import funkin.util.HapticUtil;
import funkin.ui.FullScreenScaleMode;
import funkin.ui.transition.stickers.StickerSubState;
import funkin.util.SwipeUtil;
import funkin.util.TouchUtil;

/**
 * Parameters for initializing the PauseSubState.
 */
typedef PauseSubStateParams =
{
  /**
   * Which mode to start in. Dictates what entries are displayed.
   */
  ?mode:PauseMode,

  /**
   * Whether the game paused because the window lost focus.
   */
  ?lostFocus:Bool
};

/**
 * Adapter allowing non-source play states (Psych / Codename) to display the source pause menu.
 * Set `PauseSubState.externalHost` before opening the state, then the menu reads metadata and
 * performs actions through this host instead of `funkin.play.PlayState.instance`.
 */
typedef PauseExternalHost =
{
  var getSongName:Void->String;
  var getSongArtist:Void->String;
  var getSongCharter:Void->String;
  var getDifficulty:Void->String;
  var getDeaths:Void->Int;
  var getIsPractice:Void->Bool;
  var getIsBotPlay:Void->Bool;
  var getEngineLabel:Void->String;
  var onResume:Void->Void;
  var onRestart:Void->Void;
  var onQuit:Void->Void;
  var ?onOpened:PauseSubState->Void;
  var ?onDestroyed:Void->Void;
}

/**
 * The menu displayed when the Play State is paused.
 */
class PauseSubState extends MusicBeatSubState
{
  // ===============
  // Constants
  // ===============

  /**
   * Pause menu entries for when the game is paused during a song.
   */
  static function pauseEntries_STANDARD():Array<PauseMenuEntry> return [{text: L10n.t('pause.ui_继续_27ca56'), callback: resume}, {
    text: L10n.t('pause.ui_重新开始_91960a'),
    callback: restartPlayState
  }, {
    text: L10n.t('pause.ui_切换难度_99ffd8'),
    callback: switchMode.bind(_, Difficulty)
  }, {
    text: L10n.t('pause.ui_启用练习模式_29f31c'),
    callback: enablePracticeMode,
    filter: () -> !(PlayState.instance?.isPracticeMode ?? false)
  }, {
    text: L10n.t('pause.ui_启用自动游玩_dc4f07'),
    callback: toggleBotplayMode,
    filter: () -> !(PlayState.instance?.isBotPlayMode ?? false)
  }, {
    text: L10n.t('pause.ui_关闭自动游玩_8b11da'),
    callback: toggleBotplayMode,
    filter: () -> (PlayState.instance?.isBotPlayMode ?? false)
  }, {text: L10n.t('pause.ui_退出到菜单_04f2ba'), callback: quitToMenu},];

  /**
   * Pause menu entries for when the game is paused in the Chart Editor preview.
   */
  static function pauseEntries_CHARTING():Array<PauseMenuEntry> return [{text: L10n.t('pause.ui_继续_27ca56'), callback: resume}, {
    text: L10n.t('pause.ui_重新开始_91960a'),
    callback: restartPlayState
  }, {text: L10n.t('pause.ui_返回到谱面编辑器_a516d0'), callback: quitToChartEditor},];

  /**
   * Pause menu entries for when the user selects "Change Difficulty".
   */
  static function pauseEntries_DIFFICULTY():Array<PauseMenuEntry> return [{
    text: L10n.t('pause.ui_返回_5f4112'),
    callback: switchMode.bind(_, Standard)
  } // Other entries are added dynamically.
  ];

  /**
   * Pause menu entries for when the game is paused during a video cutscene.
   */
  static function pauseEntries_VIDEO_CUTSCENE():Array<PauseMenuEntry> return [{text: L10n.t('pause.ui_继续_27ca56'), callback: resume}, {
    text: L10n.t('pause.ui_跳过过场动画_ade7f1'),
    callback: skipVideoCutscene
  }, {text: L10n.t('pause.ui_重新开始过场动画_c53754'), callback: restartVideoCutscene}, {text: L10n.t('pause.ui_退出到菜单_04f2ba'), callback: quitToMenu},];

  /**
   * Pause menu entries for when the game is paused during a conversation.
   */
  static function pauseEntries_CONVERSATION():Array<PauseMenuEntry> return [{text: L10n.t('pause.ui_继续_27ca56'), callback: resume}, {
    text: L10n.t('pause.ui_跳过对话_73db92'),
    callback: skipConversation
  }, {text: L10n.t('pause.ui_重新开始对话_7d9adc'), callback: restartConversation}, {text: L10n.t('pause.ui_退出到菜单_04f2ba'), callback: quitToMenu},];

  /**
   * Duration for the music to fade in when the pause menu is opened.
   */
  static final MUSIC_FADE_IN_TIME:Float = 5;

  /**
   * The final volume for the music when the pause menu is opened.
   */
  static final MUSIC_FINAL_VOLUME:Float = 0.75;

  static final CHARTER_FADE_DELAY:Float = 15.0;

  static final CHARTER_FADE_DURATION:Float = 0.75;

  /**
   * Defines which pause music to use.
   */
  public static var musicSuffix:String = '';

  /**
   * Reset the pause configuration to the default.
   */
  public static function reset():Void
  {
    musicSuffix = '';
  }

  // ===============
  // Status Variables
  // ===============

  /**
   * Disallow input until transitions are complete!
   * This prevents the pause menu from immediately closing when opened, among other things.
   */
  public var allowInput:Bool = true;

  /**
   * Pending external host consumed by the next created PauseSubState.
   */
  public static var externalHost:Null<PauseExternalHost> = null;

  var host:Null<PauseExternalHost> = null;
  var hostDestroyed:Bool = false;

  // If this is true, it means we are frame 1 of our substate.
  var justOpened:Bool = true;

  /**
   * The entries currently displayed in the pause menu.
   */
  var currentMenuEntries:Array<PauseMenuEntry>;

  /**
   * The index of `currentMenuEntries` that is currently selected.
   */
  var currentEntry:Int = 0;

  /**
   * The mode that the pause menu is currently in.
   */
  var currentMode:PauseMode;

  /**
   * Whether the game paused because the window lost focus.
   */
  var lostFocus:Bool = false;

  // ===============
  // Graphics Variables
  // ===============

  #if mobile
  /**
   * The pause button for the game, only appears in Mobile targets. Shows up breifly to finish the pause animation.
   */
  var pauseButton:FunkinSprite;

  /**
   * The pause circle for the game, only appears in Mobile targets. Shows up breifly to finish the pause animation.
   */
  var pauseCircle:FunkinSprite;
  #end

  /**
   * The semi-transparent black background that appears when the game is paused.
   */
  var background:FunkinSprite;

  /**
   * The metadata displayed in the top right.
   */
  var metadata:FlxTypedSpriteGroup<FlxText>;

  /**
   * A text object that displays the current practice mode status.
   */
  var metadataPractice:FlxText;

  /**
   * A text object that displays which chart engine the current chart is using.
   */
  var metadataEngine:FlxText;

  /**
   * A text object that displays the current death count.
   */
  var metadataDeaths:FlxText;

  /**
   * A text object which displays the current song's artist.
   * Fades to the charter after a period before fading back.
   */
  var metadataArtist:FlxText;

  /**
   * A text object that displays the current global offset.
   */
  var offsetText:FlxText;

  /**
   * A text object that displays information about the current global offset.
   */
  var offsetTextInfo:FlxText;

  /**
   * The actual text objects for the menu entries.
   */
  var menuEntryText:FlxTypedSpriteGroup<FlxText>;

  /**
   * Callback that gets called once substate gets open.
   */
  var onPause:Void->Void;

  // ===============
  // Audio Variables
  // ===============
  /** 暂停背景音乐；设置「暂停音乐」关闭时为 null（其余使用点均已判空）。 */
  var pauseMusic:Null<FunkinSound>;

  // ===============
  // Constructor
  // ===============

  public function new(?params:PauseSubStateParams, ?onPause:Void->Void)
  {
    super();
    this.currentMode = params?.mode ?? Standard;
    this.lostFocus = params?.lostFocus ?? false;
    this.onPause = onPause;
  }

  // ===============
  // Lifecycle Functions
  // ===============

  /**
   * Called when the state is first loaded.
   */
  public override function create():Void
  {
    host = externalHost;
    externalHost = null;

    if (onPause != null) onPause();

    super.create();

    if (host != null && host.onOpened != null) host.onOpened(this);

    startPauseMusic();

    if (lostFocus && Preferences.autoPause) pauseMusic?.pause();

    buildBackground();

    buildMetadata();

    #if sys
    if (host == null) buildNetChat();
    #end

    regenerateMenu();

    transitionIn();

    startCharterTimer();
  }

  /**
   * Called every frame.
   * @param elapsed The time elapsed since the last frame, in seconds.
   */
  public override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    #if sys
    if (host == null) pumpNetplayPause();
    #end

    handleInputs();
  }

  #if sys
  /** 已经排了一次「对方要求继续 → 关本界面」，避免每帧都排。 */
  var netResumeQueued:Bool = false;

  /**
   * 本界面是否经历过「联机暂停」。
   *
   * 只在见过一次 `NetSession.paused == true` 之后才允许自动恢复：
   * 万一某个暂停不是走 `PlayState.pause()`（或走得太早、`netReady` 还是 false），
   * `paused` 会一直是 false，贸然自动恢复就等于「暂停菜单自己关掉」。
   */
  var netPauseSeen:Bool = false;

  /**
   * 暂停界面里的联机泵。
   *
   * ★ 为什么必须放在这里：`PlayState.pause()` 会设 `persistentUpdate = false`，
   * 于是 `PlayState.update()` 整个不跑 —— `NetSession.update()` 也就没人调，
   * 对方发来的 `resume` 只会躺在 `NetLink` 的收包队列里。
   * 以前的表现就是「房主点了继续，客端一直卡在暂停界面」。
   *
   * 恢复动作**不能**在这里同步 `close()`：本函数运行在子状态自己的 update 栈里，
   * 立刻关闭会继续执行后面 `handleInputs()` 去摸已销毁的精灵。
   * 用 `FlxTimer.wait(0, …)` 推到下一帧，等价于「延迟一帧关闭」。
   */
  function pumpNetplayPause():Void
  {
    funkin.net.NetSession.update();

    if (netResumeQueued) return;
    if (currentMode != Standard) return; // 对话/过场暂停不参与联机同步
    if (!funkin.net.NetSession.connected) return;

    if (funkin.net.NetSession.paused)
    {
      netPauseSeen = true;
      return;
    }

    if (!netPauseSeen) return;

    netResumeQueued = true;
    final self:PauseSubState = this;
    FlxTimer.wait(0, function()
    {
      // 期间可能已经手动继续 / 被别处关掉了：只在「本界面还是当前子状态」时关。
      if (PlayState.instance == null) return;
      if (PlayState.instance.subState == self) self.close();
    });
  }

  // ---- 暂停界面里的联机聊天 ----
  //
  // 为什么不能只靠 PlayState 那个聊天栏：暂停时 `PlayState.update()` 停了，
  // 它的 `chatFocus` 逻辑根本不跑，玩家在暂停界面里没法打字。而且要一边暂停
  // 一边商量「换难度 / 重开」的话，聊天就在眼前最方便。

  /** 聊天记录（最多 {@link NET_CHAT_LINES} 行）与输入框；未联机时保持 null。 */
  var netChatLog:Null<FlxText> = null;
  var netChatInput:Null<FlxInputText> = null;
  var netChatLines:Array<String> = [];
  var netChatFocus:Bool = false;

  /** 回车刚发完：同一次按键还会被 `ACCEPT_P` 读一遍，吞掉那一帧。 */
  var netChatSwallow:Bool = false;

  /**
   * 接管 `NetSession.onChat` 之前的回调。
   *
   * ★ 必须**链式**而不是直接覆盖：`PlayState.setupNetplay()` 已经挂了自己的记录器，
   * 这里如果直接换掉，暂停界面一关那份回调就永久丢了（恢复游戏后场上聊天栏不再更新）。
   */
  var netChatPrev:Null<String->String->Void> = null;

  static inline var NET_CHAT_LINES:Int = 5;

  function buildNetChat():Void
  {
    if (!funkin.net.NetSession.connected) return;

    final w:Float = 430;
    final h:Float = 148;
    final x:Float = 14;
    final y:Float = FlxG.height - h - 14;

    final panel:FunkinSprite = new FunkinSprite(x - 8, y - 8);
    panel.makeSolidColor(Std.int(w + 16), Std.int(h + 16), FlxColor.BLACK);
    panel.alpha = 0.5;
    panel.scrollFactor.set(0, 0);
    add(panel);

    netChatLog = new FlxText(x, y, w, '', 14);
    netChatLog.setFormat(Paths.uiFont(), 14, 0xFFE9E9E9, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    netChatLog.scrollFactor.set(0, 0);
    add(netChatLog);

    netChatInput = new FlxInputText(x, y + h - 30, w, '', 15, 0xFFFFFF, 0x99000000);
    netChatInput.font = Paths.uiFont();
    netChatInput.borderStyle = FlxTextBorderStyle.NONE;
    netChatInput.fieldBorderThickness = 0;
    netChatInput.maxChars = 128;
    netChatInput.scrollFactor.set(0, 0);
    netChatInput.onEnter.add(submitNetChat);
    // 手指点进输入框也算「正在打字」：只认 T 键的话，触屏上打字时
    // 菜单键仍然生效（打个 "r" 就重开），而且回车提交时状态还是「空闲」。
    netChatInput.onFocusChange.add(function(focused:Bool)
    {
      netChatFocus = focused;
      if (focused) netChatSwallow = false;
    });
    add(netChatInput);

    appendNetChatLine(L10n.t('pause.ui_聊天按T输入回车发送暂停_5db0af'));

    netChatPrev = funkin.net.NetSession.onChat;
    funkin.net.NetSession.onChat = function(who:String, text:String)
    {
      appendNetChatLine('$who: $text');
      if (netChatPrev != null) netChatPrev(who, text);
    };
  }

  function appendNetChatLine(line:String):Void
  {
    if (line == null || line.length == 0) return;
    netChatLines.push(line);
    while (netChatLines.length > NET_CHAT_LINES) netChatLines.shift();
    if (netChatLog != null) netChatLog.text = netChatLines.join('\n');
  }

  /**
   * 提交暂停界面的聊天（回车 / 软键盘发送）。
   *
   * 抽成函数是为了给「回车没派发 `onEnter`」的输入法留一条兜底
   * （见 {@link handleNetChatInput}）：两条路径必须做完全一样的事。
   */
  function submitNetChat(text:String):Void
  {
    if (netChatInput == null) return;

    final body:String = (text == null) ? '' : StringTools.trim(text);
    if (body.length > 0)
    {
      funkin.net.NetSession.sendChat(body);
      appendNetChatLine(funkin.net.NetSession.myName + ': ' + body);
    }

    netChatInput.text = '';
    netChatInput.endFocus();
    netChatFocus = false;
    netChatSwallow = true;
  }

  /** 输入框是否持有焦点（`netChatFocus` 只是我们自己开的标记，触屏点进去时它是 false）。 */
  inline function isNetChatTyping():Bool
  {
    return netChatFocus || FlxInputText.globalManager.isTyping;
  }

  /**
   * 打字期间的输入接管。
   *
   * @return true 表示本帧的菜单输入已被吃掉（调用方必须 return）。
   */
  function handleNetChatInput():Bool
  {
    if (netChatSwallow)
    {
      netChatSwallow = false;
      return true;
    }

    if (netChatInput == null) return false;

    if (isNetChatTyping())
    {
      if (FlxG.keys.justPressed.ESCAPE)
      {
        netChatFocus = false;
        netChatInput.text = '';
        netChatInput.endFocus();
        return true;
      }

      // 兜底：有的输入法只送 TEXT_INPUT、不派发 `NEW_LINE`，`onEnter` 不会触发。
      if (FlxG.keys.justPressed.ENTER)
      {
        submitNetChat(netChatInput.text);
        return true;
      }
      return true;
    }

    if (FlxG.keys.justPressed.T)
    {
      netChatFocus = true;
      netChatInput.text = '';
      netChatInput.startFocus();
      return true;
    }

    return false;
  }
  #end

  /**
   * Called when the state is closed.
   */
  public override function destroy():Void
  {
    // 把聊天回调还给上一个持有者（正常是 `PlayState` 的场上聊天栏）。
    // PlayState 已经被销毁时直接清空，别把闭包还给一个死掉的界面。
    #if sys
    if (netChatPrev != null || netChatInput != null)
    {
      funkin.net.NetSession.onChat = (PlayState.instance != null) ? netChatPrev : null;
      netChatPrev = null;
    }
    netChatInput = null;
    netChatLog = null;
    #end

    super.destroy();
    charterFadeTween.cancel();
    charterFadeTween = null;
    dataFadeTimer.cancel();
    dataFadeTimer = null;
    hapticTimer.cancel();
    hapticTimer = null;
    pauseMusic?.stop();
    onPause = null;

    if (host != null && !hostDestroyed)
    {
      hostDestroyed = true;
      if (host.onDestroyed != null) host.onDestroyed();
    }
  }

  // ===============
  // Initialization Functions
  // ===============

  /**
   * Play the pause music.
   */
  function startPauseMusic():Void
  {
    // 设置「暂停音乐」关闭：不加载也不播放，暂停界面保持安静。
    if (!Preferences.pauseMusic) return;

    // 个性化：玩家在设置里挑的曲子优先；没挑才用原版 / 模组的 `musicSuffix` 变体。
    final customPauseMusic:String = Preferences.personalizedPauseMusic;
    final pauseMusicPath:String = (customPauseMusic.length > 0) ? Paths.music(customPauseMusic) : Paths.music('breakfast$musicSuffix/breakfast$musicSuffix');
    pauseMusic = FunkinSound.load(pauseMusicPath, 0, true, true);

    if (pauseMusic == null)
    {
      FlxG.log.warn('Could not play pause music: ${pauseMusicPath} does not exist!');
      return;
    }

    // Start playing at a random point in the song.
    pauseMusic.play(false, FlxG.random.int(0, Std.int(pauseMusic.length / 2)));
    pauseMusic.fadeIn(MUSIC_FADE_IN_TIME, 0, MUSIC_FINAL_VOLUME);
  }

  /**
   * Called when the game loses focus. Used to temporarily pause the sound.
   */
  public override function onFocusLost():Void
  {
    super.onFocusLost();
    if (Preferences.autoPause) pauseMusic?.pause();
  }

  /**
   * Called when the game loses focus. Used to temporarily pause the sound.
   */
  public override function onFocus():Void
  {
    super.onFocus();
    if (Preferences.autoPause) pauseMusic?.resume();
  }

  /**
   * Render the semi-transparent black background.
   */
  function buildBackground():Void
  {
    // Using state.bgColor causes bugs!
    background = new FunkinSprite(0, 0);
    background.makeSolidColor(camera.width, camera.height, FlxColor.BLACK);
    background.alpha = 0.0;
    background.scrollFactor.set(0, 0);
    background.updateHitbox();
    add(background);

    #if mobile
    pauseButton = FunkinSprite.createSparrow(0, 0, "pauseButton");
    pauseButton.animation.addByIndices('idle', 'pause', [0], "", 24, false);
    pauseButton.animation.addByIndices('hold', 'pause', [5], "", 24, false);
    pauseButton.animation.addByIndices('confirm', 'pause',
      [6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32], "", 24, false);
    pauseButton.scale.set(0.8, 0.8);
    pauseButton.updateHitbox();
    pauseButton.animation.play("confirm");
    pauseButton.setPosition((FlxG.width - pauseButton.width) - 35, 35);

    pauseCircle = FunkinSprite.create(0, 0, 'pauseCircle');
    pauseCircle.scale.set(0.84, 0.8);
    pauseCircle.updateHitbox();
    pauseCircle.x = ((pauseButton.x + (pauseButton.width / 2)) - (pauseCircle.width / 2));
    pauseCircle.y = ((pauseButton.y + (pauseButton.height / 2)) - (pauseCircle.height / 2));
    pauseCircle.alpha = 0.1;

    add(pauseCircle);
    add(pauseButton);
    #end
  }

  /**
   * Render the metadata in the top right.
   */
  function buildMetadata():Void
  {
    metadata = new FlxTypedSpriteGroup<FlxText>();
    metadata.scrollFactor.set(0, 0);
    add(metadata);

    var metadataSong:FlxText = new FlxText(20,
      #if mobile (host != null ? host.getIsPractice() : (PlayState.instance?.isPracticeMode ?? false)) ? camera.height - 185 : camera.height - 155 #else 15 #end,
      camera.width - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x), L10n.t('pause.ui_曲名_b10c58'));
    metadataSong.setFormat(Paths.uiFont(), 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
    if (host != null)
    {
      final hostSongName:String = host.getSongName();
      if (hostSongName != null && hostSongName.length > 0) metadataSong.text = hostSongName;
    }
    else if (PlayState.instance?.currentChart != null)
    {
      metadataSong.text = '${PlayState.instance.currentChart.songName}';
    }
    metadataSong.scrollFactor.set(0, 0);
    metadata.add(metadataSong);

    metadataArtist = new FlxText(20, metadataSong.y + 32, camera.width - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x),
      L10n.t('pause.ui_艺术家Constants_c07a94', [Constants.DEFAULT_ARTIST]));
    metadataArtist.setFormat(Paths.uiFont(), 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
    if (host != null)
    {
      final hostArtist:String = host.getSongArtist();
      if (hostArtist != null && hostArtist.length > 0)
        metadataArtist.text = L10n.t('pause.ui_艺术家PlayState_a610b6', [hostArtist]);
    }
    else if (PlayState.instance?.currentChart != null)
    {
      metadataArtist.text = L10n.t('pause.ui_艺术家PlayState_a610b6', [PlayState.instance.currentChart.songArtist]);
    }
    metadataArtist.scrollFactor.set(0, 0);
    metadata.add(metadataArtist);

    var metadataDifficulty:FlxText = new FlxText(20, metadataArtist.y + 32, camera.width - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x), L10n.t('pause.ui_难度_46b04b'));
    metadataDifficulty.setFormat(Paths.uiFont(), 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
    if (host != null)
    {
      final hostDifficulty:String = host.getDifficulty();
      if (hostDifficulty != null && hostDifficulty.length > 0)
        metadataDifficulty.text += hostDifficulty.replace('-', ' ').toTitleCase();
    }
    else if (PlayState.instance?.currentDifficulty != null)
    {
      metadataDifficulty.text += PlayState.instance.currentDifficulty.replace('-', ' ').toTitleCase();
    }
    metadataDifficulty.scrollFactor.set(0, 0);
    metadata.add(metadataDifficulty);

    metadataDeaths = new FlxText(20, metadataDifficulty.y + 32, camera.width - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x),
      L10n.t('pause.ui_死亡数PlayState_c07747', [host != null ? host.getDeaths() : PlayState.instance?.deathCounter]));
    metadataDeaths.setFormat(Paths.uiFont(), 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
    metadataDeaths.scrollFactor.set(0, 0);
    metadata.add(metadataDeaths);

    metadataPractice = new FlxText(20, metadataDeaths.y + 32, camera.width - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x), L10n.t('pause.ui_练习模式中_01a530'));
    metadataPractice.setFormat(Paths.uiFont(), 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
    metadataPractice.visible = host != null ? host.getIsPractice() : (PlayState.instance?.isPracticeMode ?? false);
    metadataPractice.scrollFactor.set(0, 0);
    metadata.add(metadataPractice);

    // 当前谱面引擎（仿 NovaFlare：Chart Engine: Pe-1.0.4 / Pe-0.7.3 / Funkin-0.8.5）。
    metadataEngine = new FlxText(20, metadataPractice.y + 32, camera.width - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x),
      L10n.t('pause.ui_谱面引擎_7d2a90', [host != null ? host.getEngineLabel() : ChartEngine.ENGINE_NATIVE]));
    metadataEngine.setFormat(Paths.uiFont(), 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
    metadataEngine.scrollFactor.set(0, 0);
    metadata.add(metadataEngine);

    // Right side
    offsetText = new FlxText(20, metadataSong.y - 12, (camera.width + 10) - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x),
      L10n.t('pause.ui_全局偏移Preferen_f19477', [Preferences.globalOffset ?? 0]));
    offsetText.setFormat(Paths.uiFont(), 16, FlxColor.WHITE, FlxTextAlign.RIGHT);
    offsetText.scrollFactor.set(0, 0);

    offsetTextInfo = new FlxText(20, offsetText.y + 16, (camera.width + 10) - Math.max(40, funkin.ui.FullScreenScaleMode.gameNotchSize.x),
      L10n.t('pause.ui_按住SHIFTUPDOW_bc63ac'));
    offsetTextInfo.setFormat(Paths.uiFont(), 16, FlxColor.WHITE, FlxTextAlign.RIGHT);
    offsetTextInfo.scrollFactor.set(0, 0);

    offsetText.y = FlxG.height - (offsetText.height + offsetText.height + 40);
    offsetTextInfo.y = offsetText.y + offsetText.height + 4;

    #if !mobile
    metadata.add(offsetText);
    metadata.add(offsetTextInfo);
    #end

    metadataArtist.alpha = 0;
    metadataPractice.alpha = 0;
    metadataEngine.alpha = 0;
    metadataSong.alpha = 0;
    metadataDifficulty.alpha = 0;
    metadataDeaths.alpha = 0;
    offsetText.alpha = 0;
    offsetTextInfo.alpha = 0;

    updateMetadataText();
  }

  var charterFadeTween:Null<FlxTween> = null;

  function startCharterTimer():Void
  {
    charterFadeTween = FlxTween.tween(metadataArtist, {alpha: 0.0}, CHARTER_FADE_DURATION, {
      startDelay: CHARTER_FADE_DELAY,
      ease: FlxEase.quartOut,
      onComplete: (_) ->
      {
        if (host != null)
        {
          final hostCharter:String = host.getSongCharter();
          metadataArtist.text = (hostCharter != null && hostCharter.length > 0) ? '谱师: $hostCharter' : L10n.t('pause.ui_谱师ConstantsD_c805cb', [Constants.DEFAULT_CHARTER]);
        }
        else if (PlayState.instance?.currentChart != null)
        {
          metadataArtist.text = '谱师: ${PlayState.instance.currentChart.charter ?? 'Unknown'}';
        }
        else
        {
          metadataArtist.text = L10n.t('pause.ui_谱师ConstantsD_c805cb', [Constants.DEFAULT_CHARTER]);
        }

        FlxTween.tween(metadataArtist, {alpha: 1.0}, CHARTER_FADE_DURATION, {
          ease: FlxEase.quartOut,
          onComplete: (_) ->
          {
            startArtistTimer();
          }
        });
      }
    });
  }

  function startArtistTimer():Void
  {
    charterFadeTween = FlxTween.tween(metadataArtist, {alpha: 0.0}, CHARTER_FADE_DURATION, {
      startDelay: CHARTER_FADE_DELAY,
      ease: FlxEase.quartOut,
      onComplete: (_) ->
      {
        if (host != null)
        {
          final hostArtist:String = host.getSongArtist();
          metadataArtist.text = (hostArtist != null && hostArtist.length > 0)
            ? L10n.t('pause.ui_艺术家PlayState_a610b6', [hostArtist])
            : L10n.t('pause.ui_艺术家Constants_c07a94', [Constants.DEFAULT_ARTIST]);
        }
        else if (PlayState.instance?.currentChart != null)
        {
          metadataArtist.text = L10n.t('pause.ui_艺术家PlayState_a610b6', [PlayState.instance.currentChart.songArtist]);
        }
        else
        {
          metadataArtist.text = L10n.t('pause.ui_艺术家Constants_c07a94', [Constants.DEFAULT_ARTIST]);
        }

        FlxTween.tween(metadataArtist, {alpha: 1.0}, CHARTER_FADE_DURATION, {
          ease: FlxEase.quartOut,
          onComplete: (_) ->
          {
            startCharterTimer();
          }
        });
      }
    });
  }

  var dataFadeTimer = new FlxTimer();
  var hapticTimer = new FlxTimer();

  /**
   * Perform additional animations to transition the pause menu in when it is first displayed.
   */
  function transitionIn():Void
  {
    FlxTween.tween(background, {alpha: 0.6}, 0.8, {ease: FlxEase.quartOut});

    #if mobile
    HapticUtil.vibrate(0, 0.05, 0.5);

    pauseButton.animation.play("confirm");
    pauseCircle.scale.set(0.84 * 1.4, 0.8 * 1.4);
    pauseCircle.alpha = 0.4;
    FlxTween.tween(pauseCircle.scale, {x: 0.84 * 0.8, y: 0.8 * 0.8}, 0.4, {ease: FlxEase.backInOut});
    FlxTween.tween(pauseCircle, {alpha: 0}, 0.6, {ease: FlxEase.quartOut});

    hapticTimer.start(0.2, function(_)
    {
      HapticUtil.vibrate(0, 0.01, 0.5);
    });

    dataFadeTimer.start(0.3, function(_)
    {
      transitionMetadataIn();
      FlxTween.tween(pauseButton, {alpha: 0}, 0.6, {ease: FlxEase.quartOut});
    });
    #else
    transitionMetadataIn();
    #end
  }

  function transitionMetadataIn():Void
  {
    // Animate each element a little bit downwards.
    var delay:Float = 0.1;
    for (child in metadata.members)
    {
      FlxTween.tween(child, {alpha: 1, y: #if mobile child.y - 5 #else child.y + 5 #end}, 1.8, {ease: FlxEase.quartOut, startDelay: delay});
      delay += 0.1;
    }
  }

  // ===============
  // Input Handling
  // ===============
  var fastOffset:Bool = false;
  var lastOffsetPress:Float = 0;
  #if !mobile
  var offset:Float = Preferences.globalOffset ?? 0;
  #end

  /**
   * Process user inputs every frame.
   */
  function handleInputs():Void
  {
    if (!allowInput) return;

    // early return here if we are modifying our offsets stuff w/ shift + up/down
    if (handleModifyingOffsets()) return;

    handleDebugInputs();

    // 联机聊天：聚焦时菜单键全让出去，否则打个字就把「重新开始」点了。
    // ★ 必须放在 `UI_UP`/`UI_DOWN` 之前 —— 它们默认绑的就是 W/S，
    //   而聊天里打 "w" 会把选中项挪走（暂停界面里最常见的一类误操作）。
    #if sys
    if (handleNetChatInput()) return;
    #end

    if (controls.UI_UP_P)
    {
      changeSelection(-1);
    }
    if (controls.UI_DOWN_P)
    {
      changeSelection(1);
    }

    // we only want justOpened to be true for 1 single frame, when we first get into the pause menu substate
    // we early return here so we don't need to check `if (!justOpened)` everywhere
    if (justOpened)
    {
      justOpened = false;
      return;
    }

    handleTouchInputs();

    if (controls.ACCEPT_P && currentMenuEntries.length > 0)
    {
      currentMenuEntries[currentEntry].callback(this);
    }
    else if (controls.PAUSE_P)
    {
      resume(this);
    }
  }

  function handleTouchInputs():Void
  {
    #if FEATURE_TOUCH_CONTROLS
    if (!SwipeUtil.justSwipedAny && currentMenuEntries.length > 0)
    {
      for (i in 0...menuEntryText.members.length)
      {
        if (!TouchUtil.pressAction(menuEntryText.members[i], camera, false)) continue;

        if (i == currentEntry)
        {
          currentMenuEntries[currentEntry].callback(this);
          HapticUtil.vibrate(0, 0.05, 1);
          break;
        }

        changeSelection(i - currentEntry);
        HapticUtil.vibrate(0, 0.01, 0.5);

        break;
      }
    }
    #end
  }

  /**
   * used to both modify/change offsets, but also to early return so we don't interfere with other inputs while doing so
   * TODO: refactor to use state design pattern to handle inputs, see MainMenuState
   * @return Bool true if we are currently modifying our offsets (by holding shift and pressing UP or DOWN)
   */
  function handleModifyingOffsets():Bool
  {
    #if !mobile
    if (FlxG.keys.pressed.SHIFT && (controls.UI_UP || controls.UI_DOWN))
    {
      lastOffsetPress += FlxG.elapsed;
      if (!fastOffset)
      {
        // If the last offset press was more than 0.5 seconds ago, reset the fast offset.
        if (lastOffsetPress > 0.5)
        {
          fastOffset = true;
          lastOffsetPress = 0;
        }

        if (controls.UI_UP_P || controls.UI_DOWN_P)
        {
          offset += (controls.UI_UP_P || controls.UI_UP) ? 1 : -1;

          offsetText.text = L10n.t('pause.ui_全局偏移Stdintof_acaa91', [Std.int(offset)]);
        }
      }
      else
      {
        offset += ((controls.UI_UP_P || controls.UI_UP) ? 1 : -1) * (FlxG.elapsed * 30);

        offsetText.text = L10n.t('pause.ui_全局偏移Stdintof_acaa91', [Std.int(offset)]);
      }

      if (offset > 1500) offset = 1500;
      if (offset < -1500) offset = -1500;

      Preferences.globalOffset = Std.int(offset);

      return true;
    }
    else
    {
      // Reset the fast offset if the user is not holding SHIFT.
      fastOffset = false;
      lastOffsetPress = 0;
    }
    #end
    return false;
  }

  function handleDebugInputs():Void
  {
    #if FEATURE_DEBUG_FUNCTIONS
    // to pause the game and get screenshots easy, press H on pause menu!
    if (FlxG.keys.justPressed.H)
    {
      var visible = !metadata.visible;
      metadata.visible = visible;
      menuEntryText.visible = visible;
      background.visible = visible;
      this.bgColor = visible ? 0x99000000 : 0x00000000; // 60% or fully transparent black
    }
    #end
  }

  /**
   * Move the current selection up or down.
   * @param change The amount to change the selection by, with sign indicating direction.
   */
  function changeSelection(change:Int = 0):Void
  {
    var prevEntry:Int = currentEntry;
    currentEntry += change;

    if (#if FEATURE_TOUCH_CONTROLS !funkin.mobile.input.ControlsHandler.usingExternalInputDevice #else false #end)
    {
      if (currentEntry < 0) currentEntry = 0;
      if (currentEntry >= currentMenuEntries.length) currentEntry = currentMenuEntries.length - 1;
    }
    else
    {
      if (currentEntry < 0) currentEntry = currentMenuEntries.length - 1;
      if (currentEntry >= currentMenuEntries.length) currentEntry = 0;
    }

    if (currentEntry != prevEntry) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);

    for (entryIndex in 0...currentMenuEntries.length)
    {
      var isCurrent:Bool = entryIndex == currentEntry;

      var entry:PauseMenuEntry = currentMenuEntries[entryIndex];
      var text:FlxText = entry.sprite;

      // Set the transparency.
      text.alpha = isCurrent ? 1.0 : 0.6;

      #if mobile
      // Set the position.
      if (isCurrent && currentEntry != prevEntry)
      {
        FlxTween.globalManager.cancelTweensOf(text);
        text.x = 165;
        FlxTween.tween(text, {x: 150}, 0.2, {ease: FlxEase.backInOut});
      }
      #else
      var targetX = FlxMath.remapToRange((entryIndex - currentEntry), 0, 1, 0, 1.3) * 20 + Math.max(90, funkin.ui.FullScreenScaleMode.gameNotchSize.x);
      var targetY = FlxMath.remapToRange((entryIndex - currentEntry), 0, 1, 0, 1.3) * 120 + (camera.height * 0.48);
      FlxTween.globalManager.cancelTweensOf(text);
      FlxTween.tween(text, {x: targetX, y: targetY}, 0.33, {ease: FlxEase.quartOut});
      #end
    }
  }

  // ===============
  // Menu Functions
  // ===============

  /**
   * Clear the current menu entries and regenerate them based on the current mode.
   * @param targetMode Optionally specify a mode to switch to before regenerating the menu.
   */
  function regenerateMenu(?targetMode:PauseMode):Void
  {
    // If targetMode is null, keep the current mode.
    if (targetMode == null) targetMode = this.currentMode;

    var previousMode:PauseMode = this.currentMode;
    this.currentMode = targetMode;

    resetSelection();
    chooseMenuEntries();
    clearAndAddMenuEntries();
    updateMetadataText();
    changeSelection();
  }

  /**
   * Reset the current selection to the first entry.
   */
  function resetSelection():Void
  {
    this.currentEntry = 0;
  }

  /**
   * Select which menu entries to display based on the current mode.
   */
  function chooseMenuEntries():Void
  {
    // Choose the correct menu entries.
    // NOTE: We clone the arrays to prevent modifications to the arrays from affecting the original.
    switch (this.currentMode)
    {
      case PauseMode.Standard:
        if (host != null)
        {
          var entries:Array<PauseMenuEntry> = [
            {text: L10n.t('pause.ui_继续_27ca56'), callback: resume},
            {text: L10n.t('pause.ui_重新开始_91960a'), callback: restartPlayState},
            {text: L10n.t('pause.ui_退出到菜单_04f2ba'), callback: quitToMenu},
          ];
          currentMenuEntries = entries;
        }
        else
        {
          currentMenuEntries = pauseEntries_STANDARD().clone();
        }
      case PauseMode.Charting:
        currentMenuEntries = pauseEntries_CHARTING().clone();
      case PauseMode.Difficulty:
        // Prepend the difficulties.
        var entries:Array<PauseMenuEntry> = [];
        if (PlayState.instance.currentChart != null)
        {
          var difficultiesInVariation = PlayState.instance.currentSong.listDifficulties(PlayState.instance.currentChart.variation, true);
          for (difficulty in difficultiesInVariation)
          {
            entries.push({text: difficulty.toTitleCase(), callback: (state) -> changeDifficulty(state, difficulty)});
          }
        }

        // 仿 NovaFlare 的 Change Ver：Psych 谱面可以在 Pause → 切换难度里切换谱面引擎版本。
        if (ChartEngine.canSwitch(PlayState.instance?.currentChart))
        {
          final nextEngine:String = ChartEngine.nextEngineVersion(PlayState.instance?.currentChart);
          entries.push({
            text: L10n.t('pause.ui_切换引擎_4c8b17', [nextEngine]),
            callback: (state) -> switchChartEngine(state)
          });
        }

        // Add the back button.
        currentMenuEntries = entries.concat(pauseEntries_DIFFICULTY().clone());
      case PauseMode.Conversation:
        currentMenuEntries = pauseEntries_CONVERSATION().clone();
      case PauseMode.Cutscene:
        currentMenuEntries = pauseEntries_VIDEO_CUTSCENE().clone();
    }
  }

  /**
   * Clear the `menuEntryText` group and render the current menu entries to it.
   * We first create the `menuEntryText` group if it doesn't already exist.
   */
  function clearAndAddMenuEntries():Void
  {
    if (menuEntryText == null)
    {
      menuEntryText = new FlxTypedSpriteGroup<FlxText>();
      menuEntryText.scrollFactor.set(0, 0);
      add(menuEntryText);
    }
    menuEntryText.clear();

    // Render out the entries depending on the mode.
    var entryIndex:Int = 0;
    var toRemove = [];
    for (entry in currentMenuEntries)
    {
      if (entry == null || (entry.filter != null && !entry.filter()))
      {
        // Remove entries that should be hidden.
        toRemove.push(entry);
      }
      else
      {
        // Handle visible entries.
        #if mobile
        // var yPos:Float = (150 * entryIndex) + 100;

        // var yPos:Float = (140 * entryIndex) + 150;
        var yPos:Float = (105 * entryIndex) + 150;

        var text:FlxText = new FlxText(110, yPos, entry.text);
        text.setFormat(Paths.uiFont(), 48, FlxColor.WHITE, FlxTextAlign.LEFT, OUTLINE, FlxColor.BLACK);
        text.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
        text.scrollFactor.set(0, 0);
        text.alpha = 0;
        text.updateHitbox();
        menuEntryText.add(text);

        FlxTween.tween(text, {x: 150}, 0.4 * (entryIndex + 1), {ease: FlxEase.expoOut});

        entry.sprite = text;
        #else
        var yPos:Float = 70 * entryIndex + 30;
        var text:FlxText = new FlxText(0, yPos, entry.text);
        text.setFormat(Paths.uiFont(), 48, FlxColor.WHITE, FlxTextAlign.LEFT);
        text.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
        text.scrollFactor.set(0, 0);
        text.alpha = 0;
        text.updateHitbox(); // 更新碰撞箱
        menuEntryText.add(text);

        entry.sprite = text;
        #end

        entryIndex++;
      }
    }
    for (entry in toRemove)
    {
      currentMenuEntries.remove(entry);
    }
  }

  // ===============
  // Metadata Functions
  // ===============

  /**
   * Update the values for the metadata text in the top right.
   */
  function updateMetadataText():Void
  {
    metadataPractice.visible = host != null ? host.getIsPractice() : (PlayState.instance?.isPracticeMode ?? false);
    if (metadataEngine != null)
    {
      metadataEngine.text = L10n.t('pause.ui_谱面引擎_7d2a90', [host != null ? host.getEngineLabel() : ChartEngine.currentEngineVersion(PlayState.instance?.currentChart)]);
    }

    #if mobile
    if (metadata.members[0].y != camera.height - 185 && metadataPractice.visible)
    {
      for (text in metadata)
      {
        text.y -= 30;
      }
    }
    #end

    switch (this.currentMode)
    {
      case Standard | Difficulty:
        metadataDeaths.text = L10n.t('pause.ui_死亡数PlayState_86eeea', [host != null ? host.getDeaths() : PlayState.instance?.deathCounter]);
      case Charting:
        metadataDeaths.text = L10n.t('pause.ui_铺面编辑器暂停_1220fa');
      case Conversation:
        metadataDeaths.text = L10n.t('pause.ui_对话暂停_4dab41');
      case Cutscene:
        metadataDeaths.text = L10n.t('pause.ui_过场动画暂停_30d91a');
    }
  }

  // ===============
  // Menu Callbacks
  // ===============

  /**
   * Close the pause menu and resume the game.
   * @param state The current PauseSubState.
   */
  static function resume(state:PauseSubState):Void
  {
    // Resume a paused video if it exists.
    VideoCutscene.resumeVideo();
    if (state.host != null && state.host.onResume != null) state.host.onResume();
    state.close();
  }

  /**
   * Switch the pause menu to the indicated mode.
   * Create a callback from this using `.bind(_, targetMode)`.
   * @param state The current PauseSubState.
   * @param targetMode The mode to switch to.
   */
  static function switchMode(state:PauseSubState, targetMode:PauseMode):Void
  {
    state.regenerateMenu(targetMode);
  }

  /**
   * Switch the game's difficulty to the indicated difficulty, then resume the game.
   * @param state The current PauseSubState.
   * @param difficulty The difficulty to switch to.
   */
  static function changeDifficulty(state:PauseSubState, difficulty:String):Void
  {
    PlayState.instance.currentSong = SongRegistry.instance.fetchEntry(PlayState.instance.currentSong.id.toLowerCase(),
      {variation: PlayState.instance.currentChart.variation});

    // Reset campaign score when changing difficulty
    // So if you switch difficulty on the last song of a week you get a really low overall score.
    if (difficulty != PlayState.instance.currentDifficulty)
    {
      PlayStatePlaylist.campaignScore = 0;
      PlayStatePlaylist.campaignDifficulty = difficulty;
      PlayState.instance.previousDifficulty = PlayState.instance.currentDifficulty;
      PlayState.instance.currentDifficulty = PlayStatePlaylist.campaignDifficulty;
      FreeplayState.rememberedDifficulty = difficulty;
    }

    PlayState.instance.needsReset = true;

    state.close();
  }

  /**
   * 切换当前 Psych 谱面的解释引擎版本（Pe-0.7.3 / Pe-1.0.4），重建歌曲数据并重开本局。
   * 对应 NovaFlare Pause 菜单里的 Change Ver。
   */
  static function switchChartEngine(state:PauseSubState):Void
  {
    final playState:Null<PlayState> = PlayState.instance;
    if (playState == null || playState.currentSong == null) return;

    final chart = playState.currentChart;
    final nextEngine:String = ChartEngine.toggleEngineVersion(chart);
    final songId:String = playState.currentSong.id;
    final variation:String = chart?.variation ?? 'default';

    final rebuilt = SongRegistry.instance.reloadPsychSong(songId);
    if (rebuilt == null)
    {
      // 重建失败：撤回强制版本，停留在当前菜单。
      ChartEngine.forceEngineVersion = null;
      state.regenerateMenu(PauseMode.Difficulty);
      return;
    }

    // 仿 NovaFlare：切到 Codename 时写入模式请求，重开时 LoadingState 会直接切到 CodenamePlayState；
    // 切回 Pe 版本则回到自动模式（仍会按谱面本身的引擎识别决定）。
    if (nextEngine == ChartEngine.ENGINE_CODENAME)
      funkin.system.EngineMode.requestMode(funkin.system.EngineMode.MODE_CODENAME, false);
    else
      funkin.system.EngineMode.requestMode(funkin.system.EngineMode.MODE_AUTO, false);

    playState.currentSong = SongRegistry.instance.fetchEntry(songId, {variation: variation}) ?? rebuilt;
    playState.needsReset = true;
    state.close();
  }

  /**
   * Restart the current level, then resume the game.
   * @param state The current PauseSubState.
   */
  static function restartPlayState(state:PauseSubState):Void
  {
    if (state.host != null)
    {
      state.allowInput = false;
      if (state.host.onRestart != null) state.host.onRestart();
      return;
    }

    PlayState.instance.needsReset = true;

    state.close();
  }

  /**
   * Force the game into practice mode, then update the pause menu.
   * @param state The current PauseSubState.
   */
  static function enablePracticeMode(state:PauseSubState):Void
  {
    if (PlayState.instance == null) return;

    PlayState.instance.isPracticeMode = true;
    state.regenerateMenu();
  }

  /**
   * Toggle botplay mode on the running song, then refresh the menu so the entry swaps between
   * its enable and disable wording.
   * @param state The current PauseSubState.
   */
  static function toggleBotplayMode(state:PauseSubState):Void
  {
    if (PlayState.instance == null) return;

    PlayState.instance.isBotPlayMode = !PlayState.instance.isBotPlayMode;
    funkin.modding.psych.PsychLuaManager.call('onBotPlayMode', [PlayState.instance.isBotPlayMode]);
    state.regenerateMenu();
  }

  /**
   * Restart the paused video cutscene, then resume the game.
   * @param state The current PauseSubState.
   */
  static function restartVideoCutscene(state:PauseSubState):Void
  {
    VideoCutscene.restartVideo();
    state.close();
  }

  /**
   * Skip the paused video cutscene, then resume the game.
   * @param state The current PauseSubState.
   */
  static function skipVideoCutscene(state:PauseSubState):Void
  {
    VideoCutscene.finishVideo();
    state.close();
  }

  /**
   * Restart the paused conversation, then resume the game.
   * @param state The current PauseSubState.
   */
  static function restartConversation(state:PauseSubState):Void
  {
    if (PlayState.instance?.currentConversation == null) return;

    PlayState.instance.currentConversation.resetConversation();
    state.close();
  }

  /**
   * Skip the paused conversation, then resume the game.
   * @param state The current PauseSubState.
   */
  static function skipConversation(state:PauseSubState):Void
  {
    if (PlayState.instance?.currentConversation == null) return;

    PlayState.instance.currentConversation.skipConversation();
    state.close();
  }

  /**
   * Quit the game and return to the main menu.
   * @param state The current PauseSubState.
   */
  static function quitToMenu(state:PauseSubState):Void
  {
    state.allowInput = false;

    if (state.host != null)
    {
      if (state.host.onQuit != null) state.host.onQuit();
      return;
    }

    PlayState.instance.deathCounter = 0;

    // Exiting mid-song without finishing it: reset the cutscene flag so the
    // intro cutscene / choice menu shows again on the next entry (Psych creates
    // a fresh PlayState per song entry, which resets this implicitly).
    funkin.modding.psych.PsychLuaManager.seenCutscene = false;

    // 这里原来有一对 `skipNextTransIn/Out = true`。下面开的是 `StickerSubState`
    // （`MusicBeatSubState`，没有 `transitionIn()`）⇒ 标记不会被消费，只会漏给「下一个创建的
    // `MusicBeatState`」。真正该设的位置在 `StickerSubState` 自己切出去之前（那里已经设了）。

    var targetState:funkin.ui.transition.stickers.StickerSubState->FlxState = (PlayStatePlaylist.isStoryMode) ? (sticker) ->
      new StoryMenuState(sticker) : (sticker) -> FreeplayState.build(sticker);

    // Do this AFTER because this resets the value of isStoryMode!
    if (PlayStatePlaylist.isStoryMode)
    {
      PlayStatePlaylist.reset();
    }

    var stickerPackId:Null<String> = PlayState.instance.currentChart.stickerPack;

    if (stickerPackId == null)
    {
      var playerCharacterId = PlayerRegistry.instance.getCharacterOwnerId(PlayState.instance.currentChart.characters.player);
      var playerCharacter = PlayerRegistry.instance.fetchEntry(playerCharacterId ?? Constants.DEFAULT_CHARACTER);

      if (playerCharacter != null)
      {
        stickerPackId = playerCharacter.getStickerPackID();
      }
    }

    state.openSubState(new funkin.ui.transition.stickers.StickerSubState({targetState: targetState, stickerPack: stickerPackId}));
  }

  /**
   * Quit the game and return to the chart editor.
   * @param state The current PauseSubState.
   */
  @:access(funkin.play.PlayState)
  static function quitToChartEditor(state:PauseSubState):Void
  {
    // This should come first because the sounds list gets cleared!
    PlayState.instance?.forEachPausedSound(s -> s.destroy());
    // Reset cutscene flag so the choice menu shows again on next entry.
    funkin.modding.psych.PsychLuaManager.seenCutscene = false;
    state.close();
    FlxG.sound.music?.pause(); // Don't reset song position!
    PlayState.instance?.vocals?.pause();
    PlayState.instance?.close(); // This only works because PlayState is a substate!
  }
}

/**
 * Which set of options the pause menu should display.
 */
enum PauseMode
{
  /**
   * The menu displayed when the player pauses the game during a song.
   */
  Standard;

  /**
   * The menu displayed when the player pauses the game during a song while in charting mode.
   */
  Charting;

  /**
   * The menu displayed when the player moves to change the game's difficulty.
   */
  Difficulty;

  /**
   * The menu displayed when the player pauses the game during a conversation.
   */
  Conversation;

  /**
   * The menu displayed when the player pauses the game during a video cutscene.
   */
  Cutscene;
}

/**
 * Represents a single entry in the pause menu.
 */
typedef PauseMenuEntry =
{
  /**
   * The text to display for this entry.
   * TODO: Implement localization.
   */
  var text:String;

  /**
   * The callback to execute when the user selects this entry.
   */
  var callback:PauseSubState->Void;

  /**
   * If this returns true, the entry will be displayed. If it returns false, the entry will be hidden.
   */
  var ?filter:Void->Bool;

  // Instance-specific properties

  /**
   * The text object currently displaying this entry.
   */
  var ?sprite:FlxText;
};
