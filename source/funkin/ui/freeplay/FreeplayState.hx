package funkin.ui.freeplay;

import flixel.FlxCamera;
import flixel.FlxBasic;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.addons.transition.FlxTransitionableState;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.group.FlxSpriteGroup.FlxSpriteGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import openfl.filters.ShaderFilter;
import flixel.util.FlxTimer;
import funkin.audio.FunkinSound;
import funkin.data.freeplay.player.PlayerRegistry;
import funkin.ui.freeplay.dj.BaseFreeplayDJ;
import funkin.ui.freeplay.dj.AnimateAtlasFreeplayDJ;
import funkin.ui.freeplay.dj.SparrowFreeplayDJ;
import funkin.ui.freeplay.dj.MultiSparrowFreeplayDJ;
import funkin.ui.freeplay.dj.PackerFreeplayDJ;
import funkin.data.freeplay.style.FreeplayStyleRegistry;
import funkin.data.song.SongRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.effects.IntervalShake;
import funkin.graphics.FunkinCamera;
import funkin.graphics.FunkinSprite;
import funkin.graphics.shaders.AngleMask;
import funkin.graphics.shaders.BlueFade;
import funkin.graphics.shaders.HSVShader;
import funkin.graphics.shaders.PureColor;
import funkin.input.Controls;
import funkin.modding.ContentSource;
import funkin.modding.ContentSourceUtil;
import funkin.modding.PsychModHandler;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.play.PlayState;
import funkin.play.PlayStatePlaylist;
import funkin.play.Replay;
import funkin.play.Replay.ReplaySave;
import funkin.play.scoring.Scoring;
import funkin.play.scoring.Scoring.ScoringRank;
import funkin.play.song.Song;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongNoteData;
import funkin.save.Save;
import funkin.save.Save.SaveScoreData;
import funkin.ui.AtlasText;
import funkin.ui.ContentSourceTabs;
import funkin.ui.FullScreenScaleMode;
import funkin.ui.MusicBeatSubState;
import funkin.ui.freeplay.backcards.*;
import funkin.ui.freeplay.components.AlbumVisualizer;
import funkin.ui.freeplay.components.DifficultySprite;
import funkin.ui.freeplay.DailyQuote.DailyQuoteBar;
import funkin.ui.freeplay.DailyQuote.DailyQuoteApi;
import funkin.ui.freeplay.DailyQuote.DailyQuoteConfig;
import funkin.ui.freeplay.DailyQuote.DailyQuotePosition;
import funkin.ui.freeplay.charselect.PlayableCharacter;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.story.Level;
import funkin.ui.transition.FlatWipe;
import funkin.ui.transition.FlatExit;
import funkin.ui.transition.FlatExit.ExitSpec;
import funkin.ui.transition.SwitchCurtain;
import funkin.ui.transition.LoadingState;
import funkin.ui.transition.stickers.StickerSubState;
import funkin.ui.theme.ThemePresets;
import funkin.ui.theme.ThemeState;
import funkin.util.HapticUtil;
import funkin.util.L10n;
import funkin.util.MathUtil;
import funkin.util.SortUtil;
import openfl.display.BlendMode;
import funkin.ui.freeplay.DifficultyDot;
import funkin.ui.freeplay.FreeplayDetailPanel.FreeplayChartInfo;
#if sys
// 歌曲 Lua 编辑器要的上下文结构（同一模块里的 typedef，不 import 解析不到）。
import funkin.ui.freeplay.SongLuaEditorState.SongLuaContext;
#end
#if FEATURE_CHART_EDITOR
import funkin.ui.debug.charting.ChartEditorState;
#end
#if FEATURE_STAGE_EDITOR
import funkin.ui.debug.stageeditor.StageEditorState;
#end
#if FEATURE_DISCORD_RPC
import funkin.api.discord.DiscordClient;
#end
// 桌面上 `TouchUtil` 的 `touch` 就是鼠标（`TouchUtil.get_touch` 非 mobile 分支返回 `FlxMouse`），
// 右缘滚动条在桌面也要能用，所以这个 import 不能跟着 FEATURE_TOUCH_CONTROLS 一起裁掉。
import funkin.util.TouchUtil;
#if FEATURE_TOUCH_CONTROLS
import funkin.util.SwipeUtil;
import funkin.mobile.input.ControlsHandler;
#end

/**
 * The state for the freeplay menu, allowing the player to select any song to play.
 */
@:nullSafety
class FreeplayState extends MusicBeatSubState
{
  //
  // Params
  //

  /**
   * The current character for this FreeplayState.
   * You can't change this without transitioning to a new FreeplayState.
   */
  final currentCharacterId:String;

  final currentCharacter:PlayableCharacter;

  /**
   * For the audio preview, the duration of the fade-in effect.
   */
  public static final FADE_IN_DURATION:Float = 0.5;

  /**
   * For the audio preview, the duration of the fade-out effect.
   *
   */
  public static final FADE_OUT_DURATION:Float = 0.25;

  /**
   * For the audio preview, the volume at which the fade-in starts.
   */
  public static final FADE_IN_START_VOLUME:Float = 0.25;

  /**
   * For the audio preview, the volume at which the fade-in ends.
   */
  public static final FADE_IN_END_VOLUME:Float = 1.0;

  /**
   * For the audio preview, the volume at which the fade-out starts.
   */
  public static final FADE_OUT_END_VOLUME:Float = 0.0;

  /**
   * For scaling some sprites on wide displays.
   */
  public static var CUTOUT_WIDTH:Float = FullScreenScaleMode.gameCutoutSize.x / 1.5;

  /**
   * For positioning the DJ on wide displays.
   */
  public static final DJ_POS_MULTI:Float = 0.44;

  /**
   * For positioning the songs list on wide displays.
   */
  public static final SONGS_POS_MULTI:Float = 0.75;

  /**
   * For positioning the difficulty dots (right side, next to the difficulty sprite, above the album).
   */
  public static final DEFAULT_DOTS_GROUP_POS:Array<Int> = [FlxG.width - 560 - Std.int(FullScreenScaleMode.gameNotchSize.x), 150];

  /**
   * For the audio preview, the time to wait before attempting to load a song preview.
   */
  public static final FADE_IN_DELAY:Float = 0.25;

  public var uiStateMachine:UIStateMachine = new UIStateMachine();

  var songs:Array<Null<FreeplaySongData>> = [];

  var curSelected:Int = 0;
  // curSelectedFloat is used for mobile to get "inbetween" selections for swipe/scrolling/momentum stuff
  var curSelectedFloat:Float = 0;

  /** 上一帧视觉高亮的成员索引；只更新切换的两行，避免每帧扫描整张歌单。 */
  var lastVisualSelection:Int = -1;

  /** 上次裁剪时的相机位置；相机移动不足一小段时无需重复遍历整张歌单。 */
  var lastCullScrollY:Float = Math.NaN;

  /**
   * 歌单平滑滚动：`curSelectedFloat` 每帧向这个值缓动逼近。
   *
   * 键盘/滚轮只改 `curSelected`（整数），`curSelectedFloat` 由 {@link updateSelectionScroll}
   * 按指数缓动追过去 —— 和设置页 `FlatScroll` 的 `renderOffset/targetOffset` 是同一套做法，
   * 所以两边手感一致，不再「一格一格硬跳」。
   */
  var curSelectedTarget:Float = 0;

  // ---- NOVA 行卡片：自由滚动列表（仿 source-nf MouseMove）----
  /** 列表首行（members[0]）当前的顶部 Y；所有行按 `listScrollY + index * rowStep` 排布。 */
  var listScrollY:Float = 0;

  /** 列表滚动目标（滚轮/拖动/键盘居中都会改它，再非线性缓动到 `listScrollY`）。 */
  var listScrollTargetY:Float = 0;

  /** 松手后的惯性速度（px/s）。 */
  var listScrollVelocity:Float = 0;

  var listScrollInitialized:Bool = false;

  // 拖动/滚轮手势（右半屏，与 source-nf 的 mouseLimit 一致）
  var listDragPending:Bool = false;
  var listDragging:Bool = false;
  var listDragStartY:Float = 0;
  var listDragLastY:Float = 0;
  var listDragStartTick:Float = 0;
  var listDragDistance:Float = 0;
  var listDragVelocity:Float = 0;
  /** 这次松手是拖动结束：吞掉随后的「点击卡片」，避免拖完误进歌。 */
  var listSuppressClick:Bool = false;

  /** 平滑滚动的收敛速度（越大越快停）。和 `FlatScroll.SMOOTH_RATE` 保持同一量级。
   *  22 让一次翻页约 0.1s 到位，比原来的 14 明显跟手，又不会硬跳。 */
  static inline final SELECT_SCROLL_RATE:Float = 22.0;

  /**
   * 待提交的选中行（`-1` = 没有待提交）。
   *
   * 键盘长按、滚轮连滚和触摸拖动现在是**同一条语义**：滚动过程只移动列表与高亮
   * （`curSelectedFloat` / `curSelectedTarget` 走这个值），不动 `curSelected`。
   * 停止输入 `SELECT_COMMIT_DELAY` 秒后由 {@link commitPendingSelection} 一次性提交，
   * 这时才换预览音频、重算分数/难度、刷新详情面板。
   *
   * 以前键盘/滚轮是逐格即时提交的：按住方向键从头滚到尾，等于每一格都解一次谱面统计、
   * 换一次预览音频、重建一次详情面板 —— 这就是「滚动时一顿一顿」的来源。
   */
  var pendingSelection:Int = -1;

  /** 距最后一次滚动输入的秒数，到 {@link SELECT_COMMIT_DELAY} 就提交。 */
  var selectionIdleTimer:Float = 0;

  /** 滚动停下多久才提交选中（秒）。短到感觉不到延迟，长到能吞掉连发间隙（0.055s）。 */
  static inline final SELECT_COMMIT_DELAY:Float = 0.16;

  /** 随机抽签动画是否在跑（期间 `curSelected` 由动画独占）。 */
  var rouletteActive:Bool = false;

  /** 按住方向键多久开始连发（秒）。旧值 0.9 —— 按住后将近一秒界面完全没反应。 */
  static inline final SELECT_REPEAT_DELAY:Float = 0.25;

  /** 进入连发后的重复间隔（秒）。 */
  static inline final SELECT_REPEAT_INTERVAL:Float = 0.055;

  /**
   * 「随机曲目」抽签动画的参数。
   *
   * 表现是：列表快速滚过一长串行、逐渐减速，最后停在抽中的那一行。16 格 ≈ 1 秒 ——
   * 短到不烦人，长到能看清「确实在抽」。一上来直接跳到结果的话，玩家只会觉得
   * 「点了没反应，然后突然进歌」。
   */
  static inline final ROULETTE_STEPS:Int = 16;

  /** 抽签至少要滚过这么多格：目标就在隔壁时也得「转起来」。 */
  static inline final ROULETTE_MIN_TRAVEL:Int = 9;

  /** 起手每格间隔（几乎连成一片）。 */
  static inline final ROULETTE_STEP_FAST:Float = 0.035;

  /** 落定前每格间隔（能看清一格一格地停）。 */
  static inline final ROULETTE_STEP_SLOW:Float = 0.17;

  /**
   * 镜头的收敛速度（越大越跟手；越小越「懒」，拖尾越明显）。
   *
   * 镜头跟随现在是**真·相机跟随**：胶囊是绝对世界坐标（`intendedY(slot)`），
   * `funnyCam.scroll.y` 直接追选中胶囊，选中行由相机保持在屏幕上固定的那一行。
   * 以前那版只是「相对进界面位置最多平移 34px」的微视差，翻两首撞到上限后镜头就再也不动，
   * 肉眼看就是「镜头完全不跟随」。现在没有钳位，翻到第 N 首镜头就滚 N 行，永远跟得上。
   */
  static inline final CAMERA_FOLLOW_RATE:Float = 36.0;

  /**
   * 第一帧是否已经「对齐」过。
   *
   * 进入界面时 `curSelected` 会先被恢复到存档里记的那首（`rememberedSongId`），如果这时候
   * 直接走缓动，列表会从第 0 首一路滑过去 —— 看着像抽风。第一帧直接拍到位，之后才开始缓动。
   */
  var selectionSnapped:Bool = false;

  /**
   * Currently selected difficulty, in string form.
   */
  var currentDifficulty:String = Constants.DEFAULT_DIFFICULTY;

  /**
   *  Current variation: default, erect, pico, bf, etc.
   */
  var currentVariation:String = Constants.DEFAULT_VARIATION;

  var fpScoreDisplay:FreeplayScore;

  var txtCompletion:AtlasText;
  var lerpCompletion:Float = 0;
  var intendedCompletion:Float = 0;
  var lerpScore:Float = 0;
  var intendedScore:Int = 0;

  var grpDifficulties:FlxTypedSpriteGroup<DifficultySprite>;
  var difficultyDots:FlxTypedSpriteGroup<DifficultyDot>;

  /**
   *  An array of preview timers, so that we can prevent the timers from overlapping.
   */
  var previewTimers:Array<FlxTimer> = [];

  /**
   * 歌曲预览是按百分比截取的音频片段（music.time 从 0 计），
   * 这里存预览起点对应的整首歌时间偏移（ms），让 Conductor 的 beatHit 对齐预览音乐的真实节拍。
   */
  var previewPosOffset:Float = 0;

  /**
   * Bit of a utility var to get the currently displayed DifficultySprite
   *
   * The getter looks like this
   * `return grpDifficulties.members.filter(d -> d.difficultyId == currentDifficulty)[0];`
   */
  var currentDifficultySprite(get, never):DifficultySprite;

  function get_currentDifficultySprite():DifficultySprite
  {
    return grpDifficulties.members.filter(d -> d.difficultyId == currentDifficulty)[0];
  }

  /**
   * 只放大难度贴图的**点击区域**，不改它的显示大小。
   *
   * 上游原本写的是 `diffSprite.height *= 2.5;`（commit `fix: Increase hitbox vertically for
   * difficulty sprite`），但 `height` 在 `FlxSprite` 里不只是碰撞矩形 —— `draw()` 会按
   * `scale * frameWidth/frameHeight` 绘制，而 `updateHitbox()` 又用 `frameHeight` 反推
   * `height`。直接改 `height` 会让贴图**纵向被拉伸 2.5 倍**，看起来就是「难度图变形、
   * 位置偏高」，而不是点击区域变大。
   *
   * 改成只往下扩 `offset.y`（配合 `height` 一起放），等效于点击区域变高，但 `scale` 不变，
   * 画面保持原始比例。纵向以中心为基准扩，所以图片位置不会跑。
   */
  function enlargeDifficultyHitbox(sprite:FlxSprite):Void
  {
    if (sprite == null) return;

    final baseHeight:Float = Math.abs(sprite.scale.y) * sprite.frameHeight;
    final extra:Float = baseHeight * 1.5;
    sprite.height = baseHeight + extra;
    // 向上、下各扩一半，视觉中心不变。
    sprite.offset.y = -extra * 0.5;
  }

  /**
   * Another utility var, this one gets our current selected capsule easily
   */
  var currentCapsule(get, never):SongMenuItem;

  function get_currentCapsule():SongMenuItem
  {
    return grpCapsules.members[curSelected];
  }

  var grpCapsules:SongItemGroup;

  /** 行列表顶部的淡出遮罩（见 {@link createListFade}）。 */
  var listFade:Null<FlxGroup> = null;

  /**
   * 曾经的 Freeplay DJ。已按需求移除，永远为 `null`——所有调用点都是 `dj?.xxx()`，
   * 所以这里保留字段只是为了不让那一堆脚本钩子报空。
   */
  var dj:Null<BaseFreeplayDJ> = null;

  #if FEATURE_TOUCH_CONTROLS
  var capsuleHitbox:FlxObject = new FlxObject((CUTOUT_WIDTH * SONGS_POS_MULTI) + 20, 150, CUTOUT_WIDTH + 500, 576);

  // ---- 手机端的「角色选择」按钮 ----
  // 桌面上进角色选择是 `TAB`（`FREEPLAY_CHAR_SELECT`）；触屏玩家原来**完全没有入口**，
  // 只能一直用同一个角色。这里补一个圆角按钮，图标直接取当前角色的像素头像，
  // 摆在「返回」按钮左边（和它同一行、同一个底部留白）。
  #if FEATURE_TOUCH_CONTROLS
  var charSelectButton:Null<FlxSpriteGroup> = null;
  var charSelectHitbox:Null<FlxObject> = null;
  var charSelectButtonEntered:Bool = false;

  /** 按钮停稳后的 x（入场 tween 的终点）。 */
  var charSelectButtonRestX:Float = 0;
  #end

  static inline final CHAR_BTN_SIZE:Int = 96;
  static inline final CHAR_BTN_ICON_SIZE:Int = 72;
  #end

  var albumRoll:AlbumRoll;

  /**
   * 专辑背后的频谱可视化（跟随当前音乐，绘制于专辑之后）。
   */
  var albumVisualizer:Null<AlbumVisualizer>;

  /**
   * 顶部搜索按钮（点击打开搜索条）。
   */
  var searchButton:Null<FlxSpriteGroup>;

  var letterSort:LetterSort;

  /**
   * The song search overlay. Only owns the keyboard while it is open; see `handleInputs()`.
   */
  var searchBar:FreeplaySearchBar;

  /**
   * The filter that was active before the search box took over, so that cancelling the search puts
   * the list back the way the player left it (including any letter-sort tab).
   */
  var searchPreviousFilter:Null<SongFilter> = null;

  var exitMovers:ExitMoverData = new Map();

  // ---- 右缘歌单滚动条 ----
  // 行卡片右端有 80px 是伸出屏幕外的（`ROW_RIGHT_BLEED`），滚动条就放在这条「出血区」里，
  // 视觉上不压任何内容；触摸判定是加宽过的热区，拖它不会误触发行卡片拖动（见各自守卫）。
  static inline final SCROLLBAR_WIDTH:Float = 8;
  static inline final SCROLLBAR_RIGHT_MARGIN:Float = 6;
  static inline final SCROLLBAR_TOP:Float = 140;
  static inline final SCROLLBAR_BOTTOM_MARGIN:Float = 130;

  /** 有底部功能条时，滚动条要停在功能条上面（数值不能做成 `inline`：它引用了别的类的字段）。 */
  static final SCROLLBAR_BOTTOM_MARGIN_BAR:Float = 12 + FreeplayBottomBar.RESERVED_HEIGHT;

  /// 热区比轨道宽出来的边（手指精度差，纯轨道宽度 8px 几乎点不中）。
  static inline final SCROLLBAR_TOUCH_PAD:Float = 16;
  static inline final SCROLLBAR_MIN_THUMB:Float = 44;

  var songScrollbarTrack:Null<FlxSprite> = null;
  var songScrollbarThumb:Null<FlxSprite> = null;
  /// 加宽的触摸/鼠标热区（`FlxObject`，只参与命中，不绘制）。
  var songScrollbarHit:Null<FlxObject> = null;
  var songScrollbarDragging:Bool = false;
  /// 按下时记录的「手指相对滑块顶边」的偏移，拖动中保持抓手不跳变。
  var songScrollbarGrabOffset:Float = 0;
  var songScrollbarTrackY:Float = 0;
  var songScrollbarTrackH:Float = 0;
  /// 当前滑块高度；只在变化超过 1px 时重生成贴图。
  var songScrollbarThumbH:Float = -1;

  var diffSelLeft:DifficultySelector;
  var diffSelRight:DifficultySelector;

  var exitMoversCharSel:ExitMoverData = new Map();

  var stickerSubState:Null<StickerSubState> = null;

  /**
   * The difficulty we were on when this menu was last accessed.
   */
  public static var rememberedDifficulty:String = Constants.DEFAULT_DIFFICULTY;

  /**
   * The song we were on when this menu was last accessed.
   * NOTE: `null` if the last song was `Random`.
   */
  public static var rememberedSongId:Null<String> = 'tutorial';

  /**
   * The character we were on when this menu was last accessed.
   */
  public static var rememberedCharacterId:String = Constants.DEFAULT_CHARACTER;

  /**
   * The remembered variation we were on when this menu was last accessed.
   */
  public static var rememberedVariation:String = Constants.DEFAULT_VARIATION;

  public var funnyCam:FunkinCamera;

  var rankCamera:FunkinCamera;
  var rankBg:FunkinSprite;
  var rankVignette:FlxSprite;

  // We can use this without doing Null<BackingCard> because we initialize it in new()

  /**
   * The card behind the DJ !
   *
   * 简化后恒为 `null`：DJ 与背板美术都移除了，调用点全部是 `backingCard?.xxx()`。
   */
  var backingCard:Null<BackingCard> = null;

  /**
   * 背景层：模糊的 `menuBG` + 铺满屏幕的音频可视化条，颜色跟着当前歌曲的对手角色走。
   */
  var backdrop:Null<FreeplayBackdrop> = null;

  var fadeShader:BlueFade = new BlueFade();

  // ---- NovaFlare 风格布局（左侧详情弹窗 + 右侧行卡片列表）----

  /**
   * 是否使用「左侧信息弹窗 + 右侧行卡片列表」这套布局。
   *
   * 关掉它会退回原版 V-Slice 的「左边磁带胶囊 + 右边专辑/难度」。两套东西的坐标互相冲突
   * （专辑卷轴、难度选择器、字母分类都压在右侧列表的位置上），所以全靠这个开关二选一，
   * 而不是让它们共存。
   */
  public static var NOVA_LAYOUT:Bool = true;

  /** 左侧歌曲详情弹窗。 */
  var detailPanel:Null<FreeplayDetailPanel>;

  /** 右侧列表上的「共 N 首」计数。 */
  var chartCountText:Null<FlxText>;

  /**
   * 左上角的「你知道吗」条。
   *
   * 内容来自一言 API（`DailyQuoteApi`），一天只请求一次；加载中 / 失败 / 空数据各有文案，
   * 失败后点一下这条可以重试。只出现在 NOVA 布局里 —— 老布局的顶部被搜索按钮和
   * 字母排序占着，塞不下。
   */
  var quoteBar:Null<DailyQuoteBar> = null;

  /**
   * 顶部「来源分页」：全部 / 原版 / Psych / V-Slice。
   *
   * 只影响 `songs` 的过滤结果（见 `generateSongList`），不改数据来源 ——
   * 判定本身在 `ContentSourceUtil`（按「这首歌属于哪个周」推出来，不扫磁盘）。
   */
  var sourceTabs:Null<ContentSourceTabs>;

  /** 当前来源分页。 */
  var sourceFilter:ContentSource = ContentSource.ALL;

  /// 一首歌都没有时的空状态提示（没装基础内容包 / 包被关掉 / 包是空的）。
  var emptyHint:Null<FlxText>;

  /** 谱面统计缓存：`歌曲id:变体` → 音符数等。解析一次就够，滚动列表时不要重复读盘。 */
  var chartStatsCache:Map<String, ChartStats> = new Map();

  /** 正在等待解析的谱面（防止快速滚动时连着解析好几首）。 */
  var pendingChartStats:Null<FlxTimer>;

  /** 当前面板显示的是哪首歌，用来判断解析结果回来时要不要采用。 */
  var panelStatKey:String = '';

  /**
   * Psych/Codename 歌的谱面延迟读取（仿 source-nf Freeplay 的 `initSongsData`）：
   * 选中歌曲后 25ms 防抖 → 后台线程读谱面 JSON → 主线程解析并替换注册表外壳。
   */
  var psychDetailTimer:Null<FlxTimer> = null;

  /** 每次切歌/离开都自增；后台结果回来时对不上就丢弃。 */
  var psychDetailRequestId:Int = 0;

  var psychDetailDestroyed:Bool = false;

  /** 后台加载完成，下一帧刷新详情面板。 */
  var psychDetailRefreshPending:Bool = false;

  /** 本次离开 Freeplay 是进歌（true）还是返回其它界面（离开时丢弃源码运行时预取的谱面文本）。 */
  var runtimeLeaveForSong:Bool = false;

  /** 详情面板尺寸。 */
  static inline final NOVA_PANEL_X:Float = 0;

  static inline final NOVA_PANEL_Y:Float = 0;
  static inline final NOVA_PANEL_WIDTH:Int = 640;

  /**
   * 底部斜切功能条（返回 / 选项 / 模组 / 角色 / 编辑器 / 重置 / 随机）。
   *
   * 只在 NOVA 布局下建；占掉的高度见 {@link FreeplayBottomBar.RESERVED_HEIGHT}，
   * 详情面板与歌单滚动条都按它收口，免得被压住。
   */
  var bottomBar:Null<FreeplayBottomBar> = null;

  /** 搜索框位置与尺寸（仿截图：右上角斜切暗块里的圆角输入框）。 */
  static inline final NOVA_SEARCH_X:Float = 700;
  static inline final NOVA_SEARCH_Y:Float = 18;
  static inline final NOVA_SEARCH_WIDTH:Int = 572;
  static inline final NOVA_SEARCH_HEIGHT:Int = 52;

  /** 从主菜单进来时，帘幕扫出（露出本界面）的时长。要和主菜单那边的 `cover` 时长错开档位。 */
  static inline final REVEAL_DURATION:Float = 0.34;

  /**
   * 帘幕开始扫出的延迟。
   *
   * 0 会把「还没开始滑的行」先露出来：帘子一掀，观众看到的是右侧空空的列表，然后行才一
   * 条条滑进来 —— 两个动画各演各的。等一个起跑延迟（约等于第一行的加速段）再掀帘，行已经
   * 在画面里动了，读起来是「帘子退开时列表已经在归位」，衔接才顺。
   */
  static inline final REVEAL_DELAY:Float = 0.12;

  /** 返回主菜单时行卡片飞出的时长（ROW_MODE）。行之间再加一点错峰。 */
  static inline final EXIT_ROW_DURATION:Float = 0.34;

  static inline final EXIT_ROW_STAGGER:Float = 0.035;

  /** 错峰最多算到第几行，否则歌单一长最后一行要等一秒才动。 */
  static inline final EXIT_ROW_MAX_STEP:Int = 6;

  /** 胶囊（老布局）弹出动画的实际时长：`xFrames` 5 步 × 1/24s，再留一点尾巴。 */
  static inline final EXIT_CAPSULE_DURATION:Float = 0.26;

  var fromResultsParams:Null<FromResultsParams> = null;
  var prepForNewRank:Bool = false;
  var styleData:Null<FreeplayStyle> = null;
  var fromCharSelect:Bool = false;
  var forceSkipIntro:Bool = false;

  /** 本次进入由扁平控件飞入转场接管了入场：真实控件直接落位，不再播第二遍滑入。 */
  var flatHandoffEntered:Bool = false;
  var flatHandoffScrollHold:Int = 0;
  /** 扁平退出中：冻结本 State 的 update（行/面板位置由 `FlatExit` 接管）。 */
  var flatExiting:Bool = false;

  public function new(?params:FreeplayStateParams, ?stickers:StickerSubState)
  {
    var fetchPlayableCharacter = function():PlayableCharacter
    {
      var targetCharId = params?.character ?? rememberedCharacterId;
      var result = PlayerRegistry.instance.fetchEntry(targetCharId);
      if (result == null)
      {
        trace('No valid playable character with id ${targetCharId}');
        result = PlayerRegistry.instance.fetchEntry(Constants.DEFAULT_CHARACTER);
        if (result == null)
        {
          // 走到这里说明有入口漏了 `hasContent()` 守卫。基础内容包（`mods/basegame`）缺失时
          // 连 `bf` 的角色 JSON 都不存在，而 Freeplay 的整套 UI 都长在这个角色上（配色、详情面板、
          // 难度列表），没有它构造不下去。抛之前先把原因写进日志，方便定位是哪条路径漏了守卫。
          trace(' ERROR '.error() + '[Freeplay] 没有可用的默认可玩角色（${Constants.DEFAULT_CHARACTER}）。' + funkin.modding.BaseGameHandler.explainMissing());
          throw 'Freeplay 需要默认角色 "${Constants.DEFAULT_CHARACTER}"，但基础内容包没有提供它。';
        }
      }
      return result;
    };

    currentCharacter = fetchPlayableCharacter();
    currentCharacterId = currentCharacter.id;

    currentVariation = rememberedVariation;
    currentDifficulty = rememberedDifficulty;
    styleData = FreeplayStyleRegistry.instance.fetchEntry(currentCharacter.getFreeplayStyleID());
    rememberedCharacterId = currentCharacter?.id ?? Constants.DEFAULT_CHARACTER;

    fromCharSelect = params?.fromCharSelect ?? false;
    fromResultsParams = params?.fromResults;
    prepForNewRank = fromResultsParams?.playRankAnim ?? false;

    super(FlxColor.TRANSPARENT);

    if (stickers?.members != null)
    {
      stickerSubState = stickers;
      forceSkipIntro = true;
    }

    // ---- 背板（BackingCard / NewCharacterCard / 脚本背板）已停用 ----
    // 它只负责 DJ 背后那层装饰美术。界面简化后不再画 DJ，整屏用 menuBG 铺底，构造它只会白白
    // 加载 6 张整屏贴图（`BitmapUtil.scalePartByWidth` 还要当场重采样，安卓上是明显的加载卡顿）。
    // 字段留 `null`，所有调用点改成 `?.`，脚本事件里的钩子自然退化成空操作。
    backingCard = null;

    // We build a bunch of sprites BEFORE create() so we can guarantee they aren't null later on.
    albumRoll = new AlbumRoll();
    fpScoreDisplay = new FreeplayScore(FlxG.width - (FullScreenScaleMode.gameNotchSize.x + 353), 60, 7, 100, styleData);
    rankCamera = new FunkinCamera('rankCamera', 0, 0, FlxG.width, FlxG.height);
    funnyCam = new FunkinCamera('freeplayFunny', 0, 0, FlxG.width, FlxG.height);
    grpCapsules = new SongItemGroup();
    grpDifficulties = new FlxTypedSpriteGroup<DifficultySprite>(-300, 80);

    difficultyDots = new FlxTypedSpriteGroup<DifficultyDot>(DEFAULT_DOTS_GROUP_POS[0], DEFAULT_DOTS_GROUP_POS[1]);
    letterSort = new LetterSort((CUTOUT_WIDTH * SONGS_POS_MULTI) + 150, 75);
    searchBar = new FreeplaySearchBar();
    rankBg = new FunkinSprite(0, 0);
    rankVignette = new FlxSprite(0, 0).loadGraphic(Paths.image('freeplay/rankVignette'));
    sparks = new FlxSprite(0, 0);
    sparksADD = new FlxSprite(0, 0);
    txtCompletion = new AtlasText(FlxG.width - (FullScreenScaleMode.gameNotchSize.x + 95), 87, '69', AtlasFont.FREEPLAY_CLEAR);

    // TODO: refactor DifficultySelector to *not* use `this` as input? Handle it's animations and style data in different manner
    // 注意：nullSafety 下构造函数内不能调用实例方法（diffAreaX()），此处内联同一表达式。
    diffSelLeft = new DifficultySelector(FlxG.width - 370 - FullScreenScaleMode.gameNotchSize.x, grpDifficulties.y - 10, false, controls, styleData,
      uiStateMachine);
    diffSelRight = new DifficultySelector(FlxG.width - 65 - FullScreenScaleMode.gameNotchSize.x, grpDifficulties.y - 10, true, controls, styleData,
      uiStateMachine);
  }

  /**
   * 建背景层：模糊的 `menuBG` + 铺满全屏的音频可视化条。
   *
   * 整组画在最底下（在详情面板、行卡片之前 `add()`），所以可视化条压在背景上、
   * 又被所有 UI 压住。颜色会在选歌时由 {@link applyBackdropAccent} 换成角色的主色调。
   */
  function createBackground():Void
  {
    if (backdrop != null) return;

    backdrop = new FreeplayBackdrop();
    add(backdrop);
  }

  /**
   * 按角色 id 换背景与可视化条的主色调。
   */
  function applyBackdropAccent(charId:Null<String>, ?isPlayer:Bool = false, ?modFolder:Null<String> = null):Void
  {
    final accent:Int = CharacterIconArt.getColor(charId, isPlayer, modFolder);

    if (backdrop != null) backdrop.setAccent(accent);
    if (detailPanel != null) detailPanel.setAccent(accent);
    // 行卡片的底色在 SongMenuItem.refreshRow() 里按每首歌单独取色，这里不再统一覆盖成当前角色色。
  }

  /**
   * 专辑展示（右侧浮动的封面 + 它背后的频谱条）。
   *
   * Nova 布局下右侧整列都是行卡片，封面浮层会直接盖在列表上挡掉好几行，所以整体关掉。
   * 麻烦的是有一堆代码路径（入场 `playIntro` / `skipIntro` / 换歌）会把 `albumRoll`
   * 重新点亮，所以每次碰完专辑状态都要再调一遍这里收口。
   */
  function syncAlbumVisibility():Void
  {
    final show:Bool = !NOVA_LAYOUT && albumRoll != null && albumRoll.albumId != null;

    if (albumRoll != null) albumRoll.visible = show;
    if (albumVisualizer != null) albumVisualizer.visible = show;
  }

  /**
   * 播放选中的本地回放：设好回放路径与模式，然后走正常进歌流程。
   */
  function watchReplay(rsdPath:String):Void
  {
    if (rsdPath == null || rsdPath.length == 0) return;

    final record = ReplaySave.loadStateRecord(rsdPath);
    if (record == null) return;

    commitPendingSelection();

    PlayState.replayMode = true;
    Replay.preparedPath = rsdPath;
    capsuleOnConfirmDefault(currentCapsule, null, true);
  }

  /**
   * 打开「歌曲设置」浮层（滚动速度等）。
   *
   * 参考 NovaFlare 的 `GameplayChangersSubstate`：从选歌界面直接开一个子状态改参数。
   * 区别是这里写的是**这首歌**的存档（`songId:variation` 为 key），换一首歌就是另一套值。
   */
  function openSongSettings():Void
  {
    // 设置是「这一首」的：滚动途中打开要先落位，否则改的是滚动前那首的速度。
    commitPendingSelection();

    final data:Null<FreeplaySongData> = currentCapsule?.freeplayData;
    if (data == null) return; // 随机胶囊没有具体歌，无设置可言。

    final key:String = Preferences.songScrollSpeedKey(songIdOf(data), currentVariation);
    if (key.length == 0) return;

    final title:String = data.fullSongName;

    // 子状态打开时 flixel 默认停止绘制本 state，弹窗背后会变成纯黑；先保住背景
    // （选歌列表 + 详情面板还在，被遮罩压暗），关掉弹窗再恢复原值。
    final previousDraw:Bool = persistentDraw;
    persistentDraw = true;
    subStateClosed.addOnce(function(_)
    {
      persistentDraw = previousDraw;
    });

    openSubState(new SongSettingsSubState(title, key, () ->
    {
      detailPanel?.showSpeedMultiplier(Preferences.getSongScrollSpeed(key));
    }));
  }

  /**
   * 建左侧的歌曲详情弹窗 + 右侧列表顶部的「共 N 首」计数。
   *
   * 必须在 `add(grpCapsules)` 之前调用，否则行卡片会画在面板下面（面板本身也在左侧，
   * 正常不会重叠，但列表的入场动画是从屏幕左边飞进来的，中途会压过来）。
   */
  function createNovaDetailPanel():Void
  {
    final panelHeight:Int = Std.int(FlxG.height - FreeplayBottomBar.RESERVED_HEIGHT - 8);
    detailPanel = new FreeplayDetailPanel(NOVA_PANEL_X, NOVA_PANEL_Y, NOVA_PANEL_WIDTH, panelHeight);
    detailPanel.onOpenSettings = openSongSettings;
    detailPanel.onPlayReplay = watchReplay;
    // 触摸判定要以面板真正画在的那台相机为准（见 `FreeplayDetailPanel.tickSpeedEntry`）。
    detailPanel.assignedCamera = funnyCam;
    // 难度贴图宽度随难度变（EASY/ERECT 的原图宽不一样），箭头要跟着重排。
    detailPanel.onDifficultyLayoutChanged = layoutNovaDifficultyArrows;
    add(detailPanel);

    // 搜索框下方的谱面数量（截图里的 “27 charts”）。
    chartCountText = new FlxText(NOVA_SEARCH_X + 12, NOVA_SEARCH_Y + NOVA_SEARCH_HEIGHT + 14, 0, '', 17);
    chartCountText.font = Paths.UI_FONT_PATH;
    chartCountText.color = 0xFFFFFFFF;
    chartCountText.text = L10n.t('freeplay.ui_charts_4c1e2a', [0]);
    add(chartCountText);
  }

  /**
   * 右上角的搜索框外观（点击打开真正的输入条 `searchBar`）。
   *
   * 只是一个「看起来能输入」的按钮：圆角深色底 + 放大镜图标 + 提示文字。
   * `searchButton` 沿用原来的名字，这样 `update()` 里那套点击判定不用动。
   */
  function createNovaSearchField():Void
  {
    // 搜索框背后的斜切暗块（仿 source-nf 的 selectedBG）：顶边右倾、右侧贴出屏幕。
    final slantArt = SkewArt.getFill(680, 90, 20, -10, 0x66000000);
    if (slantArt != null)
    {
      final slantBg:FlxSprite = new FlxSprite(FlxG.width - slantArt.width + 95, -20, slantArt);
      slantBg.scrollFactor.set(0, 0);
      slantBg.active = false;
      add(slantBg);
    }

    searchButton = new FlxSpriteGroup(NOVA_SEARCH_X, NOVA_SEARCH_Y);

    final bgSprite:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getFill(NOVA_SEARCH_WIDTH, NOVA_SEARCH_HEIGHT, 12, 0x59000000));
    searchButton.add(bgSprite);

    final borderSprite:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getOutline(NOVA_SEARCH_WIDTH, NOVA_SEARCH_HEIGHT, 12, 1, 0x2EFFFFFF));
    searchButton.add(borderSprite);

    // 放大镜图标：`publicui/search.png`。素材是黑色线条，`PublicUiIcons` 会把它染成浅色。
    final lens:Null<FlxSprite> = funkin.ui.publicui.PublicUiIcons.sprite('search', 0xFFE6EEFF, 20, 16, (NOVA_SEARCH_HEIGHT - 20) * 0.5);
    if (lens != null) searchButton.add(lens);

    final label:FlxText = new FlxText(46, 14, 0, L10n.t('freeplay.ui_搜索歌曲_9d1a0f'), 20);
    label.font = Paths.UI_FONT_PATH;
    label.color = 0xFFF2F6FF;
    searchButton.add(label);

    searchButton.visible = false;
    add(searchButton);
  }

  /**
   * 左上角的「你知道吗」条（详情面板上方、和右侧来源分页同一水平线）。
   *
   * 位置 (26, 24)、宽 536、高 30 —— 正好是详情面板（y=62 起）头顶那条一直空着的横带，
   * 和右侧分页条（同样 y=24 起、高 30）拼成一整行顶栏，不用挪任何现有元素。
   *
   * 网络/缓存都在 {@link DailyQuoteApi} 里：同一天只请求一次；失败和空数据都有独立文案，
   * 点一下可以重试（见 `handleInputs`）。
   */
  function createDailyQuote():Void
  {
    if (quoteBar != null) return;

    // 位置 / 宽度 / 是否显示都读 `data/daily_quotes.json`（`DailyQuoteApi.config()`）；
    // 没配就退回下面这三个默认值，也就是「详情面板头顶、和右侧来源分页同一行」。
    if (!DailyQuoteApi.enabled()) return;

    final cfg:DailyQuoteConfig = DailyQuoteApi.config();
    final pos:Null<DailyQuotePosition> = cfg.position;

    final barX:Float = (pos != null && pos.x != null) ? pos.x : NOVA_PANEL_X;
    final barY:Float = (pos != null && pos.y != null) ? pos.y : 24;
    final barW:Float = (pos != null && pos.width != null) ? pos.width : NOVA_PANEL_WIDTH;

    final bar:DailyQuoteBar = new DailyQuoteBar(barX, barY, barW);
    bar.cameras = [funnyCam];
    bar.active = true;
    quoteBar = bar;
    add(bar);

    // 和详情面板一起淡入，比它稍晚一点点起跑，读起来是「面板先到、话跟着出来」。
    bar.playIntro(0.4);
    bar.request();
  }

  /**
   * 顶部「来源分页」条：全部 / 原版 / Psych / V-Slice。
   *
   * 位置：搜索条（y = 62）上方那条空档，x 与行卡片左缘对齐。高度 30，24..54，
   * 和下面的搜索条留 8px 间隙。
   */
  function createSourceTabs():Void
  {
    final tabs:ContentSourceTabs = new ContentSourceTabs(SongMenuItem.rowLeftX(), 24, sourceFilter);
    tabs.onSelect = applySourceFilter;
    // 触摸命中必须用**画它的那台相机**（`funnyCam`），否则镜头一滚点击位置就全错。
    tabs.assignedCamera = funnyCam;
    // 只给 `assignedCamera` 不够：Freeplay 的整层 UI 都画在 `funnyCam` 上，
    // 分页条留在主相机就会被主菜单的视差/缩放带着跑。`FlxSpriteGroup` 的
    // `set_cameras` 会下传给成员（`FlxTypedGroup` 才不会），所以这一行够了。
    tabs.cameras = [funnyCam];
    sourceTabs = tabs;
    add(tabs);
  }

  /**
   * 切到另一个来源分页：只重新过滤 + 重排列表，不动当前难度 / 角色 / 搜索词。
   *
   * `onlyIfChanged = false`：切分页必须重建（同一批歌换了顺序也不该被「没变化」挡掉）。
   */
  function applySourceFilter(source:ContentSource):Void
  {
    if (source == sourceFilter) return;
    sourceFilter = source;

    generateSongList(currentFilter, true, false);

    // `generateSongList` 重建后 `curSelected` 落在 0 = 「随机」胶囊（除非 `rememberSelection()`
    // 找到了上次那首）。切分页时停在「随机」很奇怪，直接落到这一页的第一首。
    if (curSelected == 0 && grpCapsules.countLiving() > 1)
    {
      curSelected = 1;
      changeSelection();
    }

    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
  }

  /** 键盘左右翻来源分页（Q / E）。 */
  function cycleSourceTab(step:Int):Void
  {
    final tabs:Null<ContentSourceTabs> = sourceTabs;
    if (tabs == null) return;
    applySourceFilter(tabs.cycle(step));
  }

  override function create():Void
  {
    // 仿 NovaFlare：回到选歌界面时清掉 Pause 菜单里的强制谱面引擎覆盖。
    funkin.data.song.ChartEngine.reset();

    // LAN 联机：客端停在自由游玩时，房主一选歌就能自动跟着进。
    // 会话本身在菜单里已经建好，这里只接管「收到选歌」的回调。
    //
    // ★ 不再在这里直接 `startSongById`：选歌载荷要交给 `NetWaitState` 统一解析/核对指纹/
    // 对齐开局时间，否则客端会比房主早/晚进歌（以前正是「歌曲不同步」的一半原因）。
    #if sys
    funkin.net.NetSession.onSongRequest = function()
    {
      if (funkin.net.NetSession.pendingSong == null) return;
      FlatWipe.coverState(0.2, () -> FlxG.switchState(() -> new funkin.ui.net.NetWaitState()));
    };
    #end super.create();

    // 转场帘幕（从主菜单过来的 `FlatWipe.cover()`）**不**在第一帧掀：那会把空歌单先露出来，
    // 随即被入场动画推一下。这里记下「这一趟有帘子」，交给 `onDJIntroDone()` 接。
    // 从结算界面 / 角色选择回来时本来就没有帘子，保持 false 走基类的常规路径。
    deferCurtainReveal = FlatWipe.isHolding();

    // 扁平控件飞入转场已经在原主菜单上方把 Freeplay 的主体控件飞入到位；
    // 切过来后真实控件直接落位接棒，避免同一批控件再滑一次（看起来「飞两遍」）。
    flatHandoffEntered = funkin.ui.transition.FlatFlyIn.consumeHandoff('freeplay');
    if (flatHandoffEntered) forceSkipIntro = true;

    // 按当前音乐（freakyMenu / 歌曲预览 inst）的 BPM 每拍 bump 屏幕。
    menuBumpEnabled = true;

    FlxG.state.persistentUpdate = false;
    // 这里原来有一行 `skipNextTransIn = true`。`FreeplayState` 继承 `MusicBeatSubState`
    // （→ `FlxSubState` → `FlxState`）**不消费**这个静态标记 ⇒ 它只会漏给「下一个创建出来的
    // `MusicBeatState`」，让主菜单/故事模式的黑场淡入随机失效。真正需要它的地方是下方
    // `close()` 里那条 `switchState(MainMenuState)` 分支，已经就地设了。

    var fadeShaderFilter:ShaderFilter = new ShaderFilter(fadeShader);
    funnyCam.filters = [fadeShaderFilter];
    funnyCam.filtersEnabled = false;

    if (stickerSubState != null)
    {
      this.persistentUpdate = true;
      this.persistentDraw = true;

      openSubState(stickerSubState);
      stickerSubState.degenStickers();
    }

    if (fromResultsParams != null)
    {
      @:privateAccess
      this._parentState._constructor = () ->
      {
        return FreeplayState.build(null, null);
      }
    }

    #if FEATURE_DISCORD_RPC
    // Updating Discord Rich Presence
    DiscordClient.instance.setPresence({state: 'In the Menus', details: null});
    #end

    // Block input until the intro finishes.
    uiStateMachine.transition(EnteringFreeplay);

    // Add a null entry that represents the RANDOM option
    songs.push(null);

    // programmatically adds the songs via LevelRegistry and SongRegistry
    // `listAllLevelIds()` also returns the weeks declared by Psych Engine mods.
    for (levelId in LevelRegistry.instance.listAllLevelIds())
    {
      var level:Null<Level> = LevelRegistry.instance.fetchEntry(levelId);

      if (level == null)
      {
        trace(' WARNING '.warning() + ' Could not find level with id (${levelId})');
        continue;
      }

      for (songId in level.getSongs())
      {
        // Psych / Codename 模式下只保留对应引擎格式模组里的歌曲，隐藏 V-Slice 等其它格式歌曲。
        if (!funkin.system.EngineMode.canRunSongInCurrentMode(songId)) continue;

        var song:Null<Song> = SongRegistry.instance.fetchEntry(songId, {variation: currentVariation});

        if (song == null)
        {
          trace(' WARNING '.warning() + ' Could not find song with id (${songId})');
          continue;
        }

        songs.push(new FreeplaySongData(songId, level, this));
      }
    }

    createEmptyHint();

    // LOAD MUSIC

    // LOAD CHARACTERS

    // ---- 背景：直接用主菜单那张 menuBG ----
    // 之前的做法是一整块粉色背板 + DJ + 蓝色渐变遮罩，画面上很热闹但也很重（多张整屏贴图、
    // 一个 AngleMask 着色器、进场的多次 tween）。按需求简化成和主菜单一致的背景，
    // 歌曲列表本身才是这个界面的主体。
    createBackground();

    if (NOVA_LAYOUT) createNovaDetailPanel();

    // 背板对象不存在（见构造函数里的说明），这里的三步只在有脚本背板时才有意义。
    if (backingCard != null)
    {
      backingCard.instance = this;
      ScriptEventDispatcher.callEvent(backingCard, new ScriptEvent(CREATE, false));
      backingCard.applyExitMovers(exitMovers, exitMoversCharSel);
    }

    // DJ 已按需求移除：`dj` 保持 null，所有 `dj?.` 调用都会自动变成空操作，
    // 开场也就直接走 onDJIntroDone()。

    // 滚动判定区已移除：现在不再支持拖拽列表滚动，改为「点一下选中、再点一下进歌」。

    add(grpDifficulties);
    add(difficultyDots);

    rankBg.makeSolidColor(FlxG.width, FlxG.height, 0xD3000000);
    add(rankBg);

    // 渐隐遮罩必须先加入 State，再加入歌曲列表：这样 fade 只压住页头背景，
    // 不会盖在 SongMenuItem 的可视行上。之前顺序相反，遮罩把右侧歌曲行整列挡住了。
    createListFade();
    add(grpCapsules);

    // ⚠ 行卡片与渐隐遮罩都挂在 `funnyCam` 上；递归补齐子对象相机，避免其中一层
    // 落到主菜单相机后改变绘制顺序或滚动坐标。
    assignFunnyCameraToStragglers();

    // 行是「右端伸出屏幕外」的（`SongMenuItem.ROW_RIGHT_BLEED`），左端在面板右缘之外，
    // 按理不会互相盖住；但选中行会往左让 20px 再放大 6%，所以面板仍然挂到行之后更保险。
    if (NOVA_LAYOUT)
    {
      if (detailPanel != null)
      {
        remove(detailPanel);
        add(detailPanel);
      }

      if (grpDifficulties != null)
      {
        remove(grpDifficulties);
        add(grpDifficulties);
      }

      if (difficultyDots != null)
      {
        remove(difficultyDots);
        add(difficultyDots);
      }
    }

    exitMovers.set([grpDifficulties], {
      x: -300,
      speed: 0.25,
      wait: 0
    });

    exitMoversCharSel.set([grpDifficulties], {
      y: -270,
      speed: 0.8,
      wait: 0.1
    });

    var allDifficulties = SongRegistry.instance.listAllDifficulties(currentCharacterId) ?? Constants.DEFAULT_DIFFICULTY_LIST_FULL;
    for (diffId in allDifficulties)
    {
      var diffSprite:DifficultySprite = new DifficultySprite(diffId);
      diffSprite.visible = diffId == Constants.DEFAULT_DIFFICULTY;
      enlargeDifficultyHitbox(diffSprite);
      grpDifficulties.add(diffSprite);
    }

    for (i in 0...allDifficulties.length)
    {
      var dot:DifficultyDot = new DifficultyDot(allDifficulties[i], i);
      difficultyDots.add(dot);
    }

    albumRoll.albumId = null;
    albumRoll.visible = false;
    albumRoll.applyExitMovers(exitMovers, exitMoversCharSel);
    // 专辑背后的频谱可视化：在 albumRoll 之前添加，绘制层级位于专辑之后。
    albumVisualizer = new AlbumVisualizer(FlxG.width - 390 - FullScreenScaleMode.gameNotchSize.x, 190, 350, 380);
    albumVisualizer.visible = false;
    add(albumVisualizer);

    add(albumRoll);

    fpScoreDisplay.visible = false;
    add(fpScoreDisplay);

    var clearBoxSprite:FlxSprite = new FlxSprite(FlxG.width - (FullScreenScaleMode.gameNotchSize.x + 115), 65).loadGraphic(Paths.image('freeplay/clearBox'));
    clearBoxSprite.visible = false;
    add(clearBoxSprite);

    txtCompletion.visible = false;
    add(txtCompletion);

    add(letterSort);
    letterSort.visible = false;
    letterSort.instance = this;

    exitMovers.set([letterSort], {
      y: -100,
      speed: 0.3
    });

    exitMoversCharSel.set([letterSort], {
      y: -270,
      speed: 0.8,
      wait: 0.1
    });

    // Reminder, this is a callback function being set, rather than these being called here in create()
    letterSort.changeSelectionCallback = (str) ->
    {
      var curSong:Null<FreeplaySongData> = currentCapsule?.freeplayData;
      currentCapsule.selected = false;

      switch (str)
      {
        case 'fav':
          generateSongList({filterType: FAVORITE}, true, false);
        case 'ALL':
          generateSongList(null, true, false);
        case '#':
          generateSongList({filterType: REGEXP, filterData: '0-9'}, true, false);
        default:
          generateSongList({filterType: REGEXP, filterData: str}, true, false);
      }

      // If the current song is still in the list, or if it was random, we'll land on it
      // Otherwise we want to land on the first song of the group, rather than random song when changing letter sorts
      // that is, only if there's more than one song in the group!
      if (curSong == null || currentFilteredSongs.contains(curSong))
      {
        changeSelection();
      }
      else if (grpCapsules.members.length > 0)
      {
        curSelected = 1;
        changeSelection();
      }
    };

    exitMovers.set([fpScoreDisplay, clearBoxSprite], {
      x: FlxG.width,
      speed: 0.3
    });

    exitMovers.set([txtCompletion], {
      x: FlxG.width * 1.05,
      speed: 0.315
    });

    exitMoversCharSel.set([fpScoreDisplay, txtCompletion, clearBoxSprite], {
      y: -270,
      speed: 0.8,
      wait: 0.1
    });

    diffSelLeft.visible = false;
    add(diffSelLeft);

    diffSelRight.visible = false;
    add(diffSelRight);

    // 顶部搜索按钮（点击打开搜索条）。
    if (NOVA_LAYOUT)
    {
      createNovaSearchField();
      // 截图里没有来源分页和每日一言；保留方法但 NOVA 布局不再创建。
    }
    else
    {
      searchButton = new FlxSpriteGroup(FlxG.width / 2 - 90, 10);
      var searchBtnBg = new FlxSprite().makeGraphic(180, 34, 0x66000000);
      searchButton.add(searchBtnBg);

      // 放大镜图标（`publicui/search.png`，染成和文字同色）。
      final legacyLens:Null<FlxSprite> = funkin.ui.publicui.PublicUiIcons.sprite('search', 0xFFD0D0D0, 16, 30, 9);
      if (legacyLens != null) searchButton.add(legacyLens);

      var searchBtnTxt = new FlxText(0, 6, 180, '[ ' + L10n.t('freeplay.ui_搜索歌曲_9d1a0f') + ' ]', 24);
      searchBtnTxt.alignment = FlxTextAlign.CENTER;
      searchBtnTxt.font = Paths.UI_FONT_PATH;
      searchBtnTxt.color = 0xFFD0D0D0;
      searchButton.add(searchBtnTxt);
      searchButton.visible = false;
      add(searchButton);
    }

    // Added last so the search box overlays the capsule list rather than being drawn under it.
    add(searchBar);
    searchBar.onQueryChanged = onSearchQueryChanged;

    // be careful not to "add()" things in here unless it's to a group that's already added to the state
    // otherwise it won't be properly attatched to funnyCamera (relavent code should be at the bottom of create())
    var onDJIntroDone:Void->Void = () ->
    {
      if (!uiStateMachine.is(Interacting)) uiStateMachine.transition(Idle);

      dispatchEvent(new FreeplayScriptEvent(FREEPLAY_INTRO));

      // when boyfriend hits dat shiii

      albumRoll.albumId = currentCapsule.freeplayData?.data.getAlbumId(currentDifficulty, currentVariation);
      // 没有专辑数据的歌曲（如随机胶囊）不显示专辑与星级。
      if (albumRoll.albumId != null)
      {
        if (!NOVA_LAYOUT) albumRoll.playIntro();
      }
      syncAlbumVisibility();

      if (!fromCharSelect)
      {
        // render optimisation：主菜单不该在 Freeplay 背后继续画。
        if (_parentState != null) _parentState.persistentDraw = false;
      }

      diffSelLeft.visible = true;
      diffSelRight.visible = true;

      if (flatHandoffEntered)
      {
        grpDifficulties.alpha = 1;
        grpDifficulties.x = diffAreaX();
        for (selector in [diffSelLeft, diffSelRight])
        {
          if (selector != null) selector.alpha = 1;
        }
      }
      else
      {
        FlxTween.cancelTweensOf(grpDifficulties);
        for (diff in grpDifficulties.group.members)
        {
          if (diff == null) continue;
          FlxTween.cancelTweensOf(diff);
          FlxTween.tween(diff, {x: diffAreaX()}, 0.6, {ease: FlxEase.quartOut});
          diff.y = 105;
          diff.visible = diff == currentDifficultySprite;
        }
        grpDifficulties.alpha = 0;
        FlxTween.tween(grpDifficulties, {alpha: 1}, 0.45, {ease: FlxEase.quadOut});
        FlxTween.tween(grpDifficulties, {x: diffAreaX()}, 0.6, {ease: FlxEase.quartOut});

        for (selector in [diffSelLeft, diffSelRight])
        {
          if (selector == null) continue;
          FlxTween.cancelTweensOf(selector);
          selector.alpha = 0;
          FlxTween.tween(selector, {alpha: 1}, 0.4, {ease: FlxEase.quadOut, startDelay: 0.1});
        }
      }

      letterSort.visible = !NOVA_LAYOUT;

      exitMovers.set([diffSelLeft, diffSelRight], {
        x: -diffSelLeft.width * 2,
        speed: 0.26
      });

      exitMoversCharSel.set([diffSelLeft, diffSelRight], {
        y: -270,
        speed: 0.8,
        wait: 0.1
      });

      new FlxTimer().start(1 / 24, function(handShit)
      {
        fpScoreDisplay.visible = !NOVA_LAYOUT;
        fpScoreDisplay.updateScore(0);

        clearBoxSprite.visible = !NOVA_LAYOUT;
        txtCompletion.visible = !NOVA_LAYOUT;
        intendedCompletion = 0;

        new FlxTimer().start(1.5 / 24, function(bold)
        {
          changeSelection();
        });
      });

      backingCard?.introDone();

      if (prepForNewRank && fromResultsParams != null)
      {
        rankAnimStart(fromResultsParams, currentCapsule);
        if (albumRoll.albumId != null)
        {
          albumRoll.skipIntro();
          albumRoll.showStars();
        }
        syncAlbumVisibility();
      }
      else if (fromCharSelect || forceSkipIntro)
      {
        if (albumRoll.albumId != null)
        {
          albumRoll.skipIntro();
          albumRoll.showStars();
        }
        syncAlbumVisibility();
      }
      var allDifficulties = SongRegistry.instance.listAllDifficulties(currentCharacterId) ?? Constants.DEFAULT_DIFFICULTY_LIST_FULL;

      refreshDots(5, allDifficulties.indexOf(currentDifficulty), allDifficulties.indexOf(currentDifficulty));
      fadeDots(true);

      // 左侧弹窗跟着列表一起入场（滑入 + 淡入）；扁平控件飞入时已经落位。
      if (flatHandoffEntered) detailPanel?.snapOpen();
      else detailPanel?.playOpen(0.08);

      // 从主菜单进来时画面还被 `FlatWipe` 的帘子盖着（主菜单那边先 cover 再 openSubState，
      // 让这次同步 `create()` 的耗时发生在看不见的时候）。这里接上后半段：帘子继续往左
      // 扫出去，露出刚布置好的选歌界面。从结算 / 角色选择回来时没有前置 cover，
      // `isHolding()` 为 false，这里什么都不做。
      //
      // 晚 `REVEAL_DELAY` 再掀：此时行卡片已经从右侧起跑、详情面板也开始滑入，露出来的是
      // 「正在归位的列表」而不是「一张还没排好的空屏」。
      if (SwitchCurtain.isHolding())
      {
        // 扁平控件飞入：真实控件已落位，立刻开始 0.16s 交叉淡化，不再等列表动画起跑。
        if (flatHandoffEntered) SwitchCurtain.scheduleReveal(0.0, 0.16);
        else SwitchCurtain.scheduleReveal(REVEAL_DELAY, REVEAL_DURATION);
      }
      else if (FlatWipe.isHolding())
      {
        new FlxTimer().start(REVEAL_DELAY, _ ->
        {
          if (FlatWipe.isHolding()) FlatWipe.reveal(REVEAL_DURATION);
        });
      }

      #if FEATURE_TOUCH_CONTROLS
      FlxG.touches.swipeThreshold.x = 60;
      #end
    };

    // Generates song list with the starter params (who our current character is, last remembered difficulty, etc.)
    // Set this to false if you prefer the 50% transparency on the capsules when they first appear.
    generateSongList(null, true);

    // dedicated camera for the state so we don't need to fuk around with camera scrolls from the mainmenu / elsewhere
    funnyCam.bgColor = FlxColor.TRANSPARENT;
    FlxG.cameras.add(funnyCam, false);
    // These are render surfaces, not interactive UI controls. Disabling mouse
    // hit-testing matches source-nf's FreeplayState and stops the OpenFL Stage
    // from hit-testing every full-screen camera layer on each MOUSE_MOVE before
    // Flixel receives the same global coordinates. Flixel's own touch/hit logic
    // (`TouchUtil.overlaps(..., funnyCam)`) polls world coordinates and is
    // unaffected by `flashSprite.mouseEnabled`, so input keeps working.
    funnyCam.flashSprite.mouseEnabled = false;
    funnyCam.flashSprite.mouseChildren = false;

    rankVignette.scale.set(2 * FullScreenScaleMode.wideScale.x, 2 * FullScreenScaleMode.wideScale.y);
    rankVignette.updateHitbox();
    rankVignette.blend = BlendMode.ADD;
    // rankVignette.cameras = [rankCamera];
    add(rankVignette);
    rankVignette.alpha = 0;

    forEach(function(bs)
    {
      bs.cameras = [funnyCam];
    });

    rankCamera.bgColor = FlxColor.TRANSPARENT;
    FlxG.cameras.add(rankCamera, false);
    rankCamera.flashSprite.mouseEnabled = false;
    rankCamera.flashSprite.mouseChildren = false;
    rankBg.cameras = [rankCamera];
    rankBg.alpha = 0;

    if (NOVA_LAYOUT) applyNovaLayoutVisibility();

    // 底部斜切功能条（返回 / 选项 / 模组 / 角色 / 编辑器 / 重置 / 随机）。
    // 必须在 `assignFunnyCameraToStragglers()` + `pinHudToScreen()` 之前加 —— 那样相机与
    // 「钉屏」两步会自动轮到它，命中区也一起处理掉了。
    if (NOVA_LAYOUT) createBottomBar();

    #if FEATURE_TOUCH_CONTROLS
    addBackButton(FlxG.width, FlxG.height - 200, FlxColor.WHITE, goBack, 0.3, true);

    FlxTween.tween(backButton, {x: FlxG.width - 230}, 0.5, {ease: FlxEase.expoOut});

    createCharSelectButton();
    #end

    // 后加进 state 的对象（返回按钮 / 角色选择按钮 / 各种浮层）默认画在 `FlxG.camera` 上。
    // 而 `FlxG.camera` 是**主菜单那台相机**（Freeplay 是从主菜单 openSubState 进来的），
    // 它带着主菜单的鼠标视差 scroll、zoom 也归主菜单管 —— 这些控件于是既不吃 Freeplay 的
    // 镜头，也不跟胶囊走，表现就是「UI 控件不动 / 位置偏」。统一收给 `funnyCam`。
    assignFunnyCameraToStragglers();

    // 真·相机跟随：除胶囊外一律钉屏，否则镜头滚几千 px 时 HUD / 按钮 / 触摸热区会飞出屏幕。
    pinHudToScreen();

    // 右缘歌单滚动条：HUD 元素，同样钉屏 + 画在 funnyCam 上。
    buildSongScrollbar();

    // 功能条跟列表一起入场：整条从屏幕下方滑上来，比行卡片晚一点点。
    if (flatHandoffEntered)
    {
      bottomBar?.snapEntered();
      finalizeFlatHandoffList();
    }
    else bottomBar?.playEnter(0.08);

    if (prepForNewRank)
    {
      rankCamera.fade(0xFF000000, 0, false, null, true);
    }

    if (fromCharSelect || forceSkipIntro)
    {
      if (fromCharSelect) enterFromCharSel();
      onDJIntroDone();
      forceSkipIntro = false;
    }
    else
    {
      if (dj != null)
      {
        dj.onIntroDone.add(onDJIntroDone);
      }
      else
      {
        onDJIntroDone();
      }
    }
  }

  /**
   * 把原版 V-Slice 那套右侧元素（专辑卷轴、难度选择器、字母分类、分数板、完成度）整体隐掉。
   *
   * NovaFlare 布局里这些信息全在左侧弹窗里，它们再画出来就会和右侧的歌曲行叠在一起。
   * 只关容器的 `visible`：进场动画、`changeDiff()`、脚本事件照样能跑，不会因为「看不见」
   * 而卡住逻辑。
   */
  function applyNovaLayoutVisibility():Void
  {
    grpDifficulties.visible = false;
    difficultyDots.visible = false;
    letterSort.visible = false;
    albumRoll.visible = false;
    if (albumVisualizer != null) albumVisualizer.visible = false;
    fpScoreDisplay.visible = false;
    txtCompletion.visible = false;

    // 难度左右箭头保留（手机上是唯一的切难度入口），摆到详情面板的难度行两端。
    layoutNovaDifficultyArrows();
  }

  /**
   * NOVA 布局：把难度左右箭头对齐到详情面板里的难度贴图两侧。
   *
   * ⚠ 必须缩放：`freeplaySelector` 原图是 256×256，按原尺寸塞进 536 宽的面板里，
   * 两个箭头会互相重叠、右边那个还会探出面板 —— 之前就是直接写死坐标，看着像
   * 「难度选择框位置不对」。位置一律从面板取（{@link FreeplayDetailPanel#difficultyArrowPos}），
   * 面板那边换了贴图宽度这里跟着变，两边不会再各画各的。
   */
  function layoutNovaDifficultyArrows():Void
  {
    // 取到局部变量：null-safety 对字段不做流敏感收窄，判空之后字段类型仍是 `Null<...>`。
    final panel:Null<FreeplayDetailPanel> = detailPanel;
    if (panel == null) return;

    for (selector in [diffSelLeft, diffSelRight])
    {
      if (selector == null) continue;

      final factor:Float = FreeplayDetailPanel.DIFF_ARROW / Math.max(1, selector.frameHeight);
      selector.scale.set(factor, factor);
      selector.updateHitbox();
    }

    if (diffSelLeft != null)
    {
      final left = panel.difficultyArrowPos(false);
      diffSelLeft.x = left.x;
      diffSelLeft.y = left.y;
    }

    if (diffSelRight != null)
    {
      final right = panel.difficultyArrowPos(true);
      diffSelRight.x = right.x;
      diffSelRight.y = right.y;
    }
  }

  /**
   * Dispatches script events to all relevant scripted classes.
   * @param event
   */
  public override function dispatchEvent(event:ScriptEvent):Void
  {
    // Dispatch to scripted modules.
    super.dispatchEvent(event);

    // Dispatch to scripted backing cards, behind the DJ.
    if (backingCard != null) ScriptEventDispatcher.callEvent(backingCard, event);

    // Dispatch to scripted Freeplay DJs.
    if (dj != null) ScriptEventDispatcher.callEvent(dj, event);
  }

  /**
   * Create a FreeplayDJ for the current character.
   * @param x The X position.
   * @param y The Y position.
   * @param characterId The character ID to use.
   */
  @:privateAccess
  public function createFreeplayDJ(x:Float, y:Float, characterId:String):Void
  {
    final renderType:String = (currentCharacter?.getFreeplayDJData()?.renderType ?? "animateatlas").trim().toLowerCase();
    final scriptClass:String = (currentCharacter?.getFreeplayDJData()?.scriptClass ?? "").trim();

    switch (renderType)
    {
      case "animateatlas":
        dj = (scriptClass != "") ? (ScriptedAnimateAtlasFreeplayDJ.scriptInit(scriptClass, x, y,
          characterId)) : (new AnimateAtlasFreeplayDJ(x, y, characterId));
      case "sparrow":
        dj = (scriptClass != "") ? (ScriptedSparrowFreeplayDJ.scriptInit(scriptClass, x, y, characterId)) : (new SparrowFreeplayDJ(x, y, characterId));
      case 'multisparrow':
        dj = (scriptClass != "") ? (ScriptedMultiSparrowFreeplayDJ.scriptInit(scriptClass, x, y,
          characterId)) : (new MultiSparrowFreeplayDJ(x, y, characterId));
      case 'packer':
        dj = (scriptClass != "") ? (ScriptedPackerFreeplayDJ.scriptInit(scriptClass, x, y, characterId)) : (new PackerFreeplayDJ(x, y, characterId));
      case 'custom':
        dj = (scriptClass != "") ? (ScriptedBaseFreeplayDJ.scriptInit(scriptClass, x, y, characterId)) : {
          // force-skip intro only in fallback, since you can specify onIntroDone.dispatch in ScriptedBaseFreeplayDJ, and this is goddamn fallback
          forceSkipIntro = true;
          new BaseFreeplayDJ(x, y, characterId);
        }; // We can't fallback on any other types, since the assets may be unspecified
    }
  }

  var currentFilter:Null<SongFilter> = null;
  var currentFilteredSongs:Array<Null<FreeplaySongData>> = [];

  /**
   * Given the current filter, rebuild the current song list and display it.
   * Automatically takes into account currentDifficulty, character, and variation
   *
   * @param filterStuff A filter to apply to the song list (regex, startswith, all, favorite)
   * @param force Whether the capsules should "jump" back in or not using their animation
   * @param onlyIfChanged Only apply the filter if the song list has changed
   * @param noJumpIn Will not call the jump-in function, used when changing difficulties to update the song list correctly without this happening twice
   */
  public function generateSongList(filterStuff:Null<SongFilter>, force:Bool = false, onlyIfChanged:Bool = true, noJumpIn:Bool = false):Void
  {
    var tempSongs:Array<Null<FreeplaySongData>> = songs;

    if (filterStuff != null) tempSongs = sortSongs(tempSongs, filterStuff);

    // 来源分页（全部 / 原版 / Psych / V-Slice）。放在难度过滤之前：先按来源砍掉大部分，
    // 后面的 `listDifficulties()` 就不用在无关的曲目上白跑一遍。
    // 随机胶囊是 `null` 占位，任何分页下都保留。
    if (sourceFilter != ContentSource.ALL)
    {
      tempSongs = tempSongs.filter(song -> song == null || ContentSourceUtil.songSource(song.songId) == sourceFilter);
    }

    tempSongs = tempSongs.filter(song ->
    {
      if (song == null) return true; // Random

      // Available variations for current character. We get this since bf is usually `default` variation, and `pico` is `pico`
      // but sometimes pico can be the default variation (weekend 1 songs), and bf can be `bf` variation (darnell)
      var characterVariations:Array<String> = song.data.getVariationsByCharacter(currentCharacter);

      // Gets all available difficulties for our character, via our available variations
      var difficultiesAvailable:Array<String> = song.data.listDifficulties(null, characterVariations);
      return difficultiesAvailable.contains(currentDifficulty);
    });

    if (emptyHint != null)
    {
      // 「随机」胶囊是 `songs` 里的那个 null 占位，不算可玩的歌。
      var playable:Int = 0;
      for (candidate in tempSongs)
      {
        if (candidate != null) playable++;
      }
      emptyHint.visible = playable == 0;
    }

    if (onlyIfChanged)
    {
      if (tempSongs.isEqualUnordered(currentFilteredSongs))
      {
        // If the song list is the same, we don't need to generate a new list.

        // Instead, we just apply the jump-in animation to the existing capsules.
        for (capsule in grpCapsules.members)
        {
          if (!noJumpIn)
          {
            capsule.initPosition(FlxG.width, 0);
            capsule.initJumpIn(0, force);
          }
        }

        // Stop processing.
        return;
      }
    }

    // Only now do we know that the filter is actually changing.
    currentFilter = filterStuff;

    currentFilteredSongs = tempSongs;
    curSelected = 0;

    // 列表被整体换掉（换筛选 / 换难度 / 搜索），待提交的滚动落点已经指向不存在的行。
    pendingSelection = -1;
    selectionIdleTimer = 0;
    curSelectedTarget = 0;

    // ⚠ 这里必须把浮点位置一起拉回 0。
    //
    // 换歌单时（搜索 / 换难度 / 换来源分页）只把 `curSelected` 归零是不够的：
    // `curSelectedFloat` 还停在上一个歌单的旧槽位（比如第 30 首），而新歌单往往只有几首。
    // 相机的目标是 `curSelectedFloat * rowStep` ⇒ 新列表整列落在屏幕上方几千像素处，
    // 表现就是「一条行都没有」。`updateSelectionScroll()` 虽然会缓动追回 0，但那是一段
    // 肉眼可见的空白；进场期间它还会被「首帧拍到位」提前短路，等于根本没修。
    curSelectedFloat = 0;
    resetCameraFollow();

    grpCapsules.killMembers();
    lastVisualSelection = -1;

    // Initialize the random capsule, with empty/blank info (which we display once bf/pico does his hand)
    var randomCapsule:SongMenuItem = grpCapsules.recycle(SongMenuItem);
    randomCapsule.initRandom(styleData);
    randomCapsule.onConfirm = () -> capsuleOnOpenRandom(randomCapsule);

    // 随机行在世界里的槽位是 slot = 1（`members[0]`）。`initRandom()` 里用的是 `intendedY(0)`
    // —— 那只是它自己的 `y` 初值，`targetPos` 还停在构造时的 0。裁剪一旦先于布局跑到，
    // 这行就会被永久判成画外。这里按真实槽位补齐。
    randomCapsule.targetPos.y = randomCapsule.intendedY(1);

    if (fromCharSelect || forceSkipIntro || noJumpIn) randomCapsule.forcePosition();
    else
      randomCapsule.initJumpIn(0, force);

    var hsvShader:HSVShader = new HSVShader();
    randomCapsule.hsvShader = hsvShader;
    // 关键：胶囊列表渲染在 `funnyCam` 上（不是默认的 `FlxG.camera` = 主菜单相机）。
    // `FlxTypedGroup` 不会把 `cameras` 下传给孩子，必须逐颗设；否则列表会被主菜单相机的
    // 鼠标视差 scroll / zoom 带着跑，选中行偏移甚至被推出屏幕。
    randomCapsule.cameras = [funnyCam];
    grpCapsules.add(randomCapsule);

    for (i in 0...tempSongs.length)
    {
      var tempSong = tempSongs[i];
      if (tempSong == null) continue;

      var funnyMenu:SongMenuItem = grpCapsules.recycle(SongMenuItem);
      funnyMenu.initPosition(FlxG.width, 0);
      funnyMenu.initData(tempSong, styleData, i + 1);
      funnyMenu.onConfirm = () -> capsuleOnOpenDefault(funnyMenu);
      // 绝对世界槽位：members[0] 是随机胶囊，第 i 首歌在 members[i+1] ⇒ slot = i + 2。
      funnyMenu.y = funnyMenu.intendedY(i + 2) + 10;
      // ⚠ `targetPos.y` 必须同时写。
      //
      // 只写 `funnyMenu.y` 是不够的：`cullOffscreenCapsules()` 与 `relayoutY()` 都读
      // `targetPos`，而它要到下一次 `layoutCapsulesForScroll()` 才会被填。中间这几帧
      // （以及任何先于布局跑到的裁剪）看到的 `targetPos.y` 还是构造时的 0 ⇒ 整列被判到
      // 屏幕顶端之外、全部裁掉，之后再没有人把它们翻回来 —— 画面就是「一条行都没有」。
      funnyMenu.targetPos.y = funnyMenu.y;
      funnyMenu.targetPos.x = funnyMenu.x;
      funnyMenu.ID = i;
      funnyMenu.capsule.alpha = 0.5;
      funnyMenu.hsvShader = hsvShader;
      funnyMenu.newText.animation.curAnim.curFrame = 45 - ((i * 4) % 45);

      // Stop the bounce-in animation when returning to freeplay from the character selection screen, or if noJumpIn is set to true
      if (fromCharSelect || forceSkipIntro || noJumpIn) funnyMenu.forcePosition();
      else
        funnyMenu.initJumpIn(0, force);

      funnyMenu.cameras = [funnyCam];
      grpCapsules.add(funnyMenu);
    }

    FlxG.console.registerFunction('changeSelection', changeSelection);

    rememberSelection();
    changeSelection();
    refreshCapsuleDisplays();

    // 新歌单可能比上一张小得多：`curSelected` 由 `rememberSelection()` 按歌 id 反查，
    // 反查不到会退回 0，但**浮点位置与相机**得在这里一起对齐，否则要走完一整段缓动
    // 才能追上（期间列表整段在屏幕外）。体检也同时挂上「下一帧必检」。
    curSelectedFloat = curSelected;
    resetCameraFollow();
    if (flatHandoffEntered) finalizeFlatHandoffList();
    requestListCheck();

    updateChartCount();

    dispatchEvent(new CapsuleScriptEvent(DIFFICULTY_SWITCH, currentCapsule, currentDifficulty, currentVariation));
  }

  /**
   * Filters an array of songs based on a filter
   * @param songsToFilter What data to use when filtering
   * @param songFilter The filter to apply
   * @return Array<FreeplaySongData>
   */
  public function sortSongs(songsToFilter:Array<Null<FreeplaySongData>>, songFilter:SongFilter):Array<Null<FreeplaySongData>>
  {
    var filterAlphabetically = function(a:Null<FreeplaySongData>, b:Null<FreeplaySongData>):Int
    {
      return SortUtil.alphabetically(a?.data.songName ?? '', b?.data.songName ?? '');
    };

    switch (songFilter.filterType)
    {
      case REGEXP:
        // filterStuff.filterData has a string with the first letter of the sorting range, and the second one
        // this creates a filter to return all the songs that start with a letter between those two

        // if filterData looks like "A-C", the regex should look something like this: ^[A-C].*
        // to get every song that starts between A and C
        var filterRegexp:EReg = new EReg('^[' + songFilter.filterData + '].*', 'i');
        songsToFilter = songsToFilter.filter(filteredSong ->
        {
          if (filteredSong == null) return true; // Random
          return filterRegexp.match(filteredSong.data.songName);
        });

        songsToFilter.sort(filterAlphabetically);

      case STARTSWITH:
        // extra note: this is essentially a "search"

        songsToFilter = songsToFilter.filter(filteredSong ->
        {
          if (filteredSong == null) return true; // Random
          return filteredSong.data.songName.toLowerCase().startsWith(songFilter.filterData ?? '');
        });
      case SEARCH:
        // The freeplay search box. Matching anywhere in the name (rather than only at the start)
        // is what makes "time" find "Show Time!", and the song id is searched as well so the
        // slug a Psych week is registered under also hits.
        final needle:String = (songFilter.filterData ?? '').toLowerCase();
        if (needle.length > 0)
        {
          songsToFilter = songsToFilter.filter(filteredSong ->
          {
            if (filteredSong == null) return true; // Random

            final song:Song = filteredSong.data;
            if (song.songName.toLowerCase().indexOf(needle) >= 0) return true;
            if (song.id.toLowerCase().indexOf(needle) >= 0) return true;
            return song.songArtist.toLowerCase().indexOf(needle) >= 0;
          });

          songsToFilter.sort(filterAlphabetically);
        }
      case ALL:
        // no filter!
      case FAVORITE:
        // sort favorites by week, not alphabetically
        songsToFilter = songsToFilter.filter(filteredSong ->
        {
          if (filteredSong == null) return true; // Random
          return filteredSong.isFav;
        });

      default:
        // return all on default
    }

    return songsToFilter;
  }

  var sparks:FlxSprite;
  var sparksADD:FlxSprite;

  function rankAnimStart(fromResults:FromResultsParams, capsuleToRank:SongMenuItem):Void
  {
    uiStateMachine.transition(Interacting);
    // We get the current selected capsule, in-case someone changes the song selection during a timer
    capsuleToRank.sparkle.alpha = 0;
    // capsuleToRank.forcePosition();

    rememberedSongId = fromResults.songId;
    rememberedDifficulty = fromResults.difficultyId;
    capsuleToRank.fakeRanking.visible = true;
    capsuleToRank.fakeRanking.alpha = 0; // If this isn't done, you'd see a tiny E being replaced for the first rank

    changeSelection();
    changeDiff();

    (fromResultsParams?.newRank == SHIT) ? dj?.fistPumpLossIntro() : dj?.fistPumpIntro();

    // rankCamera.fade(FlxColor.BLACK, 0.5, true);
    rankCamera.fade(0xFF000000, 0.5, true, null, true);
    if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;
    rankBg.alpha = 1;

    if (fromResults.oldRank != null)
    {
      capsuleToRank.fakeRanking.rank = fromResults.oldRank;
      capsuleToRank.fakeBlurredRanking.rank = fromResults.oldRank;

      sparks.frames = Paths.getSparrowAtlas('freeplay/sparks');
      sparks.animation.addByPrefix('sparks', 'sparks', 24, false);
      sparks.visible = false;
      sparks.blend = BlendMode.ADD;
      // 火花原本贴在胶囊右端的评级徽章上；行卡片模式下改贴到选中行的行尾。
      if (NOVA_LAYOUT) sparks.setPosition(capsuleToRank.x + SongMenuItem.ROW_VISIBLE_WIDTH - 152, capsuleToRank.y - 6);
      else
        sparks.setPosition(517, 134);
      sparks.scale.set(0.5, 0.5);
      add(sparks);
      sparks.cameras = [rankCamera];

      sparksADD.visible = false;
      sparksADD.frames = Paths.getSparrowAtlas('freeplay/sparksadd');
      sparksADD.animation.addByPrefix('sparks add', 'sparks add', 24, false);
      if (NOVA_LAYOUT) sparksADD.setPosition(capsuleToRank.x + SongMenuItem.ROW_VISIBLE_WIDTH - 171, capsuleToRank.y - 24);
      else
        sparksADD.setPosition(498, 116);
      sparksADD.blend = BlendMode.ADD;
      sparksADD.scale.set(0.5, 0.5);
      add(sparksADD);
      sparksADD.cameras = [rankCamera];
      sparksADD.color = fromResults.oldRank.getRankingFreeplayColor();
      // sparksADD.color = sparks.color;
      capsuleToRank.fakeRanking.alpha = 1.0;
    }

    capsuleToRank.layoutSuspended = true;

    originalPos.x = (CUTOUT_WIDTH * SONGS_POS_MULTI) + 80.488;
    originalPos.y = 235.6;

    capsuleToRank.ranking.visible = false;
    capsuleToRank.blurredRanking.visible = false;

    // Rank animation vibrations.
    HapticUtil.increasingVibrate(Constants.MIN_VIBRATION_AMPLITUDE, Constants.MAX_VIBRATION_AMPLITUDE, 0.6);

    rankCamera.zoom = 1.85;
    FlxTween.tween(rankCamera, {"zoom": 1.8}, 0.6, {ease: FlxEase.sineIn});

    funnyCam.zoom = 1.15;
    FlxTween.tween(funnyCam, {"zoom": 1.1}, 0.6, {ease: FlxEase.sineIn});

    capsuleToRank.cameras = [rankCamera];
    // capsuleToRank.targetPos.set((FlxG.width / 2) - (capsuleToRank.width / 2),
    //  (FlxG.height / 2) - (capsuleToRank.height / 2));

    capsuleToRank.setPosition((FlxG.width / 2) - (capsuleToRank.capsule.width / 2), (FlxG.height / 2) - (capsuleToRank.capsule.height / 2));

    new FlxTimer().start(0.5, _ ->
    {
      rankDisplayNew(fromResults, capsuleToRank);
    });
  }

  function rankDisplayNew(fromResults:Null<FromResultsParams>, capsuleToRank:SongMenuItem):Void
  {
    capsuleToRank.ranking.visible = true;
    capsuleToRank.blurredRanking.visible = true;
    capsuleToRank.ranking.scale.set(20, 20);
    capsuleToRank.blurredRanking.scale.set(20, 20);

    if (fromResults != null && fromResults.newRank != null)
    {
      capsuleToRank.ranking.animation.play(fromResults.newRank.getFreeplayRankIconAsset(), true);
    }

    FlxTween.tween(capsuleToRank.ranking, {"scale.x": 0.9, "scale.y": 0.9}, 0.1);

    if (fromResults != null && fromResults.newRank != null)
    {
      capsuleToRank.blurredRanking.animation.play(fromResults.newRank.getFreeplayRankIconAsset(), true);
    }
    FlxTween.tween(capsuleToRank.blurredRanking, {"scale.x": 0.9, "scale.y": 0.9}, 0.1);

    new FlxTimer().start(0.1, _ ->
    {
      if (fromResults?.oldRank != null)
      {
        capsuleToRank.fakeRanking.visible = false;
        capsuleToRank.fakeBlurredRanking.visible = false;

        sparks.visible = true;
        sparksADD.visible = true;
        sparks.animation.play('sparks', true);
        sparksADD.animation.play('sparks add', true);

        sparks.animation.onFinish.add(anim ->
        {
          sparks.visible = false;
          sparksADD.visible = false;
        });
      }

      switch (fromResultsParams?.newRank)
      {
        case SHIT:
          FunkinSound.playOnce(Paths.sound('ranks/rankinbad'));
        case PERFECT:
          FunkinSound.playOnce(Paths.sound('ranks/rankinperfect'));
        case PERFECT_GOLD:
          FunkinSound.playOnce(Paths.sound('ranks/rankinperfect'));
        default:
          FunkinSound.playOnce(Paths.sound('ranks/rankinnormal'));
      }
      rankCamera.zoom = 1.3;

      FlxTween.tween(rankCamera, {"zoom": 1.5}, 0.3, {ease: FlxEase.backInOut});

      capsuleToRank.x -= 10;
      capsuleToRank.y -= 20;

      FlxTween.tween(funnyCam, {"zoom": 1.05}, 0.3, {ease: FlxEase.elasticOut});

      capsuleToRank.angle = -3;
      FlxTween.tween(capsuleToRank, {angle: 0}, 0.5, {ease: FlxEase.backOut});

      IntervalShake.shake(capsuleToRank, 0.3, 1 / 30, 0.1, 0, FlxEase.quadOut);
    });

    new FlxTimer().start(0.4, _ ->
    {
      FlxTween.tween(funnyCam, {"zoom": 1}, 0.8, {ease: FlxEase.sineIn});
      FlxTween.tween(rankCamera, {"zoom": 1.2}, 0.8, {ease: FlxEase.backIn});
      FlxTween.tween(capsuleToRank, {x: originalPos.x - 7, y: originalPos.y - 80}, 0.8 + 0.5, {ease: FlxEase.quartIn});
    });

    new FlxTimer().start(0.6, _ ->
    {
      rankAnimSlam(fromResults, capsuleToRank);
    });
  }

  function rankAnimSlam(fromResultsParams:Null<FromResultsParams>, capsuleToRank:SongMenuItem):Void
  {
    // FlxTween.tween(rankCamera, {"zoom": 1.9}, 0.5, {ease: FlxEase.backOut});
    FlxTween.tween(rankBg, {alpha: 0}, 0.5, {ease: FlxEase.expoIn});

    // FlxTween.tween(capsuleToRank, {angle: 5}, 0.5, {ease: FlxEase.backIn});

    switch (fromResultsParams?.newRank)
    {
      case SHIT:
        FunkinSound.playOnce(Paths.sound('ranks/loss'));
      case GOOD:
        FunkinSound.playOnce(Paths.sound('ranks/good'));
      case GREAT:
        FunkinSound.playOnce(Paths.sound('ranks/great'));
      case EXCELLENT:
        FunkinSound.playOnce(Paths.sound('ranks/excellent'));
      case PERFECT:
        FunkinSound.playOnce(Paths.sound('ranks/perfect'));
      case PERFECT_GOLD:
        FunkinSound.playOnce(Paths.sound('ranks/perfect'));
      default:
        FunkinSound.playOnce(Paths.sound('ranks/loss'));
    }

    FlxTween.tween(capsuleToRank.targetPos, {x: originalPos.x, y: originalPos.y}, 0.5, {ease: FlxEase.expoOut});
    new FlxTimer().start(0.5, _ ->
    {
      // Capsule slam vibration.
      HapticUtil.vibrate(Constants.DEFAULT_VIBRATION_PERIOD, Constants.DEFAULT_VIBRATION_DURATION, Constants.MAX_VIBRATION_AMPLITUDE);

      funnyCam.shake(0.0045, 0.35);

      (fromResultsParams?.newRank == SHIT) ? dj?.fistPumpLoss() : dj?.fistPump();

      rankCamera.zoom = 0.8;
      funnyCam.zoom = 0.8;
      FlxTween.tween(rankCamera, {"zoom": 1}, 1, {ease: FlxEase.elasticOut});
      FlxTween.tween(funnyCam, {"zoom": 1}, 0.8, {ease: FlxEase.elasticOut});

      for (index => capsule in grpCapsules.members)
      {
        var distFromSelected:Float = Math.abs(index - curSelected) - 1;

        if (distFromSelected < 5)
        {
          if (index == curSelected)
          {
            FlxTween.cancelTweensOf(capsule);
            // capsule.targetPos.x += 50;
            capsule.fadeAnim(fromResultsParams?.newRank);

            rankVignette.color = capsule.getTrailColor();
            rankVignette.alpha = 1;
            FlxTween.tween(rankVignette, {alpha: 0}, 0.6, {ease: FlxEase.expoOut});

            // 结算演出要独占位置：这里挂起，`updateLayout()` 才不会把它拽回槽位。
            capsule.layoutSuspended = true;
            capsule.setPosition(originalPos.x, originalPos.y);
            IntervalShake.shake(capsule, 0.6, 1 / 24, 0.12, 0, FlxEase.quadOut, function(_)
            {
              capsule.layoutSuspended = false;
              capsule.cameras = [funnyCam];

              // NOW we can interact with the menu
              uiStateMachine.transition(Idle);
              capsule.sparkle.alpha = 0.7;
              playCurSongPreview(capsule);
            }, null);

            // FlxTween.tween(capsule, {"targetPos.x": capsule.targetPos.x - 50}, 0.6,
            //   {
            //     ease: FlxEase.backInOut,
            //     onComplete: function(_) {
            //       capsule.cameras = [funnyCam];
            //     }
            //   });
            FlxTween.tween(capsule, {angle: 0}, 0.5, {ease: FlxEase.backOut});
          }
          if (index > curSelected)
          {
            // capsule.color = FlxColor.RED;
            new FlxTimer().start(distFromSelected / 20, _ ->
            {
              capsule.layoutSuspended = true;

              capsule.angle = FlxG.random.float(-10 + (distFromSelected * 2), 10 - (distFromSelected * 2));
              FlxTween.tween(capsule, {angle: 0}, 0.5, {ease: FlxEase.backOut});

              IntervalShake.shake(capsule, 0.6, 1 / 24, 0.12 / (distFromSelected + 1), 0, FlxEase.quadOut, function(_)
              {
                capsule.layoutSuspended = false;
              });
            });
          }

          if (index < curSelected)
          {
            // capsule.color = FlxColor.BLUE;
            new FlxTimer().start(distFromSelected / 20, _ ->
            {
              capsule.layoutSuspended = true;

              capsule.angle = FlxG.random.float(-10 + (distFromSelected * 2), 10 - (distFromSelected * 2));
              FlxTween.tween(capsule, {angle: 0}, 0.5, {ease: FlxEase.backOut});

              IntervalShake.shake(capsule, 0.6, 1 / 24, 0.12 / (distFromSelected + 1), 0, FlxEase.quadOut, function(_)
              {
                capsule.layoutSuspended = false;
              });
            });
          }
        }

        index += 1;
      }
    });

    new FlxTimer().start(2, _ ->
    {
      prepForNewRank = false;
    });
  }

  var prevDotAmount:Int = 0;

  function fadeDots(fadeIn:Bool):Void
  {
    for (i in 0...difficultyDots.group.members.length)
    {
      if (fadeIn)
      {
        difficultyDots.group.members[i].fadeIn();
      }
      else
      {
        difficultyDots.group.members[i].fadeOut();
      }
    }
  }

  function refreshDots(amount:Int, index:Int, prevIndex:Int):Void
  {
    var distance:Int = 30;
    var groupOffset:Float = 14.7;
    var shiftAmt:Float = (distance * amount) / 2;
    var daSong:Null<FreeplaySongData> = currentCapsule.freeplayData;
    final maxDotsPerRow:Int = 8;

    if (difficultyDots.group.members.length > maxDotsPerRow)
    {
      difficultyDots.x = DEFAULT_DOTS_GROUP_POS[0] - groupOffset * (maxDotsPerRow - 1);
    }
    else
    {
      difficultyDots.x = DEFAULT_DOTS_GROUP_POS[0] - groupOffset * (difficultyDots.group.members.length - 1);
    }

    var curRow:Int = 0;
    var curDot:Int = 0;
    for (i in 0...difficultyDots.group.members.length)
    {
      // if (difficultyDots.group.members[i] == null) continue;
      var targetState:DotState = SELECTED;
      var targetType:DotType = NORMAL;
      var diffId:String = difficultyDots.group.members[i].difficultyId;

      difficultyDots.group.members[i].important = false;

      if (i == index)
      {
        targetState = SELECTED;
      }
      else
      {
        if (i == prevIndex)
        {
          targetState = DESELECTING;
        }
        else
        {
          targetState = DESELECTED;
        }
      }

      if (diffId == 'erect' || diffId == 'nightmare')
      {
        targetType = ERECT;
      }

      difficultyDots.group.members[i].visible = true;
      difficultyDots.group.members[i].x = difficultyDots.x + (distance * curDot) - shiftAmt;
      difficultyDots.group.members[i].y = DEFAULT_DOTS_GROUP_POS[1] + distance * curRow;

      curDot++;

      if (curDot >= maxDotsPerRow)
      {
        curDot = 0;
        curRow++;
      }

      if (daSong?.data.hasDifficulty(diffId, daSong?.data.getFirstValidVariation(diffId, currentCharacter)) == false)
      {
        targetType = INACTIVE;
      }
      else
      {
        if (daSong?.isDifficultyNew(diffId) == true)
        {
          // at the moment, we don't want the other difficulties to show the pulse, cause the
          // feature only works on new songs at the moment and its not particularly hard to find a new song on easy/normal/hard.
          // eventually this will probably be moved to affect all types.
          if (targetType == ERECT)
          {
            difficultyDots.group.members[i].important = true;
          }
        }
      }

      // originally was gonna hide the dots if erect/nightmare wasnt present, leaving this functionality just in case
      // mods (or we) need to display a different amount
      if (i > amount - 1 && amount != 5)
      {
        difficultyDots.group.members[i].visible = false;
      }

      difficultyDots.group.members[i].updateState(targetType, targetState);
    }

    prevDotAmount = amount;
  }

  /**
   * 右上难度选择区的基准 X（难度图左缘，位于专辑上方）。
   */
  function diffAreaX():Float
  {
    return FlxG.width - 300 - FullScreenScaleMode.gameNotchSize.x;
  }

  #if FEATURE_TOUCH_CONTROLS
  /**
   * 建手机端的「角色选择」按钮。
   *
   * 桌面上这个入口是 `TAB`（`FREEPLAY_CHAR_SELECT`），触屏玩家原本**一个入口都没有** ——
   * 装了一堆角色也用不到。按钮是圆角深色底 + 当前角色的像素头像，
   * 入场时从右侧滑到「返回」按钮左边。
   */
  function createCharSelectButton():Void
  {
    final startX:Float = FlxG.width + 40;
    final restY:Float = FlxG.height - 200;
    final restX:Float = FlxG.width - 230 - CHAR_BTN_SIZE - 12;

    final group:FlxSpriteGroup = new FlxSpriteGroup(startX, restY);

    group.add(new FlxSprite(0, 0, RoundRectArt.getFill(CHAR_BTN_SIZE, CHAR_BTN_SIZE, 22, 0xFF161F33)));
    group.add(new FlxSprite(0, 0, RoundRectArt.getOutline(CHAR_BTN_SIZE, CHAR_BTN_SIZE, 22, 2, 0x55FFFFFF)));

    // 当前角色的头像；没有图（角色数据缺失）时只留一个空底，按钮照样能点。
    final face:Null<FlxGraphic> = CharacterIconArt.getFrame(currentCharacterId);
    if (face != null)
    {
      final icon:FlxSprite = new FlxSprite(0, 0, face);
      icon.setGraphicSize(CHAR_BTN_ICON_SIZE, CHAR_BTN_ICON_SIZE);
      icon.updateHitbox();
      icon.setPosition((CHAR_BTN_SIZE - CHAR_BTN_ICON_SIZE) * 0.5, (CHAR_BTN_SIZE - CHAR_BTN_ICON_SIZE) * 0.5);
      group.add(icon);
    }

    group.alpha = 0;
    group.visible = false;
    group.cameras = [funnyCam];
    add(group);

    charSelectButton = group;
    charSelectButtonEntered = false;
    charSelectButtonRestX = restX;

    charSelectHitbox = new FlxObject(startX, restY, CHAR_BTN_SIZE, CHAR_BTN_SIZE);
    charSelectHitbox.cameras = [funnyCam];
  }

  /**
   * 每帧摆好「角色选择」按钮并处理触摸。
   *
   * 入场动画只在「第一次真的能按」时播（角色没解锁到 2 个以上时这个入口本来就不该出现）。
   */
  function updateCharSelectButton():Void
  {
    if (charSelectButton == null) return;

    // 和 `tryOpenCharSelect()` 内部那条判据保持一致：只有解锁了第二个角色才有意义。
    final canUse:Bool = uiStateMachine.canInteract()
      && !fromCharSelect
      && !backTransitioning
      && !searchBar.isOpen
      && PlayerRegistry.instance.countUnlockedCharacters() > 1;

    charSelectButton.visible = canUse;
    if (!canUse) return;

    if (!charSelectButtonEntered)
    {
      charSelectButtonEntered = true;
      FlxTween.tween(charSelectButton, {x: charSelectButtonRestX}, 0.45, {ease: FlxEase.expoOut});
      FlxTween.tween(charSelectButton, {alpha: 1}, 0.3, {ease: FlxEase.quadOut});
    }

    if (charSelectHitbox == null) return;

    charSelectHitbox.setPosition(charSelectButton.x, charSelectButton.y);

    // 用 `justReleased`：`justPressed` 已经被歌曲行的拖动/点选占用，
    // 松手判定既能避开「开按就选中歌曲」，又不会和拖动手势打架。
    if (TouchUtil.justReleased && TouchUtil.overlaps(charSelectHitbox, funnyCam))
    {
      charSelectButton.visible = false;
      if (charSelectHitbox != null) charSelectHitbox.active = false;
      tryOpenCharSelect();
    }
  }
  #end

  function tryOpenCharSelect():Void
  {
    // Check if we have ACCESS to character select!
    trace('Is Pico unlocked? ${PlayerRegistry.instance.fetchEntry('pico')?.isUnlocked()}');
    trace('Number of characters: ${PlayerRegistry.instance.countUnlockedCharacters()}');

    if (PlayerRegistry.instance.countUnlockedCharacters() > 1)
    {
      trace('Opening character select!');
    }
    else
    {
      trace('Not enough characters unlocked to open character select!');
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    uiStateMachine.transition(Exiting);

    FunkinSound.playOnce(Paths.sound('confirmMenu'));

    dj?.toCharSelect();

    // Get this character's transition delay, with a reasonable default.
    var transitionDelay:Float = currentCharacter.getFreeplayDJData()?.getCharSelectTransitionDelay() ?? 0.25;

    new FlxTimer().start(transitionDelay, _ ->
    {
      transitionToCharSelect();
    });
  }

  /**
   * 进角色选择界的过场。
   *
   * 时长整体压在 0.62 秒以内（淡出 0.55s + 一点点余量），因为 `switchState()` 之后新界面
   * 还要跑一遍 `create()`（加载一整屏 `charSelect/*` 的图）。旧版是「0.8 秒淡到全黑、
   * 再干等 0.1 秒才切」，那 0.1 秒纯黑 + 加载卡顿叠在一起，看起来就是「黑了一下又黑了一下，
   * 然后画面才出来」。现在淡出与切场几乎无缝，黑场刚好盖住加载。
   *
   * 卡片飞出的 `speed` 也跟着收紧，必须短于切场时刻 —— 否则 backIn 的尾巴会被硬切掉。
   */
  function transitionToCharSelect():Void
  {
    // 镜头跟随留下的偏移/滞后必须在切场前抹掉：新 State 会继承 `funnyCam` 之外的一切相机状态，
    // 上一版没清，从角色选择回来时整个界面会先歪一下再归位。
    resetCameraFollow();
    FlxTween.tween(funnyCam, {"zoom": 0.94}, 0.42, {ease: FlxEase.quadIn});

    var transitionGradient:FlxSprite = new FlxSprite(0, 720).loadGraphic(Paths.image('freeplay/transitionGradient'));
    transitionGradient.scale.set(1280, 1);
    transitionGradient.updateHitbox();
    transitionGradient.cameras = [rankCamera];
    exitMoversCharSel.set([transitionGradient], {
      y: -720,
      speed: 0.55,
      wait: 0.05
    });
    add(transitionGradient);

    for (index => capsule in grpCapsules.members)
    {
      var distFromSelected:Float = Math.abs(index - curSelected) - 1;
      if (distFromSelected < 5)
      {
        capsule.layoutSuspended = true;
        // 越靠近选中项的卡片越先飞出（speed 越小越晚结束 ⇒ 这里给「越近越快」），
        // 形成从中心向外扩散的「瀑布」，而不是整列一起平移。
        exitMoversCharSel.set([capsule], {
          y: -250,
          speed: 0.38 + Math.max(0, distFromSelected) * 0.05,
          wait: 0.05
        });
      }
    }

    fadeDots(false);

    #if FEATURE_TOUCH_CONTROLS
    backTransitioning = true;
    FlxTween.tween(backButton, {alpha: 0}, 0.4, {ease: FlxEase.quadOut});
    #end

    funnyCam.filtersEnabled = true;
    fadeShader.fade(1.0, 0.0, 0.55, {ease: FlxEase.quadIn});
    FlxG.sound.music?.fadeOut(0.55, 0);

    // Passing the currrent Freeplay character to the CharSelect so we can start it with that character selected
    new FlxTimer().start(0.62, _ ->
    {
      FlxG.switchState(() -> new funkin.ui.charSelect.CharSelectSubState({character: currentCharacterId}));
    });

    for (grpSpr in exitMoversCharSel.keys())
    {
      if (exitMoversCharSel.get(grpSpr) == null) continue;

      for (spr in grpSpr)
      {
        if (spr == null) continue;

        var moveDataY = exitMoversCharSel.get(grpSpr)?.y ?? spr.y;
        var moveDataSpeed = exitMoversCharSel.get(grpSpr)?.speed ?? 0.2;

        FlxTween.tween(spr, {y: moveDataY + spr.y}, moveDataSpeed, {ease: FlxEase.backIn});
      }
    }
    backingCard?.enterCharSel();
  }

  function enterFromCharSel():Void
  {
    uiStateMachine.transition(EnteringFreeplay);
    if (_parentState != null) _parentState.persistentDraw = false;

    // 从角色选择回来：镜头从微缩状态推回 1 倍，和 `transitionToCharSelect()` 的拉远对称。
    resetCameraFollow();
    funnyCam.zoom = 0.94;
    FlxTween.tween(funnyCam, {"zoom": 1.0}, 0.5, {ease: FlxEase.quadOut});

    var transitionGradient = new FlxSprite(0, 720).loadGraphic(Paths.image('freeplay/transitionGradient'));
    transitionGradient.scale.set(1280, 1);
    transitionGradient.updateHitbox();
    transitionGradient.cameras = [rankCamera];
    exitMoversCharSel.set([transitionGradient], {
      y: -720,
      speed: 1.5,
      wait: 0.1
    });
    add(transitionGradient);

    funnyCam.filtersEnabled = true;
    // 和 `transitionToCharSelect()` 的淡出对称：那边 0.55s 淡到黑，这边 0.6s 淡回来。
    fadeShader.fade(0.0, 1.0, 0.6, {ease: FlxEase.quadIn, onComplete: (twn) -> funnyCam.filtersEnabled = false});

    for (grpSpr in exitMoversCharSel.keys())
    {
      if (exitMoversCharSel.get(grpSpr) == null) continue;

      for (spr in grpSpr)
      {
        if (spr == null) continue;

        var moveDataY = exitMoversCharSel.get(grpSpr)?.y ?? spr.y;
        var moveDataSpeed = exitMoversCharSel.get(grpSpr)?.speed ?? 0.2;

        spr.y += moveDataY;

        FlxTween.tween(spr, {y: spr.y - moveDataY}, moveDataSpeed * 1.2, {
          ease: FlxEase.expoOut,
          onComplete: (_) ->
          {
            fromCharSelect = false;

            for (capsule in grpCapsules.members)
              capsule.layoutSuspended = false;
          }
        });
      }
    }

    // TODO: i have no fucking idea why the dj position is shitty when entering from char select
    // the easiest way is to just snap them back into place
    if (dj != null)
    {
      dj.resetPosition();
    }
  }

  var spamTimer:Float = 0;
  var spamming:Bool = false;

  var originalPos:FlxPoint = new FlxPoint();

  var allowPicoBulletsVibration:Bool = false;

  var backTransitioning:Bool = false;

  override function beatHit():Bool
  {
    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    menuBumpBeat();

    // 卡片边框跟着拍子闪（仿 source-nf 的 SongRect.beatHit）。
    if (grpCapsules != null)
    {
      for (capsule in grpCapsules.members)
      {
        capsule?.beatPulse();
      }
    }

    return true;
  }

  /** 子对象树（几十个胶囊，每个身上还有二十多个贴片）的更新节流。 */
  var childUpdateElapsed:Float = 0;

  var lastChildUpdateTick:Float = -1;

  override function update(elapsed:Float):Void
  {
    if (flatExiting) return;
    #if sys
    funkin.net.NetSession.update();
    #end

    // 显示器刷新率被抬到 120/144Hz 之后，每帧遍历整棵子对象树是纯粹的浪费：胶囊的插值、
    // 动画和透明度不需要 144 次/秒。按累计时间推进（最多约 250 次/秒，4ms 一跳），
    // 鼠标/滚轮边沿强制立刻更新，免得短点击被跳过。参考 source-nf 的 FreeplayState。
    childUpdateElapsed += elapsed;
    final nowTick:Float = FlxG.game.ticks;
    // 拖拽（按住鼠标移动）时也必须强制逐帧更新，否则子对象只在 4ms 节流里刷新，
    // 滚轮/点按能跟手、拖拽却一顿一顿 —— 这正是「滑动时不跟手」的来源。
    final forceChildUpdate:Bool = FlxG.mouse.pressed || FlxG.mouse.justPressed || FlxG.mouse.justReleased || FlxG.mouse.wheel != 0;

    if (lastChildUpdateTick < 0 || forceChildUpdate || nowTick - lastChildUpdateTick >= 4)
    {
      final childElapsed:Float = childUpdateElapsed;
      childUpdateElapsed = 0;
      lastChildUpdateTick = nowTick;
      super.update(childElapsed);
    }

    // Psych/Codename 歌的谱面异步加载完成：下一帧刷新详情面板（BPM/曲师/音符数换成真实值）。
    if (psychDetailRefreshPending && !psychDetailDestroyed)
    {
      psychDetailRefreshPending = false;
      refreshDetailPanel(0);
    }

    // ★ 列表体检必须挂在这里，**不能**挂在 `handleInputs()` / `layoutCapsulesForScroll()` 里。
    // 进场期 `EnteringFreeplay` 不算 `canInteract()`，`handleInputs()` 第一行就 return；
    // 之前体检挂在 `layoutCapsulesForScroll()`（由 `updateSelectionScroll()` 调用，而它也在
    // `handleInputs()` 里），于是「相机歪了 → 整列行出画 → 全被裁掉」时体检自己也从没跑过。
    // 裁剪与体检都属于「画面是否正确」，跟能不能操作无关。
    if (NOVA_LAYOUT) ensureVisibleRows();

    Conductor.instance.update((FlxG.sound?.music?.time ?? 0.0) + previewPosOffset);

    // 可视化跟随专辑显隐（Nova 布局下专辑整体是关的，见 `syncAlbumVisibility`）；
    // 搜索条打开时隐藏顶部搜索按钮。
    if (albumVisualizer != null) albumVisualizer.visible = albumRoll.visible && !NOVA_LAYOUT;
    if (searchButton != null) searchButton.visible = !searchBar.isOpen;

    if (sourceTabs != null)
    {
      // 搜索条 / 子界面 / 入场动画期间都不该吃点击（搜索条会盖住分页条）。
      sourceTabs.visible = !searchBar.isOpen;
      sourceTabs.inputEnabled = !searchBar.isOpen && subState == null && uiStateMachine.canInteract();
    }

    updateMenuBump(elapsed);

    // 底部功能条：可用状态跟着状态机走（入场 / 子界面 / 搜索条打开时不吃点击）。
    bottomBar?.tick(uiStateMachine.canInteract() && !searchBar.isOpen && subState == null);

    #if FEATURE_TOUCH_CONTROLS
    if (backButton != null && !backTransitioning)
    {
      if (!uiStateMachine.canInteract())
      {
        backButton.animation.play("idle");
        backButton.alpha = backButton.restingOpacity;
      }
      backButton.enabled = uiStateMachine.canInteract();
    }

    updateCharSelectButton();
    #end

    #if FEATURE_DEBUG_FUNCTIONS
    if (FlxG.keys.justPressed.P)
    {
      FlxG.switchState(() -> FreeplayState.build({
        {
          character: currentCharacterId == "pico" ? Constants.DEFAULT_CHARACTER : "pico",
        }
      }));
    }

    if (FlxG.keys.justPressed.T)
    {
      rankAnimStart(fromResultsParams ?? {
        playRankAnim: true,
        oldRank: currentCapsule.ranking.rank,
        newRank: PERFECT_GOLD,
        songId: "tutorial",
        difficultyId: "hard"
      }, currentCapsule);
    }
    #end // ^<-- FEATURE_DEBUG_FUNCTIONS

    if (uiStateMachine.canInteract())
    {
      // DJ 已移除，触屏不再有"点 DJ 进角色选择"的入口；角色按钮还在右侧。
      if ((controls.FREEPLAY_CHAR_SELECT && !fromCharSelect) && !FlxG.debugger.visible)
      {
        tryOpenCharSelect();
      }

      if (controls.FREEPLAY_FAVORITE) favoriteSong();
      if (controls.FREEPLAY_JUMP_TO_TOP) changeSelection(-curSelected);
      if (controls.FREEPLAY_JUMP_TO_BOTTOM) changeSelection(grpCapsules.countLiving() - curSelected - 1);
    }

    lerpScoreDisplays();

    // NOVA 行列表：自由滚动（拖动/滚轮惯性/非线性缓动）独立于选中，每帧都要推进。
    if (NOVA_LAYOUT) updateListScroll(elapsed);

    handleInputs(elapsed);

    // 随机抽签期间 `handleInputs()` 第一行就会因为 `Exiting` 状态直接 return ——
    // 而列表位置的缓动推进（`updateSelectionScroll`）恰好写在它里面。不在这里补一次，
    // 抽签时列表是**完全不动的**（只有选中态的底色在跳），看起来像「卡住了」。
    if (rouletteActive) updateSelectionScroll(elapsed);
      // 同上：进场演出 / 子界面 / 随机抽签这些「不可交互」的时段，`handleInputs()` 会整段 return，
      // `layoutCapsulesForScroll()` 也就一次都不跑 ⇒ `targetPos` 停在歌单生成时的初值
      // （x 还是 0），行会先叠在左侧详情面板上，等能操作了才「啪」地滑到右列。
    // 这里补一帧都不花的兜底排版（只算视口附近十几行）。
    else if (!uiStateMachine.canInteract()) layoutCapsulesForScroll();

    // 镜头跟随放在 `update()` 里、`handleInputs()` 之外：
    // `handleInputs` 在「入场演出中 / 有子状态 / 搜索框打开 / 刚进场还没交还输入」时都会提前 return，
    // 之前跟随写在那里面 ⇒ 从主菜单进来（作为 SubState + 入场演出）时镜头压根没被推进过，
    // 看起来就是「相机跟随不了」。放在这里每一帧都会跑。
    updateCameraFollow(elapsed);

    // 滚动条纯视觉，跟「能不能操作」无关：进场演出 / 子界面打开时也要摆对位置。
    if (NOVA_LAYOUT) updateSongScrollbarVisual();

    // if (dj != null) FlxG.watch.addQuick('dj-anim', dj.getCurrentAnimation());

    // If the allowPicoBulletsVibration is true, trigger vibration each update (for pico shooting bullets animation).
    if (allowPicoBulletsVibration) HapticUtil.vibrate(0, 0.01, (Constants.MAX_VIBRATION_AMPLITUDE / 3) * 2.5);
  }

  function lerpScoreDisplays():Void
  {
    // Nova 布局里分数板和完成度整块隐藏（`applyNovaLayoutVisibility`）。隐藏的 `FlxText`
    // 改 `text` 一样会重新生成文字贴图，而这里原本每帧都写一次 —— 选歌顿挫的一大半来自这。
    // 数值照旧插值（评级演出还要用），只是不往隐藏的控件上写。
    final hudVisible:Bool = !NOVA_LAYOUT && fpScoreDisplay != null && fpScoreDisplay.visible;

    lerpScore = MathUtil.snap(MathUtil.smoothLerpPrecision(lerpScore, intendedScore, FlxG.elapsed, 0.2), intendedScore, 1);
    lerpCompletion = MathUtil.snap(MathUtil.smoothLerpPrecision(lerpCompletion, intendedCompletion, FlxG.elapsed, 0.5), intendedCompletion, 1 / 100);

    if (Math.isNaN(lerpScore))
    {
      lerpScore = intendedScore;
    }

    if (Math.isNaN(lerpCompletion))
    {
      lerpCompletion = intendedCompletion;
    }

    if (!hudVisible) return;

    fpScoreDisplay.updateScore(Std.int(lerpScore));

    // sets the text of the completion percentage. Perhaps eventually we may want to generalize this,
    // but for now we can just clamp the values between 0 and 100.
    // Fixes issue where it rounds to negative integer overflow on Windows? Which occurs when switching to an unranked song?
    txtCompletion.text = '${Math.floor(lerpCompletion * 100).clamp(0, 100)}';

    // Right align the completion percentage
    switch (txtCompletion.text.length)
    {
      case 3:
        txtCompletion.offset.x = 10;
      case 2:
        txtCompletion.offset.x = 0;
      case 1:
        txtCompletion.offset.x = -24;
      default:
        txtCompletion.offset.x = 0;
    }
  }

  var _dragOffset:Float = 0;
  var _prevRoundedDragOffset:Float = 0;
  var _pressedOnSelected:Bool = false;
  var _moveLength:Float = 0;
  var _flickEnded:Bool = true;
  var _pressedOnCapsule:Bool = false;
  var draggingDifficulty:Bool = false;

  function handleInputs(elapsed:Float):Void
  {
    @:privateAccess
    if (!uiStateMachine.canInteract() || (stickerSubState?.switchingState ?? false)) return;

    // 有子状态开着（贴纸 / 歌曲设置）时父状态别再抢输入。正常 flixel 会停掉父状态的
    // update，但贴纸流程把 `persistentUpdate` 打开过，这里补一道保险。
    if (subState != null) return;

    // 搜索框打开时键盘归它用：否则输入 "w"/"s" 会同时上下翻歌单，根本没法打字。
    if (searchBar.isOpen)
    {
      handleSearchInput();
      return;
    }

    // `/` 打开歌曲搜索。
    if (FlxG.keys.justPressed.SLASH)
    {
      openSearch();
      return;
    }

    // 来源分页（全部 / 原版 / Psych / V-Slice）：Q / E 左右翻页，和点击顶部分页条等价。
    if (FlxG.keys.justPressed.Q)
    {
      cycleSourceTab(-1);
      return;
    }
    if (FlxG.keys.justPressed.E)
    {
      cycleSourceTab(1);
      return;
    }

    // 顶部搜索按钮（鼠标/触控点击）。
    if (searchButton != null && searchButton.visible)
    {
      final searchBtnPressed:Bool = (FlxG.mouse.justPressed
        && FlxG.mouse.overlaps(searchButton, funnyCam)) #if FEATURE_TOUCH_CONTROLS
        || TouchUtil.pressAction(searchButton, funnyCam, false) #end;
      if (searchBtnPressed)
      {
        openSearch();
        return;
      }
    }

    // TAB 打开角色选择。
    if (FlxG.keys.justPressed.TAB)
    {
      tryOpenCharSelect();
      return;
    }

    // `O` 打开当前这首歌的设置（滚动速度等），跟详请面板上的「设置」胶囊等价。
    if (FlxG.keys.justPressed.O)
    {
      openSongSettings();
      return;
    }

    // 详情面板上的「设置」胶囊先吃这一下。不进 `FEATURE_TOUCH_CONTROLS` 块：桌面版没有
    // 这个宏，但鼠标在桌面就是 `TouchUtil` 的 `touch`，点击一样要能打开设置。
    if (detailPanel != null && subState == null)
    {
      final speedEntryConsumed:Bool = detailPanel.tickSpeedEntry();
      final replayConsumed:Bool = detailPanel.tickReplay();
      if (speedEntryConsumed || replayConsumed) return;
    }

    // 「你知道吗」：只有失败 / 空数据状态下这一下点击才算「重试」（命中判定在条自己身上，
    // 成功/加载中会直接返回 false，不影响别的操作）。
    if (quoteBar != null) quoteBar.tryClick();

    // 右缘滚动条：先于胶囊触摸处理，按下滑块的那一下不能再落到行卡片上。
    handleSongScrollbarInput();

    // 点击列表行：未选中则选中；再点一次已选中的行直接进入歌曲（桌面鼠标与触屏共用）。
    handleSongItemClick();

    #if FEATURE_TOUCH_CONTROLS
    handleTouchFavoritesAndDifficulties();
    #end

    handleDirectionalInput(elapsed);

    if (FlxG.mouse.wheel != 0 && !NOVA_LAYOUT)
    {
      // 旧布局：滚轮按行切换选中。NOVA 布局下滚轮由 `updateListScroll()` 做自由滚动，
      // 不改变选中行（仿 source-nf 的 MouseMove）。
      // 很多鼠标一档 delta 就是 ±3（触控板是密集的 ±1）。以前用 `bound(..., -1, 1)` 把整档
      // 压成 1 行 ⇒ 一档只滚一格，长歌单里几乎滚不动。这里按真实档位放行（上限 3 行），
      // 按住 Shift 再乘 4。
      final wheelAmount:Int = Std.int(FlxMath.bound(FlxG.mouse.wheel, -3, 3));
      if (wheelAmount != 0)
      {
        dj?.onPlayerAction(); // dj?.resetAFKTimer();
        // 按住 Shift 一次跳 4 行：歌单上百首时滚轮一格格滚太折磨。
        final step:Int = FlxG.keys.pressed.SHIFT ? 4 : 1;
        scrollSelectionBy(-wheelAmount * step);
      }
    }

    handleDifficultySwitch();
    handleDebugKeys();

    // 滚动停下才提交选中：连滚/按住期间 `curSelected` 不动，所以预览音频、分数、
    // 详情面板都不会跟着每一格重算（见 `pendingSelection`）。
    updatePendingSelection(elapsed);

    // 歌单平滑滚动：放在所有会改 `curSelected` 的输入之后、位置刷新之前。
    // 键盘/滚轮/点击只改整数索引，这里让浮点位置追过去，胶囊才会「滑」而不是「跳」。
    updateSelectionScroll(elapsed);

    // 滚动条滑块位置每帧跟一次 `curSelectedFloat`（拖动中由 dragSongScrollbarTo 反向驱动）。
    // ⚠ 放在 `update()` 里而不是 `handleInputs()` 里：后者进场演出 / 有子状态时会提前 return，
    // 滚动条就一帧都不刷新 —— 玩家看到的是「完全没有滚动条」。

    // 选中行放大后要压在邻行上面（`SongItemGroup.draw()` 会把它每层留到最后画）。
    // 每帧写一次比在每个改 `curSelected` 的地方都补一句可靠得多。
    if (grpCapsules != null) grpCapsules.topCapsule = currentCapsule;

    #if FEATURE_TOUCH_CONTROLS
    if (TouchUtil.justReleased)
    {
      _pressedOnSelected = false;
      _pressedOnCapsule = false;
    }

    if (!TouchUtil.pressed && !FlxG.touches.flickManager.initialized)
    {
      _flickEnded = true;
      draggingDifficulty = false;
    }
    #end

    if (controls.BACK_P)
    {
      goBack();
    }

    if (controls.ACCEPT_P && uiStateMachine.canInteract())
    {
      // 还在滚动途中就按确认：先把视觉落点提交，玩家点的是「他现在看着的那首」。
      commitPendingSelection();
      currentCapsule.onConfirm();
    }
  }

  /**
   * 打开歌曲搜索框，并记下当前筛选，方便 [ESC] 取消时把歌单还原。
   */
  function openSearch():Void
  {
    if (searchBar.isOpen) return;

    dj?.onPlayerAction();

    searchPreviousFilter = currentFilter;
    searchBar.open();
  }

  /**
   * 关掉歌曲搜索框。
   *
   * @param restorePrevious `true` 时把搜索前的筛选还原（[ESC] 取消）；
   *        `false` 时保留搜索结果（[ENTER] 确认，玩家想直接接着听这首）。
   */
  function closeSearch(restorePrevious:Bool):Void
  {
    if (!searchBar.isOpen) return;

    searchBar.close();

    // 搜索过程中的每次输入都已经通过 `onSearchQueryChanged()` 重建过列表，
    // 所以「保留结果」不需要再做任何事。
    if (restorePrevious) generateSongList(searchPreviousFilter, true, false, true);

    searchPreviousFilter = null;
  }

  /**
   * 搜索框打开时的按键处理：这里只处理搜索框自己要用的键，
   * 其余按键交给 `lime.ui.Window.onTextInput`（见 `FreeplaySearchBar`）。
   */
  function handleSearchInput():Void
  {
    // ⚠ 退格必须排在 BACK 之前判断：`controls.BACK_P` 同时绑定了退格键，
    //    否则按退格会直接关掉搜索框，而不是删掉一个字。
    if (FlxG.keys.justPressed.BACKSPACE)
    {
      searchBar.backspace();
      return;
    }

    if (controls.BACK_P)
    {
      closeSearch(true);
      return;
    }

    if (FlxG.keys.justPressed.ENTER)
    {
      closeSearch(false);
      return;
    }

    // 只认方向键：`controls.UI_UP/DOWN` 同时绑定了 W/S，拿它翻歌会让打字
    // （歌名里 s / w 很常见）顺便把选中项也带走。
    if (FlxG.keys.justPressed.UP)
    {
      dj?.onPlayerAction();
      scrollSelectionBy(-1);
    }
    else if (FlxG.keys.justPressed.DOWN)
    {
      dj?.onPlayerAction();
      scrollSelectionBy(1);
    }
  }

  /**
   * 搜索框内容变化 -> 重建歌单。空查询等于「不筛选」。
   */
  function onSearchQueryChanged(query:String):Void
  {
    if (!searchBar.isOpen) return;

    if (query.length == 0)
    {
      generateSongList(null, true, false, true);
      return;
    }

    generateSongList({filterType: SEARCH, filterData: query}, true, false, true);
  }

  function handleDirectionalInput(elapsed:Float):Void
  {
    final upHeld:Bool = controls.UI_UP;
    final downHeld:Bool = controls.UI_DOWN;
    final upJust:Bool = controls.UI_UP_P;
    final downJust:Bool = controls.UI_DOWN_P;

    if (upHeld || downHeld)
    {
      final direction:Int = upJust ? -1 : (downJust ? 1 : (upHeld ? -1 : 1));

      // 旧实现的死区：spamTimer 一旦 > 0 且 < 0.9，既不 `spamming` 也不 `<= 0`，
      // 于是按住方向键的开头 0.9 秒什么都不会发生，长按时像卡住一样。现在首按当帧
      // 就响应，按住 0.25s 后进入 0.055s 连发。
      if (upJust || downJust || (!spamming && spamTimer <= 0))
      {
        scrollSelectionBy(direction);
        spamTimer = 0;
      }
      else if (spamming)
      {
        // 按固定间隔追帧而不是 `spamTimer = 0`，余量留到下一帧；无限制帧率下
        // 不会越滚越快，低帧率掉帧时也能补上该有的重复次数。
        while (spamTimer >= SELECT_REPEAT_INTERVAL)
        {
          spamTimer -= SELECT_REPEAT_INTERVAL;
          scrollSelectionBy(direction);
        }
      }

      spamTimer += elapsed;

      // 扣掉 delay，避免刚切进连发那一帧就因为累计了 0.25s 而一次性连翻 4 格。
      if (!spamming && spamTimer >= SELECT_REPEAT_DELAY)
      {
        spamTimer -= SELECT_REPEAT_DELAY;
        spamming = true;
      }
      dj?.onPlayerAction(); // dj?.resetAFKTimer();
    }
    else
    {
      spamming = false;
      spamTimer = 0;
    }
  }

  function handleDifficultySwitch():Void
  {
    if (!uiStateMachine.canInteract()) return;

    #if FEATURE_TOUCH_CONTROLS
    final leftPressed:Bool = controls.UI_LEFT_P || TouchUtil.pressAction(diffSelLeft, funnyCam, false);
    final rightPressed:Bool = controls.UI_RIGHT_P || TouchUtil.pressAction(diffSelRight, funnyCam, false);
    #else
    final leftPressed:Bool = controls.UI_LEFT_P;
    final rightPressed:Bool = controls.UI_RIGHT_P;
    #end

    if (leftPressed)
    {
      dj?.onPlayerAction(); // dj?.resetAFKTimer();
      // 难度是「当前这首歌」的属性：还在滚动途中就先落位，否则改的是上一首的难度。
      commitPendingSelection();
      changeDiff(-1);
      generateSongList(currentFilter, true, false);
    }
    else if (rightPressed)
    {
      dj?.onPlayerAction(); // dj?.resetAFKTimer();
      commitPendingSelection();
      changeDiff(1);
      generateSongList(currentFilter, true, false);
    }
  }

  function handleDebugKeys():Void
  {
    #if FEATURE_CHART_EDITOR
    if (!uiStateMachine.canInteract()) return;
    if (controls.DEBUG_CHART)
    {
      uiStateMachine.transition(Exiting);

      var targetSongID = currentCapsule?.freeplayData?.data.id ?? 'unknown';
      if (targetSongID == 'unknown')
      {
        var availableSongCapsules:Array<SongMenuItem> = grpCapsules.members.filter(function(cap:SongMenuItem)
        {
          // Dead capsules are ones which were removed from the list when changing filters.
          return cap.alive && cap.freeplayData != null;
        });

        trace('Available songs: ${availableSongCapsules.map(function(cap) {
            return cap?.freeplayData?.data.songName;
          })}');

        if (availableSongCapsules.length == 0)
        {
          trace('No songs available!');
          uiStateMachine.transition(Idle);
          FunkinSound.playOnce(Paths.sound('cancelMenu'));
          return;
        }

        var targetSong:SongMenuItem = FlxG.random.getObject(availableSongCapsules);

        // Seeing if I can do an animation...
        curSelected = grpCapsules.members.indexOf(targetSong);
        changeSelection(0);
        targetSongID = currentCapsule?.freeplayData?.data.id ?? 'unknown';
      }
      // Play the confirm animation so the user knows they actually did something.
      FunkinSound.playOnce(Paths.sound('confirmMenu'));
      // if (dj != null) dj.confirm();
      dj?.onConfirm();
      new FlxTimer().start(styleData?.getStartDelay(), function(tmr:FlxTimer)
      {
        // 进编辑器也要有帘子。原来这里是裸 `switchState`：`ChartEditorState` 的 `create()`
        // 要装配 HaxeUI 组件树 + 打开欢迎对话框，几百毫秒里画面停在「已确认」那一帧上。
        // `leaveTo()` 会把这段开销盖住，并按目标类型处理 `skipNextTransIn`。
        //
        // 「父 State 的 `persistentDraw` 要在切换前复位」由 `FlatWipe.leaveTo()` 统一做
        // （它在帘子盖满之后才清）—— 在这里提前清会让转场期间左半边直接变黑。
        FlatWipe.leaveTo(() -> new ChartEditorState({
          targetSongId: targetSongID,
          targetSongDifficulty: currentDifficulty,
          targetSongVariation: currentVariation,
        }));
      });
      return;
    }
    #end

    #if FEATURE_STAGE_EDITOR
    if (controls.DEBUG_STAGE)
    {
      uiStateMachine.transition(Exiting);

      var targetSongID = grpCapsules.members[curSelected]?.freeplayData?.data.id ?? 'unknown';
      if (targetSongID == 'unknown')
      {
        trace('CHART RANDOM SONG');

        var availableSongCapsules:Array<SongMenuItem> = grpCapsules.members.filter(function(cap:SongMenuItem)
        {
          // Dead capsules are ones which were removed from the list when changing filters.
          return cap.alive && cap.freeplayData != null;
        });

        trace('Available songs: ${availableSongCapsules.map(function(cap) {
            return cap?.freeplayData?.data.songName;
          })}');

        if (availableSongCapsules.length == 0)
        {
          trace('No songs available!');
          uiStateMachine.transition(Idle);
          FunkinSound.playOnce(Paths.sound('cancelMenu'));
          return;
        }

        var targetSong:SongMenuItem = FlxG.random.getObject(availableSongCapsules);

        // Seeing if I can do an animation...
        curSelected = grpCapsules.members.indexOf(targetSong);
        changeSelection(0);
        targetSongID = grpCapsules.members[curSelected]?.freeplayData?.data.id ?? 'unknown';
      }

      var targetSongNullable:Null<Song> = SongRegistry.instance.fetchEntry(targetSongID);
      if (targetSongNullable == null)
      {
        FlxG.log.warn('WARN: could not find song with id (${targetSongID})');
        uiStateMachine.transition(Idle);
        return;
      }
      var targetSong:Song = targetSongNullable;
      var targetDifficulty:Null<SongDifficulty> = targetSong.getDifficulty(currentDifficulty, currentVariation);
      if (targetDifficulty == null)
      {
        FlxG.log.warn('WARN: could not find difficulty with id (${currentDifficulty})');
        uiStateMachine.transition(Idle);
        return;
      }

      FlxG.switchState(() -> new StageEditorState({
        targetStageId: targetDifficulty.stage,
        targetBfChar: targetDifficulty.characters.player,
        targetGfChar: targetDifficulty.characters.girlfriend,
        targetDadChar: targetDifficulty.characters.opponent
      }));
      return;
    }
    #end
  }

  /**
   * 点击歌曲卡片：未选中时先选中；已经选中时再点一次直接进歌。
   * 桌面鼠标与触屏都走这里（不再依赖 `FEATURE_TOUCH_CONTROLS`）。
   */
  function handleSongItemClick():Void
  {
    if (grpCapsules == null || curSelected < 0) return;
    if (!TouchUtil.pressAction()) return;

    // 这次松手是拖动列表的收尾：不要把「松手」误判成点击卡片。
    if (listSuppressClick)
    {
      listSuppressClick = false;
      return;
    }

    // 点在底部功能条/暗条上的那一下不选歌（底部按钮自己会在 update 里处理）。
    final pointerY:Float = (TouchUtil.touch != null) ? TouchUtil.touch.y : -1;
    if (pointerY >= FlxG.height - FreeplayBottomBar.RESERVED_HEIGHT) return;

    for (i in 0...grpCapsules.members.length)
    {
      final capsule:Null<SongMenuItem> = grpCapsules.members[i];
      if (capsule == null || !capsule.visible) continue;
      if (capsule.theActualHitbox == null) continue;
      if (!TouchUtil.overlaps(capsule.theActualHitbox, funnyCam)) continue;

      if (i == curSelected)
      {
        commitPendingSelection();
        currentCapsule.onConfirm();
      }
      else
      {
        pendingSelection = -1;
        selectionIdleTimer = 0;
        curSelected = i;
        curSelectedTarget = i;
        // 点击选中只改高亮与详情，不把列表强行滚回固定中心槽位。
        changeSelection(0);
        FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
        HapticUtil.vibrate(0, 0.01, 0.5);
      }
      return;
    }
  }

  #if FEATURE_TOUCH_CONTROLS
  private function handleTouchCapsuleClick():Void
  {
    if (diffSelRight == null) return;
    // 按在右缘滚动条上时不能顺手选中行卡片 / 开始难度拖动。
    if (pointerOnSongScrollbar()) return;
    if (TouchUtil.pressAction() && !TouchUtil.overlaps(diffSelRight, funnyCam) && !draggingDifficulty)
    {
      curSelected = Math.round(curSelectedFloat);

      for (i in 0...grpCapsules.members.length)
      {
        final capsule = grpCapsules.members[i];

        if (capsule == null || !capsule.visible) continue;
        // 行卡片模式下胶囊美术是隐藏的，判定要改用行本身是否弹出完成。
        if (!SongMenuItem.ROW_MODE && (capsule.capsule == null || !capsule.capsule.visible)) continue;
        if (!TouchUtil.overlaps(capsule.theActualHitbox, funnyCam)) continue;
        if (SwipeUtil.swipeAny) continue;

        if (capsule.selected)
        {
          capsule.onConfirm();
        }
        else
        {
          curSelected = i;
          changeSelection(0);
          FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
          HapticUtil.vibrate(0, 0.01, 0.5);
        }
        break;
      }
    }

    if (TouchUtil.justPressed)
    {
      final selected = currentCapsule.theActualHitbox;
      _pressedOnSelected = selected != null && TouchUtil.overlaps(selected, funnyCam) && !pointerOnSongScrollbar();
    }
  }

  function handleTouchSelectionScroll(elapsed:Float):Void
  {
    // 拖滚动条期间列表拖动整条让路：两边都在改 curSelectedFloat / 抢 commit 时机。
    if (songScrollbarDragging) return;
    if (draggingDifficulty || ControlsHandler.usingExternalInputDevice) return;
    if (TouchUtil.pressAction(currentCapsule.theActualHitbox, funnyCam)) return;

    if (TouchUtil.justPressed && TouchUtil.overlaps(capsuleHitbox, funnyCam) && !pointerOnSongScrollbar())
    {
      _pressedOnCapsule = true;
    }

    // 拖动量按「帧间位移」累计：`deltaViewY` 本身就是这一帧移动了多少像素，
    // 高刷屏只是把一帧的位移拆得更小、帧数更多，加起来完全一样。
    //
    // 这里**绝不能**再乘/除 `FlxG.updateFramerate`：
    // ① 玩家开了「无限制帧率」时它等于 0，乘法直接把拖动量清零（整个列表拖不动）；
    // ② 144Hz 下乘 `144/60` 再除 `144` 只剩 `1/60` 的巧合，只是恰好抵消，读起来像是对的。
    for (touch in FlxG.touches.list)
    {
      if (touch.pressed && _pressedOnCapsule)
      {
        final delta = touch.deltaViewY;
        if (!Math.isFinite(delta)) continue;
        if (Math.abs(delta) >= 2)
        {
          var dpiScale = FlxG.stage.window.display.dpi / 160;

          dpiScale = dpiScale.clamp(0.5, #if android 1 #else 2 #end);

          var moveLength = delta / 60 / dpiScale;
          _moveLength += Math.abs(moveLength);
          curSelectedFloat -= moveLength;
          updateSongsScroll();
        }
      }
      else if (_moveLength > 0)
      {
        _moveLength = 0.0;
        commitTouchSelection();
      }
    }
    if (!TouchUtil.overlaps(capsuleHitbox, funnyCam) && TouchUtil.justReleased)
    {
      FlxG.touches.flickManager.destroy();
    }

    if (FlxG.touches.flickManager.initialized)
    {
      // `flickManager.velocity` 的单位是「像素/秒」（FlxFlick 自己就是 `* elapsed` 推进的），
      // 乘 `elapsed` 就得到这一帧该走多少像素，与帧率无关。
      final flickVelocity = FlxG.touches.flickManager.velocity.y;
      if (Math.isFinite(flickVelocity))
      {
        _flickEnded = false;
        var dpiScale = FlxG.stage.window.display.dpi / 160;

        dpiScale = dpiScale.clamp(0.5, #if android 1 #else 2 #end);
        var velocityMove = flickVelocity * elapsed / dpiScale;
        _moveLength += Math.abs(velocityMove);
        curSelectedFloat -= velocityMove;
        updateSongsScroll();
      }
    }
    else if (!_flickEnded)
    {
      _flickEnded = true;
      if (_moveLength > 0)
      {
        _moveLength = 0.0;
        commitTouchSelection();
      }
    }

    curSelectedFloat = curSelectedFloat.clamp(0, grpCapsules.countLiving() - 1);

    // 这里**不再**每帧写 `curSelected` 和每个胶囊的 `selected`。
    // 原来那两行是「滑动中一路选中」的元凶：下标还少算了 1（`members[0]` 是随机胶囊），
    // 于是拖动时高亮会追着一个错位的行跑。现在只夹紧浮点位置，选中交给
    // `commitTouchSelection()`（松手后一次性落位）。

    // 撞到列表头/尾时把惯性掐掉，否则惯性会让列表在边界上「弹」出一段空白。
    // 用 `curSelectedFloat` 而不是 `curSelected` 判断：后者在滑动过程中还没同步。
    if (!TouchUtil.pressed
      && (curSelectedFloat <= 0.5 || curSelectedFloat >= grpCapsules.countLiving() - 1.5)
      && FlxG.touches.flickManager.initialized)
    {
      FlxG.touches.flickManager.destroy();
      _flickEnded = true;
      if (_moveLength > 0)
      {
        _moveLength = 0.0;
        commitTouchSelection();
      }
    }
  }

  function handleTouchFavoritesAndDifficulties()
  {
    // Note: I was a bit evil, and used `draggingDifficulty` for the DifficultySprite dragging as well!

    if ((TouchUtil.pressed || TouchUtil.justReleased))
    {
      if (_pressedOnSelected && TouchUtil.touch != null)
      {
        if (SwipeUtil.swipeLeft)
        {
          draggingDifficulty = true;
          dj?.onPlayerAction(); // dj?.resetAFKTimer();
          changeDiff(-1, false, true);
          _pressedOnSelected = false;
          FlxG.touches.flickManager.destroy();
          _flickEnded = true;

          new FlxTimer().start(0.21, (afteranim) ->
          {
            currentCapsule.layoutSuspended = false;
            generateSongList(currentFilter, true, false, true);
            FlxG.touches.flickManager.destroy();
          });
          new FlxTimer().start(0.3, (afteranim) ->
          {
            draggingDifficulty = false;
          });
          return;
        }
        else if (SwipeUtil.swipeRight)
        {
          draggingDifficulty = true;
          dj?.onPlayerAction(); // dj?.resetAFKTimer();
          changeDiff(1, false, true);
          _pressedOnSelected = false;
          FlxG.touches.flickManager.destroy();
          _flickEnded = true;

          new FlxTimer().start(0.21, (afteranim) ->
          {
            currentCapsule.layoutSuspended = false;
            generateSongList(currentFilter, true, false, true);
            FlxG.touches.flickManager.destroy();
          });
          new FlxTimer().start(0.3, (afteranim) ->
          {
            draggingDifficulty = false;
          });
          return;
        }

        if (TouchUtil.touch.ticksDeltaSincePress >= 500)
        {
          _pressedOnSelected = false;
          draggingDifficulty = false;
          favoriteSong();
        }
      }
      else
      {
        currentCapsule.layoutSuspended = false;
      }

      if (!uiStateMachine.canInteract()) return;
      if (currentDifficultySprite == null) return;

      // If we press onto our difficulty, we want to "grab" it rather than simply check if we are overlapping
      if (TouchUtil.overlapsComplex(currentDifficultySprite, funnyCam) && TouchUtil.justPressed && !draggingDifficulty)
      {
        HapticUtil.vibrate(0, 0.01, 0.375, 0.4);
        draggingDifficulty = true;
      }

      if (!draggingDifficulty) return;

      if (_dragOffset == 0 && TouchUtil.pressed) _dragOffset = TouchUtil.touch.x;
      currentDifficultySprite.offset.x = MathUtil.smoothLerpPrecision(currentDifficultySprite.offset.x, (TouchUtil.touch.x - _dragOffset) * -1, FlxG.elapsed,
        0.2);

      var vibDist:Float = 5; // essentially how far the touch needs to be before it will trigger a tiny haptic feel
      if (Std.int((TouchUtil.touch.x - _dragOffset) / vibDist) * vibDist != _prevRoundedDragOffset)
      {
        HapticUtil.vibrate(0, 0.01, 0.2, 0.8);
      }
      _prevRoundedDragOffset = Std.int((TouchUtil.touch.x - _dragOffset) / vibDist) * vibDist;

      if (TouchUtil.justReleased)
      {
        FlxG.touches.flickManager.destroy();
        handleDiffDragRelease(currentDifficultySprite);
        return;
      }

      if (TouchUtil.touch.justMovedRight)
      {
        handleDiffBoundaryChange(1);
        return;
      }
      if (TouchUtil.touch.justMovedLeft)
      {
        handleDiffBoundaryChange(-1);
        return;
      }

      return;
    }
    else
    {
      // we aren't pressin nothin, we should lerp our difficulty thing back to og offset/position
      currentDifficultySprite.offset.x = MathUtil.smoothLerpPrecision(currentDifficultySprite.offset.x, 0, FlxG.elapsed, 0.4);
    }

    diffSelRight.setPress(TouchUtil.overlaps(diffSelRight, funnyCam) && TouchUtil.justPressed);
    diffSelLeft.setPress(TouchUtil.overlaps(diffSelLeft, funnyCam) && TouchUtil.justPressed);
  }
  #end

  public override function destroy():Void
  {
    // 作废还在后台线程里读谱面的 Psych/Codename 请求，别让旧结果摸到已销毁的状态。
    psychDetailDestroyed = true;
    cancelPsychDetailLoad();

    // 不是进歌而是离开 Freeplay：丢掉运行时已预取的谱面文本，避免一直持有大 JSON。
    if (!runtimeLeaveForSong)
    {
      if (funkin.system.CneRuntime.canRun()) funkin.system.CneRuntime.clearPrefetch();
      else if (funkin.system.PsychSourceRuntime.canRun()) funkin.system.PsychSourceRuntime.clearPrefetch();
    }

    // 联机回调指向本 State 的闭包：离开时必须撤掉，否则「进歌后又收到 song」
    // 会从一个已销毁的 State 里 switchState（hxcpp 下就是静默崩溃）。
    #if sys
    funkin.net.NetSession.onSongRequest = null;
    #end

    // 频谱分析器抓着预览曲的 AudioSource，退场前必须松开，否则换 State 时音轨被释放、
    // 分析器还在按帧读它。
    backdrop?.attachMusic(null);

    // 滚动条的分辨率监听要摘掉，否则下一屏缩放窗口还会摸到已销毁的精灵。
    FlxG.signals.gameResized.remove(onSongScrollbarResized);
    FlxG.signals.gameResized.remove(onBottomBarResized);

    super.destroy();
    // remove and destroy freeplay camera
    FlxG.cameras.remove(funnyCam);
    // Cancel all song preview timers just in case a preview loads after we exit.
    clearPreviews();
  }

  function goBack():Void
  {
    @:privateAccess
    if (!uiStateMachine.canInteract() || (stickerSubState?.switchingState ?? false)) return;
    backTransitioning = true;
    #if FEATURE_TOUCH_CONTROLS
    if (backButton != null)
    {
      backButton.alpha = 1;
      backButton.animation.play("confirm");
    }
    #end
    uiStateMachine.transition(Exiting);
    FlxTween.globalManager.clear();
    FlxTimer.globalManager.clear();

    // 帘幕/面板的精灵挂在**本子状态**上，下面 `close()` 会把它们一起销毁：
    // 先把静态状态清掉，否则会继续持有已销毁对象引用。
    FlatWipe.cancel();
    SwitchCurtain.cancel();
    dj?.onIntroDone.removeAll();

    dispatchEvent(new FreeplayScriptEvent(FREEPLAY_OUTRO));

    FunkinSound.playOnce(Paths.sound('cancelMenu'));

    backingCard?.disappear();
    fadeDots(false);

    // 脚本额外退场对象：保留原补间，并让整体退场至少持续到它们跑完。
    var extraTime:Float = 0;
    for (grpSpr in exitMovers.keys())
    {
      var moveData:Null<MoveData> = exitMovers.get(grpSpr);
      if (moveData == null) continue;

      for (spr in grpSpr)
      {
        if (spr == null) continue;

        var funnyMoveShit:MoveData = moveData;

        var moveDataX = funnyMoveShit.x ?? spr.x;
        var moveDataY = funnyMoveShit.y ?? spr.y;
        var moveDataSpeed = funnyMoveShit.speed ?? 0.2;
        var moveDataWait = funnyMoveShit.wait ?? 0.0;

        FlxTween.tween(spr, {x: moveDataX, y: moveDataY}, moveDataSpeed, {ease: FlxEase.expoIn});
        extraTime = Math.max(extraTime, moveDataSpeed + moveDataWait);
      }
    }

    // 扁平退出：主体控件沿进入的反方向加速滑出（纯位移，无镜头缩放/发光/面板），滑完再关闭。
    final exitSpecs:Array<ExitSpec> = [];
    if (detailPanel != null) exitSpecs.push({root: detailPanel, dx: -150, dy: 0, delay: 0.0, dur: 0.24});
    if (diffSelLeft != null) exitSpecs.push({root: diffSelLeft, dx: -150, dy: 0, delay: 0.0, dur: 0.24});
    if (diffSelRight != null) exitSpecs.push({root: diffSelRight, dx: -150, dy: 0, delay: 0.0, dur: 0.24});
    if (sourceTabs != null) exitSpecs.push({root: sourceTabs, dx: 0, dy: -70, delay: 0.0, dur: 0.22});
    if (chartCountText != null) exitSpecs.push({root: chartCountText, dx: 0, dy: -60, delay: 0.0, dur: 0.22});
    if (bottomBar != null) exitSpecs.push({root: bottomBar, dx: 0, dy: 120, delay: 0.0, dur: 0.24});
    #if FEATURE_TOUCH_CONTROLS
    if (backButton != null) exitSpecs.push({root: backButton, dx: 240, dy: 0, delay: 0.0, dur: 0.22});
    #end

    if (grpCapsules != null)
    {
      for (i in 0...grpCapsules.members.length)
      {
        final caps:Null<SongMenuItem> = grpCapsules.members[i];
        if (caps == null) continue;
        caps.layoutSuspended = true;
        caps.cancelEnter();
        if (!caps.visible) continue;

        final step:Int = Std.int(Math.min(Math.abs(i - curSelected), 5));
        exitSpecs.push({root: caps, dx: 210, dy: 0, delay: step * 0.012, dur: 0.24});
      }
    }

    if (Type.getClass(_parentState) == MainMenuState)
    {
      _parentState.persistentUpdate = false;
      _parentState.persistentDraw = true;
    }

    flatExiting = true;

    FlatExit.run(exitSpecs, function():Void
    {
      // 退场结束把镜头状态一起还回去：`persistentUpdate/persistentDraw` 只关不开的话，
      // 主菜单回来后就停在「不更新」的挂起状态上（选项重新显示、点不动的元凶之一）。
      resetCameraFollow();
      funnyCam.zoom = 1.0;
      if (Type.getClass(_parentState) == MainMenuState)
      {
        _parentState.persistentUpdate = true;
        _parentState.persistentDraw = true;
        FunkinSound.playMusic('freakyMenu', {
          overrideExisting: true,
          restartTrack: false,
          // Continue playing this music between states, until a different music track gets played.
          persist: true
        });
        FlxG.sound.music.fadeIn(4.0, 0.0, 1.0);
        dispatchEvent(new FreeplayScriptEvent(FREEPLAY_CLOSE));
        close();
      }
      else
      {
        // 只有这一支真的会 `switchState` 出一个 `FlxTransitionableState`（`MainMenuState`），
        // 标记在这里才会被消费 —— 所以要**就地**设。
        FlxTransitionableState.skipNextTransIn = true;
        FlxTransitionableState.skipNextTransOut = true;

        // 从大厅进来的：按返回回大厅（继续等 ready / 换歌），而不是回主菜单。
        #if sys
        if (funkin.net.NetSession.lobbyPick)
        {
          funkin.net.NetSession.lobbyPick = false;
          FlxG.switchState(() -> new funkin.ui.net.LanRoomState());
          return;
        }
        #end

        FlxG.switchState(() -> new MainMenuState());
      }
    }, extraTime);
  }

  /**
   * findClosestDiff will find the closest difficulty to the given diff.
   * It will return the index of the closest song in the grpCapsules.members array.
   * @param diff
   * @return Int
   */
  function findClosestDiff(characterVariations:Array<String>, diff:String):Int
  {
    var closestIndex:Int = 0;
    var closest:Int = curSelected;

    for (index in 0...grpCapsules.members.length)
    {
      var song:Null<FreeplaySongData> = grpCapsules.members[index].freeplayData;
      if (song == null) continue;
      var characterVar = song.data.getVariationsByCharacter(currentCharacter);
      var songDiff:Null<String> = song.data.getDifficulty(diff, null, characterVar)?.difficulty;
      // if the difference between the current index and this index is the smallest so far,
      // take this one as the closest index. (By comparing with the closest variable)
      var c:Int = curSelected - index;
      if (songDiff == diff && (Math.abs(c) < Math.abs(closestIndex - curSelected) || closestIndex == 0))
      {
        // trace('Found closest diff: ${songDiff} at index ${index} (current: ${curSelected})');
        closestIndex = index;
        closest = c;
      }
    }

    return closestIndex;
  }

  /**
   * changeDiff is the root of both difficulty and variation changes/management.
   * It will check the difficulty of the current variation, all available variations, and all available difficulties per variation.
   * Call generateSongList after this with the right parameters if you want the capsules to do their jump-in animation after changing difficulties.
   * @param change
   * @param force
   * @param capsuleAnim
   */
  function changeDiff(change:Int = 0, force:Bool = false, capsuleAnim:Bool = false):Void
  {
    if (capsuleAnim)
    {
      if (currentCapsule != null)
      {
        uiStateMachine.transition(Interacting);
        // 这里只抖 x 一下：挂起位置控制，抖完由列表重排（`generateSongList`）重新接管。
        currentCapsule.layoutSuspended = true;

        var movement:Float = (change > 0) ? 15 : -15;
        FlxTween.tween(currentCapsule, {x: currentCapsule.x - movement}, 0.1, {ease: FlxEase.expoOut});
        FlxTween.tween(currentCapsule, {x: currentCapsule.x + movement}, 0.1, {ease: FlxEase.expoIn, startDelay: 0.1});
      }
    }

    for (diff in grpDifficulties.group.members)
    {
      if (diff == null || diff.difficultyId != currentDifficulty) continue;
      if (change == 0) break;

      diff.visible = true;
      final newX:Float = (change > 0) ? diffAreaX() - 410 : diffAreaX() + 410;

      uiStateMachine.transition(Interacting);

      FlxTween.tween(diff, {x: newX}, 0.2, {
        ease: FlxEase.circInOut,
        onComplete: function(_)
        {
          uiStateMachine.transition(Idle);
          diff.x = diffAreaX();
          diff.visible = false;
        }
      });
      break;
    }
    if (change != 0)
    {
      HapticUtil.vibrate(0, 0.01, 0.5, 0.1);
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
    }

    var previousVariation:String = currentVariation;
    var daSong:Null<FreeplaySongData> = currentCapsule.freeplayData;
    // 记下玩家当前指着的是哪首：难度一变，下面 `generateSongList()` 会按新难度重建歌单
    // （列表是按难度过滤的），重建后 `curSelected` 会被归零。收尾时用它把焦点挪回原歌。
    final keepSongId:String = daSong?.data.id ?? '';
    currentCapsule.selected = false;

    // Available variations for current character. We get this since bf is usually `default` variation, and `pico` is `pico`
    // but sometimes pico can be the default variation (weekend 1 songs), and bf can be `bf` variation (darnell)
    var characterVariations:Array<String> = daSong?.data.getVariationsByCharacter(currentCharacter) ?? Constants.DEFAULT_VARIATION_LIST;
    var difficultiesAvailable:Array<String> = SongRegistry.instance.listAllDifficulties(currentCharacterId) ?? Constants.DEFAULT_DIFFICULTY_LIST_FULL;
    // Gets all available difficulties for our character, via our available variations
    var songDifficulties:Array<String> = daSong?.data.listDifficulties(null, characterVariations) ?? Constants.DEFAULT_DIFFICULTY_LIST;

    // ---- 兼容：把当前难度收敛到「这首歌真的有的难度」----
    //
    // `currentDifficulty` 是**跨歌记住**的（存档里的 rememberedDifficulty），而 Psych 模组的
    // 每首歌各自带一份难度：某个周目可能只声明了 `easy`，或者只导出了一份 `-hard`。
    // 老逻辑只在「按了难度箭头」时才校验，选歌那一刻不校验 —— 于是从别的歌带着 `normal`
    // 过来，选一首只有 `easy` 的歌，界面上照样显示 normal，确认进歌后
    // `Song.getDifficulty()` 返回 null，`LoadingState` 直接抛
    // `Couldn't retrieve chart data for song "..." on difficulty "normal"`，整首进不去。
    //
    // 这里按 NF 那套 `Difficulty.getFilePath()` 的思路收敛：默认难度优先，其次这首歌的第一个
    // 难度。只在「换歌」(change == 0) 时收敛；玩家主动切难度时保持原来的「跳到最近有该难度的
    // 歌」行为，那是有意设计。
    if (change == 0 && daSong != null && songDifficulties.length > 0 && !songDifficulties.contains(currentDifficulty))
    {
      final fallback:String = songDifficulties.contains(Constants.DEFAULT_DIFFICULTY) ? Constants.DEFAULT_DIFFICULTY : songDifficulties[0];
      if (fallback != null && fallback.length > 0 && fallback != currentDifficulty)
      {
        trace('[FreeplayState] 歌曲 "${daSong.data.id}" 没有难度 "$currentDifficulty"，改用 "$fallback"（可用：${songDifficulties.join(", ")}）');
        currentDifficulty = fallback;
      }
    }

    var currentDifficultyIndex:Int = difficultiesAvailable.indexOf(currentDifficulty);
    var prevDifficultyIndex:Int = currentDifficultyIndex;

    if (currentDifficultyIndex == -1) currentDifficultyIndex = difficultiesAvailable.indexOf(Constants.DEFAULT_DIFFICULTY);

    currentDifficultyIndex += change;

    if (currentDifficultyIndex < 0) currentDifficultyIndex = Std.int(difficultiesAvailable.length - 1);
    if (currentDifficultyIndex >= difficultiesAvailable.length) currentDifficultyIndex = 0;
    // Update the current difficulty
    currentDifficulty = difficultiesAvailable[currentDifficultyIndex];
    // 最后再兜一次：上面按「全局难度表」取的索引有极小概率仍旧不是这首歌的（全局表是按角色
    // 汇总的，而这个角色的歌单里只有一首带某个难度时容易出现）。换歌（change == 0）时以
    // 这首歌自己的难度为准，绝不留一个它没有的难度进 LoadingState。
    if (change == 0 && daSong != null && songDifficulties.length > 0 && !songDifficulties.contains(currentDifficulty))
    {
      final safe:String = songDifficulties.contains(Constants.DEFAULT_DIFFICULTY) ? Constants.DEFAULT_DIFFICULTY : songDifficulties[0];
      if (safe != null && safe.length > 0) currentDifficulty = safe;
    }
    // For when we change the difficulty, but the song doesn't have that difficulty!
    if (change != 0 && daSong != null && !songDifficulties.contains(difficultiesAvailable[currentDifficultyIndex]))
    {
      // Switch to the closest song with that difficulty.
      curSelected = findClosestDiff(characterVariations, difficultiesAvailable[currentDifficultyIndex]);
      daSong = currentCapsule.freeplayData;
      rememberedSongId = daSong?.data.id;

      // Update the variation list for the new song.
      characterVariations = daSong?.data.getVariationsByCharacter(currentCharacter) ?? Constants.DEFAULT_VARIATION_LIST;
    }

    for (variation in characterVariations)
    {
      if (daSong?.data.hasDifficulty(currentDifficulty, variation) ?? false)
      {
        currentVariation = variation;
        rememberedVariation = variation;
        break;
      }
    }

    if (daSong != null)
    {
      var targetSong:Null<Song> = SongRegistry.instance.fetchEntry(daSong.data.id, {variation: currentVariation});
      if (targetSong == null)
      {
        FlxG.log.warn('WARN: could not find song with id (${daSong.data.id})');
        return;
      }

      var songScore:Null<SaveScoreData> = Save.instance.getSongScore(daSong.data.id, currentDifficulty, currentVariation);
      intendedScore = songScore?.score ?? 0;
      intendedCompletion = Math.max(0, Scoring.tallyCompletion(songScore?.tallies));
      rememberedDifficulty = currentDifficulty;
      if (!capsuleAnim) generateSongList(currentFilter, false, true, true);
      if (change != 0) currentCapsule.refreshDisplay(!prepForNewRank);
    }
    else
    {
      intendedScore = 0;
      intendedCompletion = 0.0;
      rememberedDifficulty = currentDifficulty;
      if (!capsuleAnim) generateSongList(currentFilter, false, true, true);
    }

    if (!Math.isFinite(intendedCompletion) || Math.isNaN(intendedCompletion))
    {
      intendedCompletion = 0;
    }

    // 换歌时把焦点挪回玩家刚才指着的那首（见 `keepSongId` 的说明）。
    // 只在 `change == 0` 时做：玩家主动切难度时列表过滤是**有意**把焦点带走的。
    if (change == 0 && keepSongId.length > 0)
    {
      final restoredIndex:Int = indexOfCapsule(keepSongId);
      if (restoredIndex >= 0 && restoredIndex != curSelected)
      {
        curSelected = restoredIndex;
        curSelectedTarget = restoredIndex;
      }
    }

    for (diffSprite in grpDifficulties.group.members)
    {
      if (diffSprite == null) continue;

      final isCurrentDiff:Bool = diffSprite.difficultyId == currentDifficulty;

      if (change == 0) diffSprite.visible = isCurrentDiff;

      if (!isCurrentDiff || change == 0) continue;

      diffSprite.x = (change > 0) ? diffAreaX() + 410 : diffAreaX() - 410;

      FlxTween.tween(diffSprite, {x: diffAreaX()}, 0.2, {
        ease: FlxEase.circInOut,
        onComplete: function(_)
        {
          #if FEATURE_TOUCH_CONTROLS
          FlxG.touches.flickManager.destroy();
          _flickEnded = true;
          #end
        }
      });

      diffSprite.offset.y += 5;
      diffSprite.alpha = 0.5;
      new FlxTimer().start(1 / 24, function(swag)
      {
        diffSprite.alpha = 1;
        diffSprite.updateHitbox();
        diffSprite.visible = true;
        enlargeDifficultyHitbox(diffSprite);
      });
    }

    // refreshDots(songDifficulties.length, currentDifficultyIndex, prevDifficultyIndex);
    refreshDots(5, currentDifficultyIndex, prevDifficultyIndex);

    if (change != 0 || force)
    {
      // Update the song capsules to reflect the new difficulty info.
      for (songCapsule in grpCapsules.members)
      {
        if (songCapsule == null || !songCapsule.alive) continue;

        if (songCapsule.freeplayData != null)
        {
          songCapsule.initData(songCapsule.freeplayData);
          songCapsule.checkClip();
        }
      }

      // Reset the song preview in case we changed variations (normal->erect etc)
      if (currentVariation != previousVariation) playCurSongPreview();
    }

    // Set the album graphic and play the animation if relevant.
    var newAlbumId:Null<String> = daSong?.data.getAlbumId(currentDifficulty, currentVariation);
    if (albumRoll.albumId != newAlbumId && (currentVariation != previousVariation || uiStateMachine.canInteract()) && !fromCharSelect)
    {
      albumRoll.albumId = newAlbumId;
      // 没有专辑数据时（如随机胶囊）隐藏专辑与星级。
      if (newAlbumId != null) albumRoll.skipIntro();
      syncAlbumVisibility();
    }

    // Set difficulty star count.
    albumRoll.setDifficultyStars(daSong?.data.getDifficulty(currentDifficulty, currentVariation)?.difficultyRating ?? 0);

    applySingleSelection(currentCapsule); // 同时保证其它 item 不会残留选中态
  }

  #if FEATURE_TOUCH_CONTROLS
  function handleDiffDragRelease(diff:FlxSprite):Void
  {
    if (SwipeUtil.flickLeft) handleDiffBoundaryChange(1);
    else if (SwipeUtil.flickRight) handleDiffBoundaryChange(-1);

    draggingDifficulty = false;
    _dragOffset = 0;
  }

  function handleDiffBoundaryChange(change:Int):Void
  {
    if (!uiStateMachine.canInteract()) return;
    dj?.onPlayerAction(); // dj?.resetAFKTimer();
    changeDiff(change);
    generateSongList(currentFilter, true, false);
    FlxG.touches.flickManager.destroy();
    _flickEnded = true;
    _dragOffset = 0;
    draggingDifficulty = false;
  }
  #end

  /**
   * Called when hitting ENTER to open the instrumental choice for random capsule
   */
  function capsuleOnOpenRandom(randomCapsule:SongMenuItem):Void
  {
    var availableSongCapsules:Array<SongMenuItem> = grpCapsules.members.filter(function(cap:SongMenuItem)
    {
      // Dead capsules are ones which were removed from the list when changing filters.
      return cap.alive && cap.freeplayData != null;
    });

    if (availableSongCapsules.length == 0)
    {
      trace('No songs available!');
      uiStateMachine.transition(Idle);

      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    uiStateMachine.transition(Exiting);
    var instrumentalChoices:Array<String> = ['default', 'random'];

    #if !mobile
    instSelectMenu = new CapsuleOptionsMenu(this, randomCapsule.targetPos.x + 175, randomCapsule.targetPos.y + 115, instrumentalChoices);
    instSelectMenu.cameras = [funnyCam];
    instSelectMenu.zIndex = 10000;
    add(instSelectMenu);

    instSelectMenu.onConfirm = function(instChoice:String)
    {
      capsuleOnConfirmRandom(availableSongCapsules, instChoice);
    }
    #else
    capsuleOnConfirmRandom(availableSongCapsules, instrumentalChoices[0]);
    #end
  }

  /**
   * Called when hitting ENTER on an instrumental choice for random capsule
   */
  function capsuleOnConfirmRandom(availableSongCapsules:Array<SongMenuItem>, instChoice:String):Void
  {
    cleanupInstSelectMenu();

    var targetSongCap:SongMenuItem = FlxG.random.getObject(availableSongCapsules);
    final targetIndex:Int = grpCapsules.members.indexOf(targetSongCap);

    // 抽签只在**活着且仍在列表里**的行上走（`playRandomRoulette()` 内部按 `liveIdx` 定位）。
    // 目标不满足时它会立刻回调 `onDone()`，而回调里 `curSelected = targetIndex` 会把选中
    // 打成一个死行/`-1`，后面 `changeSelection()` 就会拿空数据刷详情面板。宁可退回 Idle。
    if (targetIndex < 0 || !targetSongCap.alive)
    {
      FlxG.log.warn('WARN: random capsule is not in the live list (index=${targetIndex})');
      uiStateMachine.transition(Idle);
      return;
    }

    // 抽签期间锁输入：`Exiting` 状态下 `canInteract()` 为 false，方向键/确认都不会插进来。
    uiStateMachine.transition(Exiting);

    playRandomRoulette(targetIndex, function()
    {
      curSelected = targetIndex;
      curSelectedTarget = targetIndex;
      // Trigger an update. This will also fix the target variation.
      changeSelection();

      resolveRandomPick(targetSongCap, instChoice);
    });
  }

  /**
   * 随机抽签的滚动动画：从当前行出发滚一段、逐渐减速，最后停在 `targetIndex` 上。
   *
   * 定位推进用 ease-out（`1 - (1-t)^2.2`）、间隔同步变长（35ms → 170ms），所以前段是一片
   * 连成线的滚动、后段能看清一格一格慢下来 —— 这正是「抽奖机」的观感。
   *
   * 中途**只改 `curSelected` / `curSelectedTarget`（纯视觉位置）和两行的选中态**，不调
   * `changeSelection()`：那个函数要重算分数、刷详情面板、切预览音频，每格都调等于把整张
   * 歌单重绘十几遍。落定后由调用方调一次 `changeSelection()` 提交。
   */
  function playRandomRoulette(targetIndex:Int, onDone:Void->Void):Void
  {
    // 抽签必须在「活着的行」上走：`grpCapsules.members` 里可能还留着 `killMembers()` 之后
    // 没被复用的死成员（换筛选/搜索时），直接按下标取模会跳到看不见的行上。
    final liveIdx:Array<Int> = [];
    for (i in 0...grpCapsules.members.length)
    {
      final cap:Null<SongMenuItem> = grpCapsules.members[i];
      if (cap != null && cap.alive) liveIdx.push(i);
    }

    final count:Int = liveIdx.length;
    final targetPos:Int = liveIdx.indexOf(targetIndex);

    if (count <= 1 || targetPos < 0)
    {
      onDone();
      return;
    }

    var startPos:Int = liveIdx.indexOf(curSelected);
    if (startPos < 0) startPos = 0;

    final dir:Int = (targetPos >= startPos) ? 1 : -1;

    // 至少滚 `ROULETTE_MIN_TRAVEL` 格：抽中的就是隔壁那一首时，也得先「转起来」。
    // travel 每加一整圈仍然指回目标，只是多绕了几圈。
    var travel:Int = Std.int(Math.abs(targetPos - startPos));
    while (travel < ROULETTE_MIN_TRAVEL)
      travel += count;

    rouletteActive = true;

    var step:Int = 0;
    var prevRowIndex:Int = curSelected;
    var shownIndex:Int = curSelected;

    function tick():Void
    {
      // 界面可能在动画途中就被销毁（比如抽签时切出去），别对死掉的对象继续操作。
      if (!exists || !rouletteActive) return;

      step++;

      final t:Float = Math.min(1, step / ROULETTE_STEPS);
      final advanced:Int = Math.round(travel * (1 - Math.pow(1 - t, 2.2)));
      final pos:Int = ((startPos + dir * advanced) % count + count) % count;
      final idx:Int = liveIdx[pos];

      if (idx != shownIndex)
      {
        shownIndex = idx;

        curSelected = idx;
        curSelectedTarget = idx;
        pendingSelection = -1;
        selectionIdleTimer = 0;

        // 只改这两行的选中态：`changeSelection()` 那一整套（分数 / 面板 / 预览音频）
        // 在这里太重，而且每格都跑一遍等于把歌单重绘十几遍。
        final nowRow:Null<SongMenuItem> = grpCapsules.members[idx];
        if (nowRow != null) applySingleSelection(nowRow);
        prevRowIndex = idx;

        FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
      }

      if (step >= ROULETTE_STEPS)
      {
        rouletteActive = false;
        // 浮点位置也精确落到目标：否则最后半格还在缓动路上，`changeSelection()` 提交时
        // 列表会「再滑一下」才停稳。
        curSelected = targetIndex;
        curSelectedTarget = targetIndex;
        onDone();
        return;
      }

      final delay:Float = ROULETTE_STEP_FAST + (ROULETTE_STEP_SLOW - ROULETTE_STEP_FAST) * (t * t);
      new FlxTimer().start(delay, _ -> tick());
    }

    new FlxTimer().start(ROULETTE_STEP_FAST, _ -> tick());
  }

  /**
   * 抽签落定之后的收尾：把抽中的那首当成「手动选中」走完剩下的确认流程。
   */
  function resolveRandomPick(targetSongCap:SongMenuItem, instChoice:String):Void
  {
    var targetSongId:String = targetSongCap?.freeplayData?.data.id ?? 'unknown';
    var targetSongNullable:Null<Song> = SongRegistry.instance.fetchEntry(targetSongId);
    if (targetSongNullable == null)
    {
      FlxG.log.warn('WARN: could not find song with id (${targetSongId})');
      uiStateMachine.transition(Idle);
      return;
    }

    var targetSong:Song = targetSongNullable;
    var targetDifficultyId:String = currentDifficulty;
    var targetVariation:Null<String> = currentVariation;

    var targetDifficulty:Null<SongDifficulty> = targetSong.getDifficulty(targetDifficultyId, targetVariation);
    if (targetDifficulty == null)
    {
      FlxG.log.warn('WARN: could not find difficulty with id (${targetDifficultyId})');
      uiStateMachine.transition(Idle);

      return;
    }

    if (instChoice == 'random')
    {
      var baseInstrumentalId:String = targetSong.getBaseInstrumentalId(targetDifficultyId, targetDifficulty?.variation ?? Constants.DEFAULT_VARIATION) ?? '';
      var altInstrumentalIds:Array<String> = targetSong.listAltInstrumentalIds(targetDifficultyId,
        targetDifficulty?.variation ?? Constants.DEFAULT_VARIATION) ?? [];

      // Choose a random instrumental
      var instrumentalIds:Array<String> = [baseInstrumentalId].concat(altInstrumentalIds);
      var targetInstrumentalId:String = FlxG.random.getObject(instrumentalIds);
      // Hit Confirm on that song with random instrumental
      capsuleOnConfirmDefault(targetSongCap, targetInstrumentalId);
    }
    else
    {
      // Hit Confirm on that song with default instrumental
      capsuleOnConfirmDefault(targetSongCap);
    }
  }

  /**
   * Called when hitting ENTER to open the instrumental list.
   */
  function capsuleOnOpenDefault(cap:SongMenuItem):Void
  {
    var targetDifficultyId:String = currentDifficulty;
    var targetVariation:Null<String> = currentVariation;
    var targetSongId:String = cap?.freeplayData?.data.id ?? 'unknown';
    var targetSongNullable:Null<Song> = SongRegistry.instance.fetchEntry(targetSongId, {variation: targetVariation});
    if (targetSongNullable == null)
    {
      FlxG.log.warn('WARN: could not find song with id (${targetSongId})');
      uiStateMachine.transition(Idle);
      return;
    }
    var targetSong:Song = targetSongNullable;
    var targetLevelId:Null<String> = cap?.freeplayData?.levelId;
    PlayStatePlaylist.campaignId = targetLevelId ?? null;

    // 兼容：同样把难度/变体收敛到这首歌真有的那一组（见 `resolveDifficultyId`）。
    targetDifficultyId = resolveDifficultyId(targetSong, targetDifficultyId, targetVariation);
    targetVariation = resolveVariation(targetSong, targetDifficultyId, targetVariation);

    var targetDifficulty:Null<SongDifficulty> = targetSong.getDifficulty(targetDifficultyId, targetVariation);
    if (targetDifficulty == null)
    {
      FlxG.log.warn('WARN: could not find difficulty with id (${targetDifficultyId})');
      uiStateMachine.transition(Idle);
      return;
    }

    trace('target difficulty: ${targetDifficultyId}');
    trace('target variation: ${targetDifficulty?.variation ?? Constants.DEFAULT_VARIATION}');

    var baseInstrumentalId:String = targetSong.getBaseInstrumentalId(targetDifficultyId, targetDifficulty?.variation ?? Constants.DEFAULT_VARIATION) ?? '';
    var altInstrumentalIds:Array<String> = targetSong.listAltInstrumentalIds(targetDifficultyId,
      targetDifficulty?.variation ?? Constants.DEFAULT_VARIATION) ?? [];

    #if !mobile
    if (altInstrumentalIds.length > 0)
    {
      var instrumentalIds = [baseInstrumentalId].concat(altInstrumentalIds);
      openInstrumentalList(cap, instrumentalIds);

      return;
    }
    #end

    capsuleOnConfirmDefault(cap);
  }

  function openInstrumentalList(cap:SongMenuItem, instrumentalIds:Array<String>):Void
  {
    uiStateMachine.transition(Interacting);

    instSelectMenu = new CapsuleOptionsMenu(this, cap.targetPos.x + 175, cap.targetPos.y + 115, instrumentalIds);
    instSelectMenu.cameras = [funnyCam];
    instSelectMenu.zIndex = 10000;
    add(instSelectMenu);

    instSelectMenu.onConfirm = function(targetInstId:String)
    {
      capsuleOnConfirmDefault(cap, targetInstId);
    };
  }

  var instSelectMenu:Null<CapsuleOptionsMenu> = null;

  public function cleanupInstSelectMenu():Void
  {
    uiStateMachine.transition(Idle);

    if (instSelectMenu != null)
    {
      remove(instSelectMenu);
      instSelectMenu = null;
    }
  }

  /**
   * Called when hitting ENTER to play the song.
   */
  function capsuleOnConfirmDefault(cap:SongMenuItem, ?targetInstId:String, fromReplay:Bool = false):Void
  {
    // 正常进歌时清掉回放标记；从回放列表点进来（fromReplay = true）则保留。
    if (!fromReplay)
    {
      PlayState.replayMode = false;
      Replay.preparedPath = null;
    }

    #if sys
    // 联机时**只有房主能定歌**：客端若在这里自己开一首，房主那边也在开自己选的，
    // 于是两人各进一首不一样的歌（这正是「双方歌曲不一致」的另一种来源）。
    // 客端留在选歌界面，等房主确认后由 `song` 消息带进 `NetWaitState`。
    if (funkin.net.NetSession.connected && !funkin.net.NetSession.isHost)
    {
      FlxG.log.warn('[NET] 联机中由房主选歌：等房主确认后会自动进入。');
      FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.5);
      return;
    }
    #end

    uiStateMachine.transition(Exiting);

    dispatchEvent(new CapsuleScriptEvent(SONG_SELECTED, currentCapsule, currentDifficulty, currentVariation));

    PlayStatePlaylist.isStoryMode = false;

    var targetVariation:Null<String> = currentVariation;
    var targetSongId:String = cap?.freeplayData?.data.id ?? 'unknown';
    var targetSongNullable:Null<Song> = SongRegistry.instance.fetchEntry(targetSongId, {variation: targetVariation});
    if (targetSongNullable == null)
    {
      FlxG.log.warn('WARN: could not find song with id (${targetSongId})');
      uiStateMachine.transition(Idle);
      return;
    }
    var targetSong:Song = targetSongNullable;
    var targetLevelId:Null<String> = cap?.freeplayData?.levelId;

    PlayStatePlaylist.campaignId = targetLevelId ?? null;

    // 兼容：进歌前把难度/变体收敛到这首歌真的有的那一组（见 `resolveDifficultyId`）。
    // 不做这一步，「只有 easy 的歌」在 currentDifficulty 为 normal 时会被
    // LoadingState 抛 `Couldn't retrieve chart data`，整首进不去。
    final resolvedDifficulty:String = resolveDifficultyId(targetSong, currentDifficulty, currentVariation);
    final resolvedVariation:String = resolveVariation(targetSong, resolvedDifficulty, currentVariation);

    var targetDifficulty:Null<SongDifficulty> = targetSong.getDifficulty(resolvedDifficulty, resolvedVariation);
    if (targetDifficulty == null)
    {
      FlxG.log.warn('WARN: could not find difficulty with id (${currentDifficulty})');
      uiStateMachine.transition(Idle);
      return;
    }

    if (resolvedDifficulty != currentDifficulty || resolvedVariation != currentVariation)
    {
      trace('[FreeplayState] 进歌难度收敛：$currentDifficulty@$currentVariation → $resolvedDifficulty@$resolvedVariation');
      currentDifficulty = resolvedDifficulty;
      currentVariation = resolvedVariation;
      rememberedDifficulty = resolvedDifficulty;
      rememberedVariation = resolvedVariation;
    }

    if (targetInstId == null)
    {
      var baseInstrumentalId:String = targetSong?.getBaseInstrumentalId(currentDifficulty, targetDifficulty.variation ?? Constants.DEFAULT_VARIATION) ?? '';
      targetInstId = baseInstrumentalId;
    }

    // Visual and audio effects.
    FunkinSound.playOnce(Paths.sound('confirmMenu'));
    dj?.onConfirm();

    currentCapsule.forcePosition();
    currentCapsule.confirm();

    backingCard?.confirm();
    fadeDots(false);

    // Start vibration after half of second.
    if (HapticUtil.hapticsAvailable)
    {
      new FlxTimer().start(0.5, function(tmr)
      {
        switch (currentCharacterId)
        {
          // Toggles the bool that allows vibration on update.
          case "pico":
            allowPicoBulletsVibration = true;
            new FlxTimer().start(0.5, function(tmr)
            {
              allowPicoBulletsVibration = false;
            });

          // A single vibration.
          default:
            HapticUtil.vibrate(Constants.DEFAULT_VIBRATION_PERIOD, Constants.DEFAULT_VIBRATION_DURATION * 5, (Constants.MAX_VIBRATION_AMPLITUDE / 3) * 2.5);
        }
      });
    }

    // 过场：其余行滑出、详情面板淡出，选中的那行留在原地当「主角」。
    // 放在所有早退（歌找不到 / 难度找不到）之后 —— 那些分支根本没打算离开这一屏。
    playLaunchOutro();

    new FlxTimer().start(styleData?.getStartDelay(), function(tmr:FlxTimer)
    {
      FunkinSound.emptyPartialQueue();

      #if FEATURE_TOUCH_CONTROLS
      if (backButton != null)
      {
        backTransitioning = true;
        FlxTween.tween(backButton, {alpha: 0}, 0.2, {ease: FlxEase.quadOut});
      }
      #end
      // `funnyCam` is the dedicated Freeplay camera, but if Freeplay was reconfigured to
      // render on the main-menu camera (e.g. a source-nf style setup) `funnyCam` may be
      // absent. Guard against a null deref here — an hxcpp null access on this path is a
      // silent native crash with no Haxe stack. Fall back to the default camera.
      final transitionCamera:FlxCamera = (funnyCam != null) ? funnyCam : FlxG.camera;
      transitionCamera.fade(FlxColor.BLACK, 0.2, false, function()
      {
        Paths.setCurrentLevel(cap?.freeplayData?.levelId);

        #if sys
        // ── 联机大厅里进来选歌：只「预选」，然后回大厅 ──
        // `stageSong()` 只广播 `pick`（双方显示待选歌），**不**重起开局计时：
        // 大厅里还要等对方 ready / 聊天，那段等待不能算进开局预算。
        // 真正开局由大厅里房主按 ENTER 的 `beginSong()` 重新起头。
        if (funkin.net.NetSession.connected && funkin.net.NetSession.lobbyPick)
        {
          funkin.net.NetSession.stageSong(targetSong, currentDifficulty, currentVariation, targetInstId);
          funkin.net.NetSession.lobbyPick = false;
          FlxG.switchState(() -> new funkin.ui.net.LanRoomState());
          return;
        }

        // ── 联机：房主定歌 ──
        // 这里传出去的难度/变体/instrumental 都是上面 resolve 过的值（不是下拉框里的旧值）。
        // 客端照单全收 + 核对谱面指纹，任一处对不上就在等候界面拦下来，绝不「各自退一档」。
        if (funkin.net.NetSession.connected && funkin.net.NetSession.isHost)
        {
          funkin.net.NetSession.beginSong(targetSong, currentDifficulty, currentVariation, targetInstId);
          // 房主直接从自由游玩开局时，对方可能还停在大厅里（没 ready）：
          // 不带这一发 `start`，客端只会收到 `song` 却永远等不到开始。
          funkin.net.NetSession.sendStart(true);
          FlxG.switchState(() -> new funkin.ui.net.NetWaitState());
          return;
        }
        #end

        // 单曲设置：练习/自动游玩/播放倍率等随选歌一起带进 PlayState。
        final settingsKey:String = Preferences.songScrollSpeedKey(targetSong?.id, currentVariation);
        final replayPlay:Bool = fromReplay || Replay.preparedPath != null;
        var songPractice:Bool = !replayPlay && Preferences.getSongPractice(settingsKey);
        var songBotplay:Bool = Preferences.getSongBotplay(settingsKey);
        var songMirrored:Bool = false;
        #if FEATURE_DEBUG_FUNCTIONS
        if (FlxG.keys.pressed.SHIFT) songBotplay = true;
        if (FlxG.keys.pressed.CONTROL) songMirrored = true;
        #end
        if (replayPlay)
        {
          songPractice = false;
          songBotplay = false;
          songMirrored = false;
        }

        // 这一跳是进歌：保留运行时（Psych/Codename 源码）已预取的谱面文本给 enterSong 消费。
        runtimeLeaveForSong = true;

        LoadingState.loadPlayState({
          targetSong: targetSong,
          targetDifficulty: currentDifficulty,
          targetVariation: currentVariation,
          targetInstrumental: targetInstId,
          practiceMode: songPractice,
          minimalMode: false,
          playbackRate: Preferences.getSongPlaybackRate(settingsKey),
          botPlayMode: songBotplay,
          mirrored: songMirrored
        }, true);
      });
    });
  }

  /**
   * 「确认选歌 → 进歌」之间的过场。
   *
   * 以前按确认之后画面上什么都不动，只有 `startDelay`（默认 1 秒）之后那 0.2 秒黑场，
   * 读起来像「界面被直接掐掉」。现在这一秒被用起来：
   *
   * - 选中的那一行留在原地（`forcePosition()` 刚把它对齐），只播它自己的确认动画；
   * - 其余行按「离选中行多远」错峰从右侧 `quartIn` 抽出去 —— 和 `goBack()` 的退场同一套
   *   语汇，但更快更短，表示「不是返回，是出发」；
   * - 左侧详情面板向左淡出，顶部「你知道吗」一起隐掉。
   *
   * 时长控制在 0.36 秒以内，远短于 `startDelay`，不会和后面的黑场 / `LoadingState` 抢画面。
   * 只动 `x` 与 `alpha`，不碰 `targetPos` / `scroll`：就算被中途打断，也只是位置偏一点。
   */
  function playLaunchOutro():Void
  {
    if (grpCapsules != null)
    {
      for (i in 0...grpCapsules.members.length)
      {
        final caps:Null<SongMenuItem> = grpCapsules.members[i];
        if (caps == null) continue;
        if (caps == currentCapsule) continue;

        final step:Int = Std.int(Math.min(Math.abs(i - curSelected), 6));

        // 先把位置控制权收回来：入场分支 / 平滑跟随每帧都在写 x，不掐掉补间会被顶回去。
        caps.cancelEnter();
        caps.layoutSuspended = true;

        FlxTween.cancelTweensOf(caps);
        FlxTween.tween(caps, {x: FlxG.width + 260}, 0.3, {
          ease: FlxEase.quartIn,
          startDelay: step * 0.02
        });
      }
    }

    final panel:Null<FreeplayDetailPanel> = detailPanel;
    if (panel != null)
    {
      FlxTween.cancelTweensOf(panel);
      FlxTween.tween(panel, {alpha: 0, x: panel.x - 36}, 0.3, {ease: FlxEase.quadIn});
    }

    final quote:Null<DailyQuoteBar> = quoteBar;
    if (quote != null && quote.visible)
    {
      FlxTween.cancelTweensOf(quote);
      FlxTween.tween(quote, {alpha: 0}, 0.22, {ease: FlxEase.quadIn});
    }
  }

  function refreshCapsuleDisplays():Void
  {
    grpCapsules.forEachAlive((cap:SongMenuItem) ->
    {
      cap.refreshDisplay();
    });
  }

  /**
   * 把「上次待过的歌 / 难度 / 变体」还原成当前选中项。
   *
   * `curSelected` 是 **`grpCapsules` 的下标**，不是歌单下标：`members[0]` 是「随机」胶囊，
   * 歌单第 s 首在 `members[s + 1]`（见 `generateSongList()` 里的 `initData(tempSong, styleData, i + 1)`，
   * 以及 `curSelected = 1` 表示「第一首」的那几处）。
   *
   * 这里以前直接写 `currentFilteredSongs.findIndex(...)` 的 **0 基**结果，于是每次进 Freeplay
   * 都整体错一行：选中高亮落在刚打完那首的上面一行，而 `rankAnimStart()` 用的
   * `currentCapsule` 也跟着错 —— 表现就是「从结算返回时评级演出跟错行」。
   *
   * 现在直接按歌 id 在胶囊里找下标，还能顺带免疫「过滤列表里的 null 项被跳过、
   * 导致 `members` 下标和歌单下标对不齐」的情况。
   */
  function rememberSelection():Void
  {
    if (rememberedSongId != null)
    {
      var found:Int = -1;

      for (index in 0...grpCapsules.members.length)
      {
        final capsule:Null<SongMenuItem> = grpCapsules.members[index];
        if (capsule == null || capsule.freeplayData == null) continue;

        if (capsule.freeplayData.data.id == rememberedSongId)
        {
          found = index;
          break;
        }
      }

      curSelected = (found < 0) ? 0 : found;
    }

    if (rememberedDifficulty != null)
    {
      currentDifficulty = rememberedDifficulty;
    }

    if (rememberedVariation != null)
    {
      currentVariation = rememberedVariation;
    }
  }

  /**
   * 按歌曲 id 找胶囊在 `grpCapsules` 里的下标，没有就返回 -1。
   *
   * 歌单会因为难度过滤而重建，重建后下标会变，所以只能用 id 反查。
   */
  function indexOfCapsule(songId:String):Int
  {
    if (songId == null || songId.length == 0) return -1;

    for (i in 0...grpCapsules.members.length)
    {
      final capsule:Null<SongMenuItem> = grpCapsules.members[i];
      if (capsule == null) continue;
      if (capsule.freeplayData?.data.id == songId) return i;
    }

    return -1;
  }

  /**
   * 把难度收敛到**这首歌真的有的**那一个（NF `Difficulty.getFilePath()` 的思路）。
   *
   * Psych / Codename 模组的难度是「每首歌一份谱面」，而 `currentDifficulty` 是**跨歌记住**的
   * （存档里的 `rememberedDifficulty`）。所以从别的歌带着 `normal` 过来、选一首只导出了
   * `easy` 的歌，`getDifficulty()` 就是 `null` —— 老代码因此进不了歌，日志里是
   * `Couldn't retrieve chart data for song "..." on difficulty "normal"`。
   *
   * 退让顺序：想要的难度 → 默认难度 → 这首歌的第一个难度。都没有就原样返回，
   * 让调用方照旧报错（那说明谱面本身是坏的，报错才有意义）。
   */
  function resolveDifficultyId(song:Null<Song>, wantedDifficulty:String, variation:String):String
  {
    if (song == null) return wantedDifficulty;
    if (song.getDifficulty(wantedDifficulty, variation) != null) return wantedDifficulty;

    // 不限定 variation 再找一遍：谱面有时只挂在 default 变体下。
    final available:Array<String> = song.listDifficulties(null, song.variations);
    if (available.contains(Constants.DEFAULT_DIFFICULTY)) return Constants.DEFAULT_DIFFICULTY;
    if (available.length > 0) return available[0];

    return wantedDifficulty;
  }

  /**
   * 把变体收敛到这首歌真的有的那一个；想要的就是有效的就原样返回。
   */
  function resolveVariation(song:Null<Song>, difficultyId:String, wantedVariation:String):String
  {
    if (song == null) return wantedVariation;
    if (song.getDifficulty(difficultyId, wantedVariation) != null) return wantedVariation;

    for (candidate in song.variations)
    {
      if (song.getDifficulty(difficultyId, candidate) != null) return candidate;
    }

    return wantedVariation;
  }

  /**
   * 歌单的平滑滚动（每帧调用）。
   *
   * 和设置页 `FlatScroll` 是同一套思路：**逻辑位置**（整数 `curSelected`）负责选中状态、
   * 谱面、预览音频；**渲染位置**（浮点 `curSelectedFloat`）只负责把胶囊摆在哪。两者之间用
   * 指数缓动连接，于是：
   *
   * - 滚轮/方向键一按，卡片是「滑过去」而不是「瞬移」；
   * - 帧率无关（`1 - exp(-elapsed * rate)`），60/120Hz 手感一致；
   * - 静止时严格落在整数槽上，不会因为浮点误差永远微微抖。
   *
   * 触摸拖动/惯性期间完全交给 `handleTouchSelectionScroll()`，这里直接跳过 —— 否则缓动会和
   * 手指抢同一个变量，表现为「拖不动 / 回弹」。
   */
  function updateSelectionScroll(elapsed:Float):Void
  {
    // 滚动途中目标是「待提交的那一行」，不是已提交的 `curSelected` —— 否则卡片会被
    // 每帧拽回起点，看着像滚不动。
    curSelectedTarget = (pendingSelection >= 0) ? pendingSelection : curSelected;

    if (!selectionSnapped)
    {
      selectionSnapped = true;
      curSelectedFloat = curSelectedTarget;
      if (NOVA_LAYOUT) centerRowFor(Std.int(curSelectedTarget), true);
      layoutCapsulesForScroll();
      // 首帧直接拍到位时镜头也必须一起归位，否则会看到「镜头从上一首滑过来」。
      resetCameraFollow();
      return;
    }

    // 抽签动画期间选中索引一直在跳：让自由滚动列表跟着目标行居中，
    // 抽奖机才有「卡片滚过去」的观感。
    if (NOVA_LAYOUT && rouletteActive)
    {
      centerRowFor(Std.int(curSelectedTarget), false);
    }

    final distance:Float = curSelectedTarget - curSelectedFloat;

    if (Math.abs(distance) < 0.0015)
    {
      if (curSelectedFloat != curSelectedTarget)
      {
        curSelectedFloat = curSelectedTarget;
        layoutCapsulesForScroll();
      }
      return;
    }

    // 非线性滚动：距离越远推进越快（缓出），接近目标准确收敛，不会「一格一格匀速挪」。
    final rate:Float = SELECT_SCROLL_RATE * (0.55 + Math.min(1.25, Math.abs(distance)) * 0.85);
    curSelectedFloat += distance * (1 - Math.exp(-elapsed * rate));

    if (Math.abs(curSelectedTarget - curSelectedFloat) < 0.002) curSelectedFloat = curSelectedTarget;

    layoutCapsulesForScroll();
  }

  /**
   * 相机该停在哪个 `scroll.y`（真·相机跟随的目标位置）。
   *
   * 胶囊现在用**绝对世界坐标** `intendedY(slot)`，选中胶囊是 `slot = curSelectedFloat + 1`。
   * 我们希望它落在屏幕上的 `intendedY(1)`（和改成真跟随之前完全相同的那一行），于是
   * `scroll.y = intendedY(curSelectedFloat + 1) - intendedY(1) = curSelectedFloat * rowStep`。
   *
   * `rowStep` 从胶囊实例算（`intendedY(1) - intendedY(0)`），ROW_MODE 下就是
   * `ROW_HEIGHT + ROW_GAP`；换布局不用改这里。**不做钳位** —— 旧版钳在 34px，翻两首之后
   * 镜头就再也不动，那正是「完全不跟随」的根因。
   */
  function cameraScrollTarget():Float
  {
    // SongRect-style layout: rows move in screen space around the selected row.
    // The list camera must stay fixed; applying camera scroll as well would double the movement.
    return 0;
  }

  /**
   * 行列表顶部的淡出遮罩。
   *
   * 行卡片是跟着相机往上滚的，滚到页头（来源分页 / 搜索框 / 「共 N 首」）底下时，
   * 两边一起画就变成「曲名压着搜索框」。这里在行列表那一列上压一条由实到虚的黑幕：
   * 行滚到上面就是滑进阴影里，控件照旧干净。
   *
   * 只盖住列表列（从行卡片左缘再往左 26px 起），左侧详情弹窗不受影响。
   */
  function createListFade():Void
  {
    if (listFade != null || !NOVA_LAYOUT || grpCapsules == null) return;

    final fadeH:Int = 250;
    final startX:Float = SongMenuItem.rowLeftX() - 26;
    final barH:Float = fadeH / 40;
    final w:Int = Std.int(FlxG.width - startX) + 8;

    listFade = new FlxGroup();
    for (i in 0...40)
    {
      final t:Float = i / 39.0;
      final bar = new FlxSprite(startX, barH * i);
      bar.makeGraphic(w, Std.int(barH) + 2, 0xFF07070C);
      // 前 40% 保持接近全黑（页头控件那一带），剩下的再一路虚到全透明：
      // 行在上面被彻底盖住，到列表首行的位置刚好淡干净。
      final fadeT:Float = Math.min(1, Math.max(0, (1 - t) / 0.6));
      bar.alpha = 0.96 * Math.pow(fadeT, 1.3);
      bar.scrollFactor.set(0, 0);
      bar.active = false;
      listFade.add(bar);
    }
    add(listFade);

    // ⚠ 遮罩必须先于行卡片绘制，否则会把整列行盖住。
    //
    // 行卡片挂在 `funnyCam` 上，而这批条子是 `create()` 里后加的 —— 不显式指定就会落到
    // `FlxG.camera`（主菜单那台）。两条绘制通道谁先谁后完全不由 `members` 顺序决定：
    // 一旦条子画在行后面，就等于在列表列上糊了一条最高 96% 不透明的黑带，
    // 表现正是「一条行都看不到，只剩顶部一条暗带」。
    listFade.cameras = [funnyCam];
    for (bar in listFade.members)
    {
      if (bar != null) bar.cameras = [funnyCam];
    }
  }

  /**
   * 镜头跟随胶囊：`funnyCam.scroll.y` 指数逼近 {@link cameraScrollTarget}。
   *
   * 列表本身不再改胶囊的 y 去「假装滚动」，而是由相机在固定的世界里穿行。选中索引已经
   * 经过一次平滑，因此相机使用更高的跟随速率，避免二次缓动叠加成拖沓感。
   * 横向恒为 0 —— 列表是竖着排的，横向大位移只会让整屏抖。
   */
  function updateCameraFollow(elapsed:Float):Void
  {
    // SongRect-style scrolling is performed by updating each row's y position.
    // Do not also scroll the camera, otherwise rows move twice and drift away.
    if (funnyCam != null && funnyCam.scroll.y != 0) funnyCam.scroll.set(0, 0);
  }

  /**
   * 把镜头直接拍到当前选中位置（不做缓动）。
   *
   * 进界面首帧对齐、退出去角色选择、退场回主菜单时都要调：否则新界面会先看到
   * 镜头从 0 一路滑到目标，或者从上一首的位置滑回来。
   */
  function resetCameraFollow():Void
  {
    if (funnyCam != null) funnyCam.scroll.set(0, 0);
    lastCullScrollY = 0;
    // 新歌单/换难度/首次进入：把自由滚动列表对齐到当前选中行，避免沿用旧歌单的滚动位置。
    if (NOVA_LAYOUT)
    {
      centerRowFor(curSelected, true);
    }
    layoutCapsulesForScroll();
    cullOffscreenCapsules();
  }

  // ------------------------------------------------------------------
  // 自由滚动列表（仿 source-nf 的 MouseMove：列表没有固定选中槽位）
  // ------------------------------------------------------------------

  /** 扁平控件飞入接棒：把行列表直接钉到与 `FlatFlyIn` 相同的钳位后坐标，并跳过首帧二次居中。 */
  function finalizeFlatHandoffList():Void
  {
    if (grpCapsules == null) return;
    selectionSnapped = true;
    curSelectedTarget = curSelected;
    curSelectedFloat = curSelected;

    if (NOVA_LAYOUT)
    {
      if (!listScrollInitialized) centerRowFor(curSelected, true);
      final sb = listScrollBounds();
      listScrollTargetY = Math.max(sb.min, Math.min(sb.max, listScrollTargetY));
      listScrollY = listScrollTargetY;
      listScrollVelocity = 0;
      listScrollInitialized = true;
      flatHandoffScrollHold = 3;
      layoutCapsulesForScroll();
    }

    for (capsule in grpCapsules.members)
    {
      if (capsule != null) capsule.forcePosition();
    }
    cullOffscreenCapsules();
  }

  /** 列表可滚动区域的首行顶部上限 / 末行底部下限。 */
  function listScrollBounds():{min:Float, max:Float}
  {
    final rowStep:Float = capsuleRowStep();
    final count:Int = (grpCapsules != null) ? grpCapsules.members.length : 0;
    if (count <= 0 || rowStep <= 0) return {min: 0, max: 0};

    final viewTop:Float = 92;
    final viewBottom:Float = FlxG.height - FreeplayBottomBar.RESERVED_HEIGHT - 6;
    final maxScroll:Float = viewTop;
    final minScroll:Float = viewBottom - SongMenuItem.ROW_HEIGHT - (count - 1) * rowStep;

    if (minScroll > maxScroll)
    {
      final mid:Float = (minScroll + maxScroll) * 0.5;
      return {min: mid, max: mid};
    }
    return {min: minScroll, max: maxScroll};
  }

  /** 把 `grpCapsules` 中的第 `memberIndex` 行移到屏幕垂直中心的目标滚动值。 */
  function centerRowFor(memberIndex:Int, snap:Bool):Void
  {
    if (!NOVA_LAYOUT || grpCapsules == null) return;

    final rowStep:Float = capsuleRowStep();
    if (rowStep <= 0) return;

    final centerY:Float = (FlxG.height - SongMenuItem.ROW_HEIGHT) * 0.5;
    listScrollTargetY = centerY - memberIndex * rowStep;
    listScrollVelocity = 0;

    if (snap)
    {
      listScrollY = listScrollTargetY;
      listScrollInitialized = true;
    }
  }

  /**
   * 自由滚动列表每帧推进（由 `update()` 调，不依赖是否可交互，进场/子状态里也能平滑收敛）。
   * 轮子/拖动只改滚动位移，不改 `curSelected`；选中态跟着被点中的那一行，
   * 不再强制把选中行钉在屏幕中央的固定槽位。
   */
  function updateListScroll(elapsed:Float):Void
  {
    if (!NOVA_LAYOUT || grpCapsules == null || grpCapsules.members.length == 0) return;
    if (flatHandoffScrollHold > 0)
    {
      flatHandoffScrollHold--;
      return;
    }

    final rowStep:Float = capsuleRowStep();
    if (rowStep <= 0) return;

    if (!listScrollInitialized)
    {
      centerRowFor(curSelected, true);
    }

    handleListFreeScroll(elapsed);

    final bounds = listScrollBounds();

    // 惯性（松手后继续滑，指数衰减）。
    if (!listDragging && Math.abs(listScrollVelocity) > 1)
    {
      listScrollTargetY += listScrollVelocity * elapsed;
      listScrollVelocity *= Math.exp(-elapsed * 6.5);
      if (Math.abs(listScrollVelocity) < 6) listScrollVelocity = 0;
    }

    // 越界时非线性回弹（不硬夹死，保留 source-nf 的弹性手感）。
    if (listScrollTargetY < bounds.min)
    {
      final over:Float = bounds.min - listScrollTargetY;
      listScrollTargetY = bounds.min - over * Math.exp(-elapsed * 16);
      if (over < 0.4) listScrollTargetY = bounds.min;
      listScrollVelocity *= 0.55;
    }
    else if (listScrollTargetY > bounds.max)
    {
      final over:Float = listScrollTargetY - bounds.max;
      listScrollTargetY = bounds.max + over * Math.exp(-elapsed * 16);
      if (over < 0.4) listScrollTargetY = bounds.max;
      listScrollVelocity *= 0.55;
    }

    // 非线性缓出：距离越远追得越快，近了精确落位。
    final distance:Float = listScrollTargetY - listScrollY;
    if (Math.abs(distance) > 0.01)
    {
      final rate:Float = 18 * (0.55 + Math.min(1.6, Math.abs(distance) / (rowStep * 3)) * 0.9);
      listScrollY += distance * (1 - Math.exp(-elapsed * rate));
      if (Math.abs(listScrollTargetY - listScrollY) < 0.05) listScrollY = listScrollTargetY;
    }
    else if (listScrollY != listScrollTargetY)
    {
      listScrollY = listScrollTargetY;
    }

    layoutCapsulesForScroll();
  }

  /**
   * 鼠标滚轮 / 按住拖动 / 惯性（对应 source-nf 的 `MouseMove`）。
   * 只在右侧列表区域生效：x ∈ [60% 屏宽, 屏宽]，y 避开顶部搜索区和底部功能条。
   */
  function handleListFreeScroll(elapsed:Float):Void
  {
    final mouse = FlxG.mouse;
    final canScroll:Bool = uiStateMachine.canInteract() && subState == null && !searchBar.isOpen && !rouletteActive;

    if (!canScroll)
    {
      listDragPending = false;
      listDragging = false;
      listSuppressClick = false;
      return;
    }

    final inListArea:Bool = mouse.x >= FlxG.width * 0.6 && mouse.y >= 84 && mouse.y <= FlxG.height - FreeplayBottomBar.RESERVED_HEIGHT;

    if (mouse.justPressed && inListArea)
    {
      listDragPending = true;
      listDragging = false;
      listDragStartY = mouse.y;
      listDragLastY = mouse.y;
      listDragStartTick = FlxG.game.ticks;
      listDragDistance = 0;
      listDragVelocity = 0;
      listSuppressClick = false;
    }

    if (listDragPending && mouse.pressed)
    {
      final held:Float = FlxG.game.ticks - listDragStartTick;
      final moved:Float = Math.abs(mouse.y - listDragStartY);
      if (held >= 90 || moved >= 10)
      {
        listDragPending = false;
        listDragging = true;
        listDragLastY = mouse.y;
        listDragDistance = moved;
        listDragVelocity = 0;
        listScrollVelocity = 0;
      }
    }

    // 滚轮：只滚列表，不换选中行（这就是「没有固定选中区域」的核心）。
    if (mouse.wheel != 0 && inListArea)
    {
      listScrollTargetY += mouse.wheel * 120;
      listScrollVelocity *= 0.35;
      listSuppressClick = false;
    }

    if (listDragging)
    {
      if (mouse.pressed)
      {
        final delta:Float = mouse.y - listDragLastY;
        listDragLastY = mouse.y;

        if (delta != 0)
        {
          listScrollTargetY += delta;
          // 直接跟手一部分，剩下的交给缓动，拖动不会「粘手」也不会硬跳。
          listScrollY += delta * 0.72;
          listDragDistance += Math.abs(delta);
          final frameVel:Float = delta / Math.max(elapsed, 0.001);
          listDragVelocity = listDragVelocity * 0.55 + frameVel * 0.45;
          if (listDragDistance > 8) listSuppressClick = true;
        }
      }
      else
      {
        listDragging = false;
        listScrollVelocity = Math.max(-2400, Math.min(2400, listDragVelocity * 0.72));
      }
    }

    if (mouse.justReleased)
    {
      listDragPending = false;
      if (listDragging)
      {
        listDragging = false;
        listScrollVelocity = Math.max(-2400, Math.min(2400, listDragVelocity * 0.72));
      }
    }
  }

  /**
   * 一首歌都枚举不出来时的空状态。
   *
   * 内容层（周 / 曲目 / 角色 / 舞台 / 视频）现在都在 `mods/basegame` 里，所以「装了引擎但没装
   * 内容包」是一个**合法状态**：主菜单、设置、模组菜单都还能用，只是没有歌。这里把那句话说在
   * 屏幕上，而不是留一个空列表让人以为游戏坏了。
   */
  function createEmptyHint():Void
  {
    if (emptyHint != null) return;

    emptyHint = new FlxText(0, 0, FlxG.width, '');
    emptyHint.setFormat(Paths.uiFont(), 20, 0xFFE8EEF9, 'center');
    emptyHint.text = funkin.modding.BaseGameHandler.explainMissing() + '\n\n（主菜单 / 设置 / 模组菜单仍然可以正常使用）';
    emptyHint.alignment = 'center';
    emptyHint.scrollFactor.set(0, 0);
    emptyHint.y = FlxG.height * 0.40;
    emptyHint.visible = false;
    add(emptyHint);
  }

  /**
   * 真·相机跟随下把 HUD 全部钉在屏幕上。
   *
   * 相机 `scroll.y` 现在会随选中行滚到几千 px，所以除胶囊列表（唯一的「世界」对象，
   * `scrollFactor = 1`）外，所有 UI / 装饰 / 按钮 / 触摸热区都必须是 `scrollFactor = 0`，
   * 否则会跟着镜头一起飞出屏幕。旧版给 UI 设 0.3~0.55 的视差系数是建立在
   * 「相机最多平移 34px」这个前提上的，改成真跟随后该前提已不成立。
   *
   * 用递归兜底而不是逐个列举：`FlxTypedGroup` **不会**把 `scrollFactor` 下传给孩子，
   * 而 `FlxSpriteGroup` 的 `FlxCallbackPoint.set()` 会主动刷给子对象，两种都要覆盖到。
   * 命中判定不受影响 —— `TouchUtil` / `FlxMouse.overlaps` 全传了相机，按 scrollFactor 反算。
   */
  function pinHudToScreen():Void
  {
    for (member in members)
    {
      if (member != null) pinScrollFactorRecursive(member);
    }

    // 胶囊列表是唯一随相机滚动的世界对象，递归里被钉屏过，这里恢复。
    for (capsule in grpCapsules.members)
    {
      if (capsule != null) capsule.scrollFactor.set(1, 1);
    }
  }

  static function pinScrollFactorRecursive(basic:FlxBasic):Void
  {
    if (basic == null) return;

    if (Std.isOfType(basic, flixel.FlxObject)) cast(basic, flixel.FlxObject).scrollFactor.set(0, 0);

    // FlxTypedGroup 不下传 scrollFactor，必须自己递归进去（FlxGroup 是它的子类）。
    if (Std.isOfType(basic, flixel.group.FlxTypedGroup))
    {
      final grp:flixel.group.FlxTypedGroup<FlxBasic> = cast basic;
      for (child in grp.members)
      {
        if (child != null && child != basic) pinScrollFactorRecursive(child);
      }
    }
  }

  /**
   * 把「没显式指定过相机」的成员全挂到 {@link funnyCam} 上。
   *
   * `create()` 中间那句 `forEach(bs -> bs.cameras = [funnyCam])` 只覆盖**当时已存在**的对象；
   * 之后才 `add()` 的（移动端返回按钮、角色选择按钮、各种浮层）`_cameras` 还是 null，就会落到
   * `FlxCamera._defaultCameras`，也就是 `FlxG.camera` —— 从主菜单进来时那是主菜单的相机
   * （带鼠标视差 scroll / 自己的 zoom），这些控件于是既不动也不对位。
   *
   * 只补 `_cameras` 为空的，显式指定过的（如 rankBg → rankCamera）不碰。
   */
  function assignFunnyCameraToStragglers():Void
  {
    if (funnyCam == null) return;

    forEach(function(basic)
    {
      if (basic == null) return;
      assignCameraRecursive(basic, funnyCam);
    });
  }

  /**
   * 把相机收给 `target`，并**递归**下传进 `FlxGroup` 的孩子。
   *
   * 只设组级别的 `cameras` 没用：`FlxTypedGroup` 不会把相机传给成员，成员于是落到
   * `FlxG.camera`（主菜单那台，带鼠标视差 / 自己的 zoom）⇒ 列表被主菜单相机带着跑、
   * 选中行偏移甚至被推出屏幕。所以必须先给每颗胶囊显式设（见 `generateSongList`），
   * 这里再兜底把任何组里还空着的成员补上。
   */
  static function assignCameraRecursive(basic:FlxBasic, target:FunkinCamera):Void
  {
    if (basic == null) return;

    @:privateAccess
    final assigned:Bool = basic._cameras != null && basic._cameras.length > 0;
    if (!assigned) basic.cameras = [target];

    // 组的孩子也走一遍（已经显式设过相机的会被上面的 `assigned` 跳过，不会覆盖）。
    if (Std.isOfType(basic, FlxGroup))
    {
      final grp:FlxGroup = cast basic;
      for (child in grp.members)
      {
        if (child != null) assignCameraRecursive(child, target);
      }
    }
  }

  /**
   * 按浮点位置重排胶囊（只动位置，不碰选中状态 / 不重绘文字）。
   *
   * 和 `changeSelection()` 里那段循环是同一组公式，区别是这里用**浮点**索引，
   * 所以中途的每一帧都能画出「两张卡片之间」的过渡。
   */
  function layoutCapsulesForScroll():Void
  {
    if (grpCapsules == null) return;

    final rowStep:Float = capsuleRowStep();
    final memberCount:Int = grpCapsules.members.length;
    if (memberCount <= 0 || rowStep <= 0) return;

    final centerY:Float = (FlxG.height - SongMenuItem.ROW_HEIGHT) * 0.5;

    if (NOVA_LAYOUT)
    {
      // 自由滚动列表（仿 source-nf）：行位置完全由 listScrollY 决定，
      // 选中只是高亮态，不占据某个固定槽位。
      if (!listScrollInitialized)
      {
        centerRowFor(curSelected, true);
      }

      final margin:Float = rowStep * 2;
      final firstIndex:Int = Std.int(Math.max(0, Math.floor((-margin - listScrollY) / rowStep)));
      final endIndex:Int = Std.int(Math.min(memberCount, Math.ceil((FlxG.height + margin - listScrollY) / rowStep) + 1));

      for (index in firstIndex...endIndex)
      {
        final capsule:Null<SongMenuItem> = grpCapsules.members[index];
        if (capsule == null) continue;

        final screenY:Float = listScrollY + index * rowStep;
        capsule.targetPos.y = screenY;
        capsule.targetPos.x = capsuleTargetX(capsule, 0);

        // 横向弧度按「离屏幕垂直中心多远」算，和选中行是谁无关（source-nf calcX）。
        final arc:Float = SongMenuItem.arcOffset((screenY - centerY) / rowStep, rowStep);
        if (capsule.rowArcX != arc) capsule.rowArcX = arc;
      }
    }
    else
    {
      // 旧布局：保持选中行居中、其他行相对它偏移。
      final selectedFloat:Float = curSelectedFloat;
      final visibleRadius:Float = FlxG.height / rowStep + 3;
      final firstIndex:Int = Std.int(Math.max(0, Math.floor(selectedFloat + 1 - visibleRadius)));
      final endIndex:Int = Std.int(Math.min(memberCount, Math.ceil(selectedFloat + 1 + visibleRadius)));

      for (index in firstIndex...endIndex)
      {
        final capsule:Null<SongMenuItem> = grpCapsules.members[index];
        if (capsule == null) continue;

        final rowOffset:Float = (index - 1) - selectedFloat;
        capsule.targetPos.y = centerY + rowOffset * rowStep;
        capsule.targetPos.x = capsuleTargetX(capsule, rowOffset);

        final arc:Float = SongMenuItem.arcOffset(rowOffset, rowStep);
        if (capsule.rowArcX != arc) capsule.rowArcX = arc;
      }

      updateHighlightFollow();
    }

    // With screen-space positioning the camera is always fixed at zero.
    if (funnyCam != null && funnyCam.scroll.y != 0) funnyCam.scroll.set(0, 0);

    cullOffscreenCapsules();
  }

  /**
   * 列表布局强制体检（懒执行 + 定频，不每帧跑）。
   *
   * `cullOffscreenCapsules()` 按 `intendedY(slot) - funnyCam.scroll.y` 判可见，
   * 而一旦判成不可见，这行就**再也不会自己回来**（没有任何东西会把它翻回去）。
   * 所以只要中间有任何一帧相机 / 位置算歪，列表就会永久空白 —— 玩家看到的就是「一条行都没有」。
   *
   * 这里逐行核对「真的在视口里」的判据，发现一行都不该显示时强制把相机拍回选中位置；
   * 结果按 1 秒节流，稳定后每秒只花几十次减法和比较。
   */
  function ensureVisibleRows():Void
  {
    if (grpCapsules == null || grpCapsules.members.length == 0) return;

    listCheckTimer += FlxG.elapsed;
    if (listCheckTimer < 1.0 && !listCheckDirty) return;
    listCheckTimer = 0;
    listCheckDirty = false;

    final rowStep:Float = capsuleRowStep();
    final centerY:Float = (FlxG.height - SongMenuItem.ROW_HEIGHT) * 0.5;
    var expected:Int = 0;

    for (index => capsule in grpCapsules.members)
    {
      if (capsule == null || !capsule.exists) continue;
      final rowOffset:Float = (index - 1) - curSelectedFloat;
      final screenY:Float = NOVA_LAYOUT ? (listScrollY + index * rowStep) : (centerY + rowOffset * rowStep);
      if (screenY + SongMenuItem.ROW_HEIGHT <= 0 || screenY >= FlxG.height) continue;

      expected++;
      if (!capsule.visible) capsule.visible = true;
    }

    if (expected == 0)
    {
      reportListIssue('visible', 'No song rows intersect the viewport; restoring screen-space row layout.');
      if (curSelected < 0 || curSelected >= grpCapsules.members.length - 1) curSelected = 0;
      curSelectedFloat = curSelected;
      curSelectedTarget = curSelected;
      if (NOVA_LAYOUT) centerRowFor(curSelected, true);
      resetCameraFollow();
      for (capsule in grpCapsules.members)
      {
        if (capsule == null || !capsule.exists) continue;
        capsule.visible = true;
        capsule.active = true;
      }
    }
    else
    {
      layoutSanityReported.clear();
    }
  }

  function reportListIssue(key:String, message:String):Void
  {
    if (layoutSanityReported.exists(key)) return;
    layoutSanityReported.set(key, true);
    FlxG.log.warn('[Freeplay] $message');
  }

  /** 下一帧必须跑一次体检（换歌单 / 切难度 / 改筛选之后调用）。 */
  function requestListCheck():Void
  {
    listCheckDirty = true;
  }

  var listCheckTimer:Float = 0;
  var listCheckDirty:Bool = true;
  var layoutSanityReported:Map<String, Bool> = [];

  /**
   * 行与行之间的垂直步长：直接问实例（`intendedY(1) - intendedY(0)`），布局改常量时这里不用跟。
   */
  function capsuleRowStep():Float
  {
    final reference:Null<SongMenuItem> = (grpCapsules != null && grpCapsules.members.length > 0) ? grpCapsules.members[0] : null;
    if (reference != null) return reference.intendedY(1) - reference.intendedY(0);

    return SongMenuItem.ROW_MODE ? (SongMenuItem.ROW_HEIGHT + SongMenuItem.ROW_GAP) : 72;
  }

  /**
   * 把远离视口的行直接 `visible = false`（而不是像旧代码那样改坐标把它们「推出去」）。
   *
   * 改坐标会破坏列表本身的间距——那是玩家一眼就能看出来的；`visible` 只影响绘制，
   * 行还在原来的槽位上，滚回来就照原样出现。保留 `1.5` 行的余量，保证正在滑入画面的
   * 行已经先恢复可见，不会看到「凭空冒出来」。
   *
   * 入场 / 退场演出期间不裁剪：那时行才刚 tee 起来、或者正在飞出屏幕，
   * 把它们藏掉就等于把动画剪没了。
   */
  function cullOffscreenCapsules():Void
  {
    if (grpCapsules == null) return;

    final rowStep:Float = capsuleRowStep();
    if (rowStep <= 0) return;

    final centerY:Float = (FlxG.height - SongMenuItem.ROW_HEIGHT) * 0.5;
    final margin:Float = rowStep * 1.5;
    final awakeMargin:Float = margin + rowStep * 2;

    for (index => capsule in grpCapsules.members)
    {
      if (capsule == null) continue;

      final rowOffset:Float = (index - 1) - curSelectedFloat;
      final screenY:Float = NOVA_LAYOUT ? (listScrollY + index * rowStep) : (centerY + rowOffset * rowStep);
      final onScreen:Bool = screenY + SongMenuItem.ROW_HEIGHT > -margin && screenY < FlxG.height + margin;
      final awake:Bool = screenY + SongMenuItem.ROW_HEIGHT > -awakeMargin && screenY < FlxG.height + awakeMargin;

      if (capsule.visible != onScreen) capsule.visible = onScreen;
      if (capsule.active != awake) capsule.active = awake;
    }
  }

  /** 立刻重裁一次（体检修好相机之后要用它把行马上恢复出来）。 */
  inline function applyCullNow():Void
  {
    cullOffscreenCapsules();
  }

  /**
   * 第 `offset` 槽位的胶囊该放在哪个 x。
   *
   * 这段公式原本在三处（`layoutCapsulesForScroll` / `updateSongsScroll` /
   * `changeSelection`）各写了一遍，而且 `updateSongsScroll` 那处**漏了 `NOVA_LAYOUT` 判断**：
   * 一进界面它就把整列多推 `CUTOUT_WIDTH * SONGS_POS_MULTI`（≈480px），下一次
   * `updateSelectionScroll()` 又按 NOVA 的绝对坐标推回去 —— 两条路径每帧互相覆盖，
   * 胶囊就在两个位置之间跳。收口到一个函数后不可能再分叉。
   */
  inline function capsuleTargetX(capsule:SongMenuItem, offset:Float):Float
  {
    // NOVA 布局的胶囊 x 就是屏幕绝对坐标；老布局要额外让开左侧裁切区。
    return NOVA_LAYOUT ? capsule.intendedX(offset) : capsule.intendedX(offset) + (CUTOUT_WIDTH * SONGS_POS_MULTI);
  }

  /**
   * 触摸拖动 / 惯性滑动**过程中**每一帧的排布。
   *
   * 这里只排位置 + 让高亮/缩放跟随最近一行（{@link updateHighlightFollow}），不播音效、
   * 不重算分数/预览：真正的选中交给 {@link commitTouchSelection()}——松手且惯性停下之后
   * 才调一次。
   *
   * 位置用连续的 `curSelectedFloat` 算（`index - curSelectedFloat`），所以跟手；
   * 选中项的下标是 `curSelectedFloat + 1`（`members[0]` 是随机胶囊）。
   */
  function updateSongsScroll():Void
  {
    // 触摸拖动和「键盘/滚轮缓动」现在走同一套排布，`curSelectedFloat` 是唯一的位置来源。
    // 以前这里另写了一遍公式，还多了一条 `index + 0.5 < curSelectedFloat → y -= 100`：
    // 边界判断和 `layoutCapsulesForScroll` 差半行，拖动到某一行时整列会在两个位置之间抖一下。
    layoutCapsulesForScroll();
  }

  /**
   * 滑动过程中让**高亮和缩放跟随视觉上最近的一行**（视觉跟随，不是提交选中）。
   *
   * 之前滑动时高亮/缩放锁在「滑动开始前选中的那一行」，列表滑走了高亮还挂在原地，
   * 看起来像高亮丢了。现在每帧把 `selected` 刷到 `Math.round(curSelectedFloat)` 对应的行
   * ——跨过半行就跳过去，`SongMenuItem.set_selected()` 只在状态变化时才做重活
   * （每帧最多两行），所以连续滑动也只是几次轻量刷新。
   *
   * 注意这只动视觉：歌曲预览、分数面板、难度显示仍由 `changeSelection()` 在
   * **提交选中**（`commitTouchSelection()` / 按键）时刷新 —— 滑动停止才真正选中。
   */
  function updateHighlightFollow():Void
  {
    if (grpCapsules == null || grpCapsules.countLiving() == 0)
    {
      lastVisualSelection = -1;
      return;
    }

    // members 可能包含 kill 后待回收的对象；滚动索引必须按活跃行数夹取。
    final lastIndex:Int = grpCapsules.countLiving() - 1;
    if (lastIndex < 0)
    {
      lastVisualSelection = -1;
      return;
    }
    final nearest:Int = Std.int(Math.round(curSelectedFloat.clamp(0, lastIndex)));
    if (nearest == lastVisualSelection) return;

    // 高亮切换到新行时顺便清掉其它残留的选中态，保证只有一个 item 被选中。
    final next:Null<SongMenuItem> = grpCapsules.members[nearest];
    if (next != null) applySingleSelection(next);
    lastVisualSelection = nearest;
  }

  /**
   * 滑动停止：把浮点位置吸附到最近一行，并**此时**才真正选中。
   *
   * 调用点在 `handleTouchSelectionScroll()` 里三处「松手 / 惯性结束 / 撞到列表边界」。
   * `changeSelection(0)` 负责重算分数、难度、封面，并把 `selected` / `forceHighlight`
   * 刷到新的一行（`SongMenuItem.updateSelected()` 会带出高亮 + 缩放 + 光晕）。
   *
   * 音效在这里播：`changeSelection(0)` 内部只在 `curSelected` 真的变了时才响，
   * 而这里先同步了 `curSelected`，所以它不会重复播。
   */
  function commitTouchSelection():Void
  {
    if (grpCapsules == null || grpCapsules.countLiving() == 0) return;

    final prevSelected:Int = curSelected;
    curSelected = Math.round(curSelectedFloat.clamp(0, grpCapsules.countLiving() - 1));
    curSelectedTarget = curSelected;

    if (curSelected != prevSelected)
    {
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      HapticUtil.vibrate(0, 0.01, 0.5);
      dj?.onPlayerAction(); // dj?.resetAFKTimer();
      _pressedOnSelected = false;
    }

    changeSelection(0);
  }

  /**
   * 键盘 / 滚轮 / 搜索框方向键的滚动输入：**只移动视觉目标，不提交选中**。
   *
   * 这是把「滚动」和「选中」拆开的入口 —— 和触摸拖动走同一条语义：
   *
   * - 滚动期间只写 `pendingSelection` / `curSelectedTarget`，`curSelected` 保持不动
   *   ⇒ 预览音频、分数面板、难度星级、详情面板、`CAPSULE_SELECTED` 事件都不会被触发；
   * - 停下 `SELECT_COMMIT_DELAY` 秒后由 {@link updatePendingSelection} 调
   *   {@link commitPendingSelection} 一次性提交。
   *
   * 跨列表首尾时循环（与原 `changeSelection` 的环绕行为一致）；跳转类操作
   * （首/尾、字母排序、来源分页、点击卡片）仍然走 `changeSelection()` 立即提交。
   */
  function scrollSelectionBy(change:Int):Void
  {
    if (change == 0 || grpCapsules == null) return;

    final count:Int = grpCapsules.countLiving();
    if (count <= 0) return;

    // 连续滚动时以「待提交的那一行」为基准，否则按住方向键只会在同两行之间来回。
    final base:Int = (pendingSelection >= 0) ? pendingSelection : curSelected;

    var next:Int = (base + change) % count;
    if (next < 0) next += count;
    if (next == base) return;

    pendingSelection = next;
    selectionIdleTimer = SELECT_COMMIT_DELAY;
    curSelectedTarget = next;

    // 键盘选择时把目标行平滑移到视口中央（自由滚动状态下也仍然有明确的键盘焦点）。
    if (NOVA_LAYOUT) centerRowFor(next, false);

    // 滚动反馈音在这里响（每格一次，和以前同频），提交时不再响第二遍。
    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
  }

  /** 每帧递减空闲计时器，滚动静下来就提交选中。 */
  function updatePendingSelection(elapsed:Float):Void
  {
    if (pendingSelection < 0) return;

    selectionIdleTimer -= elapsed;
    if (selectionIdleTimer > 0) return;

    // 拽过列表顶部（落点是 -1）＝玩家想把列表拽回去：走返回，和移动端的习惯一致。
    if (shouldOverscrollBack())
    {
      pendingSelection = -1;
      selectionIdleTimer = 0;
      goBack();
      return;
    }

    commitPendingSelection();
  }

  /**
   * 把待提交的滚动落点变成真正的选中。
   *
   * 所有「需要确定是这首歌」的动作（确认进歌、切难度、退出、打开设置）都要先调它，
   * 否则作用到的是滚动前的那一行。`changeSelection(0)` 会补上分数、难度、预览音频、
   * 详情面板和脚本事件。
   */
  function commitPendingSelection():Void
  {
    if (pendingSelection < 0) return;

    final target:Int = pendingSelection;
    pendingSelection = -1;
    selectionIdleTimer = 0;

    if (grpCapsules == null || grpCapsules.countLiving() == 0)
    {
      curSelectedTarget = curSelected;
      return;
    }

    final clamped:Int = target.clamp(0, grpCapsules.countLiving() - 1);
    if (clamped == curSelected)
    {
      curSelectedTarget = curSelected;
      return;
    }

    curSelected = clamped;
    curSelectedTarget = curSelected;

    HapticUtil.vibrate(0, 0.01, 0.5);
    changeSelection(0);
  }

  // ========================================================================
  // 右缘歌单滚动条
  // ========================================================================
  /// 滚动条当前是否可交互（可见即按下有效）。
  /// `@:nullSafety` 对字段的判空会在方法调用后失效，统一先把字段落到局部变量再判。
  function scrollbarActive():Bool
  {
    final thumb:Null<FlxSprite> = songScrollbarThumb;
    return thumb != null && thumb.visible;
  }

  /// 指针（触摸 / 桌面鼠标）是否压在滚动条热区上。
  function pointerOnSongScrollbar():Bool
  {
    final thumb:Null<FlxSprite> = songScrollbarThumb;
    final hit:Null<FlxObject> = songScrollbarHit;
    if (thumb == null || !thumb.visible || hit == null) return false;
    return TouchUtil.overlaps(hit, funnyCam);
  }

  /**
   * 滚动条轨道底部要留多少空。
   *
   * NOVA 布局多了一条底部功能条，轨道必须停在它上面；经典布局沿用原来的 130px
   * （那一段原本留给难度条 / 分数栏）。
   */
  inline function scrollbarBottomMargin():Float
  {
    return bottomBar != null ? SCROLLBAR_BOTTOM_MARGIN_BAR : SCROLLBAR_BOTTOM_MARGIN;
  }

  /**
   * 建底部斜切功能条。
   *
   * 八个入口：返回 / 选项 / 模组 / 角色 / 歌曲 Lua 编辑器 / 主题色 / 重置本曲成绩 / 随机选曲。
   * 只能在 `create()` 末尾、`assignFunnyCameraToStragglers()` 之前调用 —— 那样
   * 相机和钉屏都会自动轮到它，不用在这里手动处理。
   *
   * 配色跟着主题色走（`ThemePresets.barPalette()`），玩家换了主题色这条栏会一起变；
   * 谱面编辑器不在这里了 —— 它有 `InitState` / 暂停菜单两个入口，底栏这一颗留给
   * "改这首歌的 Lua"这种更常用的操作。
   */
  function createBottomBar():Void
  {
    bottomBar = new FreeplayBottomBar({
      onBack: () -> goBack(),
      onOptions: () ->
      {
        funkin.ui.options.OptionsState.prepareMobileEntry();
        switchToState(() -> new funkin.ui.options.OptionsState());
      },
      onMods: () ->
      {
        if (funkin.system.PsychSourceRuntime.openModsMenu(() -> new funkin.ui.freeplay.FreeplayState())) return;
        if (funkin.system.CneRuntime.openModsMenu(() -> new funkin.ui.freeplay.FreeplayState())) return;
        switchToState(() -> new funkin.ui.mods.ModsMenu());
      },
      onCharacter: () -> tryOpenCharSelect(),
      // 歌曲 Lua 编辑器：只列这首歌会加载的脚本（本曲 data 目录 / 共享 / 模组全局）。
      // 没有 `sys`（文件读写）的平台不提供这个入口，按钮自动变灰。
      onEditor: #if sys() -> openSongLuaEditor() #else null #end,
      // 脚本选择：哪些 Lua / HScript / Shader 在这首歌里跑，可以从别的模组借。
      onScripts: #if sys() -> openSongScriptSelect() #else null #end,
      onTheme: () -> switchToState(() -> new ThemeState(() -> new FreeplayState())),
      onReset: () -> resetCurrentSongScore(),
      onRandom: () -> openRandomSong(),
    }, ThemePresets.barPalette(Preferences.accentColor));

    bottomBar.setAssignedCamera(funnyCam);
    add(bottomBar);

    // 安卓旋转 / 窗口缩放会改 `FlxG.height`，功能条要重新贴到底边。
    FlxG.signals.gameResized.add(onBottomBarResized);
  }

  /**
   * 打开「这首歌的 Lua 编辑器」。
   *
   * 先把滚动落位：编辑器要的是**当前选中**那首歌，滚动中途点进来必须改的是玩家以为的那首。
   * 随机行（`members[0]`）没有具体歌曲，点它不给反应会让人以为按钮坏了，所以放一声
   * `cancelMenu` 表示"这一行没有可编辑的脚本"。
   */
  #if sys
  function openSongLuaEditor():Void
  {
    commitPendingSelection();

    final data:Null<FreeplaySongData> = currentCapsule?.freeplayData;
    if (data == null)
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    final context:SongLuaContext = {
      songId: data.songId,
      songTitle: data.fullSongName,
      modFolder: data.modFolder
    };

    switchToState(() -> new SongLuaEditorState(context, () -> new FreeplayState()));
  }

  /**
   * 开「本曲脚本选择」：逐文件决定跑不跑，可以从别的模组借脚本。
   *
   * 和 `openSongLuaEditor()` 共用同一个 {@link SongLuaContext}，差别只在目的：
   * 那个改内容，这个改范围。
   */
  function openSongScriptSelect():Void
  {
    commitPendingSelection();

    final data:Null<FreeplaySongData> = currentCapsule?.freeplayData;
    if (data == null)
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    final context:SongLuaContext = {
      songId: data.songId,
      songTitle: data.fullSongName,
      modFolder: data.modFolder
    };

    switchToState(() -> new SongScriptSelectState(context, () -> new FreeplayState()));
  }
  #end

  /** 分辨率变化：功能条重新贴底（`FreeplayBottomBar` 自己按 `FlxG.height` 算）。 */
  function onBottomBarResized(_width:Int, _height:Int):Void
  {
    bottomBar?.onResized();
  }

  /**
   * 离开 Freeplay 前必须做的收尾，然后交给 `next` 包一个「帘子盖满才切场」。
   *
   * 和 `goBack()` 的收尾同一套理由：`FlxTween/FlxTimer.globalManager` 里的补间会一直持有
   * 本子状态的行卡片；`FlatWipe` 的精灵挂在子状态上，`close()` 会把它们一起销毁。
   * 这里只清理、不播退场 —— 帘子 0.28 秒就盖满了，退场动画来不及演。
   */
  function switchToState(next:Void->flixel.FlxState):Void
  {
    @:privateAccess
    if (!uiStateMachine.canInteract() || (stickerSubState?.switchingState ?? false)) return;

    uiStateMachine.transition(Exiting);
    backTransitioning = true;

    FlxTween.globalManager.clear();
    FlxTimer.globalManager.clear();
    FlatWipe.cancel();
    SwitchCurtain.cancel();
    dj?.onIntroDone.removeAll();

    // 本子状态原地关掉、直接换了根 State：父状态的这两个开关必须还原，
    // 否则下次从主菜单进来时它还是「只画不更新」。
    if (Type.getClass(_parentState) == MainMenuState)
    {
      _parentState.persistentUpdate = true;
      _parentState.persistentDraw = true;
    }

    FlatWipe.leaveTo(next, 0.28);
  }

  /**
   * 状态机 / 拖动手势的兜底：滚动到列表顶部之外时，走 `goBack()`。
   *
   * 触摸拖动和滚轮都只认 `curSelectedFloat` 的下界（钳到 0），手指把列表拽过顶不会触发返回；
   * `updatePendingSelection()` 在落位提交前调一次这个，返回 `true` 就改走 {@link goBack()}。
   */
  function shouldOverscrollBack():Bool
  {
    return pendingSelection < 0 && !backTransitioning;
  }

  /**
   * 重置「当前这首歌 + 当前难度」的本地成绩。
   *
   * 只动 `scores.songs` 里这首歌这一个难度键，其它难度 / 其它歌都不碰；
   * 重置完刷新详情面板和行卡片的星星，玩家立刻能看到变化。
   */
  function resetCurrentSongScore():Void
  {
    final data:Null<FreeplaySongData> = currentCapsule?.freeplayData;
    if (data == null) return; // 随机胶囊没有具体歌，无成绩可重置。

    final songId:String = songIdOf(data);
    if (songId.length == 0) return;

    final saved:Null<SaveScoreData> = Save.instance.getSongScore(songId, currentDifficulty, currentVariation);
    if (saved == null)
    {
      // 本来就没成绩：给个「取消」音反馈，别让按钮看起来没反应。
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    // 存档里分数表的 key 是「难度」或「难度-变体」，和 `getSongScore()` 里那段拼法一致。
    final suffix:String = (currentVariation != null && currentVariation != '' && currentVariation != 'default' && currentVariation != 'erect') ? '-${currentVariation}' : '';
    final diffKey:String = currentDifficulty + suffix;

    try
    {
      @:privateAccess
      final songs:Null<Map<String, SaveScoreDifficultiesData>> = Save.instance.data.scores.songs;
      if (songs != null)
      {
        final songScores:Null<SaveScoreDifficultiesData> = songs.get(songId);
        if (songScores != null) songScores.remove(diffKey);
      }
      Save.instance.flush();
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[FreeplayState] 重置成绩失败 ($songId $diffKey): $e');
      return;
    }

    HapticUtil.vibrate(Constants.MIN_VIBRATION_AMPLITUDE, 0.08);

    // 面板和行卡片都重新读一次存档：详情面板换成「尚未通关」，行尾星星清零。
    currentCapsule?.refreshDisplay();
    refreshDetailPanel();
  }

  /**
   * 「随机选曲」按钮：把选中项跳到列表第 0 行（随机胶囊）并直接确认。
   *
   * 这里不自己乱挑一首 —— 随机胶囊本身就是「随机」的语义，而且它带抽取动画；
   * 让它去走 `capsuleOnOpenRandom()` 那条现成的路，行为和玩家手点第 0 行完全一致。
   */
  function openRandomSong():Void
  {
    if (grpCapsules == null || grpCapsules.members.length == 0) return;

    commitPendingSelection();

    if (curSelected != 0)
    {
      curSelected = 0;
      curSelectedFloat = 0;
      changeSelection();
    }

    new FlxTimer().start(0.12, _ -> currentCapsule?.onConfirm());
  }

  function buildSongScrollbar():Void
  {
    final bottomMargin:Float = scrollbarBottomMargin();
    songScrollbarTrackY = SCROLLBAR_TOP;
    songScrollbarTrackH = FlxG.height - SCROLLBAR_TOP - bottomMargin;
    // 极矮的窗口画不下：照常创建（update 每帧会因高度不足保持隐藏），分辨率变了再自动铺开。
    final usable:Bool = songScrollbarTrackH >= SCROLLBAR_MIN_THUMB * 2;

    final trackX:Float = FlxG.width - SCROLLBAR_RIGHT_MARGIN - SCROLLBAR_WIDTH;

    songScrollbarTrack = new FlxSprite(trackX, songScrollbarTrackY);
    drawScrollbarTrack();
    songScrollbarTrack.scrollFactor.set(0, 0);
    songScrollbarTrack.cameras = [funnyCam];
    songScrollbarTrack.visible = usable;
    add(songScrollbarTrack);

    songScrollbarThumb = new FlxSprite(trackX, songScrollbarTrackY);
    songScrollbarThumb.scrollFactor.set(0, 0);
    songScrollbarThumb.cameras = [funnyCam];
    songScrollbarThumb.visible = usable;
    // ★ 必须先画一次：`visible = true` 的精灵如果 `graphic == null`，flixel 这一帧什么都不画，
    // 而滑块换高度的判据是「高度变化 > 1px」—— 首帧若正好等于最小值就永远不出图（＝看不到滚动条）。
    redrawScrollbarThumb(SCROLLBAR_MIN_THUMB);
    add(songScrollbarThumb);

    // 命中热区：比视觉宽一圈，纯 8px 的轨道手指根本点不中。
    songScrollbarHit = new FlxObject(trackX
      - SCROLLBAR_TOUCH_PAD, songScrollbarTrackY
      - SCROLLBAR_TOUCH_PAD, SCROLLBAR_WIDTH
      + SCROLLBAR_TOUCH_PAD * 2,
      Math.max(1, songScrollbarTrackH)
      + SCROLLBAR_TOUCH_PAD * 2);
    songScrollbarHit.scrollFactor.set(0, 0);
    songScrollbarHit.active = false;
    songScrollbarHit.cameras = [funnyCam];
    add(songScrollbarHit);

    // 窗口缩放 / 安卓旋转会改 FlxG.width/height，轨道几何要跟着重铺。
    FlxG.signals.gameResized.add(onSongScrollbarResized);
  }

  /** 重画轨道底片（整条淡淡的白，保证「列表长到需要滚动」时一定看得见）。 */
  function drawScrollbarTrack():Void
  {
    final track:Null<FlxSprite> = songScrollbarTrack;
    if (track == null) return;

    final h:Int = Std.int(Math.max(SCROLLBAR_MIN_THUMB * 2, songScrollbarTrackH));
    track.makeGraphic(Std.int(SCROLLBAR_WIDTH), h, 0x00000000);
    FlxSpriteUtil.drawRoundRect(track, 0, 0, SCROLLBAR_WIDTH, h, SCROLLBAR_WIDTH * 0.5, SCROLLBAR_WIDTH * 0.5, 0x3DFFFFFF);
    track.setPosition(FlxG.width - SCROLLBAR_RIGHT_MARGIN - SCROLLBAR_WIDTH, songScrollbarTrackY);
  }

  /** 重画滑块（白亮实心 + 一点点外描边，压在暗背景/亮背景上都看得清）。 */
  function redrawScrollbarThumb(height:Float):Void
  {
    final thumb:Null<FlxSprite> = songScrollbarThumb;
    if (thumb == null) return;

    songScrollbarThumbH = height;
    final h:Int = Std.int(Math.max(1, height));
    thumb.makeGraphic(Std.int(SCROLLBAR_WIDTH), h, 0x00000000);
    FlxSpriteUtil.drawRoundRect(thumb, 0, 0, SCROLLBAR_WIDTH, h, SCROLLBAR_WIDTH * 0.5, SCROLLBAR_WIDTH * 0.5, 0xF2FFFFFF);
    thumb.x = FlxG.width - SCROLLBAR_RIGHT_MARGIN - SCROLLBAR_WIDTH;
  }

  /**
   * 分辨率变化：按新的 `FlxG.width/height` 重铺轨道 / 热区。
   *
   * 滑块贴图高度留给下一帧 `updateSongScrollbarVisual()` 重生成（把 `songScrollbarThumbH`
   * 打回 -1 即可），这里不重复画。拖动进行中直接终止 —— 拖动偏移是按旧几何记的。
   */
  function onSongScrollbarResized(width:Int, height:Int):Void
  {
    if (songScrollbarTrack == null || songScrollbarThumb == null || songScrollbarHit == null) return;
    if (width <= 0 || height <= 0) return;

    songScrollbarDragging = false;
    songScrollbarTrackY = SCROLLBAR_TOP;
    songScrollbarTrackH = height - SCROLLBAR_TOP - scrollbarBottomMargin();
    if (songScrollbarTrackH < SCROLLBAR_MIN_THUMB * 2)
    {
      songScrollbarTrack.visible = false;
      songScrollbarThumb.visible = false;
      return;
    }

    final trackX:Float = width - SCROLLBAR_RIGHT_MARGIN - SCROLLBAR_WIDTH;
    drawScrollbarTrack();
    songScrollbarThumb.setPosition(trackX, songScrollbarTrackY);
    songScrollbarThumbH = -1;

    songScrollbarHit.setPosition(trackX - SCROLLBAR_TOUCH_PAD, songScrollbarTrackY - SCROLLBAR_TOUCH_PAD);
    songScrollbarHit.setSize(SCROLLBAR_WIDTH + SCROLLBAR_TOUCH_PAD * 2, songScrollbarTrackH + SCROLLBAR_TOUCH_PAD * 2);
  }

  /**
   * 滑块位置每帧跟一次 `curSelectedFloat`。
   *
   * 拖动滑块时这条路径也在跑，但拖动中 `curSelectedFloat` 由 `dragSongScrollbarTo()` 直接写、
   * 这里只是把滑块摆回同一个位置，两个方向收敛到同一值，不会打架。
   */
  function updateSongScrollbarVisual():Void
  {
    final track:Null<FlxSprite> = songScrollbarTrack;
    final thumb:Null<FlxSprite> = songScrollbarThumb;
    final hit:Null<FlxObject> = songScrollbarHit;
    if (track == null || thumb == null || hit == null) return;

    // 新布局右侧是整块出血的卡片列，滚动条会压在卡片上；截图里没有它，NOVA 布局下直接隐藏。
    if (NOVA_LAYOUT)
    {
      track.visible = false;
      thumb.visible = false;
      songScrollbarDragging = false;
      return;
    }

    // 用「活着的行」而不是 `countLiving()`：`killMembers()` 之后池子里还留着死行，
    // 数量一虚高，滑块长度和位置就全算错。
    var count:Int = 0;
    if (grpCapsules != null)
    {
      for (capsule in grpCapsules.members)
      {
        if (capsule != null && capsule.exists && capsule.alive) count++;
      }
    }

    final rowStep:Float = capsuleRowStep();
    final rowsThatFit:Float = rowStep > 0 ? Math.max(1, songScrollbarTrackH / rowStep) : 1;
    // 判据只看「列表有没有长过一屏」。旧版还要求 `uiStateMachine.canInteract()`，
    // 进场演出那 1 秒多里滚动条是空的，玩家第一眼就是「没有滚动条」。
    final show:Bool = count > rowsThatFit
      && songScrollbarTrackH >= SCROLLBAR_MIN_THUMB * 2
      && !searchBar.isOpen
      && subState == null
      && !prepForNewRank;

    track.visible = show;
    thumb.visible = show;
    if (!show)
    {
      songScrollbarDragging = false;
      return;
    }

    final maxIndex:Float = count - 1;
    final ratio:Float = maxIndex > 0 ? FlxMath.bound(curSelectedFloat, 0, maxIndex) / maxIndex : 0;

    final thumbH:Float = FlxMath.bound(songScrollbarTrackH * rowsThatFit / count, SCROLLBAR_MIN_THUMB, songScrollbarTrackH * 0.75);
    if (songScrollbarThumbH < 0 || Math.abs(thumbH - songScrollbarThumbH) > 1)
    {
      redrawScrollbarThumb(thumbH);
    }

    final span:Float = songScrollbarTrackH - thumbH;
    thumb.y = songScrollbarTrackY + ratio * span;
  }

  /**
   * 滚动条输入：按下滑块（或轨道，直接从那里开始拖）开始拖动；
   * 松手走 `commitTouchSelection()` 落位 —— 与触摸拖歌单完全同一个提交路径。
   */
  function handleSongScrollbarInput():Void
  {
    // `@:nullSafety` 看不见 `scrollbarActive()` 里的判空，这里先把滑块落到局部变量。
    final thumb:Null<FlxSprite> = songScrollbarThumb;
    if (thumb == null || !thumb.visible)
    {
      songScrollbarDragging = false;
      return;
    }

    if (songScrollbarDragging)
    {
      if (!TouchUtil.pressed)
      {
        songScrollbarDragging = false;
        commitTouchSelection();
        return;
      }
      dragSongScrollbarTo(TouchUtil.touch.y);
      return;
    }

    if (!TouchUtil.justPressed) return;
    if (!pointerOnSongScrollbar()) return;
    // 搜索 / 浮层打开时不抢输入（visual 已经藏了，双保险）。
    if (searchBar.isOpen || subState != null || prepForNewRank) return;

    // 点在轨道上（没点中滑块）时，把滑块中心吸到指针处再开始拖，避免「点了却没反应」。
    final pointerY:Float = TouchUtil.touch.y;
    final onThumb:Bool = pointerY >= thumb.y && pointerY <= thumb.y + thumb.height;
    songScrollbarGrabOffset = onThumb ? pointerY - thumb.y : songScrollbarThumbH * 0.5;
    songScrollbarDragging = true;

    // 掐掉进行中的惯性滑动，否则松手后 flick 会接着把列表滚走。
    #if FEATURE_TOUCH_CONTROLS
    if (FlxG.touches.flickManager.initialized)
    {
      FlxG.touches.flickManager.destroy();
      _flickEnded = true;
      _moveLength = 0.0;
    }
    #end

    dragSongScrollbarTo(pointerY);
    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.3);
  }

  /// 指针 y → 歌单位置（浮点），只动视觉，提交交给松手时的 `commitTouchSelection()`。
  function dragSongScrollbarTo(pointerY:Float):Void
  {
    final count:Int = grpCapsules.countLiving();
    if (count < 2 || songScrollbarThumbH <= 0) return;

    final span:Float = songScrollbarTrackH - songScrollbarThumbH;
    if (span <= 0) return;

    final thumbY:Float = pointerY - songScrollbarGrabOffset;
    final ratio:Float = FlxMath.bound((thumbY - songScrollbarTrackY) / span, 0, 1);

    curSelectedFloat = ratio * (count - 1);
    updateSongsScroll();
  }

  /**
   * Freeplay 的歌曲 item 同一时间只允许有一个处于选中态。
   * 其它成员（包括实例池复用的对象）统一清掉 selected / forceHighlight。
   */
  function applySingleSelection(target:Null<SongMenuItem>):Void
  {
    if (grpCapsules == null) return;
    for (i in 0...grpCapsules.members.length)
    {
      final capsule:Null<SongMenuItem> = grpCapsules.members[i];
      if (capsule == null || capsule == target) continue;
      if (capsule.selected) capsule.selected = false;
      if (capsule.forceHighlight) capsule.forceHighlight = false;
    }
    if (target != null)
    {
      target.forceHighlight = false;
      if (!target.selected) target.selected = true;
    }
  }

  function changeSelection(change:Int = 0):Void
  {
    // 任何直接改 `curSelected` 的调用都是「提交」，待提交的滚动落点随之作废。
    pendingSelection = -1;
    selectionIdleTimer = 0;

    var prevSelected:Int = curSelected;

    curSelected += change;

    if (curSelected < 0)
    {
      #if FEATURE_TOUCH_CONTROLS
      curSelected = (SwipeUtil.flickUp && !ControlsHandler.usingExternalInputDevice) ? 0 : grpCapsules.countLiving() - 1;
      SwipeUtil.resetSwipeVelocity();
      #else
      curSelected = grpCapsules.countLiving() - 1;
      #end
    }
    if (curSelected >= grpCapsules.countLiving())
    {
      #if FEATURE_TOUCH_CONTROLS
      curSelected = (SwipeUtil.flickDown && !ControlsHandler.usingExternalInputDevice) ? grpCapsules.countLiving() - 1 : 0;
      SwipeUtil.resetSwipeVelocity();
      #else
      curSelected = 0;
      #end
    }

    // 不直接把浮点位置拍到位 —— 交给 `updateSelectionScroll()` 每帧缓动追过去，
    // 滚轮/方向键才像设置页那样滑顺（见 `SELECT_SCROLL_RATE`）。
    // 触摸拖动那条路自己会改 `curSelectedFloat`，两边互不干扰。
    curSelectedTarget = curSelected;

    // 跳转类操作（首/尾、排序切换等）传入非零 change：让自由滚动列表平滑跟到新选中行；
    // 点击卡片传入的是 change = 0 —— 保持卡片原地选中，不强行拉回固定槽位。
    if (NOVA_LAYOUT && change != 0) centerRowFor(curSelected, false);

    if (!prepForNewRank && curSelected != prevSelected) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);

    var songScore:Null<SaveScoreData> = Save.instance.getSongScore(currentCapsule.freeplayData?.data.id ?? "", currentDifficulty, currentVariation);
    intendedScore = songScore?.score ?? 0;

    intendedCompletion = Scoring.tallyCompletion(songScore?.tallies);
    rememberedSongId = currentCapsule.freeplayData?.data.id;

    if (currentCapsule.freeplayData == null) albumRoll.albumId = null;

    changeDiff();
    currentCapsule.refreshDisplay(currentCapsule.freeplayData == null);

    // 只有「刚被选中」和「刚失去选中」的两行内容真的变了。以前这里对**所有**胶囊调
    // `refreshDisplay()`（里面要重排文字、量宽度、重算封面），滚一次列表等于把整张歌单
    // 重绘一遍 —— 这就是滚动顿挫的主因。
    // 选中态集中收口：清掉其它所有 item 的 selected / forceHighlight，保证全局只有一个选中项。
    currentCapsule.curSelected = curSelected;
    applySingleSelection(currentCapsule);

    // 位置统一走 `layoutCapsulesForScroll()`：这段原本自己又算了一遍，而且 `index < curSelected`
    // 用「槽位（1 起）」和「成员下标（0 起）」比，边界差一行 —— 按下方向键的那一帧，选中行
    // 上方那行会先被拉近 100px，下一帧又被推回去，看起来就是「整列抖一下」。
    // 这里仅同步位置与高亮；可见性裁剪由相机跟随阈值和 resetCameraFollow() 统一处理，
    // 避免输入事件和逐帧滚动重复扫描整张列表。
    layoutCapsulesForScroll();

    if (grpCapsules.countLiving() > 0 && !prepForNewRank && uiStateMachine.canInteract())
    {
      FlxG.sound.music?.pause();
      FlxTimer.wait(FADE_IN_DELAY, playCurSongPreview.bind(currentCapsule));

      // switchBackingImage(currentCapsule.freeplayData);
    }

    // Small vibrations every selection change.
    if (change != 0) HapticUtil.vibrate(0, 0.01, 0.5);

    // 把「往哪个方向切的」传下去：详情面板据此让标题/曲师从对侧滑进来（见 `playSwitch`）。
    // 用 `curSelected - prevSelected` 而不是入参 `change`：滚动提交那条路走的也是
    // `changeSelection(0)`，入参永远是 0，拿不到方向。
    refreshDetailPanel(curSelected - prevSelected);

    dispatchEvent(new CapsuleScriptEvent(CAPSULE_SELECTED, currentCapsule, currentDifficulty, currentVariation));
  }

  /**
   * 刷新左侧详情弹窗。
   *
   * 分两步：歌名/曲师/难度/封面立刻更新（都是内存里现成的字段），
   * 音符数这类要读谱面文件的数据交给 {@link scheduleChartStats} 延迟解析 ——
   * 一路狂按方向键时不应该每一首都在主线程里解一遍 JSON。
   *
   * @param switchDir 相对上一首的位移（正 = 往下切，负 = 往上切，0 = 没换歌）。
   *                  非 0 时面板会做一次「标题 / 曲师从对侧滑入 + 淡入」的过渡
   *                  （0.18s / 0.2s，见 `FreeplayDetailPanel.playSwitch`），
   *                  这就是切歌时的过场观感（以前文字是「啪」地整块换掉）。
   */
  function refreshDetailPanel(switchDir:Int = 0):Void
  {
    if (detailPanel == null) return;

    final data:Null<FreeplaySongData> = currentCapsule?.freeplayData;

    if (data == null)
    {
      panelStatKey = '';
      cancelPendingChartStats();
      cancelPsychDetailLoad();
      detailPanel.showRandom(currentDifficulty);
      detailPanel.showSpeedMultiplier(1.0);
      applyBackdropAccent(null);
      detailPanel.playSwitch(switchDir);
      return;
    }

    // Psych/Codename 歌只有外壳时，选中即异步读取它的谱面 JSON；切到别的歌则作废之前的请求。
    final detailSongId:String = songIdOf(data);
    final psychPending:Bool = SongRegistry.instance.isPsychSongPending(detailSongId);
    if (psychPending) schedulePsychSongLoad(detailSongId);
    else cancelPsychDetailLoad();

    // 源码运行时（Psych / Codename）：选中即预取引擎侧要读的谱面 JSON（后台读盘 → 主线程解析）。
    prefetchRuntimeSong(data);

    final info:Null<FreeplayChartInfo> = buildChartInfo(data);

    if (info == null)
    {
      panelStatKey = '';
      cancelPendingChartStats();
      detailPanel.showInfo(null);
      applyBackdropAccent(null);
      detailPanel.playSwitch(switchDir);
      return;
    }

    detailPanel.showInfo(info);
    applyBackdropAccent(info.charIconId, info.charIconIsPlayer, info.charModFolder);
    detailPanel.playSwitch(switchDir);

    // 速度那行要显示「这一首」的倍率，切歌时一起换掉。
    detailPanel.showSpeedMultiplier(Preferences.getSongScrollSpeed(Preferences.songScrollSpeedKey(songIdOf(data), currentVariation)));

    // 谱面统计（音符/长按/时长/速度）走缓存 + 防抖。
    final cacheKey:String = '${songIdOf(data)}:$currentVariation';
    panelStatKey = cacheKey;

    if (psychPending)
    {
      // 外壳还没有真实谱面：先显示占位，等异步加载完成后 `update()` 会再刷一次面板。
      cancelPendingChartStats();
      detailPanel.showChartStats(0, 0, 0, info.speed, 4, info.bpm);
      return;
    }

    if (chartStatsCache.exists(cacheKey))
    {
      cancelPendingChartStats();
      final stats = chartStatsCache.get(cacheKey);
      if (stats != null) detailPanel.showChartStats(stats.notes, stats.holds, stats.durationMs, stats.speed, stats.keys, info.bpm);
    }
    else
    {
      scheduleChartStats(cacheKey, data, info);
    }
  }

  /** 作废正在排队的 Psych/Codename 谱面异步加载（切歌 / 离开 Freeplay / 销毁时）。 */
  function cancelPsychDetailLoad():Void
  {
    psychDetailRequestId++;
    if (psychDetailTimer != null)
    {
      psychDetailTimer.cancel();
      psychDetailTimer = null;
    }
    psychDetailRefreshPending = false;
  }

  /**
   * 当前全局引擎模式是 Psych / Codename 源码运行时：选中歌曲时预取引擎侧
   * （`source-p/backend/Song` 或 `Chart.parse`）要读的谱面 JSON。
   * 后台线程读盘 → 主线程解析（与 source-nf 的异步加载一致），进歌时直接命中缓存。
   */
  function prefetchRuntimeSong(data:FreeplaySongData):Void
  {
    #if sys
    final song:Song = data.data;
    if (song == null) return;
    final params:funkin.play.PlayState.PlayStateParams = {
      targetSong: song,
      targetDifficulty: currentDifficulty,
      targetVariation: currentVariation
    };
    if (funkin.system.CneRuntime.canRun())
      funkin.system.CneRuntime.prefetchSong(params);
    else if (funkin.system.PsychSourceRuntime.canRun())
      funkin.system.PsychSourceRuntime.prefetchSong(params);
    #end
  }

  /**
   * 选中 Psych/Codename 歌后延迟读取它的谱面 JSON（仿 source-nf `FreeplayState.initSongsData`）。
   *
   * 1. 先等 25ms 防抖，快速连切歌时只对最后停下来的那首发请求；
   * 2. 后台线程只做文件 I/O（`File.getContent`）把原始文本读进内存；
   * 3. 切回主线程解析并构建 `Song`（`buildSongWithPreloaded`），替换注册表里的外壳；
   * 4. `psychDetailRequestId` 用来丢弃过期结果（期间又切了歌、或已经离开 Freeplay）。
   */
  function schedulePsychSongLoad(songId:String):Void
  {
    #if sys
    cancelPsychDetailLoad();
    final requestId:Int = psychDetailRequestId;

    psychDetailTimer = new FlxTimer().start(0.025, function(_)
    {
      psychDetailTimer = null;
      if (!isPsychDetailRequestCurrent(requestId, songId)) return;

      final paths:Array<String> = PsychModHandler.collectSongFilePaths(songId);
      sys.thread.Thread.create(function()
      {
        final rawFiles:Map<String, String> = PsychModHandler.readSongFileTexts(paths);

        haxe.MainLoop.runInMainThread(function()
        {
          if (!isPsychDetailRequestCurrent(requestId, songId)) return;
          if (!SongRegistry.instance.isPsychSongPending(songId)) return;

          final built:Null<Song> = PsychModHandler.buildSongWithPreloaded(songId, rawFiles);
          if (built == null) return;

          SongRegistry.instance.applyLoadedPsychSong(built);
          if (!psychDetailDestroyed) psychDetailRefreshPending = true;
        });
      });
    });
    #end
  }

  function isPsychDetailRequestCurrent(requestId:Int, songId:String):Bool
  {
    if (psychDetailDestroyed || requestId != psychDetailRequestId) return false;
    final data:Null<FreeplaySongData> = currentCapsule?.freeplayData;
    return data != null && data.songId == songId;
  }

  /**
   * 组装面板要显示的字段。拿不到这个难度的数据时返回 `null`（面板会切到错误状态）。
   */
  function buildChartInfo(data:FreeplaySongData):Null<FreeplayChartInfo>
  {
    try
    {
      final song:Song = data.data;
      final diff:Null<SongDifficulty> = song.getDifficulty(currentDifficulty, currentVariation);

      if (diff == null) return null;

      final score:Null<SaveScoreData> = Save.instance.getSongScore(song.id, currentDifficulty, currentVariation);

      var bestRank:String = '';
      if (score != null)
      {
        final rank:Null<ScoringRank> = Save.instance.getSongRank(song.id, currentDifficulty, currentVariation);
        bestRank = rankLabel(rank);
      }

      final icon:
        {id:String, isPlayer:Bool} = resolveCharacterIcon(diff, data);

      return {
        songId: song.id,
        variation: diff.variation ?? currentVariation,
        title: data.fullSongName,
        artist: (song.songArtist != null
          && song.songArtist.length > 0
          && song.songArtist != Constants.DEFAULT_ARTIST) ? song.songArtist : L10n.t('freeplay.ui_未知曲师_3c7a12'),
        charter: (diff.charter != null && diff.charter.length > 0) ? diff.charter : L10n.t('freeplay.ui_未知谱师_8d4f21'),
        difficulty: currentDifficulty,
        albumId: data.albumId,
        charIconId: icon.id,
        charIconIsPlayer: icon.isPlayer,
        charModFolder: data.modFolder,
        bpm: Std.int(diff.getStartingBPM()),
        stars: resolveDifficultyStars(diff, currentDifficulty),
        notes: 0,
        holds: 0,
        durationMs: 0,
        speed: diff.scrollSpeed,
        keys: 4,
        hasScore: score != null,
        bestScore: score?.score ?? 0,
        bestRank: bestRank,
        isNew: data.isNew
      };
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayState] 组装歌曲详情失败: $e');
      return null;
    }
  }

  /**
   * 取这首歌的对手角色 id —— 背景主色和左上角图标都看它。
   *
   * 优先对手（画面上更抢眼的是对手），没有就退到玩家，再没有就给 `dad`，
   * 保证任何一首歌都有个图标可显示。
   */
  static function resolveCharacterIcon(diff:Null<SongDifficulty>, ?data:Null<FreeplaySongData>):
    {id:String, isPlayer:Bool}
  {
    // 1. 跟歌曲行的小图标用**同一个** id：`FreeplaySongData.songCharacter` 会先看 Psych 周 JSON /
    //    lua 指定的 freeplay 图标（`songs[i][1]`），再退到谱面的对手角色。
    //    详情面板以前直接拿 `characters.opponent`，于是经常和行里的小图标不是同一张脸
    //    （lakeside：行里是 `leviatan2-pixel`，面板却是原版 `dad`）。
    final iconId:Null<String> = data?.songCharacter;
    if (iconId != null && iconId.length > 0) return {id: iconId, isPlayer: false};

    final characters = diff?.characters;

    final opponent:Null<String> = characters?.opponent;
    if (opponent != null && opponent.length > 0) return {id: opponent, isPlayer: false};

    final player:Null<String> = characters?.player;
    if (player != null && player.length > 0) return {id: player, isPlayer: true};

    return {id: 'dad', isPlayer: false};
  }

  /**
   * 难度星级（1~5）。
   *
   * 元数据里写了 `ratings` 就用它（原版谱面都有）；Psych 模组基本不写，这时按难度名兜底，
   * 免得详情面板永远是一排空星。
   */
  public static function resolveDifficultyStars(diff:Null<SongDifficulty>, difficultyId:String):Int
  {
    final rating:Int = diff?.difficultyRating ?? 0;
    if (rating > 0) return rating;

    final id:String = (difficultyId ?? '').toLowerCase();

    if (id.indexOf('nightmare') >= 0) return 5;
    if (id.indexOf('erect') >= 0 || id.indexOf('hard') >= 0) return 4;
    if (id.indexOf('normal') >= 0) return 3;
    if (id.indexOf('easy') >= 0) return 2;

    return 3;
  }

  static function songIdOf(data:FreeplaySongData):String
  {
    try
    {
      return data.data.id;
    }
    catch (e:Dynamic)
    {
      return '';
    }
  }

  static function rankLabel(rank:Null<ScoringRank>):String
  {
    if (rank == null) return '';

    // `ScoringRank` 是 enum abstract，常量不能当 switch 的 case 用，只能 if 链。
    if (rank == ScoringRank.PERFECT_GOLD) return 'P';
    if (rank == ScoringRank.PERFECT) return 'S';
    if (rank == ScoringRank.EXCELLENT) return 'A';
    if (rank == ScoringRank.GREAT) return 'B';
    if (rank == ScoringRank.GOOD) return 'C';
    if (rank == ScoringRank.SHIT) return 'D';

    return '';
  }

  /**
   * 延迟解析谱面统计。
   *
   * 选歌停下来 0.3 秒才真正读盘：手机上一路滑动列表时不会连着解析几十个 JSON，
   * 停下来看哪首就只解析那一首。
   */
  function scheduleChartStats(cacheKey:String, data:FreeplaySongData, info:FreeplayChartInfo):Void
  {
    cancelPendingChartStats();

    if (cacheKey == null || cacheKey.length == 0) return;

    pendingChartStats = new FlxTimer().start(0.3, function(_)
    {
      pendingChartStats = null;

      final stats = loadChartStats(data);
      if (stats == null) return;

      chartStatsCache.set(cacheKey, stats);

      // 这期间玩家可能已经切走了，别把旧数据糊到新歌上。
      if (detailPanel != null && panelStatKey == cacheKey)
      {
        detailPanel.showChartStats(stats.notes, stats.holds, stats.durationMs, stats.speed, stats.keys, info.bpm);
      }
    });
  }

  function cancelPendingChartStats():Void
  {
    if (pendingChartStats != null)
    {
      pendingChartStats.cancel();
      pendingChartStats = null;
    }
  }

  /**
   * 读出这个难度的音符数 / 长按数 / 时长。
   *
   * V-Slice 的歌在 Freeplay 里是没有加载过谱面的（`SongDifficulty.notes` 是空的），
   * 得现解析一次 chart 文件；Psych mod 的歌反过来，谱面早在导入时就装好了。
   * 两条路都失败就返回 `null`，面板显示 `--`。
   */
  function loadChartStats(data:FreeplaySongData):Null<ChartStats>
  {
    try
    {
      final song:Song = data.data;
      final diff:Null<SongDifficulty> = song.getDifficulty(currentDifficulty, currentVariation);

      if (diff == null) return null;

      var noteData:Array<SongNoteData> = diff.notes;

      if (noteData == null || noteData.length == 0)
      {
        // 现解析：只取音符数组，不写回 Song，避免影响后续进游戏时的谱面缓存状态。
        #if sys
        final version = SongRegistry.instance.fetchEntryChartVersion(song.id, currentVariation);
        if (version != null)
        {
          final chart:Null<SongChartData> = SongRegistry.instance.parseEntryChartDataWithMigration(song.id, currentVariation, version);
          final parsed:Null<Array<SongNoteData>> = chart?.getNotes(currentDifficulty);
          if (parsed != null) noteData = parsed;
        }
        #end
      }

      if (noteData == null) noteData = [];

      var holds:Int = 0;
      var lastTime:Float = 0;

      for (note in noteData)
      {
        if (note == null) continue;
        if (note.length > 0) holds++;
        if (note.time > lastTime) lastTime = note.time;
      }

      return {
        notes: noteData.length,
        holds: holds,
        durationMs: lastTime,
        speed: diff.scrollSpeed,
        keys: 4
      };
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayState] 解析谱面统计失败: $e');
      return null;
    }
  }

  /** 更新右侧搜索框下方的谱面数量（截图里的 “27 charts”）。 */
  function updateChartCount():Void
  {
    if (chartCountText == null) return;

    final count:Int = Std.int(Math.max(0, currentFilteredSongs.length - 1));
    chartCountText.text = L10n.t('freeplay.ui_charts_4c1e2a', [count]);
  }

  /**
   * 刷新当前选中项的面板文字（难度切换后调用，选中的歌没变但难度变了）。
   */
  /**
   * 播放当前歌曲的选歌预览。
   *
   * 外面这层 try/catch 不是防御性冗余：mod 的音频符号解析成空路径时，lime 的
   * `HTTPRequest.load` 里那个 onError 会踩 `errorResponse.responseData` 的空引用
   * （栈：`lime/net/HTTPRequest.hx#111` ← `Future.hx#159` ← `AudioBuffer.hx#368`
   * ← `polymod/backends/LimeBackend.hx#770`），而且因为 Future 早已是错误态，
   * 监听是**同步**触发的 —— 所以能被 here 捕获。
   * 选歌时少一段预览不值得让整个选歌界面崩掉，静音继续就行。
   */
  public function playCurSongPreview(?daSongCapsule:SongMenuItem):Void
  {
    try
    {
      playCurSongPreviewImpl(daSongCapsule);
    }
    catch (error:Dynamic)
    {
      trace('[Freeplay] 预览音频加载失败，已静音：${Std.string(error)}');
    }
  }

  function playCurSongPreviewImpl(?daSongCapsule:SongMenuItem):Void
  {
    if (daSongCapsule == null) daSongCapsule = currentCapsule;

    var previewVolume:Float = 0.7;
    if (dj != null) previewVolume *= dj.getMusicPreviewMult();

    clearPreviews();

    if (FlxG.sound.music != null) FlxG.sound.music.stop();

    if (curSelected == 0)
    {
      previewPosOffset = 0;
      FunkinSound.playMusic('freeplayRandom', {
        startingVolume: 0.0,
        overrideExisting: true,
        restartTrack: false
      });
      if (FlxG.sound.music != null)
      {
        FlxG.sound.music.fadeIn(2, 0, previewVolume);

        // 随机曲目这条分支没有 onLoad 回调，等音频通道建好再挂频谱分析。
        FlxTimer.wait(0.2, function() backdrop?.attachMusic(FlxG.sound.music));
      }
    }
    else
    {
      // Make sure the player is still hovering over the song we want to load preview for
      if (!daSongCapsule.selected) return;
      var previewSong:Null<Song> = daSongCapsule?.freeplayData?.data;
      if (previewSong == null) return;

      // Check if character-specific difficulty exists
      var songDifficulty:Null<SongDifficulty> = previewSong.getDifficulty(currentDifficulty, currentVariation);

      var baseInstrumentalId:String = previewSong.getBaseInstrumentalId(currentDifficulty, songDifficulty?.variation ?? Constants.DEFAULT_VARIATION) ?? '';
      var altInstrumentalIds:Array<String> = previewSong.listAltInstrumentalIds(currentDifficulty,
        songDifficulty?.variation ?? Constants.DEFAULT_VARIATION) ?? [];
      var instSuffix:String = baseInstrumentalId;
      #if FEATURE_DEBUG_FUNCTIONS
      if (altInstrumentalIds.length > 0 && FlxG.keys.pressed.CONTROL)
      {
        instSuffix = altInstrumentalIds[0];
      }
      #end
      instSuffix = (instSuffix != '') ? '-$instSuffix' : '';

      // 预览音频不带时间轴，playMusic 里 mapTimeChanges 关着；手动把这首歌的 BPM 表映射进
      // Conductor，让菜单 bump 跟预览音乐的真实节拍对齐。
      var previewMusicData = SongRegistry.instance.parseMusicData(previewSong.id);
      if (previewMusicData != null)
      {
        Conductor.instance.mapTimeChanges(previewMusicData.timeChanges);
      }

      // trace('Attempting to play partial preview: ${previewSong.id}:${instSuffix}');

      FunkinSound.playMusic(previewSong.id, {
        startingVolume: 0.0,
        overrideExisting: true,
        restartTrack: false,
        mapTimeChanges: false, // The music metadata is not alongside the audio file so this won't work.
        pathsFunction: INST,
        suffix: instSuffix,
        partialParams: {
          loadPartial: true,
          start: daSongCapsule?.freeplayData?.previewStartTime,
          end: daSongCapsule?.freeplayData?.previewEndTime
        },
        onLoad: function()
        {
          FlxG.sound.music.fadeIn(2, 0, previewVolume);

          // 音轨就绪：把频谱分析挂到这条预览曲上，背景的条子才开始跳。
          // 换歌时会重新走一遍这里，旧的分析器跟着旧音轨一起丢掉。
          backdrop?.attachMusic(FlxG.sound.music);

          // 预览按 (previewStart..previewEnd) 百分比截取：片段时长 /(end-start) = 整曲时长，
          // 起点 ms = 整曲时长 × start。补进 Conductor 后节拍即对齐整曲时间轴。
          var prevStart:Float = daSongCapsule?.freeplayData?.previewStartTime ?? 0;
          var prevEnd:Float = daSongCapsule?.freeplayData?.previewEndTime ?? 1;
          var span:Float = prevEnd - prevStart;
          previewPosOffset = (span > 0 && span < 1) ? (FlxG.sound.music.length * prevStart / span) : 0;

          var fadeStart:Float = (FlxG.sound.music.length / 1000) - 2;

          previewTimers.push(new FlxTimer().start(fadeStart, function(_)
          {
            FlxG.sound.music.fadeOut(2, 0);
          }));

          previewTimers.push(new FlxTimer().start(FlxG.sound.music.length / 1000, function(_)
          {
            playCurSongPreview();
          }));
        },
      });
      if (songDifficulty != null)
      {
        Conductor.instance.mapTimeChanges(songDifficulty.timeChanges);
      }
    }
  }

  public function clearPreviews()
  {
    for (timer in previewTimers)
    {
      if (timer != null) timer.cancel();
    }

    previewTimers = [];
    previewPosOffset = 0;
  }

  /**
   * 背景在简化后固定为 `menuBG`，切歌不再换整屏美术。
   *
   * 保留这个空实现是为了不打断脚本（Psych 的 `freeplay` 相关脚本可能会调）。
   */
  public function switchBackingImage(?freeplaySongData:FreeplaySongData):Void
  {
  }

  /**
   * 内容层是否可玩：至少能解析出默认可玩角色。
   *
   * 内容全部在基础内容包（`mods/basegame`）里。包没装 / 被关掉时，连 `bf` 的角色 JSON 都不存在，
   * `PlayerRegistry` 查表必然返回 `null` —— 这时构造 Freeplay 会在 `new()` 里抛异常，异常一路冒到
   * `FlxGame`，表现就是「点 Freeplay 游戏直接消失」。所以**每个入口**都要先过这一关。
   */
  public static function hasContent():Bool
  {
    // 第三方模组自带的歌**不需要**基础内容包：谱面 / 音频 / 角色 / 舞台都在模组里，
    // `PlayerRegistry` 还会给默认角色造一个兜底档案（`PlayableCharacter.createFallback`），
    // 所以这里只要求「有歌可放」。以前只看默认角色，包一卸载 Freeplay 就整个进不去，
    // 连装好的模组也一起被锁在门外。
    if (!funkin.modding.BaseGameHandler.hasAnyPlayableContent()) return false;

    // 真正构造 Freeplay 需要那个兜底/默认可玩角色；两个条件都满足才允许入口。
    return PlayerRegistry.instance.fetchEntry(Constants.DEFAULT_CHARACTER) != null;
  }

  /**
   * Build an instance of `FreeplayState` that is above the `MainMenuState`.
   * @return The MainMenuState with the FreeplayState as a substate.
   */
  public static function build(?params:FreeplayStateParams, ?stickers:StickerSubState):MusicBeatState
  {
    // Since CUTOUT_WIDTH is static it might retain some old inccrect values so we update it before loading freeplay
    CUTOUT_WIDTH = FullScreenScaleMode.gameCutoutSize.x / 1.5;
    var result:MainMenuState;
    result = new MainMenuState(true);
    // 没有内容时只回主菜单，不挂 Freeplay 子状态（挂上去就会在构造函数里炸）。
    if (hasContent())
    {
      result.openSubState(new FreeplayState(params, stickers));
      result.persistentUpdate = false;
      result.persistentDraw = true;
    }
    return result;
  }

  function favoriteSong():Void
  {
    var selectedCapsule = currentCapsule;
    var targetSong = selectedCapsule?.freeplayData;
    if (targetSong != null)
    {
      var isFav = targetSong.toggleFavorite();
      if (isFav)
      {
        selectedCapsule.favIcon.visible = true;
        selectedCapsule.favIconBlurred.visible = true;
        selectedCapsule.favIcon.animation.play('fav');
        selectedCapsule.favIconBlurred.animation.play('fav');
        FunkinSound.playOnce(Paths.sound('fav'), 1);
        selectedCapsule.checkClip();
        selectedCapsule.selected = true; // set selected again, so it can run its getter function to initialize movement
        selectedCapsule.updateSelected();
        uiStateMachine.transition(Interacting);

        selectedCapsule.layoutSuspended = true;
        FlxTween.tween(selectedCapsule, {y: selectedCapsule.y - 5}, 0.1, {ease: FlxEase.expoOut});

        FlxTween.tween(selectedCapsule, {y: selectedCapsule.y + 5}, 0.1, {
          ease: FlxEase.expoIn,
          startDelay: 0.1,
          onComplete: function(_)
          {
            selectedCapsule.layoutSuspended = false;
            uiStateMachine.transition(Idle);
          }
        });
      }
      else
      {
        selectedCapsule.favIcon.animation.play('fav', true, true, 9);
        selectedCapsule.favIconBlurred.animation.play('fav', true, true, 9);
        FunkinSound.playOnce(Paths.sound('unfav'), 1);
        new FlxTimer().start(0.2, _ ->
        {
          selectedCapsule.favIcon.visible = false;
          selectedCapsule.favIconBlurred.visible = false;
          selectedCapsule.checkClip();
          selectedCapsule.selected = true; // set selected again, so it can run its getter function to initialize movement
          selectedCapsule.updateSelected();
        });

        uiStateMachine.transition(Interacting);
        selectedCapsule.layoutSuspended = true;
        FlxTween.tween(selectedCapsule, {y: selectedCapsule.y + 5}, 0.1, {ease: FlxEase.expoOut});
        FlxTween.tween(selectedCapsule, {y: selectedCapsule.y - 5}, 0.1, {
          ease: FlxEase.expoIn,
          startDelay: 0.1,
          onComplete: function(_)
          {
            selectedCapsule.layoutSuspended = false;
            uiStateMachine.transition(Idle);
          }
        });
      }
    }
  }
}

/**
 * The difficulty selector arrows to the left and right of the difficulty.
 */
@:nullSafety
class DifficultySelector extends FlxSprite
{
  var controls:Controls;
  var uiStateMachine:UIStateMachine;
  var whiteShader:PureColor;

  #if FEATURE_TOUCH_CONTROLS
  var pressed:Bool = false;
  #end

  public function new(x:Float, y:Float, flipped:Bool, controls:Controls, ?styleData:FreeplayStyle, uiStateMachine:UIStateMachine)
  {
    super(x, y);
    this.controls = controls;
    this.uiStateMachine = uiStateMachine;
    this.whiteShader = new PureColor(FlxColor.WHITE);
    this.whiteShader.colorSet = true;

    this.frames = Paths.getSparrowAtlas(styleData?.getSelectorAssetKey() ?? "freeplay/freeplaySelector");
    animation.addByPrefix('shine', 'arrow pointer loop', 24);
    animation.play('shine');

    @:nullSafety(Off) this.shader = null;
    this.flipX = flipped;
  }

  override function update(elapsed:Float):Void
  {
    if (!uiStateMachine.canInteract()) return;

    if (flipX && controls.UI_RIGHT_P) moveShitDown();
    if (!flipX && controls.UI_LEFT_P) moveShitDown();
    super.update(elapsed);
  }

  #if FEATURE_TOUCH_CONTROLS
  public function setPress(press:Bool):Void
  {
    if (!press)
    {
      scale.x = scale.y = 1;
      @:nullSafety(Off) this.shader = null;
      updateHitbox();
    }
    else
    {
      offset.y = -5;
      this.shader = whiteShader;
      scale.x = scale.y = 0.5;
    }

    pressed = press;
  }

  override function updateHitbox()
  {
    super.updateHitbox();
    width *= 1.5;
    height *= 1.5;
  }
  #end

  function moveShitDown():Void
  {
    offset.y -= 5;
    scale.x = scale.y = 0.5;

    this.shader = whiteShader;

    new FlxTimer().start(2 / 24, function(tmr)
    {
      scale.x = scale.y = 1;
      @:nullSafety(Off) this.shader = null;
      updateHitbox();
    });
  }
}

/**
 * 一首歌某个难度的谱面统计，只用于左侧详情弹窗（`FreeplayState.loadChartStats` 的产物）。
 */
typedef ChartStats =
{
  var notes:Int;
  var holds:Int;
  var durationMs:Float;
  var speed:Float;
  var keys:Int;
}

/**
 * Structure for the current song filter.
 */
typedef SongFilter =
{
  var filterType:FilterType;
  var ?filterData:Dynamic;
}

/**
 * Possible types to use for the song filter.
 */
enum abstract FilterType(String)
{
  /**
   * Filter to songs which start with a string
   */
  public var STARTSWITH;

  /**
   * Filter to songs which match a regular expression
   */
  public var REGEXP;

  /**
   * Filter to songs whose name, id or artist contains a string, case-insensitively.
   * Used by the freeplay search box; unlike `STARTSWITH` it matches anywhere in the name.
   */
  public var SEARCH;

  /**
   * Filter to songs which are favorited
   */
  public var FAVORITE;

  /**
   * Filter to all songs
   */
  public var ALL;
}

/**
 * Data about a specific song in the freeplay menu.
 */
@:nullSafety
class FreeplaySongData
{
  /**
   * We used to have a billion fields, but this SongMetadata variable should be all we need
   * to be able to get most information about an available song.
   * For example, you can get the artist via `data.songArtist`
   *
   * You can usually get various other particulars of a specific difficulty/variation by
   * using data.getDifficulty(), and inputting specifics on your difficulty, variations, etc.
   * See the getters here for songCharacter, fullSongName, and songStartingBpm for examples.
   *
   * @see Song
   */
  public var data(get, never):Song;

  function get_data():Song
  {
    // This looks jank but the haxe compiler is on crack or something so 2 `privateAccess` lines are needed for some reason
    @:privateAccess
    var song:Null<Song> = SongRegistry.instance.fetchEntry(songId, {variation: curVariation});
    @:privateAccess
    if (song == null) throw 'Song entry not found for id: $songId with variation: ${curVariation}';

    return song;
  }

  /**
   * The current variation to use in various property functions.
   */
  var curVariation(get, never):String;

  /**
   * The level id of the song, useful for sorting from week1 -> week 7 + weekend1
   * and for properly loading PlayStatePlaylist for preloading on web
   */
  public var levelId(get, never):Null<String>;

  function get_levelId():Null<String>
  {
    return _levelId;
  }

  var _levelId:String;

  /**
   * 这首歌的 id（`Song.id`）。
   *
   * `public`：来源分页（`ContentSourceUtil.songSource()`）要按 id 判定归属，
   * 走 `songIdOf()` 那条路会为每首歌拉一次 `SongRegistry.fetchEntry()`。
   */
  public final songId:String;

  /**
   * The start time of this song's preview in Freeplay (in range 0 - 1)
   */
  public var previewStartTime(get, never):Float;

  /**
   * The end time of this song's preview in Freeplay (in range 0 - 1)
   */
  public var previewEndTime(get, never):Float;

  /**
   * Whether or not the song has been favorited.
   */
  public var isFav(get, never):Bool;

  /**
   * Whether the player has seen/played this song before within freeplay
   */
  public var isNew(get, never):Bool;

  /**
   * The default opponent for the song.
   * Does the getter stuff for you depending on your current (or rather, rememberd) variation and difficulty.
   */
  public var songCharacter(get, never):String;

  /**
   * The full song name, dynamically generated depending on your current (or rather, rememberd) variation and difficulty.
   */
  public var fullSongName(get, never):String;

  /**
   * The song's id and variation, combined with a colon. Dynamically generated depending on your current (or rather, rememberd) variation and difficulty.
   */
  public var idAndVariation(get, never):String;

  /**
   * The starting BPM of the song, dynamically generated depending on your current (or rather, rememberd) variation and difficulty.
   */
  public var songStartingBpm(get, never):Float;

  public var difficultyRating(get, never):Int;

  public var scoringRank(get, never):Null<ScoringRank>;

  /**
   * 这首歌当前难度/变体所属的相册 id（`SongDifficulty.album`）。
   *
   * Freeplay 的卡片封面就是从这里取的；Psych mod 的歌通常没有这个字段，这时返回 `null`，
   * 卡片就保持原来的纯色屏幕。
   */
  public var albumId(get, never):Null<String>;

  function get_albumId():Null<String>
  {
    final id:String = data.getAlbumId(FreeplayState.rememberedDifficulty, curVariation);
    return (id == null || id.length == 0) ? null : id;
  }

  public var instance:FreeplayState;

  /**
   * 这首歌来自哪个 mod（Psych 的 `PsychSong.modFolder`）；原版歌为 `null`。
   *
   * 挑角色图标时要按「正在播放的 mod」找：模组 A 的歌里 `bf` 就该用 A 自己的
   * `icon-bf.png`，A 里没有才回退游戏包的，而不是去捡模组 B 的同名图标。
   */
  public var modFolder(get, never):Null<String>;

  function get_modFolder():Null<String>
  {
    return PsychModHandler.psychSongModFolder(songId);
  }

  public function new(songId:String, levelData:Level, instance:FreeplayState)
  {
    this.songId = songId;
    _levelId = levelData.id;
    this.instance = instance;
  }

  /**
   * Toggle whether or not the song is favorited, then flush to save data.
   * @return Whether or not the song is now favorited.
   */
  public function toggleFavorite():Bool
  {
    if (isFav)
    {
      Save.instance.unfavoriteSong(idAndVariation);
    }
    else
    {
      Save.instance.favoriteSong(idAndVariation);
    }
    return isFav;
  }

  function updateValues(variations:Array<String>):Void
  {
    // this.isNew = song.isSongNew(suffixedDifficulty);
  }

  function get_idAndVariation()
  {
    return '${data.id}:${curVariation}';
  }

  function get_isFav():Bool
  {
    return Save.instance.isSongFavorited(idAndVariation);
  }

  public function isDifficultyNew(difficulty:String):Bool
  {
    // grabs a specific difficulty's new status. used for the difficulty dots.

    return data.isSongNew(difficulty, curVariation);
  }

  function get_previewStartTime():Float
  {
    @:privateAccess final _metadata = data._metadata;

    var prevStart:Float = _metadata.get(curVariation)?.playData?.previewStart ?? Constants.DEFAULT_PREVIEW_START_TIME;
    final prevEnd:Float = _metadata.get(curVariation)?.playData?.previewEnd ?? Constants.DEFAULT_PREVIEW_END_TIME;

    if (prevStart >= prevEnd || prevStart > 1)
    {
      prevStart = Constants.DEFAULT_PREVIEW_START_TIME;
    }

    return prevStart;
  }

  function get_previewEndTime():Float
  {
    @:privateAccess final _metadata = data._metadata;

    final prevStart:Float = _metadata.get(curVariation)?.playData?.previewStart ?? Constants.DEFAULT_PREVIEW_START_TIME;
    var prevEnd:Float = _metadata.get(curVariation)?.playData?.previewEnd ?? Constants.DEFAULT_PREVIEW_END_TIME;

    if (prevStart >= prevEnd || prevEnd > 1)
    {
      prevEnd = Constants.DEFAULT_PREVIEW_END_TIME;
    }

    return prevEnd;
  }

  function get_isNew():Bool
  {
    // We use a slightly different manner to get the new status of a song than the other getters here
    // `isSongNew()` only takes a single variation, and it's data that isn't accessible via the Song data/metadata
    // it's stored in the song .hxc script in a function that overrides `isSongNew()`
    // and is only accessible with the correct valid variation inputs

    return data.isSongNew(FreeplayState.rememberedDifficulty, curVariation);
  }

  function get_songCharacter():String
  {
    // A Psych Engine week declares its freeplay icon in the week JSON itself
    // (`weeks/*.json` -> `songs[i][1]`), and that is the icon Psych shows. Prefer it over the
    // chart's opponent character: the two disagree often (a song can fight one character but use
    // another character's icon in the menus), and the week's icon is the one the mod author drew
    // a capsule picture for. Falls through to the normal V-Slice lookup for everything else.
    // `PsychModHandler.PsychSong` (module-relative) does not resolve here: `PsychModHandler` is a
    // module whose main type shares its name, so the two-segment path is read as "static field of
    // the class" rather than "type inside the module". Spell the module path out instead, the same
    // way `PsychLuaManager` does.
    final psychEntry:Null<funkin.modding.PsychModHandler.PsychSong> = PsychModHandler.psychSongs.get(songId);
    final psychIcon:Null<String> = psychEntry?.icon;
    if (psychIcon != null && psychIcon.length > 0) return psychIcon;

    var variations:Array<String> = data.getVariationsByCharacterId(FreeplayState.rememberedCharacterId);
    return data.getDifficulty(FreeplayState.rememberedDifficulty, null, variations)?.characters.opponent ?? '';
  }

  function get_fullSongName():String
  {
    var variations:Array<String> = data.getVariationsByCharacterId(FreeplayState.rememberedCharacterId);

    return data.getDifficulty(FreeplayState.rememberedDifficulty, null, variations)?.songName ?? data.songName;
  }

  function get_songStartingBpm():Float
  {
    var variations:Array<String> = data.getVariationsByCharacterId(FreeplayState.rememberedCharacterId);

    return data.getDifficulty(FreeplayState.rememberedDifficulty, null, variations)?.getStartingBPM() ?? 0;
  }

  function get_difficultyRating():Int
  {
    var variations:Array<String> = data.getVariationsByCharacterId(FreeplayState.rememberedCharacterId);
    var diff = data.getDifficulty(FreeplayState.rememberedDifficulty, null, variations);

    // 跟详情面板同一套兜底：Psych 模组的谱面元数据基本不写 `ratings`。
    return FreeplayState.resolveDifficultyStars(diff, FreeplayState.rememberedDifficulty);
  }

  function get_scoringRank():Null<ScoringRank>
  {
    return Save.instance.getSongRank(data.id, FreeplayState.rememberedDifficulty, curVariation);
  }

  function get_curVariation():String
  {
    // Temporarily fetch the song to check for the first valid variation of it.
    // For example if the current character is bf, for songs such as darnell we want to use the 'bf' variation instead of 'normal'.
    var song:Null<Song> = SongRegistry.instance.fetchEntry(songId);
    if (song == null) throw 'Song entry not found for id: $songId';

    var variations:Array<String> = song.getVariationsByCharacterId(FreeplayState.rememberedCharacterId);
    var variation:Null<String> = song.getFirstValidVariation(FreeplayState.rememberedDifficulty, null, variations);
    variation ??= Constants.DEFAULT_VARIATION;

    return variation;
  }
}

/**
 * Parameters used to initialize the FreeplayState.
 */
typedef FreeplayStateParams =
{
  ?character:String,
  ?fromCharSelect:Bool,
  ?fromResults:FromResultsParams,
};

/**
 * A set of parameters for transitioning to the FreeplayState from the ResultsState.
 */
typedef FromResultsParams =
{
  /**
   * The previous rank the song hand, if any. Null if it had no score before.
   */
  var ?oldRank:ScoringRank;

  /**
   * Whether or not to play the rank animation on returning to freeplay.
   */
  var playRankAnim:Bool;

  /**
   * The new rank the song has.
   */
  var newRank:ScoringRank;

  /**
   * The song ID to play the animation on.
   */
  var songId:String;

  /**
   * The difficulty ID to play the animation on.
   */
  var difficultyId:String;
};

/**
 * The map storing information about the exit movers.
 */
typedef ExitMoverData = Map<Array<FlxSprite>, MoveData>;

/**
 * The data for an exit mover.
 */
typedef MoveData =
{
  var ?x:Float;
  var ?y:Float;
  var ?speed:Float;
  var ?wait:Float;
}
