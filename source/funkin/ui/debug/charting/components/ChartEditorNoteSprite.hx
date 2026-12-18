package funkin.ui.debug.charting.components;

#if FEATURE_CHART_EDITOR
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFrame;
import funkin.data.animation.AnimationData;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.play.notes.notestyle.NoteStyle;
import funkin.play.notes.NoteDirection;
import haxe.ui.tooltips.ToolTipRegionOptions;
import funkin.util.HaxeUIUtil;
import haxe.ui.tooltips.ToolTipManager;
import funkin.modding.psych.PsychNoteSkins;

/**
 * A sprite that can be used to display a note in a chart.
 * Designed to be used and reused efficiently. Has no gameplay functionality.
 */
@:nullSafety
@:access(funkin.ui.debug.charting.ChartEditorState)
class ChartEditorNoteSprite extends FlxSprite
{
  /**
   * The list of available note skin to validate against.
   */
  public static final NOTE_STYLES:Array<String> = ['funkin', 'pixel'];

  /**
   * The ChartEditorState this note belongs to.
   */
  public var parentState:ChartEditorState;

  /**
   * The note data that this sprite represents.
   * You can set this to null to kill the sprite and flag it for recycling.
   */
  public var noteData(default, set):Null<SongNoteData>;

  /**
   * The name of the note style currently in use.
   */
  @:isVar
  public var noteStyle(get, set):Null<String>;

  public var overrideStepTime(default, set):Null<Float> = null;

  function set_overrideStepTime(value:Null<Float>):Null<Float>
  {
    if (overrideStepTime == value) return overrideStepTime;

    overrideStepTime = value;
    updateNotePosition();
    return overrideStepTime;
  }

  public var overrideData(default, set):Null<Int> = null;

  function set_overrideData(value:Null<Int>):Null<Int>
  {
    if (overrideData == value) return overrideData;

    overrideData = value;
    playNoteAnimation();
    return overrideData;
  }

  public var isGhost:Bool = false;
  public var tooltip:ToolTipRegionOptions;

  /**
   * An indicator if the note is a note kind different than Default ("").
   *
   * 惰性创建：以前它是字段初始化器里 `new FlxText(...)`，也就是**每一个音符精灵都自带一个
   * FlxText**（内部一张 BitmapData 画布 + 字体渲染）。编辑器为了复用会缓存几百上千个音符精灵，
   * 而这些精灵绝大多数从没画过这个星号（`showNoteKindIndicators` 默认关），
   * 内存和绘制开销全是白付的。现在所有精灵共享同一个实例，第一次真的要用时才创建。
   */
  static var kindIndicatorText:Null<FlxText> = null;

  static function getKindIndicator():FlxText
  {
    var indicator:Null<FlxText> = kindIndicatorText;
    if (indicator != null) return indicator;

    indicator = new FlxText(5, 5, 100, '*', 16);
    indicator.setFormat(Paths.UI_FONT_PATH, 24, FlxColor.YELLOW, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    kindIndicatorText = indicator;
    return indicator;
  }

  public function new(parent:ChartEditorState, isGhost:Bool = false)
  {
    super();

    this.parentState = parent;
    this.isGhost = isGhost;
    this.tooltip = HaxeUIUtil.buildTooltip('N/A');

    ensureFrameCollection();

    if (noteFrameCollection == null) throw 'ERROR: Could not initialize note sprite animations.';

    this.frames = noteFrameCollection;

    for (entry in NoteStyleRegistry.instance.listEntryIds())
    {
      addNoteStyleAnimations(fetchNoteStyle(entry));
    }

    // Psych 谱面的自定义箭头（`arrowSkin`）也注册一份动画；没启用时是 no-op。
    registerPsychArrowSkinAnimations();
  }

  /**
   * 建好「所有 NoteStyle 合并成的大帧集合」（幂等）。
   *
   * 抽成静态方法是因为 `ensurePsychArrowSkin()` 也要用到它 —— 如果谱面里的 `arrowSkin`
   * 在第一个音符精灵创建**之前**就登记了，这边得先把集合建出来才谈得上追加。
   */
  static function ensureFrameCollection():Void
  {
    if (noteFrameCollection != null) return;

    var entries:Array<String> = NoteStyleRegistry.instance.listEntryIds();

    buildEmptyFrameCollection();

    for (entry in entries)
    {
      addNoteStyleFrames(fetchNoteStyle(entry));
    }
  }

  /* ==================== Psych 的 arrowSkin ==================== */

  /**
   * Psych 谱面 `arrowSkin` 对应的 `noteStyle` 虚拟 id（已 title-case）。
   *
   * 为什么用「虚拟 noteStyle id」而不是直接换 `frames`：
   * `PsychNoteSkins.applyToNote()` 会把 `target.frames` 整个换掉、并用 Psych 的命名
   * （`purpleScroll` / `arrowLEFT`）注册动画。而编辑器这套是 `tap<方向><样式>` 的合并集合，
   * 换掉之后 `playNoteAnimation()` 找不到 `tapLeftFunkin`，音符会冻在 atlas 的第一帧
   * （一张受体图）—— 整个时间轴看起来全是箭头残影。
   *
   * 所以这里只**追加**：把 arrowSkin 的帧以 `<key>` 前缀并进同一个集合，
   * 再给每个精灵注册 `tap<方向><key>`。原有动画一个都没动，失败也只是不生效。
   */
  static var psychArrowSkinKey:Null<String> = null;

  /** 请求启用的 arrowSkin 路径（`null` = 不启用）。 */
  static var psychArrowSkinPath:Null<String> = null;

  /** 已并入帧集合的路径 → key（同一张图集不重复 push）。 */
  static var psychArrowSkinCache:Map<String, String> = [];

  /** 帧集合里已经并入过的 key —— 同一会话里换歌切回来时不重复追加帧。 */
  static var psychArrowSkinFramesAdded:Map<String, Bool> = [];

  /**
   * 登记本谱面要用的 `arrowSkin`（由 `ChartEditorState` 在打开 Psych 歌 / 改动字段后调用）。
   *
   * @param texturePath 谱面里的 `arrowSkin`（如 `noteSkins/NOTE_assets`）；空 = 用默认皮肤。
   */
  public static function setPsychArrowSkin(texturePath:Null<String>):Void
  {
    final trimmed:String = texturePath == null ? '' : StringTools.trim(texturePath);

    if (trimmed == psychArrowSkinPath) return;

    psychArrowSkinPath = trimmed.length == 0 ? null : trimmed;
    psychArrowSkinKey = null; // 下一次 ensure 时重新解析

    ensurePsychArrowSkin();
  }

  /** 当前生效的 arrowSkin 虚拟 id（`null` = 用默认皮肤）。渲染侧据此决定 `noteStyle`。 */
  public static function getPsychArrowSkinKey():Null<String>
  {
    ensurePsychArrowSkin();
    return psychArrowSkinKey;
  }

  /** arrowSkin 为什么没启用（给上层拼提示用；`null` = 没问题或还没试过）。 */
  static var psychArrowSkinProblem:Null<String> = null;

  public static function getPsychArrowSkinProblem():Null<String>
  {
    ensurePsychArrowSkin();
    return psychArrowSkinProblem;
  }

  /**
   * 解析并并入 arrowSkin 的帧（幂等）。任何一步失败都把 `psychArrowSkinKey` 留成 null，
   * 调用方继续用默认皮肤 —— 绝不让一个坏路径把整个时间轴拖下水。
   */
  public static function ensurePsychArrowSkin():Void
  {
    if (psychArrowSkinKey != null) return;
    if (psychArrowSkinPath == null) return;

    ensureFrameCollection();
    if (noteFrameCollection == null) return;

    final path:String = psychArrowSkinPath;
    psychArrowSkinProblem = null;

    try
    {
      final atlas:Null<FlxAtlasFrames> = PsychNoteSkins.resolveAtlas(path);

      if (atlas == null || atlas.frames.length == 0)
      {
        // `resolveAtlas` 只认 Sparrow（`.xml` + `.png`）。Psych 的 Pixel 风格皮肤是单张 png、
        // 帧名在代码里按行算的，走的是另一条路（`applyToNotePixel`），编辑器不支持。
        psychArrowSkinProblem = '读不到 Sparrow 图集（需要同名的 .xml；Pixel 风格皮肤暂不支持）';
        trace(' WARNING '.warning() + '[ChartEditor] 箭头皮肤 "$path"：$psychArrowSkinProblem');
        return;
      }

      // 四个方向都得有头部帧，否则某个方向的音符会冻在别人的帧上。
      final colors:Array<String> = ['purple', 'blue', 'green', 'red'];

      for (color in colors)
      {
        if (!hasFramePrefixed(atlas, '${color}0'))
        {
          psychArrowSkinProblem = '图集里缺少 "$color" 方向的头部帧（Psych 的命名约定是 ${color}0000）';
          trace(' WARNING '.warning() + '[ChartEditor] 箭头皮肤 "$path"：$psychArrowSkinProblem');
          return;
        }
      }

      final key:String = arrowSkinKeyFor(path);

      if (!psychArrowSkinFramesAdded.exists(key))
      {
        for (frame in atlas.frames)
        {
          final clonedFrame:FlxFrame = frame.copyTo();
          clonedFrame.name = '$key${clonedFrame.name}';
          noteFrameCollection.pushFrame(clonedFrame);
        }

        psychArrowSkinFramesAdded.set(key, true);
      }

      psychArrowSkinCache.set(path, key);
      psychArrowSkinKey = key;
    }
    catch (e:Dynamic)
    {
      psychArrowSkinProblem = '加载失败（$e）';
      trace(' WARNING '.warning() + '[ChartEditor] 箭头皮肤 "$path"：$psychArrowSkinProblem');
      psychArrowSkinKey = null;
    }
  }

  static function hasFramePrefixed(atlas:FlxAtlasFrames, prefix:String):Bool
  {
    for (frame in atlas.frames)
    {
      if (frame.name.startsWith(prefix)) return true;
    }

    return false;
  }

  /**
   * 把图集路径压成一个可以进动画名的 key。
   *
   * `playNoteAnimation()` 会做 `noteStyle.toTitleCase()`，而 `toTitleCase()` 会把
   * 第二个词之后的部分全部小写（`'PsychArrow'` → `'Psycharrow'`）。所以这里**先**做一次
   * 同样的变换，保证「写进 `noteStyle` 的值」和「拼出来的动画名」用的是同一个字符串
   * （`toTitleCase` 对自己处理过的结果幂等）。
   */
  static function arrowSkinKeyFor(path:String):String
  {
    final cached:Null<String> = psychArrowSkinCache.get(path);
    if (cached != null) return cached;

    var hash:Int = 7;

    for (i in 0...path.length)
    {
      // `charCodeAt` 在 Haxe 4.3 是 `Null<Int>`（下标越界时返回 null），先收口再算。
      final code:Int = path.charCodeAt(i) ?? 0;
      // 逐字符滚动取模。不用 `& 0x7FFFFFFF`：hxcpp 的 Int 溢出会绕回负数，
      // 而 `%` 配合下面的取绝对值在所有目标上行为一致。
      hash = (hash * 31 + code) % 1000003;
      if (hash < 0) hash = -hash;
    }

    final key:String = ('PsychArrow' + StringTools.hex(hash % 0x10000, 4)).toTitleCase();
    psychArrowSkinCache.set(path, key);
    return key;
  }

  /** 给**这个实例**注册 arrowSkin 的四个 `tap<方向><key>` 动画（没启用时 no-op）。 */
  function registerPsychArrowSkinAnimations():Void
  {
    final key:Null<String> = psychArrowSkinKey;
    if (key == null) return;

    final colors:Array<String> = ['purple', 'blue', 'green', 'red'];
    final directions:Array<String> = ['Left', 'Down', 'Up', 'Right'];

    for (i in 0...4)
    {
      final animationName:String = 'tap${directions[i]}$key';
      if (this.animation.exists(animationName)) continue;

      this.animation.addByPrefix(animationName, '$key${colors[i]}0', 24, false);
    }
  }

  static var noteFrameCollection:Null<FlxFramesCollection> = null;

  static function fetchNoteStyle(noteStyleId:String):NoteStyle
  {
    var result = NoteStyleRegistry.instance.fetchEntry(noteStyleId);
    if (result != null) return result;
    return NoteStyleRegistry.instance.fetchDefault();
  }

  @:access(funkin.play.notes.notestyle.NoteStyle)
  @:nullSafety(Off)
  static function addNoteStyleFrames(noteStyle:NoteStyle):Void
  {
    var prefix:String = noteStyle.id.toTitleCase();

    var frameCollection:FlxAtlasFrames = Paths.getSparrowAtlas(noteStyle.getNoteAssetPath(), noteStyle.getNoteAssetLibrary());
    if (frameCollection == null)
    {
      trace('Could not retrieve frame collection for ${noteStyle}: ${Paths.image(noteStyle.getNoteAssetPath(), noteStyle.getNoteAssetLibrary())}');
      FlxG.log.error('Could not retrieve frame collection for ${noteStyle}: ${Paths.image(noteStyle.getNoteAssetPath(), noteStyle.getNoteAssetLibrary())}');
      return;
    }
    for (frame in frameCollection.frames)
    {
      // cloning the frame because else
      // we will fuck up the frame data used in game
      var clonedFrame:FlxFrame = frame.copyTo();
      clonedFrame.name = '$prefix${clonedFrame.name}';
      noteFrameCollection.pushFrame(clonedFrame);
    }
  }

  @:access(funkin.play.notes.notestyle.NoteStyle)
  @:nullSafety(Off)
  function addNoteStyleAnimations(noteStyle:NoteStyle):Void
  {
    var prefix:String = noteStyle.id.toTitleCase();
    var suffix:String = noteStyle.id.toTitleCase();

    var leftData:AnimationData = noteStyle.fetchNoteAnimationData(NoteDirection.LEFT);
    this.animation.addByPrefix('tapLeft$suffix', '$prefix${leftData.prefix}', leftData.frameRate, leftData.looped, leftData.flipX, leftData.flipY);

    var downData:AnimationData = noteStyle.fetchNoteAnimationData(NoteDirection.DOWN);
    this.animation.addByPrefix('tapDown$suffix', '$prefix${downData.prefix}', downData.frameRate, downData.looped, downData.flipX, downData.flipY);

    var upData:AnimationData = noteStyle.fetchNoteAnimationData(NoteDirection.UP);
    this.animation.addByPrefix('tapUp$suffix', '$prefix${upData.prefix}', upData.frameRate, upData.looped, upData.flipX, upData.flipY);

    var rightData:AnimationData = noteStyle.fetchNoteAnimationData(NoteDirection.RIGHT);
    this.animation.addByPrefix('tapRight$suffix', '$prefix${rightData.prefix}', rightData.frameRate, rightData.looped, rightData.flipX, rightData.flipY);
  }

  @:nullSafety(Off)
  static function buildEmptyFrameCollection():Void
  {
    noteFrameCollection = new FlxFramesCollection(null, ATLAS, null);
  }

  function set_noteData(value:Null<SongNoteData>):Null<SongNoteData>
  {
    this.noteData = value;

    if (this.noteData == null)
    {
      this.kill();
      updateTooltipPosition();
      return this.noteData;
    }

    this.visible = true;

    // Update the animation to match the note data.
    // Animation is updated first so size is correct before updating position.
    playNoteAnimation();

    // Update the position to match the note data.
    updateNotePosition();
    updateTooltipText();
    return this.noteData;
  }

  public function updateNotePosition(?origin:FlxObject):Void
  {
    if (this.noteData == null) return;

    var cursorColumn:Int = (overrideData != null) ? overrideData : this.noteData.data;

    cursorColumn = ChartEditorState.noteDataToGridColumn(cursorColumn);

    this.x = cursorColumn * ChartEditorState.GRID_SIZE;

    // Notes far in the song will start far down, but the group they belong to will have a high negative offset.
    // noteData.getStepTime() returns a calculated value which accounts for BPM changes
    var stepTime:Float = (overrideStepTime != null) ? overrideStepTime : noteData.getStepTime();
    if (stepTime >= 0)
    {
      this.y = stepTime * ChartEditorState.GRID_SIZE;
    }

    if (origin != null)
    {
      this.x += origin.x;
      this.y += origin.y;
    }

    this.updateTooltipPosition();
  }

  public function updateTooltipText():Void
  {
    if (this.noteData == null) return;
    if (this.isGhost) return;
    this.tooltip.tipData = {text: this.noteData.buildTooltip()};
  }

  public function updateTooltipPosition():Void
  {
    // No tooltip for ghost sprites.
    if (this.isGhost) return;

    if (this.noteData == null || (this.tooltip.tipData?.text ?? "").length == 0)
    {
      // Disable the tooltip. 注销是线性 `remove`，只在真的注册过时做
      // （`updateNotePosition()` 在滚动/播放时每帧都会调到这里）。
      if (tooltipRegistered)
      {
        ToolTipManager.instance.unregisterTooltipRegion(this.tooltip);
        tooltipRegistered = false;
      }
    }
    else
    {
      // Update the position.
      this.tooltip.left = this.x;
      this.tooltip.top = this.y;
      this.tooltip.width = this.width;
      this.tooltip.height = this.height;

      // Enable the tooltip. 已注册就不必每帧重注册（注册内部要先线性查一遍是否已存在）。
      if (!tooltipRegistered)
      {
        ToolTipManager.instance.registerTooltipRegion(this.tooltip);
        tooltipRegistered = true;
      }
    }
  }

  /**
   * 这个精灵的 tooltip 区域当前是否已经注册在 `ToolTipManager` 里。
   * 见 `updateTooltipPosition()`：注册/注销都是线性操作，不能每帧都做。
   */
  var tooltipRegistered:Bool = false;

  override public function draw()
  {
    super.draw();

    if (!parentState.showNoteKindIndicators) return;
    if ((this.noteData?.kind ?? "").length == 0) return; // Do not render the note kind indicator if the note kind is default.

    // 共享实例：每个精灵都只是把这一个 FlxText 挪到自己脚下再画一次。
    var indicator:FlxText = getKindIndicator();
    indicator.x = this.x;
    indicator.y = this.y;
    indicator.draw();
  }

  override public function kill()
  {
    super.kill();

    // Remove the tooltip to prevent recently deleted notes from showing a tooltip.
    if (tooltipRegistered)
    {
      ToolTipManager.instance.unregisterTooltipRegion(this.tooltip);
      tooltipRegistered = false;
    }
  }

  function get_noteStyle():Null<String>
  {
    if (this.noteStyle == null)
    {
      var result = this.parentState.currentSongNoteStyle;
      return result;
    }
    return this.noteStyle;
  }

  function set_noteStyle(value:Null<String>):Null<String>
  {
    this.noteStyle = value;
    this.playNoteAnimation();
    return value;
  }

  @:nullSafety(Off)
  public function playNoteAnimation():Void
  {
    if (this.noteData == null) return;

    // Decide whether to display a note or a sustain.
    var baseAnimationName:String = 'tap';

    // Play the appropriate animation for the type, direction, and skin.
    var dirName:String = overrideData != null ? SongNoteData.buildDirectionName(overrideData) : this.noteData.getDirectionName();
    var noteStyleSuffix:String = this.noteStyle?.toTitleCase() ?? Constants.DEFAULT_NOTE_STYLE.toTitleCase();
    var animationName:String = '${baseAnimationName}${dirName}${this.noteStyle.toTitleCase()}';

    // 池化复用的精灵可能在这个 arrowSkin 登记**之前**就构造好了，手上没有那套动画。
    // 缺就补注册一次（`addByPrefix` 幂等由 `exists` 判断守住）。
    if (!this.animation.exists(animationName)) registerPsychArrowSkinAnimations();

    this.animation.play(animationName);

    // Resize note.

    switch (baseAnimationName)
    {
      case 'tap':
        this.setGraphicSize(ChartEditorState.GRID_SIZE, 0);
        this.updateHitbox();
    }

    var bruhStyle:NoteStyle = fetchNoteStyle(this.noteStyle);
    this.antialiasing = !bruhStyle._data?.assets?.note?.isPixel ?? true;
  }

  /**
   * Return whether this note (or its parent) is currently visible.
   */
  public function isNoteVisible(viewAreaBottom:Float, viewAreaTop:Float):Bool
  {
    // True if the note is above the view area.
    var aboveViewArea = (this.y + this.height < viewAreaTop);

    // True if the note is below the view area.
    var belowViewArea = (this.y > viewAreaBottom);

    return !aboveViewArea && !belowViewArea;
  }

  /**
   * Return whether a note, if placed in the scene, would be visible.
   * This function should be made HYPER EFFICIENT because it's called a lot.
   */
  public static function wouldNoteBeVisible(viewAreaBottom:Float, viewAreaTop:Float, noteData:SongNoteData, ?origin:FlxObject):Bool
  {
    var noteHeight:Float = ChartEditorState.GRID_SIZE;
    var stepTime:Float = inline noteData.getStepTime();
    var notePosY:Float = stepTime * ChartEditorState.GRID_SIZE;
    if (origin != null) notePosY += origin.y;

    // True if the note is above the view area.
    var aboveViewArea = (notePosY + noteHeight < viewAreaTop);

    // True if the note is below the view area.
    var belowViewArea = (notePosY > viewAreaBottom);

    return !aboveViewArea && !belowViewArea;
  }
}
#end
