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
import funkin.play.Replay.ReplayData;
import funkin.play.Replay.ReplaySortMode;
import funkin.play.Replay.ReplaySave;
import funkin.ui.freeplay.components.DifficultySprite;
import funkin.util.TouchUtil;

/**
 * 歌曲信息字段的显示名，避免 FreeplayState 与面板互相依赖内部类型。
 */
typedef FreeplayChartInfo =
{
  /** 歌曲/谱面 id（用于查找本地回放目录）。 */
  var songId:String;

  /** 当前变体（回放目录按难度 + 变体区分）。 */
  var variation:String;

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

  /** 对手角色 id。 */
  var charIconId:String;

  /** `charIconId` 是不是玩家位。 */
  var charIconIsPlayer:Bool;

  /** 这首歌来自哪个 mod。 */
  var charModFolder:Null<String>;

  /** 起始 BPM。 */
  var bpm:Int;

  /** 这个难度的星级（1~5 星）。 */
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

  /** 这首歌是否还没被玩过。 */
  var isNew:Bool;
}

/**
 * Freeplay 左侧的歌曲详情（仿 NovaFlare 的斜切信息面板）。
 *
 * 布局对照截图 1280×720：
 * - 左上斜切深色标题块（三层渐变叠加），放歌名 / 曲师 / 播放-时长-BPM 三个统计 / 评分行 / 四列数值条；
 * - 难度选择器缩小后放在标题块右上角（截图里没有，但切换难度必须保留）；
 * - 下面是 Local Replays 标题 + 四个筛选胶囊 + 空状态文字；
 * - 面板本身只吃 {@link FreeplayChartInfo}，数据读取和存档交互都在 FreeplayState。
 */
class FreeplayDetailPanel extends FlxSpriteGroup
{
  static final FONT:String = Paths.UI_FONT_PATH;

  // ---- 配色 ----
  static inline final TEXT_MAIN:Int = 0xFFFFFFFF;
  static inline final TEXT_SOFT:Int = 0xE6FFFFFF;
  static inline final TEXT_DIM:Int = 0x99FFFFFF;

  // ---- 布局（局部坐标，面板本身放在 0,0）----
  static inline final TITLE_X:Float = 10;
  static inline final TITLE_Y:Float = 4;
  static inline final TITLE_SIZE:Int = 34;

  static inline final ARTIST_Y:Float = 46;
  static inline final ARTIST_SIZE:Int = 18;

  static inline final STATS_Y:Float = 82;
  static final STATS_X:Array<Float> = [10, 160, 310];
  static inline final STATS_ICON:Int = 22;
  static inline final STATS_SIZE:Int = 19;

  static inline final RATE_Y:Float = 118;
  static inline final RATE_W:Float = 86;
  static inline final RATE_H:Float = 26;

  static inline final BARS_Y:Float = 158;
  static inline final BAR_W:Float = 120;
  static inline final BAR_H:Float = 5;
  static inline final BAR_STEP:Float = 144;

  static inline final REPLAY_TITLE_X:Float = 15;
  static inline final REPLAY_TITLE_Y:Float = 250;
  static inline final REPLAY_TITLE_SIZE:Int = 18;
  static inline final REPLAY_CHIP_X:Float = 240;
  static inline final REPLAY_CHIP_Y:Float = 248;
  static inline final REPLAY_CHIP_W:Float = 80;
  static inline final REPLAY_CHIP_H:Float = 24;
  static inline final REPLAY_CHIP_STEP:Float = 100;
  static inline final REPLAY_EMPTY_Y:Float = 310;

  // ---- 难度行（右上角紧凑版）----
  static inline final DIFF_ROW_Y:Float = 12;
  public static inline final DIFF_ARROW:Int = 30;
  static inline final DIFF_ART_H:Int = 26;
  static inline final DIFF_GAP:Int = 6;
  static inline final DIFF_SLOT_W:Int = 92;
  static inline final DIFF_RIGHT_PAD:Float = 18;

  /** 难度贴图右边星星的尺寸。 */
  static inline final STAR_ART_H:Int = 14;

  /** 「设置」胶囊尺寸。 */
  static inline final SPEED_ENTRY_W:Int = 62;
  static inline final SPEED_ENTRY_H:Int = 24;

  public final panelWidth:Int;
  public final panelHeight:Int;

  /** 面板静止时的 X（防止 playOpen 连续触发时每次累减 26px）。 */
  var restX:Float = 0;

  /** 当前主色调（角色图标的血量色）。`-1` 表示还没设过。 */
  var accentColor:Int = -1;

  var titleText:FlxText;
  var artistText:FlxText;

  var statTexts:Array<FlxText> = [];

  /** 评分胶囊（绿底）+ 星星 + 数字 + 谱师文字。 */
  var ratePill:FlxSprite;
  var rateStar:FlxSprite;
  var rateText:FlxText;
  var mappedText:FlxText;

  /** 四项数值条。 */
  var noteBar:DataDis;
  var holdBar:DataDis;
  var speedBar:DataDis;
  var keyBar:DataDis;

  var diffArt:Null<DifficultySprite>;
  var diffLabel:Null<FlxText>;
  var diffStars:Null<MicrouiStars>;

  var replayTitle:FlxText;
  var replayChips:Array<FlxSprite> = [];
  var replayChipTexts:Array<FlxText> = [];
  var replayEmptyText:FlxText;

  // ---- 本地回放列表 ----
  /** 选中回放时的回调（参数：`.rsd` 路径）。 */
  public var onPlayReplay:Null<String->Void> = null;

  static inline final REPLAY_ROW_X:Float = 15;
  static inline final REPLAY_ROW_Y:Float = 282;
  static inline final REPLAY_ROW_H:Float = 30;
  static inline final REPLAY_ROW_GAP:Float = 4;
  static inline final REPLAY_MAX_ROWS:Int = 7;

  var currentInfo:Null<FreeplayChartInfo> = null;
  var replayList:Array<ReplayData> = [];
  var replaySortIndex:Int = 0;
  var replaySortAsc:Bool = false;
  var replayRowSprites:Array<FlxSprite> = [];
  var replayRowHits:Array<{hit:flixel.FlxObject, path:String}> = [];

  // ---- 歌曲设置入口 ----
  public var onOpenSettings:Null<Void->Void> = null;

  public var assignedCamera:Null<FlxCamera> = null;

  var speedEntryBtn:FlxSprite;
  var speedEntryText:FlxText;

  var speedMultiplier:Float = 1.0;
  var lastChartSpeed:Float = 0;

  // ---- 图标（统一走 microui/freeplay）----
  static final ICON_STATS:Array<String> = ['microui/freeplay/notes', 'microui/freeplay/time', 'microui/freeplay/BPM'];

  // ★ 存语言包 key，用时再翻（static final 在默认库注册前求值会定格文案）。
  static final REPLAY_FILTER_KEYS:Array<String> = ['freeplay.ui_日期_4ff1e7', 'freeplay.ui_分数_b34422', 'freeplay.ui_准度_2b0e8a', 'freeplay.ui_连击_7c4880'];

  static inline final RATE_MIN_COLOR:Int = 0xFF9BFF7A;
  static inline final RATE_MAX_COLOR:Int = 0xFFFF7975;

  public function new(x:Float, y:Float, width:Int, height:Int)
  {
    super(x, y);

    panelWidth = width;
    panelHeight = height;
    restX = x;

    scrollFactor.set(0, 0);

    buildHeader();
    buildStats();
    buildBars();
    buildRating();
    buildSpeedEntry();
    buildReplays();

    active = false;
  }

  // ------------------------------------------------------------------
  // 构建
  // ------------------------------------------------------------------

  /**
   * 左上角斜切标题块：三层渐变叠加（仿 source-nf 的 DetailRect）。
   *
   * 第一层覆盖整个标题区，第二、三层的透明度更高，叠在下面两条横带里，
   * 所以越靠下越深，数值条上的白字看得更清楚。
   */
  function buildHeader():Void
  {
    addHeaderLayer(-79, -7, 710, 215, 15, [[0, 0.5, 0.8], [1, 0.5, 0.4]]);
    addHeaderLayer(-117, 108, 710, 100, 15, [[0, 0.5, 0.4], [1, 0.5, 0.2]]);
    addHeaderLayer(-117, 143, 710, 65, 15, [[0, 0.5, 0.4], [1, 0.5, 0.2]]);

    final textWidth:Float = panelWidth - TITLE_X - 190;

    titleText = makeText(TITLE_X, TITLE_Y, TITLE_SIZE, TEXT_MAIN);
    add(titleText);

    artistText = makeText(TITLE_X, ARTIST_Y, ARTIST_SIZE, TEXT_SOFT);
    add(artistText);

    buildDifficultyRow();

    titleMaxWidth = Math.max(120, textWidth);
    artistMaxWidth = panelWidth - TITLE_X - 20;
  }

  function addHeaderLayer(x:Float, y:Float, w:Float, h:Float, radius:Float, pairs:Array<Array<Float>>):Void
  {
    final art:Null<FlxGraphic> = SkewArt.getGradient(w, h, radius, -10, pairs);
    if (art == null) return;

    final layer:FlxSprite = new FlxSprite(x, y, art);
    layer.color = 0xFF000000;
    layer.active = false;
    layer.scrollFactor.set(0, 0);
    add(layer);
  }

  var titleMaxWidth:Float = 400;
  var artistMaxWidth:Float = 600;

  function buildStats():Void
  {
    for (i in 0...3)
    {
      final icon:FlxSprite = makeIcon(ICON_STATS[i], STATS_ICON);
      if (icon != null)
      {
        icon.x = STATS_X[i];
        icon.y = STATS_Y + 2;
        icon.color = 0xFFFFFFFF;
        add(icon);
      }

      final txt:FlxText = makeText(STATS_X[i] + STATS_ICON + 6, STATS_Y, STATS_SIZE, TEXT_MAIN);
      txt.text = '--';
      add(txt);
      statTexts.push(txt);
    }
  }

  function buildBars():Void
  {
    final y:Float = BARS_Y;

    noteBar = new DataDis(10, y, BAR_W, BAR_H, L10n.t('freeplay.ui_音符_0b1a11'), 0, 100, 0);
    holdBar = new DataDis(10 + BAR_STEP, y, BAR_W, BAR_H, L10n.t('freeplay.ui_长按音符_62ab63'), 0, 100, 0);
    speedBar = new DataDis(10 + BAR_STEP * 2, y, BAR_W, BAR_H, L10n.t('freeplay.ui_滚动速度_f74e45'), 0, 4, 0);
    keyBar = new DataDis(10 + BAR_STEP * 3, y, BAR_W, BAR_H, L10n.t('freeplay.ui_键数_f24350'), 0, 9, 0);

    noteBar.allowTweenDecimal = noteBar.allowDecimal = false;
    holdBar.allowTweenDecimal = holdBar.allowDecimal = false;
    speedBar.allowDecimal = true;
    speedBar.decimalPlaces = 1;
    keyBar.allowTweenDecimal = keyBar.allowDecimal = false;

    for (bar in [noteBar, holdBar, speedBar, keyBar])
    {
      bar.active = false;
      bar.scrollFactor.set(0, 0);
      add(bar);
    }
  }

  function buildRating():Void
  {
    ratePill = new FlxSprite(TITLE_X, RATE_Y, RoundRectArt.getFill(Std.int(RATE_W), Std.int(RATE_H), Std.int(RATE_H * 0.5), 0xFFFFFFFF));
    ratePill.color = RATE_MIN_COLOR;
    ratePill.active = false;
    add(ratePill);

    final starArt:Null<FlxGraphic> = StarArt.getStar(16, 0xFFFFFFFF);
    if (starArt != null)
    {
      rateStar = new FlxSprite(TITLE_X + 10, RATE_Y + 5, starArt);
      rateStar.setGraphicSize(14, 14);
      rateStar.updateHitbox();
      rateStar.color = 0xFF242A2E;
      rateStar.active = false;
      add(rateStar);
    }

    rateText = makeText(TITLE_X + 28, RATE_Y + 2, 16, 0xFF242A2E);
    rateText.text = '0.00';
    add(rateText);

    mappedText = makeText(TITLE_X + 96, RATE_Y + 3, 15, RATE_MIN_COLOR);
    mappedText.text = L10n.t('freeplay.ui_评分rate谱师ma_1c9e44', ['0.00', '--']);
    add(mappedText);
  }

  function buildSpeedEntry():Void
  {
    speedEntryBtn = new FlxSprite(panelWidth - 20 - SPEED_ENTRY_W, RATE_Y,
      RoundRectArt.getFill(SPEED_ENTRY_W, SPEED_ENTRY_H, 8, 0x33FFFFFF));
    speedEntryBtn.active = false;
    add(speedEntryBtn);

    speedEntryText = makeText(0, 0, 13, TEXT_MAIN);
    speedEntryText.text = L10n.t('freeplay.ui_设置_9f3a1c');
    add(speedEntryText);

    speedEntryText.x = wx(speedEntryBtn.x + (SPEED_ENTRY_W - measureText(speedEntryText)) * 0.5);
    speedEntryText.y = wy(speedEntryBtn.y + 3);
  }

  function buildReplays():Void
  {
    replayTitle = makeText(REPLAY_TITLE_X, REPLAY_TITLE_Y, REPLAY_TITLE_SIZE, TEXT_MAIN);
    replayTitle.text = L10n.t('freeplay.ui_本地回放_8a5e64');
    add(replayTitle);

    for (i in 0...REPLAY_FILTER_KEYS.length)
    {
      final chipX:Float = REPLAY_CHIP_X + i * REPLAY_CHIP_STEP;
      final selected:Bool = i == 0;

      final chip:FlxSprite = new FlxSprite(chipX, REPLAY_CHIP_Y,
        RoundRectArt.getFill(Std.int(REPLAY_CHIP_W), Std.int(REPLAY_CHIP_H), 8, 0xFFFFFFFF));
      chip.color = selected ? 0xFFFFFFFF : 0x59FFFFFF;
      chip.active = false;
      add(chip);
      replayChips.push(chip);

      final txt:FlxText = makeText(chipX, REPLAY_CHIP_Y + 3, 13, selected ? 0xFF000000 : 0xFFFFFFFF);
      txt.text = L10n.t(REPLAY_FILTER_KEYS[i]);
      add(txt);
      replayChipTexts.push(txt);

      txt.x = wx(chipX + (REPLAY_CHIP_W - measureText(txt)) * 0.5);
    }

    replayEmptyText = new FlxText(REPLAY_TITLE_X, REPLAY_EMPTY_Y, panelWidth - REPLAY_TITLE_X * 2, L10n.t('freeplay.ui_暂无回放记录_fb4b05'), 16);
    replayEmptyText.font = FONT;
    replayEmptyText.alignment = flixel.text.FlxText.FlxTextAlign.CENTER;
    replayEmptyText.color = TEXT_MAIN;
    replayEmptyText.active = false;
    replayEmptyText.scrollFactor.set(0, 0);
    add(replayEmptyText);
  }

  // ------------------------------------------------------------------
  // 本地回放列表
  // ------------------------------------------------------------------

  /** 按当前歌曲/难度重新扫描回放目录并排序。 */
  function reloadReplays():Void
  {
    if (currentInfo == null)
    {
      replayList = [];
      rebuildReplayRows();
      return;
    }

    replayList = ReplaySave.loadReplayData(currentInfo.songId.length > 0 ? currentInfo.songId : currentInfo.title,
      currentInfo.difficulty, currentInfo.charModFolder);
    replayList = ReplaySave.sortReplays(replayList, currentSortMode());
    refreshChipStyles();
    rebuildReplayRows();
  }

  function currentSortMode():ReplaySortMode
  {
    return switch (replaySortIndex)
    {
      case 0: replaySortAsc ? DATE_ASC : DATE_DESC;
      case 1: replaySortAsc ? SCORE_ASC : SCORE_DESC;
      case 2: replaySortAsc ? ACC_ASC : ACC_DESC;
      default: replaySortAsc ? COMBO_ASC : COMBO_DESC;
    }
  }

  function refreshChipStyles():Void
  {
    for (i in 0...replayChips.length)
    {
      final selected:Bool = i == replaySortIndex;
      if (replayChips[i] != null) replayChips[i].color = selected ? 0xFFFFFFFF : 0x59FFFFFF;
      if (i < replayChipTexts.length && replayChipTexts[i] != null)
      {
        replayChipTexts[i].color = selected ? 0xFF000000 : 0xFFFFFFFF;
      }
    }
  }

  /** 重建可视的回放行（最多 7 行，超出部分靠后续滚动/排序查看）。 */
  function rebuildReplayRows():Void
  {
    for (spr in replayRowSprites)
    {
      if (spr != null) remove(spr, true);
    }
    replayRowSprites = [];
    replayRowHits = [];

    if (replayEmptyText != null) replayEmptyText.visible = replayList.length == 0;
    if (replayList.length == 0) return;

    final rowW:Int = Std.int(panelWidth - REPLAY_ROW_X * 2);
    final count:Int = replayList.length < REPLAY_MAX_ROWS ? replayList.length : REPLAY_MAX_ROWS;

    for (i in 0...count)
    {
      final data:ReplayData = replayList[i];
      final rowY:Float = REPLAY_ROW_Y + i * (REPLAY_ROW_H + REPLAY_ROW_GAP);

      final bg:FlxSprite = new FlxSprite(REPLAY_ROW_X, rowY, RoundRectArt.getFill(rowW, Std.int(REPLAY_ROW_H), 8, 0x2EFFFFFF));
      bg.active = false;
      bg.scrollFactor.set(0, 0);
      add(bg);
      replayRowSprites.push(bg);

      final grade:String = ReplaySave.gradeFor(data.ratingPercent);
      final accText:String = formatRate(data.ratingPercent * 100) + '%';
      final dateText:String = formatReplayDate(data.playDate);

      final dateSpr:FlxText = makeText(REPLAY_ROW_X + 12, rowY + 6, 14, 0xD9FFFFFF);
      dateSpr.text = dateText;
      setText(dateSpr, dateText, 14, 178);
      add(dateSpr);
      replayRowSprites.push(dateSpr);

      final scoreSpr:FlxText = makeText(REPLAY_ROW_X + 198, rowY + 6, 14, TEXT_MAIN);
      scoreSpr.text = formatNumber(data.songScore);
      setText(scoreSpr, scoreSpr.text, 14, 108);
      add(scoreSpr);
      replayRowSprites.push(scoreSpr);

      final gradeSpr:FlxText = makeText(REPLAY_ROW_X + 312, rowY + 5, 16, ReplaySave.gradeColor(grade));
      gradeSpr.text = grade;
      add(gradeSpr);
      replayRowSprites.push(gradeSpr);

      final accSpr:FlxText = makeText(REPLAY_ROW_X + 356, rowY + 6, 14, 0xCCFFFFFF);
      accSpr.text = accText;
      setText(accSpr, accText, 14, 100);
      add(accSpr);
      replayRowSprites.push(accSpr);

      final comboText:String = 'x${data.highestCombo}';
      final comboSpr:FlxText = makeText(REPLAY_ROW_X + 462, rowY + 6, 14, 0xCCFFFFFF);
      comboSpr.text = comboText;
      setText(comboSpr, comboText, 14, 120);
      add(comboSpr);
      replayRowSprites.push(comboSpr);

      final hit:flixel.FlxObject = new flixel.FlxObject(wx(REPLAY_ROW_X), wy(rowY), rowW, REPLAY_ROW_H);
      hit.scrollFactor.set(0, 0);
      hit.active = false;
      replayRowHits.push({hit: hit, path: data.rsdPath});
    }
  }

  static function formatReplayDate(raw:String):String
  {
    if (raw == null || raw.length == 0) return '--';
    var out:String = StringTools.replace(raw, 'T', ' ');
    if (out.length > 16) out = out.substr(0, 16);
    return out;
  }

  /**
   * 处理回放筛选胶囊与列表行的点击（由 FreeplayState 每帧调用）。
   * 返回 `true` 表示这次点击已被面板消费。
   */
  public function tickReplay():Bool
  {
    if (!TouchUtil.pressAction()) return false;
    final cam:FlxCamera = assignedCamera ?? FlxG.camera;

    for (i in 0...replayChips.length)
    {
      if (replayChips[i] == null) continue;
      if (!TouchUtil.overlapsComplex(replayChips[i], cam)) continue;

      if (replaySortIndex == i) replaySortAsc = !replaySortAsc;
      else
      {
        replaySortIndex = i;
        replaySortAsc = false;
      }
      replayList = ReplaySave.sortReplays(replayList, currentSortMode());
      refreshChipStyles();
      rebuildReplayRows();
      return true;
    }

    for (row in replayRowHits)
    {
      if (row == null || row.hit == null) continue;
      if (!TouchUtil.overlapsComplex(row.hit, cam)) continue;

      if (onPlayReplay != null) onPlayReplay(row.path);
      return true;
    }

    return false;
  }

  /**
   * 难度行：缩小并挪到标题块右上角，`‹ [难度贴图] ›`，星级在左边。
   */
  function buildDifficultyRow():Void
  {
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

    diffLabel = makeText(0, 0, 15, TEXT_MAIN);
    diffLabel.visible = false;
    add(diffLabel);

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

  function showDifficulty(difficulty:String, stars:Int):Void
  {
    if (diffArt != null)
    {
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
      setText(diffLabel, difficulty.length == 0 ? 'NORMAL' : difficulty.toUpperCase(), 15, DIFF_SLOT_W);
    }

    if (diffStars != null)
    {
      diffStars.rating = Std.int(Math.max(0, stars));
      diffStars.setStarHeight(STAR_ART_H);
      diffStars.setShown(stars > 0);
    }

    layoutDifficultyRow();
  }

  function difficultyRowGeometry():{artX:Float, artW:Float, rightArrowX:Float, leftArrowX:Float}
  {
    final right:Float = panelWidth - DIFF_RIGHT_PAD;
    final rightArrowX:Float = right - DIFF_ARROW;
    final artW:Float = (diffArt != null && diffArt.visible && diffArt.hasArt) ? diffArt.width : DIFF_SLOT_W;
    final artX:Float = rightArrowX - DIFF_GAP - artW;
    final leftArrowX:Float = artX - DIFF_GAP - DIFF_ARROW;
    return {artX: artX, artW: artW, rightArrowX: rightArrowX, leftArrowX: leftArrowX};
  }

  function layoutDifficultyRow():Void
  {
    final geo = difficultyRowGeometry();

    if (diffArt != null)
    {
      diffArt.x = wx(geo.artX);
      diffArt.y = wy(DIFF_ROW_Y + (DIFF_ART_H - diffArt.height) * 0.5);
    }

    if (diffLabel != null)
    {
      diffLabel.x = wx(geo.artX + (geo.artW - measureText(diffLabel)) * 0.5);
      diffLabel.y = wy(DIFF_ROW_Y + (DIFF_ART_H - 18) * 0.5);
    }

    if (diffStars != null)
    {
      final starWidth:Float = diffStars.displayWidth;
      diffStars.x = wx(geo.leftArrowX - 10 - starWidth);
      diffStars.y = wy(DIFF_ROW_Y + (DIFF_ART_H - STAR_ART_H) * 0.5);
    }

    if (onDifficultyLayoutChanged != null) onDifficultyLayoutChanged();
  }

  public function difficultyArrowPos(right:Bool):{x:Float, y:Float}
  {
    final geo = difficultyRowGeometry();
    final x:Float = right ? wx(geo.rightArrowX) : wx(geo.leftArrowX);
    final y:Float = wy(DIFF_ROW_Y - (DIFF_ARROW - DIFF_ART_H) * 0.5);
    return {x: x, y: y};
  }

  public var onDifficultyLayoutChanged:Null<Void->Void> = null;

  // ------------------------------------------------------------------
  // 坐标
  // ------------------------------------------------------------------

  inline function wx(localX:Float):Float
  {
    return x + localX;
  }

  inline function wy(localY:Float):Float
  {
    return y + localY;
  }

  // ------------------------------------------------------------------
  // 数据
  // ------------------------------------------------------------------

  public function showInfo(?info:Null<FreeplayChartInfo>):Void
  {
    if (info == null)
    {
      showErrorState();
      return;
    }

    currentInfo = info;
    showBasics(info);

    setText(statTexts[0], info.hasScore ? formatNumber(info.bestScore) : '0', STATS_SIZE, 130);
    setText(statTexts[1], '--:--', STATS_SIZE, 130);
    setText(statTexts[2], '${info.bpm}', STATS_SIZE, 130);

    updateRating(info.stars, info.charter);

    lastChartSpeed = 0;
    noteBar.changeData(0, 0);
    holdBar.changeData(0, 0);
    speedBar.changeData(0, 0);
    keyBar.changeData(0, 0);

    reloadReplays();
  }

  public function showBasics(info:Null<FreeplayChartInfo>):Void
  {
    if (info == null)
    {
      showErrorState();
      return;
    }

    setText(titleText, info.title, TITLE_SIZE, titleMaxWidth);
    setText(artistText, info.artist, ARTIST_SIZE, artistMaxWidth);
    showDifficulty(info.difficulty, info.stars);
  }

  public function showChartStats(notes:Int, holds:Int, durationMs:Float, speed:Float, keys:Int, bpm:Int):Void
  {
    setText(statTexts[1], formatDuration(durationMs), STATS_SIZE, 130);
    setText(statTexts[2], '$bpm', STATS_SIZE, 130);

    noteBar.changeData(notes);
    holdBar.changeData(holds);
    lastChartSpeed = speed;
    speedBar.changeData(Std.int(speed * 10) / 10);
    keyBar.changeData(keys);

    updateSpeedSuffix();
  }

  public function showRandom(difficulty:String):Void
  {
    setText(titleText, L10n.t('freeplay.ui_随机曲目_7e8439'), TITLE_SIZE, titleMaxWidth);
    setText(artistText, L10n.t('freeplay.ui_按确认键让命运决定_dc5ec1'), ARTIST_SIZE, artistMaxWidth);
    showDifficulty(difficulty, 0);

    for (txt in statTexts)
      setText(txt, '--', STATS_SIZE, 130);

    updateRating(0, '--');

    lastChartSpeed = 0;
    noteBar.changeData(0, 0);
    holdBar.changeData(0, 0);
    speedBar.changeData(0, 0);
    keyBar.changeData(0, 0);

    currentInfo = null;
    replayList = [];
    rebuildReplayRows();
  }

  function showErrorState():Void
  {
    setText(titleText, L10n.t('freeplay.ui_无可用谱面_13e352'), TITLE_SIZE, titleMaxWidth);
    setText(artistText, L10n.t('freeplay.ui_请检查mod的chart_b6558e'), ARTIST_SIZE, artistMaxWidth);
    showDifficulty('', 0);

    for (txt in statTexts)
      setText(txt, '--', STATS_SIZE, 130);

    updateRating(0, '--');

    lastChartSpeed = 0;
    noteBar.changeData(0, 0);
    holdBar.changeData(0, 0);
    speedBar.changeData(0, 0);
    keyBar.changeData(0, 0);

    currentInfo = null;
    replayList = [];
    rebuildReplayRows();
  }

  /**
   * 评分行：绿色胶囊 + 星星 + 两位小数，右侧 `Rate X.XX mapped by 谱师`。
   * 没有独立难度计算时按星级换算（1 星 ≈ 0.26，4 星 ≈ 0.74）。
   */
  function updateRating(stars:Int, charter:String):Void
  {
    final rate:Float = stars <= 0 ? 0 : Math.min(9.99, 0.1 + stars * 0.16);
    final rateStr:String = formatRate(rate);
    final color:Int = FlxColor.interpolate(RATE_MIN_COLOR, RATE_MAX_COLOR, Math.min(1, rate / 10));

    if (ratePill != null) ratePill.color = color;
    if (rateText != null) rateText.text = rateStr;
    if (mappedText != null)
    {
      mappedText.text = L10n.t('freeplay.ui_评分rate谱师ma_1c9e44', [rateStr, charter.length == 0 ? '--' : charter]);
      mappedText.color = color;
      setText(mappedText, mappedText.text, 15, panelWidth - TITLE_X - 96 - 20);
    }
  }

  function updateSpeedSuffix():Void
  {
    if (speedBar == null) return;
    final customized:Bool = Math.abs(speedMultiplier - 1.0) > 0.0001;
    speedBar.suffix = customized ? '  ×${formatMultiplier(speedMultiplier)}' : '';
    speedBar.refresh();
  }

  public function showSpeedMultiplier(value:Float):Void
  {
    speedMultiplier = value;

    final customized:Bool = Math.abs(value - 1.0) > 0.0001;
    if (speedEntryText != null) speedEntryText.color = customized ? 0xFFFFA94A : TEXT_MAIN;
    if (speedEntryBtn != null) speedEntryBtn.color = customized ? 0xFFFFE0B0 : FlxColor.WHITE;

    updateSpeedSuffix();
  }

  public function tickSpeedEntry():Bool
  {
    if (speedEntryBtn == null) return false;
    if (!TouchUtil.pressAction()) return false;
    if (!TouchUtil.overlaps(speedEntryBtn, assignedCamera)) return false;

    if (onOpenSettings != null) onOpenSettings();
    return true;
  }

  // ------------------------------------------------------------------
  // 演出
  // ------------------------------------------------------------------

  /** 直接落位（控件飞入转场已在切 State 前播完面板飞入时使用）。 */
  public function snapOpen():Void
  {
    FlxTween.cancelTweensOf(this);
    alpha = 1;
    x = restX;
  }

  public function playOpen(?delay:Float = 0.0):Void
  {
    final targetX:Float = restX;

    alpha = 0;
    x = targetX - 26;

    FlxTween.tween(this, {alpha: 1, x: targetX}, 0.35, {
      ease: FlxEase.quartOut,
      startDelay: delay,
      onComplete: (_) -> x = targetX
    });
  }

  public function playSwitch(dir:Int):Void
  {
    if (dir == 0 || titleText == null || artistText == null) return;

    final shift:Float = dir > 0 ? 14 : -14;

    for (txt in [titleText, artistText])
    {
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

  static function measureText(txt:FlxText):Float
  {
    if (txt == null) return 0;

    final field = txt.textField;
    if (field != null && field.textWidth > 0) return field.textWidth;

    return txt.width;
  }

  static function formatMultiplier(value:Float):String
  {
    final hundredths:Int = Std.int(Math.round(value * 100));
    final whole:Int = Std.int(hundredths / 100);
    final rest:Int = hundredths % 100;

    return '$whole.${rest < 10 ? '0' : ''}$rest';
  }

  static function formatRate(value:Float):String
  {
    final hundredths:Int = Std.int(Math.round(value * 100));
    final whole:Int = Std.int(hundredths / 100);
    final rest:Int = hundredths % 100;

    return '$whole.${rest < 10 ? '0' : ''}$rest';
  }

  // ------------------------------------------------------------------
  // 主色调
  // ------------------------------------------------------------------

  public function setAccent(color:Int):Void
  {
    if (color == accentColor) return;
    accentColor = color;

    if (diffLabel != null) diffLabel.color = lighten(color, 0.62);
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

  function makeIcon(key:String, size:Int):Null<FlxSprite>
  {
    try
    {
      final icon:FlxSprite = new FlxSprite();
      icon.loadGraphic(Paths.image(key));
      icon.setGraphicSize(size, size);
      icon.updateHitbox();
      icon.active = false;
      icon.scrollFactor.set(0, 0);
      return icon;
    }
    catch (e:Dynamic)
    {
      trace('[FreeplayDetailPanel] 图标加载失败 ($key): $e');
      return null;
    }
  }

  static function formatDuration(millis:Float):String
  {
    if (millis <= 0 || !Math.isFinite(millis)) return '--:--';

    final totalSeconds:Int = Std.int(millis / 1000);
    final minutes:Int = Std.int(totalSeconds / 60);
    final seconds:Int = totalSeconds % 60;

    return '${minutes < 10 ? '0' : ''}$minutes:${seconds < 10 ? '0' : ''}$seconds';
  }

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
