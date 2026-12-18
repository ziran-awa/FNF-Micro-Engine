package funkin.ui.freeplay;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.Preferences;
import funkin.ui.freeplay.components.DifficultySprite;
import funkin.util.TouchUtil;

/**
 * 歌曲信息字段的显示名，避免 FreeplayState 与面板互相依赖内部类型。
 */
typedef FreeplayChartInfo =
{
  /** 歌名（已按难度/变体拼好，例如 `Bopeebo (Erect)`）。 */
  var title:String;

  /** 曲师。 */
  var artist:String;

  /** 谱师。 */
  var charter:String;

  /** 当前难度 id（`easy` / `normal` / `hard` / `erect` …）。 */
  var difficulty:String;

  /** 相册 id，用于左上角的封面缩略图；没有专辑时为 `null`。 */
  var albumId:Null<String>;

  /**
   * 对手角色 id。
   *
   * 左上角那个方块现在放的是角色图标（`icons/icon-<id>.png`），不是相册封面 ——
   * 相册封面在 Freeplay 里往往和曲子对不上，角色的脸更有辨识度。
   */
  var charIconId:String;

  /**
   * `charIconId` 是不是玩家位。
   *
   * 只影响「角色没写血量色、图标里也提不出颜色」时的兜底色：玩家绿、对手红。
   */
  var charIconIsPlayer:Bool;

  /**
   * 这首歌来自哪个 mod（Psych 的 `PsychSong.modFolder`），原版歌为 `null`。
   *
   * 图标要按「播放中的 mod」找：模组 A 的歌里 `bf` 就该用 A 自己的 `icon-bf.png`，
   * 找不到才回退游戏包，而不是去捡模组 B 的同名图标。
   */
  var charModFolder:Null<String>;

  /** 起始 BPM。 */
  var bpm:Int;

  /**
   * 这个难度的星级（`SongDifficulty.difficultyRating`，1~5 星，部分谱面会超过 5）。
   *
   * 原来是跟着相册封面一起显示的，相册浮层在 Nova 布局里被关掉后就没地方看了，
   * 现在画在难度胶囊右边。
   */
  var stars:Int;

  /** 该难度的音符总数。 */
  var notes:Int;

  /** 该难度的长按（hold）音符数。 */
  var holds:Int;

  /** 最后一次击打的时间，用来当曲长（毫秒）。 */
  var durationMs:Float;

  /** 谱面滚动速度（`SongDifficulty.scrollSpeed`）。 */
  var speed:Float;

  /** 键数（原版固定 4 键）。 */
  var keys:Int;

  /** 是否通关过这个难度。 */
  var hasScore:Bool;

  /** 历史最高分。 */
  var bestScore:Int;

  /** 最高评级（`S` / `A` …），没通关时为空串。 */
  var bestRank:String;

  /** 这首歌是否还没被玩过（显示 NEW 徽标）。 */
  var isNew:Bool;
}

/**
 * Freeplay 左侧的歌曲详情「弹窗」。
 *
 * 仿 NovaFlare Engine 的选歌界面：一块半透明深色圆角面板浮在背景上，标题栏放封面与歌名，
 * 下面依次是统计（音符 / 时长 / BPM）、成绩、四条数值条，最后是本地回放区域。
 *
 * 面板本身不知道 `FreeplaySongData`、`Song` 这些东西，只吃一个 {@link FreeplayChartInfo}，
 * 这样 FreeplayState 那边取数据（要不要解析谱面、从存档读什么）与这里怎么画完全解耦。
 *
 * 图标全部来自 `assets/preload/images/warn/`：
 * - `notice`  → 音符数
 * - `unknown` → 时长 / 没有回放时的占位
 * - `news`    → BPM、以及没玩过的歌的 NEW 徽标
 * - `error`   → 没有谱面 / 读取失败
 */
class FreeplayDetailPanel extends FlxSpriteGroup
{
  static final FONT:String = Paths.UI_FONT_PATH;

  // ---- 配色 ----
  static inline final PANEL_COLOR:Int = 0xE3141B33;
  static inline final PANEL_BORDER:Int = 0x33FFFFFF;
  static inline final HEADER_COLOR:Int = 0x591E2C55;
  static inline final TEXT_MAIN:Int = 0xFFFFFFFF;
  static inline final TEXT_SOFT:Int = 0xFFB4C6E6;
  static inline final TEXT_DIM:Int = 0xFF8FA3C8;
  static inline final TEXT_FAINT:Int = 0xFF6C7FA5;
  static inline final TRACK_COLOR:Int = 0x3DFFFFFF;

  // ---- 布局 ----
  static inline final PAD:Float = 24;

  /** 面板四角圆角。 */
  static inline final RADIUS:Int = 16;

  /** 封面缩略图尺寸。 */
  static inline final THUMB_SIZE:Int = 72;

  /** 图标本体比方块小一圈，方块的圆角才不会把耳朵切掉。 */
  static inline final THUMB_INNER:Int = 60;

  public final panelWidth:Int;
  public final panelHeight:Int;

  var albumThumb:FlxSprite;
  var albumThumbFallback:FlxSprite;

  /** 标题栏底板 / 图标描边：换色时要重画，所以留字段。 */
  var headerBg:FlxSprite;
  var thumbBorder:FlxSprite;

  /**
   * 当前主色调（角色图标的血量色）。`-1` 表示还没设过 —— 用 `-1` 而不是默认色，
   * 是为了让第一次 `setAccent()` 一定真的刷一遍。
   */
  var accentColor:Int = -1;

  var titleText:FlxText;
  var artistText:FlxText;

  var diffArt:Null<DifficultySprite>;

  /**
   * 难度贴图找不到时（自定义难度常常没有美术）退回的难度名文字。
   */
  var diffLabel:Null<FlxText>;

  /**
   * 难度贴图右边的星级。
   *
   * 现在是 `microui/freeplay/star` + `bluestar` 拼出来的 10 槽位星条（{@link MicrouiStars}），
   * 不再是游戏自带那张「星数递增」的 `freeplay/freeplayStars` 图集 —— 那张图在 Nova 这套
   * 深色面板上又黄又糊，而且每帧尺寸不一样，缩放后还会错位。
   */
  var diffStars:Null<MicrouiStars>;

  var statTexts:Array<FlxText> = [];

  var scoreIcon:FlxSprite;
  var scoreText:FlxText;

  var newBadge:FlxSprite;

  var barValues:Array<FlxText> = [];
  var barCaptions:Array<FlxText> = [];
  var barTracks:Array<FlxSprite> = [];
  var barFills:Array<FlxSprite> = [];

  var replayTitle:FlxText;
  var replayChips:Array<FlxSprite> = [];
  var replayChipTexts:Array<FlxText> = [];
  var replayEmptyIcon:FlxSprite;
  var replayEmptyText:FlxText;

  var hintText:FlxText;

  // ---- 歌曲设置入口 ----
  // 「滚动速度」那一行的右侧是一个「设置」胶囊，点开 `SongSettingsSubState` 调**这一首**的速度。
  // 面板只负责画和报告点击，弹窗与存档由 FreeplayState 接 `onOpenSettings`。

  /** 点了「设置」时的回调。 */
  public var onOpenSettings:Null<Void->Void> = null;

  /**
   * 画这个面板的那台相机（Freeplay 的 `funnyCam`）。
   *
   * 触摸判定必须用它：面板里的子对象自己没有 `cameras` 列表，`sprite.camera` 会退回到
   * 全局默认相机（主菜单那台），两者位置/缩放都不一样，判定就会整片偏掉。
   * 由 `FreeplayState.createNovaDetailPanel()` 赋值。
   */
  public var assignedCamera:Null<FlxCamera> = null;

  var speedEntryBtn:FlxSprite;
  var speedEntryText:FlxText;

  /** 当前这首歌的滚动速度倍率，画在数值条那一行（`1.0  ×1.20`）。 */
  var speedMultiplier:Float = 1.0;

  /** 当前这一行的谱面原速（`SongDifficulty.scrollSpeed`），调倍率时用来重画那一行。 */
  var lastChartSpeed:Float = 0;

  /** 「滚动速度」在 {@link BAR_DEFS} 里的下标。 */
  static inline final SPEED_ROW:Int = 2;

  /** 「设置」胶囊的尺寸；数值文字右侧要让出这么宽。 */
  static inline final SPEED_ENTRY_W:Int = 62;
  static inline final SPEED_ENTRY_H:Int = 20;
  static inline final SPEED_ENTRY_GAP:Float = 8;

  // ---- 面板图标：统一走 `assets/preload/images/microui/` ----
  // 以前这里引的是 `warn/notice/*` 和 `free-ui/*`，但 `assets/preload/images/warn/`
  // 早就不在源目录里了（只剩 astc 和旧构建产物），打包后大概率取不到图、只剩空图标。
  /** 最高分（奖杯）。 */
  static inline final ICON_HIGH:String = 'microui/notice/high';

  /** 未知 / 没有成绩（问号牌）。 */
  static inline final ICON_UNKNOWN:String = 'microui/notice/unknow';

  /** 出错（红叉）。 */
  static inline final ICON_ERROR:String = 'microui/notice/error';

  /** 「新歌」角标。 */
  static inline final ICON_NEWS:String = 'microui/notice/news';

  /** 统计行三个图标，顺序与 `buildStats()` 一致。 */
  static final ICON_STATS:Array<String> = ['microui/freeplay/notes', 'microui/freeplay/time', 'microui/freeplay/BPM'];

  // ---- 难度行：‹ [难度贴图] › ………… [星级贴图] ----
  // 这一行排在标题栏下面、成绩行上面（局部 y = 124）。左右箭头由 FreeplayState 的
  // `DifficultySelector` 画，位置从 {@link difficultyArrowPos} 取 —— 两边共用这一套数，
  // 才不会出现「箭头在面板里、难度图在屏幕右边」那种各画各的错位。
  //
  // 左边不能从 `PAD` 起：那里是左上角 72px 的角色图标（x 36~108），箭头压上去就糊了，
  // 所以整行从图标右边缘再让 12px 开始，正好和标题文字（x=112）对齐。

  /** 难度行的左边（局部 x，让开角色图标）。 */
  static inline final DIFF_ROW_X:Float = PAD + THUMB_SIZE + 12;

  /** 难度行的顶边（局部 y）。 */
  static inline final DIFF_ROW_Y:Float = 124;

  /** 难度贴图的目标高度（原图 ~68px，等比缩到这个高度）。 */
  static inline final DIFF_ART_H:Int = 32;

  /** 左右箭头的边长；`freeplaySelector` 原图 256px，`FreeplayState` 按这个缩。 */
  public static inline final DIFF_ARROW:Int = 36;

  /** 箭头与难度贴图之间的间距。 */
  static inline final DIFF_GAP:Int = 8;

  /** 没有难度贴图时，给文字留的宽度（也是贴图居中用的最小槽宽）。 */
  static inline final DIFF_SLOT_W:Int = 96;

  /**
   * 星级单颗星的高度。
   *
   * 从 26 降到 20：10 颗星排一排要 175px 宽，26 高度下会顶到难度贴图；20 高度下整排
   * 约 175px，正好落在「右箭头右边 → 面板右内边距」这段空位里。
   */
  static inline final STAR_ART_H:Int = 20;

  /**
   * 四条数值条的定义：标签、取值范围上限、取色。
   * 数值本身在 `showInfo()` 里填。
   */
  // ★ 这里存的是**语言包 key**，不是翻译后的文本。
  //   `static final` 在类首次加载时求值，那时 OpenFL 的 `default` 库还没注册
  //   （FreeplayDetailPanel 会被 PlayState 的静态链提前拉到），直接调 `L10n.t()`
  //   会把 key 或兜底中文**永久定格**，之后切语言也不变。
  static final BAR_DEFS:Array<{labelKey:String, max:Float, color:Int}> = [
    {labelKey: 'freeplay.ui_音符数_6019d2', max: 1000, color: 0xFF4FA3FF},
    {labelKey: 'freeplay.ui_长按音符_62ab63', max: 200, color: 0xFF59D98C},
    {labelKey: 'freeplay.ui_滚动速度_f74e45', max: 4, color: 0xFFFFA94A},
    {labelKey: 'freeplay.ui_键数_f24350', max: 9, color: 0xFFB388FF},
  ];

  /** 回放排序的四个筛选（目前只是外观，游戏还没有回放系统）。存 key，用时再翻。 */
  static final REPLAY_FILTER_KEYS:Array<String> = ['freeplay.ui_日期_4ff1e7', 'freeplay.ui_分数_b34422', 'freeplay.ui_准度_2b0e8a', 'freeplay.ui_连击_7c4880'];

  public function new(x:Float, y:Float, width:Int, height:Int)
  {
    super(x, y);

    panelWidth = width;
    panelHeight = height;

    scrollFactor.set(0, 0);

    buildChrome();
    buildHeader();
    buildStats();
    buildBars();
    buildSpeedEntry();
    buildReplays();

    // 面板不跟玩家交互，省掉每帧的子对象更新。
    active = false;
  }

  // ------------------------------------------------------------------
  // 构建
  // ------------------------------------------------------------------

  function buildChrome():Void
  {
    // 投影：三层逐渐放大、逐渐变淡的圆角矩形，比单层硬边自然，又不用跑模糊。
    for (i in 0...3)
    {
      final spread:Int = 10 + i * 8;
      final alpha:Int = Std.int(0x26 / (i + 1));
      final shadow:FlxSprite = new FlxSprite(-spread * 0.5, -spread * 0.5 + 8,
        RoundRectArt.getFill(panelWidth + spread, panelHeight + spread, RADIUS + 4, (alpha << 24)));
      shadow.active = false;
      shadow.scrollFactor.set(0, 0);
      add(shadow);
    }

    final bg:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getFill(panelWidth, panelHeight, RADIUS, PANEL_COLOR));
    bg.active = false;
    add(bg);

    final border:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getOutline(panelWidth, panelHeight, RADIUS, 1, PANEL_BORDER));
    border.active = false;
    add(border);
  }

  function buildHeader():Void
  {
    headerBg = new FlxSprite(PAD, PAD,
      RoundRectArt.getFill(panelWidth - Std.int(PAD) * 2, Std.int(THUMB_SIZE + 24), 12, HEADER_COLOR));
    headerBg.active = false;
    add(headerBg);

    final thumbX:Float = PAD + 12;
    final thumbY:Float = PAD + 12;

    // 封面位：以前贴相册封面，现在贴角色图标（底色跟着角色主色走）。
    albumThumbFallback = new FlxSprite(thumbX, thumbY, RoundRectArt.getFill(THUMB_SIZE, THUMB_SIZE, 10, 0xFFFFFFFF));
    albumThumbFallback.active = false;
    add(albumThumbFallback);

    albumThumb = new FlxSprite(thumbX, thumbY);
    albumThumb.visible = false;
    albumThumb.active = false;
    add(albumThumb);

    thumbBorder = new FlxSprite(thumbX, thumbY, RoundRectArt.getOutline(THUMB_SIZE, THUMB_SIZE, 10, 1, 0x40FFFFFF));
    thumbBorder.active = false;
    add(thumbBorder);

    final textX:Float = PAD + THUMB_SIZE + 16;
    final textWidth:Float = panelWidth - PAD - 40 - textX;

    titleText = makeText(textX, PAD + 14, 24, TEXT_MAIN);
    add(titleText);

    artistText = makeText(textX, PAD + 46, 15, TEXT_SOFT);
    add(artistText);

    buildDifficultyRow();

    // NEW 徽标（`microui/notice/news`），这首歌没被玩过时出现。
    newBadge = makeIcon(ICON_NEWS, 34);
    newBadge.x = panelWidth - PAD - 48;
    newBadge.y = PAD + 14;
    newBadge.visible = false;
    add(newBadge);

    // 成绩行：一个状态图标 + 一行说明。y 从 142 挪到 158 —— 上面那块被难度行（124~156）占了。
    // 图标默认用「未知」那个问号：进面板时成绩还没查出来，先别亮成奖杯。
    scoreIcon = makeIcon(ICON_UNKNOWN, 20);
    scoreIcon.x = PAD + 2;
    scoreIcon.y = 158;
    add(scoreIcon);

    scoreText = makeText(PAD + 30, 160, 13, TEXT_DIM);
    add(scoreText);

    // 记一下标题可用的宽度，`setText` 裁字要用。
    titleMaxWidth = textWidth;
    artistMaxWidth = textWidth;
  }

  var titleMaxWidth:Float = 400;
  var artistMaxWidth:Float = 400;

  /**
   * 难度行：`‹ [难度贴图] › ………… [星级贴图]`。
   *
   * - **难度用贴图**：以前这里是一个手画的圆角胶囊 + 文字，和游戏里那套
   *   `freeplay/freeplay<难度>` 贴图（`EASY` / `NORMAL` / `HARD` / `ERECT`，Psych 模组走
   *   `menudifficulties/<name>`）长得完全不一样。现在直接复用 `DifficultySprite`，
   *   没有贴图的自定义难度才退回难度名文字。
   * - **星级也用贴图**：`microui/freeplay/star`（白星底槽）+ `microui/freeplay/bluestar`
   *   （点亮）拼成 10 槽位星条，和歌曲栏行尾用的是同一套图。
   * - 箭头不在这一行里画：它们是 `FreeplayState` 的 `DifficultySelector`（要吃键盘/触屏输入），
   *   位置由 {@link difficultyArrowPos} 给，避免两边各算一套坐标。
   */
  function buildDifficultyRow():Void
  {
    // 难度贴图同样是外部资源（含 mod 的 `menudifficulties/`），加载失败就退回文字。
    try
    {
      diffArt = new DifficultySprite('normal');
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayDetailPanel] 难度贴图加载失败: $e');
      diffArt = null;
    }

    if (diffArt != null)
    {
      diffArt.active = false;
      diffArt.scrollFactor.set(0, 0);
      add(diffArt);
    }

    diffLabel = makeText(0, 0, 16, TEXT_MAIN);
    diffLabel.visible = false;
    add(diffLabel);

    // 星级是 `microui/freeplay/star` + `bluestar` 拼的星条，加载失败不能把整个面板拖下水 ——
    // 这一页是 Freeplay 的门面，宁可没有星星也要能选歌。
    try
    {
      diffStars = new MicrouiStars(0, 0);
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayDetailPanel] 难度星级加载失败: $e');
      diffStars = null;
    }

    if (diffStars != null)
    {
      diffStars.active = false;
      diffStars.scrollFactor.set(0, 0);
      diffStars.setStarHeight(STAR_ART_H);
      add(diffStars);
    }

    layoutDifficultyRow();
  }

  /**
   * 按难度名刷新这一行：贴图优先，没贴图就显示难度名；星级跟着难度值走。
   */
  function showDifficulty(difficulty:String, stars:Int):Void
  {
    if (diffArt != null)
    {
      // 每次切难度都会重新找一次资源，mod 的资源千奇百怪，这里崩了整页就废了。
      try
      {
        diffArt.setDifficulty(difficulty);
      }
      catch (e:Dynamic)
      {
        trace('[FreeplayDetailPanel] 难度贴图切换失败 ($difficulty): $e');
      }

      if (diffArt.hasArt)
      {
        // 等比缩到目标高度。原图高 ~68，宽窄不一（156~186），所以按高度算倍率、宽度自适应。
        final sourceHeight:Float = Math.max(1, diffArt.frameHeight);
        final factor:Float = DIFF_ART_H / sourceHeight;
        diffArt.scale.set(factor, factor);
        diffArt.updateHitbox();
        diffArt.visible = true;
      }
      else
      {
        diffArt.visible = false;
      }
    }

    if (diffLabel != null)
    {
      final hasArt:Bool = (diffArt != null && diffArt.visible && diffArt.hasArt);
      diffLabel.visible = !hasArt;
      setText(diffLabel, difficulty.length == 0 ? 'NORMAL' : difficulty.toUpperCase(), 16, DIFF_SLOT_W);
    }

    if (diffStars != null)
    {
      // `MicrouiStars.rating` 吃 0~10（内部会 clamp）：底槽永远是 10 颗白星，前 N 颗变蓝。
      diffStars.rating = Std.int(Math.max(0, stars));
      diffStars.setStarHeight(STAR_ART_H);
      // 一分没有就别摆一排空星，视觉噪音比信息多。
      // 注意用 `setShown()`：`FlxSpriteGroup.visible` 不传导给子对象，写了也关不掉。
      diffStars.setShown(stars > 0);

      if (stars <= 0) trace('[FreeplayDetailPanel] 星级为 0（难度 "$difficulty"），星条隐藏。');
    }

    layoutDifficultyRow();
  }

  /** 把难度行里的三样东西按当前尺寸排好（贴图宽度会随难度变，所以每次都要重排）。 */
  function layoutDifficultyRow():Void
  {
    final artX:Float = DIFF_ROW_X + DIFF_ARROW + DIFF_GAP;
    final artWidth:Float = (diffArt != null && diffArt.visible && diffArt.hasArt) ? diffArt.width : DIFF_SLOT_W;

    if (diffArt != null)
    {
      diffArt.x = wx(artX);
      diffArt.y = wy(DIFF_ROW_Y + (DIFF_ART_H - diffArt.height) * 0.5);
    }

    if (diffLabel != null)
    {
      diffLabel.x = wx(artX + (artWidth - measureText(diffLabel)) * 0.5);
      diffLabel.y = wy(DIFF_ROW_Y + (DIFF_ART_H - 20) * 0.5);
    }

    if (diffStars != null)
    {
      // 星条宽度直接问组件（`displayWidth` 已经算好 10 槽位的总宽），
      // 别去读 `width`：FlxSpriteGroup 的命中框不随成员变化，容易读到 0。
      final starWidth:Float = diffStars.displayWidth;
      // 星级靠右，与面板右内边距对齐；垂直居中于难度贴图那一行。
      diffStars.x = wx(panelWidth - PAD - starWidth);
      diffStars.y = wy(DIFF_ROW_Y + (DIFF_ART_H - STAR_ART_H) * 0.5);
    }

    if (onDifficultyLayoutChanged != null) onDifficultyLayoutChanged();
  }

  /**
   * 左右箭头（`FreeplayState` 的 `DifficultySelector`）该放的位置，**世界坐标**。
   *
   * 面板自己是 `FlxSpriteGroup`，子对象坐标都是世界坐标（见 `wx/wy`），所以这里直接返回
   * 算好的绝对位置，调用方不要再减面板偏移。
   */
  public function difficultyArrowPos(right:Bool):{x:Float, y:Float}
  {
    final artX:Float = DIFF_ROW_X + DIFF_ARROW + DIFF_GAP;
    final artWidth:Float = (diffArt != null && diffArt.visible && diffArt.hasArt) ? diffArt.width : DIFF_SLOT_W;

    final x:Float = right ? wx(artX + artWidth + DIFF_GAP) : wx(DIFF_ROW_X);
    // 箭头比难度贴图高一点，垂直居中对齐这一行。
    final y:Float = wy(DIFF_ROW_Y - (DIFF_ARROW - DIFF_ART_H) * 0.5);

    return {x: x, y: y};
  }

  /**
   * 难度行尺寸变了（贴图宽度不同 / 面板移动）时通知外面重新摆箭头。
   */
  public var onDifficultyLayoutChanged:Null<Void->Void> = null;

  function buildStats():Void
  {
    // 176 → 182：成绩行下移后让开 6px，再下面 214 是第一条数值条，不能再挤。
    final statY:Float = 182;
    final statWidth:Float = (panelWidth - PAD * 2) / 3;

    // 统计行图标来自 `assets/preload/images/microui/freeplay/`（200×200 的白色图标）。
    final icons:Array<String> = ICON_STATS;
    final iconSize:Int = 22;

    for (i in 0...3)
    {
      final icon:FlxSprite = makeIcon(icons[i], iconSize);
      icon.x = PAD + statWidth * i;
      icon.y = statY + 2;
      add(icon);

      final txt:FlxText = makeText(icon.x + iconSize + 8, statY, 17, TEXT_MAIN);
      txt.text = '--';
      add(txt);
      statTexts.push(txt);
    }
  }

  function buildBars():Void
  {
    final trackLeft:Float = PAD;
    final trackWidth:Float = panelWidth - PAD * 2;

    for (i in 0...BAR_DEFS.length)
    {
      final def = BAR_DEFS[i];
      final rowY:Float = 214 + i * 50;

      final label:FlxText = makeText(trackLeft, rowY, 14, TEXT_DIM);
      label.text = L10n.t(def.labelKey);
      add(label);

      final value:FlxText = makeText(trackLeft, rowY, 14, TEXT_MAIN);
      add(value);
      barValues.push(value);

      final track:FlxSprite = new FlxSprite(trackLeft, rowY + 21, RoundRectArt.getFill(Std.int(trackWidth), 6, 3, TRACK_COLOR));
      track.active = false;
      add(track);
      barTracks.push(track);

      // 填充条按整条轨道长度生成，用 scale.x 表示比例；圆角会被横向压扁一点，看不出问题。
      final fill:FlxSprite = new FlxSprite(trackLeft, rowY + 21, RoundRectArt.getFill(Std.int(trackWidth), 6, 3, def.color));
      fill.active = false;
      fill.scale.x = 0;
      add(fill);
      barFills.push(fill);

      final caption:FlxText = makeText(trackLeft, rowY + 30, 11, TEXT_FAINT);
      add(caption);
      barCaptions.push(caption);
    }

    final dividerTop:FlxSprite = new FlxSprite(PAD, 418, RoundRectArt.getFill(panelWidth - Std.int(PAD) * 2, 1, 0, 0x2EFFFFFF));
    dividerTop.active = false;
    add(dividerTop);
  }

  /**
   * 「滚动速度」右侧的「设置」胶囊。
   *
   * 点开 `SongSettingsSubState` 调**这一首歌**的速度倍率（存档按歌分开存），
   * 面板本身不参与调节，只显示 `1.0  ×1.20`。
   */
  function buildSpeedEntry():Void
  {
    final rowY:Float = 214 + SPEED_ROW * 50 - 2;
    final right:Float = panelWidth - PAD;

    speedEntryBtn = new FlxSprite(right - SPEED_ENTRY_W, rowY,
      RoundRectArt.getFill(SPEED_ENTRY_W, SPEED_ENTRY_H, 6, 0x2EFFFFFF));
    speedEntryBtn.active = false;
    add(speedEntryBtn);

    speedEntryText = makeText(0, 0, 13, TEXT_MAIN);
    speedEntryText.text = L10n.t('freeplay.ui_设置_d4f3d1');
    add(speedEntryText);

    speedEntryText.x = speedEntryBtn.x + (SPEED_ENTRY_W - measureText(speedEntryText)) * 0.5;
    speedEntryText.y = speedEntryBtn.y + 1;
  }

  /**
   * 把 `FreeplayChartInfo.speed` 那一行画成「谱面速度 × 本曲倍率」。
   *
   * 倍率不是 1.0 时把「设置」胶囊点亮，一眼能看出这首歌被改过。
   */
  public function showSpeedMultiplier(value:Float):Void
  {
    speedMultiplier = value;

    final customized:Bool = Math.abs(value - 1.0) > 0.0001;
    if (speedEntryText != null) speedEntryText.color = customized ? 0xFFFFA94A : TEXT_MAIN;
    if (speedEntryBtn != null) speedEntryBtn.color = customized ? 0xFFFFE0B0 : FlxColor.WHITE;

    // 文字里带着倍率，改完要重画这一行；没有谱面数据（`--`）时就不动。
    if (lastChartSpeed > 0) updateBar(SPEED_ROW, Std.int(lastChartSpeed * 10) / 10, BAR_DEFS[SPEED_ROW]);
  }

  /**
   * 每帧检查「设置」胶囊有没有被点到。
   *
   * 面板自己是 `active = false`（不参与每帧更新），所以由 FreeplayState 在 update 里调。
   * @return `true` 表示这一下被按钮吃掉了，调用方不要再当成「点了行卡片」。
   */
  public function tickSpeedEntry():Bool
  {
    if (speedEntryBtn == null) return false;
    if (!TouchUtil.pressAction()) return false;
    // ⚠ 必须用**面板自己的相机**（`funnyCam`）。这里原来传的是 `FlxG.camera`（主菜单那台），
    //    而 Freeplay 的界面全部画在 `funnyCam` 上，算出来的世界坐标差一整个屏幕 ——
    //    表现就是「设置」胶囊点不到、或者点屏幕上别的地方反而能打开设置。
    if (!TouchUtil.overlaps(speedEntryBtn, assignedCamera)) return false;

    if (onOpenSettings != null) onOpenSettings();
    return true;
  }

  // ------------------------------------------------------------------
  // 坐标
  // ------------------------------------------------------------------

  /**
   * 子对象坐标 → 世界坐标。
   *
   * `FlxSpriteGroup.preAdd()` 会把 `group.x/y` 加进每个子对象一次，之后改 `group.x` 也只是
   * 给子对象加增量 —— 也就是说组里的子对象坐标是**世界坐标**。运行期给某个子对象重新定位
   * （图标、难度胶囊、数值条、按钮）时必须自己补上组的偏移，否则会整体飘到面板左上角外面。
   */
  inline function wx(localX:Float):Float
  {
    return x + localX;
  }

  inline function wy(localY:Float):Float
  {
    return y + localY;
  }

  function buildReplays():Void
  {
    replayTitle = makeText(PAD, 432, 18, TEXT_MAIN);
    replayTitle.text = L10n.t('freeplay.ui_本地回放_8a5e64');
    add(replayTitle);

    final chipY:Float = 464;
    final chipWidth:Float = 78;
    final chipHeight:Int = 26;

    for (i in 0...REPLAY_FILTER_KEYS.length)
    {
      final chipX:Float = PAD + i * (chipWidth + 8);
      final selected:Bool = i == 0;

      final chip:FlxSprite = new FlxSprite(chipX, chipY,
        RoundRectArt.getFill(Std.int(chipWidth), chipHeight, 8, selected ? 0xFFFFFFFF : 0x26FFFFFF));
      chip.active = false;
      add(chip);
      replayChips.push(chip);

      final txt:FlxText = makeText(chipX, chipY + 4, 13, selected ? 0xFF16203A : 0xFFC7D6F0);
      txt.text = L10n.t(REPLAY_FILTER_KEYS[i]);
      add(txt);
      replayChipTexts.push(txt);

      // 文字居中到胶囊里（宽度按实际文字宽度算）。这一句在 `add()` 之后，坐标是世界坐标。
      txt.x = chipX + (chipWidth - measureText(txt)) * 0.5 + x;
    }

    replayEmptyIcon = makeIcon(ICON_UNKNOWN, 26);
    replayEmptyIcon.x = PAD + 44;
    replayEmptyIcon.y = 512;
    replayEmptyIcon.alpha = 0.8;
    add(replayEmptyIcon);

    replayEmptyText = makeText(PAD + 82, 514, 15, TEXT_DIM);
    replayEmptyText.text = L10n.t('freeplay.ui_暂无回放记录_fb4b05');
    add(replayEmptyText);

    final dividerBottom:FlxSprite = new FlxSprite(PAD, panelHeight - 40,
      RoundRectArt.getFill(panelWidth - Std.int(PAD) * 2, 1, 0, 0x2EFFFFFF));
    dividerBottom.active = false;
    add(dividerBottom);

    hintText = makeText(PAD, panelHeight - 30, 12, TEXT_FAINT);
    hintText.text = L10n.t('freeplay.ui_切换难度S歌曲设置确认键_71ec49');
    add(hintText);
  }

  // ------------------------------------------------------------------
  // 数据
  // ------------------------------------------------------------------

  /**
   * 用一首歌的信息刷新整块面板。
   *
   * `info == null` 时进入「读不到谱面」状态：给个 error 图标提示，其余数值全部清空，
   * 而不是留着上一条歌的数据让人误会。
   */
  public function showInfo(?info:Null<FreeplayChartInfo>):Void
  {
    if (info == null)
    {
      showErrorState();
      return;
    }

    showBasics(info);

    // BPM 是元数据里现成的，先显示；剩下的音符数/时长要解析谱面，先留空等 `showChartStats`。
    setText(statTexts[0], '--', 17, 400);
    setText(statTexts[1], '--:--', 17, 200);
    setText(statTexts[2], '${info.bpm} BPM', 17, 200);

    if (info.hasScore)
    {
      // 有成绩 → 奖杯（`microui/notice/high`）
      loadIcon(scoreIcon, ICON_HIGH, 20);
      setText(scoreText, '最高分 ${formatNumber(info.bestScore)}${info.bestRank.length > 0 ? ' · 评级 ' + info.bestRank : ''} · 谱面 ${info.charter}',
        13, panelWidth - PAD * 2 - 30);
    }
    else
    {
      // 没成绩 → 问号（`microui/notice/unknow`）
      loadIcon(scoreIcon, ICON_UNKNOWN, 20);
      setText(scoreText, L10n.t('freeplay.ui_尚未通关谱面infoch_c61c6b', [info.charter]), 13, panelWidth - PAD * 2 - 30);
    }

    // 数值条清空，避免上一条歌的数字留在上面。
    lastChartSpeed = 0;
    for (i in 0...barFills.length)
    {
      barFills[i].scale.x = 0;
      setText(barValues[i], '--', 14, 100);
      setText(barCaptions[i], '', 11, 300);
    }
  }

  /**
   * 只更新与谱面解析无关的部分（歌名/曲师/难度/封面）。切歌的瞬间先调这个把文字换掉，
   * 谱面统计要解析音符数组，晚一两帧再补上。
   */
  public function showBasics(info:Null<FreeplayChartInfo>):Void
  {
    if (info == null)
    {
      showErrorState();
      return;
    }

    setText(titleText, info.title, 24, titleMaxWidth);
    setText(artistText, info.artist, 15, artistMaxWidth);
    showDifficulty(info.difficulty, info.stars);

    newBadge.visible = info.isNew;
    updateCharacterIcon(info.charIconId, info.charIconIsPlayer, info.charModFolder);
  }

  /**
   * 单独补上谱面统计（解析完成后调用）。
   */
  public function showChartStats(notes:Int, holds:Int, durationMs:Float, speed:Float, keys:Int, bpm:Int):Void
  {
    setText(statTexts[0], '$notes', 17, 400);
    setText(statTexts[1], formatDuration(durationMs), 17, 200);
    setText(statTexts[2], '$bpm BPM', 17, 200);

    updateBar(0, notes, BAR_DEFS[0]);
    updateBar(1, holds, BAR_DEFS[1]);
    // 记下谱面原速：调整倍率时要重画这一行，但没有谱面数据可重新解析。
    lastChartSpeed = speed;
    updateBar(SPEED_ROW, Std.int(speed * 10) / 10, BAR_DEFS[SPEED_ROW]);
    updateBar(3, keys, BAR_DEFS[3]);
  }

  /**
   * 「随机曲目」那一行的面板内容：没有具体谱面，但也不该显示成出错。
   */
  public function showRandom(difficulty:String):Void
  {
    loadIcon(scoreIcon, ICON_UNKNOWN, 20);
    setText(scoreText, L10n.t('freeplay.ui_从当前列表里随机挑一首谱_f1bc30'), 13, panelWidth - PAD * 2 - 30);

    setText(titleText, L10n.t('freeplay.ui_随机曲目_7e8439'), 24, titleMaxWidth);
    setText(artistText, L10n.t('freeplay.ui_按确认键让命运决定_dc5ec1'), 15, artistMaxWidth);
    showDifficulty(difficulty, 0);

    newBadge.visible = false;

    for (txt in statTexts)
    {
      setText(txt, '--', 17, 200);
    }

    for (i in 0...barFills.length)
    {
      barFills[i].scale.x = 0;
      setText(barValues[i], '--', 14, 100);
      setText(barCaptions[i], '', 11, 300);
    }

    albumThumb.visible = false;
    albumThumbFallback.visible = true;
  }

  function showErrorState():Void
  {
    loadIcon(scoreIcon, ICON_ERROR, 20);
    setText(scoreText, L10n.t('freeplay.ui_没有找到这个难度的谱面_1fd3c6'), 13, panelWidth - PAD * 2 - 30);

    setText(titleText, L10n.t('freeplay.ui_无可用谱面_13e352'), 24, titleMaxWidth);
    setText(artistText, L10n.t('freeplay.ui_请检查mod的chart_b6558e'), 15, artistMaxWidth);
    showDifficulty('', 0);

    newBadge.visible = false;

    for (txt in statTexts)
    {
      setText(txt, '--', 17, 200);
    }

    for (i in 0...barFills.length)
    {
      barFills[i].scale.x = 0;
      setText(barValues[i], '--', 14, 100);
      setText(barCaptions[i], '', 11, 300);
    }

    albumThumb.visible = false;
    albumThumbFallback.visible = true;
  }

  function updateBar(index:Int, value:Float, def:{labelKey:String, max:Float, color:Int}):Void
  {
    final ratio:Float = def.max <= 0 ? 0 : Math.max(0, Math.min(1, value / def.max));
    final trackWidth:Float = panelWidth - PAD * 2;

    final fill:FlxSprite = barFills[index];
    fill.scale.x = Math.max(0.0001, ratio);
    fill.x = wx(PAD);
    fill.y = barTracks[index].y;

    // 速度行右边要让出「设置」胶囊的位置，数值与倍率一起写在胶囊左边。
    final isSpeedRow:Bool = index == SPEED_ROW;
    final valueText:FlxText = barValues[index];
    final label:String = isSpeedRow ? '${formatNumber(value)}  ×${formatMultiplier(speedMultiplier)}' : formatNumber(value);

    setText(valueText, label, 14, isSpeedRow ? 160 : 100);
    valueText.x = wx(PAD + trackWidth - (isSpeedRow ? SPEED_ENTRY_W + SPEED_ENTRY_GAP : 0) - measureText(valueText));

    setText(barCaptions[index], '${formatNumber(value)}  [0 - ${formatNumber(def.max)}]', 11, trackWidth);
  }

  /**
   * 刷新左上角的角色图标。
   *
   * 方块底色取角色主色调压暗后的版本，图标本体等比铺到 72×72 居中 ——
   * 图标四周本来就是透明的，铺满反而会被方块的圆角切掉耳朵。
   *
   * 取图和歌曲行**同一套规则**（见 `SongMenuItem.refreshRowIcon`）：
   * Psych 歌（`modFolder != null`）用 health icon；V-Slice / 原版歌用
   * `images/freeplay/icons/<id>pixel` 那套像素图集，取不到才退回 health icon。
   */
  function updateCharacterIcon(charId:Null<String>, ?isPlayer:Bool = false, ?modFolder:Null<String> = null):Void
  {
    final accent:Int = CharacterIconArt.getColor(charId, isPlayer, modFolder);

    albumThumbFallback.color = FlxColor.interpolate(0xFF0B1020, accent, 0.45);
    albumThumbFallback.visible = true;

    final isPsychSong:Bool = modFolder != null && modFolder.length > 0;

    var frame:Null<FlxGraphic> = isPsychSong ? null : CharacterIconArt.getFreeplaySpriteIcon(charId);
    if (frame == null) frame = CharacterIconArt.getFrame(charId, modFolder);

    if (frame == null)
    {
      albumThumb.visible = false;
      return;
    }

    if (albumThumb.graphic != frame)
    {
      albumThumb.loadGraphic(frame);

      // 像素图集里的帧不是正方形（`bfpixel` 是 42×28），写死 `THUMB_INNER × THUMB_INNER`
      // 会把它横向不动、纵向拉长。按长边等比缩到方块里，和歌曲行的算法保持一致。
      final sourceW:Float = albumThumb.frameWidth;
      final sourceH:Float = albumThumb.frameHeight;
      final longest:Float = Math.max(sourceW, sourceH);
      final scale:Float = (longest > 0) ? THUMB_INNER / longest : 1;

      albumThumb.setGraphicSize(Std.int(sourceW * scale), Std.int(sourceH * scale));
      albumThumb.updateHitbox();
    }

    // 定位放在 if 外面：同一个 `FlxGraphic` 会被多行复用，而面板坐标可能已经变过；
    // 再说这一步只是两次赋值，比「图没换就跳过」省不了什么。
    albumThumb.x = wx(PAD + 12 + (THUMB_SIZE - albumThumb.width) * 0.5);
    albumThumb.y = wy(PAD + 12 + (THUMB_SIZE - albumThumb.height) * 0.5);

    albumThumb.visible = true;
  }

  /**
   * 打开时的小演出：从左侧滑入并淡入，做出「弹窗」的层次感。
   */
  public function playOpen(?delay:Float = 0.0):Void
  {
    final targetX:Float = x;

    alpha = 0;
    x = targetX - 26;

    FlxTween.tween(this, {alpha: 1, x: targetX}, 0.35, {
      ease: FlxEase.quartOut,
      startDelay: delay,
      onComplete: (_) -> x = targetX
    });
  }

  /**
   * 切歌时的文字过场：标题 / 曲师顺着列表滚动的方向滑入并淡入。
   *
   * 用 `offset` 而不是改 `x` 来做位移 —— 面板是 `FlxSpriteGroup`，子对象坐标是世界坐标
   * （`preAdd()` 已经加过面板的 x/y），直接写 `x` 会丢掉面板偏移，文字会整块飞到左上方；
   * `offset` 只参与绘制，不改布局，也不会被 `setText()` 那套测量/裁字碰到。
   *
   * 位移方向跟**列表滚动的方向**一致（竖直）：往下切歌时新内容从下方顶上来，往上切则相反。
   * 一开始写成横向滑入，但列表本身是竖着滚的，横向位移和视线运动方向垂直，读起来像「抖了一下」
   * 而不是「换了一页」。
   *
   * 只在真的换了歌（`dir != 0`）时触发：进界面首帧、切难度都传 0，否则会看到一次没来由的闪。
   *
   * @param dir 正数 = 往下切（文字从下方滑入），负数 = 往上切，0 = 不动。
   */
  public function playSwitch(dir:Int):Void
  {
    if (dir == 0 || titleText == null || artistText == null) return;

    final shift:Float = dir > 0 ? 14 : -14;

    for (txt in [titleText, artistText])
    {
      // 连按方向键时每 40ms 就换一首：先掐掉上一条，否则几条 tween 会抢着写同一个 offset，
      // 文字在两个方向之间抖。
      FlxTween.cancelTweensOf(txt);
      FlxTween.cancelTweensOf(txt.offset);

      txt.alpha = 0.15;
      txt.offset.set(0, shift);

      FlxTween.tween(txt, {alpha: 1}, 0.18, {ease: FlxEase.quadOut});
      FlxTween.tween(txt.offset, {y: 0}, 0.2, {ease: FlxEase.quadOut});
    }
  }

  // ------------------------------------------------------------------
  // 小工具
  // ------------------------------------------------------------------

  function makeText(x:Float, y:Float, size:Int, color:Int):FlxText
  {
    final txt:FlxText = new FlxText(x, y, 0, '', size);
    txt.font = FONT;
    txt.color = color;
    txt.active = false;
    txt.scrollFactor.set(0, 0);
    return txt;
  }

  /**
   * 设置文字并按最大宽度裁字。
   *
   * `FlxText` 宽度为 0 时按内容自适应（`width` 就是量出来的宽度），没有省略号，
   * 所以超宽的名字只能从尾部逐字砍掉——中文名字砍一半也比糊出面板强。
   */
  function setText(txt:FlxText, value:String, size:Int, maxWidth:Float):Void
  {
    if (txt == null) return;

    txt.text = value;

    var trimmed:String = value;
    while (trimmed.length > 1 && measureText(txt) > maxWidth)
    {
      trimmed = trimmed.substr(0, trimmed.length - 1);
      txt.text = trimmed;
    }
  }

  /**
   * 量文字的实际宽度。
   *
   * `FlxText.width` 要等 `regenGraphic()` 之后才是新的（`text` 只是把格子里渲染脏掉），
   * 而 `textField.textWidth` 在赋值后立刻就更新了，裁字判断得用它。
   */
  static function measureText(txt:FlxText):Float
  {
    if (txt == null) return 0;

    final field = txt.textField;
    if (field != null && field.textWidth > 0) return field.textWidth;

    return txt.width;
  }

  /** 倍率文字：`1` → `1.00`。 */
  static function formatMultiplier(value:Float):String
  {
    final hundredths:Int = Std.int(Math.round(value * 100));
    final whole:Int = Std.int(hundredths / 100);
    final rest:Int = hundredths % 100;

    return '$whole.${rest < 10 ? '0' : ''}$rest';
  }

  // ------------------------------------------------------------------
  // 主色调
  // ------------------------------------------------------------------

  /**
   * 换主色调。
   *
   * 面板上跟角色有关的只有三块：标题栏底板的色偏、难度胶囊、图标描边。数值条的四种颜色
   * 表示的分别是音符数/长按/速度/键数，留着不动 —— 那是数据含义，不是角色配色。
   */
  public function setAccent(color:Int):Void
  {
    if (color == accentColor) return;
    accentColor = color;

    if (headerBg != null)
    {
      headerBg.loadGraphic(RoundRectArt.getFill(panelWidth - Std.int(PAD) * 2, Std.int(THUMB_SIZE + 24), 12, tinted(0xFF1E2C55, color, 0.34, 0x5C)));
    }

    if (thumbBorder != null)
    {
      thumbBorder.loadGraphic(RoundRectArt.getOutline(THUMB_SIZE, THUMB_SIZE, 10, 1, tinted(0xFFFFFF, color, 0.45, 0x66)));
    }

    if (diffLabel != null) diffLabel.color = lighten(color, 0.62);
  }

  /** 按主色实际显示（把颜色往 `base` 方向压一点，深色角色也能看出色偏）。 */
  static function tinted(base:Int, accent:Int, amount:Float, alpha:Int):Int
  {
    final r:Int = Std.int(((base >> 16) & 0xFF) * (1 - amount) + ((accent >> 16) & 0xFF) * amount);
    final g:Int = Std.int(((base >> 8) & 0xFF) * (1 - amount) + ((accent >> 8) & 0xFF) * amount);
    final b:Int = Std.int((base & 0xFF) * (1 - amount) + (accent & 0xFF) * amount);

    return (alpha << 24) | (clampByte(r) << 16) | (clampByte(g) << 8) | clampByte(b);
  }

  static function lighten(color:Int, amount:Float):Int
  {
    final r:Int = Std.int(((color >> 16) & 0xFF) + (255 - ((color >> 16) & 0xFF)) * amount);
    final g:Int = Std.int(((color >> 8) & 0xFF) + (255 - ((color >> 8) & 0xFF)) * amount);
    final b:Int = Std.int((color & 0xFF) + (255 - (color & 0xFF)) * amount);

    return 0xFF000000 | (clampByte(r) << 16) | (clampByte(g) << 8) | clampByte(b);
  }

  static inline function clampByte(value:Int):Int
  {
    return value < 0 ? 0 : (value > 255 ? 255 : value);
  }

  function makeIcon(key:String, size:Int):FlxSprite
  {
    final icon:FlxSprite = new FlxSprite();
    icon.active = false;
    icon.scrollFactor.set(0, 0);
    loadIcon(icon, key, size);
    return icon;
  }

  function loadIcon(icon:FlxSprite, key:String, size:Int):Void
  {
    if (icon == null) return;

    try
    {
      icon.loadGraphic(Paths.image(key));
      icon.setGraphicSize(size, size);
      icon.updateHitbox();
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayDetailPanel] 图标加载失败 ($key): $e');
    }
  }

  static function difficultyLabel(diff:String):String
  {
    if (diff == null || diff.length == 0) return 'NORMAL';
    return diff.toUpperCase();
  }

  static function formatDuration(millis:Float):String
  {
    if (millis <= 0 || !Math.isFinite(millis)) return '--:--';

    final totalSeconds:Int = Std.int(millis / 1000);
    final minutes:Int = Std.int(totalSeconds / 60);
    final seconds:Int = totalSeconds % 60;

    return '${minutes < 10 ? '0' : ''}$minutes:${seconds < 10 ? '0' : ''}$seconds';
  }

  /** 千分位；非整数保留一位小数。 */
  static function formatNumber(value:Float):String
  {
    if (!Math.isFinite(value)) return '0';

    if (value != Math.floor(value)) return '' + value;

    final str:String = Std.string(Std.int(value));
    var out:String = '';
    var count:Int = 0;

    var i:Int = str.length - 1;
    while (i >= 0)
    {
      out = str.charAt(i) + out;
      count++;
      if (count % 3 == 0 && i > 0) out = ',' + out;
      i--;
    }

    return out;
  }
}
