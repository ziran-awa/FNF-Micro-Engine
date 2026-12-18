package funkin.ui.personalization;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.frames.FlxImageFrame;
import flixel.math.FlxMath;
import flixel.math.FlxRect;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import flixel.util.FlxTimer;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.graphics.FunkinSprite;
import funkin.input.Cursor;
import funkin.modding.PersonalizationAssets;
import funkin.modding.PersonalizationAssets.Pick;
import funkin.Paths;
import funkin.ui.MusicBeatState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.util.Constants;
import openfl.display.BitmapData;
import openfl.geom.Rectangle;

/**
 * 「个性化」界面：从主菜单进入，用模组素材替换菜单外观，**每一项都有预览**。
 *
 * ## 为什么是独立 State 而不是设置页里的一栏
 *
 * 这一页要画四块预览（背景、暂停曲波形、BF、GF 立绘），而设置页是 `FlatUIState`：`ScreenImpl`
 * 会把 root 的相机换成 state 里第一个成员的相机，混进 FlxSprite 会连带把 UI 一起挪走；
 * 它也没有裁剪能力，大图预览会直接画到面板外面。所以干脆做成 `MusicBeatState`，
 * 全程 flixel，坐标全部按 `vw/vh` 推出来，和 `CustomControlsState` 同一套写法。
 *
 * ## 布局
 *
 * ```
 * ┌───────────────────────────────────────────────────────────┐
 * │                      个性化                                │  标题
 * ├──────────────┬────────────────────────────────────────────┤
 * │ 主菜单背景 ›  │  ┌──────────────────────────────────────┐  │
 * │ 暂停音乐   ›  │  │                                      │  │  预览：按 16:9
 * │ BF 贴图    ›  │  │           （预览）                    │  │  「铺满裁切」显示，
 * │ GF 贴图    ›  │  │                                      │  │  和主菜单一致
 * │              │  └──────────────────────────────────────┘  │
 * │              │  当前：原版背景                             │
 * │              │  [ ‹ ]  2 / 7  [ › ]                       │
 * │              │  原版 / 素材说明                            │
 * ├──────────────┴────────────────────────────────────────────┤
 * │ [恢复全部默认]                              [返回主菜单]  │
 * └───────────────────────────────────────────────────────────┘
 * ```
 *
 * 每一项的候选列表第 0 个永远是「默认」（原版 / 跟随谱面 / 不替换），存进存档的是空串 ——
 * 所以没配过的玩家和旧存档行为完全不变。
 */
class PersonalizationState extends MusicBeatState
{
  // ---- 尺寸 ----
  static inline final PAD:Float = 28;
  static inline final TITLE_H:Float = 64;
  static inline final SIDEBAR_W:Float = 300;
  static inline final NAV_H:Float = 56;
  static inline final FOOTER_H:Float = 72;
  static inline final TOOL_H:Float = 48;

  // ---- 配色（与 CustomControlsState 同一套，保持一致） ----
  static inline final COLOR_BG:FlxColor = 0xFF15151C;
  static inline final COLOR_PANEL:FlxColor = 0xFF1F1F29;
  static inline final COLOR_NAV:FlxColor = 0xFF2B2B36;
  static inline final COLOR_ACCENT:FlxColor = 0xFF6F5CE0;
  static inline final COLOR_TOOL:FlxColor = 0xFF2B2B36;
  static inline final COLOR_TEXT:FlxColor = 0xFFF2F2F7;
  static inline final COLOR_TEXT_DIM:FlxColor = 0xFFA8A8B8;

  // ---- 分类（顺序就是列表顺序） ----
  static inline final SLOT_MENU_BG:Int = 0;
  static inline final SLOT_PAUSE_MUSIC:Int = 1;
  static inline final SLOT_BOYFRIEND:Int = 2;
  static inline final SLOT_GIRLFRIEND:Int = 3;
  static inline final SLOT_TITLE_LOGO:Int = 4;
  static inline final SLOT_TITLE_GF:Int = 5;
  static inline final SLOT_COUNT:Int = 6;

  /// 标题页 logo 的图集动画前缀（原版 `logoBumpin.xml` 里的帧名是 `logo bumpin0000`）。
  static inline final LOGO_PREFIX:String = 'logo bumpin';

  /// 标题页 GF 的图集动画前缀（原版 `gfDanceTitle.xml` 里的帧名是 `gfDance0000`）。
  static inline final GF_PREFIX:String = 'gfDance';

  /// 实际逻辑分辨率。安卓上 `FullScreenScaleMode` 会改宽高，每次进来都重读。
  var vw:Float = 1280;
  var vh:Float = 720;

  /// 当前选中的分类（`SLOT_*`）与该项候选列表里的下标（0 = 默认）。
  var slot:Int = SLOT_MENU_BG;
  var cursorIndex:Int = 0;

  // ---- 显示对象 ----
  /// 背景板、标题这类不随换页销毁的元素。
  var backdropSprites:Array<FlxSprite> = [];
  /// 换页时整体重建的部分（侧栏、预览、底部按钮）。
  var uiSprites:Array<FlxSprite> = [];
  /// 可点击区域：只存数据 + 回调，跟绘制解耦，重画不影响正在派发的事件。
  var taps:Array<TapTarget> = [];

  var preview:Null<FlxSprite> = null;
  /// 预览框的压暗底。跨 `rebuild()` 复用，见 `drawPreviewDim()`。
  var previewDim:Null<FlxSprite> = null;
  var previewLabel:Null<FlxText> = null;
  var previewDesc:Null<FlxText> = null;
  var counter:Null<FlxText> = null;
  var hint:Null<FlxText> = null;

  /**
   * 图集预览（标题 logo / 标题 GF）专用的 sprite。
   *
   * 不能复用 {@link preview}：那个的 `frames` 是 `FlxImageFrame`（单帧位图），而这里要挂
   * `FlxAtlasFrames` 并播动画。`FlxSprite.frames` 一换就丢动画，两者混用必然互相踩。
   */
  var atlasPreview:Null<FlxSprite> = null;

  /// `atlasPreview` 播的动画名，`update()` 里按节拍切左右两段用。
  var atlasAnimLeft:String = 'left';

  var atlasAnimRight:String = 'right';

  /// 图集预览的踩点计时器（秒）与左右相位。
  var atlasPreviewElapsed:Float = 0;
  var atlasPreviewFlip:Bool = false;

  // ---- 预览音频（暂停曲试听） ----
  var previewSound:Null<FunkinSound> = null;
  /// 上次试听的 key，用来判断「换了一首才重播」。
  var previewSoundKey:String = '';

  // ---- 状态 ----
  var stateAlive:Bool = true;
  var resetArmed:Bool = false;
  var flashTimer:Null<FlxTimer> = null;

  /** 候选列表缓存：每项只在换分类时才取，避免每帧扫盘。 */
  var slotPicks:Array<Pick> = [];

  public function new()
  {
    super();
  }

  // ========================================================================
  // 生命周期
  // ========================================================================

  override function create():Void
  {
    super.create();

    vw = FlxG.width > 0 ? FlxG.width : 1280;
    vh = FlxG.height > 0 ? FlxG.height : 720;

    // 整个构建包在 try 里：宁可画一行错误信息，也别在 create() 里抛出去 ——
    // 那会表现成「点了没反应 + 整局卡住」，最难查。
    try
    {
      Cursor.show();

      // `MusicBeatState` 的左下水印 zIndex 100000，永远画在最上面，会压住底部按钮。
      if (leftWatermarkText != null) leftWatermarkText.visible = false;
      if (rightWatermarkText != null) rightWatermarkText.visible = false;

      buildBackdrop();
      rebuild();

      FlxG.signals.gameResized.add(onGameResized);
    }
    catch (e:Dynamic)
    {
      trace('[PersonalizationState] 构建失败: ' + Std.string(e));
      showFatal(Std.string(e));
    }
  }

  override function destroy():Void
  {
    stateAlive = false;

    FlxG.signals.gameResized.remove(onGameResized);
    stopPreviewSound();

    if (flashTimer != null)
    {
      flashTimer.cancel();
      flashTimer = null;
    }

    super.destroy();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 图集预览的踩点摆动：跟 TitleState 一样按 8 分音符切左右两段（没有 Conductor 在这里跑，
    // 用累计时间自己数 —— 这一页没有 BPM，60/120 的固定节奏足够了）。
    tickAtlasPreview(elapsed);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      exitToMainMenu();
      return;
    }

    // ---- 键盘：上下换分类，左右换候选，回车选当前 ----
    if (FlxG.keys.justPressed.UP) selectRelativeSlot(-1);
    else if (FlxG.keys.justPressed.DOWN) selectRelativeSlot(1);
    else if (FlxG.keys.justPressed.LEFT) selectRelativePick(-1);
    else if (FlxG.keys.justPressed.RIGHT) selectRelativePick(1);
    else if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.SPACE) applyCurrentPick();

    // ---- 指针：手机上 `FunkinButton` 走的是 `FlxG.touches`，桌面才是 `FlxG.mouse`。
    //      坐标必须用 `viewX/viewY`：`x/y` 是相机内坐标，相机有缩放/偏移时和绘制坐标对不上。 ----
    var pointerX:Float = FlxG.mouse.viewX;
    var pointerY:Float = FlxG.mouse.viewY;
    var justPressed:Bool = FlxG.mouse.justPressed;

    if (FlxG.touches.list.length > 0)
    {
      final touch:flixel.input.touch.FlxTouch = FlxG.touches.list[0];
      pointerX = touch.viewX;
      pointerY = touch.viewY;
      justPressed = touch.justPressed;
    }

    if (!justPressed) return;

    for (tap in taps)
    {
      if (tap.contains(pointerX, pointerY))
      {
        tap.action();
        return;
      }
    }
  }

  /**
   * 预览里 GF 的左右摆动。
   *
   * 只在「标题 GF」这一类、且当前图集确实切成了两段时切帧；其余情况 `atlasAnimLeft` 和
   * `atlasAnimRight` 是同一个名字，来回 `play()` 同一段不会打断播放进度。
   *
   * 用 0.25 秒（≈120 BPM 的 8 分音符）自己数拍，因为这一页不在曲子里，`Conductor` 没有
   * 有效的 BPM（`TitleState` 是继承了菜单音乐的 conductor，这里没有）。
   */
  function tickAtlasPreview(elapsed:Float):Void
  {
    if (atlasPreview == null || !atlasPreview.visible) return;
    if (atlasPreview.animation == null || atlasPreview.animation.curAnim == null) return;
    if (atlasAnimLeft == atlasAnimRight) return;

    atlasPreviewElapsed += elapsed;
    if (atlasPreviewElapsed < 0.25) return;

    atlasPreviewElapsed = 0;
    atlasPreviewFlip = !atlasPreviewFlip;
    atlasPreview.animation.play(atlasPreviewFlip ? atlasAnimRight : atlasAnimLeft);
  }

  // ========================================================================
  // 构建
  // ========================================================================

  function buildBackdrop():Void
  {
    final background:FlxSprite = new FlxSprite(0, 0).makeGraphic(Std.int(vw), Std.int(vh), COLOR_BG);
    background.scrollFactor.set();
    add(background);
    backdropSprites.push(background);

    final title:FlxText = new FlxText(PAD, 18, vw - PAD * 2, L10n.t('personal.ui_个性化_45b21b'), 30);
    title.setFormat(Paths.uiFont(), 30, COLOR_TEXT, FlxTextAlign.LEFT);
    title.scrollFactor.set();
    add(title);
    backdropSprites.push(title);

    hint = new FlxText(PAD, 54, vw - PAD * 2, '', 15);
    hint.setFormat(Paths.uiFont(), 15, COLOR_TEXT_DIM, FlxTextAlign.LEFT);
    hint.scrollFactor.set();
    add(hint);
    backdropSprites.push(hint);
  }

  function onGameResized(_width:Int, _height:Int):Void
  {
    vw = FlxG.width > 0 ? FlxG.width : vw;
    vh = FlxG.height > 0 ? FlxG.height : vh;

    clearBackdrop();
    buildBackdrop();
    rebuild();
  }

  /**
   * 整页重建。分类切换、候选变化、窗口尺寸变化都走这里 —— 一次性清掉重画，
   * 比逐个改控件状态可靠得多（预览图尺寸、说明行行数、计数器文字都会变）。
   */
  function rebuild():Void
  {
    computeLayout();

    clearUi();

    slotPicks = picksFor(slot);
    cursorIndex = Std.int(FlxMath.bound(cursorIndex, 0, slotPicks.length));

    buildSidebar();
    buildPreview();
    buildFooter();
    refreshHint();
    previewSoundKey = '';
    playPreviewSound();
  }

  /// 当前布局（每次 `rebuild()` 前重算，见 {@link computeLayout}）。
  var sidebarW:Float = SIDEBAR_W;
  var boxLeft:Float = 0;
  var boxTop:Float = 0;
  var boxWidth:Float = 0;
  var boxHeight:Float = 0;

  /**
   * 算出这一次的布局：侧栏宽度、预览框的左上角与尺寸。
   *
   * 以前预览框的左边界写死成 `PAD + SIDEBAR_W + 24`、宽度再 `Math.max(320, ...)` 兜底，
   * 于是窄屏（手机竖屏、`FullScreenScaleMode` 压过的分辨率）上侧栏 300 + 预览 320 直接
   * 超出屏宽 —— 表现就是「预览框偏到屏幕外 / 裁出来的图只有半张」。现在两边都按可用宽度
   * 让：先给侧栏 30%（上限 300、下限 170），剩下的全给预览；实在挤不下再压侧栏，
   * 保证 `boxLeft + boxWidth` 永远落在 `vw - PAD` 里面。
   */
  function computeLayout():Void
  {
    final gap:Float = vw < 900 ? 14 : 24;

    sidebarW = FlxMath.bound(vw * 0.30, 170, SIDEBAR_W);

    boxLeft = PAD + sidebarW + gap;
    boxWidth = vw - boxLeft - PAD;

    // 预览区至少要 200 才看得清构图，不够就把侧栏再压一档。
    if (boxWidth < 200)
    {
      sidebarW = Math.max(120, vw - PAD * 2 - gap - 200);
      boxLeft = PAD + sidebarW + gap;
      boxWidth = Math.max(200, vw - boxLeft - PAD);
    }

    boxTop = TITLE_H + 8;

    // 先按可用高度卡住，再按 16:9 反算宽度：主菜单背景就是 16:9，预览框保持同一比例，
    // 玩家看到的构图才等于进游戏后看到的（否则会多裁掉上下/左右一条）。
    final maxHeight:Float = Math.max(120, vh - boxTop - FOOTER_H - 96);
    boxHeight = Math.min(boxWidth * 9 / 16, maxHeight);
    boxWidth = Math.min(boxWidth, boxHeight * 16 / 9);

    // 宽度被压窄后，预览框在剩余区域里水平居中，不要贴着侧栏。
    final availLeft:Float = PAD + sidebarW + gap;
    final availWidth:Float = Math.max(boxWidth, vw - availLeft - PAD);
    boxLeft = availLeft + (availWidth - boxWidth) * 0.5;
  }

  /** 侧栏：六个分类，选中项高亮。 */
  function buildSidebar():Void
  {
    final top:Float = TITLE_H + 8;
    final bottom:Float = vh - FOOTER_H - 4;

    // 6 项在 720p 上按 NAV_H=56 排会正好顶到底部按钮，所以行高按可用高度自适应，
    // 但不超过 NAV_H（项少的时候别拉成一堵墙）。
    final available:Float = Math.max(SLOT_COUNT * 36, bottom - top);
    final rowHeight:Float = Math.min(NAV_H, available / SLOT_COUNT);
    final blockHeight:Float = Math.max(28, rowHeight - 8);

    for (index in 0...SLOT_COUNT)
    {
      final y:Float = top + index * rowHeight;
      final selected:Bool = (index == slot);

      final block:FlxSprite = new FlxSprite(PAD, y).makeGraphic(Std.int(sidebarW), Std.int(blockHeight),
        selected ? COLOR_ACCENT : COLOR_NAV);
      block.scrollFactor.set();
      add(block);
      uiSprites.push(block);

      final labelSize:Int = Std.int(FlxMath.bound(rowHeight * 0.36, 15, 21));
      final labelY:Float = y + (blockHeight - labelSize * 1.3) * 0.5;

      final label:FlxText = new FlxText(PAD + 22, labelY, sidebarW - 44, slotTitle(index), labelSize);
      label.setFormat(Paths.uiFont(), labelSize, COLOR_TEXT, FlxTextAlign.LEFT);
      label.scrollFactor.set();
      add(label);
      uiSprites.push(label);

      // 右侧显示这一项当前选的是不是「默认」：非默认时点一个小圆当标记，一眼能看出改过什么。
      if (currentValue(index).length > 0)
      {
        final dot:FlxSprite = new FlxSprite(PAD + sidebarW - 28, y + (blockHeight - 10) * 0.5).makeGraphic(10, 10, COLOR_TEXT);
        dot.scrollFactor.set();
        add(dot);
        uiSprites.push(dot);
      }

      final navIndex:Int = index;
      taps.push(new TapTarget(PAD, y, Std.int(sidebarW), Std.int(blockHeight), () ->
      {
        if (slot == navIndex) return;
        slot = navIndex;
        cursorIndex = 0;
        resetArmed = false;
        rebuild();
      }));
    }
  }

  /**
   * 右侧预览区。
   *
   * 预览框按 16:9 铺满剩余宽度，里面的图**按「铺满裁切」画**（和主菜单 `coverScreen()`
   * 同一逻辑）：玩家在这里看到构图，进主菜单就是这张，不会因为比例不同被拉伸。
   *
   * 框的位置与尺寸统一取 {@link computeLayout} 算出来的 `boxLeft/boxTop/boxWidth/boxHeight`，
   * 底板、图片、图集、说明文字全部按同一组值排 —— 之前是各自拿 `width` 现算，
   * 一旦某个分支换了算法就会「框在这、图在那」。
   */
  function buildPreview():Void
  {
    final left:Float = boxLeft;
    final width:Float = boxWidth;
    final top:Float = boxTop;
    final boxH:Float = boxHeight;

    final frame:FlxSprite = new FlxSprite(left, top).makeGraphic(Std.int(width), Std.int(boxH), COLOR_PANEL);
    frame.scrollFactor.set();
    add(frame);
    uiSprites.push(frame);

    // 底板、图片、图集三者靠**插入顺序**叠放（这个 flixel 版本没有 zIndex），
    // 所以 dim 必须在这里就建好，不能等到 `drawPreview()` 里现建 —— 那样会盖住图片。
    drawPreviewDim(left, top, width, boxH);

    preview = new FlxSprite(left, top);
    preview.scrollFactor.set();
    add(preview);
    uiSprites.push(preview);

    atlasPreview = new FlxSprite(left, top);
    atlasPreview.scrollFactor.set();
    atlasPreview.visible = false;
    add(atlasPreview);
    uiSprites.push(atlasPreview);

    // 说明文字与「‹ ›」并排：窄屏时文字区不能小于 120，否则歌名一个字都放不下，
    // 此时把翻页箭头整体缩一排（这里只缩宽度，按钮本身按宽度画）。
    final arrowsW:Float = width < 420 ? TOOL_H * 1.4 : TOOL_H * 2 + 12;
    final contentWidth:Float = Math.max(120, width - arrowsW - 24);
    final textY:Float = top + boxH + 14;

    previewLabel = new FlxText(left, textY, contentWidth, '', 22);
    previewLabel.setFormat(Paths.uiFont(), 22, COLOR_TEXT, FlxTextAlign.LEFT);
    previewLabel.scrollFactor.set();
    add(previewLabel);
    uiSprites.push(previewLabel);

    counter = new FlxText(left, textY + 32, contentWidth, '', 16);
    counter.setFormat(Paths.uiFont(), 16, COLOR_TEXT_DIM, FlxTextAlign.LEFT);
    counter.scrollFactor.set();
    add(counter);
    uiSprites.push(counter);

    previewDesc = new FlxText(left, textY + 56, contentWidth, '', 15);
    previewDesc.setFormat(Paths.uiFont(), 15, COLOR_TEXT_DIM, FlxTextAlign.LEFT);
    previewDesc.scrollFactor.set();
    add(previewDesc);
    uiSprites.push(previewDesc);

    buildArrows(left + contentWidth + 16, textY, arrowsW);

    drawPreview(left, top, width, boxH);
    refreshPreviewText();
  }

  /** 预览下方的「‹ ›」：换一项候选。两个按钮并排放在文字右侧。 */
  function buildArrows(left:Float, y:Float, totalWidth:Float):Void
  {
    final gap:Float = 12;
    final size:Float = (totalWidth - gap) * 0.5;

    final prev:FlxSprite = new FlxSprite(left, y).makeGraphic(Std.int(size), Std.int(size), COLOR_TOOL);
    prev.scrollFactor.set();
    add(prev);
    uiSprites.push(prev);

    final prevLabel:FlxText = new FlxText(prev.x, y + (size - 30) * 0.5, size, '‹', 26);
    prevLabel.setFormat(Paths.uiFont(), 26, COLOR_TEXT, FlxTextAlign.CENTER);
    prevLabel.scrollFactor.set();
    add(prevLabel);
    uiSprites.push(prevLabel);

    taps.push(new TapTarget(prev.x, y, Std.int(size), Std.int(size), () -> selectRelativePick(-1)));

    final next:FlxSprite = new FlxSprite(left + size + gap, y).makeGraphic(Std.int(size), Std.int(size), COLOR_TOOL);
    next.scrollFactor.set();
    add(next);
    uiSprites.push(next);

    final nextLabel:FlxText = new FlxText(next.x, y + (size - 30) * 0.5, size, '›', 26);
    nextLabel.setFormat(Paths.uiFont(), 26, COLOR_TEXT, FlxTextAlign.CENTER);
    nextLabel.scrollFactor.set();
    add(nextLabel);
    uiSprites.push(nextLabel);

    taps.push(new TapTarget(next.x, y, Std.int(size), Std.int(size), () -> selectRelativePick(1)));
  }

  /** 底部：左边恢复全部默认，右边返回主菜单。 */
  function buildFooter():Void
  {
    final y:Float = vh - FOOTER_H + 12;

    // 主操作放在预览下方（右下角），和「返回」分开，避免误点。
    final pickX:Float = vw - PAD - 200 - 216;
    addButton(pickX, y, 200, TOOL_H, L10n.t('personal.ui_选这个_684214'), true, applyCurrentPick);

    addButton(PAD, y, 200, TOOL_H, resetArmed ? L10n.t('personal.ui_再点一次确认_210bde') : L10n.t('personal.ui_恢复全部默认_cdcbaa'), resetArmed, onResetPressed);
    addButton(vw - PAD - 200, y, 200, TOOL_H, L10n.t('personal.ui_返回主菜单_5fd6a5'), false, exitToMainMenu);
  }

  function addButton(x:Float, y:Float, width:Float, height:Float, text:String, accent:Bool, action:Void->Void):Void
  {
    final background:FlxSprite = new FlxSprite(Math.round(x), Math.round(y)).makeGraphic(Std.int(width), Std.int(height),
      accent ? COLOR_ACCENT : COLOR_TOOL);
    background.scrollFactor.set();
    add(background);
    uiSprites.push(background);

    final label:FlxText = new FlxText(Math.round(x), Math.round(y + (height - 25) * 0.5), width, text, 19);
    label.setFormat(Paths.uiFont(), 19, COLOR_TEXT, FlxTextAlign.CENTER);
    label.scrollFactor.set();
    add(label);
    uiSprites.push(label);

    taps.push(new TapTarget(Math.round(x), Math.round(y), Std.int(width), Std.int(height), action));
  }

  // ========================================================================
  // 预览绘制
  // ========================================================================

  /**
   * 预览框的压暗底。
   *
   * 每个分类只建一次并复用：以前是每次 `drawPreview()` 都 `makeGraphic` + `add()` 一块新的，
   * 而 `drawPreview()` 每换一次候选就会跑一次，`uiSprites` 里于是堆一摞一样的黑块，
   * 一直堆到下次 `rebuild()` 才清 —— 连续翻几页就能明显看出画面变暗、内存上涨。
   *
   * ⚠ 不要靠 `zIndex` 调层级：这个 flixel 版本的 `FlxState`/`FlxTypedGroup` **没有 zIndex**，
   * 绘制顺序就是插入顺序。所以 `buildPreview()` 会先建好这块底板，再建 {@link preview}。
   */
  function drawPreviewDim(x:Float, y:Float, width:Float, height:Float):Void
  {
    if (previewDim == null)
    {
      previewDim = new FlxSprite().makeGraphic(1, 1, COLOR_BG);
      previewDim.scrollFactor.set();
      add(previewDim);
      uiSprites.push(previewDim);
    }

    // `makeGraphic` 的尺寸是方块，内容没变时 FlxSprite 会直接复用，所以这里只在尺寸变化时重画。
    final w:Int = Std.int(width);
    final h:Int = Std.int(height);
    if (previewDim.frameWidth != w || previewDim.frameHeight != h)
    {
      previewDim.makeGraphic(w, h, COLOR_BG);
      previewDim.scrollFactor.set();
    }

    previewDim.setPosition(x, y);
    previewDim.visible = true;
    previewDim.revive();
  }

  function drawPreview(x:Float, y:Float, width:Float, height:Float):Void
  {
    if (preview == null) return;

    preview.kill();
    preview.visible = false;

    switch (slot)
    {
      // 预览背景：先把框整体压暗，再贴图 —— 原版 menuBG 是亮色，不压暗的话
      // 上面那行「默认：原版背景」会被亮底吃掉。
      case SLOT_MENU_BG:
        drawPreviewDim(x, y, width, height);

        final id:Null<String> = (cursorIndex == 0) ? null : slotPicks[cursorIndex - 1].id;
        final bitmap:Null<BitmapData> = (id == null) ? PersonalizationAssets.loadBaseMenuBackground() : PersonalizationAssets.loadImage(id);
        if (bitmap != null) showCovered(bitmap, x, y, width, height);

      case SLOT_PAUSE_MUSIC:
        // 「默认」画原版 breakfast 的波形占位，选中的画那一首的。
        drawWaveform((cursorIndex == 0) ? 'breakfast/breakfast' : slotPicks[cursorIndex - 1].id, x, y, width, height);

      case SLOT_BOYFRIEND, SLOT_GIRLFRIEND:
        // 「默认」= 跟随谱面，没有确定的人可画 —— 但空框看着像「预览坏了」，所以画原版的
        // BF / GF 当占位，玩家至少能看出这一栏是用来看角色立绘的。
        final id:String = (cursorIndex == 0)
          ? ((slot == SLOT_BOYFRIEND) ? Constants.DEFAULT_CHARACTER : 'gf')
          : slotPicks[cursorIndex - 1].id;
        drawCharacterPreview(id, x, y, width, height);

      case SLOT_TITLE_LOGO:
        drawAtlasPreview(atlasIdForCurrent(), LOGO_PREFIX, x, y, width, height, false);

      case SLOT_TITLE_GF:
        drawAtlasPreview(atlasIdForCurrent(), GF_PREFIX, x, y, width, height, true);

      default:
    }
  }

  /**
   * 当前选中的图集 id；`null` 表示「默认」—— 用原版图集预览，玩家照样能看到原版长什么样。
   *
   * 原版走 `Paths.getSparrowAtlas()`（资源 key，指向游戏包自己的 `assets/preload/images/`），
   * 模组走 {@link PersonalizationAssets.loadAtlas}（文件路径，绕开合并池）。两条路分开，
   * 是为了让「默认」永远显示真正的原版，即使某个模组也覆盖了同名图集。
   */
  function atlasIdForCurrent():Null<String>
  {
    if (cursorIndex == 0 || slotPicks.length == 0) return null;
    return slotPicks[cursorIndex - 1].id;
  }

  /**
   * 标题页图集预览：logo 播单段循环，GF 按两段左右切换（和 `TitleState` 一致）。
   *
   * 缩放用 `setGraphicSize()`：图集的帧本身尺寸不一（logo 会一抖一抖地放大），而
   * `setGraphicSize` 只按「首帧」算倍率，后续换帧不会跟着抖 —— 正是我们要的效果。
   *
   * @param splitDance `true` 时把帧按中点切成左右两段，模拟 GF 的踩点摆动。
   */
  function drawAtlasPreview(id:Null<String>, basePrefix:String, x:Float, y:Float, width:Float, height:Float, splitDance:Bool):Void
  {
    if (atlasPreview == null) return;

    atlasPreview.kill();
    atlasPreview.visible = false;

    final frames:Null<FlxAtlasFrames> = (id == null) ? baseAtlasFor(splitDance) : PersonalizationAssets.loadAtlas(id);
    if (frames == null) return;

    try
    {
      // 预览区压暗：原版 logo 是亮色描边图，不压暗在浅色面板上看不清。
      // 先加它、后加图集，图集自然盖在上面，不用手动调索引。
      drawPreviewDim(x, y, width, height);

      // 模组改了帧名前缀的话退回「首帧名去掉尾数字」得到的前缀，否则 addByPrefix 会找不到帧、
      // 动画播不起来（表现为一块空框）。
      final actualPrefix:String = PersonalizationAssets.resolvePrefix(frames, basePrefix,
        PersonalizationAssets.firstFramePrefix(frames));

      atlasPreview.frames = frames;
      atlasPreview.animation.destroyAnimations();

      final frameCount:Int = frames.frames.length;

      if (splitDance && frameCount >= 2)
      {
        // 原版 GF 是 30 帧切 [30,0..14] / [15..29]，这里按中点切，帧数不同也能用。
        final half:Int = Std.int(frameCount / 2);
        final firstHalf:Array<Int> = [];
        final secondHalf:Array<Int> = [];

        // 开头那一帧在两个循环里都出现一次，接缝不跳（原版的 30/0 就是这个意思）。
        firstHalf.push(frameCount - 1);
        for (i in 0...half)
          firstHalf.push(i);
        for (i in half...frameCount)
          secondHalf.push(i);

        atlasAnimLeft = 'left';
        atlasAnimRight = 'right';
        atlasPreview.animation.addByIndices(atlasAnimLeft, actualPrefix, firstHalf, '', 24, false);
        atlasPreview.animation.addByIndices(atlasAnimRight, actualPrefix, secondHalf, '', 24, false);
        atlasPreview.animation.play(atlasAnimLeft);

        // 换候选后要从左段起拍，否则会沿用上一轮留下的相位继续摆。
        atlasPreviewFlip = false;
        atlasPreviewElapsed = 0;
      }
      else
      {
        atlasAnimLeft = 'loop';
        atlasAnimRight = 'loop';
        atlasPreview.animation.addByPrefix(atlasAnimLeft, actualPrefix, 24);
        atlasPreview.animation.play(atlasAnimLeft);

        // 同一个名字时 `tickAtlasPreview` 会直接 return，这里归零让下次切到 GF 时从头数拍。
        atlasPreviewFlip = false;
        atlasPreviewElapsed = 0;
      }

      // 先把缩放归位再量尺寸：上一轮 `setGraphicSize` 留下的倍率会污染这一轮的测量。
      atlasPreview.scale.set(1, 1);
      atlasPreview.updateHitbox();

      final rawWidth:Float = Math.max(1, atlasPreview.width);
      final rawHeight:Float = Math.max(1, atlasPreview.height);
      final fit:Float = Math.min(width * 0.78 / rawWidth, height * 0.78 / rawHeight);

      atlasPreview.setGraphicSize(Std.int(rawWidth * fit), Std.int(rawHeight * fit));
      atlasPreview.updateHitbox();

      // 帧偏移（`offset`）会让画面不在左上角，用 `updateHitbox` 之后的实际尺寸居中。
      final drawWidth:Float = atlasPreview.width;
      final drawHeight:Float = atlasPreview.height;
      atlasPreview.setPosition(x + (width - drawWidth) * 0.5, y + (height - drawHeight) * 0.5);

      // 兜底裁剪：图集的某些帧（logo 抖动的放大帧）会比按首帧算出来的尺寸大一圈，
      // 不裁就会探出预览框、压到侧栏和说明文字上。坐标要换算成帧内局部坐标，见 `clipToBox()`。
      clipToBox(atlasPreview, x, y, width, height);

      final index:Int = members.indexOf(atlasPreview);
      if (index >= 0) members.remove(atlasPreview);
      add(atlasPreview);

      atlasPreview.visible = true;
      atlasPreview.revive();
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not preview atlas "$id": $e');
    }
  }

  /**
   * 「默认」那一项的图集：走游戏包自己的资源，不经过模组合并池。
   */
  function baseAtlasFor(isGirlfriend:Bool):Null<FlxAtlasFrames>
  {
    try
    {
      return Paths.getSparrowAtlas(isGirlfriend ? 'gfDanceTitle' : 'logoBumpin');
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not read the base title atlas: $e');
      return null;
    }
  }

  /**
   * 角色预览：直接实例化角色本体，取待机帧画一张。
   *
   * 走 `fetchCharacter()` 而不是自己去找图集 —— 角色贴图、动画名、偏移、缩放全在角色数据里，
   * 自己拼路径出来的图和游戏里长得不一样（这是「预览要能代表实际效果」的前提）。
   * 一次只建一个，换页时随 `uiSprites` 一起销毁。
   *
   * ⚠ 缩放必须走 `setGraphicSize()` + `updateHitbox()`：`frameWidth` 是原始帧尺寸，
   *    `scale` 才是实际显示倍率，两者相乘再反推倍率会把角色数据里自带的缩放算进去两次 ——
   *    体型小的角色会被放大十几倍。`setGraphicSize` 就是按「想要的显示宽度」算倍率的。
   */
  function drawCharacterPreview(id:String, x:Float, y:Float, width:Float, height:Float):Void
  {
    final character:Null<funkin.play.character.BaseCharacter> = try
    {
      CharacterDataParser.fetchCharacter(id);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not build character "$id": $e');
      null;
    }

    if (character == null)
    {
      // 建不出角色（模组缺图集、renderType 是 animateatlas 但解码失败等）时退一步画图标，
      // 别留一块空框 —— 空框看着像「预览坏了」，玩家会以为这项没生效。
      trace('[PersonalizationState] 角色 "$id" 建不出来，改用血条图标预览。');
      drawCharacterIconFallback(id, x, y, width, height);
      return;
    }

    // 角色对象建出来了但一张帧都没有（图集路径不对 / 空 atlas）：画上去也是透明，
    // 和「建不出来」一个效果，同样退回图标。
    if (character.frames == null || character.numFrames <= 0)
    {
      trace('[PersonalizationState] 角色 "$id" 没有任何帧，改用血条图标预览。');
      drawCharacterIconFallback(id, x, y, width, height);
      return;
    }

    try
    {
      // 先把可能存在的角色数据自带缩放归位，再量原始帧尺寸 —— 否则 `frameWidth` 之外
      // 的命中框尺寸会被上一套 scale 污染，算出来的倍率偏大/偏小。
      character.scale.set(1, 1);
      character.updateHitbox();

      // 优先播 idle；有些模组角色把待机叫 'danceLeft' / 'first' 之类，找不到就退回第一个动画，
      // 否则停在「确认/出场」那类怪姿势上，看着就像预览错了。
      if (character.animation.exists('idle'))
        character.animation.play('idle');
      else if (character.animation.curAnim != null)
        character.animation.play(character.animation.curAnim.name);
      else if (character.animation.getNameList().length > 0)
        character.animation.play(character.animation.getNameList()[0]);
      character.updateHitbox();

      // 原始帧尺寸（不含缩放），据此算「铺满预览框的 72%」需要多少倍。
      // 留 28% 余量：idle 抖动 / 抬手这类后续帧通常比首帧大，给够空间就不必硬裁切。
      final rawWidth:Float = Math.max(1, character.frameWidth);
      final rawHeight:Float = Math.max(1, character.frameHeight);
      final fit:Float = Math.min(width * 0.72 / rawWidth, height * 0.72 / rawHeight);

      character.setGraphicSize(Std.int(rawWidth * fit), Std.int(rawHeight * fit));
      character.updateHitbox();
      character.scrollFactor.set();

      character.setPosition(x + (width - character.width) * 0.5, y + (height - character.height) * 0.5);

      // 兜底裁剪：极少数模组角色的待机帧比按首帧算出来的尺寸大一圈，不裁会探出预览框压到侧栏。
      // ⚠ 必须走 `clipToBox()`：`clipRect` 是**帧内局部坐标**，直接塞世界坐标会把整帧裁空。
      clipToBox(character, x, y, width, height);

      add(character);
      uiSprites.push(character);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not preview character "$id": $e');
      drawCharacterIconFallback(id, x, y, width, height);
    }
  }

  /**
   * 角色建不出来时的兜底：画这个角色的血条图标（`getCharPixelIconAsset`）。
   *
   * 图标走的是和游戏里一样的取图逻辑，psych / codename 模组都能拿到；取不到就什么都不画，
   * 由下面的说明文字交代（总比抛异常把整个预览区搞黑强）。
   */
  function drawCharacterIconFallback(id:String, x:Float, y:Float, width:Float, height:Float):Void
  {
    final frame:Null<FlxFrame> = try
    {
      CharacterDataParser.getCharPixelIconAsset(id);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not read the icon of "$id": $e');
      null;
    }

    if (frame == null) return;

    try
    {
      final graphic:FlxGraphic = FlxGraphic.fromFrame(frame);
      // 图标是「单帧位图」，只能挂 `frames` 不能当 graphic 传（`fromImage` 返回的是 FlxImageFrame）。
      final icon:FlxSprite = new FlxSprite(0, 0);
      icon.frames = FlxImageFrame.fromImage(graphic);
      icon.scrollFactor.set();

      final rawWidth:Float = Math.max(1, icon.frameWidth);
      final rawHeight:Float = Math.max(1, icon.frameHeight);
      final fit:Float = Math.min(width * 0.5 / rawWidth, height * 0.5 / rawHeight);

      icon.setGraphicSize(Std.int(rawWidth * fit), Std.int(rawHeight * fit));
      icon.updateHitbox();
      icon.setPosition(x + (width - icon.width) * 0.5, y + (height - icon.height) * 0.5);

      clipToBox(icon, x, y, width, height);

      add(icon);
      uiSprites.push(icon);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not draw the icon of "$id": $e');
    }
  }

  /**
   * 把一个 sprite 的可见区域裁到预览框里。
   *
   * ## 为什么不能直接写 `sprite.clipRect = FlxRect.get(x, y, w, h)`
   *
   * `FlxSprite.drawFrame()` 里是 `_frame.clip(clipRect)`，而 `FlxFrame.clip()` 拿这个矩形去和
   * 「帧自己的 `0 .. frameWidth`」求交 —— 也就是说 **`clipRect` 是帧内局部坐标，不是世界坐标**。
   * 传世界坐标（预览框的 x 通常在 350~400）等于告诉它「只保留帧右侧 350px 以外那一小块」，
   * 帧不够宽就直接裁成空帧：表现就是**预览角色整个不见了**（图集预览也被裁掉了左边一大条）。
   *
   * 这里按 `drawFrameComplex()` 的变换反算：绘制时
   * `世界 = 屏幕坐标 - offset + origin + (局部 - origin) * scale`，
   * 所以 `局部 = (世界 - 屏幕坐标 + offset - origin) / scale + origin`。
   */
  static function clipToBox(sprite:FlxSprite, x:Float, y:Float, width:Float, height:Float):Void
  {
    final scaleX:Float = (sprite.scale.x == 0) ? 1 : sprite.scale.x;
    final scaleY:Float = (sprite.scale.y == 0) ? 1 : sprite.scale.y;

    final left:Float = (x - sprite.x + sprite.offset.x - sprite.origin.x) / scaleX + sprite.origin.x;
    final top:Float = (y - sprite.y + sprite.offset.y - sprite.origin.y) / scaleY + sprite.origin.y;

    sprite.clipRect = FlxRect.get(left, top, width / scaleX, height / scaleY);
  }

  /**
   * 暂停曲预览：画一条占位波形。
   *
   * 真要解码音频判峰值，等于为了预览把整首歌读进内存；这里只画一条示意波并配上曲名，
   * 玩家点「选这一首」时会随机从半程内起播（和游戏里暂停时一样），靠耳朵确认。
   */
  function drawWaveform(id:String, x:Float, y:Float, width:Float, height:Float):Void
  {
    final graphic:BitmapData = new BitmapData(Std.int(width - 4), Std.int(height - 4), true, 0x00000000);
    final bars:Int = Std.int(Math.min(64, (width - 40) / 9));
    final step:Float = (width - 40) / Math.max(1, bars);
    final midY:Float = (height - 4) * 0.5;

    for (index in 0...bars)
    {
      // 固定形状的「频谱」：用下标算一个确定的伪随机高度，同一首曲子每次都长一样。
      final wave:Float = Math.abs(Math.sin(index * 0.7 + id.length * 0.31)) * 0.55
        + Math.abs(Math.sin(index * 1.9)) * 0.35
        + 0.1;
      final barHeight:Float = Math.max(6, wave * (height - 40));
      final barX:Float = 20 + index * step;

      graphic.fillRect(new Rectangle(barX, midY - barHeight * 0.5, Math.max(2, step - 4), barHeight), COLOR_ACCENT);
    }

    if (preview == null) return;
    preview.frames = flixel.graphics.frames.FlxImageFrame.fromImage(FlxG.bitmap.add(graphic, false, 'personalization:wave:$id'));
    preview.setPosition(x + 2, y + 2);
    preview.visible = true;
    preview.revive();
  }

  /**
   * 把整张图按「铺满裁切」画进预览框。
   *
   * 缩放算法与 `MainMenuState.coverScreen()` 一致（取宽高比里大的那个），偏移取居中：
   * 这样预览里的构图就是主菜单里的构图。
   *
   * ⚠ **不要写 `sprite.crop = ...`**：项目用的 flixel 6.x 的 `FlxSprite` 没有 `crop` 字段
   * （只有世界坐标的 `clipRect`），写了只是「能过类型检查的幻觉」—— 实际上编译不过。
   * 这里改成 **CPU 端先画好**：按 `cover` 倍率把源图缩放、居中裁到预览框大小，画进
   * `pixels` 再交给 sprite。这样无论相机怎么缩放/偏移，图都严格落在框里，不会溢出。
   */
  function showCovered(bitmap:BitmapData, x:Float, y:Float, width:Float, height:Float):Void
  {
    if (bitmap == null || bitmap.width <= 0 || bitmap.height <= 0) return;

    // 取到局部变量，否则 `Null<FlxSprite>` 的 null-safety 会一直跟着，访问不到 `pixels`
    // （`@:nullSafety` 对这种字段不做流敏感收窄，判空之后类型仍是 `Null<...>`）。
    final maybePreview:Null<FlxSprite> = preview;
    if (maybePreview == null) return;
    final sprite:FlxSprite = cast maybePreview;

    final w:Int = Std.int(width);
    final h:Int = Std.int(height);
    if (w <= 0 || h <= 0) return;

    final sourceWidth:Float = bitmap.width;
    final sourceHeight:Float = bitmap.height;
    final cover:Float = Math.max(width / sourceWidth, height / sourceHeight);

    // 原始位图上、与预览框等价的区域，居中取。
    final visibleWidth:Float = width / cover;
    final visibleHeight:Float = height / cover;

    // 尺寸没变就复用同一张位图（省一次显存分配），变了才重建。
    if (sprite.pixels == null || sprite.pixels.width != w || sprite.pixels.height != h)
    {
      sprite.makeGraphic(w, h, 0x00000000, true);
    }
    else
    {
      sprite.pixels.fillRect(sprite.pixels.rect, 0x00000000);
    }

    final matrix:openfl.geom.Matrix = new openfl.geom.Matrix();
    matrix.scale(cover, cover);
    matrix.translate(-((sourceWidth - visibleWidth) * 0.5) * cover, -((sourceHeight - visibleHeight) * 0.5) * cover);
    sprite.pixels.draw(bitmap, matrix);

    // 直接改了 `pixels` 的内容，必须标脏，否则 flixel 不会把新像素上传成纹理。
    sprite.dirty = true;

    sprite.scale.set(1, 1);
    sprite.offset.set(0, 0);
    sprite.setPosition(x, y);
    sprite.visible = true;
    sprite.revive();
  }

  function refreshPreviewText():Void
  {
    if (previewLabel == null || counter == null) return;

    final total:Int = slotPicks.length + 1;
    previewLabel.text = (cursorIndex == 0) ? L10n.t('personal.ui_默认_9f766f') + defaultLabelFor(slot) : slotPicks[cursorIndex - 1].label;
    counter.text = '$cursorIndex / ${total - 1}';

    previewDesc.text = (slotPicks.length == 0)
      ? L10n.t('personal.ui_当前已启用的模组里没有找_a0750b')
      : descFor(slot);
  }

  // ========================================================================
  // 交互
  // ========================================================================

  function selectRelativeSlot(delta:Int):Void
  {
    if (delta == 0) return;

    slot = (slot + delta + SLOT_COUNT) % SLOT_COUNT;
    cursorIndex = 0;
    resetArmed = false;
    rebuild();
  }

  function selectRelativePick(delta:Int):Void
  {
    final total:Int = slotPicks.length + 1;
    if (total <= 1) return;

    cursorIndex = (cursorIndex + delta + total) % total;
    resetArmed = false;

    previewSoundKey = '';
    rebuild();
  }

  /** 把当前选中的候选写进存档；这就是「这一项就选它」。 */
  function applyCurrentPick():Void
  {
    setValue(slot, (cursorIndex == 0) ? '' : slotPicks[cursorIndex - 1].id);
  }

  /**
   * 换预览/选中的时候试听一下当前暂停曲。
   *
   * 只在「暂停音乐」这一类、且确实选了一首时播，换成别的分类立即停 ——
   * 否则玩家翻着翻着别的东西，背景里一直在放曲子。
   */
  function playPreviewSound():Void
  {
    if (!stateAlive) return;
    if (slot != SLOT_PAUSE_MUSIC || cursorIndex == 0 || slotPicks.length == 0) return;

    final id:String = slotPicks[cursorIndex - 1].id;
    if (id == previewSoundKey) return;

    previewSoundKey = id;
    stopPreviewSound();

    if (!Preferences.pauseMusic) return;

    try
    {
      // 参数顺序：volume, looped, autoDestroy, autoPlay。`autoDestroy` 要给 true，
      // 否则换一首后旧的 FlxSound 会留在池子里（这个 State 退出时才统一销毁）。
      previewSound = FunkinSound.load(Paths.music(id), 0.55, true, true, true);
      if (previewSound != null) previewSound.play(false);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationState] Could not preview pause music "$id": $e');
    }
  }

  function stopPreviewSound():Void
  {
    if (previewSound == null) return;

    try
    {
      previewSound.stop();
    }
    catch (e:Dynamic) {}

    previewSound = null;
  }

  function onResetPressed():Void
  {
    if (!resetArmed)
    {
      resetArmed = true;
      rebuild();
      flashMessage(L10n.t('personal.ui_再点一次恢复全部默认_8f124a'));
      return;
    }

    resetArmed = false;
    Preferences.personalizedMenuBG = '';
    Preferences.personalizedPauseMusic = '';
    Preferences.personalizedBoyfriend = '';
    Preferences.personalizedGirlfriend = '';
    Preferences.personalizedTitleLogo = '';
    Preferences.personalizedTitleGirlfriend = '';

    cursorIndex = 0;
    previewSoundKey = '';
    rebuild();
    flashMessage(L10n.t('personal.ui_已恢复全部默认_016eb3'));
  }

  function refreshHint():Void
  {
    if (hint == null) return;

    hint.text = L10n.t('personal.ui_选分类换素材回车或点选这_10201c');
  }

  function flashMessage(message:String):Void
  {
    if (hint == null || !stateAlive) return;

    hint.text = message;
    hint.color = COLOR_ACCENT;

    if (flashTimer != null) flashTimer.cancel();

    flashTimer = new FlxTimer().start(2.0, _ ->
    {
      flashTimer = null;
      if (!stateAlive || hint == null) return;
      hint.color = COLOR_TEXT_DIM;
      refreshHint();
    });
  }

  function exitToMainMenu():Void
  {
    stopPreviewSound();
    Cursor.hide();
    // 先停试听再盖帘幕：这两件事都是同步的，不必等扫动结束。
    FlatWipe.leaveTo(() -> new MainMenuState());
  }

  // ========================================================================
  // 数据
  // ========================================================================

  function picksFor(index:Int):Array<Pick>
  {
    return switch (index)
    {
      case SLOT_MENU_BG: PersonalizationAssets.menuBackgrounds();
      case SLOT_PAUSE_MUSIC: PersonalizationAssets.pauseMusics();
      case SLOT_BOYFRIEND, SLOT_GIRLFRIEND: PersonalizationAssets.characters();
      case SLOT_TITLE_LOGO: PersonalizationAssets.titleLogos();
      case SLOT_TITLE_GF: PersonalizationAssets.titleGirlfriends();
      default: [];
    }
  }

  function currentValue(index:Int):String
  {
    return switch (index)
    {
      case SLOT_MENU_BG: Preferences.personalizedMenuBG;
      case SLOT_PAUSE_MUSIC: Preferences.personalizedPauseMusic;
      case SLOT_BOYFRIEND: Preferences.personalizedBoyfriend;
      case SLOT_GIRLFRIEND: Preferences.personalizedGirlfriend;
      case SLOT_TITLE_LOGO: Preferences.personalizedTitleLogo;
      case SLOT_TITLE_GF: Preferences.personalizedTitleGirlfriend;
      default: '';
    }
  }

  function setValue(index:Int, id:String):Void
  {
    switch (index)
    {
      case SLOT_MENU_BG: Preferences.personalizedMenuBG = id;
      case SLOT_PAUSE_MUSIC: Preferences.personalizedPauseMusic = id;
      case SLOT_BOYFRIEND: Preferences.personalizedBoyfriend = id;
      case SLOT_GIRLFRIEND: Preferences.personalizedGirlfriend = id;
      case SLOT_TITLE_LOGO: Preferences.personalizedTitleLogo = id;
      case SLOT_TITLE_GF: Preferences.personalizedTitleGirlfriend = id;
      default:
    }

    flashMessage(L10n.t('personal.ui_已保存_2d5c2a') + ((id.length == 0) ? defaultLabelFor(index) : id));
  }

  static function slotTitle(index:Int):String
  {
    return switch (index)
    {
      case SLOT_MENU_BG: L10n.t('personal.ui_主菜单背景_ec4b11');
      case SLOT_PAUSE_MUSIC: L10n.t('personal.ui_暂停音乐_d1e3a7');
      case SLOT_BOYFRIEND: L10n.t('personal.ui_BF贴图_deb838');
      case SLOT_GIRLFRIEND: L10n.t('personal.ui_GF贴图_e31ed5');
      case SLOT_TITLE_LOGO: L10n.t('personal.ui_标题Logo_5d03c4');
      case SLOT_TITLE_GF: L10n.t('personal.ui_标题GF_06fd7e');
      default: '';
    }
  }

  static function defaultLabelFor(index:Int):String
  {
    return switch (index)
    {
      case SLOT_MENU_BG: L10n.t('personal.ui_原版背景_66e74a');
      case SLOT_PAUSE_MUSIC: L10n.t('personal.ui_原版breakfast_e358f0');
      case SLOT_BOYFRIEND, SLOT_GIRLFRIEND: L10n.t('personal.ui_跟随谱面_cd10ee');
      case SLOT_TITLE_LOGO: L10n.t('personal.ui_原版logobumpin_3568ed');
      case SLOT_TITLE_GF: L10n.t('personal.ui_原版gfDanceTit_677f9b');
      default: '';
    }
  }

  static function descFor(index:Int):String
  {
    return switch (index)
    {
      case SLOT_MENU_BG: L10n.t('personal.ui_主菜单铺满全屏的背景图候_17297a');
      case SLOT_PAUSE_MUSIC: '按下暂停时播放的曲子。候选来自已启用模组里名字含 breakfast / pause 的音频，没有时退回各曲目伴奏。选中后停止播放。';
      case SLOT_BOYFRIEND: L10n.t('personal.ui_进歌时用这个角色顶替玩家_7930e6');
      case SLOT_GIRLFRIEND: L10n.t('personal.ui_进歌时用这个角色顶替女友_4d524d');
      case SLOT_TITLE_LOGO: L10n.t('personal.ui_标题页跟着鼓点抖的log_3a7df7');
      case SLOT_TITLE_GF: L10n.t('personal.ui_标题页踩点摆动的GF候选_eb4475');
      default: '';
    }
  }

  // ========================================================================
  // 清理
  // ========================================================================

  function clearUi():Void
  {
    for (sprite in uiSprites)
    {
      if (sprite == null) continue;
      remove(sprite, true);
    }
    uiSprites = [];
    taps = [];

    preview = null;
    previewDim = null;
    atlasPreview = null;
    atlasPreviewElapsed = 0;
    atlasPreviewFlip = false;
    previewLabel = null;
    previewDesc = null;
    counter = null;
  }

  function clearBackdrop():Void
  {
    for (sprite in backdropSprites)
    {
      if (sprite == null) continue;
      remove(sprite, true);
    }
    backdropSprites = [];
    hint = null;
  }

  /** `create()` 抛异常时的兜底：把原因画在屏幕上，别让玩家对着黑屏猜。 */
  function showFatal(message:String):Void
  {
    try
    {
      final background:FlxSprite = new FlxSprite(0, 0).makeGraphic(Std.int(vw), Std.int(vh), COLOR_BG);
      add(background);

      final text:FlxText = new FlxText(PAD, 64, vw - PAD * 2, L10n.t('personal.ui_个性化界面构建失败nn_8cc27c') + message, 20);
      text.setFormat(Paths.uiFont(), 20, COLOR_TEXT, FlxTextAlign.LEFT);
      add(text);
    }
    catch (ignored:Dynamic) {}
  }
}

/**
 * 一个可点击矩形。只存数据 + 回调，和绘制解耦。
 */
private class TapTarget
{
  public final x:Float;
  public final y:Float;
  public final width:Float;
  public final height:Float;
  public final action:Void->Void;

  public function new(x:Float, y:Float, width:Float, height:Float, action:Void->Void)
  {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
    this.action = action;
  }

  public inline function contains(px:Float, py:Float):Bool
  {
    return px >= x && px <= x + width && py >= y && py <= y + height;
  }
}
