package funkin.ui.transition;

import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.addons.transition.FlxTransitionableState;
import flixel.group.FlxGroup;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.util.FlxAxes;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxStringUtil;
import flixel.util.typeLimit.NextState;
import funkin.Paths;
import funkin.Preferences;
import funkin.data.freeplay.player.PlayerRegistry;
import funkin.data.freeplay.style.FreeplayStyleRegistry;
import funkin.data.song.SongRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.modding.ContentSource;
import funkin.play.song.Song;
import funkin.play.song.Song.SongDifficulty;
import funkin.save.Save;
import funkin.save.Save.SaveScoreData;
import funkin.ui.ContentSourceTabs;
import funkin.ui.FullScreenScaleMode;
import funkin.ui.freeplay.CharacterIconArt;
import funkin.ui.freeplay.FreeplayBackdrop;
import funkin.ui.freeplay.FreeplayBottomBar;
import funkin.ui.freeplay.FreeplayDetailPanel;
import funkin.ui.freeplay.FreeplayDetailPanel.FreeplayChartInfo;
import funkin.ui.freeplay.FreeplayState;
import funkin.ui.freeplay.FreeplayState.DifficultySelector;
import funkin.ui.freeplay.FreeplayState.FreeplaySongData;
import funkin.ui.freeplay.SongMenuItem;
import funkin.ui.story.Level;
import funkin.ui.story.LevelTitle;
import funkin.ui.story.StoryMenuState;
import funkin.util.Constants;
import funkin.util.L10n;
import openfl.utils.Assets;

private typedef FlyWidget =
{
  var root:FlxBasic;
  var dx:Float;
  var dy:Float;
  var delay:Float;
  var dur:Float;
  var curDx:Float;
  var curDy:Float;
  var baseX:Float;
  var baseY:Float;
}

private class FlatFlyDrawer extends FlxBasic
{
  public function new()
  {
    super();
    active = false;
    visible = true;
    exists = true;
  }

  override function draw():Void
  {
    FlatFlyIn.drawScene();
  }
}

/**
 * 进入 Freeplay / StoryMode 的扁平控件入场：
 *
 * 1. 在原界面之上淡入目标界面的原背景（扁平底，不叠光效/文字/进度条）；
 * 2. 目标界面的**真实控件类**实例（详情面板、行卡片、分页条、底栏；周目 Logo、曲目、难度选择器等）
 *    从自然方向平移到各自的真实落位坐标（只位移，`easeOutCubic`，无回弹/缩放/旋转）；
 * 3. 全部落位后才执行 `onSwitch` 切 State（或打开 Freeplay 子状态），并通知目标 State 跳过重复入场；
 * 4. 目标 State 画完两帧（所有 `update()` 已稳定）后，在帧边界一次性撤掉本层，直接露出底下已就位的真控件。
 *
 * 可靠性：
 * - 自驱在 `FlxG.signals.preUpdate`，不依赖会被清理的 `FlxTween` / `FlxTimer`；
 * - 切根 State 时 `cameras.reset()` 会销毁旧相机：检测到相机失效后在 `draw()` 前重建新透明相机，
 *   飞入控件本身不属于任何 State，不会被旧 State 的 `destroy()` 销毁；
 * - 兜底超时：切场后 1.2s 仍未收到目标就绪帧则强制交接，绝不卡屏；
 * - `Preferences.transitionSpeed == 'Off'` 时跳过飞入直接执行 `onSwitch`（也不消费目标入场标记）。
 */
class FlatFlyIn
{
  static inline final PHASE_IDLE:Int = 0;
  static inline final PHASE_FLY:Int = 1;
  static inline final PHASE_SWITCH:Int = 2;

  static var phase:Int = PHASE_IDLE;
  static var kind:String = '';
  static var onSwitch:Null<Void->Void> = null;
  static var isTargetReady:Null<Void->Bool> = null;

  static var overlayCam:Null<FlxCamera> = null;
  static var drawer:Null<FlatFlyDrawer> = null;
  static var backdropGroup:Null<FlxTypedGroup<FlxBasic>> = null;
  static var widgetGroup:Null<FlxTypedGroup<FlxBasic>> = null;
  static var widgets:Array<FlyWidget> = [];
  static var backdropAlphaMap:Map<FlxSprite, Float> = new Map<FlxSprite, Float>();

  static var elapsed:Float = 0;
  static var switchElapsed:Float = 0;
  static var flyTotal:Float = 0.45;
  static var bgFadeDur:Float = 0.16;
  static var drawFrames:Int = 0;
  static var targetCreated:Bool = false;

  static var pendingHandoff:String = '';

  // ------------------------------------------------------------------
  // 公开入口
  // ------------------------------------------------------------------

  /** Freeplay 入口：先让 Freeplay 主体真控件飞入，落位后执行 `openSubState`。 */
  public static function freeplay(onOpen:Void->Void):Bool
  {
    return start('freeplay', onOpen, function():Bool
    {
      try
      {
        final st = FlxG.state;
        if (st == null || st.subState == null || !Std.isOfType(st.subState, FreeplayState)) return false;
        return @:privateAccess st.subState._created;
      }
      catch (e:Dynamic) return false;
    });
  }

  /** StoryMode 入口：先让 Story 主体真控件飞入，落位后执行根 State 切换。 */
  public static function story(onSwitchState:Void->Void):Bool
  {
    return start('story', onSwitchState, null);
  }

  /** 目标 State 在 `create()` 里消费一次接棒标记：返回 true 时直接以最终位置显示，不再播第二遍入场。 */
  public static function consumeHandoff(expectedKind:String):Bool
  {
    if (expectedKind != '' && pendingHandoff == expectedKind)
    {
      pendingHandoff = '';
      return true;
    }
    return false;
  }

  public static function isActive():Bool
  {
    return phase != PHASE_IDLE;
  }

  public static function cancel():Void
  {
    phase = PHASE_IDLE;
    onSwitch = null;
    isTargetReady = null;
    elapsed = 0;
    switchElapsed = 0;
    drawFrames = 0;
    targetCreated = false;

    FlxG.signals.preUpdate.remove(tick);
    FlxG.signals.postStateSwitch.remove(onPostStateSwitch);
    FlxG.signals.postDraw.remove(onPostDraw);

    if (drawer != null)
    {
      FlxG.plugins.list.remove(drawer);
      drawer = null;
    }

    if (overlayCam != null)
    {
      if (FlxG.cameras.list.contains(overlayCam))
      {
        FlxG.cameras.remove(overlayCam, true);
      }
      overlayCam = null;
    }

    widgets = [];
    backdropAlphaMap = new Map<FlxSprite, Float>();
    backdropGroup = null;
    widgetGroup = null;
  }

  // ------------------------------------------------------------------
  // 启动与主循环
  // ------------------------------------------------------------------

  static function preferenceSpeedScale():Float
  {
    return switch (Preferences.transitionSpeed)
    {
      case 'Off': 0.0;
      case 'Fast': 0.65;
      case 'Slow': 1.4;
      default: 1.0;
    };
  }

  static function start(entryKind:String, action:Void->Void, ?readyFn:Void->Bool):Bool
  {
    cancel();
    pendingHandoff = '';

    if (action == null) return false;

    final speedMul:Float = preferenceSpeedScale();
    if (speedMul <= 0)
    {
      // 转场关闭：直接切，不飞也不让目标页跳接棒。
      action();
      return true;
    }

    kind = entryKind;
    onSwitch = action;
    isTargetReady = readyFn;

    backdropGroup = new FlxTypedGroup<FlxBasic>();
    widgetGroup = new FlxTypedGroup<FlxBasic>();
    widgets = [];
    backdropAlphaMap = new Map<FlxSprite, Float>();

    var built:Bool = false;
    try
    {
      built = (kind == 'freeplay') ? buildFreeplayWidgets(speedMul) : buildStoryWidgets(speedMul);
    }
    catch (e:Dynamic)
    {
      trace('[FlatFlyIn] Build widgets failed, fallback to direct switch: $e');
      built = false;
    }

    if (!built || widgets.length == 0)
    {
      cancel();
      action();
      return true;
    }

    overlayCam = createOverlayCamera();
    backdropGroup.cameras = [overlayCam];
    widgetGroup.cameras = [overlayCam];
    setCamerasDeep(backdropGroup, overlayCam);
    setCamerasDeep(widgetGroup, overlayCam);

    drawer = new FlatFlyDrawer();
    FlxG.plugins.addPlugin(drawer);

    pendingHandoff = kind;
    elapsed = 0;
    switchElapsed = 0;
    drawFrames = 0;
    targetCreated = false;
    applyBackdropAlpha(0.0);

    FlxG.signals.preUpdate.add(tick);
    FlxG.signals.postStateSwitch.add(onPostStateSwitch);
    FlxG.signals.postDraw.add(onPostDraw);

    phase = PHASE_FLY;
    return true;
  }

  static function createOverlayCamera():FlxCamera
  {
    final cam:FlxCamera = new FlxCamera(0, 0, Std.int(FlxG.width), Std.int(FlxG.height));
    cam.bgColor = FlxColor.TRANSPARENT;
    cam.useBgAlphaBlending = true; // 默认 false 会忽略 alpha 把相机清成不透明色块盖住全屏
    cam.scroll.set(0, 0);
    cam.zoom = 1;
    cam.active = false; // 只画不更新（不参与震动/闪白计时）
    FlxG.cameras.add(cam, false);
    return cam;
  }

  static function onPostStateSwitch():Void
  {
    if (phase != PHASE_SWITCH) return;
    targetCreated = true;
    drawFrames = 0;
  }

  static function onPostDraw():Void
  {
    if (phase == PHASE_SWITCH && targetCreated) drawFrames++;
  }

  static function tick():Void
  {
    if (phase == PHASE_IDLE) return;

    // 跨根 State 时 cameras.reset() 会把 overlayCam 销毁：在 draw 之前补一台新的。
    if (overlayCam == null || !overlayCam.exists || !FlxG.cameras.list.contains(overlayCam))
    {
      overlayCam = createOverlayCamera();
      if (backdropGroup != null) backdropGroup.cameras = [overlayCam];
      if (widgetGroup != null) widgetGroup.cameras = [overlayCam];
      setCamerasDeep(backdropGroup, overlayCam);
      setCamerasDeep(widgetGroup, overlayCam);
    }

    final dt:Float = Math.max(0.0, Math.min(0.1, FlxG.elapsed));

    if (phase == PHASE_FLY)
    {
      elapsed += dt;
      applyBackdropAlpha(easeOutCubic(Math.min(1.0, elapsed / Math.max(0.01, bgFadeDur))));

      for (w in widgets)
      {
        final local:Float = Math.max(0.0, Math.min(1.0, (elapsed - w.delay) / Math.max(0.01, w.dur)));
        final e:Float = easeOutCubic(local);
        applyWidgetOffset(w, w.dx * (1 - e), w.dy * (1 - e));
      }

      if (elapsed >= flyTotal)
      {
        applyBackdropAlpha(1.0);
        for (w in widgets) applyWidgetOffset(w, 0.0, 0.0);

        phase = PHASE_SWITCH;
        switchElapsed = 0;
        drawFrames = 0;
        targetCreated = false;

        final action:Null<Void->Void> = onSwitch;
        onSwitch = null;
        if (action != null)
        {
          try
          {
            action();
          }
          catch (e:Dynamic)
          {
            trace('[FlatFlyIn] onSwitch failed: $e');
            cancel();
          }
        }
      }
    }
    else if (phase == PHASE_SWITCH)
    {
      switchElapsed += dt;

      // 子状态（Freeplay）要确认目标 create() 已跑完再开始计渲染帧。
      if (!targetCreated && isTargetReady != null)
      {
        var ready:Bool = false;
        try ready = isTargetReady() catch (e:Dynamic) ready = false;
        if (ready)
        {
          targetCreated = true;
          drawFrames = 0;
        }
      }

      // 目标 State 已画满两帧（首帧接棒，第二帧所有 update 文本/坐标都已稳定）或兜底超时 → 一次性交接。
      if ((targetCreated && drawFrames >= 2) || switchElapsed >= 1.2)
      {
        cancel();
      }
    }
  }

  // ------------------------------------------------------------------
  // 绘制与坐标操作（挂在 plugins.draw 内，处于 cameras.lock..render 窗口里）
  // ------------------------------------------------------------------

  @:noCompletion
  public static function drawScene():Void
  {
    if (phase == PHASE_IDLE || overlayCam == null || !overlayCam.exists) return;
    try
    {
      if (backdropGroup != null) backdropGroup.draw();
      if (widgetGroup != null) widgetGroup.draw();
    }
    catch (e:Dynamic)
    {
      trace('[FlatFlyIn] drawScene error: $e');
    }
  }

  static function applyBackdropAlpha(a:Float):Void
  {
    for (spr in backdropAlphaMap.keys())
    {
      if (spr != null) spr.alpha = backdropAlphaMap.get(spr) * a;
    }
  }

  static function addBackdrop(b:FlxBasic):Void
  {
    if (b == null || backdropGroup == null) return;
    recordAlpha(b);
    setScrollFactorDeep(b, 0, 0);
    if (overlayCam != null) setCamerasDeep(b, overlayCam);
    backdropGroup.add(b);
  }

  static function addWidget(root:FlxBasic, dx:Float, dy:Float, delay:Float, dur:Float):Void
  {
    if (root == null || widgetGroup == null) return;
    setScrollFactorDeep(root, 0, 0);
    if (overlayCam != null) setCamerasDeep(root, overlayCam);
    widgetGroup.add(root);
    final rx:Float = Std.isOfType(root, FlxObject) ? cast(root, FlxObject).x : 0;
    final ry:Float = Std.isOfType(root, FlxObject) ? cast(root, FlxObject).y : 0;
    widgets.push({root: root, dx: dx, dy: dy, delay: delay, dur: dur, curDx: 0, curDy: 0, baseX: rx, baseY: ry});
    flyTotal = Math.max(flyTotal, delay + dur);
  }

  static function recordAlpha(b:FlxBasic):Void
  {
    if (b == null) return;
    if (Std.isOfType(b, FlxSprite)) backdropAlphaMap.set(cast b, cast(b, FlxSprite).alpha);
    if (Std.isOfType(b, FlxGroup))
    {
      final g:FlxTypedGroup<FlxBasic> = cast b;
      for (m in g.members) recordAlpha(m);
    }
  }

  static function setCamerasDeep(b:FlxBasic, cam:FlxCamera):Void
  {
    if (b == null || cam == null) return;
    b.cameras = [cam];
    if (Std.isOfType(b, FlxGroup))
    {
      final g:FlxTypedGroup<FlxBasic> = cast b;
      for (m in g.members) setCamerasDeep(m, cam);
    }
  }

  static function setScrollFactorDeep(b:FlxBasic, sx:Float, sy:Float):Void
  {
    if (b == null) return;
    if (Std.isOfType(b, FlxObject)) cast(b, FlxObject).scrollFactor.set(sx, sy);
    if (Std.isOfType(b, FlxGroup))
    {
      final g:FlxTypedGroup<FlxBasic> = cast b;
      for (m in g.members) setScrollFactorDeep(m, sx, sy);
    }
  }

  /**
   * 只平移叶子 `FlxObject` 的屏幕坐标（`FlxSpriteGroup` 不自动同步子坐标，绕开组偏移规则），
   * 并记下本次已施加的偏移，下帧只加增量，保证不累计误差。
   */
  static function applyWidgetOffset(w:FlyWidget, nextDx:Float, nextDy:Float):Void
  {
    // SongMenuItem.draw() 每帧用 realX/realY 覆盖组 x/y 并重排所有子层，必须改根坐标而不是只移叶子。
    if (Std.isOfType(w.root, SongMenuItem))
    {
      final row:SongMenuItem = cast w.root;
      row.x = w.baseX + nextDx;
      row.y = w.baseY + nextDy;
      row.realX = row.x;
      row.realY = row.y;
      w.curDx = nextDx;
      w.curDy = nextDy;
      return;
    }

    final deltaX:Float = nextDx - w.curDx;
    final deltaY:Float = nextDy - w.curDy;
    if (deltaX != 0 || deltaY != 0) shiftLeaves(w.root, deltaX, deltaY);
    w.curDx = nextDx;
    w.curDy = nextDy;
  }

  static function shiftLeaves(b:FlxBasic, dx:Float, dy:Float):Void
  {
    if (b == null) return;
    if (Std.isOfType(b, FlxGroup))
    {
      final g:FlxTypedGroup<FlxBasic> = cast b;
      for (m in g.members) shiftLeaves(m, dx, dy);
      return;
    }
    if (Std.isOfType(b, FlxObject))
    {
      final o:FlxObject = cast b;
      o.x += dx;
      o.y += dy;
    }
  }

  static function easeOutCubic(t:Float):Float
  {
    final p:Float = t - 1;
    return p * p * p + 1;
  }

  // ------------------------------------------------------------------
  // Freeplay：真实控件类构建
  // ------------------------------------------------------------------

  static function buildFreeplayWidgets(speedMul:Float):Bool
  {
    flyTotal = 0.0;
    bgFadeDur = 0.15 * speedMul;

    final W:Float = FlxG.width;
    final H:Float = FlxG.height;
    final variation:String = FreeplayState.rememberedVariation != null ? FreeplayState.rememberedVariation : Constants.DEFAULT_VARIATION;
    final diffId:String = FreeplayState.rememberedDifficulty != null ? FreeplayState.rememberedDifficulty : Constants.DEFAULT_DIFFICULTY;

    var character:Null<funkin.ui.freeplay.charselect.PlayableCharacter> = null;
    var styleId:String = 'freeplay';
    try
    {
      var charId:String = FreeplayState.rememberedCharacterId != null ? FreeplayState.rememberedCharacterId : Constants.DEFAULT_CHARACTER;
      character = PlayerRegistry.instance.fetchEntry(charId);
      if (character == null)
      {
        charId = Constants.DEFAULT_CHARACTER;
        character = PlayerRegistry.instance.fetchEntry(charId);
      }
      if (character != null) styleId = character.getFreeplayStyleID();
    }
    catch (e:Dynamic) {}

    final styleData = try FreeplayStyleRegistry.instance.fetchEntry(styleId) catch (e:Dynamic) null;

    // 1) 背景：直接实例化 Freeplay 自己的 `FreeplayBackdrop`（模糊 menuBG，缓存与真实 Freeplay 共享）。
    var accent:Int = 0xFF4FA3;
    var backdrop:Null<FreeplayBackdrop> = null;
    try
    {
      backdrop = new FreeplayBackdrop();
      addBackdrop(backdrop);
    }
    catch (e:Dynamic) {}

    // 2) 左侧详情面板 + 难度左右箭头（对齐 layoutNovaDifficultyArrows）。
    try
    {
      final panelHeight:Int = Std.int(H - FreeplayBottomBar.RESERVED_HEIGHT - 8);
      final panel:FreeplayDetailPanel = new FreeplayDetailPanel(0, 0, 640, panelHeight);

      final selectedData:Null<FreeplaySongData> = findFreeplayData(FreeplayState.rememberedSongId);
      final info:Null<FreeplayChartInfo> = buildChartInfoLite(selectedData, diffId, variation);
      if (info != null)
      {
        accent = CharacterIconArt.getColor(info.charIconId, info.charIconIsPlayer, info.charModFolder) & 0xFFFFFF;
        panel.setAccent(accent);
        panel.showInfo(info);
        try panel.showSpeedMultiplier(Preferences.getSongScrollSpeed(Preferences.songScrollSpeedKey(info.songId, variation))) catch (e:Dynamic) {}
        if (backdrop != null) backdrop.setAccent(accent);
      }
      panel.snapOpen();

      final panelGroup:FlxTypedGroup<FlxBasic> = new FlxTypedGroup<FlxBasic>();
      panelGroup.add(panel);

      final arrowL:DifficultySelector = new DifficultySelector(0, 0, false, null, styleData, null);
      final arrowR:DifficultySelector = new DifficultySelector(0, 0, true, null, styleData, null);
      final factor:Float = FreeplayDetailPanel.DIFF_ARROW / Math.max(1, arrowL.frameHeight);
      for (pair in [{spr: arrowL, right: false}, {spr: arrowR, right: true}])
      {
        pair.spr.scale.set(factor, factor);
        pair.spr.updateHitbox();
        final pos = panel.difficultyArrowPos(pair.right);
        pair.spr.x = pos.x;
        pair.spr.y = pos.y;
        panelGroup.add(pair.spr);
      }

      addWidget(panelGroup, -130, 0, 0.0, 0.32 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Freeplay panel proxy skipped: $e');

    // 3) 行卡片列表：按真实 Freeplay 初始 NOVA 列表（LevelRegistry 顺序 + 角色/难度过滤 + rememberedSongId 选中）
    //    计算同一组 `FreeplaySongData` 与选中下标，行坐标用 `layoutCapsulesForScroll` 的同一公式。
    try
    {
      final tempSongs:Array<Null<FreeplaySongData>> = collectInitialSongs(character, diffId, variation);

      var curSelected:Int = 0;
      final remId:Null<String> = FreeplayState.rememberedSongId;
      if (remId != null)
      {
        for (i in 0...tempSongs.length)
        {
          final d = tempSongs[i];
          if (d != null && d.songId == remId)
          {
            curSelected = i;
            break;
          }
        }
      }

      final rowStep:Float = SongMenuItem.ROW_MODE ? (SongMenuItem.ROW_HEIGHT + SongMenuItem.ROW_GAP) : 72;
      final centerY:Float = (H - SongMenuItem.ROW_HEIGHT) * 0.5;
      // 与 `listScrollBounds()` 同一套上下限：`centerRowFor` 的中心值可能被 bounds.max=92 往回弹，
      // 两侧都先钳到同一个最终值，落位后就不会再往上滑一截。
      final viewTop:Float = 92;
      final viewBottom:Float = H - FreeplayBottomBar.RESERVED_HEIGHT - 6;
      final rawMin:Float = viewBottom - SongMenuItem.ROW_HEIGHT - (tempSongs.length - 1) * rowStep;
      final bMin:Float = rawMin > viewTop ? (rawMin + viewTop) * 0.5 : rawMin;
      final bMax:Float = rawMin > viewTop ? (rawMin + viewTop) * 0.5 : viewTop;
      final listScrollY:Float = Math.max(bMin, Math.min(bMax, centerY - curSelected * rowStep));
      final margin:Float = rowStep * 1.5;
      final rowLeft:Float = SongMenuItem.rowLeftX();

      var slot:Int = 0;
      for (i in 0...tempSongs.length)
      {
        final data:Null<FreeplaySongData> = tempSongs[i];
        if (data == null) continue;

        final screenY:Float = listScrollY + i * rowStep;
        final onScreen:Bool = screenY + SongMenuItem.ROW_HEIGHT > -margin && screenY < H + margin;
        if (!onScreen) continue;

        final row:SongMenuItem = new SongMenuItem(0, 0);
        row.initData(data, styleData, i + 1);
        try row.newText.animation.curAnim.curFrame = 45 - ((i * 4) % 45) catch (e:Dynamic) {}
        row.targetPos.x = row.intendedX(0);
        row.targetPos.y = screenY;
        row.rowArcX = SongMenuItem.arcOffset((screenY - centerY) / rowStep, rowStep);
        row.selected = (i == curSelected);
        FlxTween.cancelTweensOf(row);
        row.forcePosition();
        row.visible = true;
        row.alpha = 1;
        row.scrollFactor.set(0, 0);

        final stagger:Float = Math.min(slot, 6) * 0.016;
        addWidget(row, 130, 0, (0.03 + stagger) * speedMul, 0.32 * speedMul);
        slot++;
      }
      // 保持引用检查（rowLeft 仅用于可读性对齐校验，坐标由 intendedX 给出）。
      if (rowLeft < -10000) return false;

      // 4) 右上来源分页 + 谱面计数（位置与 createSourceTabs / NOVA_SEARCH 常量一致）。
      final topGroup:FlxTypedGroup<FlxBasic> = new FlxTypedGroup<FlxBasic>();
      final tabs:ContentSourceTabs = new ContentSourceTabs(rowLeft, 24, ContentSource.ALL);
      tabs.inputEnabled = false;
      tabs.onSelect = null;
      topGroup.add(tabs);

      final count:Int = Std.int(Math.max(0, tempSongs.length - 1));
      final countText:FlxText = new FlxText(700 + 12, 18 + 52 + 14, 0, L10n.t('freeplay.ui_charts_4c1e2a', [count]), 17);
      countText.font = Paths.UI_FONT_PATH;
      countText.color = 0xFFFFFFFF;
      topGroup.add(countText);

      addWidget(topGroup, 0, -50, 0.01 * speedMul, 0.30 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Freeplay rows proxy skipped: $e');

    // 5) 底部功能条（真实 FreeplayBottomBar，`snapEntered()` 落位）。
    try
    {
      final bar:FreeplayBottomBar = new FreeplayBottomBar({});
      bar.snapEntered();
      addWidget(bar, 0, 100, 0.05 * speedMul, 0.32 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Freeplay bottom bar skipped: $e');

    flyTotal += 0.01 * speedMul;
    return backdropGroup != null && backdropGroup.members.length > 0;
  }

  static function findFreeplayData(songId:Null<String>):Null<FreeplaySongData>
  {
    if (songId == null) return null;
    try
    {
      var found:Null<FreeplaySongData> = null;
      for (levelId in LevelRegistry.instance.listAllLevelIds())
      {
        final level:Level = LevelRegistry.instance.fetchEntry(levelId);
        if (level == null) continue;
        final sids = level.getSongs();
        if (sids == null || !sids.contains(songId)) continue;
        found = new FreeplaySongData(songId, level, null);
        break;
      }
      return found;
    }
    catch (e:Dynamic) return null;
  }

  static function collectInitialSongs(character:Dynamic, diffId:String, variation:String):Array<Null<FreeplaySongData>>
  {
    final result:Array<Null<FreeplaySongData>> = [];
    result.push(null); // Freeplay `songs.push(null)` 随机占位

    try
    {
      for (levelId in LevelRegistry.instance.listAllLevelIds())
      {
        final level:Level = LevelRegistry.instance.fetchEntry(levelId);
        if (level == null) continue;
        final sids = level.getSongs();
        if (sids == null) continue;
        for (songId in sids)
        {
          if (!funkin.system.EngineMode.canRunSongInCurrentMode(songId)) continue;
          final song:Song = SongRegistry.instance.fetchEntry(songId, {variation: variation});
          if (song == null) continue;
          result.push(new FreeplaySongData(songId, level, null));
        }
      }
    }
    catch (e:Dynamic) {}

    final filtered:Array<Null<FreeplaySongData>> = [];
    for (d in result)
    {
      if (d == null)
      {
        filtered.push(null);
        continue;
      }
      try
      {
        final vars:Array<String> = d.data.getVariationsByCharacter(character);
        final diffs:Array<String> = d.data.listDifficulties(null, vars);
        if (diffs.contains(diffId)) filtered.push(d);
      }
      catch (e:Dynamic) {}
    }
    return filtered;
  }

  static function buildChartInfoLite(data:Null<FreeplaySongData>, diffId:String, variation:String):Null<FreeplayChartInfo>
  {
    if (data == null) return null;
    try
    {
      final song:Song = data.data;
      final diff:Null<SongDifficulty> = song.getDifficulty(diffId, variation);
      if (diff == null) return null;

      final score:Null<SaveScoreData> = Save.instance.getSongScore(song.id, diffId, variation);
      var bestRank:String = '';
      if (score != null)
      {
        final rank = Save.instance.getSongRank(song.id, diffId, variation);
        bestRank = (@:privateAccess FreeplayState.rankLabel(rank));
      }

      final icon:{id:String, isPlayer:Bool} = (@:privateAccess FreeplayState.resolveCharacterIcon(diff, data));

      return {
        songId: song.id,
        variation: diff.variation != null ? diff.variation : variation,
        title: data.fullSongName,
        artist: (song.songArtist != null && song.songArtist.length > 0 && song.songArtist != Constants.DEFAULT_ARTIST) ? song.songArtist : L10n.t('freeplay.ui_未知曲师_3c7a12'),
        charter: (diff.charter != null && diff.charter.length > 0) ? diff.charter : L10n.t('freeplay.ui_未知谱师_8d4f21'),
        difficulty: diffId,
        albumId: data.albumId,
        charIconId: icon.id,
        charIconIsPlayer: icon.isPlayer,
        charModFolder: data.modFolder,
        bpm: Std.int(diff.getStartingBPM()),
        stars: FreeplayState.resolveDifficultyStars(diff, diffId),
        notes: 0,
        holds: 0,
        durationMs: 0,
        speed: diff.scrollSpeed,
        keys: 4,
        hasScore: score != null,
        bestScore: score != null ? score.score : 0,
        bestRank: bestRank,
        isNew: data.isNew
      };
    }
    catch (e:Dynamic) return null;
  }

  // ------------------------------------------------------------------
  // StoryMode：真实控件类构建
  // ------------------------------------------------------------------

  static function buildStoryWidgets(speedMul:Float):Bool
  {
    flyTotal = 0.0;
    bgFadeDur = 0.15 * speedMul;

    final W:Float = FlxG.width;
    final H:Float = FlxG.height;
    final notch:Float = FullScreenScaleMode.gameNotchSize.x;

    // 可见周列表（与 StoryMenuState 初始来源分页 ContentSource.ALL 对应）。
    final levelIds:Array<String> = [];
    for (id in LevelRegistry.instance.listAllLevelIds())
    {
      try
      {
        final lv:Level = LevelRegistry.instance.fetchEntry(id);
        if (lv != null && lv.isVisible()) levelIds.push(id);
      }
      catch (e:Dynamic) {}
    }
    if (levelIds.length == 0) levelIds.push('tutorial');

    var levelId:String = levelIds[0];
    if (StoryMenuState.rememberedLevelId != null && levelIds.contains(StoryMenuState.rememberedLevelId))
      levelId = StoryMenuState.rememberedLevelId;

    final level:Null<Level> = LevelRegistry.instance.fetchEntry(levelId);
    if (level == null) return false;

    // 难度：复刻 `changeDifficulty(0)` 对存档难度的越界回绕规则。
    final diffs:Array<String> = level.getDifficulties();
    var diffId:String = StoryMenuState.rememberedDifficulty != null ? StoryMenuState.rememberedDifficulty : Constants.DEFAULT_DIFFICULTY;
    if (diffs != null && diffs.length > 0)
    {
      var idx:Int = diffs.indexOf(diffId);
      if (idx < 0) idx = diffs.length - 1;
      diffId = diffs[idx];
    }
    final diffLabel:String = (diffId != null ? diffId : 'normal').toUpperCase();

    // 背景层：黑底 + 真实 `levelBackground` + 真实舞台道具（只扁平淡入，不飞大色块/人物）。
    try
    {
      final blackBase:FlxSprite = new FlxSprite(0, 0).makeGraphic(Std.int(W), Std.int(H), FlxColor.BLACK);
      blackBase.active = false;
      addBackdrop(blackBase);
    }
    catch (e:Dynamic) {}

    var bgHeight:Float = 400;
    final bgY:Float = 56;
    try
    {
      final banner:FlxSprite = level.buildBackground();
      banner.x = 0;
      banner.y = bgY;
      banner.alpha = 1.0;
      bgHeight = banner.height;
      addBackdrop(banner);
    }
    catch (e:Dynamic) {}

    try
    {
      final props = level.buildProps([]);
      if (props != null)
      {
        for (prop in props)
        {
          if (prop == null) continue;
          prop.x += (FullScreenScaleMode.gameCutoutSize.x / 4);
          prop.alpha = 1;
          prop.visible = true;
          addBackdrop(prop);
        }
      }
    }
    catch (e:Dynamic) {}

    // 1) 顶部：分数 + 分页条 + 周标题（坐标与 Story create/update 一致）。
    try
    {
      final topGroup:FlxTypedGroup<FlxBasic> = new FlxTypedGroup<FlxBasic>();

      final highScore:Int = Save.instance.getLevelScore(levelId, diffId)?.score ?? 0;
      final scoreText:FlxText = new FlxText(Math.max(notch, 10), 10, 0, '关卡分数: ${FlxStringUtil.formatMoney(highScore, false, true)}', 32);
      scoreText.setFormat(Paths.UI_FONT_PATH, 32);
      scoreText.color = FlxColor.WHITE;
      topGroup.add(scoreText);

      final tabs:ContentSourceTabs = new ContentSourceTabs(0, 8, ContentSource.ALL);
      tabs.x = (W - tabs.totalWidth) * 0.5;
      tabs.inputEnabled = false;
      tabs.onSelect = null;
      topGroup.add(tabs);

      final titleStr:String = try level.getTitle() catch (e:Dynamic) levelId;
      final levelTitleText:FlxText = new FlxText(W - 400, 10, 0, titleStr, 32);
      levelTitleText.setFormat(Paths.UI_FONT_PATH, 32, FlxColor.WHITE, FlxTextAlign.RIGHT);
      levelTitleText.alpha = 0.7;
      // 让文本排版先刷新一次再按 update() 的公式右对齐。
      levelTitleText.updateHitbox();
      levelTitleText.x = W - (levelTitleText.width + Math.max(10, notch));
      topGroup.add(levelTitleText);

      addWidget(topGroup, 0, -48, 0.0, 0.30 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Story top bar skipped: $e');

    // 2) 曲目列表文本（`updateText()` 同一公式）。
    try
    {
      var trackText:String = '曲目\n';
      try trackText += level.getSongDisplayNames(diffId).join('\n') catch (e:Dynamic) {}
      final tracklistText:FlxText = new FlxText(0, bgY + bgHeight + 100, 0, trackText, 32);
      tracklistText.setFormat(Paths.UI_FONT_PATH, 32);
      tracklistText.alignment = FlxTextAlign.CENTER;
      tracklistText.color = 0xFFE55777;
      tracklistText.updateHitbox();
      tracklistText.screenCenter(FlxAxes.X);
      tracklistText.x -= (W * 0.33);

      addWidget(tracklistText, -80, 0, 0.03 * speedMul, 0.32 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Story tracklist skipped: $e');

    // 3) 周标题 Logo 列（真实 `LevelTitle`，`repositionTitles` 同一公式与 alpha）。
    try
    {
      final titlesGroup:FlxTypedGroup<FlxBasic> = new FlxTypedGroup<FlxBasic>();
      final items:Array<LevelTitle> = [];
      for (lid in levelIds)
      {
        final lv:Level = try LevelRegistry.instance.fetchEntry(lid) catch (e:Dynamic) null;
        if (lv == null) continue;
        final lt:LevelTitle = new LevelTitle(0, Std.int(bgY + bgHeight + 10), lv);
        lt.targetY = ((lt.height + 20) * items.length);
        lt.screenCenter(FlxAxes.X);
        titlesGroup.add(lt);
        items.push(lt);
      }

      var curIdx:Int = levelIds.indexOf(levelId);
      if (curIdx >= 0 && curIdx < items.length)
      {
        items[curIdx].targetY = 480;
        var i:Int = 0;
        while (i < curIdx)
        {
          final itemIndex:Int = curIdx - 1 - i;
          final nextItem:LevelTitle = items[itemIndex + 1];
          items[itemIndex].targetY = nextItem.targetY - Math.max(items[itemIndex].height + 20, 125);
          i++;
        }
        i = curIdx + 1;
        while (i < items.length)
        {
          items[i].targetY = items[i - 1].targetY + (items[i - 1].height + 20);
          i++;
        }

        for (j in 0...items.length)
        {
          items[j].y = items[j].targetY;
          items[j].alpha = (j == curIdx) ? 1.0 : 0.6;
        }
      }

      if (items.length > 0) addWidget(titlesGroup, 0, 90, 0.05 * speedMul, 0.34 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Story level titles skipped: $e');

    // 4) 难度选择器（真实 Sparrow 箭头 + 难度贴图/文字回退，与 create + handoff 同一坐标公式）。
    try
    {
      final diffGroup:FlxTypedGroup<FlxBasic> = new FlxTypedGroup<FlxBasic>();
      final useNotch:Bool = Math.max(35, notch) != 35;
      final leftX:Float = W - (useNotch ? (notch + 410) : 410);

      final leftArrow:FlxSprite = new FlxSprite(leftX, 480);
      leftArrow.frames = Paths.getSparrowAtlas('storymenu/ui/arrows');
      leftArrow.animation.addByPrefix('idle', 'leftIdle0');
      leftArrow.animation.play('idle');

      final rightArrow:FlxSprite = new FlxSprite(W - (useNotch ? notch * 1.5 : 35), 480);
      rightArrow.frames = leftArrow.frames;
      rightArrow.animation.addByPrefix('idle', 'rightIdle0');
      rightArrow.animation.play('idle');

      final hasMultiDiff:Bool = diffs != null && diffs.length > 1;
      leftArrow.visible = hasMultiDiff;
      rightArrow.visible = hasMultiDiff;

      final diffObj:FlxSprite = makeStoryDifficultySprite(diffLabel != '' ? diffId : 'normal', leftArrow.x + leftArrow.width + 10, leftArrow.y);
      // 与 buildDifficultySprite + handoff 后的 x/y 一致：x 按 normal 宽居中，y = leftArrow.y + 10 - (h - refH)*0.5
      final refSize:{w:Float, h:Float} = measureStoryDiffSize('normal');
      diffObj.x += (refSize.w - diffObj.width) * 0.5;
      diffObj.y = 480 + 10 - (diffObj.height - refSize.h) * 0.5;
      diffObj.alpha = 1;

      diffGroup.add(leftArrow);
      diffGroup.add(rightArrow);
      diffGroup.add(diffObj);
      addWidget(diffGroup, 90, 0, 0.08 * speedMul, 0.32 * speedMul);
    }
    catch (e:Dynamic) trace('[FlatFlyIn] Story difficulty selector skipped: $e');

    flyTotal += 0.01 * speedMul;
    return widgets.length > 0;
  }

  static function makeStoryDifficultySprite(diff:String, x:Float, y:Float):FlxSprite
  {
    final sprite:FlxSprite = new FlxSprite(x, y);
    final atlasPath:String = Paths.file('images/storymenu/difficulties/${diff}.xml');
    final imgPath:String = Paths.image('storymenu/difficulties/${diff}');
    if (Assets.exists(atlasPath))
    {
      sprite.frames = Paths.getSparrowAtlas('storymenu/difficulties/${diff}');
      sprite.animation.addByPrefix('idle', 'idle0', 24, true);
      if (Preferences.flashingLights) sprite.animation.play('idle');
      sprite.updateHitbox();
      return sprite;
    }
    else if (Assets.exists(imgPath))
    {
      sprite.loadGraphic(imgPath);
      return sprite;
    }
    else
    {
      final label:FlxText = new FlxText(sprite.x, sprite.y, 0, diff.toUpperCase(), 24);
      label.setFormat(Paths.UI_FONT_PATH, 24, FlxColor.WHITE, FlxTextAlign.CENTER);
      label.updateHitbox();
      return label;
    }
  }

  static function measureStoryDiffSize(diff:String):{w:Float, h:Float}
  {
    final tmp:FlxSprite = makeStoryDifficultySprite(diff, -9999, -9999);
    return {w: tmp.width, h: tmp.height};
  }
}
