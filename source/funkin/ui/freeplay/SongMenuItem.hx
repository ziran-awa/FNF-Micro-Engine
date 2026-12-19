package funkin.ui.freeplay;

import funkin.ui.FullScreenScaleMode;
import funkin.ui.freeplay.FreeplayState.FreeplaySongData;
import funkin.data.freeplay.album.AlbumRegistry;
import funkin.data.story.level.LevelRegistry;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import funkin.graphics.shaders.HSVShader;
import funkin.graphics.shaders.GaussianBlurShader;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxPoint;
import flixel.math.FlxMath;
import flixel.util.FlxTimer;
import funkin.util.MathUtil;
import funkin.graphics.shaders.Grayscale;
import openfl.display.BlendMode;
import flixel.FlxObject;
import flixel.FlxCamera;
import funkin.graphics.FunkinSprite;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.addons.effects.FlxTrail;
import funkin.play.scoring.Scoring.ScoringRank;
import flixel.util.FlxColor;
import funkin.ui.story.Level;
import funkin.ui.PixelatedIcon;
import funkin.util.TouchUtil;
import funkin.util.SwipeUtil;

using StringTools;

class SongMenuItem extends FlxSpriteGroup
{
  public var capsule:FlxSprite;

  var pixelIcon:PixelatedIcon;

  /**
   * Modify this by calling `init()`
   * If `null`, assume this SongMenuItem is for the "Random Song" option.
   */
  public var freeplayData(default, null):Null<FreeplaySongData> = null;

  public var selected(default, set):Bool;
  public var forceHighlight(default, set):Bool;

  var songText:CapsuleText;

  public var favIconBlurred:FlxSprite;
  public var favIcon:FlxSprite;

  public var ranking:FreeplayRank;
  public var blurredRanking:FreeplayRank;

  public var fakeRanking:FreeplayRank;
  public var fakeBlurredRanking:FreeplayRank;

  /** 本帧应该待的位置（世界坐标），由 `FreeplayState.layoutCapsulesForScroll()` 每帧写。 */
  public var targetPos:FlxPoint = new FlxPoint();

  /**
   * 位置控制权挂起：`true` 时 `update()` 不再写 `x/y`，交给外部动画（退场补间、结算演出、
   * 抽签飞走…）独占。
   *
   * 行位置现在是**每帧重算**的（见 {@link updateLayout}），任何用 `FlxTween` 直接写 `x`
   * 的演出都会被当场覆盖 —— 演出开始前置 `true`、结束时置回 `false` 就行，不再需要
   * 「把基准位置反解出来」那套容易算两遍的机制。
   */
  public var layoutSuspended:Bool = false;

  /** 选中时卡片往左让出的距离，平滑逼近 `selectShiftTarget`（source-nf 的 `chooseX`）。 */
  var selectShift:Float = 0;

  var selectShiftTarget:Float = 0;

  public var onConfirm:Void->Void;
  public var grayscaleShader:Grayscale;

  public var hsvShader(default, set):HSVShader;

  // var diffRatingSprite:FlxSprite;
  public var weekText:FunkinSprite;
  public var newText:FlxSprite;

  var difficultyNumbers:Array<CapsuleNumber> = []; // referred to as "bignumbers" in the .fla file!
  var bpmNumbers:Array<CapsuleNumber> = []; // referred to as "smallnumbers" in the .fla file!

  var impactThing:FunkinSprite;

  public var sparkle:FlxSprite;

  var sparkleTimer:FlxTimer;

  public var theActualHitbox:FlxObject;

  var index:Int;

  public var curSelected:Int;

  // ---- 卡片外观（仿 source-nf 的 SongRect）----
  /** 胶囊美术的整体缩放基准（0.8）：行卡片里只用来换算子元素字号/行高。 */
  public static inline final realScaled:Float = 0.8;

  // 胶囊美术是按 `realScaled`（0.8）绕 sprite 中心缩放绘制的，而所有子元素（歌名/BPM/难度）
  // 用的是未缩放坐标 ⇒ 美术上的像素要先换算到组坐标：
  //   visual = origin * (1 - 0.8) + art * 0.8 ，origin = (612/2, 132/2) = (306, 66)
  // 下面注释里的 art 坐标来自图集实测：屏幕外框 x92..488 / y28..88，内区 x96..484 / y32..82。
  static inline final CARD_ART_SCALE:Float = 0.8;
  static inline final CARD_ART_ORIGIN_X:Float = 612 * 0.5;
  static inline final CARD_ART_ORIGIN_Y:Float = 132 * 0.5;

  // 屏幕外框（已换算）：art(92,28,396x60) → visual(134.8, 35.6, 316.8x48)
  static inline final CARD_SCREEN_X:Float = 134.8;
  static inline final CARD_SCREEN_Y:Float = 35.6;
  static inline final CARD_SCREEN_WIDTH:Int = 317;
  static inline final CARD_SCREEN_HEIGHT:Int = 48;
  static inline final CARD_SCREEN_RADIUS:Int = 3;
  static inline final CARD_HALO_THICKNESS:Int = 2;

  // 屏幕内区（已换算）：art(96,32,388x50) → visual(138, 38.8, 310.4x40)
  static inline final CARD_COVER_X:Float = 138;
  static inline final CARD_COVER_Y:Float = 38.8;
  static inline final CARD_COVER_WIDTH:Int = 310;
  static inline final CARD_COVER_HEIGHT:Int = 40;
  static inline final CARD_COVER_RADIUS:Int = 5;

  // 作者名塞在底部胶壳的空档里：BPM 数字结束于 218，难度标签起于 414，中间那三个小圆点是装饰。
  static inline final CARD_ARTIST_X:Float = 270;
  static inline final CARD_ARTIST_Y:Float = 88;
  static inline final CARD_ARTIST_SIZE:Int = 16;
  static inline final CARD_ARTIST_MAX_WIDTH:Float = 140;

  // 未选中时封面压暗一点，选中的那张亮回来。
  static inline final CARD_COVER_DIM:Int = 0xFFB0B0B0;
  // 选中卡片往左让出的距离（source-nf 的 chooseX 效果）。
  static inline final CARD_SELECT_SHIFT:Float = -12;
  // 高光强度：常亮底 + 每拍脉冲峰值。
  static inline final CARD_HALO_IDLE:Float = 0.10;
  static inline final CARD_HALO_PEAK:Float = 0.34;

  // ---- 行卡片模式（仿 NovaFlare 的选歌列表）----
  // 原版 V-Slice 的「磁带胶囊」换成右侧竖排的扁平行卡片：左边一张方形封面缩略图，
  // 右边歌名 + 曲师，选中那行整块变成黄色高亮条。
  // 胶囊美术（`capsule`）以及它上面那一堆贴片（BPM/难度数字、「NEW」标、评级图标）
  // 全部保留以兼容旧逻辑，但在行卡片初始化/刷新时统一隐藏并停用；不再每帧反复扫整组对象。
  /** 是否使用行卡片外观。 */
  public static var ROW_MODE:Bool = true;

  /**
   * 行卡片宽度。
   *
   * 比「屏幕里能看见的那一段」宽一截：右端多出来的 {@link ROW_RIGHT_BLEED} 落在屏幕外，
   * 于是每一行都是「从右边伸出画面」的（source-nf 的 `SongRect` 就是
   * `x = FlxG.width - width + 80`，行尾同样被屏幕吃掉）。
   */
  public static inline final ROW_WIDTH:Int = 560;
  public static inline final ROW_HEIGHT:Int = 70;
  public static inline final ROW_GAP:Float = -2;
  public static inline final ROW_RADIUS:Int = 17;

  // ---- 行卡片入场 ----
  // 原版那套「胶囊 7 帧跳入」在行卡片模式下**完全看不见**：真正被画出来的是
  // `rowLayers` 那几层，而旧 `capsule` 在初始化时就会隐藏。所以行卡片另走一套：
  // 从右侧滑入 + 逐行错开 + `easeOutCubic` 收尾，整列像瀑布一样落位。
  /** 入场时相对目标位置向右偏出的距离。 */
  static inline final ROW_ENTER_SHIFT:Float = 150;
  /** 单行滑入用时。 */
  static inline final ROW_ENTER_DURATION:Float = 0.38;
  /** 相邻两行的起跑间隔；行数多了不无限累加（见 {@link ROW_ENTER_MAX_STEP}）。 */
  static inline final ROW_ENTER_STAGGER:Float = 0.042;
  /** 错开最多算到第几行，再往下都和这一行同时起跑，避免长歌单要等好几秒。 */
  static inline final ROW_ENTER_MAX_STEP:Int = 8;

  // ---- 位置跟随（对齐 source-nf 的 `SongRect`）----
  // source-nf 的 `SongRect` 只在 `draw()` 里把 `x/y` 写成当帧算出的 `realX/realY`：位置是
  // **每帧重算的直接量**，唯一的平滑量是横向的 `chooseX`（选中让位）。这里照同一套：
  // 行位置不再自己插值，滚动的手感完全由 `FreeplayState` 那一个缓动（`curSelectedFloat`）决定。
  /**
   * 选中让位的平滑时间常数（秒）。
   *
   * 这是行内**唯一**还在缓动的位置量（对应 source-nf 的 `chooseX`）。给得比 0.25 小，
   * 是因为滚动本身已经是平滑的了，再叠一层慢速让位就看得出「按完了还在挪」。
   */
  static inline final ROW_SHIFT_SMOOTH:Float = 0.10;

  /**
   * 垂直方向的重排平滑时间常数（秒）。
   *
   * 只在**列表重排**（换筛选 / 搜索 / 来源分页）时才有意义，见 {@link relayoutY}。
   * 滚动时每行的 `targetPos.y` 是常量、靠相机 `scroll.y` 在动，所以完全不参与滚动 —— 滚动
   * 阶段零滞后，这正是「跟手」的前提。
   */
  static inline final ROW_Y_SMOOTH:Float = 0.08;


  /**
   * 行右端伸出屏幕外的宽度。
   *
   * 行内所有「贴右边」的东西（星级、评级徽章）都按 {@link ROW_VISIBLE_WIDTH} 对齐，
   * 不然它们会跟着一起跑到屏幕外，玩家什么都看不到。
   */
  public static inline final ROW_RIGHT_BLEED:Float = 80;

  /** 行在屏幕里真正看得见的那一段宽度。 */
  public static inline final ROW_VISIBLE_WIDTH:Float = ROW_WIDTH - ROW_RIGHT_BLEED;

  /**
   * 行左端的屏幕坐标：整列贴在右侧、右端伸出屏幕外 `ROW_RIGHT_BLEED`。
   *
   * 1280 宽时约等于 590（详情面板右缘是 562，中间留一点缝）。
   */
  public static function rowLeftX():Float
  {
    return FlxG.width - ROW_WIDTH + ROW_RIGHT_BLEED;
  }

  /** 第一行（也就是选中项）的顶部 y。 */
  public static inline final ROW_TOP:Float = 136;

  /**
   * 角色小图方块，尺寸照 source-nf 的 `icon.setGraphicSize(bg.height * 0.8)`：
   * 0.8 倍行高、垂直居中，文字紧跟在它右边。
   */
  static inline final ROW_THUMB_SIZE:Int = 48;
  static inline final ROW_ICON_X:Float = 12;
  static inline final ROW_ICON_Y:Float = (ROW_HEIGHT - 48) * 0.5;
  static inline final ROW_THUMB_X:Float = 0;
  static inline final ROW_THUMB_Y:Float = 0;

  static inline final ROW_TEXT_X:Float = 70;
  static inline final ROW_NAME_SIZE:Int = 24;
  static inline final ROW_ARTIST_SIZE:Int = 15;
  static inline final ROW_NAME_Y:Float = 8;
  static inline final ROW_ARTIST_Y:Float = 37;

  static inline final ROW_BG_COLOR:Int = 0xE8FFFFFF;
  /**
   * 选中行的底色：白色低透明块。
   *
   * 对齐 `source-nf/states/freeplayState/objects/song/SongRect.hx` 的 `selectLight`
   * （纯白、低 alpha、圆角 = 行高/4）：原版是靠一层白色浮块把选中行「提」起来，
   * 而不是换一个彩色底。太亮会盖住曲绘，这里取 36% 白。
   */
  static inline final ROW_BG_SELECTED:Int = 0x5CFFFFFF;
  static inline final ROW_BORDER_COLOR:Int = 0x24FFFFFF;
  static inline final ROW_BORDER_SELECTED:Int = 0x66FFFFFF;

  /** 卡片左侧角色小图的尺寸（仿 source-nf：行高的 0.8 倍左右）。 */
  static inline final ROW_ICON_SIZE:Int = 48;

  /**
   * 「随机曲目」那一行的图标。
   *
   * 随机行没有角色（`freeplayData == null`），方块里原本是空的，在一列角色小图标里
   * 看起来像「这张图没加载出来」。用 microui 自带的那颗骰子顶上去（400×400 的彩色图，
   * 不染色，按短边装进 {@link ROW_ICON_SIZE} 的方块）。
   */
  static inline final ROW_RANDOM_ICON_KEY:String = 'microui/freeplay/random';

  /**
   * 行尾的难度星级：5 颗小星，画在评级徽章左边。
   *
   * 图形来自 `microui/freeplay/star`（白星）/ `bluestar`（蓝星），和左侧详情面板里那排
   * 10 槽位星条同一套图；尺寸按行高收小，所以 `STEP` 比 `SIZE` 略小一点。
   */
  static inline final ROW_STAR_COUNT:Int = 5;
  static inline final ROW_STAR_SIZE:Int = 14;
  static inline final ROW_STAR_STEP:Int = 12;
  static inline final ROW_STAR_Y:Float = 25;

  /** 歌名/曲师可用宽度（卡片可见 480，减去左侧图标和右侧留白）。 */
  static inline final ROW_TEXT_MAX:Float = 392;

  /**
   * 横向弧度的上限（px）。见 {@link arcOffset}：行尾贴着屏幕右缘的星级/徽章决定了它不能太大。
   */
  public static inline final ROW_ARC_MAX:Float = 20;

  /** 行尾徽章的右内边距：按钮的斜切右端会往里收一点，贴边会露出去。 */
  static inline final ROW_RIGHT_INSET:Float = 8;

  /**
   * 选中行横向让开的距离（负值 = 往左）。
   *
   * 行右端本来就伸出屏幕外，选中那一行往左挪一点、再放大一点，左端就从面板右缘旁边
   * 「滑出来」，读起来是「从那一排里浮出来」。取值和 source-nf 的 `chooseX = -20` 对齐
   * —— 这里曾经写成 `+26`（和注释反号），于是选中的那行反方向缩进屏幕外，看不到「让位」。
   */
  static inline final ROW_SELECT_SHIFT:Float = -20;

  /**
   * 选中行的放大倍率（放大后配合 `SongItemGroup.topCapsule` 压到其它行上面）。
   *
   * 1.075 是「一眼能看出来、又不至于顶到上下两行」的折中：行高 64 + 间隙 8，
   * 放大后高度约 68.8，仍在 72 的槽位内，不会跟邻行贴脸。
   */
  static inline final ROW_SELECT_ZOOM:Float = 1.0;

  /** 选中行背后的主色光晕透明度（常态 / 节拍脉冲）。 */
  static inline final ROW_GLOW_IDLE:Float = 0.14;
  static inline final ROW_GLOW_PEAK:Float = 0.22;

  /** 鼠标悬停在未选中行上时的反馈强度（提亮交给选中高光层，不动底色 alpha）。 */
  static inline final ROW_HOVER_BG_BOOST:Float = 0.0;
  static inline final ROW_HOVER_GLOW:Float = 0.12;

  /** 光晕比行本体大出来的边（每边）。 */
  static inline final ROW_GLOW_SPREAD:Int = 12;

  static inline final ROW_STAR_ON:Int = 0xFFFFC94A;
  static inline final ROW_STAR_OFF:Int = 0x3DFFFFFF;

  /** 行尾星级的两张图（取不到时退回 `StarArt` 画的星，颜色就是上面两档）。 */
  static var rowStarOnGraphic:Null<FlxGraphic> = null;
  static var rowStarOffGraphic:Null<FlxGraphic> = null;

  /**
   * 程序化斜切轮廓的缓存键。
   *
   * 行底板**完全程序化**（`rowMask()` 画平行四边形），不再读 `microui/freeplay/button.png`
   * —— 那张贴图专属底部功能条。这里的 key 只作为 `FlxG.bitmap` 里的注册名。
   */
  static inline final ROW_MASK_KEY:String = 'freeplay-row-mask';

  /**
   * 斜切长条左上角相对左下角缩进的宽度（按 `ROW_HEIGHT` 缩放后约 30px）。
   * 行里的缩略图 / 文字都要右移这么多，否则会露在斜边外面。
   */
  static inline final ROW_SLANT:Float = 30;

  static var rowMaskGraphic:Null<FlxGraphic> = null;
  static var rowMaskMissing:Bool = false;

  var rowBg:FlxSprite;
  var rowBgSelected:FlxSprite;
  var rowThumb:FlxSprite;
  var rowThumbFallback:FlxSprite;

  /** 缩略图方块里的角色小图（`CharacterIconArt` 的第一帧）。 */
  var rowIcon:FlxSprite;

  /** 选中行背后的主色光晕（ADD 混合）与左侧主色竖条。 */
  var rowGlow:FlxSprite;
  var rowAccentBar:FlxSprite;

  /** 行尾的 5 颗难度星。 */
  var rowStars:Array<FlxSprite> = [];

  /** 点亮用的蓝星，和 {@link rowStars} 同坐标叠着，靠 `visible` 切换。 */
  var rowStarsLit:Array<FlxSprite> = [];

  /** 当前星级（0~5），`applyRowVisibility()` 重排显隐时要记得按它点亮。 */
  var rowStarRating:Int = 0;

  /** 光晕当前透明度，每帧朝目标插值。 */
  var rowGlowAlpha:Float = 0;

  /** 未选中底色的基准 alpha（悬停提亮在这个值上叠加）。 */
  var rowBgBaseAlpha:Float = 0.76;

  /** 光晕目标透明度（选中 0.15 / 未选中 0）。 */
  var rowGlowTarget:Float = 0;

  /** 选中放大的当前值 / 目标值（每帧缓动，见 `update()`）。 */
  var rowZoom:Float = 1;
  var rowZoomTarget:Float = 1;

  /** 行卡片从右侧滑入的入场动画：是否进行中 / 已经过的时间 / 起跑延迟。 */
  var rowEntering:Bool = false;
  var rowEnterTime:Float = 0;
  var rowEnterDelay:Float = 0;

  // ---- 位置实时量（对齐 source-nf `SongRect`）----
  // 这些字段每帧由 `updateLayout()` 重算，**只是「应该在哪」的取值**；
  // 真正写进 `x/y` 发生在 `draw()` 里（省掉一次 update→draw 的坐标往返，也让 update 顺序与绘制解耦）。
  /** 本帧的横坐标（已含选中让位 `selectShift` 与弧度 `rowArcX`）。 */
  public var realX:Float = 0;

  /** 本帧的纵坐标（世界坐标槽位，滚动由相机 `scroll.y` 承载）。 */
  public var realY:Float = 0;

  /** 纵向插值的目标值（只用于识别「列表重排」并做一次柔和过渡，见 `relayoutY()`）。 */
  var layoutTargetY:Float = 0;

  /** `rowZoom` 上一次真正写进贴图的值，用来避免每帧重复设 scale。 */
  var rowZoomApplied:Float = 1;

  /**
   * 参与选中放大的行内视觉层，以及它们**各自的**原始缩放。
   *
   * 底板/缩略图/星星都靠 `setGraphicSize()` 定尺寸（那会把 `scale` 设成绝对值），
   * 所以放大不能直接写 `scale`，必须记住基准再乘倍率，否则会把贴图尺寸冲掉。
   */
  var rowLayers:Array<FlxSprite> = [];
  var rowLayerBase:Map<FlxSprite, {sx:Float, sy:Float}> = [];

  /**
   * 行在「离选中行越远越往右」的弧度位移（source-nf `SongRect.calcX()` 里的 `moveX`）。
   *
   * 由 `FreeplayState.layoutCapsulesForScroll()` 每帧按槽位算好写进来；**直接生效、不走缓动**
   * —— 它描述的是「这一行当前在世界里的位置」，一旦跟着 `baseX` 一起插值，整列滚动时会有
   * 一层黏糊糊的拖尾，看起来像贴图在抖。
   */
  public var rowArcX:Float = 0;

  /** 鼠标悬停强度（0~1，缓动）：只提亮底色与光晕，不改选中状态。 */
  var rowHoverAlpha:Float = 0;
  var rowHoverTarget:Float = 0;

  /** 悬停判定用的复用点，避免每帧给几十行各 new 一个 `FlxPoint`。 */
  static var hoverPoint:FlxPoint = new FlxPoint();

  /** 这一行有没有取到角色小图。 */
  var rowHasIcon:Bool = false;

  var rowName:FlxText;
  var rowArtist:FlxText;

  /** 当前角色主色，选中行就用它。`-1` 表示还没设过。 */
  var rowAccent:Int = -1;

  /** 行卡片里除了行本身之外的旧组件，每帧压成不可见。 */
  var legacyMembers:Array<FlxSprite> = [];

  /** 评级徽章（原版画在胶囊屏幕上），行模式下抬到行尾显示。 */
  var rowRankSprites:Array<FlxSprite> = [];

  /** 行卡片是否已经可以显示（跟着弹入动画走）。 */
  var rowVisible:Bool = false;

  /** 星级第一颗的局部左端（世界坐标由 `draw()` 里的 `placeRowLayer()` 补组偏移）。 */
  var rowStarStartX:Float = 0;

  /** 当前这首歌有没有方形封面：没有的话行里只留占位块，别沿用上一首的图。 */
  var rowHasThumb:Bool = false;

  /** 卡片封面（相册封面裁出来的缩略图），没有相册信息时隐藏。 */
  public var cardCover:FlxSprite;

  /** 选中高光：屏幕外框上的一圈白色描边（ADD 混合）。 */
  public var cardHalo:FlxSprite;

  /** 歌曲作者，显示在卡片底部胶壳上。 */
  public var cardArtist:FlxText;

  public function new(x:Float, y:Float)
  {
    super(x, y);

    capsule = new FlxSprite();
    // 胶囊不再使用贴图：行卡片模式下它会在初始化时隐藏，图集只是白白占显存
    // （一张 7 帧的大图集 × 每首歌一个实例的纹理引用）。改成程序化生成的斜切底板，
    // 尺寸取行卡片常量，保证 `capsule.width * 0.26` 这类布局算式仍然有意义。
    capsule.loadGraphic(makeRowArt(ROW_WIDTH, ROW_HEIGHT, 0xFFFFFFFF).graphic);
    add(capsule);

    // 卡片封面：铺在胶囊「显示屏」的内区里，压在所有文字/数字之下。
    cardCover = new FlxSprite(CARD_COVER_X, CARD_COVER_Y);
    cardCover.visible = false;
    add(cardCover);
    grpHide.add(cardCover);

    // 选中高光：一圈贴住屏幕外框的白色描边，平时透明，选中时微亮并在每拍脉冲。
    cardHalo = new FlxSprite(CARD_SCREEN_X, CARD_SCREEN_Y, CardCoverArt.getHalo(CARD_SCREEN_WIDTH, CARD_SCREEN_HEIGHT, CARD_SCREEN_RADIUS, CARD_HALO_THICKNESS));
    cardHalo.blend = BlendMode.ADD;
    cardHalo.alpha = 0;
    cardHalo.active = false;
    add(cardHalo);
    grpHide.add(cardHalo);

    // 作者名：底部胶壳中间那段空档（BPM 标签与难度标签之间）。
    cardArtist = new FlxText(CARD_ARTIST_X, CARD_ARTIST_Y, 0, '', CARD_ARTIST_SIZE);
    cardArtist.font = Paths.UI_FONT_PATH;
    cardArtist.color = 0xFFC6DCFF;
    cardArtist.visible = false;
    add(cardArtist);
    grpHide.add(cardArtist);

    // bpmText / difficultyText 是旧胶囊（atlas 模式）的静态标签，行卡片模式下从不被读取，
    // 纯占显存与对象数 —— 已移除。weekText / newText 被外部引用，保留。

    weekText = new FunkinSprite(291, 88);
    weekText.scale.set(0.9, 0.9);
    weekText.visible = false;
    weekText.active = false;
    add(weekText);

    newText = new FlxSprite(454, 9);
    newText.frames = Paths.getSparrowAtlas('freeplay/freeplayCapsule/new');
    newText.animation.addByPrefix('newAnim', 'NEW notif', 24, true);
    newText.animation.play('newAnim', true);
    newText.setGraphicSize(Std.int(newText.width * 0.9));
    add(newText);

    for (i in 0...2)
    {
      var num:CapsuleNumber = new CapsuleNumber(466 + (i * 30), 32, true, 0);
      add(num);

      difficultyNumbers.push(num);
    }

    for (i in 0...3)
    {
      var num:CapsuleNumber = new CapsuleNumber(185 + (i * 11), 88.5, false, 0);
      add(num);

      bpmNumbers.push(num);
    }

    // doesn't get added, simply is here to help with visibility of things for the pop in!
    // （实例在字段声明处创建：卡片封面等元素在构造早期就要往里塞。）

    fakeRanking = new FreeplayRank(420, 41);
    add(fakeRanking);

    fakeBlurredRanking = new FreeplayRank(fakeRanking.x, fakeRanking.y);
    add(fakeBlurredRanking);

    fakeRanking.visible = false;
    fakeBlurredRanking.visible = false;

    fakeRanking.visible = false;

    ranking = new FreeplayRank(420, 41);
    add(ranking);

    blurredRanking = new FreeplayRank(ranking.x, ranking.y);
    add(blurredRanking);

    sparkle = new FlxSprite(ranking.x, ranking.y);
    sparkle.frames = Paths.getSparrowAtlas('freeplay/sparkle');
    sparkle.animation.addByPrefix('sparkle', 'sparkle Export0', 24, false);
    sparkle.animation.play('sparkle', true);
    sparkle.scale.set(0.8, 0.8);
    sparkle.blend = BlendMode.ADD;
    sparkle.visible = false;
    sparkle.alpha = 0.7;
    add(sparkle);

    // ranking.loadGraphic(Paths.image('freeplay/ranks/' + rank));
    // ranking.scale.x = ranking.scale.y = realScaled;
    // ranking.alpha = 0.75;
    // ranking.visible = false;
    // ranking.origin.set(capsule.origin.x - ranking.x, capsule.origin.y - ranking.y);
    // add(ranking);
    // grpHide.add(ranking);

    // switch (rank)
    // {
    //   case 'perfect':
    //     ranking.x -= 10;
    // }

    grayscaleShader = new Grayscale(1);

    // diffRatingSprite = new FlxSprite(145, 90).loadGraphic(Paths.image('freeplay/diffRatings/diff00'));
    // diffRatingSprite.shader = grayscaleShader;
    // diffRatingSprite.origin.set(capsule.origin.x - diffRatingSprite.x, capsule.origin.y - diffRatingSprite.y);
    // TODO: Readd once ratings are fully implemented
    // add(diffRatingSprite);
    // grpHide.add(diffRatingSprite);

    songText = new CapsuleText(capsule.width * 0.26, 45, 'Random', Std.int(40 * realScaled));
    add(songText);
    grpHide.add(songText);

    // TODO: Use value from metadata instead of random.
    updateDifficultyRating(FlxG.random.int(0, 20));

    pixelIcon = new PixelatedIcon(160, 35);
    add(pixelIcon);
    grpHide.add(pixelIcon);

    favIconBlurred = new FlxSprite(380, 40);
    favIconBlurred.frames = Paths.getSparrowAtlas('freeplay/favHeart');
    favIconBlurred.animation.addByPrefix('fav', 'favorite heart', 24, false);
    favIconBlurred.animation.play('fav');

    favIconBlurred.setGraphicSize(50, 50);
    favIconBlurred.blend = BlendMode.ADD;
    favIconBlurred.visible = false;
    add(favIconBlurred);

    favIcon = new FlxSprite(favIconBlurred.x, favIconBlurred.y);
    favIcon.frames = Paths.getSparrowAtlas('freeplay/favHeart');
    favIcon.animation.addByPrefix('fav', 'favorite heart', 24, false);
    favIcon.animation.play('fav');
    favIcon.setGraphicSize(50, 50);
    favIcon.visible = false;
    favIcon.blend = BlendMode.ADD;
    add(favIcon);

    setVisibleGrp(false);

    theActualHitbox = new FlxObject(capsule.x + 160, capsule.y - 20, Math.round(capsule.width / 1.4), Math.round(capsule.height / 1.4));
    theActualHitbox.cameras = cameras;
    theActualHitbox.active = false;

    if (ROW_MODE) buildRowVisuals();
  }

  /**
   * 构建行卡片外观。
   *
   * 必须在 `new()` 的最后调用：先把此前加进来的所有子对象记进 `legacyMembers`，
   * 随后统一隐藏并停用，这样胶囊贴片不会漏出来，也不会继续占用更新循环。
   */
  function buildRowVisuals():Void
  {
    final legacyCount:Int = length;

    // 评级徽章/闪光这几个要留在画面上（行尾显示），不在隐藏名单里。
    final keepVisible:Array<FlxSprite> = [ranking, blurredRanking, fakeRanking, fakeBlurredRanking, sparkle];

    for (i in 0...legacyCount)
    {
      final member:Null<FlxSprite> = members[i];
      if (member == null) continue;
      if (keepVisible.contains(member)) continue;
      legacyMembers.push(member);
    }

    // 光晕必须在底色之前加：ADD 混合的一层，盖在行底下才像「发光」，盖上去就成了白斑。
    // 使用同方向的斜切轮廓，避免光晕从按钮斜边两侧漏出来。
    rowGlow = makeRowArt(ROW_WIDTH + ROW_GLOW_SPREAD * 2, ROW_HEIGHT + ROW_GLOW_SPREAD * 2, 0xFFFFFFFF);
    rowGlow.blend = BlendMode.ADD;
    rowGlow.alpha = 0;
    rowGlow.visible = false;
    rowGlow.active = false;
    rowGlow.x = -ROW_GLOW_SPREAD;
    rowGlow.y = -ROW_GLOW_SPREAD;
    add(rowGlow);

    rowBg = makeRowBackground(ROW_BG_COLOR);
    rowBgBaseAlpha = rowBg.alpha;
    add(rowBg);

    // 选中高光：白色低透明叠加（ADD），让整张卡片亮起来（截图里选中的 Cocoa 卡片）。
    rowBgSelected = makeRowBackground(0xFFFFFFFF);
    rowBgSelected.blend = BlendMode.ADD;
    rowBgSelected.alpha = 0;
    rowBgSelected.visible = false;
    add(rowBgSelected);

    // 截图里没有左侧竖条，保留对象但不显示（兼容旧逻辑）。
    rowAccentBar = new FlxSprite(0, 0, RoundRectArt.getFill(4, 34, 2, 0xFFFFFFFF));
    rowAccentBar.visible = false;
    rowAccentBar.active = false;
    add(rowAccentBar);

    // 无封面时的兜底层（现在底色由 rowBg 承担，这里不再显示）。
    rowThumbFallback = new FlxSprite(0, 0, RoundRectArt.getFill(ROW_WIDTH, ROW_HEIGHT, ROW_RADIUS, 0x00000000));
    rowThumbFallback.visible = false;
    rowThumbFallback.active = false;
    add(rowThumbFallback);

    // 整张卡片封面（CardCoverArt 已做好 cover 裁切、左侧压暗与圆角）。
    rowThumb = new FlxSprite(0, 0);
    rowThumb.active = false;
    rowThumb.visible = false;
    add(rowThumb);

    rowIcon = new FlxSprite(ROW_ICON_X, ROW_ICON_Y);
    rowIcon.active = false;
    rowIcon.visible = false;
    add(rowIcon);

    rowName = new FlxText(ROW_TEXT_X, ROW_NAME_Y, 0, '', ROW_NAME_SIZE);
    rowName.font = Paths.UI_FONT_PATH;
    rowName.color = 0xFFFFFFFF;
    rowName.active = false;
    add(rowName);

    rowArtist = new FlxText(ROW_TEXT_X, ROW_ARTIST_Y, 0, '', ROW_ARTIST_SIZE);
    rowArtist.font = Paths.UI_FONT_PATH;
    rowArtist.color = 0xE6FFFFFF;
    rowArtist.active = false;
    add(rowArtist);

    buildRowStars();
    buildRowRank();

    registerRowLayers();

    applyRowVisibility();
    hideLegacyMembers();
  }

  /**
   * 行卡片模式不再使用旧胶囊贴片。显隐与 active 状态只在状态切换时整理，
   * 不必在每一帧扫描整组旧对象；禁用 active 也能避免隐藏贴片继续跑 update。
   */
  function hideLegacyMembers():Void
  {
    if (!ROW_MODE) return;

    for (spr in legacyMembers)
    {
      if (spr == null) continue;
      if (spr.visible) spr.visible = false;
      if (spr.active) spr.active = false;
    }
  }

  /**
   * 把行卡片的视觉层登记进「可放大」名单。
   *
   * 只登记行卡片自己的层，`legacyMembers`（那堆被压掉的胶囊贴片）不参与 —— 它们本来就不可见。
   */
  function registerRowLayers():Void
  {
    for (spr in [rowGlow, rowBg, rowBgSelected, rowAccentBar, rowThumbFallback, rowThumb, rowIcon, rowName, rowArtist])
      registerLayer(spr);

    for (spr in rowStars)
      registerLayer(spr);

    for (spr in rowStarsLit)
      registerLayer(spr);

    for (spr in rowRankSprites)
      registerLayer(spr);
  }

  /**
   * 登记一层，并记下它当前的缩放当基准。
   *
   * `origin` 必须挪到左上角：flixel 默认以贴图中心缩放，那样涨 6% 会让每层各往左上跑一点，
   * 整行看起来像「散架」；改成左上角之后，放大就是从行的左上角往右下长。
   */
  function registerLayer(spr:Null<FlxSprite>):Void
  {
    if (spr == null) return;

    if (!rowLayers.contains(spr)) rowLayers.push(spr);

    spr.origin.set(0, 0);

    // 基准要按「未放大」的值存：`spr.scale` 可能已经含了当前的 `rowZoom`。
    rowLayerBase.set(spr, {sx: spr.scale.x / Math.max(0.0001, rowZoom), sy: spr.scale.y / Math.max(0.0001, rowZoom)});
    applyRowZoom();
  }

  /**
   * 把当前 `rowZoom` 写进每一层。
   *
   * 位置不用动：`FlxSpriteGroup` 的 x/y 是移动子成员的「句柄」，缩放只改尺寸、不改坐标，
   * 所以行整体平移时贴图会跟着走，倍率也不会被插值吃掉。
   */
  function applyRowZoom():Void
  {
    rowZoomApplied = rowZoom;

    for (spr in rowLayers)
    {
      if (spr == null) continue;

      final base:Null<{sx:Float, sy:Float}> = rowLayerBase.get(spr);
      if (base == null) continue;

      spr.scale.set(base.sx * rowZoom, base.sy * rowZoom);
    }
  }

  /**
   * 行尾的难度星级：5 颗小星，`difficultyRating` 几颗就点亮几颗。
   *
   * 评级徽章占着最右边 96px，星星贴着它左边摆；歌名/曲师的裁切宽度也跟着收窄（`ROW_TEXT_MAX`）。
   */
  function buildRowStars():Void
  {
    final totalWidth:Float = (ROW_STAR_COUNT - 1) * ROW_STAR_STEP + ROW_STAR_SIZE;
    // 按「屏幕里看得见的那一段」右对齐：行右端还有 80px 在屏幕外。
    // 再让开 `ROW_ARC_MAX`：离选中行越远的行会整体右移（见 `arcOffset`），不让这一下
    // 星星就会跟着滑出屏幕右缘 —— 最多也就偏 20px，正好抵掉。
    final left:Float = ROW_VISIBLE_WIDTH - ROW_ARC_MAX - 96 - totalWidth - 14;

    // `draw()` 里每帧把每一层钉回「组坐标 + 局部坐标」，星星的局部左端记在这里复用。
    rowStarStartX = left;

    for (i in 0...ROW_STAR_COUNT)
    {
      // 白星和蓝星各一套、同坐标叠着，靠 `visible` 切换。
      //
      // **不要用 `loadGraphic()` 中途换图**：换完之后 `offset` 和原图对不上，点亮的那几颗
      // 会整体偏移十几像素（就是「白星一排、蓝星低一排」那个现象）。
      final base:FlxSprite = new FlxSprite(left + i * ROW_STAR_STEP, ROW_STAR_Y, rowStarGraphic(false));
      base.setGraphicSize(ROW_STAR_SIZE, ROW_STAR_SIZE);
      base.updateHitbox();
      base.active = false;
      add(base);
      rowStars.push(base);

      final lit:FlxSprite = new FlxSprite(left + i * ROW_STAR_STEP, ROW_STAR_Y, rowStarGraphic(true));
      lit.setGraphicSize(ROW_STAR_SIZE, ROW_STAR_SIZE);
      lit.updateHitbox();
      lit.active = false;
      lit.visible = false;
      add(lit);
      rowStarsLit.push(lit);
    }
  }

  /**
   * 按 `difficultyRating`（0~10）点亮星星；超出 5 颗的按满星算。
   */
  function refreshRowStars(rating:Int):Void
  {
    if (rowStars.length == 0) return;

    final filled:Int = Std.int(Math.max(0, Math.min(ROW_STAR_COUNT, rating)));
    rowStarRating = filled;

    for (i in 0...rowStars.length)
    {
      final lit:Bool = i < filled;

      final base:Null<FlxSprite> = rowStars[i];
      if (base != null) base.visible = rowVisible && !lit;

      final over:Null<FlxSprite> = i < rowStarsLit.length ? rowStarsLit[i] : null;
      if (over != null) over.visible = rowVisible && lit;
    }
  }

  /**
   * 行尾星级的贴图：`microui/freeplay/bluestar`（点亮）/ `star`（底槽）。
   *
   * 静态缓存 + `persist = true`，理由同 {@link rowMask()}：不钉住的话切场景会被
   * `purgeTextureCache()` 收走，第二次进 Freeplay 行尾的星全变空白。
   */
  static function rowStarGraphic(lit:Bool):Null<FlxGraphic>
  {
    final cached:Null<FlxGraphic> = lit ? rowStarOnGraphic : rowStarOffGraphic;
    if (cached != null && !cached.isDestroyed) return cached;

    var result:Null<FlxGraphic> = lit ? MicrouiStars.iconFull() : MicrouiStars.iconEmpty();

    if (result == null)
    {
      // 资源缺失时退回代码画的星（金色点亮 / 灰白底槽），至少能看出几颗。
      result = StarArt.getStar(32, lit ? ROW_STAR_ON : ROW_STAR_OFF);
    }

    if (result == null) return null;

    result.persist = true;

    if (lit) rowStarOnGraphic = result;
    else
      rowStarOffGraphic = result;

    return result;
  }

  /**
   * 建一层歌曲行底板。
   *
   * **不使用 `microui/freeplay/button.png`**（那张图专属底部功能条）：行卡片是自己算的
   * 斜切长条（`rowMask()` 程序化平行四边形），选中层只是换成另一种颜色。
   * 贴图方案会把 600×400 的圆角矩形拉成 770×64 的细长条，圆角与描边全糊掉。
   */
  function makeRowBackground(color:Int):FlxSprite
  {
    return makeRowArt(ROW_WIDTH, ROW_HEIGHT, color);
  }

  /** 按指定尺寸生成圆角卡片底板（白色剪影，颜色由 sprite.color / alpha 控制）。 */
  function makeRowArt(width:Int, height:Int, color:Int):FlxSprite
  {
    final radius:Int = width == ROW_WIDTH && height == ROW_HEIGHT ? ROW_RADIUS : ROW_RADIUS - 2;
    final sprite:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getFill(width, height, radius, 0xFFFFFFFF));
    sprite.color = colorToTint(color);
    sprite.alpha = colorAlpha(color);
    sprite.active = false;
    return sprite;
  }

  /** 生成并缓存行底板用的斜切轮廓（光晕与行底色共用同一形状）。 */
  static function rowMask():Null<FlxGraphic>
  {
    if (rowMaskGraphic != null && !rowMaskGraphic.isDestroyed) return rowMaskGraphic;

    // 斜切底板**程序化生成**，不再依赖 `ROW_MASK_KEY` 那张贴图。
    //
    // 原来这里找不到贴图就 `return null`，调用方退回圆角矩形 —— 于是「不用贴图」和
    // 「要斜切」直接冲突：去掉了贴图，斜切也就没了。这里按 `ROW_SLANT` 直接画一个
    // 平行四边形：顶边右移、底边不动的剪切形状，与截图里的斜切方向一致。
    try
    {
      final width:Int = ROW_WIDTH;
      final height:Int = ROW_HEIGHT;
      if (width < 2 || height < 2) return null;

      final bitmap:BitmapData = new BitmapData(width, height, true, 0x00000000);

      final shape:openfl.display.Shape = new openfl.display.Shape();
      shape.graphics.beginFill(0xFFFFFFFF);
      shape.graphics.moveTo(ROW_SLANT, 0);
      shape.graphics.lineTo(width, 0);
      shape.graphics.lineTo(width - ROW_SLANT, height);
      shape.graphics.lineTo(0, height);
      shape.graphics.lineTo(ROW_SLANT, 0);
      shape.graphics.endFill();
      bitmap.draw(shape);

      rowMaskGraphic = FlxG.bitmap.add(bitmap, false, ROW_MASK_KEY + '-procedural');
      if (rowMaskGraphic != null) rowMaskGraphic.persist = true;
      return rowMaskGraphic;
    }
    catch (e:Dynamic)
    {
      rowMaskMissing = true;
      trace(' WARNING '.warning() + '[SongMenuItem] 程序化斜切底板生成失败，退回圆角矩形: $e');
      return null;
    }
  }

  /** 贴图是按白色剪影画的，`color` 只吃 RGB；把可能带进来的 alpha 去掉。 */
  static inline function colorToTint(color:Int):Int
  {
    return 0xFF000000 | (color & 0xFFFFFF);
  }

  /**
   * 取 `0xAARRGGBB` 里的 alpha 当 sprite 的透明度（`0` 当作不透明）。
   *
   * `blank.png` 的内芯是纯白不透明，染色后整条都是实心的，得靠 `alpha` 才能做出
   * 「未选中半透明、选中更实」的层次 —— `FlxSprite.color` 的 alpha 本身不参与渲染
   * （`updateColorTransform` 用的是 `sprite.alpha`），所以不能指望染色带上透明度。
   */
  static inline function colorAlpha(color:Int):Float
  {
    final a:Int = (color >>> 24) & 0xFF;
    return a == 0 ? 1 : a / 255;
  }

  /** 感知亮度（0~1），只用来决定压在色块上的文字该用黑还是白。 */
  static function luminance(color:Int):Float
  {
    final r:Float = ((color >> 16) & 0xFF) / 255;
    final g:Float = ((color >> 8) & 0xFF) / 255;
    final b:Float = (color & 0xFF) / 255;
    return 0.299 * r + 0.587 * g + 0.114 * b;
  }

  /**
   * 换角色主色：选中的那一行整块变成这个颜色。
   *
   * @param color `0xRRGGBB` 或 `0xAARRGGBB`，来自 {@link CharacterIconArt.getColor}。
   */
  public function setRowAccent(color:Int):Void
  {
    if (color == rowAccent) return;

    rowAccent = color;
    applyRowSelection();
  }

  /**
   * 把评级徽章（`ranking` / `fakeRanking` / `sparkle`）挪到行尾。
   *
   * 它们在构造时比行背景先加进来，会被不透明的行背景盖住，所以要把它们重新 `add()` 一次提到
   * 最上层 —— 注意 `FlxSpriteGroup.add()` 会按组当前坐标给子对象加偏移，加完得把坐标补回去。
   */
  function buildRowRank():Void
  {
    rowRankSprites = [ranking, blurredRanking, fakeRanking, fakeBlurredRanking, sparkle];

    for (sp in rowRankSprites)
    {
      if (sp == null) continue;

      remove(sp, true);
      add(sp);

      // 组里的子对象坐标是世界坐标，写行尾位置时要把组的 x/y 算进去，
      // 否则徽章会跑到行的左边外面（组的 x 大约是 590，不是 0）。
      // 右端那 80px 在屏幕外，所以按 `ROW_VISIBLE_WIDTH` 对齐；
      // 再让开 `ROW_ARC_MAX`，抵消行被弧度整体右移的那 20px（和星级同一个基准）。
      sp.x = x + ROW_VISIBLE_WIDTH - ROW_ARC_MAX - 96 - ROW_RIGHT_INSET;
      sp.y = y + 8;

      // 新卡片外观不再显示评级徽章 / 闪光（截图只有角色图标 + 歌名 + 曲师）。
      if (ROW_MODE) sp.visible = false;
    }
  }

  /**
   * 鼠标悬停：把指针扫过的那一行底色提亮一档。
   *
   * 行画在 `funnyCam` 上、`scrollFactor = 1`，所以 `getScreenPosition(cam)` 拿到的相机空间
   * 坐标**就是**世界坐标，可以直接和 `x / y` 比 —— 不用 `overlaps()`（那个每次会给几十行
   * 各建一个矩形对象）。判定只做视觉，不改选中、不吃点击。
   *
   * 其余条件都收得很死：只有「真的一行都没被选中高亮」「行本身可见」「鼠标可见」时才亮，
   * 触屏 / 手柄 / 入场动画期间不会莫名其妙闪一下。
   */
  function updateRowHover(elapsed:Float):Void
  {
    var target:Float = 0;

    if (rowBg != null && rowVisible && FlxG.mouse.visible && !(selected || forceHighlight))
    {
      final cam:Null<FlxCamera> = getDefaultCamera();
      if (cam != null)
      {
        // `getWorldPosition` = 视口坐标 + `camera.scroll`，正好和 `scrollFactor = 1` 的行
        // 处在同一个坐标系里（`getScreenPosition` 在 flixel 5.9 起已废弃，且不含 scroll）。
        FlxG.mouse.getWorldPosition(cam, hoverPoint);
        if (hoverPoint.x >= x && hoverPoint.x <= x + ROW_VISIBLE_WIDTH
          && hoverPoint.y >= y && hoverPoint.y <= y + ROW_HEIGHT) target = 1;
      }
    }

    rowHoverTarget = target;

    if (rowHoverAlpha != rowHoverTarget)
    {
      rowHoverAlpha = MathUtil.smoothLerpPrecision(rowHoverAlpha, rowHoverTarget, elapsed, 0.18);
      if (Math.abs(rowHoverAlpha - rowHoverTarget) < 0.004) rowHoverAlpha = rowHoverTarget;
    }

    final nextAlpha:Float = Math.min(1, rowBgBaseAlpha + ROW_HOVER_BG_BOOST * rowHoverAlpha);
    if (Math.abs(rowBg.alpha - nextAlpha) > 0.002) rowBg.alpha = nextAlpha;
    if (rowBgSelected != null && (selected || forceHighlight))
    {
      final glow:Float = 0.14 + ROW_HOVER_GLOW * rowHoverAlpha;
      if (Math.abs(rowBgSelected.alpha - glow) > 0.002) rowBgSelected.alpha = glow;
    }
  }

  /**
   * 刚被选中时的一次性过渡：整行底色从「透明」灌满到主色，左侧主色竖条稍晚一点跟进。
   *
   * 以前是 `applyRowSelection()` 直接写死 alpha，看上去是「啪」地换一张图；现在用 0.22 秒
   * `quadOut` 灌进来，配合同时进行的左移 + 放大，读起来像「这一行浮出来了」。
   *
   * 只动 `alpha`（缩放层由 `applyRowZoom()` 独占，坐标由 `baseX` 独占），三者互不打架。
   */
  function playSelectFlash():Void
  {
    if (rowBgSelected == null) return;

    final targetAlpha:Float = rowBgSelected.alpha;
    FlxTween.cancelTweensOf(rowBgSelected);
    rowBgSelected.alpha = 0;
    FlxTween.tween(rowBgSelected, {alpha: targetAlpha}, 0.22, {ease: FlxEase.quadOut});

    if (rowAccentBar == null) return;

    FlxTween.cancelTweensOf(rowAccentBar);
    rowAccentBar.alpha = 0;
    FlxTween.tween(rowAccentBar, {alpha: 1}, 0.26, {ease: FlxEase.quadOut, startDelay: 0.05});
  }

  /** 按 `rowVisible` / 选中状态刷新行卡片各层的显隐。 */
  function applyRowVisibility():Void
  {
    if (rowBg == null) return;

    final showRow:Bool = ROW_MODE && rowVisible;
    final isSelected:Bool = showRow && (this.selected || this.forceHighlight);

    rowBg.visible = showRow;
    rowBgSelected.visible = isSelected;
    if (rowThumbFallback != null) rowThumbFallback.visible = false;
    rowThumb.visible = showRow && rowHasThumb;
    rowIcon.visible = showRow && rowHasIcon;
    rowName.visible = showRow;
    rowArtist.visible = showRow && rowArtist.text.length > 0;

    if (rowAccentBar != null) rowAccentBar.visible = false;
    if (rowGlow != null) rowGlow.visible = showRow;

    refreshRowStars(rowStarRating);

    // 星级和评级徽章在新卡片外观里不显示。
    for (spr in rowStars)
      if (spr != null) spr.visible = false;
    for (spr in rowStarsLit)
      if (spr != null) spr.visible = false;
    for (spr in rowRankSprites)
      if (spr != null) spr.visible = false;
  }

  /** 行卡片的高亮态：选中整行左移 + 提亮，未选中压暗一档。 */
  function applyRowSelection():Void
  {
    if (rowBg == null) return;

    final isSelected:Bool = (this.selected || this.forceHighlight);

    // 底色（无封面时可见）：每首歌一个色，选中提亮、未选中压暗。
    final accent:Int = rowAccent >= 0 ? rowAccent : defaultRowColor();
    if (rowBg != null)
    {
      rowBg.color = isSelected ? colorToTint(accent) : darkenColor(accent, 0.68);
      rowBg.alpha = 1;
    }

    // 选中高光层：白色 ADD 叠加。
    if (rowBgSelected != null)
    {
      rowBgSelected.color = 0xFFFFFFFF;
      rowBgSelected.alpha = isSelected ? 0.14 : 0;
    }

    if (rowGlow != null) rowGlow.color = colorToTint(accent);
    rowGlowTarget = isSelected ? ROW_GLOW_IDLE : 0;
    rowZoomTarget = 1;

    if (rowName != null) rowName.color = 0xFFFFFFFF;
    if (rowArtist != null) rowArtist.color = 0xE6FFFFFF;
    if (rowThumb != null)
    {
      rowThumb.color = 0xFFFFFFFF;
      rowThumb.alpha = isSelected ? 1 : 0.82;
    }
    if (rowIcon != null) rowIcon.color = 0xFFFFFFFF;

    selectShiftTarget = isSelected ? ROW_SELECT_SHIFT : 0;

    applyRowVisibility();
  }

  /** 每首歌的卡片底色（按 songId 从固定色板里挑一个，保证列表有截图那种彩色变化）。 */
  static final ROW_PALETTE:Array<Int> = [0xE85A8A, 0x7A6CF0, 0x4FA8E8, 0xE8A23C, 0x58C48A, 0xD86AD8];

  static function defaultRowColor():Int
  {
    return 0xB05A88;
  }

  static function rowColorFor(id:String):Int
  {
    if (id == null || id.length == 0) return defaultRowColor();
    var hash:Int = 0;
    for (i in 0...id.length)
      hash = (hash * 31 + id.fastCodeAt(i)) & 0x7FFFFFFF;
    return ROW_PALETTE[hash % ROW_PALETTE.length];
  }

  static function darkenColor(color:Int, factor:Float):Int
  {
    var r:Int = Std.int(((color >> 16) & 0xFF) * factor);
    var g:Int = Std.int(((color >> 8) & 0xFF) * factor);
    var b:Int = Std.int((color & 0xFF) * factor);
    if (r > 255) r = 255;
    if (g > 255) g = 255;
    if (b > 255) b = 255;
    if (r < 0) r = 0;
    if (g < 0) g = 0;
    if (b < 0) b = 0;
    return 0xFF000000 | (r << 16) | (g << 8) | b;
  }

  function sparkleEffect(timer:FlxTimer):Void
  {
    sparkle.setPosition(FlxG.random.float(ranking.x - 20, ranking.x + 3), FlxG.random.float(ranking.y - 29, ranking.y + 4));
    sparkle.animation.play('sparkle', true);
    sparkleTimer = new FlxTimer().start(FlxG.random.float(1.2, 4.5), sparkleEffect);
  }

  function checkWeek():Void
  {
    weekText.offset.set(0, 0);

    if (this.freeplayData?.levelId == null)
    {
      // Make the text invisible for random levels.
      weekText.visible = false;
      return;
    }

    weekText.visible = true;

    var levelId:String = this.freeplayData.levelId;
    var levelIdData:Level = LevelRegistry.instance.fetchEntry(levelId);
    var levelIdClean:String = "";

    if (levelIdData.getCapsuleTitle() != null)
    {
      // If the specified level contains a capsule title field.
      levelIdClean = levelIdData.getCapsuleTitle();
    }
    else
    {
      // Otherwise, use the level id and format it to contain a space between differently capitalized letters and numbers.
      // E.g. "bonusWeek2" -> "bonus Week 2"
      for (i in 0...levelId.length)
      {
        if (i == 0)
        {
          levelIdClean += levelId.charAt(i);
          continue;
        }

        var previousChar:String = levelId.charAt(i - 1);
        var currentChar:String = levelId.charAt(i);

        if (previousChar.toLowerCase() == previousChar && currentChar.toLowerCase() != currentChar) levelIdClean += " ";
        if (Std.parseInt(previousChar) == null && Std.parseInt(currentChar) != null) levelIdClean += " ";
        if (Std.parseInt(previousChar) != null && Std.parseInt(currentChar) == null) levelIdClean += " ";

        levelIdClean += currentChar;
      }
    }

    createWeekTextGraphic(levelIdClean);
    weekText.loadGraphic(FlxG.bitmap.get(levelIdClean));

    var weekTextOffsets:Array<Float> = levelIdData.getCapsuleTitleOffsets();
    weekText.offset.set(weekTextOffsets[0], weekTextOffsets[1]);
  }

  function createWeekTextGraphic(text:String)
  {
    if (FlxG.bitmap.checkCache(text)) return;

    var weekTextBase:FlxText = new FlxText(0, 0, 0, text).setFormat(Paths.UI_FONT_PATH, 20, 0xFF21242E);
    @:privateAccess weekTextBase.regenGraphic();

    FlxG.bitmap.add(weekTextBase.pixels.clone(), false, text);
  }

  /**
   * Checks whether the song is favorited, and/or has a rank, and adjusts the clipping
   * for the scenario when the text could be too long
   */
  public function checkClip():Void
  {
    var clipSize:Int = 290;
    var clipType:Int = 0;

    if (ranking.visible || fakeRanking.visible)
    {
      favIconBlurred.x = this.x + 370;
      favIcon.x = favIconBlurred.x;
      clipType += 1;
    }
    else
    {
      favIconBlurred.x = favIcon.x = this.x + 405;
    }

    if (favIcon.visible) clipType += 1;

    switch (clipType)
    {
      case 2:
        clipSize = 210;
      case 1:
        clipSize = 245;
    }
    songText.clipWidth = clipSize;
  }

  function updateBPM(newBPM:Int):Void
  {
    var shiftX:Float = 191;
    var tempShift:Float = 0;

    if (Math.floor(newBPM / 100) == 1)
    {
      shiftX = 186;
    }

    for (i in 0...bpmNumbers.length)
    {
      bpmNumbers[i].x = this.x + (shiftX + (i * 11));
      switch (i)
      {
        case 0:
          if (newBPM < 100)
          {
            bpmNumbers[i].digit = 0;
          }
          else
          {
            bpmNumbers[i].digit = Math.floor(newBPM / 100) % 10;
          }

        case 1:
          if (newBPM < 10)
          {
            bpmNumbers[i].digit = 0;
          }
          else
          {
            bpmNumbers[i].digit = Math.floor(newBPM / 10) % 10;

            if (Math.floor(newBPM / 10) % 10 == 1) tempShift = -4;
          }
        case 2:
          bpmNumbers[i].digit = newBPM % 10;

          if (Math.floor(newBPM) % 10 == 1) tempShift -= 4;
        default:
          trace('why the fuck is this being called');
      }
      bpmNumbers[i].x += tempShift;
    }
    // diffRatingSprite.loadGraphic(Paths.image('freeplay/diffRatings/diff${ratingPadded}'));
    // diffRatingSprite.visible = false;
  }

  var evilTrail:FlxTrail;

  public var hasTrail:Bool = false;

  function clearUpTrail()
  {
    if (impactThing != null)
    {
      FlxTween.cancelTweensOf(impactThing);
      remove(impactThing);
      impactThing.destroy();
      impactThing = null;
    }
    if (evilTrail != null)
    {
      FlxTween.cancelTweensOf(evilTrail);
      remove(evilTrail);
      evilTrail.destroy();
      evilTrail = null;
    }
  }

  public function fadeAnim(?newRank:ScoringRank):Void
  {
    if (hasTrail) clearUpTrail();
    hasTrail = true;
    impactThing = new FunkinSprite(0, 0);
    // 胶囊已改成程序化底板（没有帧集），直接复用它的 graphic 当"残影"贴图。
    impactThing.loadGraphic(capsule.graphic);
    impactThing.updateHitbox();
    // impactThing.x = capsule.x;
    // impactThing.y = capsule.y;
    // picoFade.stamp(this, 0, 0);
    impactThing.alpha = 0;
    impactThing.zIndex = capsule.zIndex - 3;
    add(impactThing);
    FlxTween.tween(impactThing.scale, {x: 2.5, y: 2.5}, 0.5);
    // FlxTween.tween(impactThing, {alpha: 0}, 0.5);

    evilTrail = new FlxTrail(impactThing, null, 15, 0.03, 0.01, 0.069);
    evilTrail.blend = BlendMode.ADD;
    evilTrail.zIndex = capsule.zIndex - 5;
    FlxTween.tween(evilTrail, {alpha: 0}, 0.6, {
      ease: FlxEase.quadOut,
      onComplete: function(_)
      {
        clearUpTrail();
        hasTrail = false;
      }
    });
    add(evilTrail);

    evilTrail.color = (newRank ?? ranking.rank).getRankingFreeplayColor();
  }

  public function getTrailColor():FlxColor
  {
    return evilTrail.color;
  }

  public function refreshDisplay(updateRank:Bool = true):Void
  {
    if (freeplayData == null)
    {
      songText.text = '随机';
      pixelIcon.visible = false;
      ranking.visible = false;
      favIcon.visible = false;
      favIconBlurred.visible = false;
      newText.visible = false;
    }
    else
    {
      songText.text = freeplayData.fullSongName;
      if (freeplayData.songCharacter != null) pixelIcon.setCharacter(freeplayData.songCharacter);
      if (pixelIcon.char != freeplayData.songCharacter) pixelIcon.visible = false;
      updateBPM(Std.int(freeplayData.songStartingBpm) ?? 0);
      updateDifficultyRating(freeplayData.difficultyRating ?? 0);
      if (updateRank) updateScoringRank(freeplayData.scoringRank);
      newText.visible = freeplayData.isNew;
      favIcon.visible = freeplayData.isFav;
      favIconBlurred.visible = freeplayData.isFav;
      checkClip();
    }

    refreshCard();
    updateSelected();
    hideLegacyMembers();
  }

  /**
   * 刷新卡片外观：封面缩略图 + 作者名。
   *
   * 封面取的是这首歌所属相册的封面图（`AlbumData.albumArtAsset`），按 cover 方式裁成
   * 卡片屏幕的比例。Psych mod 的歌通常没有 `album` 字段，这种情况就把封面藏起来，
   * 卡片保持原来的纯色屏幕，而不是硬塞一张不相干的图。
   */
  function refreshCard():Void
  {
    if (cardCover == null || cardArtist == null) return;

    final source:Null<FreeplaySongData> = freeplayData;

    if (source == null)
    {
      cardCover.visible = false;
      cardArtist.visible = false;

      if (rowName != null) rowName.text = trimToWidth(rowName, '随机曲目', ROW_TEXT_MAX);
      if (rowArtist != null) rowArtist.text = trimToWidth(rowArtist, '从当前列表里随机挑一首', ROW_TEXT_MAX);

      // ⚠ 必须连 `rowHasThumb` 一起清，不能只藏 `rowThumb`：行是**池化复用**的，这一格
      // 上一轮可能是首有封面的歌，紧接着的 `applyRowVisibility()` 会按 `rowHasThumb`
      // 重新算可见性 —— 只写 `.visible = false` 会被它当场覆盖回 true，随机行上就挂着
      // 上一首歌的封面。
      rowHasThumb = false;
      if (rowThumb != null) rowThumb.visible = false;

      // 随机曲目没有角色图标，用 microui 的骰子顶上（否则这一格是空的）。
      // 走 asset key 而不是 `Paths.image()` 拿字符串 —— `rowIcon` 那一层要的是 `FlxGraphic`，
      // `FlxG.bitmap.add()` 会命中 flixel 的图缓存，反复进界面也不会重复解码。
      applyRowIconAsset(ROW_RANDOM_ICON_KEY);

      refreshRowStars(0);

      applyRowVisibility();
      return;
    }

    var artKey:Null<String> = null;
    var artist:String = '';

    try
    {
      final albumId:Null<String> = source.albumId;
      if (albumId != null && albumId.length > 0)
      {
        final album:Null<Album> = AlbumRegistry.instance.fetchEntry(albumId);
        artKey = album?.getAlbumArtAssetKey();
      }

      artist = source.data?.songArtist ?? '';
      // 导入器没读到曲师时会填 `Constants.DEFAULT_ARTIST`（"Unknown"），
      // 那种情况当成「没有」处理，让行卡片显示「未知曲师」而不是一行英文。
      if (artist == Constants.DEFAULT_ARTIST) artist = '';
    }
    catch (e:Dynamic)
    {
      trace('[SongMenuItem] 读取卡片元数据失败 (${source.fullSongName}): $e');
    }

    final cover:Null<FlxGraphic> = artKey == null ? null : CardCoverArt.getCover(artKey, CARD_COVER_WIDTH, CARD_COVER_HEIGHT, CARD_COVER_RADIUS);

    if (cover == null)
    {
      cardCover.visible = false;
    }
    else
    {
      if (cardCover.graphic != cover)
      {
        cardCover.loadGraphic(cover);
        cardCover.x = CARD_COVER_X;
        cardCover.y = CARD_COVER_Y;
      }
      cardCover.visible = cardVisible;
    }

    // 给「by 谁」这种长名字留出底部空档：超宽就逐字裁到装得下为止。
    cardArtist.text = artist;
    if (cardArtist.width > CARD_ARTIST_MAX_WIDTH)
    {
      var trimmed:String = artist;
      while (trimmed.length > 1 && cardArtist.width > CARD_ARTIST_MAX_WIDTH)
      {
        trimmed = trimmed.substr(0, trimmed.length - 1);
        cardArtist.text = trimmed;
      }
    }

    cardArtist.visible = cardVisible && artist.length > 0;

    refreshRow(source, artKey, artist);
  }

  /**
   * 行卡片的内容刷新：歌名、曲师、缩略图 + 角色小图、难度星级。
   *
   * @param artKey 相册封面资源 key，没有专辑时为 `null`。
   */
  function refreshRow(source:FreeplaySongData, artKey:Null<String>, artist:String):Void
  {
    if (rowName == null || rowArtist == null) return;

    final title:String = source.fullSongName;
    rowName.text = trimToWidth(rowName, title, ROW_TEXT_MAX);
    rowArtist.text = trimToWidth(rowArtist, artist.length > 0 ? artist : '未知曲师', ROW_TEXT_MAX);

    final thumbGraphic:Null<FlxGraphic> = artKey == null ? null : CardCoverArt.getCover(artKey, ROW_WIDTH, ROW_HEIGHT, ROW_RADIUS);

    rowHasThumb = thumbGraphic != null;

    if (rowHasThumb)
    {
      if (rowThumb.graphic != thumbGraphic)
      {
        rowThumb.loadGraphic(thumbGraphic);
      }
      rowThumb.visible = rowVisible;
    }
    else
    {
      rowThumb.visible = false;
    }

    // 每首歌的卡片底色按 songId 从色板里取，选中/未选中的明暗在 applyRowSelection 里处理。
    final songAccent:Int = rowColorFor(source.songId);
    if (songAccent != rowAccent)
    {
      rowAccent = songAccent;
      applyRowSelection();
    }

    refreshRowIcon(source.songCharacter, source.modFolder);
    refreshRowStars(source.difficultyRating ?? 0);

    applyRowSelection();
  }

  /**
   * 缩略图方块里的角色小图。
   *
   * **两套素材，按歌曲类型分工**：
   * - Psych 模组的歌（`modFolder != null`，有 `pack.json` 那种）：用对手的 health icon，
   *   即 `images/icons/icon-<名字>.png` —— Psych 自己也是这么画胶囊小图标的。
   * - V-Slice / 原版歌曲：用 `images/freeplay/icons/<名字>pixel.png` + `.xml` 那套精灵图的
   *   待机帧 —— V-Slice 的 freeplay 画的就是这一套，和 health icon 完全是两张图。
   *   取不到时再退回 health icon，最后才没有图标。
   *
   * @param charId    角色 id（`psych:<mod>/<name>` 或裸名字）。
   * @param modFolder 这首歌所属的 Psych mod 目录名；为 `null` 说明这是 V-Slice / 原版歌曲。
   */
  function refreshRowIcon(charId:Null<String>, ?modFolder:Null<String> = null):Void
  {
    if (rowIcon == null) return;

    final isPsychSong:Bool = modFolder != null && modFolder.length > 0;

    var graphic:Null<FlxGraphic> = isPsychSong ? null : CharacterIconArt.getFreeplaySpriteIcon(charId);
    if (graphic == null) graphic = CharacterIconArt.getFrame(charId, modFolder);

    applyRowIconGraphic(graphic);
  }

  /**
   * 用资源 key 装载图标（`FlxG.bitmap` 里有缓存就直接复用）。
   *
   * 取图失败 / 资源缺失时退回「没有图标」而不是抛出去 —— 一行卡片不值得把整个界面拖下水。
   */
  function applyRowIconAsset(key:String):Void
  {
    if (key == null || key.length == 0)
    {
      applyRowIconGraphic(null);
      return;
    }

    var graphic:Null<FlxGraphic> = null;
    try
    {
      graphic = FlxG.bitmap.add(Paths.image(key));
    }
    catch (e:Dynamic)
    {
      trace('[SongMenuItem] 图标加载失败 ($key): $e');
    }

    applyRowIconGraphic(graphic);
  }

  /**
   * 把一张图装进缩略图方块的图标层：按短边缩放、居中、登记缩放基准。
   *
   * 角色小图和「随机」骰子走同一条路 —— 两者的长宽比都不一样（V-Slice 的 300×150 两帧、
   * Psych 的方图、400×400 的骰子），居中算法必须共用，否则总有一边贴不到方块中心。
   *
   * @param frame `null` = 这一行没有图标（隐藏图标层）。
   */
  function applyRowIconGraphic(frame:Null<FlxGraphic>):Void
  {
    if (rowIcon == null) return;

    if (frame == null)
    {
      rowHasIcon = false;
      rowIcon.visible = false;
      return;
    }

    if (rowIcon.graphic != frame)
    {
      rowIcon.loadGraphic(frame);

      // 图标长宽比不一定是 1:1（V-Slice 的 300×150 两帧、Psych 的方图都有），按短边装进方块。
      final scale:Float = ROW_ICON_SIZE / Math.max(rowIcon.frameWidth, rowIcon.frameHeight);
      rowIcon.setGraphicSize(Std.int(rowIcon.frameWidth * scale), Std.int(rowIcon.frameHeight * scale));
      rowIcon.updateHitbox();

      // `updateHitbox()` 写 `offset = -0.5*(width - frameWidth)` 并 `centerOrigin()`，这两个值
      // 本来互相抵消（帧左上角正好等于 x）。但放大要求绕左上角，这里把 origin 归零后抵消关系
      // 就没了：帧左上角变成 `x - offset` = `x + frameWidth*(1-scale)/2`，300px 宽的图标会
      // 往右下偏 128px，直接飞出缩略图方块。origin 归零时 offset 必须一起归零。
      rowIcon.origin.set(0, 0);
      rowIcon.offset.set(0, 0);

      // 放大基准只能在这里记：此刻 scale 是 `setGraphicSize()` 刚写进去的**未放大**绝对值。
      // 放到 if 外面会用「已经乘过 rowZoom」的 scale 当基准，每刷新一次就多乘一次 1.06，
      // 取消选中后图标也回不到原大小（而且会越滚越大）。
      rowLayerBase.set(rowIcon, {sx: rowIcon.scale.x, sy: rowIcon.scale.y});
    }

    // 图标是「按短边居中放进方块」算出来的，局部偏移现算现写；组坐标由 `draw()` 补。
    if (rowIcon.graphic != null)
    {
      final base:Null<{sx:Float, sy:Float}> = rowLayerBase.get(rowIcon);
      final visibleWidth:Float = rowIcon.frameWidth * (base != null ? base.sx : 1);
      final visibleHeight:Float = rowIcon.frameHeight * (base != null ? base.sy : 1);
      rowIcon.x = x + ROW_ICON_X + (ROW_ICON_SIZE - visibleWidth) * 0.5;
      rowIcon.y = y + ROW_ICON_Y + (ROW_ICON_SIZE - visibleHeight) * 0.5;
    }

    if (!rowLayers.contains(rowIcon)) rowLayers.push(rowIcon);
    applyRowZoom();

    rowHasIcon = true;
    rowIcon.visible = rowVisible;
  }

  /**
   * 把文字裁到指定宽度内（`FlxText` 宽度为 0 时 `width` 就是量出来的宽度）。
   */
  static function trimToWidth(txt:FlxText, value:String, maxWidth:Float):String
  {
    txt.text = value;

    var trimmed:String = value;
    while (trimmed.length > 1 && measureText(txt) > maxWidth)
    {
      trimmed = trimmed.substr(0, trimmed.length - 1);
      txt.text = trimmed;
    }

    return trimmed;
  }

  /**
   * 量文字的实际宽度：`FlxText.width` 要等下一次 `regenGraphic()` 才更新，
   * 而 `textField.textWidth` 在赋值后立刻就是新值。
   */
  static function measureText(txt:FlxText):Float
  {
    if (txt == null) return 0;

    final field = txt.textField;
    if (field != null && field.textWidth > 0) return field.textWidth;

    return txt.width;
  }

  function updateDifficultyRating(newRating:Int):Void
  {
    var ratingPadded:String = newRating < 10 ? '0$newRating' : '$newRating';

    for (i in 0...difficultyNumbers.length)
    {
      switch (i)
      {
        case 0:
          if (newRating < 10)
          {
            difficultyNumbers[i].digit = 0;
          }
          else
          {
            difficultyNumbers[i].digit = Math.floor(newRating / 10);
          }
        case 1:
          difficultyNumbers[i].digit = newRating % 10;
        default:
          trace('why the fuck is this being called');
      }
    }
    // diffRatingSprite.loadGraphic(Paths.image('freeplay/diffRatings/diff${ratingPadded}'));
    // diffRatingSprite.visible = false;
  }

  function updateScoringRank(newRank:Null<ScoringRank>):Void
  {
    if (sparkleTimer != null) sparkleTimer.cancel();
    sparkle.visible = false;

    this.ranking.rank = newRank;
    this.blurredRanking.rank = newRank;

    if (newRank == PERFECT_GOLD)
    {
      sparkleTimer = new FlxTimer().start(1, sparkleEffect);
      sparkle.visible = true;
    }
  }

  function set_hsvShader(value:HSVShader):HSVShader
  {
    this.hsvShader = value;
    capsule.shader = hsvShader;
    songText.shader = hsvShader;

    return value;
  }

  function textAppear():Void
  {
    songText.scale.x = 1.7;
    songText.scale.y = 0.2;

    new FlxTimer().start(1 / 24, function(_)
    {
      songText.scale.x = 0.4;
      songText.scale.y = 1.4;
    });

    new FlxTimer().start(2 / 24, function(_)
    {
      songText.scale.x = songText.scale.y = 1;
    });
  }

  /** 卡片是否已经「弹出完成」：封面/作者跟着它一起显隐，而不是自己抢跑。 */
  var cardVisible:Bool = false;

  function setVisibleGrp(value:Bool):Void
  {
    // `refreshCard()` 后面还会按这个值写 `cardCover` / `cardArtist` 的 visible，
    // 所以行卡片模式下必须一开始就是 false —— 否则 `initData()` 晚于 `setVisibleGrp(true)` 跑，
    // 会再把旧卡片封面翻出来。
    cardVisible = value && !ROW_MODE;
    rowVisible = value;

    // 行卡片模式下 `grpHide` 里的东西（`songText` 那张 40px 的旧胶囊大字、`pixelIcon`、
    // 卡片封面 / 描边 / 作者名）**永远不该出现**：它们只是留着的对象，给老接口引用。
    // 原来这里无条件按 `value` 翻开 —— 结果一进 freeplay 每行背后都飘着一层
    // 半透明的旧歌名，就是「行卡片背后还有以前的控件」。
    if (!ROW_MODE)
    {
      for (spr in grpHide.members)
      {
        spr.visible = value;
      }

      // 封面/作者是否真的显示还取决于这首歌有没有相册封面，交给 refreshCard 决定。
      if (cardCover != null) cardCover.visible = value && cardCover.graphic != null;
      if (cardArtist != null) cardArtist.visible = value && cardArtist.text.length > 0;
    }

    applyRowVisibility();

    updateSelected();
    hideLegacyMembers();
  }

  /**
   * `FlxSpriteGroup.visible` 会**下传给每一个 FlxSprite 子对象**
   * （`set_visible` → `transformChildren(visibleTransform, ...)`）。
   *
   * 裁剪 `cullOffscreenCapsules()` 和体检 `ensureVisibleRows()` 只写 `capsule.visible`，
   * 于是 `songText` / `pixelIcon` / 旧胶囊贴片这些「平时压着」的层也跟着翻回可见 ——
   * 滚出屏幕再滚回来的行，背后就会多出一层旧控件。重新可见时把行自己的显隐规则再压一遍。
   */
  override function set_visible(Value:Bool):Bool
  {
    final result:Bool = super.set_visible(Value);

    // 构造期（`super()` 里就会写一次 `visible`）这些层还没建出来，用 `rowBg` 当哨兵。
    if (Value && ROW_MODE && rowBg != null)
    {
      hideLegacyMembers();
      applyRowVisibility();
    }

    return result;
  }

  /** 取消进行中的入场滑入（退场 / 换布局时要先把位置控制权收回来）。 */
  public function cancelEnter():Void
  {
    rowEntering = false;
    rowEnterTime = 0;
  }

  public function initPosition(x:Float, y:Float):Void
  {
    this.x = x;
    this.y = y;
  }

  public function initData(freeplayData:Null<FreeplaySongData>, ?styleData:FreeplayStyle = null, index:Int = null):Void
  {
    this.freeplayData = freeplayData;

    // SongItemGroup 会复用实例；不能把上一首歌的选中/强制高亮状态带到新歌。
    selected = false;
    forceHighlight = false;

    if (index != null) this.index = index;

    // im so mad i have to do this but im pretty sure with the capsules recycling i cant call the new function properly :/
    // if thats possible someone Please change the new function to be something like
    // capsule.frames = Paths.getSparrowAtlas(styleData == null ? 'freeplay/freeplayCapsule/capsule/freeplayCapsule' : styleData.getCapsuleAssetKey()); thank u luv u
    if (styleData != null)
    {
      // 与构造里一致：胶囊走程序化底板，不再加载风格图集（那套贴图只为旧胶囊模式存在，
      // 而行卡片模式会在初始化时隐藏 `capsule`，加载它没有任何可见收益）。
      capsule.loadGraphic(makeRowArt(ROW_WIDTH, ROW_HEIGHT, 0xFFFFFFFF).graphic);
      songText.applyStyle(styleData);
    }

    updateScoringRank(freeplayData?.scoringRank);
    favIcon.animation.curAnim.curFrame = favIcon.animation.curAnim.numFrames - 1;
    favIconBlurred.animation.curAnim.curFrame = favIconBlurred.animation.curAnim.numFrames - 1;

    refreshDisplay();

    checkWeek();
    hideLegacyMembers();
  }

  public function initRandom(?styleData:FreeplayStyle = null):Void
  {
    initPosition(FlxG.width, 0);
    initData(null, styleData, 1);
    y = intendedY(0) + 10;
    targetPos.x = x;
    alpha = 0;
    songText.visible = false;
    favIcon.visible = false;
    favIconBlurred.visible = false;
    ranking.visible = false;
  }

  public function initJumpIn(maxTimer:Float, ?force:Bool):Void
  {
    // 行卡片：不等那套「胶囊跳入」的 0.73 秒，立刻可见并从右侧滑进来。
    visible = true;
    // ★ 必须先恢复整行 alpha：`initRandom()` 把它设成 0，而 `FlxSpriteGroup.alpha` 会下传到
    // 每一层；只写 `capsule.alpha = 1` 救不回别的层，随机行会永久全透明（＝「随机胶囊看不见」）。
    // 复用池里被退场淡出过的行也靠这里复活。
    alpha = 1;
    capsule.alpha = 1;
    setVisibleGrp(true);

    layoutSuspended = false;
    rowEntering = true;
    rowEnterTime = 0;

    final step:Int = Std.int(Math.min(Math.max(index, 0), ROW_ENTER_MAX_STEP));
    rowEnterDelay = step * ROW_ENTER_STAGGER + Math.max(0, maxTimer);

    // 起点先落到右侧（第一帧就到位，免得肉眼看到「闪现」）。
    // 入场推进由 `updateLayout()` 负责；这里只是把延迟内的第一帧也摆到起点。
    x = targetPos.x + ROW_ENTER_SHIFT;
  }

  var grpHide:FlxGroup = new FlxGroup();

  public function forcePosition():Void
  {
    visible = true;
    // 同 `initJumpIn()`：整行 alpha 必须一起恢复，否则复用池里淡出过的行永久全透明。
    alpha = 1;
    capsule.alpha = 1;
    updateSelected();

    layoutSuspended = false;
    rowEntering = false;
    rowEnterTime = 0;

    // 选中位移直接给到位（不要缓动），否则确认进歌那一帧选中的行会往右弹 20px。
    selectShift = selectShiftTarget;
    x = targetPos.x + selectShift + rowArcX;
    y = targetPos.y;
    realX = x;
    realY = y;

    setVisibleGrp(true);
  }

  /**
   * 每帧算出「这一行应该在哪」，写进 {@link realX} / {@link realY}。
   *
   * 与 source-nf `SongRect.calcX()/moveY()` 同构：
   * - 横坐标 = 槽位基准 {@link targetPos}.x + 选中让位 {@link selectShift} + 弧度 {@link rowArcX}；
   *   入场动画期间额外叠一个从右侧滑入的位移（`easeOutCubic`，起步快、末段贴住）。
   * - 纵坐标 = 槽位 {@link targetPos}.y，**不做任何插值**：滚动完全由相机 `scroll.y` 承载，
   *   行自己再插一次就会变成两层滞后（这就是之前「不跟手」的主因）。
   *
   * `elapsed` 只在入场位移里用到；其余全是纯算术。
   */
  function updateLayout(elapsed:Float):Void
  {
    var enterOffset:Float = 0;

    if (rowEntering)
    {
      final progress:Float = (rowEnterTime - rowEnterDelay) / ROW_ENTER_DURATION;
      if (progress >= 1)
      {
        rowEntering = false;
      }
      else
      {
        final eased:Float = progress <= 0 ? 0 : 1 - Math.pow(1 - progress, 3);
        enterOffset = (1 - eased) * ROW_ENTER_SHIFT;
      }
    }

    // SongRect-style: use the exact screen-space y computed by FreeplayState.
    // Do not add another vertical easing layer on top of the scrolling interpolation.
    realX = targetPos.x + selectShift + rowArcX + enterOffset;
    realY = targetPos.y;
    layoutTargetY = targetPos.y;
  }

  /**
   * 纵向位置：**只在列表重排时插值**，滚动时是一步到位的常量。
   *
   * 判断「这是重排还是滚动」的办法很简单：`targetPos.y` 每帧由
   * `FreeplayState.layoutCapsulesForScroll()` 写，滚动时它不变（相机在动），换筛选/搜索/难度时
   * 它整体跳一大截。所以只对「目标变了」的那几帧做指数收敛，收敛到 0.5px 就吸附。
   */
  function relayoutY(target:Float, elapsed:Float):Float
  {
    if (Math.abs(target - layoutTargetY) > 0.5)
    {
      // 目标变了 ⇒ 重排。超过一屏的重排直接落位（本来就是画外，插值没人看得见）。
      layoutTargetY = target;
      if (Math.abs(target - realY) > FlxG.height) return target;
    }

    if (Math.abs(layoutTargetY - realY) < 0.5) return layoutTargetY;

    return MathUtil.smoothLerpPrecision(realY, layoutTargetY, elapsed, ROW_Y_SMOOTH);
  }

  /**
   * 位置在这里才落地（source-nf `SongRect.draw()` 的做法）。
   *
   * 好处是 `update()` 与绘制顺序解耦：同帧内谁先更新都不影响最终画面，
   * 而且省掉「update 写 x → draw 再读 x」的那一跳。
   */
  override function draw():Void
  {
    if (!layoutSuspended)
    {
      this.x = realX;
      this.y = realY;
    }

    // 子对象的坐标是**世界坐标**（`FlxSpriteGroup.preAdd()` 已经把组偏移加进每一层），
    // 组的 x/y 在 `draw()` 里变了、子对象不会跟着走 ⇒ 不补这一步整行会画在旧位置：
    // 左端和详情面板重叠、缩略图和歌名还留在原来那一行 —— 看起来就是「胶囊/行全糊成一片」。
    if (ROW_MODE) syncRowLayerPositions();

    super.draw();
  }

  /**
   * 把行卡片每一层钉回「组坐标 + 层内局部坐标」。
   *
   * 组坐标只有 `draw()` 知道最新值，所以这一步也只能在这里做。只写那些**真的变了**的层，
   * 几十行 × 十几层每帧全写是不必要的开销。
   */
  function syncRowLayerPositions():Void
  {
    placeRowLayer(rowGlow, -ROW_GLOW_SPREAD, -ROW_GLOW_SPREAD);
    placeRowLayer(rowBg, 0, 0);
    placeRowLayer(rowBgSelected, 0, 0);
    placeRowLayer(rowAccentBar, 0, 0);
    placeRowLayer(rowThumbFallback, 0, 0);
    placeRowLayer(rowThumb, 0, 0);
    placeRowLayer(rowName, ROW_TEXT_X, ROW_NAME_Y);
    placeRowLayer(rowArtist, ROW_TEXT_X, ROW_ARTIST_Y);

    // 图标是「按短边居中放进方块」算出来的，局部偏移要现算，不能写死。
    if (rowIcon != null && rowHasIcon)
    {
      final base:Null<{sx:Float, sy:Float}> = rowLayerBase.get(rowIcon);
      final visibleWidth:Float = rowIcon.frameWidth * (base != null ? base.sx : 1);
      final visibleHeight:Float = rowIcon.frameHeight * (base != null ? base.sy : 1);
      placeRowLayer(rowIcon, ROW_ICON_X + (ROW_ICON_SIZE - visibleWidth) * 0.5, ROW_ICON_Y + (ROW_ICON_SIZE - visibleHeight) * 0.5);
    }

    for (i in 0...rowStars.length)
    {
      placeRowLayer(rowStars[i], rowStarStartX + i * ROW_STAR_STEP, ROW_STAR_Y);
      if (i < rowStarsLit.length) placeRowLayer(rowStarsLit[i], rowStarStartX + i * ROW_STAR_STEP, ROW_STAR_Y);
    }

    // 评级徽章：新卡片外观里不显示，仍按旧坐标摆好（万一老逻辑把它翻出来不会错位）。
    final rankX:Float = ROW_VISIBLE_WIDTH - ROW_ARC_MAX - 96 - ROW_RIGHT_INSET;
    for (sp in rowRankSprites)
      placeRowLayer(sp, rankX, 8);
  }

  inline function placeRowLayer(spr:Null<FlxSprite>, localX:Float, localY:Float):Void
  {
    if (spr == null) return;

    final wx:Float = x + localX;
    final wy:Float = y + localY;
    if (Math.abs(spr.x - wx) > 0.01) spr.x = wx;
    if (Math.abs(spr.y - wy) > 0.01) spr.y = wy;
  }

  override function update(elapsed:Float):Void
  {
    if (impactThing != null) impactThing.angle = capsule.angle;

    if (ROW_MODE)
    {
      // 结算新评级时的冲击波底片沿用旧胶囊贴图，行卡片模式不绘制它。
      if (impactThing != null && impactThing.visible) impactThing.visible = false;

      // 选中光晕：目标透明度由 `applyRowSelection()` 给，这里只做平滑过渡。
      if (rowGlow != null)
      {
        final next:Float = MathUtil.smoothLerpPrecision(rowGlowAlpha, rowGlowTarget, elapsed, 0.22);
        rowGlowAlpha = next;
        // 悬停时也给一点点光：整列滚起来时指针扫过的地方会有反馈（source-nf 的 `selectLight`）。
        rowGlow.alpha = Math.max(next, rowHoverAlpha * ROW_HOVER_GLOW);
      }

      // 悬停高亮：只提亮底色，不参与选中判定。
      updateRowHover(elapsed);

      // 选中放大：缓动到目标倍率，只有真的变了才写 scale（几十层 × 几十行，每帧全写没必要）。
      // `smoothLerpPrecision` 是指数收敛，只会无限逼近、永远不精确等于目标：接近目标时直接
      // 吸附并强制写一次，否则取消选中的那一行会永久停在 base*1.000x，看着像「没缩回去」。
      final nextZoom:Float = MathUtil.smoothLerpPrecision(rowZoom, rowZoomTarget, elapsed, 0.25);
      rowZoom = nextZoom;
      final snapped:Bool = Math.abs(rowZoom - rowZoomTarget) < 0.0005;
      if (snapped) rowZoom = rowZoomTarget;
      if (Math.abs(rowZoom - rowZoomApplied) > 0.0005 || (snapped && rowZoomApplied != rowZoom)) applyRowZoom();
    }

    // 位置：与 source-nf 的 `SongRect` 同构 —— 缓动量只算「选中让位」这一个，
    // 其余全是每帧直接算出来的实时量；真正的 `x/y` 落地留给 `draw()`（见 `updateLayout()`）。
    if (rowEntering) rowEnterTime += elapsed;
    if (layoutSuspended)
    {
      // 外部动画（退场补间 / 结算演出 / 抽签飞走）独占位置，这里一格都不许写。
      selectShift = selectShiftTarget;
    }
    else
    {
      selectShift = MathUtil.smoothLerpPrecision(selectShift, selectShiftTarget, elapsed, ROW_SHIFT_SMOOTH);
      updateLayout(elapsed);
    }

    // 边框高光脉冲回落到常亮值。
    if (cardHalo != null)
    {
      final haloBase:Float = (selected || forceHighlight) ? CARD_HALO_IDLE : 0;
      if (cardHalo.alpha > haloBase) cardHalo.alpha = Math.max(haloBase, cardHalo.alpha - elapsed * 1.8);
      else cardHalo.alpha = haloBase;
    }

    if (ROW_MODE)
    {
      // 行卡片的点击区就是整条（只算屏幕内那一段：右边 80px 在屏幕外，点不到）。
      // 读 `realX/realY` 而不是 `x/y`：位置要到 `draw()` 才落地，`update()` 里 `x` 还是上一帧的。
      theActualHitbox.x = realX;
      theActualHitbox.y = realY;
      if (theActualHitbox.width != ROW_VISIBLE_WIDTH) theActualHitbox.width = ROW_VISIBLE_WIDTH;
      if (theActualHitbox.height != ROW_HEIGHT) theActualHitbox.height = ROW_HEIGHT;
    }
    else
    {
      theActualHitbox.x = x + 100;
      theActualHitbox.y = y + 20;
    }

    super.update(elapsed);
  }

  /**
   * Play any animations associated with selecting this song.
   */
  public function confirm():Void
  {
    if (!ROW_MODE)
    {
      if (songText != null)
      {
        textAppear();
        songText.flickerText();
      }
      if (pixelIcon != null && pixelIcon.visible)
      {
        pixelIcon.animation.play('confirm');
      }
    }
  }

  /**
   * 这个槽位的**基准**横坐标（不含选中位移、不含弧度）。
   *
   * 行卡片模式下所有行都贴在右侧同一列，垂直滚动交给相机；横向的「弧度」由
   * {@link arcOffset} 单独算、写进 {@link rowArcX} —— 所以这里返回的是常量。
   */
  public function intendedX(index:Float):Float
  {
    if (ROW_MODE)
    {
      // 右侧一列，右端伸出屏幕外一截（`ROW_RIGHT_BLEED`），仿 source-nf 的 SongRect。
      return rowLeftX();
    }

    // 歌曲列表贴屏幕最左侧（本 fork 布局）。
    return 30 + (60 * (FlxMath.fastSin(index)));
  }

  /**
   * 横向弧度：离选中行越远的行越往右偏（source-nf `SongRect.calcX()` 的 `moveX`）。
   *
   * 原式是「行中心离屏幕中心越远 → 越往右推」，本布局里选中行固定在顶部而不是屏幕正中，
   * 所以这里改用**离选中行的行数**当距离，效果一致（列表像一条向右弯的弧），而且不受
   * 相机 `scroll.y` 影响。
   *
   * 归一化到「半屏高」后夹在 1.0：歌单一长，末尾那些行的 `|offset| * rowStep` 会跑到几千 px，
   * 不夹的话 `pow()` 会把它们推到屏幕外几十米远（数学上没问题，视觉上是鬼影）。
   *
   * @param offset 相对选中行的浮点槽位差（`slot - curSelectedFloat`）。
   * @param rowStep 行距（`intendedY(1) - intendedY(0)`）。
   */
  public static function arcOffset(offset:Float, rowStep:Float):Float
  {
    final half:Float = FlxG.height * 0.5;
    if (half <= 0 || rowStep <= 0) return 0;

    final t:Float = Math.min(1, Math.abs(offset) * rowStep / half);
    // 曲线形状照 source-nf（10^1.8 ≈ 63），但**上限压到 `ROW_ARC_MAX` = 20**：本布局的行尾是
    // 「贴右边」的星级 + 评级徽章，整行右移超过 8px 就开始被屏幕裁掉。右边对齐的那几个控件
    // 已经各自让开了 `ROW_ARC_MAX`（见 `buildRowStars` / `buildRowRank`），所以 20px 是
    // 「看得出来在弯」和「右端内容不出画」的折中。
    return Math.min(ROW_ARC_MAX, Math.pow(t * 10, 1.8));
  }

  public function intendedY(index:Float):Float
  {
    if (ROW_MODE) return ROW_TOP + index * (ROW_HEIGHT + ROW_GAP);

    return (index * ((capsule.height * realScaled) + 10)) + 120;
  }

  function set_selected(value:Bool):Bool
  {
    final wasSelected:Bool = selected;

    selected = value;
    if (wasSelected != selected)
    {
      // 刚被选中时先闪一下光晕（`update()` 里会自己回落到常态值），滚动时能感觉到「选中」。
      if (selected && ROW_MODE) rowGlowAlpha = Math.max(rowGlowAlpha, ROW_GLOW_PEAK);

      // 必须在 `updateSelected()` **之后**：底色 alpha 是它按当前主色写进去的，
      // 先起 tween 会拿到上一首的主色透明度（换角色时能看到一次颜色跳变）。
      updateSelected();
      if (selected && ROW_MODE) playSelectFlash();
    }
    return selected;
  }

  function set_forceHighlight(value:Bool):Bool
  {
    // 每次都无条件 `updateSelected()` 的话，选歌一步就会把整张歌单刷 30 遍
    // （`FreeplayState.changeSelection()` 对每一行都写一次）。值没变就别刷。
    if (forceHighlight == value) return value;

    forceHighlight = value;
    updateSelected();
    return forceHighlight;
  }

  public function updateSelected():Void
  {
    final isSelected:Bool = (this.selected || this.forceHighlight);

    // 行卡片靠整条背景色区分选中，不需要横向让位。
    selectShiftTarget = (isSelected && !ROW_MODE) ? CARD_SELECT_SHIFT : 0;

    grayscaleShader.setAmount(isSelected ? 0 : 0.8);
    songText.alpha = isSelected ? 1 : 0.6;
    songText.blurredText.visible = isSelected ? true : false;
    capsule.offset.x = isSelected ? 0 : -5;
    capsule.color = isSelected ? 0xFFFFFFFF : 0xFFB9C6DA;
    ranking.alpha = isSelected ? 1 : 0.7;
    favIcon.alpha = isSelected ? 1 : 0.6;
    favIconBlurred.alpha = isSelected ? 1 : 0;
    ranking.color = isSelected ? 0xFFFFFFFF : 0xFFAAAAAA;

    // 卡片：选中那张封面亮起来、作者名提亮、边框高光常亮；其余压暗一档。
    if (cardCover != null) cardCover.color = isSelected ? 0xFFFFFFFF : CARD_COVER_DIM;
    if (cardArtist != null) cardArtist.alpha = isSelected ? 1 : 0.55;
    if (cardHalo != null) cardHalo.alpha = isSelected ? CARD_HALO_IDLE : 0;

    if (songText.tooLong) songText.resetText();

    if (selected && songText.tooLong) songText.initMove();

    applyRowSelection();
    hideLegacyMembers();
  }

  /**
   * 每拍调用一次（由 `FreeplayState.beatHit` 转发）：选中的卡片边框闪一下。
   */
  public function beatPulse():Void
  {
    if (!(selected || forceHighlight)) return;

    // 行卡片：光晕跟着节拍闪一下（`update()` 里会自己回落）。
    if (rowGlow != null && rowGlow.visible) rowGlowAlpha = ROW_GLOW_PEAK;

    if (cardHalo == null || !cardHalo.visible) return;

    cardHalo.alpha = CARD_HALO_PEAK;
  }

  public override function kill():Void
  {
    super.kill();

    visible = true;
    capsule.alpha = 1;
    layoutSuspended = false;

    // 回收后可能被下一首歌复用：弧度/悬停都是「上一行」的残值，清掉。
    rowEntering = false;
    rowEnterTime = 0;
    rowArcX = 0;
    rowHoverAlpha = 0;
    rowHoverTarget = 0;
  }
}

class FreeplayRank extends FlxSprite
{
  public var rank(default, set):Null<ScoringRank> = null;

  function set_rank(val:Null<ScoringRank>):Null<ScoringRank>
  {
    rank = val;

    if (rank == null || val == null)
    {
      this.visible = false;
    }
    else
    {
      this.visible = true;

      animation.play(val.getFreeplayRankIconAsset(), true, false);

      centerOffsets(false);

      switch (val)
      {
        case SHIT:
          // offset.x -= 1;
        case GOOD:
          // offset.x -= 1;
          offset.y -= 8;
        case GREAT:
          // offset.x -= 1;
          offset.y -= 8;
        case EXCELLENT:
          // offset.y += 5;
        case PERFECT:
          // offset.y += 5;
        case PERFECT_GOLD:
          // offset.y += 5;
        default:
          centerOffsets(false);
          this.visible = false;
      }
      updateHitbox();
    }

    return rank = val;
  }

  public var baseX:Float = 0;
  public var baseY:Float = 0;

  public function new(x:Float, y:Float)
  {
    super(x, y);

    frames = Paths.getSparrowAtlas('freeplay/rankbadges');

    animation.addByPrefix('PERFECT', 'PERFECT rank0', 24, false);
    animation.addByPrefix('EXCELLENT', 'EXCELLENT rank0', 24, false);
    animation.addByPrefix('GOOD', 'GOOD rank0', 24, false);
    animation.addByPrefix('PERFECTSICK', 'PERFECT rank GOLD', 24, false);
    animation.addByPrefix('GREAT', 'GREAT rank0', 24, false);
    animation.addByPrefix('LOSS', 'LOSS rank0', 24, false);

    blend = BlendMode.ADD;

    this.rank = null;

    // setGraphicSize(Std.int(width * 0.9));
    scale.set(0.9, 0.9);
    updateHitbox();
  }
}

class CapsuleNumber extends FlxSprite
{
  public var digit(default, set):Int = 0;

  function set_digit(val):Int
  {
    animation.play(numToString[val], true, false, 0);

    centerOffsets(false);

    switch (val)
    {
      case 1:
        offset.x -= 4;
      case 3:
        offset.x -= 1;

      case 6:

      case 4:
        // offset.y += 5;
      case 9:
        // offset.y += 5;
      default:
        centerOffsets(false);
    }
    return val;
  }

  public var baseY:Float = 0;
  public var baseX:Float = 0;

  var numToString:Array<String> = ["ZERO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE"];

  public function new(x:Float, y:Float, big:Bool = false, ?initDigit:Int = 0)
  {
    super(x, y);

    if (big)
    {
      frames = Paths.getSparrowAtlas('freeplay/freeplayCapsule/bignumbers');
    }
    else
    {
      frames = Paths.getSparrowAtlas('freeplay/freeplayCapsule/smallnumbers');
    }

    for (i in 0...10)
    {
      var stringNum:String = numToString[i];
      animation.addByPrefix(stringNum, '$stringNum', 24, false);
    }

    this.digit = initDigit;

    animation.play(numToString[initDigit], true);

    setGraphicSize(Std.int(width * 0.9));
    updateHitbox();
  }
}
