package funkin.play;

import funkin.util.L10n;
import funkin.play.event.SongEvent;
import funkin.play.PauseSubState.PauseMode;
import flixel.addons.transition.FlxTransitionableState;
import flixel.addons.transition.Transition;
import funkin.ui.FullScreenScaleMode;
import flixel.FlxCamera;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.sound.FlxSound;
import flixel.text.FlxBitmapFont;
import flixel.text.FlxBitmapText;
import flixel.text.FlxText;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.ui.FlxBar;
import flixel.util.FlxColor;
import flixel.util.FlxStringUtil;
import flixel.util.FlxTimer;
import funkin.audio.FunkinSound;
import funkin.audio.VoicesGroup;
import funkin.data.dialogue.ConversationRegistry;
import funkin.data.event.SongEventRegistry;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.data.song.SongData.SongCharacterData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongRegistry;
import funkin.data.stage.StageRegistry;
import funkin.graphics.FunkinCamera;
import funkin.graphics.FunkinSprite;
import funkin.Highscore.Tallies;
import funkin.input.PreciseInputManager;
import funkin.modding.PsychModHandler;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.modding.psych.PsychLuaManager;
import funkin.modding.psych.PsychLuaPlayHost;
import funkin.modding.script.SongShaderBinding;
import funkin.modding.script.SongScriptPlan;
import funkin.play.character.BaseCharacter;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.play.components.HealthIcon;
import funkin.play.components.PopUpStuff;
import funkin.play.components.Subtitles;
import funkin.play.cutscene.dialogue.Conversation;
import funkin.play.cutscene.VideoBackground;
import funkin.play.cutscene.VideoCutscene;
import funkin.play.notes.NoteDirection;
import funkin.play.notes.notekind.NoteKindManager;
import funkin.play.notes.notekind.NoteKind;
import funkin.play.notes.NoteSprite;
import funkin.play.notes.notestyle.NoteStyle;
import funkin.play.notes.Strumline;
import funkin.play.notes.SustainTrail;
import funkin.play.notes.NoteVibrationsHandler;
import funkin.play.Replay.StateRecord;
import funkin.play.scoring.Scoring;
import funkin.play.song.Song;
import funkin.play.stage.Stage;
import funkin.save.Save;
#if FEATURE_CHART_EDITOR
import funkin.ui.debug.charting.ChartEditorState;
#end
#if FEATURE_STAGE_EDITOR
import funkin.ui.debug.stageeditor.StageEditorState;
#end
import funkin.ui.debug.stage.StageOffsetSubState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.MusicBeatSubState;
import funkin.ui.transition.FlatWipe;
import funkin.ui.transition.LoadingState;
import funkin.util.SerializerUtil;
import funkin.util.HapticUtil;
import funkin.util.GRhythmUtil;
import haxe.Int64;
#if mobile
import funkin.util.TouchUtil;
import funkin.mobile.ui.FunkinHitbox;
import funkin.mobile.input.ControlsHandler;
import funkin.mobile.ui.FunkinHitbox.FunkinHitboxControlSchemes;
#end
#if FEATURE_DISCORD_RPC
import funkin.api.discord.DiscordClient;
#end

/**
 * Parameters used to initialize the PlayState.
 */
typedef PlayStateParams =
{
  /**
   * The song to play.
   */
  targetSong:Song,

  /**
   * The difficulty to play the song on.
   * @default `Constants.DEFAULT_DIFFICULTY`
   */
  ?targetDifficulty:String,
  /**
   * The variation to play on.
   * @default `Constants.DEFAULT_VARIATION`
   */
  ?targetVariation:String,
  /**
   * The instrumental to play with.
   * Significant if the `targetSong` supports alternate instrumentals.
   * @default `null`
   */
  ?targetInstrumental:String,
  /**
   * Whether the song should start in Practice Mode.
   * @default `false`
   */
  ?practiceMode:Bool,
  /**
   * Whether the song should start in Bot Play Mode.
   * @default `false`
   */
  ?botPlayMode:Bool,
  /**
   * Whether the results screen should show up before returning to the chart editor.
   * @default `false`
   */
  ?playtestResults:Bool,
  /**
   * Whether the song should be in minimal mode.
   * @default `false`
   */
  ?minimalMode:Bool,
  /**
   * If specified, the game will jump to the specified timestamp after the countdown ends.
   * @default `0.0`
   */
  ?startTimestamp:Float,
  /**
   * If specified, the game will play the song with the given speed.
   * @default `1.0` for 100% speed.
   */
  ?playbackRate:Float,
  /**
   * If specified, the game will not load the instrumental or vocal tracks,
   * and must be loaded externally.
   */
  ?overrideMusic:Bool,
  /**
   * The initial camera follow point.
   * Used to persist the position of the `cameraFollowPosition` between levels.
   */
  ?cameraFollowPoint:FlxPoint,
  /**
   * Whether the note data should be mirrored horizontally.
   * @default `false`
   */
  ?mirrored:Bool
}

/**
 * The gameplay state, where all the rhythm gaming happens.
 * SubState so it can be loaded as a child of the chart editor.
 */
@:nullSafety
class PlayState extends MusicBeatSubState
{
  /**
   * STATIC VARIABLES
   * Static variables should be used for information that must be persisted between states or between resets,
   * such as the active song or song playlist.
   */
  /**
   * The currently active PlayState.
   * There should be only one PlayState in existance at a time, we can use a singleton.
   */
  public static var instance:Null<PlayState>;

  /** 本局是否在播放回放（由选歌界面决定）。 */
  public static var replayMode:Bool = false;

  /**
   * This sucks. We need this because FlxG.resetState(); assumes the constructor has no arguments.
   * @see https://github.com/HaxeFlixel/flixel/issues/2541
   */
  static var lastParams:Null<PlayStateParams>;

  /** 回放录制/播放器；正常游玩时录制输入，回放模式下按帧注入输入。 */
  var replay:Null<Replay> = null;

  /**
   * PUBLIC INSTANCE VARIABLES
   * Public instance variables should be used for information that must be reset or dereferenced
   * every time the state is changed, but may need to be accessed externally.
   */
  /**
   * The currently selected stage.
   */
  public var currentSong:Song;

  /**
   * The currently selected difficulty.
   */
  public var currentDifficulty:String = Constants.DEFAULT_DIFFICULTY;

  #if sys
  /** LAN 联机：本局是否已挂上回调（在 update 里懒初始化，避开 State 创建顺序）。 */
  var netReady:Bool = false;
  /** 对方分数牌，只在会话连接时创建。 */
  var netScoreText:Null<flixel.text.FlxText> = null;
  var netLastLabel:String = '';
  /** 已经发过 / 已经收过的命中，key = `strumTime:direction`，防本地和远端各发一次。 */
  var netSentHits:Map<String, Bool> = new Map<String, Bool>();
  var netSeenHits:Map<String, Bool> = new Map<String, Bool>();

  /** 对战模式：客端（P2）打对手侧；房主（P1）打玩家侧。 */
  var netVersus(get, never):Bool;

  inline function get_netVersus():Bool
  {
    return funkin.net.NetSession.connected;
  }

  /** P2 侧按键的按下时间队列（用于判定对手侧音符）。 */
  var netOpponentHeld:Array<Bool> = [false, false, false, false];

  /** 歌曲时间同步：房主定期广播，客端平滑跟随。 */
  var netLastTimeSent:Float = 0;

  /** 血条同步：房主广播权威值，客端只显示。 */
  var netLastHealthSent:Float = -1;
  var netLastHealthSentAt:Float = 0;

  /** 暂停同步防回环：收到对方 pause 时置 true，避免再发回去。 */
  var netPauseFromPeer:Bool = false;

  /** 下一次允许「按对方意图重试暂停」的时刻（`haxe.Timer.stamp()` 秒）。 */
  var netPauseRetryAt:Float = 0;

  /** 播放中时间校正的硬阈值（毫秒）：小于它的偏差不硬 seek，避免音频「咔哒」。 */
  static inline var NET_SEEK_THRESHOLD_MS:Float = 100;

  /**
   * 房主本机统计的「对手侧」（P2）成绩。
   *
   * 客端不打玩家侧的谱，所以它自己的 `songScore` 恒为 0；P2 真正打中几个音符、
   * 拿多少分，只有在房主这一侧判定得出来。这几个数每 0.2s 通过
   * `NetSession.sendOpponentScore()` 广播给客端。
   */
  var netOppScore:Int = 0;
  var netOppGood:Int = 0;
  var netOppHits:Int = 0;
  var netOppMiss:Int = 0;
  var netOppCombo:Int = 0;
  var netOppMaxCombo:Int = 0;
  var netLastOppSentAt:Float = 0;

  /** P2P 聊天栏。 */
  var chatInput:Null<flixel.text.FlxInputText> = null;
  var chatLog:Null<flixel.text.FlxText> = null;
  var chatLines:Array<String> = [];
  var chatFocus:Bool = false;
  #end

  /**
   * The currently selected variation.
   */
  public var currentVariation:String = Constants.DEFAULT_VARIATION;

  /**
   * The currently selected instrumental ID.
   * @default `''`
   */
  public var currentInstrumental:String = '';

  /**
   * The currently active Stage. This is the object containing all the props.
   */
  public var currentStage:Null<Stage> = null;

  /**
   * Gets set to true when the PlayState needs to reset (player opted to restart or died).
   * Gets disabled once resetting happens.
   */
  public var needsReset:Bool = false;

  /**
   * A timer that gets active once resetting happens. Used to vwoosh in notes.
   */
  public var vwooshTimer:FlxTimer = new FlxTimer();

  /**
   * The current 'Blueball Counter' to display in the pause menu.
   * Resets when you beat a song or go back to the main menu.
   */
  public var deathCounter:Int = 0;

  /**
   * The player's current health.
   */
  public var health:Float = Constants.HEALTH_STARTING;

  /**
   * The player's current score.
   * This needs to be a float because you gain partial points as you hold a hold note,
   * possibly less than one point each update depending on your framerate.
   */
  public var songScore:Float = 0;

  /**
   * Start at this point in the song once the countdown is done.
   * For example, if `startTimestamp` is `30000`, the song will start at the 30 second mark.
   * Used for chart playtesting or practice.
   */
  public var startTimestamp:Float = 0.0;

  /**
   * Play back the song at this speed.
   * @default `1.0` for normal speed.
   */
  public var playbackRate:Float = 1.0;

  /**
   * The volume of the instrumental track.
   * @default `1.0` for 100%.
   */
  public var instrumentalVolume:Float = 1.0;

  /**
   * The volume of the player vocals track.
   * @default `1.0` for 100%.
   */
  public var playerVocalsVolume:Float = 1.0;

  /**
   * The volume of the opponent vocals track.
   * @default `1.0` for 100%.
   */
  public var opponentVocalsVolume:Float = 1.0;

  /**
   * An empty FlxObject contained in the scene.
   * The current gameplay camera will always follow this object. Tween its position to move the camera smoothly.
   *
   * It needs to be an object in the scene for the camera to be configured to follow it.
   * We optionally make this a sprite so we can draw a debug graphic with it.
   */
  public var cameraFollowPoint:FlxObject;

  /**
   * An FlxTween that tweens the camera to the follow point.
   * Only used when tweening the camera manually, rather than tweening via follow.
   */
  public var cameraFollowTween:Null<FlxTween>;

  /**
   * An FlxTween that zooms the camera to the desired amount.
   */
  public var cameraZoomTween:Null<FlxTween>;

  /**
   * Whether the next frame should assign the camera zoom outright rather than easing into it.
   *
   * Set by {@link resetCameraZoom}, which is also how a song starts and how the camera is reset
   * after a pause or a death: those must land on the new base immediately, where a mid-song
   * change should glide.
   */
  var cameraZoomSnapPending:Bool = false;

  /**
   * An FlxTween that changes the additive speed to the desired amount.
   */
  public var scrollSpeedTweens:Array<FlxTween> = [];

  /**
   * The camera follow point from the last stage.
   * Used to persist the position of the `cameraFollowPosition` between levels.
   */
  public var previousCameraFollowPoint:Null<FlxPoint>;

  /**
   * The current camera zoom level without any modifiers applied.
   */
  public var currentCameraZoom:Float = FlxCamera.defaultZoom;

  /**
   * Multiplier for currentCameraZoom for camera bops.
   * Lerped back to 1.0x every frame.
   */
  public var cameraBopMultiplier:Float = 1.0;

  /**
   * Psych 的 `Add Camera Zoom` 事件带来的**临时**额外缩放，每帧衰减回 0。
   *
   * Psych 的实现是 `FlxG.camera.zoom += value`（见 source-p `PlayState.hx:2105`），而它的
   * `update` 每帧都把 zoom 拉回 `defaultCamZoom`（`:1758`）—— 也就是说这个事件**只是提一下
   * 镜头再落回去**，不会改变基准取景。
   *
   * 我们旧实现写成 `currentCameraZoom += value`，那是基准值，改了就再也回不来：一个谱面里
   * 146 个 `Add Camera Zoom` 会把镜头一路推到 3 倍以上，玩家看到的就是「镜头放大后回不到原样」。
   */
  public var psychZoomNudge:Float = 0;

  /// `Add Camera Zoom` 的累积上限：超过就忽略（Psych 也有一道 `FlxG.camera.zoom < 1.35`）。
  static inline final PSYCH_ZOOM_NUDGE_MAX:Float = 0.35;

  /**
   * Psych 的 `camZoomingDecay`：镜头缩放「落到新基准」的速度倍率，默认 1。
   *
   * Psych 的 update 是 `FlxG.camera.zoom = lerp(defaultCamZoom, zoom, exp(-elapsed * 3.125 *
   * camZoomingDecay * playbackRate))`（`source-p` `PlayState.hx:1758`）。这个倍率是公开属性，
   * modchart 会写它来控制缩放手感（小于 1 = 更慢更柔，大于 1 = 更快）。我们此前把它写死成 1，
   * 于是「作者本来就调过衰减」的谱面在我们这边缩放会突然变快、看起来生硬。
   */
  public var psychCamZoomingDecay:Float = 1.0;

  /**
   * Psych 的 `camZooming`：**引擎每帧把 `camGame.zoom` 拉回 `defaultCamZoom` 的总闸**。
   *
   * Psych 的 update 里那段 `FlxG.camera.zoom = FlxMath.lerp(defaultCamZoom, zoom, exp(...))`
   * 整段都在 `if (camZooming)` 里面（`source-p` `PlayState.hx:1757`），节拍 bop 也一样。
   * 也就是说脚本写 `camZooming = false` 之后，**引擎就不再碰 `camGame.zoom`**，缩放完全交给脚本。
   *
   * 我们此前把它只折成「bop 强度 = 1」，每帧的 lerp 照旧跑：`smoothcam.lua` 这类自己写
   * `camGame.zoom` / 用 `doTweenZoom` 的脚本，写进去的值当帧就被拽回基准，画面上是持续抖动
   * （缩放像在抽搐而不是滑动）。这就是「缩放很生硬」的第二个来源。
   */
  public var psychCamZooming:Bool = true;

  /** {@link moveCamera} 复用的一块临时点，避免每次分节重瞄都新建 FlxPoint。 */
  var psychCameraFocusTmp:FlxPoint = new FlxPoint(0, 0);

  /**
   * The baseline zoom a Psych script asked for through `setProperty('defaultCamZoom', ...)`.
   *
   * Psych keeps a `defaultCamZoom` of its own which stage scripts set constantly, and which the
   * camera returns to whenever it stops zooming. Without a place to keep it, every script write
   * would be thrown away by the next `resetCameraZoom()`.
   *
   * `null` means no script has asked for one, so the stage's own zoom applies.
   */
  public var psychDefaultZoom:Null<Float> = null;

  /**
   * Psych's `cameraSpeed`: how fast the camera settles on its follow point.
   *
   * Psych applies it every frame as `FlxG.camera.followLerp = 0.04 * cameraSpeed * playbackRate`,
   * using the stage's `camera_speed` until a script overrides it. Keeping the value here (rather
   * than only writing `followLerp` once) is what lets both the stage default and a mid-song script
   * write take effect.
   */
  public var psychCameraSpeed:Float = 1.0;

  /**
   * Psych's `isCameraOnForcedPos`.
   *
   * While it is on, the camera ignores the cast and sits exactly on `camFollow`, which is how Psych
   * cutscenes frame their shots: stage scripts set this to `true` in `onCreatePost` and then write
   * `camFollow.x` / `camFollow.y` every frame. V-Slice has no such switch - its camera always
   * follows `cameraFollowPoint` through flixel's lerp - so a script that pins the camera used to be
   * ignored and the whole shot stayed wherever the cast dragged it.
   */
  public var psychCameraForcedPos:Bool = false;

  var psychCameraWasForced:Bool = false;

  /**
   * Psych's `showRating`: `false` turns the sick/good/bad/shit pop-ups off.
   */
  public var psychShowRating:Bool = true;

  /**
   * Psych's `showCombo` / `showComboNum`: `false` turns the combo counter off.
   */
  public var psychShowCombo:Bool = true;

  /**
   * Psych's `defaultNoteSize`: the base scale mods multiply onto notes and note-based HUD props
   * (`scaleObject(ghost, defaultNoteSize, defaultNoteSize)`). Without it the read returns `nil`
   * and the arithmetic in `goodNoteHit` handlers aborts the mod's whole hit callback.
   * The value matches Psych's default (`source-p` PlayState.hx: `0.7`).
   */
  public var defaultNoteSize:Float = 0.7;

  /**
   * Default camera zoom for the current stage.
   * If we aren't in a stage, just use the default zoom (1.05x).
   */
  public var stageZoom(get, never):Float;

  function get_stageZoom():Float
  {
    if (currentStage != null) return currentStage.camZoom;
    else
      return FlxCamera.defaultZoom * 1.05;
  }

  /**
   * The current HUD camera zoom level.
   *
   * The camera zoom is increased every beat, and lerped back to this value every frame, creating a smooth 'zoom-in' effect.
   */
  public var defaultHUDCameraZoom:Float = FlxCamera.defaultZoom * 1.0;

  /**
   * Camera bop intensity multiplier.
   * Applied to cameraBopMultiplier on camera bops (usually every beat).
   * @default `101.5%`
   */
  public var cameraBopIntensity:Float = Constants.DEFAULT_BOP_INTENSITY;

  /**
   * Intensity of the HUD camera zoom.
   * Need to make this a multiplier later. Just shoving in 0.015 for now so it doesn't break.
   * @default `3.0%`
   */
  public var hudCameraZoomIntensity:Float = 0.015 * 2.0;

  /**
   * How many beats (quarter notes) between camera zooms.
   * @default One camera zoom per measure (four beats).
   */
  public var cameraZoomRate:Float = Constants.DEFAULT_ZOOM_RATE;

  /**
   * How many beats (quarter notes) the zoom rate is offset.
   * For if you want the zoom to happen off-beat.
   * @default Zero beats (on-beat).
   */
  public var cameraZoomRateOffset:Float = Constants.DEFAULT_ZOOM_OFFSET;

  /**
   * Whether the game is currently in the countdown before the song resumes.
   */
  public var isInCountdown:Bool = false;

  /**
   * Determines whether opening a substate over this causes the game to pause.
   * Enable it before opening a Pause menu or Game Over screen, and disable it
   * for stuff like editors and overlays.
   */
  public var shouldSubstatePause:Bool = false;

  /**
   * Whether the game is currently in the Game Over state.
   */
  public var isGameOverState:Bool = false;

  /**
   * Whether the game is currently in Practice Mode.
   * If true, player will not gain or lose score from notes.
   */
  public var isPracticeMode:Bool = false;

  /**
   * Whether the game is currently in Bot Play Mode.
   * If true, player will not gain or lose score from notes.
   */
  public var isBotPlayMode:Bool = false;

  /** 单曲设置：生命回复倍率。 */
  public var healthGainMult:Float = 1.0;

  /** 单曲设置：生命扣除倍率。 */
  public var healthLossMult:Float = 1.0;

  /** 单曲设置：失误即死。 */
  public var instakillOnMiss:Bool = false;

  /** 单曲设置：滚动方向覆盖（空字符串=跟随全局，`"down"` / `"up"`）。 */
  var songScrollMode:String = '';

  /** 当前这局是否使用下落式（单曲覆盖优先于全局设置）。 */
  public function isDownscrollActive():Bool
  {
    return computeDownscroll(songScrollMode);
  }

  static function computeDownscroll(mode:String):Bool
  {
    if (mode == 'down') return true;
    if (mode == 'up') return false;
    #if mobile
    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows && !ControlsHandler.hasExternalInputDevice) return true;
    #end
    return Preferences.downscroll;
  }

  /**
   * Whether the results screen should show up before returning to the chart editor.
   */
  public var isPlaytestResults:Bool = false;

  /**
   * Whether the player has dropped below zero health,
   * and we are just waiting for an animation to play out before transitioning.
   */
  public var isPlayerDying:Bool = false;

  /**
   * In Minimal Mode, the stage and characters are not loaded and a standard background is used.
   */
  public var isMinimalMode:Bool = false;

  /**
   * Whether the game is currently in an animated cutscene, and gameplay should be stopped.
   */
  public var isInCutscene:Bool = false;

  /**
   * Whether the inputs should be disabled for whatever reason...
   * Used after the song ends, and in the Stage Editor.
   */
  public var disableKeys:Bool = false;

  /**
   * The previous difficulty the player was playing on.
   */
  public var previousDifficulty:String = Constants.DEFAULT_DIFFICULTY;

  public var isSubState(get, never):Bool;

  function get_isSubState():Bool
  {
    return this._parentState != null;
  }

  public var isChartingMode(get, never):Bool;

  function get_isChartingMode():Bool
  {
    #if FEATURE_CHART_EDITOR
    return this._parentState != null && Std.isOfType(this._parentState, ChartEditorState);
    #else
    return false;
    #end
  }

  /**
   * The current dialogue.
   */
  public var currentConversation:Null<Conversation>;

  /**
   * Key press inputs which have been received but not yet processed.
   * These are encoded with an OS timestamp, so we can account for input latency.
  **/
  var inputPressQueue:Array<PreciseInputEvent> = [];

  /**
   * Key release inputs which have been received but not yet processed.
   * These are encoded with an OS timestamp, so we can account for input latency.
  **/
  var inputReleaseQueue:Array<PreciseInputEvent> = [];

  /**
   * If we just unpaused the game, we shouldn't be able to pause again for one frame.
   */
  var justUnpaused:Bool = false;

  /**
   * The current note style used by the song.
   *
   * Public so the Psych Lua layer can rescale a script-applied note skin to the song's own scale
   * (`PsychNoteSkins` reads it when a script writes `texture` on a strum or a note).
   */
  public var noteStyle:NoteStyle;

  // ---- Psych 兼容字段 ----
  // Psych mod 的 HScript/Lua 以 `game.notes` / `game.playerStrums` / `game.opponentStrums` /
  // `game.unspawnNotes` 访问 FNF1 时代的组；V-Slice 没有这些字段，脚本拿到 null 后每帧
  // `.members` 抛错（BF-31world 每首歌唱出几千条错误）。这里按需拼只读视图。

  /** Psych 的 `game.notes`：全部已生成音符（玩家+对手）的只读 members 视图。 */
  public var notes(get, never):Null<funkin.modding.psych.PsychGroupCompat>;

  // 缓存的兼容包装（wrapper 对象与 members 数组复用，每帧只原地刷新内容）。
  // mod 每帧访问这些字段，若每次 new 会持续制造 GC 垃圾。
  var _notesCompat:Null<funkin.modding.psych.PsychGroupCompat>;
  var _playerStrumsCompat:Null<funkin.modding.psych.PsychGroupCompat>;
  var _opponentStrumsCompat:Null<funkin.modding.psych.PsychGroupCompat>;
  var _unspawnNotesCompat:Null<Array<Dynamic>>;

  function get_notes():Null<funkin.modding.psych.PsychGroupCompat>
  {
    if (_notesCompat == null) _notesCompat = new funkin.modding.psych.PsychGroupCompat([]);
    funkin.modding.psych.PsychLuaManager.spawnedNotesCompatInto(_notesCompat.members);
    return _notesCompat;
  }

  /** Psych 的 `game.playerStrums`：玩家侧 4 个 receptor 的只读 members 视图。 */
  public var playerStrums(get, never):Null<funkin.modding.psych.PsychGroupCompat>;

  function get_playerStrums():Null<funkin.modding.psych.PsychGroupCompat>
  {
    if (playerStrumline == null) return null;
    if (_playerStrumsCompat == null) _playerStrumsCompat = new funkin.modding.psych.PsychGroupCompat([]);
    refreshCompatMembers(_playerStrumsCompat.members, playerStrumline.notes?.members);
    return _playerStrumsCompat;
  }

  /** Psych 的 `game.opponentStrums`：对手侧 4 个 receptor 的只读 members 视图。 */
  public var opponentStrums(get, never):Null<funkin.modding.psych.PsychGroupCompat>;

  function get_opponentStrums():Null<funkin.modding.psych.PsychGroupCompat>
  {
    if (opponentStrumline == null) return null;
    if (_opponentStrumsCompat == null) _opponentStrumsCompat = new funkin.modding.psych.PsychGroupCompat([]);
    refreshCompatMembers(_opponentStrumsCompat.members, opponentStrumline.notes?.members);
    return _opponentStrumsCompat;
  }

  /** 把 src 的成员原地覆盖进 out（多余旧槽位清掉），避免每次访问分配新数组。 */
  static function refreshCompatMembers(out:Array<Dynamic>, src:Null<Array<Dynamic>>):Void
  {
    var n:Int = 0;
    if (src != null)
    {
      for (member in src) out[n++] = member;
    }
    while (out.length > n) out.pop();
  }

  /** Psych 的 `game.unspawnNotes`：谱面待生成音符列表。 */
  public var unspawnNotes(get, never):Array<Dynamic>;

  function get_unspawnNotes():Array<Dynamic>
  {
    if (_unspawnNotesCompat == null) _unspawnNotesCompat = [];
    funkin.modding.psych.PsychLuaManager.unspawnNotesCompatInto(_unspawnNotesCompat);
    return _unspawnNotesCompat;
  }

  /** Psych 的 `game.skipCountdown`：脚本置 true 时跳过倒数。 */
  public var skipCountdown:Bool = false;

  /**
   * Psych 的 `game.openPauseMenu`：脚本可整体替换的暂停入口；置为函数后按暂停键只走它
   * （BF-31world 用它返回 false 来禁用暂停，配合过场视频）。
   */
  public var openPauseMenu:Null<Void->Dynamic> = null;

  /**
   * PRIVATE INSTANCE VARIABLES
   * Private instance variables should be used for information that must be reset or dereferenced
   * every time the state is reset, but should not be accessed externally.
   */
  /**
   * The Array containing the upcoming song events.
   * The `update()` function regularly shifts these out to trigger events.
   */
  var songEvents:Array<SongEventData> = [];

  /**
   * If true, the player is allowed to pause the game.
   * Disabled during the ending of a song.
   */
  var mayPauseGame:Bool = true;

  /**
   * The displayed value of the player's health.
   * Used to provide smooth animations based on linear interpolation of the player's health.
   */
  var healthLerp:Float = Constants.HEALTH_STARTING;

  /**
   * How long the user has held the "Skip Video Cutscene" button for.
   */
  var skipHeldTimer:Float = 0;

  /**
   * Whether the PlayState was started with instrumentals and vocals already provided.
   * Used by the chart editor to prevent replacing the music.
   */
  var overrideMusic:Bool = false;

  /**
   * Forcibly disables all update logic while the game moves back to the Menu state.
   * This is used only when a critical error occurs and the game absolutely cannot continue.
   */
  var criticalFailure:Bool = false;

  /**
   * False as long as the countdown has not finished yet.
   */
  var startingSong:Bool = false;

  /**
   * Track if we currently have the music paused for a Pause substate, so we can unpause it when we return.
   */
  var musicPausedBySubState:Bool = false;

  /**
   * Track any camera tweens we've paused for a Pause substate, so we can unpause them when we return.
   */
  var cameraTweensPausedBySubState:List<FlxTween> = new List<FlxTween>();

  /**
   * Track any sounds we've paused for a Pause substate, so we can unpause them when we return.
   */
  var soundsPausedBySubState:List<FlxSound> = new List<FlxSound>();

  /**
   * False until `create()` has completed.
   */
  var initialized:Bool = false;

  /**
   * A group of audio tracks, used to play the song's vocals.
   */
  public var vocals:Null<VoicesGroup>;

  #if FEATURE_DISCORD_RPC
  // Discord RPC variables
  var discordRPCAlbum:String = '';
  var discordRPCIcon:String = '';
  #end

  /**
   * RENDER OBJECTS
   */
  /**
   * The FlxBitmapText which displays the current score.
   *
   * Public so the Psych Lua layer can hide/position the real thing when a script writes to
   * Psych's `scoreTxt` name - a stub there would leave this score text drawn over the mod's
   * own custom HUD.
   */
  public var scoreText:FlxText;

  /**
   * Psych 的字段名，指向同一个对象（见上面的 `scoreText`）。
   *
   * 模组脚本写的是 `game.scoreTxt`：Show Time! 系列会 `remove(game.scoreTxt); insert(30, game.scoreTxt)`
   * 把它挪到自定义血条上面，`healthbar.hxs` 还会 `game.scoreTxt.y += 20`。V-Slice 这边原来叫
   * `scoreText`，于是这几行在 `super.get()` 里读到 `null`，`remove(null)` 之后紧跟的
   * `game.scoreTxt.y` 当场 Null Object Reference —— 整个 `onCreatePost` 从中间断掉，
   * 表现是「自定义血条只画了一半 / 完全不出来」。
   *
   * 做成**真实字段**而不是 `get/set` 属性：hxcpp 的 `Reflect.getProperty` 对属性访问器并不可靠
   * （`PsychHScript` 里已经为 `members` 踩过一次），而两个字段指向同一个对象时，
   * `game.scoreTxt.y += 20` 改的就是那块 `FlxText`，读写都成立。
   */
  public var scoreTxt:FlxText;

  /**
   * The bar which displays the player's health.
   * Dynamically updated based on the value of `healthLerp` (which is based on `health`).
   */
  public var healthBar:FlxBar;

  /**
   * The background image used for the health bar.
   * Emma says the image is slightly skewed so I'm leaving it as an image instead of a `createGraphic`.
   */
  public var healthBarBG:FunkinSprite;

  /**
   * 精简生命条样式（设置「生命条显示 = 图标+数值」）：隐藏血条本体，两侧只保留头像，
   * 用下面的文字显示血量百分比。创建后不再变化（换设置需要重开歌曲，与 downscroll 一致）。
   */
  public var compactHealthBar:Bool = false;

  /** 精简样式下玩家侧的血量文字（屏幕右半，「HP: 85%」，按血量绿/黄/红着色）。 */
  var healthTextPlayer:Null<FlxText>;

  /** 精简样式下对手侧的血量文字（屏幕左半，着色规则同上）。 */
  var healthTextOpponent:Null<FlxText>;

  /** 玩家血量文字的缓存键（整数百分比），变化才重建字符串/换色。 */
  var lastPlayerHealthPercent:Int = -1;

  /** 对手血量文字的缓存键。 */
  var lastOpponentHealthPercent:Int = -1;

  /**
   * A sprite group for subtitle display.
   */
  public var subtitles:Null<Subtitles>;

  // ---- 歌曲进度条（设置「歌曲时间条」可切换 Psych 的四档显示） ----
  public var songProgressBG:Null<FunkinSprite>;
  public var songProgressBar:Null<FlxBar>;
  public var songProgressText:Null<FlxText>;
  /** 0..1 进度，供 FlxBar 通过 parentVariable 绑定。 */
  public var songProgressLerp:Float = 0;
  /**
   * Psych's `PlayState.songPercent`: the playhead as a 0..1 fraction.
   *
   * Mods read it straight from Lua (`getProperty('songPercent')`) to drive their own HUD, so it has
   * to be a real field rather than a local inside the time-bar refresh.
   */
  public var songPercent:Float = 0;
  /** 上次渲染的秒数 / 歌名，只有变化才重建文本（每帧 build 是 GC 垃圾源）。 */
  var lastProgressSeconds:Int = -1;
  var lastProgressSongName:String = '';
  /** 时间条是否已播放淡入动画（Psych 在歌曲真正开始后才淡入）。 */
  var progressFadedIn:Bool = false;
  /** 时间条淡入的 tween，退出时要一起取消，否则会继续写已释放的对象。 */
  var progressFadeTweens:Array<FlxTween> = [];
  /** 分数文本缓存键，变化才重建字符串（每帧重建是 GC 垃圾源）。 */
  var lastScoreRendered:Float = Math.NaN;
  var lastScoreLabel:String = '';
  /** 上次绘制分数栏时的失误数 / 已判定数，同样用于跳过无谓的字符串重建。 */
  var lastScoreMisses:Int = -1;
  var lastScoreJudged:Int = -1;
  /** 上次派发 `onRecalculateRating` 时的评级名，只有跨档才通知脚本。 */
  var lastRatingDispatched:String = '';
  /** 上一帧按住的原始按键（Psych 的 `onKeyPressed`/`onKeyReleased` 靠它做边沿检测）。 */
  var rawKeysDown:Array<String> = [];
  /** Psych 式分数栏的"弹一下"tween（对应 Psych 的 scoreTxtTween）。 */
  var scoreTextTween:Null<FlxTween> = null;

  /**
   * Psych 的评级档位（`source-p/states/PlayState.hx` 的 `ratingStuff`）：
   * 准确率低于某个阈值就显示对应的名字，全对时用 `PERFECT_RATING`。
   */
  static final RATING_NAMES:Array<String> = ['你太菜了!', '糟糕', '差劲', '还行吧', '一般', '不错', '良好', '很棒', '超赞!'];

  static final RATING_THRESHOLDS:Array<Float> = [0.2, 0.4, 0.5, 0.6, 0.69, 0.7, 0.8, 0.9, 1.0];

  static final PERFECT_RATING:String = '完美!!';

  /**
   * The health icon representing the player.
   */
  public var iconP1:Null<HealthIcon>;

  /**
   * The health icon representing the opponent.
   */
  public var iconP2:Null<HealthIcon>;

  /**
   * The sprite group containing active player's strumline notes.
   */
  public var playerStrumline:Strumline;

  /**
   * How far apart two player notes may be *in chart time* and still count as one multi-press.
   *
   * Ported from `ghostEffect.lua`, which measures `stepCrochet / 5`. Chart time is the right clock
   * for this: a chord is authored at a single strum time, so its notes are 0ms apart no matter how
   * far apart the two keys were actually pressed. Measuring wall-clock time instead measures the
   * player's *hands*, which is why the old implementation missed normal chords and fired on streams.
   *
   * One step is a 16th note, so this window is a fifth of a 16th note: far below the spacing of any
   * playable stream, far above the jitter between two notes of a charted chord.
   */
  static final MULTI_PRESS_WINDOW_STEPS:Float = 0.2;

  /**
   * How much more transparent the multi-press ghost is than the character it copies.
   *
   * Ported from `ghostEffect.lua` (`character.alpha - 0.3`): expressing it as a *drop* rather than a
   * fixed alpha means a character that a mod has already faded out produces a proportionally fainter
   * ghost instead of suddenly reappearing at full strength.
   */
  static final MULTI_PRESS_GHOST_ALPHA_DROP:Float = 0.3;

  /** Alpha at or below which the source character is considered hidden, and no ghost is spawned. */
  static final MULTI_PRESS_GHOST_MIN_ALPHA:Float = 0.3;

  /** Seconds the multi-press ghost takes to fade from its spawn alpha to fully transparent. */
  static final MULTI_PRESS_GHOST_FADE_SECONDS:Float = 0.5;

  /**
   * The direction of the most recently hit player note, or `null` before the song's first hit.
   * A chord is detected by comparing the *next* hit against this one.
   */
  var lastPlayerNoteDirection:Null<NoteDirection> = null;

  /** The strum time (chart ms) of the most recently hit player note. */
  var lastPlayerNoteStrumTime:Float = 0;

  /**
   * The boyfriend copy used for the multi-press ghost, created on first use and reused afterwards
   * so that hitting chords does not allocate a character every time.
   */
  var multiPressGhost:Null<funkin.play.character.BaseCharacter> = null;

  /** The character the cached `multiPressGhost` was built from, so it is rebuilt when BF changes. */
  var multiPressGhostCharacter:Null<String> = null;

  /**
   * The stage the cached `multiPressGhost` was parented to, so it is rebuilt if the stage changes.
   *
   * This engine has no `Change Stage` event — `currentStage` is assigned once in `create()` and only
   * ever set to null while tearing down — so this is a guard, not a live path. It is cheap insurance
   * because the copy is a member of the stage group: if a `PlayState` ever outlived its stage, the
   * field would otherwise hand back a sprite that is no longer drawn, or one that has already been
   * freed (`FlxTypedGroup.destroy()` destroys every member of the group it is destroying).
   */
  var multiPressGhostStage:Null<Stage> = null;

  /**
   * The strum time of the chord the cached `multiPressGhost` was spawned for.
   *
   * Every note of a chord shares one strum time, so this is what keeps a three- or four-note chord
   * from re-triggering the ghost (and restarting its fade) once per note.
   */
  var multiPressGhostStrumTime:Null<Float> = null;

  /** The running fade-out tween of `multiPressGhost`. */
  var multiPressGhostTween:Null<flixel.tweens.FlxTween> = null;

  /**
   * The sprite group containing opponent's strumline notes.
   */
  public var opponentStrumline:Strumline;

  /**
   * The camera which contains, and controls visibility of, the user interface elements.
   */
  public var camHUD:FunkinCamera;

  /**
   * The camera which contains, and controls visibility of, the stage and characters.
   */
  public var camGame:FunkinCamera;

  /**
   * 本曲「脚本选择」里绑定到画面的 shader（挂在 `camGame` 的 `filters` 上）。
   *
   * 延迟创建：绝大多数歌曲一个都没绑，没必要为每首歌建对象。
   * 见 {@link SongShaderBinding}。
   */
  var songShaderBinding:Null<SongShaderBinding> = null;

  /**
   * Simple helper debug variable, to be able to move the camera around for debug purposes
   * without worrying about the camera tweening back to the follow point.
   */
  public var debugUnbindCameraZoom:Bool = false;

  /**
   * The camera which contains, and controls visibility of, a video cutscene, dialogue.
   */
  public var camCutscene:FunkinCamera;

  /**
   * The camera which contains, and controls visibility of menus when there are fake cutouts added.
   */
  public var camCutouts:FunkinCamera;

  /**
   * Psych parity: the generic "other" camera Psych mods pin overlays to via
   * `setObjectCamera(tag, 'other')` and read back in `runHaxeCode` snippets
   * (`FlxG.cameras.remove(game.camOther, false)` before creating their own cameras).
   */
  public var camOther:FunkinCamera;

  /**
   * The camera which contains, and controls visibility of, the subtitles.
   */
  public var camSubtitles:FunkinCamera;

  /**
   * The camera which contains, and controls visibility of, pause menu.
   */
  public var camPause:FunkinCamera;

  /**
   * The camera which contains, and controls visibility of, the fade out to the results screen.
   */
  public var camTransition:FunkinCamera;

  /**
   * The combo popups. Includes the real-time combo counter and the rating.
   */
  public var comboPopUps:PopUpStuff;

  public var isSongEnd:Bool = false;

  #if mobile
  /**
   * The pause button for the game, only appears in Mobile targets.
   */
  var pauseButton:FunkinSprite;

  /**
   * The pause circle for the game, only appears in Mobile targets.
   */
  var pauseCircle:FunkinSprite;
  #end

  /**
   * PROPERTIES
   */
  /**
   * If a substate is rendering over the PlayState, it is paused and normal update logic is skipped.
   * Examples include:
   * - The Pause screen is open.
   * - The Game Over screen is open.
   * - The Chart Editor screen is open.
   */
  var isGamePaused(get, never):Bool;

  function get_isGamePaused():Bool
  {
    // Note: If there is a substate which requires the game to act unpaused,
    //       this should be changed to include something like `&& Std.isOfType()`
    return this.subState != null;
  }

  var isExitingViaPauseMenu(get, never):Bool;

  function get_isExitingViaPauseMenu():Bool
  {
    if (this.subState == null) return false;
    if (!Std.isOfType(this.subState, PauseSubState)) return false;

    var pauseSubState:PauseSubState = cast this.subState;
    return !pauseSubState.allowInput;
  }

  /**
   * Data for the current difficulty for the current song.
   * Includes chart data, scroll speed, and other information.
   */
  public var currentChart(get, never):Null<SongDifficulty>;

  function get_currentChart():Null<SongDifficulty>
  {
    if (currentSong == null || currentDifficulty == null) return null;
    return currentSong.getDifficulty(currentDifficulty, currentVariation);
  }

  /**
   * The internal ID of the currently active Stage.
   * Used to retrieve the data required to build the `currentStage`.
   */
  public var currentStageId(get, never):String;

  function get_currentStageId():String
  {
    var stage:String = currentChart?.stage ?? '';
    return stage == '' ? Constants.DEFAULT_STAGE : stage;
  }

  /**
   * The length of the current song, in milliseconds.
   */
  var currentSongLengthMs(get, never):Float;

  function get_currentSongLengthMs():Float
  {
    return FlxG.sound.music?.length ?? 0;
  }

  /**
   * The threshold for resyncing the song.
   * If the vocals deviate from the instrumental by more than this amount, then `resyncVocals()` will be called.
   */
  static final RESYNC_THRESHOLD:Float = 40;

  /**
   * The threshold for how much the conductor lerp can drift from the music.
   * If the conductor song position deviate from the music by more than this amount, then a normal conductor update is triggered.
   */
  static final CONDUCTOR_DRIFT_THRESHOLD:Float = 65;

  /**
   * The ratio for easing the song positon for smoother notes scrolling.
   */
  static final MUSIC_EASE_RATIO:Float = 42;

  var mirrorSongData:Bool = false;

  // TODO: Refactor or document
  var generatedMusic:Bool = false;

  var skipEndingTransition:Bool = false;

  static final BACKGROUND_COLOR:FlxColor = FlxColor.BLACK;

  /**
   * Instantiate a new PlayState.
   * @param params The parameters used to initialize the PlayState.
   *   Includes information about what song to play and more.
   */
  public function new(?params:PlayStateParams)
  {
    super();

    // Validate parameters.
    var params:PlayStateParams = params ?? {
      trace('WARNING: PlayState constructor called with no parameters. Reusing previous parameters.');
      lastParams ?? throw 'PlayState constructor called with no available parameters.';
    }
    lastParams = params;

    // Apply parameters.
    currentSong = params.targetSong ?? throw "targetSong should not be null";
    if (params.targetDifficulty != null) currentDifficulty = params.targetDifficulty;
    previousDifficulty = currentDifficulty;
    if (params.targetVariation != null) currentVariation = params.targetVariation;
    if (params.targetInstrumental != null) currentInstrumental = params.targetInstrumental;
    isPracticeMode = params.practiceMode ?? false;
    isBotPlayMode = params.botPlayMode ?? false;
    isPlaytestResults = params.playtestResults ?? false;
    isMinimalMode = params.minimalMode ?? false;
    startTimestamp = params.startTimestamp ?? 0.0;

    // 单曲设置（歌词/谱面共用的 key）：滚动方向、生命倍率、失误即死、默认播放倍率。
    final songSettingsKey:String = Preferences.songScrollSpeedKey(currentSong?.id, currentVariation);
    songScrollMode = Preferences.getSongScrollMode(songSettingsKey);
    healthGainMult = Preferences.getSongHealthGain(songSettingsKey);
    healthLossMult = Preferences.getSongHealthLoss(songSettingsKey);
    instakillOnMiss = Preferences.getSongInstakill(songSettingsKey);
    playbackRate = params.playbackRate ?? Preferences.getSongPlaybackRate(songSettingsKey);
    overrideMusic = params.overrideMusic ?? false;
    previousCameraFollowPoint = params.cameraFollowPoint;
    mirrorSongData = params.mirrored ?? false;

    // Basic object initialization

    // TODO: Add something to toggle this on!
    if (false)
    {
      // Displays the camera follow point as a sprite for debug purposes.
      var cameraFollowPoint = new FunkinSprite(0, 0);
      cameraFollowPoint.makeSolidColor(8, 8, 0xFF00FF00);
      cameraFollowPoint.visible = false;
      cameraFollowPoint.zIndex = 1000000;
      this.cameraFollowPoint = cameraFollowPoint;
    }
    else
    {
      // Camera follow point is an invisible point in space.
      cameraFollowPoint = new FlxObject(0, 0);
    }

    // Cameras
    camGame = new FunkinCamera('playStateCamGame');
    camHUD = new FunkinCamera('playStateCamHUD');
    camOther = new FunkinCamera('playStateCamOther');
    camCutscene = new FunkinCamera('playStateCamCutscene');
    camCutouts = new FunkinCamera('playStateCamCutouts');
    camSubtitles = new FunkinCamera('playStateCamSubtitles');
    camPause = new FunkinCamera('playStateCamPause');
    camTransition = new FunkinCamera('playStateCamTransition');

    var currentChart = currentSong.getDifficulty(currentDifficulty, currentVariation);
    var noteStyleId:Null<String> = currentChart?.noteStyle;
    var nulNoteStyle:Null<NoteStyle> = NoteStyleRegistry.instance.fetchEntry(noteStyleId ?? Constants.DEFAULT_NOTE_STYLE);
    if (nulNoteStyle == null) throw "Failed to retrieve both note style and default note style. This shouldn't happen!";
    noteStyle = nulNoteStyle;

    // Strumlines（滚动方向按单曲设置覆盖全局）
    playerStrumline = new Strumline(noteStyle, !isBotPlayMode, currentChart?.scrollSpeed);
    opponentStrumline = new Strumline(noteStyle, false, currentChart?.scrollSpeed);
    final downNow:Bool = computeDownscroll(songScrollMode);
    playerStrumline.isDownscroll = downNow;
    opponentStrumline.isDownscroll = downNow;

    // Healthbar
    healthBarBG = FunkinSprite.create(0, 0, 'healthBar');
    healthBar = new FlxBar(0, 0, RIGHT_TO_LEFT, Std.int(healthBarBG.width - 8), Std.int(healthBarBG.height - 8), null, 0, 2);
    scoreText = new FlxText(0, 0, '');
    scoreText.setFormat(Paths.uiFont(), 12, 0xFFFFFFFF, "center", 0xFF000000);
    // Psych 名字的别名，指向同一个对象 —— 见字段声明处的说明。
    scoreTxt = scoreText;

    // Combo & Pop Up
    comboPopUps = new PopUpStuff(noteStyle);

    // Pause sprites
    #if mobile
    pauseButton = FunkinSprite.createSparrow(0, 0, "pauseButton");
    pauseCircle = FunkinSprite.create(0, 0, 'pauseCircle');
    #end

    // Don't do anything else here! Wait until create() when we attach to the camera.
  }

  /**
   * Called when the PlayState is switched to.
   */
  @:nullSafety(Off)
  public override function create():Void
  {
    if (instance != null)
    {
      // TODO: Do something in this case? IDK.
      trace('WARNING: PlayState instance already exists. This should not happen.');
    }
    instance = this;
    #if !mobile
    // TODO: Figure out how to do the flair for charting mode!! I can't figure it out for the love of god. -Zack
    if (!isChartingMode) FlxG.autoPause = false;
    #end

    if (!assertChartExists()) return;

    // Resolve same-named Psych assets against the song's owning mod before the stage and its
    // characters are instantiated. The later Lua setup repeats this to keep script lookup aligned.
    funkin.modding.psych.PsychMods.applyCurrentModForSong(currentSong?.id);

    #if mobile
    // Force allowScreenTimeout to be disabled
    lime.system.System.allowScreenTimeout = false;
    #end

    // This state receives update() even when a substate is active.
    this.persistentUpdate = true;
    // This state receives draw calls even when a substate is active.
    this.persistentDraw = true;

    // Make the player unable to pause if they're moving from the chart editor while the focus is still on since the input persists.
    @:privateAccess
    justUnpaused = isChartingMode && !FlxG.game._lostFocus;

    // Stop any pre-existing music.
    if (!overrideMusic)
    {
      if (FlxG.sound.music != null) FlxG.sound.music.stop();

      // Prepare the current song's instrumental and vocals to be played.
      currentChart.cacheInst(currentInstrumental);
      currentChart.cacheVocals();
    }

    // Prepare the Conductor.
    Conductor.instance.forceBPM(null);

    if (currentChart.offsets != null)
    {
      Conductor.instance.instrumentalOffset = currentChart.offsets.getInstrumentalOffset(currentInstrumental);
    }

    Conductor.instance.mapTimeChanges(currentChart.timeChanges);
    var pre:Float = (Conductor.instance.beatLengthMs * -5) + startTimestamp;

    trace('Attempting to start at ' + pre);
    trace('startTimestamp ${startTimestamp}');

    Conductor.instance.update(pre);

    // The song is now loaded. We can continue to initialize the play state.
    initCameras();
    initHealthBar();
    initSongProgressBar();
    if (!isMinimalMode)
    {
      initStage();
      initCharacters();
    }
    else
    {
      initMinimalMode();
    }
    initStrumlines();
    initPopups();

    #if mobile
    if (!ControlsHandler.hasExternalInputDevice)
    {
      // Initialize the hitbox for mobile controls
      addHitbox(false);
      if (hitbox != null)
      {
        hitbox.isPixel = currentChart.noteStyle == "pixel";

        if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows)
        {
          for (direction in Strumline.DIRECTIONS)
          {
            hitbox.getFirstHintByDirection(direction).follow(playerStrumline.getByDirection(direction));
          }
        }
      }
    }
    else
    {
      // The camera is still needed for the pause button!
      camControls = new FunkinCamera('camControls');
      FlxG.cameras.add(camControls, false);
      camControls.bgColor = 0x0;
    }
    #end

    #if FEATURE_DISCORD_RPC
    // Initialize Discord Rich Presence.
    initDiscord();
    #end

    // Read the song's note data and pass it to the strumlines.
    generateSong();

    // Reset the camera's zoom and force it to focus on the camera follow point.
    resetCamera();

    initPreciseInputs();

    // 回放：正常游玩时每局都录一份输入；回放模式则读入 `Replay.preparedPath`。
    replay = new Replay(this);
    if (replayMode)
    {
      replay.load();

      // 左上角 (0, 0) 的红色 REPLAY 标识。
      final replayTag:FlxText = new FlxText(0, 0, 0, 'REPLAY', 24);
      replayTag.setFormat(Paths.uiFont(), 24, FlxColor.RED, LEFT);
      replayTag.cameras = [camHUD];
      replayTag.scrollFactor.set(0, 0);
      replayTag.zIndex = 100000;
      add(replayTag);
    }

    FlxG.worldBounds.set(0, 0, FlxG.width, FlxG.height);

    // The song is loaded and in the process of starting.
    // This gets set back to false when the chart actually starts.
    startingSong = true;

    // Psych's `onCreatePost` fires at the end of `create()`, right before the countdown: the HUD,
    // the characters, the strumlines and the camera all exist by now. The Psych Lua scripts are
    // loaded much earlier (inside `loadStage()`), so firing `onCreatePost` there would target a
    // state whose HUD does not exist yet - every HUD `setProperty` in `data/<song>/hud.lua`-style
    // scripts would miss and the background/HUD/characters/camera would all stay wrong.
    #if sys
    funkin.modding.psych.PsychLuaManager.dispatchOnCreatePost();
    #end

    // Call a script event to start the countdown.
    // Songs with cutscenes should call event.cancel().
    // As long as they call `PlayState.instance.startCountdown()` later, the countdown will start.
    startCountdown();

    // Create the pause button.
    #if mobile
    initPauseSprites();
    #end

    // Do this last to prevent beatHit from being called before create() is done.
    super.create();

    leftWatermarkText.cameras = [camHUD];
    rightWatermarkText.cameras = [camHUD];

    // Initialize some debug stuff.
    #if FEATURE_DEBUG_FUNCTIONS
    // Display the version number (and git commit hash) in the bottom right corner.
    this.rightWatermarkText.text = Constants.VERSION;

    FlxG.console.registerObject('playState', this);
    #end

    initialized = true;

    // This step ensures z-indexes are applied properly,
    // and it's important to call it last so all elements get affected.
    refresh();

    #if sys
    // 加载黑屏期间主动做一次 full GC + 堆压缩：把加载阶段产生的垃圾一次清掉并整理堆，
    // 避免正式游玩初期就被多次大回收打断（此处的数百毫秒停顿发生在黑屏，无感）。
    try
    {
      cpp.vm.Gc.run(true);
      cpp.vm.Gc.compact();
      PsychLuaManager.fileLog('[probe] post-load gc: '
        + '${flixel.math.FlxMath.roundDecimal(cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0, 0)}/'
        + '${flixel.math.FlxMath.roundDecimal(cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_RESERVED) / 1048576.0, 0)}MB');
    }
    catch (e:Dynamic) {}
    #end

    // 预加载打击音效，避免第一次命中时才从磁盘加载造成微小卡顿。
    if (Preferences.hitSound) FlxG.sound.cache(Paths.sound('hitsound'));
  }

  public function togglePauseButton(visible:Bool = false):Void
  {
    #if mobile
    pauseCircle.alpha = visible ? 0.1 : 0;
    pauseButton.alpha = visible ? 1 : 0;
    #end
  }

  function assertChartExists():Bool
  {
    // Returns null if the song failed to load or doesn't have the selected difficulty.
    if (currentSong == null || currentChart == null || currentChart?.notes == null)
    {
      // We have encountered a critical error. Prevent Flixel from trying to run any gameplay logic.
      criticalFailure = true;

      // 选一条报错文案。这里全是玩家能看到的弹窗，所以是中文；点「确定」回主菜单。
      var message:String = L10n.t('play.ui_载入歌曲时发生了严重错误_e191ed');
      if (currentSong == null)
      {
        message = L10n.t('play.ui_这首歌的谱面没有载入成功_44bef4');
      }
      else if (currentDifficulty == null)
      {
        message = L10n.t('play.ui_这首歌没有当前选择的难度_947680');
      }
      else if (currentChart == null)
      {
        message = L10n.t('play.ui_无法读取这首歌curre_571c21', [currentDifficulty, currentVariation]);
      }
      else if (currentChart?.notes == null)
      {
        message = L10n.t('play.ui_这首歌currentDi_9fa9c5', [currentDifficulty, currentVariation]);
      }

      // Display a popup. This blocks the application until the user clicks OK.
      funkin.util.WindowUtil.showError(L10n.t('play.ui_载入歌曲失败_32615a'), message);

      // Force the user back to the main menu.
      if (isSubState)
      {
        this.close();
      }
      else
      {
        if (currentStage != null) this.remove(currentStage);
        FlxG.switchState(() -> new MainMenuState());
      }
      return false;
    }

    return true;
  }

  public override function update(elapsed:Float):Void
  {
    if (criticalFailure) return;

    #if sys
    var perfFrameStart:Float = haxe.Timer.stamp();
    PsychLuaManager.perfLuaMs = 0;
    #end

    super.update(elapsed);

    // 全屏 shader 的时间/分辨率 uniform：必须在绘制之前写，玩家绑了 shader 才看得到动态效果。
    if (songShaderBinding != null) songShaderBinding.update(elapsed);

    // 脚本建的 3D 场景（`Psych3D`）：同样是「画之前」重画一帧。
    // 不走 `FlxState` 的成员遍历，避免 sprite 没进对 State 时彻底静默。
    funkin.modding.psych.Psych3D.update();

    #if sys
    // LAN 联机：网络消息必须在绘制之前消费，命中演出才能和本帧音符同步。
    funkin.net.NetSession.update();

    if (funkin.net.NetSession.connected && !netReady)
    {
      netReady = true;
      setupNetplay();
    }

    if (netReady)
    {
      funkin.net.NetSession.sendScore(Std.int(songScore));
      updateNetScoreText();

      // 暂停/继续对齐：两边都盯着 `NetSession.paused` 这一个值，谁改都行。
      // 放在这里而不是只靠 onPeerPause 回调，见 NetSession.paused 的注释。
      enforceNetPause();

      // 房主每 50ms 广播一次歌曲时间（20Hz），客端据此校正，避免越跑越偏。
      // 以前是 100ms 一次且不补传输延迟 —— 客端永远慢半个 RTT，还会在两次校正之间漂。
      final nowStamp:Float = haxe.Timer.stamp();
      if (funkin.net.NetSession.isHost && nowStamp - netLastTimeSent > 0.05)
      {
        netLastTimeSent = nowStamp;
        funkin.net.NetSession.sendTime(Conductor.instance.songPosition);
      }

      // 房主广播血条权威值：值变了或每 100ms 一次，客端直接显示。
      if (funkin.net.NetSession.isHost
        && (Math.abs(health - netLastHealthSent) > 0.001 || nowStamp - netLastHealthSentAt > 0.1))
      {
        netLastHealthSent = health;
        netLastHealthSentAt = nowStamp;
        funkin.net.NetSession.sendHealth(health);
      }

      // 房主广播对手侧（P2）成绩：客端的记分牌与结算都读这一份。
      // 客端不打 P1 谱，自己的 `songScore` 恒为 0 —— 不同步这个，客端看自己永远是 0 分。
      if (funkin.net.NetSession.isHost && nowStamp - netLastOppSentAt > 0.2)
      {
        netLastOppSentAt = nowStamp;
        funkin.net.NetSession.sendOpponentScore(netOppScore, netOppGood, netOppHits, netOppMiss, netOppCombo, netOppMaxCombo);
      }

      // 聊天栏：T 聚焦 / ESC 退出。聚焦时游戏按键由 onKeyPress 里的 chatFocus 拦截。
      if (chatInput != null)
      {
        if (!chatFocus && FlxG.keys.justPressed.T)
        {
          chatFocus = true;
          chatInput.startFocus();
        }
        else if (chatFocus && FlxG.keys.justPressed.ESCAPE)
        {
          chatFocus = false;
          chatInput.endFocus();
        }
      }
    }
    #end

    #if sys
    var perfSuperMs:Float = (haxe.Timer.stamp() - perfFrameStart) * 1000.0;
    var perfSegStart:Float = 0.0;
    var perfSegConductor:Float = 0.0;
    var perfSegEvents:Float = 0.0;
    var perfSegNotes:Float = 0.0;
    var perfSegMisc:Float = 0.0;
    #end

    // 上一段未计时的区域：publishGlobals + onUpdate 脚本 + 分数/血量/进度条刷新。GC 停顿若
    // 在这里触发，旧探针会显示 super/各段全为 0 而帧耗时巨大，无法归因（onUpdate 的脚本
    // 耗时记入 perfLuaMs，随尖峰行一并输出）。
    #if sys
    perfSegStart = haxe.Timer.stamp();
    #end

    // Republish the Psych globals (`curStep`, `mustHitSection`, `health`, ...) before any script
    // callback runs this frame; a script that reads a missing one dies on the first arithmetic.
    // Psych pushes the full set every frame (`source-p` FunkinLua does the same), so match it.
    if (PsychLuaManager.CALLBACKS_ENABLED && PsychLuaManager.scripts.length > 0)
    {
      PsychLuaManager.publishGlobals(this, psychMustHitSection(), psychGfSection());
    }

    // Psych runs `onUpdate` before the frame's work and `onUpdatePost` after it.
    callPsychLua('onUpdate', [elapsed]);

    updateHealthBar();
    updateScoreText();
    updateSongProgressBar();

    #if sys
    perfSegMisc = (haxe.Timer.stamp() - perfSegStart) * 1000.0;
    #end

    // Handle restarting the song when needed (player death or pressing Retry)
    if (needsReset)
    {
      if (!assertChartExists()) return;

      // The in-place rebuild reuses these cameras. A Lua script may have left a fade or
      // flash running when it died/restarted (e.g. cutscene.lua fades `camOther` to black),
      // and the overlay would survive the reset - Psych rebuilds the whole state instead,
      // which clears it. Stop every camera effect for the same result here.
      camGame.stopFX();
      camHUD.stopFX();
      camOther.stopFX();
      camCutscene.stopFX();

      prevScrollTargets = [];

      var retryEvent = new SongRetryEvent(currentDifficulty);

      previousDifficulty = currentDifficulty;

      currentStage?.resetStage();

      dispatchEvent(retryEvent);

      resetCamera();

      var fromDeathState = isPlayerDying;

      persistentUpdate = true;
      persistentDraw = true;

      startingSong = true;
      isPlayerDying = false;

      // Reset music properly.
      if (FlxG.sound.music != null)
      {
        FlxG.sound.music.pause();
        FlxG.sound.music.time = startTimestamp;
        FlxG.sound.music.pitch = playbackRate;
      }

      if (!overrideMusic && vocals != null)
      {
        // Stop the vocals if they already exist.
        vocals.stop();
        vocals = currentChart?.buildVocals(currentInstrumental);

        if (vocals?.members?.length == 0)
        {
          trace('WARNING: No vocals found for this song.');
        }
      }

      if (FlxG.sound.music != null) FlxG.sound.music.volume = instrumentalVolume;

      if (vocals != null)
      {
        vocals.pause();
        vocals.time = startTimestamp - Conductor.instance.instrumentalOffset;

        vocals.playerVolume = playerVocalsVolume;
        vocals.opponentVolume = opponentVocalsVolume;
      }

      if (!fromDeathState)
      {
        playerStrumline.vwooshNotes();
        opponentStrumline.vwooshNotes();
      }

      playerStrumline.clean();
      opponentStrumline.clean();

      // Delete all notes and reset the arrays.
      regenNoteData(startTimestamp);

      // Reset camera zooming
      cameraBopIntensity = Constants.DEFAULT_BOP_INTENSITY;
      hudCameraZoomIntensity = (cameraBopIntensity - 1.0) * 2.0;
      cameraZoomRate = Constants.DEFAULT_ZOOM_RATE;

      health = Constants.HEALTH_STARTING;
      songScore = 0.0;
      Highscore.tallies.combo = 0;

      // so the song doesn't start too early :D
      var vwooshDelay:Float = 0.5;
      Conductor.instance.update(-vwooshDelay * 1000 + startTimestamp + Conductor.instance.beatLengthMs * -5);

      // timer for vwoosh
      vwooshTimer.start(vwooshDelay, function(_)
      {
        if (playerStrumline.notes.length == 0) playerStrumline.updateNotes();
        if (opponentStrumline.notes.length == 0) opponentStrumline.updateNotes();
        playerStrumline.vwooshInNotes();
        opponentStrumline.vwooshInNotes();
        Countdown.performCountdown();
      });

      // Stops any existing countdown.
      Countdown.stopCountdown();

      // Reset the health icons.
      currentStage?.getBoyfriend()?.initHealthIcon(false);
      currentStage?.getDad()?.initHealthIcon(true);

      needsReset = false;
    }

    // Update the conductor.
    #if sys
    perfSegStart = haxe.Timer.stamp();
    #end

    if (startingSong)
    {
      if (isInCountdown)
      {
        // Do NOT apply offsets at this point, because they already got applied the previous frame!
        Conductor.instance.update(Conductor.instance.songPosition + elapsed * 1000, false);
        if (Conductor.instance.songPosition >= (startTimestamp + Conductor.instance.combinedOffset))
        {
          trace("started song at " + Conductor.instance.songPosition);
          startSong();
        }
      }
    }
    else
    {
      if (Constants.EXT_SOUND == 'mp3')
      {
        Conductor.instance.formatOffset = Constants.MP3_DELAY_MS;
      }
      else
      {
        Conductor.instance.formatOffset = 0.0;
      }

      // Lime has some precision loss when getting the sound current position
      // Since the notes scrolling is dependant on the sound time that caused it to appear "stuttery" for some people
      // As a workaround for that, we lerp the conductor position to the music time to fill the gap in this lost precision making the scrolling smoother
      // The previous method where it "guessed" the song position based on the elapsed time had some flaws
      // Somtimes the songPosition would exceed the music length causing issues in other places
      // And it was frame dependant which we don't like!!
      if (FlxG.sound.music.playing)
      {
        final audioDiff:Float = Math.round(Math.abs(FlxG.sound.music.time - (Conductor.instance.songPosition - Conductor.instance.combinedOffset)));
        if (audioDiff <= CONDUCTOR_DRIFT_THRESHOLD)
        {
          // Only do neat & smooth lerps as long as the lerp doesn't fuck up and go WAY behind the music time triggering false resyncs
          final easeRatio:Float = 1.0 - Math.exp(-(MUSIC_EASE_RATIO * playbackRate) * elapsed);
          Conductor.instance.update(FlxMath.lerp(Conductor.instance.songPosition, FlxG.sound.music.time + Conductor.instance.combinedOffset, easeRatio), false);
        }
        else
        {
          // Fallback to properly update the conductor incase the lerp messed up
          // Shouldn't be fallen back to unless you're lagging alot
          trace(' WARNING '.bg_yellow().bold() + ' Normal Conductor Update!! are you lagging?');
          Conductor.instance.update();
        }
      }
    }

    #if sys
    perfSegConductor = (haxe.Timer.stamp() - perfSegStart) * 1000.0;
    #end

    var pauseButtonCheck:Bool = false;
    var androidPause:Bool = false;
    // So the player wouldn't miss when pressing the pause button
    #if mobile
    pauseButtonCheck = TouchUtil.pressAction(pauseButton);
    #end

    #if android
    androidPause = FlxG.android.justReleased.BACK;
    #end

    // Attempt to pause the game.
    if ((controls.PAUSE_P || androidPause || pauseButtonCheck)) pause();

    #if mobile
    if (justUnpaused)
    {
      tweenPauseButtonIn();
      if (!startingSong && hitbox != null) hitbox.visible = true;
    }
    #end

    // Cap health.
    if (health > Constants.HEALTH_MAX) health = Constants.HEALTH_MAX;
    if (health < Constants.HEALTH_MIN) health = Constants.HEALTH_MIN;

    var decayRate:Float = 0.95;
    var dt:Float = elapsed * 60; //
    // Psych 的缩放缓动速率：`exp(-elapsed * 3.125 * camZoomingDecay * playbackRate)`。
    // 所有「基准缩放变了」的路径（Set Cam Zoom / defaultCamZoom / ZoomCamera 补间 / 换舞台）
    // 都走这一条缓动，镜头才会滑动而不是跳。
    var zoomEaseRate:Float = Math.exp(-elapsed * 3.125 * psychCamZoomingDecay * playbackRate);

    if (subState == null && cameraZoomRate > 0.0)
    {
      // Psych drives the follow rate every frame from `cameraSpeed`, so a stage's `camera_speed`
      // and a script's `setProperty('cameraSpeed', ...)` both take effect immediately. Assigning it
      // once left every Psych stage on the engine default: a stage that asked for a slower camera
      // (0.6) settled too fast and one that asked for a snappier one trailed the character through
      // the whole section, which reads as the camera never quite reaching whoever is singing.
      // 强制位（`isCameraOnForcedPos`）也照样跟手：Psych 只跳过「按分节重瞄」，从没把
      // followLerp 关掉。跳过它会让脚本钉住的取景变成硬贴，动起来像跳帧。
      if (FlxG.camera != null)
      {
        FlxG.camera.followLerp = Constants.DEFAULT_CAMERA_FOLLOW_RATE * psychCameraSpeed * playbackRate;
      }

      cameraBopMultiplier = FlxMath.lerp(1.0, cameraBopMultiplier, Math.pow(decayRate, dt));

      // `Add Camera Zoom` 的临时加成按 Psych 的速率衰减（`source-p` `PlayState.hx:1758` 的
      // `exp(-elapsed * 3.125 * camZoomingDecay)`）—— 事件之后镜头自己落回原样。
      if (psychZoomNudge != 0)
      {
        psychZoomNudge *= zoomEaseRate;
        if (Math.abs(psychZoomNudge) < 0.001) psychZoomNudge = 0;
      }

      var zoomPlusBop = (currentCameraZoom + psychZoomNudge) * cameraBopMultiplier;
      if (!debugUnbindCameraZoom)
      {
        // Psych eases the zoom every frame instead of assigning it:
        //
        //     FlxG.camera.zoom = FlxMath.lerp(defaultCamZoom, FlxG.camera.zoom,
        //                                     Math.exp(-elapsed * 3.125 * camZoomingDecay * playbackRate));
        //
        // That lerp is what makes a changed default zoom (a `Set Cam Zoom` event, a
        // `defaultCamZoom` write, a stage change) glide into place.
        //
        // **所有**缩放变化都必须走这条缓动，包括 `ZoomCamera` 补间进行中的那些帧：旧实现
        // 在补间激活时直接 `zoom = zoomPlusBop`，于是补间一开始那一帧，镜头从「还差一点到位」
        // 的位置瞬移到补间起点 —— 那就是玩家看到的「缩放很生硬」。补间本身写的是
        // `currentCameraZoom`，缓动只是把它的输出再柔化一点（时间常数约 0.3s），不会吃掉补间。
        //
        // 唯一允许瞬移的是 `resetCameraZoom(snap:true)` 之后的那一帧（开机 / 重开 / 换舞台）。
        if (cameraZoomSnapPending)
        {
          FlxG.camera.zoom = zoomPlusBop;
          cameraZoomSnapPending = false;
        }
        else if (!psychCamZooming)
        {
          // Psych 的 `camZooming = false`：缩放交给脚本（`doTweenZoom` / 直接写 `camGame.zoom`）。
          // 这里再写一帧就等于每帧把脚本的值拽回基准，表现为锯齿状的「抖动」，绝不能碰。
        }
        else
        {
          FlxG.camera.zoom = FlxMath.lerp(zoomPlusBop, FlxG.camera.zoom, zoomEaseRate);
        }
      }

      // Psych 把 HUD 的缩放宽在**同一个** `camZooming` 闸里，用的也是同一个速率
      // （`source-p` `PlayState.hx:1760`）。不闸的话，一个把 `camZooming` 关掉、自己动
      // `camHUD.zoom` 的 modchart 会被这里每帧拽回 `defaultHUDCameraZoom`。
      if (psychCamZooming)
      {
        camHUD.zoom = FlxMath.lerp(defaultHUDCameraZoom, camHUD.zoom, zoomEaseRate);
      }
    }

    if (currentStage != null && currentStage.getBoyfriend() != null)
    {
      FlxG.watch.addQuick('bfAnim', currentStage.getBoyfriend().getCurrentAnimation());
    }
    FlxG.watch.addQuick('health', health);
    FlxG.watch.addQuick('cameraBopIntensity', cameraBopIntensity);

    // Handle player death.
    if (!isInCutscene && !disableKeys)
    {
      // RESET = Quick Game Over Screen
      if (controls.RESET)
      {
        health = Constants.HEALTH_MIN;
        trace('RESET = True');
      }

      #if CAN_CHEAT // brandon's a pussy
      if (controls.CHEAT)
      {
        health += 0.25 * Constants.HEALTH_MAX; // +25% health.
        trace('User is cheating!');
      }
      #end

      #if sys
      // 联机对战：血量是「压力条」，到 0 不死（双方约定），钳在最小值继续打。
      if (netVersus && health <= Constants.HEALTH_MIN)
      {
        health = Constants.HEALTH_MIN;
        healthLerp = health;
      }
      #end

      if (health <= Constants.HEALTH_MIN && !isPracticeMode && !isPlayerDying
        #if sys && (!netVersus || !funkin.net.NetSession.connected) #end
      )
      {
        vocals?.pause();

        if (FlxG.sound.music != null) FlxG.sound.music.pause();

        deathCounter += 1;

        var event:ScriptEvent = new ScriptEvent(GAME_OVER, true);
        dispatchEvent(event);

        if (event.eventCanceled) return;

        // Disable updates, preventing animations in the background from playing.
        persistentUpdate = false;
        #if FEATURE_DEBUG_FUNCTIONS
        if (FlxG.keys.pressed.THREE)
        {
          // TODO: Change the key or delete this?
          // In debug builds, pressing 3 to kill the player makes the background transparent.
          persistentDraw = true;
        }
        else
        {
        #end
          persistentDraw = false;
        #if FEATURE_DEBUG_FUNCTIONS
        }
        #end

        isPlayerDying = true;

        var deathPreTransitionDelay = currentStage?.getBoyfriend()?.getDeathPreTransitionDelay() ?? 0.0;
        if (deathPreTransitionDelay > 0)
        {
          new FlxTimer().start(deathPreTransitionDelay, function(_)
          {
            moveToGameOver();
          });
        }
        else
        {
          // Transition immediately.
          moveToGameOver();
        }

        #if FEATURE_DISCORD_RPC
        DiscordClient.instance.setPresence({
          details: 'Game Over - ${buildDiscordRPCDetails()}',
          state: buildDiscordRPCState(),

          largeImageKey: discordRPCAlbum,
          smallImageKey: discordRPCIcon
        });
        #end
      }
      else if (isPlayerDying)
      {
        // Wait up.
      }
    }

    #if sys
    perfSegStart = haxe.Timer.stamp();
    #end

    processSongEvents();

    #if sys
    perfSegEvents = (haxe.Timer.stamp() - perfSegStart) * 1000.0;
    perfSegStart = haxe.Timer.stamp();
    #end

    // 回放模式：按歌曲时间把录制的按键注入队列（必须在 processInputQueue 之前）。
    if (replay != null) replay.update(elapsed);

    // Handle keybinds.
    processInputQueue();
    if (!isInCutscene && !disableKeys) debugKeyShit();
    if (isInCutscene && !disableKeys) handleCutsceneKeys(elapsed);

    // Moving notes into position is now done by Strumline.update().
    if (!isInCutscene) processNotes(elapsed);

    #if sys
    perfSegNotes = (haxe.Timer.stamp() - perfSegStart) * 1000.0;
    #end

    #if mobile
    if ((VideoCutscene.isPlaying() || isInCutscene) && !pauseButton.visible) pauseButton.visible = true;
    pauseCircle.visible = pauseButton.visible;
    #end

    justUnpaused = false;
    #if !mobile
    if (Preferences.autoPause) FlxG.autoPause = !mayPauseGame;
    #end

    // Psych runs `onUpdatePost` after the frame's work, once everything has been moved.
    callPsychLua('onUpdatePost', [elapsed]);

    dispatchRawKeyCallbacks();

    // Psych's `isCameraOnForcedPos` 只做一件事：**别再按分节把镜头拽到角色身上**，让脚本自己
    // 决定取景（`camFollow.x`/`camFollow.y` 每帧改写，做推移、特写、免抖构图）。跟手依旧交给
    // flixel 的 followLerp —— Psych 的 update 也只把 `moveCameraSection()` 跳过，从没停过跟随。
    //
    // 旧实现是在这一帧把 `follow` 摘掉、再把 `scroll` 硬贴到 `camFollow` 上：
    //   * 脚本每帧写一个略微不同的值（`camera.lua` 的 `midpoint + cameraPosition`）时，画面跟着
    //     抖而不是滑；
    //   * 一旦脚本忘了把它关掉（或者只关 `Camera Follow Pos` 的空参数那种写法），镜头就永远钉在
    //     旧点上，后面所有分节事件都拉不回来 —— 这就是「相机没对准角色」的一大来源。
    // 现在这个开关的效果完全落在 `moveCamera()` 的入口判断上，见那里的注释。
    if (psychCameraWasForced && !psychCameraForcedPos)
    {
      // 脚本松手：不立刻重瞄（Psych 也是等下一个分节），只把跟随目标重新挂上。
      resetCamera(false, false, false);
    }
    psychCameraWasForced = psychCameraForcedPos;

    #if sys
    var perfFrameMsNow:Float = (haxe.Timer.stamp() - perfFrameStart) * 1000.0;

    // A multi-second single-frame stall reads as one 120-frame window with a huge average and lua
    // 0ms (the 54ms window during Show Time!'s tenna takeover). Log the spike itself: `super`
    // time says flixel internals (a tween/timer callback loading assets) vs the rest (events,
    // conductor, Lua dispatch).
    if (perfFrameMsNow > 300.0)
    {
      var gcUsedMB:Float = 0;
      var gcReservedMB:Float = 0;
      try
      {
        gcUsedMB = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0;
        gcReservedMB = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_RESERVED) / 1048576.0;
      }
      catch (e:Dynamic) {}

      PsychLuaManager.fileLog('[probe] FRAME SPIKE ${flixel.math.FlxMath.roundDecimal(perfFrameMsNow, 0)}ms '
        + '(super ${flixel.math.FlxMath.roundDecimal(perfSuperMs, 0)}ms) '
        + 'at songPos ${Std.int(Conductor.instance?.songPosition ?? 0)}ms, '
        + 'conductor ${flixel.math.FlxMath.roundDecimal(perfSegConductor, 0)}ms, '
        + 'events ${flixel.math.FlxMath.roundDecimal(perfSegEvents, 0)}ms, '
        + 'notes ${flixel.math.FlxMath.roundDecimal(perfSegNotes, 0)}ms, '
        + 'misc ${flixel.math.FlxMath.roundDecimal(perfSegMisc, 0)}ms, '
        + 'lua ${flixel.math.FlxMath.roundDecimal(PsychLuaManager.perfLuaMs, 0)}ms, '
        + 'gc ${flixel.math.FlxMath.roundDecimal(gcUsedMB, 0)}/${flixel.math.FlxMath.roundDecimal(gcReservedMB, 0)}MB');
    }

    perfFrameMs += perfFrameMsNow;
    perfSuperWindowMs += perfSuperMs;
    perfLuaWindowMs += PsychLuaManager.perfLuaMs;
    perfFrameCount++;
    // 600 帧（约 5 秒）一报：探针行是"唯一行"，每条都会写日志文件，太密会自己造成周期性掉帧。
    if (perfFrameCount >= 600)
    {
      var gcUsedMB:Float = 0;
      var gcReservedMB:Float = 0;
      try
      {
        gcUsedMB = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0;
        gcReservedMB = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_RESERVED) / 1048576.0;
      }
      catch (e:Dynamic) {}

      PsychLuaManager.fileLog('[probe] perf: update avg ${flixel.math.FlxMath.roundDecimal(perfFrameMs / perfFrameCount, 2)}ms, '
        + 'super avg ${flixel.math.FlxMath.roundDecimal(perfSuperWindowMs / perfFrameCount, 2)}ms, '
        + 'lua avg ${flixel.math.FlxMath.roundDecimal(perfLuaWindowMs / perfFrameCount, 2)}ms over $perfFrameCount frames, '
        + 'gc ${flixel.math.FlxMath.roundDecimal(gcUsedMB, 0)}/${flixel.math.FlxMath.roundDecimal(gcReservedMB, 0)}MB');
      perfFrameMs = 0;
      perfSuperWindowMs = 0;
      perfLuaWindowMs = 0;
      perfFrameCount = 0;
    }
    #end
  }

  #if sys
  static var perfFrameMs:Float = 0;
  static var perfSuperWindowMs:Float = 0;
  static var perfLuaWindowMs:Float = 0;
  static var perfFrameCount:Int = 0;
  static var perfDrawMs:Float = 0;
  static var perfDrawCount:Int = 0;
  #end

  #if sys
  override public function draw():Void
  {
    var perfDrawStart:Float = haxe.Timer.stamp();
    super.draw();
    var perfDrawNow:Float = (haxe.Timer.stamp() - perfDrawStart) * 1000.0;

    // The update probe cannot see render-side costs (video frames, huge Lua sprites, texture
    // uploads) - a sustained fps "cliff" with update avg ~1ms is exactly the blind spot.
    if (perfDrawNow > 300.0)
    {
      var gcUsedMB:Float = 0;
      try
      {
        gcUsedMB = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0;
      }
      catch (e:Dynamic) {}
      PsychLuaManager.fileLog('[probe] DRAW SPIKE ${flixel.math.FlxMath.roundDecimal(perfDrawNow, 0)}ms at songPos ${Std.int(Conductor.instance?.songPosition ?? 0)}ms, '
        + 'gc ${flixel.math.FlxMath.roundDecimal(gcUsedMB, 0)}MB');
    }
    perfDrawMs += perfDrawNow;
    perfDrawCount++;
    if (perfDrawCount >= 600)
    {
      PsychLuaManager.fileLog('[probe] perf: draw avg ${flixel.math.FlxMath.roundDecimal(perfDrawMs / perfDrawCount, 2)}ms over $perfDrawCount frames');
      perfDrawMs = 0;
      perfDrawCount = 0;
    }
  }
  #end

  /**
     * Pause the game.
     * @param mode Which set of pause menu options to display (distinguishes between standard, charting, and cutscene)
     * @param lostFocus Whether the game paused because the window lost focus
     */
  function pause(mode:PauseMode = Standard, lostFocus:Bool = false):Void
  {
    if (!mayPauseGame || justUnpaused || isGamePaused || isPlayerDying || isSongEnd) return;

    // Psych 的 `game.openPauseMenu`：脚本整体替换的暂停入口（返回 false/nil 即禁用暂停）。
    if (mode == Standard && openPauseMenu != null)
    {
      var overrideResult:Dynamic = openPauseMenu();
      if (overrideResult == null || overrideResult == false) return;
    }

    switch (mode)
    {
      case Conversation:
        preparePauseUI();
        markNetPaused();

        final event = new PauseScriptEvent(false);
        dispatchEvent(event);

        if (!event.eventCanceled) openPauseSubState(Conversation, camPause, lostFocus, () -> currentConversation?.pauseMusic());

      case Cutscene:
        preparePauseUI();
        markNetPaused();

        final event = new PauseScriptEvent(false);
        dispatchEvent(event);

        if (!event.eventCanceled) openPauseSubState(Cutscene, camPause, lostFocus, () -> VideoCutscene.pauseVideo());

      default: // also known as standard
        if (!isInCountdown || isInCutscene) return;

        markNetPaused();

        Countdown.pauseCountdown();
        preparePauseUI();

        final event = new PauseScriptEvent(FlxG.random.bool(1 / 1000 * 100));
        dispatchEvent(event);

        if (!event.eventCanceled)
        {
          persistentUpdate = false;
          persistentDraw = true;

          if (!isSubState && event.gitaroo)
          {
            if (currentStage != null) this.remove(currentStage);
            FlxG.switchState(() -> new GitarooPause(lastParams));
          }
          else
          {
            var boyfriendPos:FlxPoint = new FlxPoint(0, 0);

            // Prevent the game from crashing if Boyfriend isn't present.
            if (currentStage != null && currentStage.getBoyfriend() != null)
            {
              boyfriendPos = currentStage.getBoyfriend().getScreenPosition();
            }

            // A Psych script returning `Function_Stop` from `onPause` takes the pause over
            // (usually to open its own `openCustomSubstate` pause screen right after).
            if (!funkin.modding.psych.PsychLuaManager.onPause())
            {
              openPauseSubState(isChartingMode ? Charting : Standard, camPause, lostFocus);
            }
          }

          #if FEATURE_DISCORD_RPC
          DiscordClient.instance.setPresence({
            details: 'Paused - ${buildDiscordRPCDetails()}',
            state: buildDiscordRPCState(),
            largeImageKey: discordRPCAlbum,
            smallImageKey: discordRPCIcon
          });
          #end
        }
    }
  }

  function preparePauseUI():Void
  {
    #if mobile
    FlxTween.cancelTweensOf(pauseButton);
    FlxTween.cancelTweensOf(pauseCircle);
    pauseButton.alpha = 0;
    pauseCircle.alpha = 0;
    if (hitbox != null) hitbox.visible = false;
    #end
  }

  function openPauseSubState(mode:PauseMode, cam:FlxCamera, lostFocus:Bool = false, ?onPause:Void->Void):Void
  {
    final pauseSubState = new PauseSubState({mode: mode, lostFocus: lostFocus}, onPause);
    // 这两行原来写着 `skipNextTransIn/Out = true`，但下面开的是 `MusicBeatSubState`
    // （→ `FlxSubState` → `FlxState`，整条线没有 `transitionIn()`）。静态标记不会被
    // 它消费，只会漏给下一个创建出来的 `MusicBeatState`——表现是「退歌回主菜单时
    // 黑场淡入被莫名跳过」。这里本来就没有黑场要压（帘幕负责遮）。
    pauseSubState.camera = cam;
    persistentUpdate = false;
    shouldSubstatePause = true;
    openSubState(pauseSubState);
  }

  function moveToGameOver():Void
  {
    // Reset and update a bunch of values in advance for the transition back from the game over substate.
    playerStrumline.clean();
    opponentStrumline.clean();

    vwooshTimer.cancel();

    songScore = 0.0;
    updateScoreText();

    health = Constants.HEALTH_STARTING;
    healthLerp = health;

    healthBar.value = healthLerp;

    if (!isMinimalMode)
    {
      iconP1?.updatePosition();
      iconP2?.updatePosition();
    }

    isGameOverState = true;
    shouldSubstatePause = true;

    // A Psych song script can react to (or, by returning `Function_Stop`, take over) the game-over
    // screen - for example the Eight Feet Tall script pins the zoom here.
    if (funkin.modding.psych.PsychLuaManager.onGameOver()) return;

    // Transition to the game over substate.
    var gameOverSubState = new GameOverSubState({
      isChartingMode: isChartingMode,
      transparent: persistentDraw
    });
    // 这两行原来写着 `skipNextTransIn/Out = true`，但下面开的是 `MusicBeatSubState`
    // （→ `FlxSubState` → `FlxState`，整条线没有 `transitionIn()`）。静态标记不会被
    // 它消费，只会漏给下一个创建出来的 `MusicBeatState`——表现是「退歌回主菜单时
    // 黑场淡入被莫名跳过」。这里本来就没有黑场要压（帘幕负责遮）。
    openSubState(gameOverSubState);
  }

  function processSongEvents():Void
  {
    // Query and activate song events.
    // TODO: Check that these work appropriately even when songPosition is less than 0, to play events during countdown.
    if (songEvents.length > 0)
    {
      var songEventsToActivate:Array<SongEventData> = SongEventRegistry.queryEvents(songEvents, Conductor.instance.songPosition);

      if (songEventsToActivate.length > 0)
      {
        trace('Found ${songEventsToActivate.length} event(s) to activate.');
        for (event in songEventsToActivate)
        {
          // If an event is trying to play, but it's over 1 second old, skip it.
          // EXCEPTION - Psych events fire whenever their time has passed, no matter how late
          // (`source-p` PlayState checks `songPosition >= event.strumTime` only): a stutter or a
          // pause-resume must not drop a `Play Animation` / custom mod event, or the modchart's
          // state (mode toggles, poses, fades) desyncs from the song from that point on. Kinds the
          // V-Slice registry does not know belong to the Psych compatibility layer.
          var eventAge:Float = Conductor.instance.songPosition - event.time;
          if (eventAge > 1000)
          {
            var eventHandler:Null<SongEvent> = SongEventRegistry.getEvent(event.eventKind);
            if (eventHandler != null && !eventHandler.processOldEvents)
            {
              // Setting `event.processOldEvents = true` allows events to be handled even if they are old.
              event.activated = true;
              continue;
            }
          };

          var eventEvent:SongEventScriptEvent = new SongEventScriptEvent(event);
          dispatchEvent(eventEvent);

          // Calling event.cancelEvent() skips the event. Neat!
          if (!eventEvent.eventCanceled && !shouldSubstatePause)
          {
            // Psych events (a Psych mod's chart, and every `custom_events/<name>.lua` it ships)
            // are handled by the compatibility layer; V-Slice's own events go to the registry.
            if (!funkin.modding.psych.PsychEventBridge.dispatch(this, event))
            {
              SongEventRegistry.handleEvent(event);
            }

            // Psych also hands every event to Lua's `onEvent`, which is how a custom event reaches
            // the script that implements it. The call starts that script the first time it sees
            // the name, exactly like Psych's `eventPushed`.
            funkin.modding.psych.PsychLuaManager.onEvent(event.eventKind, funkin.modding.psych.PsychEventBridge.readValue(event, 'value1'),
              funkin.modding.psych.PsychEventBridge.readValue(event, 'value2'), event.time);
          }
        }
      }
    }
  }

  public override function dispatchEvent(event:ScriptEvent):Void
  {
    // ORDER: Module, Song, Events, Notes, Stage, Conversation, Characters
    // Modules should get the first chance to cancel the event.

    // super.dispatchEvent(event) dispatches event to module scripts.
    super.dispatchEvent(event);
    // Dispatch event to song script.
    ScriptEventDispatcher.callEvent(currentSong, event);

    // Dispatch event to event notes
    if (songEvents != null && songEvents.length > 0) SongEventRegistry.callEvent(event);

    // Dispatch event to note kind scripts
    NoteKindManager.callEvent(event);

    // Dispatch event to stage script.
    ScriptEventDispatcher.callEvent(currentStage, event);

    // Dispatch event to conversation script.
    ScriptEventDispatcher.callEvent(currentConversation, event);

    // Dispatch event to character script(s).
    if (currentStage != null) currentStage.dispatchToCharacters(event);
  }

  /**
     * Function called before opening a new substate.
     * @param subState The substate to open.
     */
  public override function openSubState(subState:FlxSubState):Void
  {
    if (shouldSubstatePause)
    {
      // Pause the music.
      if (FlxG.sound.music != null)
      {
        if (FlxG.sound.music.playing)
        {
          FlxG.sound.music.pause();
          musicPausedBySubState = true;
        }

        // Pause any sounds that are playing and keep track of them.
        // Vocals are also paused here but are not included as they are handled separately.
        if (Std.isOfType(subState, PauseSubState))
        {
          FlxG.sound.list.forEachAlive(function(sound:FlxSound)
          {
            if (!sound.active || sound == FlxG.sound.music) return;
            // In case it's a scheduled sound
            if (Std.isOfType(sound, FunkinSound))
            {
              var funkinSound:FunkinSound = cast sound;
              if (funkinSound != null && !funkinSound.isPlaying) return;
            }
            if (!sound.playing && sound.time >= 0) return;
            sound.pause();
            soundsPausedBySubState.add(sound);
          });

          vocals?.forEach(function(voice:FunkinSound)
          {
            soundsPausedBySubState.remove(voice);
          });
        }
        else
        {
          vocals?.pause();
        }
      }

      if (!vwooshTimer.finished) vwooshTimer.active = false;

      // Pause camera tweening, and keep track of which tweens we pause.
      if (cameraFollowTween != null && cameraFollowTween.active)
      {
        cameraFollowTween.active = false;
        cameraTweensPausedBySubState.add(cameraFollowTween);
      }

      if (cameraZoomTween != null && cameraZoomTween.active)
      {
        cameraZoomTween.active = false;
        cameraTweensPausedBySubState.add(cameraZoomTween);
      }

      // Icons should not bop while the game is paused.
      if (iconP1 != null && iconP1.bopTween != null) iconP1.bopTween.active = false;
      if (iconP2 != null && iconP2.bopTween != null) iconP2.bopTween.active = false;

      // Pause camera follow
      FlxG.camera.followLerp = 0;

      for (tween in scrollSpeedTweens)
      {
        if (tween != null && tween.active)
        {
          tween.active = false;
          cameraTweensPausedBySubState.add(tween);
        }
      }
    }

    super.openSubState(subState);
  }

  /**
     * Function called before closing the current substate.
     * @param subState
     */
  public override function closeSubState():Void
  {
    if (shouldSubstatePause)
    {
      shouldSubstatePause = false;
      var event:ScriptEvent = new ScriptEvent(RESUME, true);

      dispatchEvent(event);

      if (event.eventCanceled) return;

      // Pause any sounds that are playing and keep track of them.
      // Vocals are also paused here but are not included as they are handled separately.
      if (!isGameOverState)
      {
        FlxG.sound.list.forEachAlive(function(sound:FlxSound)
        {
          if (!sound.active || sound == FlxG.sound.music) return;
          // In case it's a scheduled sound
          if (Std.isOfType(sound, FunkinSound))
          {
            var funkinSound:FunkinSound = cast sound;
            if (funkinSound != null && !funkinSound.isPlaying) return;
          }
          if (!sound.playing && sound.time >= 0) return;
          sound.pause();
          soundsPausedBySubState.add(sound);
        });

        vocals?.forEach(function(voice:FunkinSound)
        {
          soundsPausedBySubState.remove(voice);
        });
      }
      else
      {
        vocals?.pause();
      }

      // Resume vwooshTimer
      if (!vwooshTimer.finished) vwooshTimer.active = true;

      // Resume music if we paused it.
      if (musicPausedBySubState)
      {
        if (FlxG.sound.music != null) FlxG.sound.music.play();
        musicPausedBySubState = false;
      }

      // The logic here is that if this sound doesn't auto-destroy
      // then it's gonna be reused somewhere, so we just stop it instead.
      forEachPausedSound(s -> needsReset ? (s.autoDestroy ? s.destroy() : s.stop()) : s.resume());

      // Resume camera tweens if we paused any.
      for (camTween in cameraTweensPausedBySubState)
      {
        camTween.active = true;
      }
      cameraTweensPausedBySubState.clear();

      if (iconP1 != null && iconP1.bopTween != null) iconP1.bopTween.active = true;
      if (iconP2 != null && iconP2.bopTween != null) iconP2.bopTween.active = true;

      // Resume camera follow
      FlxG.camera.followLerp = Constants.DEFAULT_CAMERA_FOLLOW_RATE;

      if (currentConversation != null)
      {
        currentConversation.resumeMusic();
      }

      // Re-sync vocals.
      if (FlxG.sound.music != null && !startingSong && !isInCutscene) resyncVocals();

      // Resume the countdown.
      Countdown.resumeCountdown();

      #if FEATURE_DISCORD_RPC
      if (Conductor.instance.songPosition > 0)
      {
        // DiscordClient.changePresence(detailsText, '${currentChart.songName} ($discordRPCDifficulty)', discordRPCIcon, true,
        //   currentSongLengthMs - Conductor.instance.songPosition);
        DiscordClient.instance.setPresence({
          state: buildDiscordRPCState(),
          details: buildDiscordRPCDetails(),

          largeImageKey: discordRPCAlbum,
          smallImageKey: discordRPCIcon
        });
      }
      else
      {
        DiscordClient.instance.setPresence({
          state: buildDiscordRPCState(),
          details: buildDiscordRPCDetails(),

          largeImageKey: discordRPCAlbum,
          smallImageKey: discordRPCIcon
        });
      }
      #end

      justUnpaused = true;

      #if sys
      // 联机：本机恢复要通知对方；对方触发的恢复不再回发。
      if (netReady && funkin.net.NetSession.connected && !netPauseFromPeer && !isGameOverState)
        funkin.net.NetSession.setPaused(false);
      #end

      // Psych's `onResume`: the pause screen is gone and the song is running again. The game-over
      // substate closes through this same path but is not a resume, hence the guard.
      if (!isGameOverState) callPsychLua('onResume', []);
    }
    isGameOverState = false;

    super.closeSubState();
  }

  /**
     * Function called when the game window gains focus.
     */
  public override function onFocus():Void
  {
    if (VideoCutscene.isPlaying() #if !mobile && Preferences.autoPause #end && isGamePaused) VideoCutscene.pauseVideo();
    #if html5
    else if (Preferences.autoPause) VideoCutscene.resumeVideo();
    #end

    #if FEATURE_DISCORD_RPC
    if (health > Constants.HEALTH_MIN && !isGamePaused && Preferences.autoPause)
    {
      if (Conductor.instance.songPosition > 0.0)
      {
        DiscordClient.instance.setPresence({
          state: buildDiscordRPCState(),
          details: buildDiscordRPCDetails(),

          largeImageKey: discordRPCAlbum,
          smallImageKey: discordRPCIcon
        });
      }
      else
      {
        DiscordClient.instance.setPresence({
          state: buildDiscordRPCState(),
          details: buildDiscordRPCDetails(),

          largeImageKey: discordRPCAlbum,
          smallImageKey: discordRPCIcon
        });
        // DiscordClient.changePresence(detailsText, '${currentChart.songName} ($discordRPCDifficulty)', discordRPCIcon, true,
        //   currentSongLengthMs - Conductor.instance.songPosition);
      }
    }
    #end

    super.onFocus();
  }

  /**
     * Function called when the game window loses focus.
     */
  public override function onFocusLost():Void
  {
    #if html5
    if (Preferences.autoPause) VideoCutscene.pauseVideo();
    #end

    #if FEATURE_DISCORD_RPC
    if (health > Constants.HEALTH_MIN && !isGamePaused && Preferences.autoPause)
    {
      DiscordClient.instance.setPresence({
        state: buildDiscordRPCState(),
        details: buildDiscordRPCDetails(),

        largeImageKey: discordRPCAlbum,
        smallImageKey: discordRPCIcon
      });
    }
    #end

    // if else if else if else if else if else AAAAAAAAAAAAAAAAAAAAAAA
    if (!isGamePaused #if !mobile && Preferences.autoPause #end)
    {
      if (currentConversation != null)
      {
        pause(Conversation, true);
      }
      else if (VideoCutscene.isPlaying())
      {
        pause(Cutscene, true);
      }
      else
      {
        pause(true);
      }
    }
    super.onFocusLost();
  }

  /**
     * Call this by pressing F5 on a debug build.
     */
  override function reloadAssets():Void
  {
    performCleanup();

    // `performCleanup()` clears the static reference to this state
    // scripts might still need it, so we set it back to `this`
    instance = this;

    funkin.modding.PolymodHandler.forceReloadAssets();
    if (lastParams == null)
    {
      throw "No lastParams to refer to";
    }
    lastParams.targetSong = SongRegistry.instance.fetchEntry(currentSong.id,
      {variation: currentVariation}) ?? throw "Could not load current song from ID. This shouldn't happen!";
    LoadingState.loadPlayState(lastParams);
  }

  override function stepHit():Bool
  {
    if (criticalFailure || !initialized) return false;

    // super.stepHit() returns false if a module cancelled the event.
    if (!super.stepHit()) return false;

    if (isGamePaused) return false;

    iconP1?.onStepHit(Std.int(Conductor.instance.currentStep));
    iconP2?.onStepHit(Std.int(Conductor.instance.currentStep));

    // Psych's `onStepHit` gets the step count.
    callPsychLua('onStepHit', [Conductor.instance.currentStep]);

    // A Psych section is 16 steps; `onSectionHit(sectionIndex)` fires on the first step of each.
    if (Conductor.instance.currentStep % 16 == 0)
    {
      callPsychLua('onSectionHit', [Math.floor(Conductor.instance.currentStep / 16)]);
    }

    // Only bop camera if zoom level is below 135%
    // This is an arbitrary number chosen so that the camera doesn't move insanely far in when the bop speed is fast.
    final MAX_RELATIVE_CAM_ZOOM:Float = 1.35;

    if (Preferences.zoomCamera
      && camHUD.zoom < (MAX_RELATIVE_CAM_ZOOM * defaultHUDCameraZoom)
      && cameraZoomRate > 0
      && (Conductor.instance.currentStep + cameraZoomRateOffset * Constants.STEPS_PER_BEAT) % (cameraZoomRate * Constants.STEPS_PER_BEAT) == 0)
    {
      // Set zoom multiplier for camera bop.
      cameraBopMultiplier = cameraBopIntensity;
      // HUD camera zoom still uses old system. To change. (+3%)
      camHUD.zoom += hudCameraZoomIntensity * defaultHUDCameraZoom;
    }
    // trace('Not bopping camera: ${FlxG.camera.zoom} < ${(1.35 * defaultCameraZoom)} && ${cameraZoomRate} > 0 && ${Conductor.instance.currentBeat} % ${cameraZoomRate} == ${Conductor.instance.currentBeat % cameraZoomRate}}');

    // Try to call hold note haptics each step hit. Works if atleast one note status is NoteStatus.isHoldNotePressed.
    playerStrumline.noteVibrations.tryHoldNoteVibration();

    return true;
  }

  override function beatHit():Bool
  {
    if (criticalFailure || !initialized) return false;

    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    if (isGamePaused) return false;

    if (generatedMusic)
    {
      // TODO: Sort more efficiently, or less often, to improve performance.
      // activeNotes.sort(SortUtil.byStrumtime, FlxSort.DESCENDING);
    }

    if (FlxG.sound.music != null)
    {
      var correctSync:Float = Math.min(FlxG.sound.music.length, Math.max(0, Conductor.instance.songPosition - Conductor.instance.combinedOffset));
      var playerVoicesError:Float = 0;
      var opponentVoicesError:Float = 0;
      if (vocals != null && vocals.playing)
      {
        @:nullSafety(Off)
        @:privateAccess // todo: maybe make the groups public :thinking:
        {
          vocals.playerVoices?.forEachAlive(function(voice:FunkinSound)
          {
            var currentRawVoiceTime:Float = voice.time + vocals.playerVoicesOffset;
            if (Math.abs(currentRawVoiceTime - correctSync) > Math.abs(playerVoicesError)) playerVoicesError = currentRawVoiceTime - correctSync;
          });

          vocals.opponentVoices?.forEachAlive(function(voice:FunkinSound)
          {
            var currentRawVoiceTime:Float = voice.time + vocals.opponentVoicesOffset;
            if (Math.abs(currentRawVoiceTime - correctSync) > Math.abs(opponentVoicesError)) opponentVoicesError = currentRawVoiceTime - correctSync;
          });
        }
      }

      if (!startingSong
        && (Math.abs(FlxG.sound.music.time - correctSync) > RESYNC_THRESHOLD
          || Math.abs(playerVoicesError) > RESYNC_THRESHOLD
          || Math.abs(opponentVoicesError) > RESYNC_THRESHOLD))
      {
        trace("VOCALS NEED RESYNC");
        if (vocals != null)
        {
          trace(playerVoicesError);
          trace(opponentVoicesError);
        }
        trace(FlxG.sound.music.time);
        trace(correctSync);
        resyncVocals();
      }
    }

    if (playerStrumline != null) playerStrumline.onBeatHit();
    if (opponentStrumline != null) opponentStrumline.onBeatHit();

    // Psych's `onBeatHit` gets the beat count.
    callPsychLua('onBeatHit', [Conductor.instance.currentBeat]);

    return true;
  }

  /** Replay.update 用：歌曲正式开唱后才开始按帧注入输入（倒计时里不操作）。 */
  public function songStartedForReplay():Bool
  {
    return initialized && !startingSong && !isSongEnd && !isGamePaused;
  }

  /** 回放帧：按下某条轨道。 */
  public function replayPress(lane:Int):Void
  {
    inputPressQueue.push({
      noteDirection: cast lane,
      timestamp: PreciseInputManager.getCurrentTimestamp(),
      keyCode: 1000 + lane
    });
  }

  /** 回放帧：松开某条轨道。 */
  public function replayRelease(lane:Int):Void
  {
    inputReleaseQueue.push({
      noteDirection: cast lane,
      timestamp: PreciseInputManager.getCurrentTimestamp(),
      keyCode: 1000 + lane
    });
  }

  /**
   * 把本局输入与成绩写成回放（`.rsd` + `.txt`）。
   * 练习/自动游玩/正在看回放时不保存，避免污染回放列表。
   */
  function saveReplayRecord():Void
  {
    if (replay == null || replayMode || isPracticeMode || isBotPlayMode) return;

    final t = Highscore.tallies;
    final total:Int = t.totalNotes > 0 ? t.totalNotes : (t.totalNotesHit + t.missed);
    var percent:Float = total > 0 ? (t.sick + t.good - t.missed) / total : 0;
    if (percent < 0) percent = 0;
    if (percent > 1) percent = 1;

    var songSpeed:Float = 1.0;
    try
    {
      songSpeed = Preferences.getSongScrollSpeed(Preferences.songScrollSpeedKey(currentSong?.id, currentVariation));
    }
    catch (e:Dynamic) {}

    final modDir:String = PsychModHandler.psychSongModFolder(currentSong?.id) ?? 'originFunkin';

    final record:StateRecord = {
      songId: currentSong?.id ?? '',
      songName: currentSong?.id ?? '',
      difficulty: currentDifficulty,
      variation: currentVariation,
      playDate: Date.now().toString(),
      modDir: modDir,
      songLength: FlxG.sound.music != null ? FlxG.sound.music.length : 0,
      songSpeed: songSpeed,
      playbackRate: playbackRate,
      healthGain: healthGainMult,
      healthLoss: healthLossMult,
      cpuControlled: isBotPlayMode,
      practiceMode: isPracticeMode,
      instakillOnMiss: instakillOnMiss,
      playOpponent: false,
      flipChart: mirrorSongData,
      songScore: Std.int(songScore),
      ratingPercent: percent,
      ratingFC: t.missed == 0 ? 'FC' : (t.missed <= 10 ? 'SDCB' : 'SDG'),
      songHits: t.sick + t.good + t.bad + t.shit,
      highestCombo: t.maxCombo,
      songMisses: t.missed,
      hitMapTime: [],
      hitMapMs: [],
      replayVersion: 2,
      sickCount: t.sick,
      goodCount: t.good,
      badCount: t.bad,
      shitCount: t.shit,
      mania: 4,
      safeFrames: 10,
      ratingOffset: 0,
      noteOffset: 0,
      botPlay: isBotPlayMode,
      gameplaySettingsJson: ''
    };

    replay.savePlayRecord(record);
  }

  public override function destroy():Void
  {
    performCleanup();

    // 回放会临时覆盖单曲速度/播放倍率，退出时一定要还原。
    Replay.restoreSettings();
    if (replayMode)
    {
      replayMode = false;
      Replay.preparedPath = null;
    }

    // Psych's `onDestroy` runs as the song's state goes away.
    callPsychLua('onDestroy', []);
    // Psych 1.0's `onDestroyPost`, after the scripts have been told about the teardown.
    callPsychLua('onDestroyPost', []);

    // 摘掉本曲贴上去的全屏 shader：相机是 `GameOverSubState` 之类会接着用的对象，
    // 留着滤镜会让「死了还在染色」这种怪现象跟到下个界面。
    if (songShaderBinding != null)
    {
      songShaderBinding.clear();
      songShaderBinding = null;
    }

    // 脚本建的 3D 场景同理：`Flx3DCamera` 把 away3d 的 `View3D` 直接挂到 `FlxG.stage` 上，
    // 不主动摘的话它比 State 活得久 —— 回到菜单还能看见那个方块，而且显存不回收。
    funkin.modding.psych.Psych3D.clear();

    #if sys
    // 联机回调指向本 State 的方法；State 销毁后必须撤掉，
    // 否则菜单里一次 `shutdown()` 会回调到已经死掉的分数牌上。
    funkin.net.NetSession.onNoteHit = null;
    funkin.net.NetSession.onPeerScore = null;
    funkin.net.NetSession.onOpponentScore = null;
    funkin.net.NetSession.onDisconnect = null;
    funkin.net.NetSession.onSongRequest = null;
    funkin.net.NetSession.onOpponentKey = null;
    funkin.net.NetSession.onTimeSync = null;
    funkin.net.NetSession.onHealth = null;
    funkin.net.NetSession.onPeerPause = null;
    funkin.net.NetSession.onPeerResume = null;
    funkin.net.NetSession.onChat = null;
    netReady = false;

    funkin.modding.psych.PsychLuaManager.destroy();
    // 这一场的「脚本选择」清单到这里作废：它只对刚刚结束的那首歌有效。
    // 不撤销的话，下一次在选歌界面加载全局脚本会被上一首的静音规则过滤掉。
    funkin.modding.script.SongScriptPlan.end();
    #end

    #if mobile
    // Syncing allowScreenTimeout with Preferences option.
    lime.system.System.allowScreenTimeout = Preferences.screenTimeout;
    #end

    #if !mobile
    FlxG.autoPause = Preferences.autoPause;
    #end

    super.destroy();
  }

  public override function initConsoleHelpers():Void
  {
    FlxG.console.registerFunction("debugUnbindCameraZoom", () ->
    {
      debugUnbindCameraZoom = !debugUnbindCameraZoom;
    });
  };

  /**
     * Initializes the game and HUD cameras.
     */
  function initCameras():Void
  {
    camGame.bgColor = BACKGROUND_COLOR; // Show a pink background behind the stage.
    camHUD.bgColor.alpha = 0; // Show the game scene behind the camera.
    camOther.bgColor.alpha = 0; // Show the game scene behind the camera.
    camCutscene.bgColor.alpha = 0; // Show the game scene behind the camera.
    camCutouts.setPosition((FlxG.width - FlxG.initialWidth) / 2, (FlxG.height - FlxG.initialHeight) / 2);
    camCutouts.setSize(FlxG.initialWidth, FlxG.initialHeight);
    camCutouts.bgColor.alpha = 0; // Show the game scene behind the camera.
    if (Preferences.subtitles) camSubtitles.bgColor.alpha = 0; // Show the game scene behind the camera.
    camPause.bgColor.alpha = 0; // Show the game scene behind the camera.
    camTransition.bgColor.alpha = 0;

    FlxG.cameras.reset(camGame);
    FlxG.cameras.add(camHUD, false);
    FlxG.cameras.add(camOther, false);
    FlxG.cameras.add(camCutscene, false);
    FlxG.cameras.add(camCutouts, false);
    if (Preferences.subtitles) FlxG.cameras.add(camSubtitles, false);
    FlxG.cameras.add(camTransition, false);
    FlxG.cameras.add(camPause, false);

    // Configure camera follow point.
    if (previousCameraFollowPoint != null)
    {
      cameraFollowPoint.setPosition(previousCameraFollowPoint.x, previousCameraFollowPoint.y);
      previousCameraFollowPoint = null;
    }
    add(cameraFollowPoint);
  }

  /**
     * Initializes the health bar on the HUD.
     */
  function initHealthBar():Void
  {
    final isDownscroll:Bool = isDownscrollActive();

    var healthBarYPos:Float = isDownscroll ? FlxG.height * 0.1 : FlxG.height * 0.9;

    compactHealthBar = Preferences.healthBarStyle == 'compact';

    healthBarBG.y = healthBarYPos;
    healthBarBG.screenCenter(X);
    healthBarBG.scrollFactor.set(0, 0);
    healthBarBG.zIndex = 800;
    add(healthBarBG);

    healthBar.x = healthBarBG.x + 4;
    healthBar.y = healthBarBG.y + 4;
    healthBar.parent = this;
    healthBar.parentVariable = 'healthLerp';
    healthBar.scrollFactor.set();
    healthBar.createFilledBar(Constants.COLOR_HEALTH_BAR_RED, Constants.COLOR_HEALTH_BAR_GREEN);
    healthBar.zIndex = 801;
    add(healthBar);

    if (compactHealthBar)
    {
      // 精简样式：血条本体不画（对象保留，脚本/头像定位仍读它的坐标），两侧头像保留，
      // 中间改用两段文字分别显示玩家（右）和对手（左）的血量。
      healthBarBG.visible = false;
      healthBar.visible = false;

      final textWidth:Float = FlxG.width * 0.22;
      healthTextOpponent = new FlxText(FlxG.width / 2 - textWidth - 16, 0, textWidth, '');
      healthTextOpponent.setFormat(Paths.UI_FONT_PATH, 24, FlxColor.LIME, "right", OUTLINE, FlxColor.BLACK);
      healthTextOpponent.borderSize = 2;
      healthTextOpponent.scrollFactor.set();
      healthTextOpponent.y = healthBarBG.y + (healthBarBG.height - healthTextOpponent.height) / 2;
      healthTextOpponent.zIndex = 802;
      add(healthTextOpponent);
      healthTextOpponent.cameras = [camHUD];

      healthTextPlayer = new FlxText(FlxG.width / 2 + 16, 0, textWidth, '');
      healthTextPlayer.setFormat(Paths.UI_FONT_PATH, 24, FlxColor.LIME, "left", OUTLINE, FlxColor.BLACK);
      healthTextPlayer.borderSize = 2;
      healthTextPlayer.scrollFactor.set();
      healthTextPlayer.y = healthTextOpponent.y;
      healthTextPlayer.zIndex = 802;
      add(healthTextPlayer);
      healthTextPlayer.cameras = [camHUD];
    }

    // Psych 式分数栏：整行居中贴在血条下方（对应 `source-p/states/PlayState.hx:550` 的 scoreTxt）。
    // 文本由 updateScoreText() 拼成「得分 | 失误 | 评级 (准确率%) - FC」，命中时整行弹一下。
    scoreText.x = 0;
    scoreText.y = healthBarBG.y + 40;
    scoreText.fieldWidth = FlxG.width;
    scoreText.font = Paths.UI_FONT_PATH;
    scoreText.size = 20;
    scoreText.color = FlxColor.WHITE;
    scoreText.alignment = CENTER;
    scoreText.borderStyle = OUTLINE;
    scoreText.borderColor = FlxColor.BLACK;
    scoreText.borderSize = 1.25;
    scoreText.letterSpacing = -1;
    scoreText.scrollFactor.set();
    scoreText.zIndex = 802;
    // 弹跳靠缩放整行：FlxText 的 origin 默认在左上角，不挪到水平中心的话整行会往右窜。
    scoreText.origin.set(FlxG.width * 0.5, 0);
    add(scoreText);

    // Move the health bar to the HUD camera.
    healthBar.cameras = [camHUD];
    healthBarBG.cameras = [camHUD];
    scoreText.cameras = [camHUD];

    // Create subtitles if they are enabled.
    if (Preferences.subtitles)
    {
      final isDownscroll:Bool = isDownscrollActive();

      final subtitlesAlignment:SubtitlesAlignment = isDownscroll ? SubtitlesAlignment.SUBTITLES_TOP : SubtitlesAlignment.SUBTITLES_BOTTOM;
      subtitles = new Subtitles(0, 139, subtitlesAlignment);
      subtitles.zIndex = 10000;
      add(subtitles);

      subtitles.cameras = [camSubtitles];
    }
  }

  /**
     * Initializes the in-song time bar on the HUD. The clock is drawn *inside* the track frame,
     * vertically centred, so it reads as a single compact progress widget.
     * Style: Preferences.timeBarType (`Time Left` / `Time Elapsed` / `Song Name` / `Disabled`).
     */
  function initSongProgressBar():Void
  {
    final barType:String = Preferences.timeBarType;
    if (barType == 'Disabled') return;

    final isDownscroll:Bool = isDownscrollActive();

    // Psych 把时间条放在血条的另一端：常规滚动在顶部、下落式在底部，因此永远不会和血条打架。
    final textY:Float = isDownscroll ? (FlxG.height - 74) : 8;

    // Psych 的 `images/timeBar.png` 是 300x20，居中后 x≈490。宽度别随便放大：mod 脚本会用
    // `getProperty('timeBar.x') - 440` 这类算式给自己的 HUD 定位，尺寸跑偏位置就跟着偏。
    final barWidth:Int = 300;
    // 扁平化：轨道 14px（8px 实测偏细），只留「底轨 + 主题色填充」两层，无外框。
    final barHeight:Int = 14;
    // Psych 的 `timeBar.y = timeTxt.y + timeTxt.height / 4`，即紧贴大号时间文字的底部。
    final barY:Float = textY + (barType == 'Song Name' ? 34 : 40);

    // 扁平化：不再画外框，只留一层半透明深色底轨。
    songProgressBG = new FunkinSprite(0, barY);
    songProgressBG.makeGraphic(barWidth, barHeight, 0x66000000);
    songProgressBG.screenCenter(X);
    songProgressBG.scrollFactor.set(0, 0);
    songProgressBG.zIndex = 803;
    songProgressBG.alpha = 0;
    add(songProgressBG);

    songProgressLerp = 0;
    songProgressBar = new FlxBar(songProgressBG.x + 2, songProgressBG.y + 2, LEFT_TO_RIGHT, barWidth, barHeight, null, '', 0, 1);
    songProgressBar.parent = this;
    songProgressBar.parentVariable = 'songProgressLerp';
    // 扁平化：未播放=深色半透明，已播放=全局主题色（设置界面可调，见 Constants.COLOR_ACCENT）。
    songProgressBar.createFilledBar(0x44000000, Constants.COLOR_ACCENT);
    songProgressBar.setRange(0, 1);
    songProgressBar.numDivisions = 200;
    songProgressBar.scrollFactor.set(0, 0);
    songProgressBar.zIndex = 804;
    songProgressBar.alpha = 0;
    add(songProgressBar);

    // 时间直接画在条框内部、垂直居中（不再浮在条上方）。字号压到能塞进 20px 的轨道，
    // 白字 + 黑描边保证压在已播放的白色填充或黑色底上都读得清。
    // 条本身的位置和宽度都不动 —— mod 脚本会用 timeBar.x / timeBar.y 给自己的 HUD 定位。
    final clockSize:Int = 16;
    // 扁平化：时间文字移到条**上方**，并去掉描边（描边是最不扁平的元素）。
    songProgressText = new FlxText(songProgressBG.x, 0, barWidth, '', clockSize);
    songProgressText.setFormat(Paths.UI_FONT_PATH, clockSize, FlxColor.WHITE, CENTER);
    songProgressText.y = songProgressBG.y - clockSize - 4;
    songProgressText.scrollFactor.set(0, 0);
    songProgressText.zIndex = 805;
    songProgressText.alpha = 0;
    add(songProgressText);

    songProgressBG.cameras = [camHUD];
    songProgressBar.cameras = [camHUD];
    songProgressText.cameras = [camHUD];

    // 「只显示时间」模式：不画轨道，只保留一行 `1:23 / 3:45` 的文字。
    // 这样时间条本身完全隐去，观感最扁平，也适合不想被进度条占版的歌曲。
    if (barType == 'Time Only')
    {
      songProgressBG.visible = false;
      songProgressBar.visible = false;
      songProgressText.setFormat(Paths.UI_FONT_PATH, 24, FlxColor.WHITE, CENTER);
      songProgressText.y = textY + 6;
    }

    progressFadedIn = false;
    lastProgressSeconds = -1;
    lastProgressSongName = '';
  }

  /**
     * Per-frame time bar refresh, matching Psych's `updateTime` block:
     * progress comes straight from the conductor (no smoothing, so it never lags the audio)
     * and the label follows `Preferences.timeBarType`.
     */
  function updateSongProgressBar():Void
  {
    if (songProgressBar == null || songProgressBG == null) return;

    final barType:String = Preferences.timeBarType;
    final songLength:Float = FlxG.sound.music?.length ?? 0;

    // Psych reads the conductor, which is kept in sync with the audio channel; using the sound's
    // own clock here would drift from the notes by the audio offset.
    var songPos:Float = Conductor.instance.songPosition;
    if (songPos < 0) songPos = 0;

    songProgressLerp = (songLength > 0) ? FlxMath.bound(songPos / songLength, 0, 1) : 0;

    // Psych keeps the same number on `PlayState.songPercent` and mods read it from Lua
    // (`getProperty('songPercent')`) to time their own HUD. It was only ever computed locally, so
    // that read came back `nil` and the script's arithmetic aborted.
    songPercent = songProgressLerp;

    // Psych starts both at alpha 0 and fades them in over half a second once the song begins.
    if (!progressFadedIn && songPos > 0)
    {
      progressFadedIn = true;
      progressFadeTweens = [
        FlxTween.tween(songProgressBG, {alpha: 0.75}, 0.5, {ease: FlxEase.circOut}),
        FlxTween.tween(songProgressBar, {alpha: 1.0}, 0.5, {ease: FlxEase.circOut}),
        FlxTween.tween(songProgressText, {alpha: 1.0}, 0.5, {ease: FlxEase.circOut})
      ];
    }

    if (songProgressText == null) return;

    // Only touch the text when the second (or the song) actually changes. Building the string every
    // frame is a steady source of GC garbage in cpp.
    if (barType == 'Song Name')
    {
      // Psych keeps the song title instead of a clock in this mode.
      final songName:String = currentSong?.songName ?? '';

      if (songName != lastProgressSongName)
      {
        lastProgressSongName = songName;
        // 框内只有 300px，FlxText 默认不换行，长歌名会画到框外。按实测宽度裁字 + 省略号。
        // 用 textField.textWidth（赋值后立即更新），不能用 FlxText.width（要等下一帧 regen）。
        final maxWidth:Float = songProgressText.width - 8;
        var shown:String = songName;
        songProgressText.text = shown;
        if (songProgressText.textField != null && songProgressText.textField.textWidth > maxWidth)
        {
          while (shown.length > 1)
          {
            shown = shown.substring(0, shown.length - 1);
            songProgressText.text = shown + '…';
            if (songProgressText.textField.textWidth <= maxWidth) break;
          }
        }
      }
    }
    else
    {
      final elapsed:Int = Std.int(Math.max(0, songPos) / 1000);
      final total:Int = Std.int(Math.max(0, songLength) / 1000);
      // 「只显示时间」同时给出已播放与总时长；其余模式仍是单个倒计时/正计时。
      final seconds:Int = (barType == 'Time Only') ? elapsed : Std.int(Math.max(0, (barType == 'Time Elapsed') ? songPos : (songLength - songPos))
        / 1000);

      if (seconds != lastProgressSeconds)
      {
        lastProgressSeconds = seconds;
        songProgressText.text = (barType == 'Time Only') ? '${FlxStringUtil.formatTime(elapsed, false)} / ${FlxStringUtil.formatTime(total, false)}' : FlxStringUtil.formatTime(seconds, false);
      }
    }
  }

  /**
     * Generates the stage and all its props.
     */
  function initStage():Void
  {
    loadStage(currentStageId);
  }

  /**
   * 把「本曲脚本选择」里绑定到画面的 shader 挂到 `camGame` 上。
   *
   * 必须在 `SongScriptPlan.begin()` 之后调用（即 `PsychLuaManager.beginForSong()` 之后），
   * 否则清单还没装好，读出来是空的。重开歌曲会再走一遍 `loadStage()`：
   * {@link SongShaderBinding.apply} 内部先摘旧的再挂新的，不会叠。
   */
  function applyBoundShaderFilters():Void
  {
    if (!SongScriptPlan.hasBoundShaders())
    {
      if (songShaderBinding != null) songShaderBinding.clear();
      return;
    }

    if (songShaderBinding == null) songShaderBinding = new SongShaderBinding();
    songShaderBinding.apply(camGame);
  }

  function initMinimalMode():Void
  {
    // Create the green background.
    var menuBG = FunkinSprite.create('menuDesat');
    menuBG.color = 0xFF4CAF50;
    menuBG.setGraphicSize(Std.int(menuBG.width * 1.1));
    menuBG.updateHitbox();
    menuBG.screenCenter();
    menuBG.scrollFactor.set(0, 0);
    menuBG.zIndex = -1000;
    add(menuBG);
  }

  /**
     * Loads stage data from cache, assembles the props,
     * and adds it to the state.
     * @param id
     */
  function loadStage(id:String):Void
  {
    currentStage = StageRegistry.instance.fetchEntry(id);

    if (currentStage != null)
    {
      currentStage.revive(); // Stages are killed and props destroyed when the PlayState is destroyed to save memory.

      // 舞台实例是注册表里缓存的那一个，跨歌复用；「这首歌没有 GF」是单首歌的结论，
      // 必须在每首歌开始时清掉，否则会跟着实例带到下一首（见 `Stage.beginSong`）。
      currentStage.beginSong();

      // Actually create and position the sprites.
      var event:ScriptEvent = new ScriptEvent(CREATE, false);
      ScriptEventDispatcher.callEvent(currentStage, event);

      resetCameraZoom();

      // Psych seeds `cameraSpeed` from the stage's `camera_speed` when the stage is built, and the
      // update loop then keeps `followLerp` in sync with it every frame.
      psychCameraSpeed = currentStage.camSpeed;
      FlxG.camera.followLerp = Constants.DEFAULT_CAMERA_FOLLOW_RATE * psychCameraSpeed * playbackRate;

      // Add the stage to the scene.
      this.add(currentStage);

      #if FEATURE_DEBUG_FUNCTIONS
      FlxG.console.registerObject('stage', currentStage);

      // Live switch for the Psych Lua callback dispatch, so the startup-freeze can be smoke-tested
      // without a recompile. `onCreate`/`onCreatePost` fire at song load, so to exercise those set
      // `PsychLuaManager.CALLBACKS_ENABLED = true` and rebuild; these toggle the per-frame callbacks
      // (onUpdate/onUpdatePost/onStepHit/onBeatHit) on a running song.
      FlxG.console.registerFunction('psychCallbacksOn', () ->
      {
        funkin.modding.psych.PsychLuaManager.CALLBACKS_ENABLED = true;
      });
      FlxG.console.registerFunction('psychCallbacksOff', () ->
      {
        funkin.modding.psych.PsychLuaManager.CALLBACKS_ENABLED = false;
      });
      #end
    }
    else
    {
      // lolol
      funkin.util.WindowUtil.showError(L10n.t('play.ui_舞台加载失败_968e68'), L10n.t('play.ui_无法加载舞台id舞台数据_3f537a', [id]));
    }

    startPsychLuaScripts();
  }

  /**
     * Start the Psych Engine Lua scripts for this song.
     *
     * A Psych mod's stage scenery and modcharts are built entirely from Lua - the stage JSON only
     * carries the character and camera positions - so this is what makes a Psych stage look like
     * anything at all.
     */
  function startPsychLuaScripts():Void
  {
    #if sys
    // Build the host the scripts will drive. The whole script set - global scripts included - is
    // built fresh per song inside `beginForSong()`: Psych creates its global scripts in PlayState
    // too, and only from the current mod plus `runsGlobally` mods, so other enabled mods can never
    // leak their HUD changes into this song.
    var host:PsychLuaPlayHost = new PsychLuaPlayHost(this);

    var characterIds:Array<String> = [];
    var stage = currentStage;
    if (stage != null)
    {
      var bf = stage.getBoyfriend();
      var gf = stage.getGirlfriend();
      var dad = stage.getDad();
      if (bf != null && bf.characterId != null) characterIds.push(bf.characterId);
      if (gf != null && gf.characterId != null) characterIds.push(gf.characterId);
      if (dad != null && dad.characterId != null) characterIds.push(dad.characterId);
    }

    // Psych starts `custom_events/<kind>.lua` and `custom_notetypes/<kind>.lua` for the kinds the
    // chart names, rather than loading every file in those folders. Without this the modcharts
    // behind cutscenes, camera moves and flashes never run, which reads as "some scripts never
    // load" - they do load, but only when the chart asks for them.
    // The note and event data lives on the difficulty, not on the song.
    var chart:Null<SongDifficulty> = currentChart;
    funkin.modding.psych.PsychMods.applyCurrentModForSong(currentSong.id);

    var eventKinds:Array<String> = [];
    if (chart != null && chart.events != null)
    {
      for (event in chart.events)
      {
        if (event == null || event.eventKind == null) continue;
        if (!eventKinds.contains(event.eventKind)) eventKinds.push(event.eventKind);
      }
    }

    // Psych builds the characters its `Change Character` events name while the chart loads, and a
    // modchart fires its first swap within seconds of the song starting. Reading an atlas is a
    // synchronous file read, so it happens here rather than in the middle of a note.
    funkin.modding.psych.PsychEventBridge.precacheCharacters(chart?.events);

    var noteKinds:Array<String> = [];
    if (chart != null && chart.notes != null)
    {
      for (note in chart.notes)
      {
        if (note == null) continue;
        var kind:Null<String> = note.kind;
        if (kind == null || kind.length == 0) continue;
        if (!noteKinds.contains(kind)) noteKinds.push(kind);
      }
    }

    PsychLuaManager.beginForSong(currentSong.id, currentStageId, characterIds, eventKinds, noteKinds, host);
    applyBoundShaderFilters();
    #else
    // Psych Lua needs the filesystem (sys) target to enumerate mod scripts.
    return;
    #end
  }

  /**
     * Call a Psych Lua callback on every loaded script.
     *
     * @param callback The callback name.
     * @param args Its arguments.
     */
  public function callPsychLua(callback:String, args:Array<Dynamic>):Void
  {
    #if sys
    // The switch that turns all Psych script dispatch on or off; it also gates the
    // `onCreate`/`onCreatePost` fires inside `loadGlobals()` / `beginForSong()`. The in-game
    // console can flip it live through `psychCallbacksOn` / `psychCallbacksOff`.
    if (!PsychLuaManager.CALLBACKS_ENABLED) return;

    PsychLuaManager.call(callback, args);
    #else
    return;
    #end
  }

  /**
   * Psych 1.0's `onKeyPressed(key)` / `onKeyReleased(key)`.
   *
   * These are raw keyboard edges, deliberately separate from the note controls: a script watches
   * `space` for a QTE (lakeside.lua does exactly that) while the player is still strumming.
   *
   * flixel can hand out `firstJustPressed()` but has no way to *iterate* what changed this frame -
   * `FlxKeyManager` keeps its key list private - so the held set is tracked here and both edges are
   * derived by diffing it against this frame's `getIsDown()`. The whole thing costs nothing unless a
   * script actually implements one of the four names.
   */
  function dispatchRawKeyCallbacks():Void
  {
    if (!PsychLuaManager.wantsRawKeyCallbacks()) return;

    var down:Array<String> = [];
    for (input in FlxG.keys.getIsDown())
    {
      if (input == null) continue;

      var name:Null<String> = PsychLuaManager.rawKeyName(input.ID);
      if (name == null) continue;

      down.push(name);
      if (!rawKeysDown.contains(name)) PsychLuaManager.onRawKeyPressed(name);
    }

    // A key that left the held set was released - or flixel cleared it because the window lost
    // focus. Announce the release either way, or a script tracking "is held" gets stuck down.
    for (name in rawKeysDown)
    {
      if (!down.contains(name)) PsychLuaManager.onRawKeyReleased(name);
    }

    rawKeysDown = down;
  }

  /**
     * Whether the chart section under the playhead belongs to the player, which is what Psych
     * publishes as the `mustHitSection` global.
     *
     * V-Slice has no section concept at runtime: the chart importer turns every section the camera
     * moves on into a `FocusCamera` event (`char: 0` player, `1` opponent, `2` girlfriend), so
     * replaying those events up to the current position recovers the same answer Psych keeps in
     * `curSection` - and every Girlfriend section carries the side it belongs to.
     *
     * @return `true` while the player's side of the chart is active.
     */
  public function psychMustHitSection():Bool
  {
    if (songEvents == null) return false;

    var now:Float = Conductor.instance.songPosition;
    var result:Bool = false;

    for (event in songEvents)
    {
      if (event.eventKind != 'FocusCamera') continue;
      // The list is in time order, so the first future event ends the search.
      if (event.time > now) break;

      var target:Null<Int> = event.getInt('char');
      if (target == null) continue;

      // `0` is the player, `1` the opponent, `2` the girlfriend and `-1` an absolute position
      // which says nothing about the section.
      if (target == 0) result = true;
      else if (target == 1) result = false;
      else if (target == 2)
      {
        // A Girlfriend section does not say who the section belongs to, so the importer records
        // the chart's own `mustHitSection` next to the event.
        var side:Null<Int> = event.getInt('side');
        if (side != null) result = (side == 0);
      }
    }

    return result;
  }

  /**
     * Whether the chart section under the playhead belongs to Girlfriend, which is what Psych
     * publishes as the `gfSection` global.
     *
     * Read out of the same `FocusCamera` events as `psychMustHitSection()`: the chart importer gives
     * a Girlfriend section `char: 2`, so the most recent of the three decides.
     *
     * @return `true` while a Girlfriend section is playing.
     */
  public function psychGfSection():Bool
  {
    if (songEvents == null) return false;

    var now:Float = Conductor.instance.songPosition;
    var result:Bool = false;

    for (event in songEvents)
    {
      if (event.eventKind != 'FocusCamera') continue;
      // The list is in time order, so the first future event ends the search.
      if (event.time > now) break;

      var target:Null<Int> = event.getInt('char');
      // `-1` is an absolute position, which says nothing about the section.
      if (target == null || target == -1) continue;

      if (target == 2)
      {
        // V-Slice's own charts point the camera at Girlfriend too, without meaning it as a section;
        // only the Psych chart importer writes the `side` that goes with a real `gfSection`.
        if (event.getInt('side') == null) continue;
        result = true;
      }
      else
      {
        result = false;
      }
    }

    return result;
  }

  /**
   * Reset the camera zoom to the current base (the script's `defaultCamZoom` if it set one, else
   * the stage's).
   *
   * @param snap When `true` the camera jumps to the new zoom immediately; when `false` only the
   *        base changes and `update` eases the camera into it, which is what Psych's per-frame
   *        `FlxMath.lerp(defaultCamZoom, FlxG.camera.zoom, ...)` does for a mid-song
   *        `Set Cam Zoom` event. Starting a song and leaving a pause both pass `true`.
   */
  public function resetCameraZoom(snap:Bool = true):Void
  {
    if (isMinimalMode) return;

    // 正在跑的 `ZoomCamera` 补间每帧都在写 `currentCameraZoom`，跟这里的「换基准」是**两个写者**：
    // 不掐掉它，基准会被补间值盖回去，补间结束时镜头再猛地弹到补间终点 —— 玩家看到的就是
    // 「缩放突然一下」。Psych 的 `defaultCamZoom` 是唯一真源，换基准就等于放弃那条补间。
    cancelCameraZoomTween();

    // A Psych script's `defaultCamZoom` wins over the stage's, which is how a modchart takes over
    // the framing of a stage it did not author.
    currentCameraZoom = psychDefaultZoom ?? stageZoom;

    // 顺手把「临时一提」的加成清掉：`Set Cam Zoom` 之类的归位事件应该回到真基准，
    // 不该被上一次 `Add Camera Zoom` 残留的加成污染。
    // （清的是**目标**，镜头位置由 update 的缓动挪过去，所以不会跳。）
    psychZoomNudge = 0;

    if (snap)
    {
      FlxG.camera.zoom = currentCameraZoom;
      cameraZoomSnapPending = true;
    }

    // Reset bop multiplier.
    cameraBopMultiplier = 1.0;
  }

  /**
   * Load one of the three stage characters, substituting the base-game one when the chart names a
   * character nobody ships.
   *
   * Mods do ask for characters they do not include - `qt rewired cne` gives its boyfriend line the
   * id `BF-QT` but only ships QT / kb / nene, so that slot simply had no character at all and the
   * stage came up with a hole where the player should be. Codename and Psych both substitute their
   * default in this situation, so the same happens here, with a warning naming the missing id.
   *
   * An empty id is not a miss: `gfVersion: ''` is how a chart says "no Girlfriend at all", and
   * substituting one would put a character on a stage that asked for none.
   *
   * @param charId The id the chart asked for.
   * @param fallbackId The base-game id to use when `charId` cannot be loaded.
   */
  function fetchCharacterOrFallback(charId:String, fallbackId:String):Null<BaseCharacter>
  {
    var character:Null<BaseCharacter> = CharacterDataParser.fetchCharacter(charId);
    if (character != null) return character;

    if (charId == null || charId.length == 0 || charId == fallbackId) return null;

    trace(' WARNING '.warning() + '[PlayState] Character "$charId" is not installed; using "$fallbackId" instead.');
    return CharacterDataParser.fetchCharacter(fallbackId);
  }

  /**
   * 把「个性化」设置里的 BF / GF 顶替到谱面的演员表上。
   *
   * 不就地改 `currentChart.characters`：那是存档里读出来的同一个对象，重开这首歌还要再用，
   * 直接改写会让玩家把设置清成「跟随谱面」之后也回不去原样。只在真需要换的时候 clone 一份。
   *
   * 两个细节：
   * - `gfVersion: ''` 表示「这歌不要 GF」，个性化不该硬塞一个回来，所以只在原 GF 非空时替换；
   * - `playerVocals` / `opponentVocals` 是声轨文件名，跟着角色走会找不到伴奏，原样保留
   *   （`clone()` 不复制这两项，这里手动补上）。
   *
   * @param data 谱面自己的演员表。
   * @return 替换后的演员表；没设置个性化时原样返回。
   */
  function applyPersonalizedCharacters(data:SongCharacterData):SongCharacterData
  {
    final playerId:String = Preferences.personalizedBoyfriend;
    final girlfriendId:String = Preferences.personalizedGirlfriend;

    // Only override with a character that can actually be loaded. The setting stores an
    // owner-qualified id (`psych:<mod>/<name>`), so removing or renaming that mod leaves the
    // preference pointing at nothing - and a bare `wantPlayer` then swapped the player slot for a
    // dead id, which `fetchCharacterOrFallback` answered with the *base game's* `bf`. Every Psych
    // song then played with the default boyfriend while its chart, vocals and stage stayed the
    // mod's, which reads as "the character is wrong" rather than "my personalization is stale".
    // Falling back to the chart's own cast is what the player expects from a preference that can
    // no longer be honoured.
    final wantPlayer:Bool = playerId != null && playerId.length > 0 && CharacterDataParser.fetchCharacterData(playerId) != null;
    final wantGirlfriend:Bool = girlfriendId != null
      && girlfriendId.length > 0
      && data.girlfriend != null
      && data.girlfriend.length > 0
      && CharacterDataParser.fetchCharacterData(girlfriendId) != null;

    // 联机大厅里各选的「自己那一侧」：房主打玩家侧，客端打对手侧。
    // 只在会话还有效（`slotCharacter` 未连时返回空串）且本机真能载入这个角色时才覆盖，
    // 否则对方选了一个本机没装的模组角色，这边会直接变回默认角色而不是报错。
    var netPlayerId:String = '';
    var netOpponentId:String = '';
    #if sys
    netPlayerId = funkin.net.NetSession.slotCharacter(true);
    netOpponentId = funkin.net.NetSession.slotCharacter(false);
    #end

    final wantNetPlayer:Bool = netPlayerId.length > 0 && CharacterDataParser.fetchCharacterData(netPlayerId) != null;
    final wantNetOpponent:Bool = netOpponentId.length > 0 && CharacterDataParser.fetchCharacterData(netOpponentId) != null;

    if (!wantPlayer && !wantGirlfriend && !wantNetPlayer && !wantNetOpponent) return data;

    final result:SongCharacterData = data.clone();
    result.playerVocals = data.playerVocals;
    result.opponentVocals = data.opponentVocals;

    if (wantNetPlayer) result.player = netPlayerId;
    else if (wantPlayer) result.player = playerId;
    if (wantNetOpponent) result.opponent = netOpponentId;
    if (wantGirlfriend) result.girlfriend = girlfriendId;

    return result;
  }

  /**
   * Generates the character sprites and adds them to the stage.
   */
  function initCharacters():Void
  {
    if (currentSong == null || currentChart == null)
    {
      throw 'Song difficulty could not be loaded.';
    }

    var currentCharacterData:Null<SongCharacterData> = currentChart?.characters;
    if (currentCharacterData == null)
    {
      trace('Cannot retrieve character data');
      return;
    }

    // 个性化：设置里指定的 BF / GF 顶替谱面的演员表（只换位置，声轨不动）。
    currentCharacterData = applyPersonalizedCharacters(currentCharacterData);

    // Switch the variation we are playing on by manipulating targetVariation.

    //
    // GIRLFRIEND
    //
    // 舞台自己说「这里没有 GF 位」（`hide_girlfriend: true`，或 Psych 舞台 JSON 整段没写
    // `girlfriend` —— 读取时按隐藏处理）时，Psych 根本不创建她，之后所有 `gf.xxx` 都拿不到
    // 对象。这里保持一致：连对象都不建，个性化设置也不能把她塞回来。
    //
    // 角色 id 这一侧有两条「不要 GF」的路：谱面 `player3: null` 折成的空串，以及社区占位名
    // `"nogf"`（`gfVersion: "nogf"`）。导入器（`FNFLegacyImporter.migrateMetadata`）已经把两
    // 种都折成空串，但 V-Slice 迁移和脚本直改 `playData.characters` 会绕开它，所以这里再判一次。
    // `"nogf"` 特别要在这里拦住：它不是真实角色，`fetchCharacterOrFallback` 只会返回 null，
    // 若走「角色缺失」那条分支就只打一行 warning，舞台的 gf 槽位还留着，镜头照样往空位偏。
    final gfId:String = currentCharacterData.girlfriend ?? '';
    final chartWantsNoGf:Bool = gfId.length == 0 || funkin.data.song.importer.FNFLegacyImporter.isNoGirlfriendId(gfId);

    final stageHasGirlfriendSlot:Bool = currentStage == null || !currentStage.isGirlfriendHidden();

    var girlfriend:Null<BaseCharacter> = (stageHasGirlfriendSlot && !chartWantsNoGf)
      ? fetchCharacterOrFallback(gfId, 'gf')
      : null;

    if (girlfriend != null)
    {
      // Don't need to do anything.
    }
    else if (stageHasGirlfriendSlot && !chartWantsNoGf)
    {
      trace('WARNING: Could not load girlfriend character with ID $gfId, skipping...');
    }
    else
    {
      // 谱面把女友位留空（`player3: null` / `gfVersion: "nogf"`），或舞台没有 GF 位：
      // 这歌没有 GF。除了不创建角色，还要把舞台的 gf 槽位标成空，否则相机/事件仍会往那个坐标偏。
      currentStage?.markGirlfriendAbsent();
      trace('[PlayState] No girlfriend for this song (player3: null, gfVersion: nogf, or stage has no GF slot).');
    }

    //
    // DAD
    //
    var dad:Null<BaseCharacter> = fetchCharacterOrFallback(currentCharacterData.opponent, 'dad');

    if (dad != null)
    {
      //
      // OPPONENT HEALTH ICON
      //
      iconP2 = new HealthIcon('dad', 1);
      iconP2.y = healthBar.y - (iconP2.height / 2);
      dad.initHealthIcon(true); // Apply the character ID here
      iconP2.zIndex = 850;
      add(iconP2);
      iconP2.cameras = [camHUD];

      #if FEATURE_DISCORD_RPC
      discordRPCAlbum = 'album-${currentChart?.album}';
      discordRPCIcon = 'icon-${currentCharacterData.opponent}';
      #end
    }

    //
    // BOYFRIEND
    //
    var boyfriend:Null<BaseCharacter> = fetchCharacterOrFallback(currentCharacterData.player, 'bf');

    if (boyfriend != null)
    {
      //
      // PLAYER HEALTH ICON
      //
      iconP1 = new HealthIcon('bf', 0);
      iconP1.y = healthBar.y - (iconP1.height / 2);
      boyfriend.initHealthIcon(false); // Apply the character ID here
      iconP1.zIndex = 850;
      add(iconP1);
      iconP1.cameras = [camHUD];
    }

    //
    // ADD CHARACTERS TO SCENE
    //

    if (currentStage != null)
    {
      // Characters get added to the stage, not the main scene.
      if (girlfriend != null)
      {
        currentStage.addCharacter(girlfriend, GF);

        #if FEATURE_DEBUG_FUNCTIONS
        FlxG.console.registerObject('gf', girlfriend);
        #end
      }

      if (boyfriend != null)
      {
        currentStage.addCharacter(boyfriend, BF);

        #if FEATURE_DEBUG_FUNCTIONS
        FlxG.console.registerObject('bf', boyfriend);
        #end
      }

      if (dad != null)
      {
        currentStage.addCharacter(dad, DAD);
        // Camera starts at dad. 用现算点而不是 `cameraFocusPoint` 快照：后者只在 `set_x`/`set_y`
        // 平移，舞台没给角色槽位（`stageCharData == null`，`addCharacter` 不会重算）时它还是
        // 上一首歌/上一个角色的坐标，开场镜头就会从舞台外飘过来。
        final dadFocus:FlxPoint = dad.cameraFocusPointLive(psychCameraFocusTmp);
        cameraFollowPoint.setPosition(dadFocus.x, dadFocus.y);

        #if FEATURE_DEBUG_FUNCTIONS
        FlxG.console.registerObject('dad', dad);
        #end
      }

      // Rearrange by z-indexes.
      currentStage.refresh();

      // Psych scripts layer what they added against the characters, and a stage script runs while
      // the stage is being built - which is before this point - so they get a second pass now that
      // the cast is on stage.
      PsychLuaManager.retierSprites();
    }

    // 血条配色要在角色 id 确定之后才能读（角色 JSON 的 healthbar_colors），所以放在这里而不是
    // initHealthBar：那时还没有 cast。headless/无舞台时也照样上色。
    applyPsychHealthBarColors(currentCharacterData);
  }

  /**
   * Psych 的血条配色：两端颜色分别取自**对手 / 玩家自己的角色 JSON**，即
   * `healthbar_colors: [r, g, b]`；没有就保留原版红/绿。
   *
   * 只换一侧是正常的（很多 mod 只给对手写了颜色），所以两侧独立兜底，而不是「有一条就整条换」。
   */
  function applyPsychHealthBarColors(characterData:Null<SongCharacterData>):Void
  {
    if (healthBar == null || characterData == null) return;

    healthBarOpponentCharacterId = characterData.opponent;
    healthBarPlayerCharacterId = characterData.player;

    refreshHealthBarColors();
  }

  /** 当前血条两端对应的角色 id（Psych `Change Character` 换人后要按新 id 重读颜色）。 */
  var healthBarOpponentCharacterId:Null<String> = null;
  var healthBarPlayerCharacterId:Null<String> = null;

  /**
   * 按当前两端的角色 id 重读 `healthbar_colors` 并给血条上色。
   *
   * 独立成一个公开方法是因为它有第二个调用点：Psych 的 `Change Character` 事件（见
   * `PsychEventBridge.changeCharacter`）。以前只在 create() 里上一次色，歌里换角色之后血条
   * 还挂着上一个角色的配色 —— 比如 Boss 战从「正常形态」切成「暴走形态」，血条颜色不动。
   */
  public function refreshHealthBarColors():Void
  {
    if (healthBar == null) return;

    // 裸角色名（`dad` / `bf`）在 Psych 里的语义是「**这首歌曲所属 mod** 的 `characters/dad.json`」：
    // mod 用自己的 JSON 覆盖原版角色是常态，颜色就在那份文件里写。只靠「唯一提供者」去猜会漏掉
    // 它们 —— `ownerModForCharacter` 见到原版角色名就当成 base game 直接返回 null，血条于是退回
    // 默认红绿，玩家看到的就是「作者明明写了 healthbar_colors 却没生效」。
    final songModFolder:Null<String> = PsychModHandler.psychSongModFolder(currentSong?.id);

    final opponentColor:Int = PsychModHandler.readPsychHealthColor(healthBarOpponentCharacterId, songModFolder) ?? Constants.COLOR_HEALTH_BAR_RED;
    final playerColor:Int = PsychModHandler.readPsychHealthColor(healthBarPlayerCharacterId, songModFolder) ?? Constants.COLOR_HEALTH_BAR_GREEN;

    // FlxBar 的 empty 端是「右往左」时的对手侧，fill 端是玩家侧。
    healthBar.createFilledBar(opponentColor, playerColor);

    // 精简样式没有血条本体，只剩两侧数字：跟着角色色走，太暗就提亮一点，不然黑底看不清。
    if (healthTextOpponent != null) healthTextOpponent.color = readableHealthColor(opponentColor);
    if (healthTextPlayer != null) healthTextPlayer.color = readableHealthColor(playerColor);
  }

  /**
   * Psych `Change Character` 事件：舞台上的角色换掉之后，血条颜色跟着换。
   *
   * GF 不参与血条，所以只有对手 / 玩家两个槽位会走到这里。
   */
  public function onHealthBarCharacterSwapped(isOpponent:Bool, characterId:String):Void
  {
    if (isOpponent) healthBarOpponentCharacterId = characterId;
    else healthBarPlayerCharacterId = characterId;

    refreshHealthBarColors();
  }

  /** 把角色色当作黑底上的文字色：亮度不足就往白色提，保持色相。 */
  static function readableHealthColor(color:Int):FlxColor
  {
    final c:FlxColor = color;
    final luma:Float = 0.299 * c.red + 0.587 * c.green + 0.114 * c.blue;
    if (luma >= 130) return c;

    return FlxColor.interpolate(c, FlxColor.WHITE, FlxMath.bound((130 - luma) / 255 * 1.6, 0, 0.55));
  }

  /**
     * Constructs the strumlines for each player.
     */
  function initStrumlines():Void
  {
    var psychArrowSkin:Null<String> = currentChart?.arrowSkin;
    if (psychArrowSkin != null && StringTools.trim(psychArrowSkin).length > 0)
    {
      var skinApplied:Bool = true;
      for (strumline in [opponentStrumline, playerStrumline])
      {
        for (receptor in strumline.strumlineNotes.members)
        {
          if (!funkin.modding.psych.PsychNoteSkins.applyToStrum(receptor, psychArrowSkin, noteStyle)) skinApplied = false;
        }
        // Psych 的 note skin 是从同一张图集、同一套缩放切出来的，音符头的 x 就等于 receptor 的 x
        // （Psych `Note.followStrumNote`）。V-Slice 的 `(noteW - 104)/2` 居中算法只适用于自带皮肤，
        // 套在 Psych skin 上会让整列音符偏右几十像素 —— lakeside 的「音符不在判定区」就是这么来的。
        strumline.useReceptorXLayout = true;
        // 换皮肤时 updateHitbox/centerOffsets 会重设 receptor 的 hitbox 基准，位移量必须重新记一次。
        strumline.captureStrumBaseLocal();
      }
      if (!skinApplied)
      {
        trace(' WARNING '.warning() + '[PlayState] Could not fully apply Psych arrow skin "$psychArrowSkin".');
      }
    }

    playerStrumline.onNoteIncoming.add(function(note:NoteSprite):Void
    {
      applyPsychArrowSkinToNote(note);
      onStrumlineNoteIncoming(note);
      funkin.modding.psych.PsychLuaManager.onSpawnNote(note, true);
    });
    opponentStrumline.onNoteIncoming.add(function(note:NoteSprite):Void
    {
      applyPsychArrowSkinToNote(note);
      onStrumlineNoteIncoming(note);
      funkin.modding.psych.PsychLuaManager.onSpawnNote(note, false);
    });
    add(playerStrumline);
    add(opponentStrumline);

    final cutoutSize = FullScreenScaleMode.gameCutoutSize.x / 2.5;
    // 居中布局：对手轨道贴在左半屏正中，玩家轨道贴在右半屏正中。
    // 旧「经典」布局把两组都放得偏左（玩家组中心距右半屏中心差 ~52px），
    // 玩家箭头整体向左偏，对手同理——所以改成按各自的半屏中心对齐。
    final halfCenter:Float = FlxG.width * 0.25;

    // Position the player strumline centered on the right half of the screen.
    playerStrumline.x = (FlxG.width - halfCenter) - (playerStrumline.width * 0.5) + (cutoutSize / 2.0);
    // playerStrumline.x = FlxG.width - playerStrumline.width - Constants.STRUMLINE_X_OFFSET; // Centered style

    playerStrumline.y = isDownscrollActive() ? FlxG.height - playerStrumline.height - Constants.STRUMLINE_Y_OFFSET - noteStyle.getStrumlineOffsets()[1] : Constants.STRUMLINE_Y_OFFSET;

    playerStrumline.zIndex = 1001;
    playerStrumline.cameras = [camHUD];

    // Position the opponent strumline centered on the left half of the screen.
    opponentStrumline.x = halfCenter - (opponentStrumline.width * 0.5);
    opponentStrumline.y = isDownscrollActive() ? FlxG.height - opponentStrumline.height - Constants.STRUMLINE_Y_OFFSET - noteStyle.getStrumlineOffsets()[1] : Constants.STRUMLINE_Y_OFFSET;

    opponentStrumline.zIndex = 1000;
    opponentStrumline.cameras = [camHUD];

    #if mobile
    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows && !ControlsHandler.hasExternalInputDevice)
    {
      initNoteHitbox();
    }
    #end

    // 箭头只在建好这一帧淡入一次（Psych `generateStaticArrows` 的 `FlxTween.tween(..., alpha)`）。
    // 这两行以前被放在 `applyPsychArrowSkinToNote()` 里——那是**每生成一颗音符**都会回调的地方，
    // 等于每颗音符都把 8 个 receptor 重新 `y -= 10` + 淡出再淡入，箭头会飘走/一直半透明，
    // 同时往 tween 列表里堆垃圾。挪回只跑一次的初始化。
    playerStrumline.fadeInArrows();
    opponentStrumline.fadeInArrows();
  }

  function applyPsychArrowSkinToNote(note:NoteSprite):Void
  {
    var skin:Null<String> = currentChart?.arrowSkin;
    if (skin == null || StringTools.trim(skin).length == 0) return;

    if (!funkin.modding.psych.PsychNoteSkins.applyToNote(note, skin, noteStyle))
    {
      trace(' WARNING '.warning() + '[PlayState] Could not apply Psych arrow skin "$skin" to a note.');
    }
  }

  /**
     * Configures the position of strumline for the default control scheme
     */
  #if mobile
  function initNoteHitbox()
  {
    final amplification:Float = (FlxG.width / FlxG.height) / (FlxG.initialWidth / FlxG.initialHeight);
    final playerStrumlineScale:Float = ((FlxG.height / FlxG.width) * 1.95) * amplification;
    final playerNoteSpacing:Float = ((FlxG.height / FlxG.width) * 2.8) * amplification;

    playerStrumline.strumlineScale.set(playerStrumlineScale, playerStrumlineScale);
    playerStrumline.setNoteSpacing(playerNoteSpacing);
    @:nullSafety(Off) // Who thought it'd be a good idea to make the iterator nullable?
    for (strum in playerStrumline)
    {
      strum.width *= 2;
    }
    opponentStrumline.enterMiniMode(0.4 * amplification);

    playerStrumline.x = (FlxG.width - playerStrumline.width) / 2 + Constants.STRUMLINE_X_OFFSET;
    playerStrumline.y = (FlxG.height - playerStrumline.height) * 0.95 - Constants.STRUMLINE_Y_OFFSET;
    if (currentChart?.noteStyle != "pixel")
    {
      #if android playerStrumline.y += 10; #end
    }
    else
    {
      playerStrumline.y -= 10;
    }
    opponentStrumline.y = Constants.STRUMLINE_Y_OFFSET * 0.3;
    opponentStrumline.x -= 30;
  }

  function initPauseSprites()
  {
    pauseButton.animation.addByIndices('idle', 'back', [0], "", 24, false);
    pauseButton.animation.addByIndices('hold', 'back', [5], "", 24, false);
    pauseButton.animation.addByIndices('confirm', 'back',
      [6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32], "", 24, false);
    pauseButton.scale.set(0.8, 0.8);
    pauseButton.updateHitbox();
    pauseButton.animation.play("idle");
    pauseButton.setPosition((FlxG.width - pauseButton.width) - 35, 35);
    if (camControls != null) pauseButton.cameras = [camControls];

    pauseCircle.scale.set(0.84, 0.8);
    pauseCircle.updateHitbox();
    if (camControls != null) pauseCircle.cameras = [camControls];
    pauseCircle.x = ((pauseButton.x + (pauseButton.width / 2)) - (pauseCircle.width / 2));
    pauseCircle.y = ((pauseButton.y + (pauseButton.height / 2)) - (pauseCircle.height / 2));
    pauseCircle.alpha = 0.1;

    add(pauseCircle);
    add(pauseButton);
    hitbox?.forEachAlive(function(hint:FunkinHint)
    {
      hint.deadZones.push(pauseButton);
    });

    VideoCutscene.onVideoEnded.add(tweenPauseButtonIn);
    VideoCutscene.onVideoResumed.add(tweenPauseButtonIn);
    VideoCutscene.onVideoRestarted.add(tweenPauseButtonIn);
  }

  function tweenPauseButtonIn():Void
  {
    FlxTween.cancelTweensOf(pauseButton);
    FlxTween.cancelTweensOf(pauseCircle);

    FlxTween.tween(pauseButton, {alpha: 1}, 0.25, {ease: FlxEase.quartOut});
    FlxTween.tween(pauseCircle, {alpha: 0.1}, 0.25, {ease: FlxEase.quartOut});
  }
  #end

  /**
     * Configures the judgement and combo popups.
     */
  function initPopups():Void
  {
    // Initialize the judgements and combo meter.
    comboPopUps.zIndex = 900;
    add(comboPopUps);
    comboPopUps.cameras = [camHUD];
  }

  /**
     * Initializes the Discord Rich Presence.
     */
  function initDiscord():Void
  {
    #if FEATURE_DISCORD_RPC
    // Determine the details strings once and reuse them.

    // Updating Discord Rich Presence.
    DiscordClient.instance.setPresence({
      state: buildDiscordRPCState(),
      details: buildDiscordRPCDetails(),

      largeImageKey: discordRPCAlbum,
      smallImageKey: discordRPCIcon
    });
    #end

    #if FEATURE_DISCORD_RPC
    // Updating Discord Rich Presence.
    DiscordClient.instance.setPresence({
      state: buildDiscordRPCState(),
      details: buildDiscordRPCDetails(),
      largeImageKey: discordRPCAlbum,
      smallImageKey: discordRPCIcon
    });
    #end
  }

  function buildDiscordRPCDetails():String
  {
    if (PlayStatePlaylist.isStoryMode)
    {
      return 'Story Mode: ${PlayStatePlaylist.campaignTitle}';
    }
    else
    {
      if (isChartingMode)
      {
        return 'Chart Editor [Playtest]';
      }
      else if (isPracticeMode)
      {
        return 'Freeplay [Practice]';
      }
      else if (isBotPlayMode)
      {
        return 'Freeplay [Bot Play]';
      }
      else
      {
        return 'Freeplay';
      }
    }
  }

  function buildDiscordRPCState():String
  {
    if (currentChart == null)
    {
      trace("WARNING: Difficulty data for RPC is null.");
    }
    var discordRPCDifficulty = PlayState.instance?.currentDifficulty?.replace('-', ' ')?.toTitleCase() ?? '???';
    return '${currentChart?.songName ?? '???'} [${discordRPCDifficulty}]';
  }

  function initPreciseInputs():Void
  {
    PreciseInputManager.instance.onInputPressed.add(onKeyPress);
    PreciseInputManager.instance.onInputReleased.add(onKeyRelease);
  }

  /**
     * Initializes the song (applying the chart, generating the notes, etc.)
     * Should be done before the countdown starts.
     */
  function generateSong():Void
  {
    if (currentChart == null)
    {
      throw 'Song difficulty could not be loaded.';
    }

    // Conductor.instance.forceBPM(currentChart.getStartingBPM());

    if (!overrideMusic)
    {
      // Stop the vocals if they already exist.
      vocals?.stop();
      vocals = currentChart?.buildVocals(currentInstrumental);

      if (vocals?.members?.length == 0)
      {
        trace('WARNING: No vocals found for this song.');
      }
    }

    regenNoteData(startTimestamp);

    var event:ScriptEvent = new ScriptEvent(CREATE, false);
    ScriptEventDispatcher.callEvent(currentSong, event);

    generatedMusic = true;
  }

  /**
     * Read note data from the chart and generate the notes.
     */
  function regenNoteData(startTime:Float = 0):Void
  {
    if (currentChart == null)
    {
      trace('Cannot regenerate note data for null chart');
      return;
    }

    Highscore.tallies.combo = 0;
    Highscore.tallies = new Tallies();

    @:nullSafety(Off)
    var event:SongLoadScriptEvent = new SongLoadScriptEvent(currentChart.song.id, currentChart.difficulty, currentChart.notes.copy(), currentChart.getEvents());

    dispatchEvent(event);

    var builtNoteData = event.notes;
    var builtEventData = event.events;

    songEvents = builtEventData;
    SongEventRegistry.resetEvents(songEvents);

    // Reset the notes on each strumline.
    var playerNoteData:Array<SongNoteData> = [];
    var opponentNoteData:Array<SongNoteData> = [];

    for (songNote in builtNoteData)
    {
      var strumTime:Float = songNote.time;
      if (strumTime < startTime) continue; // Skip notes that are before the start time.

      var scoreable = true;
      if (songNote.kind != null)
      {
        var noteKind:Null<NoteKind> = NoteKindManager.getNoteKind(songNote.kind ?? '');
        if (noteKind != null) scoreable = noteKind.scoreable;
      }

      var noteData:Int = songNote.data;

      switch (songNote.getStrumlineIndex())
      {
        case 0:
          if (mirrorSongData) songNote.data = GRhythmUtil.mirrorNoteDirection(noteData);

          playerNoteData.push(songNote);
          // increment totalNotes for total possible notes able to be hit by the player
          if (scoreable) Highscore.tallies.totalNotes++;
        case 1:
          if (mirrorSongData) songNote.data = GRhythmUtil.mirrorNoteDirection(noteData);
          opponentNoteData.push(songNote);
      }
    }

    playerStrumline.applyNoteData(playerNoteData);
    opponentStrumline.applyNoteData(opponentNoteData);
  }

  function onStrumlineNoteIncoming(noteSprite:NoteSprite):Void
  {
    var event:NoteScriptEvent = new NoteScriptEvent(NOTE_INCOMING, noteSprite, 0, false);

    dispatchEvent(event);
  }

  /**
     * Prepares to start the countdown.
     * Ends any running cutscenes, creates the strumlines, and starts the countdown.
     * This is public so that scripts can call it.
     */
  public function startCountdown():Void
  {
    // A Psych script can return `Function_Stop` from `onStartCountdown` to take over (usually to
    // play an intro video) - it then calls `startCountdown()` again when done. Psych flips its own
    // `seenCutscene` to `true` BEFORE dispatching the hook (source-p PlayState.hx:962-963); each
    // Lua script still observes the one-time snapshot from when it was built, so the first hook
    // reads `false` and can play the video, while a rebuilt PlayState (restartSong) snapshots
    // `true` and lets the countdown pass immediately.
    funkin.modding.psych.PsychLuaManager.seenCutscene = true;
    if (funkin.modding.psych.PsychLuaManager.onStartCountdown()) return;

    // Psych 的 `game.skipCountdown = true`：跳过倒数直接开歌（Countdown.skipCountdown 会
    // 触发 PlayState.startSong）。
    if (skipCountdown)
    {
      Countdown.skipCountdown();
    }
    else
    {
      // If Countdown.performCountdown returns false, then the countdown was canceled by a script.
      var result:Bool = Countdown.performCountdown();
      if (!result) return;
    }

    funkin.modding.psych.PsychLuaManager.onCountdownStarted();

    isInCutscene = false;

    // TODO: Maybe tween in the camera after any cutscenes.
    camHUD.visible = true;
  }

  /**
     * Displays a dialogue cutscene with the given ID.
     * This is used by song scripts to display dialogue.
     */
  public function startConversation(conversationId:String):Void
  {
    isInCutscene = true;

    currentConversation = ConversationRegistry.instance.fetchEntry(conversationId);
    if (currentConversation == null) return;
    if (!currentConversation.alive) currentConversation.revive();

    currentConversation.completeCallback = onConversationComplete;
    currentConversation.cameras = [camCutscene];
    currentConversation.zIndex = 1000;
    add(currentConversation);
    refresh();

    var event:ScriptEvent = new ScriptEvent(CREATE, false);
    ScriptEventDispatcher.callEvent(currentConversation, event);
  }

  /**
     * Handler function called when a conversation ends.
     */
  function onConversationComplete():Void
  {
    isInCutscene = false;

    if (currentConversation != null)
    {
      currentConversation.kill();
      remove(currentConversation);
      currentConversation = null;
    }

    if (startingSong && !isInCountdown)
    {
      startCountdown();
    }
  }

  /**
     * Starts playing the song after the countdown has completed.
     */
  function startSong():Void
  {
    startingSong = false;

    #if mobile
    if (hitbox != null) hitbox.visible = true;
    #end

    if (!overrideMusic && !isGamePaused && currentChart != null)
    {
      currentChart?.playInst(1.0, currentInstrumental, false);
    }

    if (FlxG.sound.music == null)
    {
      FlxG.log.error('PlayState failed to initialize instrumental!');
      return;
    }

    FlxG.sound.music.onComplete = function()
    {
      if (mayPauseGame) endSong(skipEndingTransition);
    };

    FlxG.sound.music.pause();
    FlxG.sound.music.time = startTimestamp;
    FlxG.sound.music.pitch = playbackRate;

    if (Preferences.subtitles)
    {
      var subtitlesFile:String = 'songs/${currentSong.id}/subtitles/song-lyrics';
      if (currentVariation != Constants.DEFAULT_VARIATION)
      {
        subtitlesFile += '-${currentVariation}';
      }
      if (subtitles != null) subtitles.assignSubtitles(subtitlesFile, FlxG.sound.music);
    }

    // Prevent the volume from being wrong.
    FlxG.sound.music.volume = instrumentalVolume;
    if (FlxG.sound.music.fadeTween != null) FlxG.sound.music.fadeTween.cancel();

    if (vocals != null)
    {
      add(vocals);

      vocals.time = startTimestamp - Conductor.instance.instrumentalOffset;
      vocals.pitch = playbackRate;
      vocals.playerVolume = playerVocalsVolume;
      vocals.opponentVolume = opponentVocalsVolume;

      // trace('STARTING SONG AT:');
      // trace('${FlxG.sound.music.time}');
      // trace('${vocals.time}');

      vocals.play();
    }

    FlxG.sound.music.play();

    #if FEATURE_DISCORD_RPC
    // Updating Discord Rich Presence (with Time Left)
    DiscordClient.instance.setPresence({
      state: buildDiscordRPCState(),
      details: buildDiscordRPCDetails(),

      largeImageKey: discordRPCAlbum,
      smallImageKey: discordRPCIcon
    });
    // DiscordClient.changePresence(detailsText, '${currentChart.songName} ($discordRPCDifficulty)', discordRPCIcon, true, currentSongLengthMs);
    #end

    if (startTimestamp > 0)
    {
      // FlxG.sound.music.time = startTimestamp - Conductor.instance.combinedOffset;
      handleSkippedNotes();
    }

    dispatchEvent(new ScriptEvent(SONG_START));

    // Psych's `onSongStart`: fadein/modchart scripts wait for this to start their intro tweens.
    funkin.modding.psych.PsychLuaManager.onSongStart();

    resyncVocals();
  }

  /**
     * Resynchronize the vocal tracks if they have become offset from the instrumental.
     */
  function resyncVocals():Void
  {
    if (vocals == null) return;

    // Skip this if the music is paused (GameOver, Pause menu, start-of-song offset, etc.)
    if (!(FlxG.sound.music?.playing ?? false)) return;

    var timeToPlayAt:Float = Math.min(FlxG.sound.music.length,
      Math.max(Math.min(Conductor.instance.combinedOffset, 0), Conductor.instance.songPosition) - Conductor.instance.combinedOffset);
    trace('Resyncing vocals to ${timeToPlayAt}');

    FlxG.sound.music.pause();
    vocals.pause();

    FlxG.sound.music.time = timeToPlayAt;
    FlxG.sound.music.play(false, timeToPlayAt);

    vocals.time = timeToPlayAt;
    vocals.play(false, timeToPlayAt);
  }

  /**
   * Updates the contents of the Psych-style score bar.
   *
   * The layout mirrors Psych's `scoreTxt` (`source-p/states/PlayState.hx:1144`):
   * `Score: N | Misses: N | Rating: Sick! (98.5%) - SFC`, where the rating/accuracy/FC part only
   * appears once at least one note has been judged.
   */
  #if sys
  /**
   * LAN 联机（合作模式）：挂回调、建分数牌、房主广播当前歌曲。
   *
   * 音符用 `strumTime:direction` 当身份 —— 两边谱面一致时一定能对上；
   * 浮点取整到毫秒，足够避开同一轨相邻音符的碰撞。
   */
  function setupNetplay():Void
  {
    if (!funkin.net.NetSession.connected) return;

    funkin.net.NetSession.onNoteHit = remoteNoteHit;
    funkin.net.NetSession.onPeerScore = function(_v:Int) updateNetScoreText();
    // 客端收到房主算的 P2 成绩 → 记分牌立刻刷新（自己那一侧的分）。
    funkin.net.NetSession.onOpponentScore = function() updateNetScoreText();
    funkin.net.NetSession.onDisconnect = function(reason:String)
    {
      funkin.modding.psych.PsychLuaManager.fileLog('[NET] 连接断开：$reason，继续单人游玩。');
      updateNetScoreText();
    };
    // 在歌里不再响应「开歌」——那说明客端还在 LoadingState，重复切 State 会炸。
    funkin.net.NetSession.onSongRequest = function() {};

    // ---- 对战 / 同步 ----
    // 房主收到 P2 按键 → 在本地对手侧判定（Dad 唱歌 + P1 掉血）。
    funkin.net.NetSession.onOpponentKey = function(dir:Int, down:Bool)
    {
      if (dir < 0 || dir > 3) return;
      netOpponentHeld[dir] = down;
      if (down) remoteOpponentHit(dir);
      else opponentStrumline?.releaseKey(cast dir, 0);
    };

    // 客端跟随房主时间。
    funkin.net.NetSession.onTimeSync = function(ms:Float)
    {
      if (funkin.net.NetSession.isHost) return;
      syncSongTime(ms);
    };

    // 客端血条直接显示房主的权威值（不自己算，避免两边不一致）。
    funkin.net.NetSession.onHealth = function(v:Float)
    {
      if (funkin.net.NetSession.isHost) return;
      health = v;
      healthLerp = v;
    };

    // 暂停/继续：**不挂 onPeerPause/onPeerResume**。
    //
    // `NetSession` 收到 pause/resume 只更新 `NetSession.paused`，真正动作由两个泵对齐：
    // - 本文件 `enforceNetPause()`（在跑的时候看到「该暂停」就暂停）；
    // - `PauseSubState.update()`（在暂停界面里看到「该继续」就关界面）。
    // 以前在回调里直接 pause()/closeSubState()，回调又可能是在被暂停的子状态里触发的，
    // 于是出现「房主继续了，客端还卡着」——既收不到，也不敢在 update 栈里关自己。

    funkin.net.NetSession.onChat = function(who:String, text:String)
    {
      appendChatLine(who + ': ' + text);
    };

    if (netScoreText == null)
    {
      netScoreText = new flixel.text.FlxText(20, 96, 900, '', 20);
      netScoreText.setFormat(funkin.Paths.uiFont(), 20, 0xFFFFFF);
      netScoreText.setBorderStyle(flixel.text.FlxTextBorderStyle.OUTLINE, 0xFF000000, 2);
      netScoreText.scrollFactor.set(0, 0);
      if (camHUD != null) netScoreText.cameras = [camHUD];
      add(netScoreText);
    }

    // P2P 聊天栏：T 键聚焦，回车发送，ESC 退出输入。
    if (chatInput == null)
    {
      chatLog = new flixel.text.FlxText(20, FlxG.height - 150, 700, '', 16);
      chatLog.setFormat(funkin.Paths.uiFont(), 16, 0xFFFFFF, flixel.text.FlxText.FlxTextAlign.LEFT,
        flixel.text.FlxTextBorderStyle.OUTLINE, 0xFF000000);
      chatLog.scrollFactor.set(0, 0);
      if (camHUD != null) chatLog.cameras = [camHUD];
      add(chatLog);

      chatInput = new flixel.text.FlxInputText(20, FlxG.height - 44, 600, '', 18, 0xFFFFFF, 0xAA000000);
      chatInput.font = funkin.Paths.uiFont();
      chatInput.borderStyle = flixel.text.FlxTextBorderStyle.NONE;
      chatInput.fieldBorderThickness = 0;
      chatInput.maxChars = 128;
      chatInput.scrollFactor.set(0, 0);
      if (camHUD != null) chatInput.cameras = [camHUD];
      final inputRef:flixel.text.FlxInputText = chatInput;
      chatInput.onEnter.add(function(text:String)
      {
        funkin.net.NetSession.sendChat(text);
        appendChatLine(funkin.net.NetSession.myName + ': ' + StringTools.trim(text));
        inputRef.text = '';
        inputRef.endFocus();
        chatFocus = false;
      });
      add(chatInput);
      appendChatLine(L10n.t('play.ui_聊天按T输入回车发送_941492'));
    }

    updateNetScoreText();

    // 选歌不再从这里广播：歌在进这一屏之前就已经定了（`NetWaitState` 里核对过指纹），
    // 现在再发一次只会让客端在歌里收到 `song`（以及不必要的状态切换风险）。
  }

  /** 双方分数牌。每帧只在文本真变了才改，避免持续 GC。 */
  function updateNetScoreText():Void
  {
    if (netScoreText == null) return;

    final net = funkin.net.NetSession;
    final isHost:Bool = net.isHost;

    // ★ 谁是「我」的分数取决于控制哪一侧：
    // - 房主打玩家侧，本机 `songScore` 就是自己的真实分数；
    // - 客端打对手侧，自己不做判定（判定在房主那边跑），自己的分数只能读房主广播的
    //   `oppScore`。以前两边都读 `songScore`，于是控制对手的一端永远显示 0 分。
    final myScore:Int = isHost ? Std.int(songScore) : net.oppScore;
    final myCombo:Int = isHost ? (Highscore.tallies == null ? 0 : Highscore.tallies.combo) : net.oppCombo;
    final peerScoreValue:Int = isHost ? net.oppScore : net.peerScore;

    final peerLabel:String = net.peerName.length > 0 ? net.peerName : L10n.t('play.ui_对方_a41d57');
    final label:String = '${net.myName}: $myScore  (x$myCombo)'
      + '    $peerLabel: $peerScoreValue'
      + (net.connected ? '' : L10n.t('play.ui_已断开_998355'));

    if (label != netLastLabel)
    {
      netLastLabel = label;
      netScoreText.text = label;
    }
  }

  /** 远端打到了某个音符：只播动画、不计本地分/血，且把它从判定队列里摘掉。 */
  function remoteNoteHit(noteTime:Int, direction:Int):Void
  {
    if (playerStrumline == null || playerStrumline.notes == null) return;

    final key:String = '$noteTime:$direction';
    if (netSeenHits.exists(key)) return;
    netSeenHits.set(key, true);
    netSentHits.set(key, true);

    for (note in playerStrumline.notes.members)
    {
      if (note == null || note.hasBeenHit || !note.alive) continue;
      if (Math.abs(note.strumTime - noteTime) > 3) continue;
      if ((cast note.direction : Int) != direction) continue;

      // 只发给角色/脚本做演出，healthChange = 0、score = 0，不重复计分。
      final event:NoteScriptEvent = new HitNoteScriptEvent(note, 0.0, 0, 'perfect', false, 0);
      dispatchEvent(event);

      if (!event.eventCanceled)
      {
        playerStrumline.hitNote(note, true);
        // 远端命中也要出 splash：本地命中走的是 `goodNoteHit` 里那句
        // `if (event.doesNotesplash) playNoteSplash(...)`，这条链路以前漏了，
        // 所以合作模式下「对方打中的音符」只有箭头动画、没有打击特效。
        playerStrumline.playNoteSplash(note.noteData.getDirection());
        if (note.isHoldNote && note.holdNoteSprite != null)
          playerStrumline.playNoteHoldCover(note.holdNoteSprite);
      }
      return;
    }
  }

  /**
   * 对战：P2（远端）打中了对手侧的音符。
   * 房主侧执行：命中判定走 `opponentStrumline`，并给 P1 施加掉血压力
   * （血量到 0 不死，见 update 里的钳制），这样 P2 的操作才有意义。
   */
  function remoteOpponentHit(dir:Int):Void
  {
    if (opponentStrumline == null || opponentStrumline.notes == null) return;

    final now:Float = Conductor.instance.songPosition;
    var best:Null<NoteSprite> = null;
    var bestDiff:Float = 9999;

    for (note in opponentStrumline.notes.members)
    {
      if (note == null || note.hasBeenHit || note.hasMissed || !note.alive) continue;
      if ((cast note.direction : Int) != dir) continue;
      final d:Float = Math.abs(now - note.noteData.time);
      if (d < bestDiff && d <= Constants.HIT_WINDOW_MS)
      {
        best = note;
        bestDiff = d;
      }
    }

    if (best == null) return;

    // 播对手命中演出。HitNoteScriptEvent 是让 Dad 唱歌的关键（脚本层和角色都监听它）。
    final event:NoteScriptEvent = new HitNoteScriptEvent(best, 0.0, 0, 'perfect', false, 0);
    dispatchEvent(event);
    if (event.eventCanceled) return;

    opponentStrumline.pressKey(cast dir, 0);
    opponentStrumline.hitNote(best);
    // 对手侧命中同样要 splash —— 以前只有 `hitNote`，P2 打中时箭头亮但不出打击特效。
    opponentStrumline.playNoteSplash(best.noteData.getDirection());
    if (best.isHoldNote && best.holdNoteSprite != null)
      opponentStrumline.playNoteHoldCover(best.holdNoteSprite);

    // P2 打中 → P1 掉血（对战压力）。只有房主的血条是权威，客端不自己算。
    if (funkin.net.NetSession.isHost)
    {
      final pressure:Float = bestDiff <= 45
        ? Constants.HEALTH_MISS_PENALTY * 1.5
        : Constants.HEALTH_MISS_PENALTY;
      health += pressure;

      // P2 的成绩记在这里（客端记不了：它的判定链路被拦了）。
      // 判定精度复用 `bestDiff`，分数/评级走 `Scoring`，和 P1 用的是同一套公式，
      // 否则两张成绩单没法比。客端通过 `p2s` 拿到同样的数。
      if (best.scoreable)
      {
        final noteDiff:Int = Std.int(Math.round(bestDiff));
        final score:Int = Scoring.scoreNote(noteDiff);
        final rating:String = Scoring.judgeNote(noteDiff);

        netOppScore += score;
        netOppHits++;
        if (rating == 'sick' || rating == 'good') netOppGood++;
        netOppCombo++;
        if (netOppCombo > netOppMaxCombo) netOppMaxCombo = netOppCombo;
        if (rating == 'bad' || rating == 'shit') netOppCombo = 0;
      }
    }

    opponentStrumline.releaseKey(cast dir, 0);
  }

  /**
   * 把「共享暂停意图」落到本局。
   *
   * 只负责**暂停**方向：`NetSession.paused == true` 且本地还在跑 → 调 `pause()`。
   * **恢复**方向必须由 `PauseSubState` 处理 —— 暂停时 `PlayState.update()` 根本不会跑
   * （`persistentUpdate = false`），而且不能在子状态的 update 栈里同步 `close()` 自己。
   *
   * `justUnpaused` / `isSongEnd` / `isGameOverState` 期间直接跳过，下一帧会再对齐，
   * 所以这些守卫「吃掉一次」不再等于永久失步。
   */
  function enforceNetPause():Void
  {
    if (!netReady || !funkin.net.NetSession.connected) return;
    if (!funkin.net.NetSession.paused) return;
    if (isGamePaused || justUnpaused || isSongEnd || isGameOverState) return;

    // 重试节流：`pause()` 可能因为「在倒计时里/过场里/脚本接管」直接早退，
    // 不节流就会每帧调一次 `openPauseMenu()` 之类的钩子。
    final now:Float = haxe.Timer.stamp();
    if (now < netPauseRetryAt) return;
    netPauseRetryAt = now + 0.25;

    netPauseFromPeer = true;
    pause();
    netPauseFromPeer = false;
  }

  /**
   * 本机发起暂停 → 写共享意图并广播。
   *
   * ★ 只能在「确定要开暂停界面」的分支里调。放在 `pause()` 最顶上会被
   * 「倒计时中不能暂停」「脚本 `openPauseMenu` 取消暂停」这些早退路径绕过，
   * 留下一个 `paused == true` 但没人真暂停的悬空意图 —— 然后两个泵每帧重试。
   */
  function markNetPaused():Void
  {
    #if sys
    if (!netReady || !funkin.net.NetSession.connected || netPauseFromPeer) return;
    funkin.net.NetSession.setPaused(true);
    #end
  }

  /**
   * 客端跟随房主的歌曲时间。
   *
   * 三个以前没做、导致「时间不准」的点：
   * 1. **单程延迟**：房主发的是发送瞬间的 `songPosition`，客端收到时已经过了 ~RTT/2，
   *    所以目标值要加 `NetSession.oneWayMs()`（客端 ping 房主测得）；
   * 2. **倒计时阶段没人管**：`songPosition` 在倒数时是负数计数器、没有音频可 seek，
   *    以前 `!music.playing` 直接 return，两边的倒数各走各的 —— 进歌第一拍就差开了。
   *    现在倒数阶段直接对齐计数器，于是「跨过 startTimestamp」的时刻也一致；
   * 3. **只 seek 了伴奏**：人声轨（`vocals`）没跟着动，音频之间先劈了。
   *
   * 播放中只在偏差 > `NET_SEEK_THRESHOLD_MS` 时才硬 seek：小偏差硬拉会听出「咔哒」，
   * 而 20Hz 广播 + 延迟补偿已经把偏差压在阈值以内。
   */
  function syncSongTime(hostSongPos:Float):Void
  {
    if (FlxG.sound.music == null) return;

    final target:Float = hostSongPos + funkin.net.NetSession.oneWayMs();

    // 1) 倒数 / 前奏：没有音频要 seek，直接把计数器拉过去。
    //
    // 只认 `startingSong`，**不能**用 `isInCountdown` —— 那个标记在 `Countdown.performCountdown()`
    // 里置 true 之后再没被复位（`Countdown.hx:192` 那行是注释掉的），拿它判断会把整首歌
    // 都当成「还在倒计时」，播放中的校正永远不生效。
    if (startingSong)
    {
      final countdownDrift:Float = Conductor.instance.songPosition - target;
      if (Math.abs(countdownDrift) > 8) Conductor.instance.update(target, false);
      return;
    }

    if (!FlxG.sound.music.playing) return;

    final drift:Float = Conductor.instance.songPosition - target;
    if (Math.abs(drift) < NET_SEEK_THRESHOLD_MS) return;

    final musicTime:Float = target - Conductor.instance.combinedOffset;
    if (musicTime < 0) return;

    FlxG.sound.music.time = musicTime;
    if (vocals != null) vocals.time = musicTime - Conductor.instance.instrumentalOffset;
    Conductor.instance.update(target, false);
  }

  function appendChatLine(line:String):Void
  {
    chatLines.push(line);
    while (chatLines.length > 5) chatLines.shift();
    if (chatLog != null) chatLog.text = chatLines.join('\n');
  }
  #end

  function updateScoreText():Void
  {
    // TODO: Add functionality for modules to update the score text.
    // 每帧重建字符串是持续的 GC 垃圾源（hxcpp 大回收的触发点之一），
    // 分数 / 失误 / 判定总数 三者都没变就不动文本。
    var tallies:Tallies = Highscore.tallies;
    var judged:Int = tallies.sick + tallies.good + tallies.bad + tallies.shit + tallies.missed;

    if (songScore == lastScoreRendered && tallies.missed == lastScoreMisses && judged == lastScoreJudged) return;

    // 掉分（失误/掉长按）不弹；只有得分上涨才弹，和 Psych 的 `updateScore(miss, scoreBop)` 一致。
    var scoreIncreased:Bool = songScore > lastScoreRendered;
    var missedNow:Bool = tallies.missed > lastScoreMisses;

    lastScoreRendered = songScore;
    lastScoreMisses = tallies.missed;
    lastScoreJudged = judged;

    // Psych's `preUpdateScore(miss)` may return `Function_Stop` to keep the engine's own score text
    // frozen and let a script draw it instead. The caches above are already advanced on purpose: a
    // script that took the display over must not be asked again on every single frame.
    if (funkin.modding.psych.PsychLuaManager.preUpdateScore(missedNow)) return;

    lastScoreLabel = buildScoreLabel(tallies, judged);
    scoreText.text = lastScoreLabel;

    // Psych's `onUpdateScore(miss)`: the argument is **not** the score, it is whether this update
    // came from a miss (`source-p/states/PlayState.hx:1143` -> `updateScore(miss)`). The dedupe above
    // is what makes this fire once per change instead of once per frame.
    callPsychLua('onUpdateScore', [missedNow]);

    // Psych's `onRecalculateRating`: mods mirror the rank ("超赞!" -> "一般") in their own HUD, so
    // announce it when the bracket actually changes rather than on every scored note.
    var ratingName:String = ratingNameFor(tallies, judged);
    if (ratingName != lastRatingDispatched)
    {
      lastRatingDispatched = ratingName;
      callPsychLua('onRecalculateRating', [ratingName]);
    }

    if (scoreIncreased) doScoreBop();
  }

  /**
   * Composes the score bar text, e.g. `得分: 12,300 | 失误: 1 | 评级: 超赞! (98.5%) - SDCB`.
   */
  function buildScoreLabel(tallies:Tallies, judged:Int):String
  {
    final SHOW_DECIMALS:Bool = false;
    final COMMA_SEPARATED:Bool = true;

    var label:String = L10n.t('play.ui_得分FlxStringU_cda627', [FlxStringUtil.formatMoney(songScore, SHOW_DECIMALS, COMMA_SEPARATED)]);
    label += L10n.t('play.ui_失误talliesmis_6167d9', [tallies.missed]);
    label += L10n.t('play.ui_评级ratingName_09fc62', [ratingNameFor(tallies, judged)]);

    if (judged > 0)
    {
      // Psych 用 `floorDecimal(percent * 100, 2)`，也就是两位小数、不四舍五入。
      var percent:Float = Math.floor(accuracyFor(tallies, judged) * 10000.0) / 100.0;
      label += ' ($percent%)';

      var fc:String = ratingFCFor(tallies);
      if (fc.length > 0) label += ' - $fc';
    }

    if (isBotPlayMode) label += L10n.t('play.ui_自动游玩_baddcc');

    return label;
  }

  /**
   * Psych's accuracy weighting (`backend/Rating.hx`): sick 1.0, good 0.67, bad 0.34, shit 0.0.
   * Misses and shits only ever count towards the denominator.
   */
  static function accuracyFor(tallies:Tallies, judged:Int):Float
  {
    if (judged <= 0) return 1.0;

    var weighted:Float = tallies.sick + tallies.good * 0.67 + tallies.bad * 0.34;
    return FlxMath.bound(weighted / judged, 0.0, 1.0);
  }

  /**
   * Psych's `ratingStuff` lookup: the name of the worst bracket the accuracy still falls into.
   */
  static function ratingNameFor(tallies:Tallies, judged:Int):String
  {
    // 还没打任何音符时 Psych 显示 `?`。
    if (judged <= 0) return '?';

    var accuracy:Float = accuracyFor(tallies, judged);
    if (accuracy >= 1.0) return PERFECT_RATING;

    for (i in 0...RATING_THRESHOLDS.length)
    {
      if (accuracy < RATING_THRESHOLDS[i]) return RATING_NAMES[i];
    }

    return RATING_NAMES[RATING_NAMES.length - 1];
  }

  /**
   * Psych's `fullComboFunction()`: SFC/GFC/FC when nothing was missed, SDCB/Clear otherwise.
   */
  static function ratingFCFor(tallies:Tallies):String
  {
    if (tallies.missed == 0)
    {
      if (tallies.bad > 0 || tallies.shit > 0) return 'FC';
      if (tallies.good > 0) return 'GFC';
      if (tallies.sick > 0) return 'SFC';
      return '';
    }

    return tallies.missed < 10 ? 'SDCB' : 'Clear';
  }

  /**
   * Psych's `doScoreBop()`: pop the score bar up by 7.5% and ease it back in 0.2s.
   */
  function doScoreBop():Void
  {
    if (scoreText == null) return;

    if (scoreTextTween != null)
    {
      scoreTextTween.cancel();
      scoreTextTween = null;
    }

    scoreText.scale.set(1.075, 1.075);
    scoreTextTween = FlxTween.tween(scoreText.scale, {x: 1.0, y: 1.0}, 0.2, {
      ease: FlxEase.quadOut,
      onComplete: function(_) scoreTextTween = null
    });
  }

  /**
   * Updates the values of the health bar.
   */
  function updateHealthBar():Void
  {
    if (isBotPlayMode)
    {
      healthLerp = Constants.HEALTH_MAX;
    }
    else
    {
      healthLerp = FlxMath.lerp(healthLerp, health, 0.15);
    }

    // 精简生命条：玩家/对手两段血量文字（整数变化才重建字符串并换色，避免每帧分配）。
    if (compactHealthBar && healthTextPlayer != null && healthTextOpponent != null)
    {
      var playerPercent:Int = Std.int(Math.round(healthLerp / Constants.HEALTH_MAX * 100));
      var opponentPercent:Int = Std.int(Math.round((Constants.HEALTH_MAX - healthLerp) / Constants.HEALTH_MAX * 100));
      if (playerPercent != lastPlayerHealthPercent)
      {
        lastPlayerHealthPercent = playerPercent;
        healthTextPlayer.text = 'HP: $playerPercent%';
        healthTextPlayer.color = healthPercentColor(playerPercent);
      }
      if (opponentPercent != lastOpponentHealthPercent)
      {
        lastOpponentHealthPercent = opponentPercent;
        healthTextOpponent.text = 'HP: $opponentPercent%';
        healthTextOpponent.color = healthPercentColor(opponentPercent);
      }
    }
  }

  /**
   * 精简生命条的血量着色：>50 绿、<=50 黄、<=20 红。
   */
  static function healthPercentColor(percent:Int):FlxColor
  {
    if (percent <= 20) return FlxColor.RED;
    if (percent <= 50) return FlxColor.YELLOW;
    return FlxColor.LIME;
  }

  /**
     * Callback executed when one of the note keys is pressed.
     */
  function onKeyPress(event:PreciseInputEvent):Void
  {
    if (isGamePaused) return;
    if (chatFocus) return; // 聊天栏输入时不触发游戏按键
    // 回放模式下只接受回放帧里的输入，屏蔽真实键盘。
    if (replayMode) return;

    var lane:Int = Std.int(event.noteDirection) % 4;

    if (replay != null && !isBotPlayMode) replay.recordInput(lane, true, Conductor.instance.songPosition);

    #if sys
    // 对战：客端（P2）的按键控制对手侧，发给房主；本地也走对手侧演出。
    if (netVersus && !funkin.net.NetSession.isHost)
    {
      funkin.net.NetSession.sendKey(lane, true);
      if (!netOpponentHeld[lane])
      {
        netOpponentHeld[lane] = true;
        opponentStrumline?.pressKey(cast lane, event.keyCode);
        remoteOpponentHit(lane);
      }
      return;
    }
    #end

    // Psych's `onKeyPressPre(lane)` may take the press over entirely - mods use it to lock the note
    // keys during a cutscene. The press then never reaches judging, and `onKeyPress` is not
    // announced either (`source-p/states/PlayState.hx:2712`).
    if (!isBotPlayMode && funkin.modding.psych.PsychLuaManager.onLanePrePressed(lane)) return;

    // Psych's `onKeyPress(lane)`: the player pressed a note key. Fired here, at input time, rather
    // than after judging, because Psych announces the press whether or not a note was waiting for it.
    if (!isBotPlayMode) funkin.modding.psych.PsychLuaManager.onLanePressed(lane);

    // Do the minimal possible work here.
    inputPressQueue.push(event);
  }

  /**
     * Callback executed when one of the note keys is released.
     */
  function onKeyRelease(event:PreciseInputEvent):Void
  {
    if (chatFocus) return;
    if (replayMode) return;

    var lane:Int = Std.int(event.noteDirection) % 4;

    if (replay != null && !isBotPlayMode) replay.recordInput(lane, false, Conductor.instance.songPosition);

    #if sys
    if (netVersus && !funkin.net.NetSession.isHost)
    {
      funkin.net.NetSession.sendKey(lane, false);
      netOpponentHeld[lane] = false;
      opponentStrumline?.releaseKey(cast lane, event.keyCode);
      return;
    }
    #end

    if (!isBotPlayMode && funkin.modding.psych.PsychLuaManager.onLanePreReleased(lane)) return;
    if (!isBotPlayMode) funkin.modding.psych.PsychLuaManager.onLaneReleased(lane);

    // Do the minimal possible work here.
    inputReleaseQueue.push(event);
  }

  /**
     * Handles opponent note hits and player note misses.
     */
  function processNotes(elapsed:Float):Void
  {
    if (playerStrumline.notes?.members == null || opponentStrumline.notes?.members == null) return;

    // Process notes on the opponent's side.
    for (note in opponentStrumline.notes.members)
    {
      if (note == null || !note.alive) continue;
      // 联机对战：对手侧不能被 bot 自动打掉，只能由 P2 的远端按键命中。
      #if sys
      var r = GRhythmUtil.processWindow(note, netVersus);
      #else
      var r = GRhythmUtil.processWindow(note, false);
      #end
      if (r.botplayHit)
      {
        // Psych's `opponentNoteHitPre` may return Function_Stop to skip the built-in hit.
        if (!funkin.modding.psych.PsychLuaManager.onNotePreHit(note, false)) continue;

        var event:NoteScriptEvent = new HitNoteScriptEvent(note, 0.0, 0, 'perfect', false, 0);
        dispatchEvent(event);

        // Calling event.cancelEvent() skips all the other logic! Neat!
        if (event.eventCanceled) continue;

        if (vocals != null)
        {
          if (vocals.legacyVoiceSystem)
          {
            if (vocals.legacyVoiceUsesPlayer) vocals.playerVolume = playerVocalsVolume;
            else
              vocals.opponentVolume = opponentVocalsVolume;
          }
        }

        // Command the opponent to hit the note on time.
        // NOTE: This is what handles the strumline and cleaning up the note itself!
        opponentStrumline.hitNote(note);

        // 对手侧也要 splash。玩家侧靠 `goodNoteHit` 里那句 `playNoteSplash`，
        // 对手侧这条「自动命中」链路以前完全没有 —— 所以不管是机器人还是联机 P2，
        // 对手箭头命中时都只有箭头动画、没有打击特效。
        // 不想要的话：`opponentStrumline.showNotesplash = false`，或 note style 里关掉。
        opponentStrumline.playNoteSplash(note.noteData.getDirection());

        if (note.holdNoteSprite != null)
        {
          opponentStrumline.playNoteHoldCover(note.holdNoteSprite);
        }

        // Psych's `opponentNoteHit` runs after the animations/strum handling.
        funkin.modding.psych.PsychLuaManager.onNotePostHit(note, false);
      }

      // 对手侧漏掉的音符：只记成绩，不扣血（对手侧本来就没有 miss 惩罚）。
      // 房主是唯一统计 P2 成绩的一端，所以这里也只由房主记。
      if (funkin.net.NetSession.isHost && note.hasMissed && !note.handledMiss)
      {
        note.handledMiss = true;
        netOppMiss++;
        netOppCombo = 0;
      }
    }

    // Process hold notes on the opponent's side.
    for (holdNote in opponentStrumline.holdNotes.members)
    {
      if (holdNote == null || !holdNote.alive || holdNote.noteData == null) continue;

      // While the hold note is being hit, and there is length on the hold note...
      if (holdNote.hitNote && !holdNote.missedNote && holdNote.sustainLength > 0)
      {
        // Make sure the opponent keeps singing while the note is held.
        if (currentStage != null && currentStage.getDad() != null && currentStage.getDad().isSinging())
        {
          currentStage.getDad().holdTimer = 0;
        }
      }

      if (holdNote.missedNote && !holdNote.handledMiss)
      {
        // When the opponent drops a hold note.
        holdNote.handledMiss = true;

        if (holdNote.scoreable)
        {
          // We dropped a hold note.
          // Play miss animation, but don't penalize.
          if (currentStage != null) currentStage.getOpponent().playSingAnimation(holdNote.noteData.getDirection(), true);
        }
      }
    }

    // Process notes on the player's side.
    for (note in playerStrumline.notes.members)
    {
      if (note == null || !note.alive) continue;
      var r = GRhythmUtil.processWindow(note, !isBotPlayMode);
      if (r.botplayHit)
      {
        // We call onHitNote to play the proper animations,
        // but not goodNoteHit! This means zero score and zero notes hit for the results screen!

        // Call an event to allow canceling the note hit.
        // NOTE: This is what handles the character animations!
        var event:NoteScriptEvent = new HitNoteScriptEvent(note, 0.0, 0, 'perfect', false, 0);
        dispatchEvent(event);

        // Calling event.cancelEvent() skips all the other logic! Neat!
        if (event.eventCanceled) continue;

        // Command the bot to hit the note on time.
        // NOTE: This is what handles the strumline and cleaning up the note itself!
        playerStrumline.hitNote(note);

        if (note.holdNoteSprite != null)
        {
          playerStrumline.playNoteHoldCover(note.holdNoteSprite);
        }
      }
      if (!r.cont) continue;

      // This becomes true when the note leaves the hit window.
      // It might still be on screen.
      if (note.hasMissed && !note.handledMiss)
      {
        #if sys
        // ★ 客端（P2）不打玩家侧：P1 的谱面判定全在房主那边跑。
        // 不跳过这段的话，客端会把自己从没打算按的音符全部判成 miss ——
        // 每帧掉血 / 掉分 / 播 miss 音效，血条被拉向 0，而 `onHealth` 又把它拉回来，
        // 表现就是「血条不同步、还在抖」。这里只把音符收掉，不计分不扣血。
        if (netVersus && !funkin.net.NetSession.isHost)
        {
          note.handledMiss = true;
          continue;
        }
        #end

        // Call an event to allow canceling the note miss.
        // NOTE: This is what handles the character animations!
        var event:NoteScriptEvent = new NoteScriptEvent(NOTE_MISS, note, Constants.HEALTH_MISS_PENALTY, Highscore.tallies.combo, true);
        dispatchEvent(event);

        // Calling event.cancelEvent() skips all the other logic! Neat!
        if (event.eventCanceled) continue;

        // Skip handling the miss in botplay!
        if (!isBotPlayMode)
        {
          // Judge the miss.
          // NOTE: This is what handles the scoring.
          // trace('Missed note! ${note.noteData}');
          onNoteMiss(note, event.playSound, event.healthChange);

          // Psych's `noteMiss` is informational and runs once the miss is judged.
          funkin.modding.psych.PsychLuaManager.onNoteMissed(note, true);
        }

        note.handledMiss = true;
      }
    }

    // Process hold notes on the player's side.
    // This handles scoring so we don't need it on the opponent's side.
    for (holdNote in playerStrumline.holdNotes.members)
    {
      if (holdNote == null || !holdNote.alive) continue;

      // While the hold note is being hit, and there is length on the hold note...
      if (holdNote.hitNote && !holdNote.missedNote && holdNote.sustainLength > 0)
      {
        // Grant the player health.
        if (!isBotPlayMode && holdNote.scoreable)
        {
          health += Constants.HEALTH_HOLD_BONUS_PER_SECOND * elapsed * healthGainMult;
          songScore += Constants.SCORE_HOLD_BONUS_PER_SECOND * elapsed;
        }

        // Make sure the player keeps singing while the note is held by the bot.
        if (isBotPlayMode && currentStage != null && currentStage.getBoyfriend() != null && currentStage.getBoyfriend().isSinging())
        {
          currentStage.getBoyfriend().holdTimer = 0;
        }
      }

      if (holdNote.missedNote && !holdNote.handledMiss)
      {
        // The player dropped a hold note.
        holdNote.handledMiss = true;

        // Mute vocals and play miss animation.
        // vocals.playerVolume = 0;
        // if (currentStage != null && currentStage.getBoyfriend() != null) currentStage.getBoyfriend().playSingAnimation(holdNote.noteData.getDirection(), true);

        if (!isBotPlayMode && holdNote.scoreable)
        {
          if (holdNote.sustainLength > Constants.HOLD_DROP_PENALTY_THRESHOLD_MS)
          {
            // Penalize the player for letting go of a hold note too early.
            trace('Player dropped a hold note, penalizing... (has hit: ${holdNote.hitNote})');

            // Different penalty based on whether the note itself was missed,
            // or the note was hit and then the hold was dropped.
            var remainingLengthSec = holdNote.sustainLength / Constants.MS_PER_SEC;
            var healthChangeUncapped = remainingLengthSec * Constants.HEALTH_HOLD_DROP_PENALTY_PER_SECOND;
            // If the base note of the hold was missed, don't penalize them more on top of that.
            var healthChangeMax = Constants.HEALTH_HOLD_DROP_PENALTY_MAX - (holdNote.hitNote ? -Constants.HEALTH_MISS_PENALTY : 0);
            var healthChange = healthChangeUncapped.clamp(healthChangeMax, 0);
            var scoreChange:Float = Constants.SCORE_HOLD_DROP_PENALTY_PER_SECOND * remainingLengthSec;

            var event:HoldNoteScriptEvent = new HoldNoteScriptEvent(NOTE_HOLD_DROP, holdNote, healthChange, scoreChange, true, Highscore.tallies.combo);
            dispatchEvent(event);

            // Calling event.cancelEvent() skips all the other logic! Neat!
            if (event.eventCanceled) continue;

            trace('Penalizing score by ${event.score} and health by ${event.healthChange} for dropping hold note (is combo break: ${event.isComboBreak})!');
            applyScore(event.score, '', event.healthChange, event.isComboBreak);

            // Play the miss sound.
            if (event.playSound)
            {
              if (vocals != null)
              {
                if (vocals.legacyVoiceSystem && !vocals.legacyVoiceUsesPlayer) vocals.opponentVolume = 0;
                vocals.playerVolume = 0;
              }
              FunkinSound.playOnce(Paths.soundRandom('missnote', 1, 3), FlxG.random.float(0.5, 0.6));
            }
          }
          else
          {
            trace('Hold note too short, not penalizing...');
          }
        }
      }
    }
  }

  function handleSkippedNotes():Void
  {
    for (note in playerStrumline.notes.members)
    {
      if (note == null || note.hasBeenHit) continue;
      var hitWindowEnd = note.strumTime + Constants.HIT_WINDOW_MS;

      if (Conductor.instance.songPosition > hitWindowEnd)
      {
        // We have passed this note.
        // Flag the note for deletion without actually penalizing the player.
        note.handledMiss = true;
      }
    }

    // Respawns notes that were between the previous time and the current time when skipping backward, or destroy notes between the previous time and the current time when skipping forward.
    playerStrumline.handleSkippedNotes();
    opponentStrumline.handleSkippedNotes();
  }

  /**
     * PreciseInputEvents are put into a queue between update() calls,
     * and then processed here.
     */
  function processInputQueue():Void
  {
    if (inputPressQueue.length + inputReleaseQueue.length == 0) return;

    // Ignore inputs during cutscenes.
    if (isInCutscene || disableKeys)
    {
      inputPressQueue = [];
      inputReleaseQueue = [];
      return;
    }

    // Generate a list of notes within range.
    var notesInRange:Array<NoteSprite> = playerStrumline.getNotesMayHit();

    var notesByDirection:Array<Array<NoteSprite>> = [[], [], [], []];

    for (note in notesInRange)
      notesByDirection[note.direction].push(note);

    while (inputPressQueue.length > 0)
    {
      var input:Null<PreciseInputEvent> = inputPressQueue.shift();
      if (input == null) continue;

      // Whether this direction is already held by another key.
      var isAlreadyHeld = playerStrumline.isKeyHeld(input.noteDirection);

      playerStrumline.pressKey(input.noteDirection, input.keyCode);

      // Don't credit or penalize inputs in Bot Play.
      if (isBotPlayMode) continue;

      var notesInDirection:Array<NoteSprite> = notesByDirection[input.noteDirection];

      // Ghost Tapping 开启时：最近刚命中/判定区内仍有音符/有长按时的空按仍算失误，
      // 真正的"无害空按"（mayGhostTap）不惩罚 —— 与 Psych 的 onGhostTap 语义一致。
      var ghostMiss:Bool = notesInDirection.length == 0 && !isAlreadyHeld;
      if (ghostMiss && Preferences.ghostTapping && playerStrumline.mayGhostTap())
      {
        ghostMiss = false;
      }

      if (ghostMiss)
      {
        // Pressed a wrong key with no notes nearby.
        // Perform a ghost miss (anti-spam).
        ghostNoteMiss(input.noteDirection, notesInRange.length > 0);

        // Play the strumline animation.
        playerStrumline.playPress(input.noteDirection);
        trace('PENALTY Score: ${songScore}');
      }
    else if (notesInDirection.length == 0)
    {
      // Press a key with no penalty.

      // A harmless empty key press is Psych's `onGhostTap(direction)` (ghost tapping enabled).
      funkin.modding.psych.PsychLuaManager.onGhostTap(Std.int(input.noteDirection) % 4);

      // Play the strumline animation.
      playerStrumline.playPress(input.noteDirection);
      trace('NO PENALTY Score: ${songScore}');
    }
    else
    {
      // Choose the first note, deprioritizing low priority notes.
      var targetNote:Null<NoteSprite> = notesInDirection.find((note) -> !note.lowPriority);
      if (targetNote == null) targetNote = notesInDirection[0];
      if (targetNote == null) continue;

      // Judge and hit the note.
      goodNoteHit(targetNote, input);

      notesInDirection.remove(targetNote);

      // Play the strumline animation.
      playerStrumline.playConfirm(input.noteDirection);
    }
    }

    while (inputReleaseQueue.length > 0)
    {
      var input:Null<PreciseInputEvent> = inputReleaseQueue.shift();
      if (input == null) continue;

      // Play the strumline animation.
      playerStrumline.playStatic(input.noteDirection);

      playerStrumline.releaseKey(input.noteDirection, input.keyCode);
    }

    playerStrumline.noteVibrations.tryNoteVibration();
  }

  /**
     * Track a player note hit and spawn the multi-press (chord) ghost once a chord is complete.
     *
     * Ported from `ghostEffect.lua`: a note is part of a chord with the one before it when its
     * **direction differs** and its **strum time is within {@link MULTI_PRESS_WINDOW_STEPS}**. So a
     * chord is recognised by how the map was authored, not by how well the player's fingers synced.
     *
     * Requiring different directions is what keeps a same-column jack (repeated notes on one key) from
     * counting: the ghost sings a direction the boyfriend is *not* singing, so a same-direction "chord"
     * would leave it with nothing to sing and look like nothing happened at all.
     *
     * The previous hit is remembered even while the setting is off, so turning it on mid-song does not
     * compare the next note against a note from a minute ago.
     *
     * A chord of three or more notes still produces a single ghost: every note of a chord shares one
     * strum time, and the strum time is what the ghost is de-duplicated by.
     *
     * Split out of {@link goodNoteHit} so the hot path (latency, scoring, splashes) stays readable.
     *
     * @param note The player note that was just hit.
     */
  function registerMultiPressHit(note:NoteSprite):Void
  {
    var direction:NoteDirection = note.direction;
    var strumTime:Float = note.strumTime;

    var previousDirection:Null<NoteDirection> = lastPlayerNoteDirection;
    var previousStrumTime:Float = lastPlayerNoteStrumTime;

    // Remember this hit before anything else, so the next note is compared against it.
    lastPlayerNoteDirection = direction;
    lastPlayerNoteStrumTime = strumTime;

    if (!funkin.Preferences.multiPressGhost) return;

    // The first note of the song has nothing to form a chord with.
    if (previousDirection == null) return;

    // Same column twice is a jack, not a chord: there is no *other* note to sing.
    if (previousDirection == direction) return;

    // The two notes have to be charted close enough together to actually be one chord.
    var window:Float = Conductor.instance.stepLengthMs * MULTI_PRESS_WINDOW_STEPS;
    if (Math.abs(strumTime - previousStrumTime) > window) return;

    // One ghost per chord. Every note of a 3+ note chord shares one strum time, so without this the
    // ghost would be re-triggered — and its fade restarted — once per note of the chord.
    if (multiPressGhostStrumTime == previousStrumTime) return;
    multiPressGhostStrumTime = previousStrumTime;

    spawnMultiPressGhost(previousDirection);
  }

  /**
     * Make a semi-transparent, tinted copy of the boyfriend sing the *other* note of a multi-press.
     *
     * The boyfriend sings the note that completed the chord, so the copy sings the one before it. That
     * is what makes a chord read as two characters singing at once, instead of one sprite with a
     * translucent duplicate stacked exactly on top of it.
     *
     * `singDirection` is passed in rather than derived from `bf.getCurrentAnimation()` on purpose: the
     * boyfriend's sing animation is played from the `HitNoteScriptEvent` dispatched at the *end* of
     * `goodNoteHit`, so at this point his current animation still belongs to the chord's *previous*
     * note. Excluding that direction — which is what an earlier implementation did — leaves the note he
     * is about to sing, and the copy then sings in unison with him instead of answering him.
     *
     * The copy is a real character (`CharacterDataParser.fetchCharacter`) rather than a plain sprite
     * sharing the boyfriend's frames: `Bopper.playAnimation` feeds `animOffsets` into
     * `Bopper.getScreenPosition`, so a plain sprite is drawn *without* those offsets and lands
     * somewhere else entirely.
     *
     * It is parented to the stage — directly *under* the boyfriend, the way `ghostEffect.lua` places it
     * with `setObjectOrder(character..'Group') - 1` — so it draws behind him rather than veiling him.
     * Both sprites share one pose, so a copy drawn in front would cover everything the two have in
     * common with its own tint instead of reading as a second singer.
     *
     * Being a stage member does not make it a stage *character*: `Stage.dispatchToCharacters` only
     * walks the dad/bf/gf entries of the character map, so the copy never receives
     * `onNoteHit`/`onUpdate` and therefore never dances, never reverts to idle, and never overwrites
     * the animation it was told to sing. `BaseCharacter`'s hold/idle logic lives in that event-driven
     * `onUpdate`; there is no per-frame `update()` override that could reach it either.
     *
     * The copy is created once and reused, so holding chords does not allocate a character per hit.
     *
     * @param singDirection The direction the copy sings; the boyfriend sings the other one.
     */
  function spawnMultiPressGhost(singDirection:NoteDirection):Void
  {
    var stage:Null<Stage> = currentStage;
    if (stage == null) return;

    var bf:Null<funkin.play.character.BaseCharacter> = stage.getBoyfriend();
    if (bf == null) return;

    // `ghostEffect.lua` skips the ghost entirely while the character is mostly transparent.
    if (bf.alpha <= MULTI_PRESS_GHOST_MIN_ALPHA) return;

    // Rebuild the copy when the boyfriend changes, or if the cached one belongs to another stage.
    if (multiPressGhost == null || multiPressGhostCharacter != bf.characterId || multiPressGhostStage != stage)
    {
      destroyMultiPressGhost();

      multiPressGhost = CharacterDataParser.fetchCharacter(bf.characterId);
      if (multiPressGhost == null) return;

      multiPressGhostCharacter = bf.characterId;
      multiPressGhostStage = stage;

      // Insert it directly below the boyfriend so it draws behind him, mirroring the reference's
      // `setObjectOrder(character..'Group') - 1`. `insert` runs the group's `preAdd`, which offsets
      // the child by the stage's own position and hands it the stage's cameras, so everything that
      // depends on those (position, alpha, cameras) is applied *after* this point.
      var bfIndex:Int = stage.members.indexOf(bf);
      if (bfIndex >= 0) stage.insert(bfIndex, multiPressGhost);
      else
        stage.add(multiPressGhost);
    }

    var ghost:funkin.play.character.BaseCharacter = multiPressGhost;

    // Copy the boyfriend's pose so the two sprites overlap exactly. `setScale` also repositions the
    // sprite, so it has to run before the position is copied over.
    ghost.setScale(bf.scale.x);
    ghost.x = bf.x;
    ghost.y = bf.y;
    ghost.psychPositioning = bf.psychPositioning;
    ghost.scrollFactor.copyFrom(bf.scrollFactor);
    ghost.flipX = bf.flipX;
    ghost.angle = bf.angle;
    ghost.antialiasing = bf.antialiasing;

    // The stage assigned itself as the child's camera holder; pin the copy to the gameplay camera the
    // boyfriend uses so a mod that moved the stage to another camera cannot separate the two.
    ghost.cameras = [camGame];

    // Tint the copy with the colour of the note it is singing, so a chord reads as "the other note"
    // rather than as a washed-out duplicate of the same pose. `ghostEffect.lua` tints with the
    // character's health bar colour instead; this engine's character data carries no colour, and the
    // note colour is the colour this character is already associated with on screen.
    ghost.color = singDirection.color;

    // Spawn one notch more transparent than the character, and fade from there.
    ghost.alpha = Math.max(MULTI_PRESS_GHOST_MIN_ALPHA, bf.alpha - MULTI_PRESS_GHOST_ALPHA_DROP);
    ghost.visible = true;

    ghost.playSingAnimation(singDirection);

    if (multiPressGhostTween != null)
    {
      multiPressGhostTween.cancel();
      multiPressGhostTween = null;
    }

    multiPressGhostTween = flixel.tweens.FlxTween.tween(ghost, {alpha: 0}, MULTI_PRESS_GHOST_FADE_SECONDS, {
      ease: flixel.tweens.FlxEase.linear,
      onComplete: function(_):Void
      {
        multiPressGhostTween = null;
        // Keep the sprite around and just hide it: the next chord reuses it.
        if (ghost != null) ghost.visible = false;
      }
    });
  }

  /**
     * Throw away the cached multi-press ghost copy (used when the boyfriend character changes).
     */
  function destroyMultiPressGhost():Void
  {
    if (multiPressGhostTween != null)
    {
      multiPressGhostTween.cancel();
      multiPressGhostTween = null;
    }

    if (multiPressGhost != null)
    {
      // It is a *stage* member, not a `PlayState` one, so it has to be removed from whichever stage
      // parented it — by the time this runs, `currentStage` may already be a different stage.
      if (multiPressGhostStage != null) multiPressGhostStage.remove(multiPressGhost, true);
      multiPressGhost.destroy();
      multiPressGhost = null;
    }

    multiPressGhostCharacter = null;
    multiPressGhostStage = null;
    multiPressGhostStrumTime = null;
  }

  function goodNoteHit(note:NoteSprite, ?input:PreciseInputEvent):Void
  {
    // Psych's `goodNoteHitPre` may return Function_Stop to skip the built-in hit entirely.
    if (!funkin.modding.psych.PsychLuaManager.onNotePreHit(note, true)) return;

    #if sys
    if (funkin.net.NetSession.connected)
    {
      final netDir:Int = cast note.direction;
      final netTime:Int = Std.int(note.strumTime);
      final netKey:String = netTime + ':' + netDir;
      if (!netSentHits.exists(netKey))
      {
        netSentHits.set(netKey, true);
        funkin.net.NetSession.sendHit(netTime, netDir);
      }
    }
    #end

    // Psych's built-in `Hurt Note` type counts as a miss when hit (`source-p` PlayState.hx:3100):
    // health drains with no score, and the player plays its `hurt` animation when it has one.
    if (note.noteData?.kind == 'Hurt Note')
    {
      var hurtCharacter:Null<funkin.play.character.BaseCharacter> = currentStage?.getBoyfriend();
      if (hurtCharacter != null && hurtCharacter.animation != null && hurtCharacter.animation.exists('hurt'))
      {
        hurtCharacter.playAnimation('hurt', true);
      }
      playerStrumline.hitNote(note, true);
      onNoteMiss(note, true, Constants.HEALTH_MISS_PENALTY);
      funkin.modding.psych.PsychLuaManager.onNoteMissed(note, true);
      return;
    }

    // Feed the multi-press (chord) detector; it spawns the ghost itself once a chord is complete.
    registerMultiPressHit(note);

    // Calculate the input latency (do this as late as possible).
    // trace('Compare: ${PreciseInputManager.getCurrentTimestamp()} - ${input.timestamp}');
    // Psych 的脚本会直接 `game.goodNoteHit(note)`（无 input）触发 botplay 自动击中；
    // input 为 null 时按零延迟处理。
    var inputLatencyNs:Int64 = input == null
      ? 0
      : (PreciseInputManager.getCurrentTimestamp() - input.timestamp);
    var inputLatencyMs:Float = inputLatencyNs.toFloat() / Constants.NS_PER_MS;
    // trace('Input: ${daNote.noteData.getDirectionName()} pressed ${inputLatencyMs}ms ago!');

    // Get the offset and compensate for input latency.
    // Round inward (trim remainder) for consistency.
    var diff:Float = Conductor.instance.songPosition - note.noteData.time;

    var totalDiff:Float = diff;
    if (diff < 0) totalDiff = diff + inputLatencyMs;
    else
      totalDiff = diff - inputLatencyMs;

    var noteDiff:Int = Std.int(totalDiff);

    var score = Scoring.scoreNote(noteDiff, PBOT1);
    var daRating = Scoring.judgeNote(noteDiff, PBOT1);

    var healthChange = 0.0;
    var isComboBreak = false;
    switch (daRating)
    {
      case 'sick':
        healthChange = Constants.HEALTH_SICK_BONUS;
        isComboBreak = Constants.JUDGEMENT_SICK_COMBO_BREAK;
      case 'good':
        healthChange = Constants.HEALTH_GOOD_BONUS;
        isComboBreak = Constants.JUDGEMENT_GOOD_COMBO_BREAK;
      case 'bad':
        healthChange = Constants.HEALTH_BAD_BONUS;
        isComboBreak = Constants.JUDGEMENT_BAD_COMBO_BREAK;
      case 'shit':
        healthChange = Constants.HEALTH_SHIT_BONUS;
        isComboBreak = Constants.JUDGEMENT_SHIT_COMBO_BREAK;
    }

    // Send the note hit event.
    var event:HitNoteScriptEvent = new HitNoteScriptEvent(note, healthChange, score, daRating, isComboBreak,
      note.scoreable ? Highscore.tallies.combo + 1 : Highscore.tallies.combo, noteDiff, daRating == 'sick');
    dispatchEvent(event);

    // Calling event.cancelEvent() skips all the other logic! Neat!
    if (event.eventCanceled) return;

    // 打击音效（设置「打击音效」可开关）：仅玩家命中音符头时播放。
    if (Preferences.hitSound) FlxG.sound.play(Paths.sound('hitsound'), 0.6);

    // Display the hit on the strums
    playerStrumline.hitNote(note, !event.isComboBreak);
    if (event.doesNotesplash) playerStrumline.playNoteSplash(note.noteData.getDirection());
    if (note.isHoldNote && note.holdNoteSprite != null) playerStrumline.playNoteHoldCover(note.holdNoteSprite);
    if (vocals != null)
    {
      if (vocals.legacyVoiceSystem && !vocals.legacyVoiceUsesPlayer) vocals.opponentVolume = opponentVocalsVolume;
      vocals.playerVolume = playerVocalsVolume;
    }

    // Display the combo meter and add the calculation to the score.
    if (note.scoreable)
    {
      Highscore.tallies.totalNotesHit++;
      applyScore(event.score, event.judgement, event.healthChange, event.isComboBreak);
      popUpScore(event.judgement);
    }

    // Psych's `goodNoteHit` runs after the strum flash, animations and scoring.
    funkin.modding.psych.PsychLuaManager.onNotePostHit(note, true);
  }

  /**
     * Called when a note leaves the screen and is considered missed by the player.
     * @param note
     */
  function onNoteMiss(note:NoteSprite, playSound:Bool = false, healthChange:Float):Void
  {
    // If we are here, we already CALLED the onNoteMiss script hook!

    if (!isPracticeMode)
    {
      // messy copy paste rn lol
      var pressArray:Array<Bool> = [controls.NOTE_LEFT_P, controls.NOTE_DOWN_P, controls.NOTE_UP_P, controls.NOTE_RIGHT_P];

      var indices:Array<Int> = [];
      for (i in 0...pressArray.length)
      {
        if (pressArray[i]) indices.push(i);
      }
    }

    applyScore(Scoring.getMissScore(), 'miss', healthChange, true);

    if (playSound)
    {
      if (vocals != null) vocals.playerVolume = 0;
      FunkinSound.playOnce(Paths.soundRandom('missnote', 1, 3), FlxG.random.float(0.5, 0.6));
    }
  }

  /**
     * Called when a player presses a key with no note present.
     * Scripts can modify the amount of health/score lost, whether player animations or sounds are used,
     * or even cancel the event entirely.
     *
     * @param direction
     * @param hasPossibleNotes
     */
  function ghostNoteMiss(direction:NoteDirection, hasPossibleNotes:Bool = true):Void
  {
    var event:GhostMissNoteScriptEvent = new GhostMissNoteScriptEvent(direction, // Direction missed in.
      hasPossibleNotes, // Whether there was a note you could have hit.
      Constants.HEALTH_GHOST_MISS_PENALTY, // How much health to add (negative).
      Constants.SCORE_GHOST_MISS_PENALTY // Amount of score to add (negative).
    );
    dispatchEvent(event);

    // A penalizing empty key press is Psych's `noteMissPress(direction)` (ghost tapping disabled).
    funkin.modding.psych.PsychLuaManager.onNoteMissPress(Std.int(direction) % 4);

    // Calling event.cancelEvent() skips animations and penalties. Neat!
    if (event.eventCanceled) return;

    health += event.healthChange * (event.healthChange > 0 ? healthGainMult : healthLossMult);
    if (instakillOnMiss && event.healthChange < 0) health = Constants.HEALTH_MIN;
    songScore += event.scoreChange;

    if (!isPracticeMode)
    {
      var pressArray:Array<Bool> = [controls.NOTE_LEFT_P, controls.NOTE_DOWN_P, controls.NOTE_UP_P, controls.NOTE_RIGHT_P];

      var indices:Array<Int> = [];
      for (i in 0...pressArray.length)
      {
        if (pressArray[i]) indices.push(i);
      }
    }

    if (event.playSound)
    {
      if (vocals != null) vocals.playerVolume = 0;
      FunkinSound.playOnce(Paths.soundRandom('missnote', 1, 3), FlxG.random.float(0.1, 0.2));
    }
  }

  /**
     * Debug keys. Disabled while in cutscenes.
     */
  function debugKeyShit():Void
  {
    #if FEATURE_STAGE_EDITOR
    // Open the stage editor overlaying the current state.
    if (controls.DEBUG_STAGE)
    {
      // hack for HaxeUI generation, doesn't work unless persistentUpdate is false at state creation!!
      disableKeys = true;
      persistentUpdate = false;
      // The strings have to be get like this otherwise it just NORs when setting the params?
      // Or, none of the characters show up, in the case of the pico songs?
      var bf:String = currentStage?.getBoyfriend()?.characterId ?? '';
      var gf:String = currentStage?.getGirlfriend()?.characterId ?? '';
      var dad:String = currentStage?.getDad()?.characterId ?? '';
      FlxG.switchState(() -> new StageEditorState({
        targetStageId: currentStageId,
        targetBfChar: bf,
        targetGfChar: gf,
        targetDadChar: dad
      }));
    }
    #end

    #if FEATURE_CHART_EDITOR
    // Redirect to the chart editor playing the current song.
    if (controls.DEBUG_CHART)
    {
      disableKeys = true;
      persistentUpdate = false;
      if (isChartingMode)
      {
        // Close the playtest substate.
        FlxG.sound.music?.pause();
        this.close();
      }
      else
      {
        if (currentStage != null) this.remove(currentStage);
        // 进编辑器走帘子，并把音乐停住：`ChartEditorState.create()` 要装配 HaxeUI
        // 组件树、打开欢迎对话框，这段时间里歌曲继续往后播只会跟编辑器自己的
        // `audioInstTrack` 抢 `FlxG.sound`。原来这里是裸 `switchState`，没有过渡也没有停音乐。
        FlxG.sound.music?.pause();

        // `persistentDraw` 的复位交给 `FlatWipe.leaveTo()`（帘子盖满后才清）——
        // 在这里提前清会让转场期间左半边露黑。
        FlatWipe.leaveTo(() -> new ChartEditorState({
          targetSongId: currentSong.id,
          targetSongDifficulty: currentDifficulty,
          targetSongVariation: currentVariation,
          targetSongPosition: Conductor.instance.songPosition
        }));
      }
    }
    #end

    #if FEATURE_DEBUG_FUNCTIONS
    // H: Hide the HUD.
    if (FlxG.keys.justPressed.H) camHUD.visible = !camHUD.visible;

    // 1: End the song immediately.
    if (FlxG.keys.justPressed.ONE) endSong(true);

    // 2: Gain 10% health.
    if (FlxG.keys.justPressed.TWO) health += 0.1 * Constants.HEALTH_MAX;

    // 3: Lose 5% health.
    if (FlxG.keys.justPressed.THREE) health -= 0.05 * Constants.HEALTH_MAX;
    #end

    // 9: Toggle the old icon.
    if ((FlxG.keys.justPressed.NINE #if FEATURE_TOUCH_CONTROLS || (TouchUtil.justPressed && TouchUtil.overlapsComplex(iconP1)) #end)
      && iconP1 != null) iconP1.toggleOldIcon();

    final isDebug:Bool = #if FEATURE_DEBUG_FUNCTIONS true #else false #end;
    if (isChartingMode || isDebug)
    {
      // PAGEUP: Skip forward two sections.
      // SHIFT+PAGEUP: Skip forward twenty sections.
      if (FlxG.keys.justPressed.PAGEUP)
      {
        changeSection(FlxG.keys.pressed.SHIFT ? 20 : 2, true);
      }

      // PAGEDOWN: Skip backward two section. Doesn't replace notes.
      // SHIFT+PAGEDOWN: Skip backward twenty sections.
      if (FlxG.keys.justPressed.PAGEDOWN)
      {
        changeSection(FlxG.keys.pressed.SHIFT ? -20 : -2, true);
      }
    }
  }

  /**
     * Handles applying health, score, and ratings.
     */
  function applyScore(score:Float, daRating:String, healthChange:Float, isComboBreak:Bool)
  {
    switch (daRating)
    {
      case 'sick':
        Highscore.tallies.sick += 1;
      case 'good':
        Highscore.tallies.good += 1;
      case 'bad':
        Highscore.tallies.bad += 1;
      case 'shit':
        Highscore.tallies.shit += 1;
      case 'miss':
        Highscore.tallies.missed += 1;
      default:
        // Nothing!
    }
    // 单曲设置：生命回复/扣除倍率；失误即死时直接把血量打空。
    health += healthChange * (healthChange > 0 ? healthGainMult : healthLossMult);
    if (instakillOnMiss && daRating == 'miss') health = Constants.HEALTH_MIN;

    if (isComboBreak)
    {
      // Break the combo, but don't increment tallies.misses.
      if (psychShowCombo && Highscore.tallies.combo >= 10) comboPopUps.displayCombo(0);
      Highscore.tallies.combo = 0;
    }
    else
    {
      Highscore.tallies.combo++;
      if (Highscore.tallies.combo > Highscore.tallies.maxCombo) Highscore.tallies.maxCombo = Highscore.tallies.combo;
    }
    songScore += score;
  }

  /**
     * Handles rating popups when a note is hit.
     */
  function popUpScore(daRating:String, ?combo:Int):Void
  {
    if (daRating == 'miss')
    {
      // If daRating is 'miss', that means we made a mistake and should not continue.
      FlxG.log.warn('popUpScore judged a note as a miss!');
      // TODO: Remove this.
      // comboPopUps.displayRating('miss');
      return;
    }
    if (combo == null) combo = Highscore.tallies.combo;

    if (!isPracticeMode)
    {
      // TODO: Input splitter uses old input system, make it pull from the precise input queue directly.
      var pressArray:Array<Bool> = [controls.NOTE_LEFT_P, controls.NOTE_DOWN_P, controls.NOTE_UP_P, controls.NOTE_RIGHT_P];

      var indices:Array<Int> = [];
      for (i in 0...pressArray.length)
      {
        if (pressArray[i]) indices.push(i);
      }
    }
    if (psychShowRating) comboPopUps.displayRating(daRating);
    if (psychShowCombo && combo >= 10) comboPopUps.displayCombo(combo);
    if (vocals != null) vocals.playerVolume = playerVocalsVolume;
  }

  /**
     * Handle keyboard inputs during cutscenes.
     * This includes advancing conversations and skipping videos.
     * @param elapsed Time elapsed since last game update.
     */
  function handleCutsceneKeys(elapsed:Float):Void
  {
    if (isGamePaused) return;

    var pauseButtonCheck:Bool = false;
    var androidPause:Bool = false;

    #if android
    androidPause = FlxG.android.justPressed.BACK;
    #end

    #if mobile
    pauseButtonCheck = TouchUtil.overlapsComplex(pauseButton);
    #end

    if (currentConversation != null)
    {
      // Pause/unpause may conflict with advancing the conversation!
      if ((controls.CUTSCENE_ADVANCE #if mobile || (!pauseButtonCheck && TouchUtil.justPressed) #end) && !justUnpaused)
      {
        currentConversation.advanceConversation();
      }
      else if ((controls.PAUSE_P || androidPause || pauseButtonCheck) && !justUnpaused)
      {
        pause(Conversation);
      }
    }
    else if (VideoCutscene.isPlaying())
    {
      // This is a video cutscene.
      if ((controls.PAUSE_P || androidPause || pauseButtonCheck) && !justUnpaused)
      {
        pause(Cutscene);
      }
    }
  }

  /**
     * Handle logic for actually skipping a video cutscene after it has been held.
     */
  function skipVideoCutscene():Void
  {
    VideoCutscene.finishVideo();
  }

  /**
     * End the song. Handle saving high scores and transitioning to the results screen.
     *
     * Broadcasts an `onSongEnd` event, which can be cancelled to prevent the song from ending (for a cutscene or something).
     * Remember to call `endSong` again when the song should actually end!
     * @param rightGoddamnNow If true, don't play the fancy animation where you zoom onto Girlfriend. Used after a cutscene.
     */
  public function endSong(rightGoddamnNow:Bool = false):Void
  {
    if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;
    if (vocals != null) vocals.volume = 0;
    mayPauseGame = false;
    isSongEnd = true;

    // Prevent ghost misses while the song is ending.
    disableKeys = true;

    #if mobile
    // Hide the buttons while the song is ending.
    if (hitbox != null) hitbox.visible = false;
    pauseButton.visible = false;
    pauseCircle.visible = false;
    #end

    // Psych's `onEndSong` can return `Function_Stop` to delay the song end (used for outro videos).
    if (funkin.modding.psych.PsychLuaManager.onEndSong()) return;

    // Psych hides the time bar and its clock as soon as the song starts ending, so they do not sit
    // on screen over the results transition (`source-p` `PlayState.hx:2418`).
    if (songProgressBG != null) songProgressBG.visible = false;
    if (songProgressBar != null) songProgressBar.visible = false;
    if (songProgressText != null) songProgressText.visible = false;

    // Psych 1.0 renamed `onEndSong` to `onSongEnd`; mods in the wild use either name, so announce
    // the end under both. Informational - only `onEndSong` above can cancel the transition.
    callPsychLua('onSongEnd', []);

    // Check if any events want to prevent the song from ending.
    var event = new ScriptEvent(SONG_END, true);
    dispatchEvent(event);
    if (event.eventCanceled) return;

    deathCounter = 0;

    // TODO: This line of code makes me sad, but you can't really fix it without a breaking migration.
    // `easy`, `erect`, `normal-pico`, etc.
    var suffixedDifficulty = (currentVariation != Constants.DEFAULT_VARIATION
      && currentVariation != 'erect') ? '$currentDifficulty-${currentVariation}' : currentDifficulty;

    var isNewHighscore = false;
    var prevScoreData:Null<SaveScoreData> = Save.instance.getSongScore(currentSong.id, suffixedDifficulty);

    if (currentSong != null && currentSong.validScore)
    {
      // crackhead double thingie, sets whether was new highscore, AND saves the song!
      var data = {
        score: Std.int(songScore),
        tallies: {
          sick: Highscore.tallies.sick,
          good: Highscore.tallies.good,
          bad: Highscore.tallies.bad,
          shit: Highscore.tallies.shit,
          missed: Highscore.tallies.missed,
          combo: Highscore.tallies.combo,
          maxCombo: Highscore.tallies.maxCombo,
          totalNotesHit: Highscore.tallies.totalNotesHit,
          totalNotes: Highscore.tallies.totalNotes,
        },
      };

      // adds current song data into the tallies for the level (story levels)
      Highscore.talliesLevel = Highscore.combineTallies(Highscore.tallies, Highscore.talliesLevel);

      if (!isPracticeMode && !isBotPlayMode && !replayMode)
      {
        isNewHighscore = Save.instance.isSongHighScore(currentSong.id, suffixedDifficulty, data);

        // If no high score is present, save both score and rank.
        // If score or rank are better, save the highest one.
        // If neither are higher, nothing will change.
        Save.instance.applySongRank(currentSong.id, suffixedDifficulty, data);

        if (isNewHighscore)
        {
        }
      }
    }

    // 记录本局回放（练习/自动游玩/回放模式内部会跳过）。
    saveReplayRecord();

    if (PlayStatePlaylist.isStoryMode)
    {
      isNewHighscore = false;

      PlayStatePlaylist.campaignScore += Std.int(songScore);

      // Pop the next song ID from the list.
      // Returns null if the list is empty.
      var targetSongId:Null<String> = PlayStatePlaylist.playlistSongIds.shift();

      if (targetSongId == null)
      {
        if (currentSong.validScore)
        {
          var data = {
            score: PlayStatePlaylist.campaignScore,
            tallies: {
              // TODO: Sum up the values for the whole week!
              sick: 0,
              good: 0,
              bad: 0,
              shit: 0,
              missed: 0,
              combo: 0,
              maxCombo: 0,
              totalNotesHit: 0,
              totalNotes: 0,
            },
          };

          if (PlayStatePlaylist.campaignId != null)
          {
            if (Save.instance.isLevelHighScore(PlayStatePlaylist.campaignId, PlayStatePlaylist.campaignDifficulty, data))
            {
              Save.instance.setLevelScore(PlayStatePlaylist.campaignId, PlayStatePlaylist.campaignDifficulty, data);
              isNewHighscore = true;
            }
          }
        }

        if (isSubState)
        {
          this.close();
        }
        else
        {
          if (rightGoddamnNow)
          {
            moveToResultsScreen(isNewHighscore);
          }
          else
          {
            zoomIntoResultsScreen(isNewHighscore);
          }
        }
      }
      else
      {
        var difficulty:String = '';

        trace('Loading next song ($targetSongId : $difficulty)');

        // 这两行原来写着 `skipNextTransIn/Out = true`，但下面开的是 `MusicBeatSubState`
        // （→ `FlxSubState` → `FlxState`，整条线没有 `transitionIn()`）。静态标记不会被
        // 它消费，只会漏给下一个创建出来的 `MusicBeatState`——表现是「退歌回主菜单时
        // 黑场淡入被莫名跳过」。这里本来就没有黑场要压（帘幕负责遮）。

        FlxG.sound.music?.stop();
        vocals?.stop();

        // TODO: Softcode this cutscene.
        if (currentSong.id == 'eggnog')
        {
          var blackBG:FunkinSprite = new FunkinSprite(-FlxG.width * FlxG.camera.zoom, -FlxG.height * FlxG.camera.zoom);
          blackBG.makeSolidColor(FlxG.width * 3, FlxG.height * 3, FlxColor.BLACK);
          blackBG.scrollFactor.set();
          add(blackBG);
          camHUD.visible = false;
          isInCutscene = true;

          FunkinSound.playOnce(Paths.sound('Lights_Shut_off'), function()
          {
            // no camFollow so it centers on horror tree
            var targetSong:Song = SongRegistry.instance.fetchEntry(targetSongId) ?? throw 'Could not find a song with the ID $targetSongId';
            var targetVariation:String = currentVariation;
            if (!targetSong.hasDifficulty(PlayStatePlaylist.campaignDifficulty, currentVariation))
            {
              targetVariation = targetSong.getFirstValidVariation(PlayStatePlaylist.campaignDifficulty) ?? Constants.DEFAULT_VARIATION;
            }
            if (currentStage != null) this.remove(currentStage);
            LoadingState.loadPlayState({
              targetSong: targetSong,
              targetDifficulty: PlayStatePlaylist.campaignDifficulty,
              targetVariation: targetVariation,
              cameraFollowPoint: cameraFollowPoint.getPosition(),
            });
          });
        }
        else
        {
          var targetSong:Song = SongRegistry.instance.fetchEntry(targetSongId) ?? throw 'Could not find a song with ID $targetSongId';
          var targetVariation:String = currentVariation;
          if (!targetSong.hasDifficulty(PlayStatePlaylist.campaignDifficulty, currentVariation))
          {
            targetVariation = targetSong.getFirstValidVariation(PlayStatePlaylist.campaignDifficulty) ?? Constants.DEFAULT_VARIATION;
          }
          if (currentStage != null) this.remove(currentStage);
          LoadingState.loadPlayState({
            targetSong: targetSong,
            targetDifficulty: PlayStatePlaylist.campaignDifficulty,
            targetVariation: targetVariation,
            cameraFollowPoint: cameraFollowPoint.getPosition(),
          });
        }
      }
    }
    else
    {
      if (isSubState)
      {
        if (isPlaytestResults && !isBotPlayMode)
        {
          moveToResultsScreen(false, prevScoreData);
        }
        else
        {
          this.close();
        }
      }
      else
      {
        if (rightGoddamnNow)
        {
          moveToResultsScreen(isNewHighscore, prevScoreData);
        }
        else
        {
          zoomIntoResultsScreen(isNewHighscore, prevScoreData);
        }
      }
    }
  }

  public override function close():Void
  {
    criticalFailure = true; // Stop game updates.
    performCleanup();
    super.close();
  }

  /**
     * Perform necessary cleanup before leaving the PlayState.
     */
  function performCleanup():Void
  {
    // If the camera is being tweened, stop it.
    cancelAllCameraTweens();

    // 分数栏的弹跳 tween 也得收掉，否则它会在状态被销毁后继续写一个已经释放的文本。
    if (scoreTextTween != null)
    {
      scoreTextTween.cancel();
      scoreTextTween = null;
    }

    // 时间条的淡入同理。
    for (tween in progressFadeTweens)
    {
      tween?.cancel();
    }
    progressFadeTweens = [];

    // The multi-press ghost may still be fading out; drop it and its tween so nothing outlives the
    // state (a tween left running would keep touching a character that is about to be freed).
    destroyMultiPressGhost();

    // Dispatch the destroy event.
    dispatchEvent(new ScriptEvent(DESTROY, false));

    if (currentConversation != null)
    {
      remove(currentConversation);
      currentConversation.kill();
    }

    if (currentChart != null)
    {
      // TODO: Uncache the song.
    }

    // Prevent vwoosh timer from running outside PlayState (e.g Chart Editor)
    vwooshTimer.cancel();

    if (overrideMusic)
    {
      // Stop the music. Do NOT destroy it, something still references it!
      if (FlxG.sound.music != null) FlxG.sound.music.pause();
      if (vocals != null)
      {
        vocals.pause();
        remove(vocals);
      }
    }
    else
    {
      // Stop and destroy the music.
      if (FlxG.sound.music != null) FlxG.sound.music.pause();
      if (vocals != null)
      {
        vocals.destroy();
        remove(vocals);
      }
    }

    forEachPausedSound((s) -> s.destroy());

    if (VideoCutscene.isPlaying()) VideoCutscene.destroyVideo();

    // 背景视频挂在舞台上，搬走舞台之前必须先摘掉播放器（否则 hxvlc 的纹理跟着群组一起被释放，
    // 下一次绘制就是没有栈的原生崩溃）。
    VideoBackground.destroy();

    FlxTween.globalManager.clear();
    FlxTimer.globalManager.clear();

    // Remove reference to stage and remove sprites from it to save memory.
    if (currentStage != null)
    {
      remove(currentStage);
      currentStage.kill();
      currentStage = null;
    }

    GameOverSubState.reset();
    PauseSubState.reset();
    Countdown.reset();

    // Clear the static reference to this state.
    instance = null;
  }

  /**
     * Play the camera zoom animation and then move to the results screen once it's done.
     */
  function zoomIntoResultsScreen(isNewHighscore:Bool, ?prevScoreData:SaveScoreData):Void
  {
    trace('WENT TO RESULTS SCREEN!');

    // Stop camera zooming on beat.
    cameraZoomRate = 0;

    // Cancel camera and scroll tweening if it's active.
    cancelAllCameraTweens();
    cancelScrollSpeedTweens();

    // If the opponent is GF, zoom in on the opponent.
    // Else, if there is no GF, zoom in on BF.
    // Else, zoom in on GF.
    var boyfriend:Null<BaseCharacter> = currentStage?.getBoyfriend();
    var girlfriend:Null<BaseCharacter> = currentStage?.getGirlfriend();
    var dad:Null<BaseCharacter> = currentStage?.getDad();

    var targetDad:Bool = dad != null && PsychModHandler.isPsychGirlfriendCharacterId(dad.characterId);
    var targetBF:Bool = girlfriend == null && !targetDad;

    if (targetBF && boyfriend != null)
    {
      FlxG.camera.follow(boyfriend, null, 0.05);
    }
    else if (targetDad && dad != null)
    {
      FlxG.camera.follow(dad, null, 0.05);
    }
    else if (girlfriend != null)
    {
      FlxG.camera.follow(girlfriend, null, 0.05);
    }

    // TODO: Make target offset configurable.
    //
    // 原来这里是 `FlxG.camera.targetOffset.y -= 350; x += 20;` —— **瞬移**。玩家在歌声停下的同一
    // 帧看到画面往上跳一大截，这是整个收尾里最生硬的一下。改成补间：和上面 `follow` 的慢速 lerp
    // 叠在一起，镜头是「滑过去」而不是「跳过去」。
    final startOffsetX:Float = FlxG.camera.targetOffset.x;
    final startOffsetY:Float = FlxG.camera.targetOffset.y;
    FlxTween.tween(FlxG.camera.targetOffset, {x: startOffsetX + 20, y: startOffsetY - 350}, 0.7, {ease: FlxEase.quadOut});

    // 推近。`cameraZoomRate = 0` 之后，`update()` 里那段每帧写 `FlxG.camera.zoom` 的闸门是关着的
    // （闸门条件就是 `cameraZoomRate > 0`），所以这条补间独占 zoom，不会和节拍缩放抢写入点。
    FlxTween.tween(FlxG.camera, {zoom: FlxG.camera.zoom * 2.4}, 0.9, {ease: FlxEase.cubeIn});

    // HUD 先走：血条 / 分数 / 时间条在画面还亮着的时候淡出，压在黑场前面 —— 层次比「整个画面
    // 一起变黑」清楚。
    FlxTween.tween(camHUD, {alpha: 0}, 0.4, {ease: FlxEase.quadIn, startDelay: 0.1});

    // 黑场压晚、压短：0.75s 才开始，约 1.05s 进结果页。原来 0.6s 就黑完切走，而角色动作在
    // 0.8s —— 那个动作玩家一次都没机会看到。
    new FlxTimer().start(0.75, function(_)
    {
      camTransition.fade(FlxColor.BLACK, 0.3, false, function()
      {
        moveToResultsScreen(isNewHighscore, prevScoreData);
      });
    });

    // Zoom in on Girlfriend (or BF if no GF)
    new FlxTimer().start(0.35, function(_)
    {
      if (targetBF)
      {
        boyfriend?.animation.play('hey');
      }
      else if (targetDad)
      {
        dad?.animation.play('cheer');
      }
      else
      {
        girlfriend?.animation.play('cheer');
      }
    });
  }

  /**
     * Move to the results screen right goddamn now.
     */
  function moveToResultsScreen(isNewHighscore:Bool, ?prevScoreData:SaveScoreData):Void
  {
    var currentChart:SongDifficulty = currentChart ?? {
      trace('ERROR: Cannot move to results screen with a null chart.');
      return;
    }

    persistentUpdate = false;
    vocals?.stop();
    camHUD.alpha = 1;

    var talliesToUse:Tallies = PlayStatePlaylist.isStoryMode ? Highscore.talliesLevel : Highscore.tallies;

    // 结算主界面显示的成绩：默认是本机 tallies（房主＝P1 的真实成绩）。
    // 客端（P2）的本地 tallies 全是 0，要用房主广播的对手侧统计合成一份，
    // 否则客端打完一整首，结算页上分数/准确度/评级全是 0。
    var displayScore:Int = PlayStatePlaylist.isStoryMode ? PlayStatePlaylist.campaignScore : Std.int(songScore);
    var displayTallies:SaveScoreTallyData = {
      sick: talliesToUse.sick,
      good: talliesToUse.good,
      bad: talliesToUse.bad,
      shit: talliesToUse.shit,
      missed: talliesToUse.missed,
      combo: talliesToUse.combo,
      maxCombo: talliesToUse.maxCombo,
      totalNotesHit: talliesToUse.totalNotesHit,
      totalNotes: talliesToUse.totalNotes
    };

    #if sys
    if (funkin.net.NetSession.connected && !funkin.net.NetSession.isHost)
    {
      final net = funkin.net.NetSession;
      final oppTotal:Int = net.oppHits + net.oppMiss;
      final oppGood:Int = net.oppHits - net.oppGoodHits;

      // 对手侧的判定只分了「有效命中 / 命中 / miss」，没有 sick/good 细分；
      // 有效命中统一记到 sick 列，其余命中记 good（评级倾向乐观，但总数与 miss 准确）。
      displayScore = net.oppScore;
      displayTallies = {
        sick: net.oppGoodHits,
        good: oppGood > 0 ? oppGood : 0,
        bad: 0,
        shit: 0,
        missed: net.oppMiss,
        combo: net.oppCombo,
        maxCombo: net.oppMaxCombo,
        totalNotesHit: net.oppHits,
        totalNotes: oppTotal
      };
    }
    #end

    #if sys
    // 联机结算：先把本端成绩发给对方。
    // 结算界面是同一个 `ResultState`，它靠这条消息才知道「对手」那半张成绩单。
    // 阈值/公式和结算界面右侧的完成度一致（`Scoring.tallyCompletion`）。
    if (funkin.net.NetSession.connected)
    {
      final net = funkin.net.NetSession;
      final totalNotes:Int = talliesToUse.totalNotes;

      // ★ 客端控制的是对手侧，本地 tallies 全是 0（客端不做判定）。
      // 结算要报的是「自己那一侧」的真实成绩，所以客端得用房主广播过来的 P2 统计。
      final isHostPlayer:Bool = net.isHost;
      final myScore:Int = isHostPlayer ? Std.int(songScore) : net.oppScore;
      final myMissed:Int = isHostPlayer ? talliesToUse.missed : net.oppMiss;
      final myMaxCombo:Int = isHostPlayer ? talliesToUse.maxCombo : net.oppMaxCombo;
      final myGood:Int = isHostPlayer ? (talliesToUse.sick + talliesToUse.good) : net.oppGoodHits;

      // 对手侧的音符总数和玩家侧不一定相等（谱面两侧各自计数），所以客端用自己的分母。
      final myTotal:Int = isHostPlayer ? totalNotes : (net.oppHits + net.oppMiss);
      final accuracy:Float = myTotal == 0 ? 0.0
        : Math.max(0.0, Math.min(1.0, (myGood - myMissed) / myTotal));

      net.sendResult({
        name: net.myName,
        score: myScore,
        accuracy: accuracy,
        missed: myMissed,
        maxCombo: myMaxCombo
      });
    }
    #end

    var res:ResultState = new ResultState({
      storyMode: PlayStatePlaylist.isStoryMode,
      songId: currentChart.song.id,
      difficultyId: currentDifficulty,
      variationId: currentVariation,
      characterId: currentChart.characters.player,
      title: PlayStatePlaylist.isStoryMode ? ('${PlayStatePlaylist.campaignTitle}') : ('${currentChart.songName} by ${currentChart.songArtist}'),
      prevScoreData: prevScoreData,
      scoreData: {
        score: displayScore,
        tallies: displayTallies,
      },
      isNewHighscore: isNewHighscore,
      isPracticeMode: isPracticeMode,
      isBotPlayMode: isBotPlayMode,
    });
    this.persistentDraw = false;
    openSubState(res);
  }

  /**
     * Pauses music and vocals easily.
     */
  public function pauseMusic():Void
  {
    if (FlxG.sound.music != null) FlxG.sound.music.pause();
    if (vocals != null) vocals.pause();
  }

  //
  // 视频背景（自定义 API，不属于 Psych 原版）
  //
  // Lua 侧 `setVideoBackground()/clearVideoBackground()/setVideoBackgroundOption()` 与
  // HScript 侧 `game.setVideoBackground(...)` 都调到这里，实际实现在
  // {@link funkin.play.cutscene.VideoBackground}。
  //

  /**
   * 把一段视频铺成舞台背景（替换掉正在播的那一个）。
   *
   * @param path 绝对路径，或 mod 内相对路径（`videos/bg.mp4` / `bg.mp4` / `bg`）。
   * @param options 选项表，字段见 `VideoBackgroundOptions`（`loop` / `alpha` / `fit` / `zIndex` …）。
   * @return 是否开始播放（找不到文件、或平台没有视频能力时为 `false`）。
   */
  public function setVideoBackground(path:String, ?options:Dynamic = null):Bool
  {
    return VideoBackground.play(path, VideoBackground.optionsFromDynamic(options));
  }

  /**
   * 移除背景视频。
   */
  public function clearVideoBackground():Void
  {
    VideoBackground.destroy();
  }

  /**
   * 改背景视频的一个选项（`alpha` / `visible` / `scale` / `x` / `y` / `fit` / `zIndex` /
   * `camera` / `paused` / `loop` / `volume` / `rate` / `time` …）。
   *
   * @return 名字是否认识。
   */
  public function setVideoBackgroundOption(name:String, value:Dynamic):Bool
  {
    return VideoBackground.setOption(name, value);
  }

  /**
   * 当前背景视频的精灵（没有则 `null`）。脚本可以用它当 `setProperty` 的根。
   */
  public function getVideoBackground():Null<FlxSprite>
  {
    return VideoBackground.currentSprite();
  }

  /**
   * 算出「这一节该看的人」的相机焦点，**不改动镜头**。
   *
   * Psych 的 `moveCamera()` 里那串算术（`getMidpoint()` + `camera_position` + 舞台相机偏移，
   * boyfriend 的 x 取负 —— 由 {@link Stage.applyPsychCameraQuirk} 折进偏移里）就集中在这里，
   * 三处调用方共用：分节事件（需要拿目标点去补间）、`moveCamera()`（直接落地）、
   * `moveCameraSection()`。
   *
   * 用**现算**的焦点而不是加载时的缓存点（{@link BaseCharacter.cameraFocusPoint}）：后者只在
   * `set_x`/`set_y` 时平移，角色被脚本改过缩放（`setProperty('dad.scale.x', …)`）、换过角色、
   * 或者 `width/height` 变了之后，中心会偏 `(旧尺寸 − 新尺寸)/2`，镜头于是「对着角色的边上」。
   *
   * @param isDad 是否看对手（`false` = 看玩家）。
   * @param isGF  是否看 Girlfriend。
   * @param point 复用的点，省略则新建。
   * @return 目标点；角色不存在时返回 `null`。
   */
  public function getCameraFocusPoint(isDad:Bool = false, isGF:Bool = false, ?point:FlxPoint):Null<FlxPoint>
  {
    var character:Null<BaseCharacter> = null;
    if (isGF) character = currentStage?.getGirlfriend();
    else if (isDad) character = currentStage?.getDad();
    else character = currentStage?.getBoyfriend();

    if (character == null) return null;

    return character.cameraFocusPointLive(point == null ? new FlxPoint() : point);
  }

  /**
   * Psych 的 `PlayState.moveCamera(isDad, isGF)`：把镜头目标挪到「这一节该看的人」身上。
   *
   * 它是 Psych 公开给 mod 的 API —— 谱面作者的自定义事件脚本会很直接地调它：
   *
   * ```
   * runHaxeCode("game.moveCamera(true, false); game.callOnLuas('onMoveCamera', ['dad']);")
   * ```
   *
   * （`bpdyk/custom_events/Force Cam Section.lua` 就是这么写的）。我们此前没有这个方法，HScript
   * 一调就报 `Invalid access to field moveCamera` 并中断整段片段 —— 于是「强制切到某个角色」的
   * 事件完全失效，镜头留在上一节的角色身上，这就是「相机没对准角色」最直接的一条。
   *
   * 这里**不看** `isCameraOnForcedPos`：Psych 的 `moveCamera` 从不检查它，闸门在上层
   * （`PlayState.update` 里那个 `!isCameraOnForcedPos`）。放在这里等于把脚本显式要求的一次
   * 切换吞掉。
   *
   * @param isDad 是否看对手（`false` = 看玩家）。
   * @param isGF  是否看 Girlfriend；Psych 的 `moveCamera` 第二参数在不少 mod 里这样用。
   * @return 是否真的挪了（角色不存在时返回 `false`）。
   */
  public function moveCamera(isDad:Bool = false, isGF:Bool = false):Bool
  {
    final focus:Null<FlxPoint> = getCameraFocusPoint(isDad, isGF, psychCameraFocusTmp);
    if (focus == null) return false;

    cameraFollowPoint.setPosition(focus.x, focus.y);
    return true;
  }

  /**
   * Psych 的 `moveCameraToGirlfriend()`。
   */
  public function moveCameraToGirlfriend():Bool
  {
    return moveCamera(false, true);
  }

  /**
   * Psych 的 `moveCameraSection(?section)`：按谱面当前这一节重瞄镜头，并在重瞄后给脚本发
   * `onMoveCamera`（Psych 就是这么通知 modchart 的）。
   *
   * V-Slice 的分节事件（导入期合成的 `FocusCamera`）走的是同一套 {@link getCameraFocusPoint}
   * 算术，所以 `runHaxeCode` 里手调这个方法与谱面事件不会有两套口径。
   *
   * @param section 忽略。Psych 用它去查 `SONG.notes[section]`，但那边保留的是原生谱面数组；
   *                我们运行期只有「按时间排序的合成事件」，没有「节号 → 该节数据」的索引。
   *                好在 Psych 自己的 update 也是无参调用，mod 几乎不会传；传了就等于「按当前
   *                播放位置重瞄」。
   */
  public function moveCameraSection(?section:Null<Int>):Void
  {
    if (psychGfSection() && currentStage?.getGirlfriend() != null)
    {
      if (moveCameraToGirlfriend()) PsychLuaManager.onMoveCamera('gf');
      return;
    }

    var isDad:Bool = !psychMustHitSection();
    if (moveCamera(isDad)) PsychLuaManager.onMoveCamera(isDad ? 'dad' : 'boyfriend');
  }

  /**
   * Psych 的 `callOnLuas`（`PlayState.callOnLuas`）：让 `runHaxeCode` 片段能反过来触发 Lua 回调。
   *
   * 自定义事件脚本的标准写法是「`game.moveCamera(...)` 之后紧跟 `game.callOnLuas('onMoveCamera',
   * [...])`」，缺了它 HScript 片段照样会中断，前半句的镜头切换也一起失效。
   *
   * @param func 回调名。
   * @param args 参数表。
   * @return 始终 `null`：Psych 这里返回的是最后一个脚本的返回值，我们只做通知。
   */
  public function callOnLuas(func:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false):Dynamic
  {
    if (func == null) return null;
    PsychLuaManager.call(func, args == null ? [] : args);
    return null;
  }

  /**
     * Resets the camera's zoom level and focus point.
     */
  public function resetCamera(resetZoom:Bool = true, cancelTweens:Bool = true, snap:Bool = true):Void
  {
    // Cancel camera tweens if any are active.
    if (cancelTweens)
    {
      cancelAllCameraTweens();
    }

    // Psych 每帧把 `followLerp` 写成 `0.04 * cameraSpeed * playbackRate`；这里也必须带上
    // `cameraSpeed`，否则每次分节重瞄都会把舞台声明的 `camera_speed` 冲回默认值 —— 一个说了
    // `camera_speed: 0.6` 的舞台会在分节后突然变「跟得很紧」，看起来像镜头在角色之间弹。
    FlxG.camera.follow(cameraFollowPoint, LOCKON, Constants.DEFAULT_CAMERA_FOLLOW_RATE * psychCameraSpeed * playbackRate);
    FlxG.camera.targetOffset.set();

    if (resetZoom)
    {
      resetCameraZoom();
    }

    // Snap the camera to the follow point immediately.
    if (snap) FlxG.camera.focusOn(cameraFollowPoint.getPosition());
  }

  /**
     * Sets the camera follow point's position and tweens the camera there.
     */
  public function tweenCameraToPosition(x:Float = 0, y:Float = 0, duration:Float = 0, ?ease:Null<Float->Float>):Void
  {
    cameraFollowPoint.setPosition(x, y);
    tweenCameraToFollowPoint(duration, ease);
  }

  /**
     * Disables camera following and tweens the camera to the follow point manually.
     */
  public function tweenCameraToFollowPoint(duration:Float = 0, ?ease:Null<Float->Float>):Void
  {
    // Cancel the current tween if it's active.
    cancelCameraFollowTween();

    if (duration == 0)
    {
      // Instant movement. Just reset the camera to force it to the follow point.
      resetCamera(false, false);
    }
    else
    {
      // Disable camera following for the duration of the tween.
      @:nullSafety(Off)
      FlxG.camera.target = null;

      var adjustedDuration:Float = duration / playbackRate;

      // Follow tween! Caching it so we can cancel/pause it later if needed.
      var followPos:FlxPoint = cameraFollowPoint.getPosition() - FlxPoint.weak(FlxG.camera.width * 0.5, FlxG.camera.height * 0.5);
      cameraFollowTween = FlxTween.tween(FlxG.camera.scroll, {x: followPos.x, y: followPos.y}, adjustedDuration, {
        ease: ease,
        onComplete: function(_)
        {
          resetCamera(false, false); // Re-enable camera following when the tween is complete.
        }
      });
    }
  }

  public function cancelCameraFollowTween()
  {
    if (cameraFollowTween != null)
    {
      cameraFollowTween.cancel();
    }
  }

  /**
     * Tweens the camera zoom to the desired amount.
     */
  public function tweenCameraZoom(zoom:Float = 1, duration:Float = 0, direct:Bool = false, ?ease:Null<Float->Float>):Void
  {
    // Cancel the current tween if it's active.
    cancelCameraZoomTween();

    // Direct mode: Set zoom directly.
    // Stage mode: Set zoom as a multiplier of the current stage's default zoom.
    var targetZoom = zoom * (direct ? FlxCamera.defaultZoom : stageZoom);

    if (duration == 0)
    {
      // Instant zoom. No tween needed.
      currentCameraZoom = targetZoom;
    }
    else
    {
      // Zoom tween! Caching it so we can cancel/pause it later if needed.
      var adjustedDuration:Float = duration / playbackRate;
      cameraZoomTween = FlxTween.tween(this, {currentCameraZoom: targetZoom}, adjustedDuration, {ease: ease});
    }
  }

  /**
   * Psych 的 `Add Camera Zoom`：把镜头「提一下」再让它自己落回去。
   *
   * 与 `tweenCameraZoom` 的区别是**不改基准值**：加成写进 `psychZoomNudge`，在 `update` 里按
   * `exp(-elapsed * 3.125 * camZoomingDecay)` 衰减到 0（Psych 的 `camZoomingDecay` 默认 1）。
   * HUD 侧照抄 Psych：直接加 `camHUD.zoom`，同样由 `update` 拉回 `defaultHUDCameraZoom`。
   *
   * @param cameraAmount 游戏镜头的额外缩放（Psych 默认 0.015）。
   * @param hudAmount    HUD 相机的额外缩放（Psych 默认 0.03）。
   */
  public function psychAddCameraZoom(cameraAmount:Float, hudAmount:Float):Void
  {
    if (isMinimalMode) return;

    // Psych 也有一道 `FlxG.camera.zoom < 1.35` 的闸门，避免密集事件把镜头推到离谱。
    if (FlxG.camera != null && FlxG.camera.zoom >= 1.35) return;

    psychZoomNudge += cameraAmount;
    if (psychZoomNudge > PSYCH_ZOOM_NUDGE_MAX) psychZoomNudge = PSYCH_ZOOM_NUDGE_MAX;
    if (psychZoomNudge < -PSYCH_ZOOM_NUDGE_MAX) psychZoomNudge = -PSYCH_ZOOM_NUDGE_MAX;

    if (camHUD != null) camHUD.zoom += hudAmount;

    // 旧实现在这里 `FlxG.camera.zoom = (base + nudge) * bop` 直接贴上去，于是「上一步还在缓动
    // 途中」的镜头会被瞬间拽到目标值 —— 密集 `Add Camera Zoom` 的谱面里那就是一下一下的抽搐。
    // 现在只改**目标**（nudge），由 update 的缓动带过去；因为 nudge 本身也按同一速率衰减，
    // 缓动几乎贴住它，脉冲幅度几乎不变（实测首帧可达峰值 95%），但不会再有硬跳。
  }

  public function cancelCameraZoomTween():Void
  {
    if (cameraZoomTween != null)
    {
      cameraZoomTween.cancel();
    }
  }

  /**
     * Cancel all active camera tweens simultaneously.
     */
  public function cancelAllCameraTweens()
  {
    cancelCameraFollowTween();
    cancelCameraZoomTween();
  }

  var prevScrollTargets:Array<Dynamic> = []; // used to snap scroll speed when things go unruly

  /**
     * The magical function that shall tween the scroll speed.
     */
  public function tweenScrollSpeed(?speed:Float, duration:Float = 0, ?ease:Null<Float->Float>, strumlines:Array<String>):Void
  {
    // Cancel the current tween if it's active.
    cancelScrollSpeedTweens();

    // Snap to previous event value to prevent the tween breaking when another event cancels the previous tween.
    for (i in prevScrollTargets)
    {
      var value:Float = i[0];
      var strum:Strumline = Reflect.getProperty(this, i[1]);
      strum.scrollSpeed = value;
    }

    // for next event, clean array.
    prevScrollTargets = [];

    for (i in strumlines)
    {
      var value:Float = speed ?? 0;
      var strum:Strumline = Reflect.getProperty(this, i);

      if (duration == 0)
      {
        strum.scrollSpeed = value;
      }
      else
      {
        var adjustedDuration:Float = duration / playbackRate;

        scrollSpeedTweens.push(FlxTween.tween(strum, {
          'scrollSpeed': value
        }, adjustedDuration, {ease: ease}));
      }
      // make sure charts dont break if the charter is dumb and stupid
      prevScrollTargets.push([value, i]);
    }
  }

  public function cancelScrollSpeedTweens()
  {
    for (tween in scrollSpeedTweens)
    {
      if (tween != null)
      {
        tween.cancel();
      }
    }
    scrollSpeedTweens = [];
  }

  function forEachPausedSound(f:FlxSound->Void):Void
  {
    for (sound in soundsPausedBySubState)
    {
      f(sound);
    }
    soundsPausedBySubState.clear();
  }

  /**
     * Jumps forward or backward a number of sections in the song.
     * Accounts for BPM changes.
     * @param sections The number of sections to jump, negative to go backwards.
     * @param preventDeath Decides if time skip should prevent player from dying.
     */
  function changeSection(sections:Int, preventDeath:Bool = false):Void
  {
    // FlxG.sound.music.pause();

    var targetTimeSteps:Float = Conductor.instance.currentStepTime + (Conductor.instance.stepsPerMeasure * sections);
    var targetTimeMs:Float = Conductor.instance.getStepTimeInMs(targetTimeSteps);

    // Don't go back in time to before the song started.
    targetTimeMs = Math.max(0, targetTimeMs);

    if (FlxG.sound.music != null)
    {
      FlxG.sound.music.time = targetTimeMs;
    }

    handleSkippedNotes();
    SongEventRegistry.handleSkippedEvents(songEvents, Conductor.instance.songPosition);
    if (FlxG.sound.music != null && FlxG.sound.music.playing && preventDeath) regenNoteData(FlxG.sound.music.time);

    Conductor.instance.update(FlxG.sound?.music?.time ?? 0.0);

    resyncVocals();
  }
}
