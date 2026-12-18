package funkin.ui;

import funkin.modding.IScriptedClass.IEventHandler;
import funkin.ui.mainmenu.MainMenuState;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.addons.transition.FlxTransitionableState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import funkin.audio.FunkinSound;
import flixel.util.FlxSort;
import funkin.modding.PolymodHandler;
import funkin.modding.events.ScriptEvent;
import funkin.modding.module.ModuleHandler;
import funkin.util.SortUtil;
import funkin.util.WindowUtil;
import funkin.input.Controls;
import funkin.ui.FullScreenScaleMode;
import funkin.ui.transition.FlatWipe;
import flixel.math.FlxMath;
#if mobile
import funkin.graphics.FunkinCamera;
import funkin.mobile.ui.FunkinHitbox;
import funkin.mobile.input.PreciseInputHandler;
import funkin.mobile.ui.FunkinBackButton;
import funkin.mobile.ui.mainmenu.FunkinOptionsButton;
import funkin.play.notes.NoteDirection;
#end

/**
 * MusicBeatState actually represents the core utility FlxState of the game.
 * It includes functionality for event handling, as well as maintaining BPM-based update events.
 */
@:nullSafety
class MusicBeatState extends FlxTransitionableState implements IEventHandler
{
  var controls(get, never):Controls;

  inline function get_controls():Controls return PlayerSettings.player1.controls;

  public var leftWatermarkText:Null<FlxText> = null;
  public var rightWatermarkText:Null<FlxText> = null;

  public var conductorInUse(get, set):Conductor;

  var _conductorInUse:Null<Conductor>;

  function get_conductorInUse():Conductor
  {
    if (_conductorInUse == null) return Conductor.instance;
    return _conductorInUse;
  }

  function set_conductorInUse(value:Conductor):Conductor
  {
    return _conductorInUse = value;
  }

  public function new()
  {
    if (FullScreenScaleMode.instance != null) FullScreenScaleMode.instance.onMeasurePostAwait();

    super();

    initCallbacks();
  }

  function initCallbacks()
  {
    subStateOpened.add(onOpenSubStateComplete);
    subStateClosed.add(onCloseSubStateComplete);
  }

  #if mobile
  public var hitbox:Null<FunkinHitbox>;
  public var backButton:Null<FunkinBackButton>;
  public var optionsButton:Null<FunkinOptionsButton>;
  public var camControls:Null<FunkinCamera>;

  public function addHitbox(visible:Bool = true, initInput:Bool = true, ?schemeOverride:String, ?directionsOverride:Array<NoteDirection>,
      ?colorsOverride:Array<FlxColor>, ?customScope:String):Void
  {
    if (hitbox != null)
    {
      hitbox.kill();
      remove(hitbox);
      hitbox.destroy();
    }

    if (camControls == null)
    {
      camControls = new FunkinCamera('camControls');
      FlxG.cameras.add(camControls, false);
      camControls.bgColor = 0x0;
    }

    // 第二个参数是 showGradint（渐变背景），别把 directionsOverride 传进去 ——
    // 原来写成三参数，方向/颜色覆盖会整体错位（数组被当成 Bool）。
    hitbox = new FunkinHitbox(schemeOverride, true, directionsOverride, colorsOverride, customScope);
    hitbox.cameras = [camControls];
    hitbox.visible = visible;
    add(hitbox);

    if (initInput) PreciseInputHandler.initializeHitbox(hitbox);
  }

  public function addBackButton(?xPos:Float = 0, ?yPos:Float = 0, ?color:FlxColor = FlxColor.WHITE, ?confirmCallback:Void->Void = null,
      ?restOpacity:Float = 0.3, ?instant:Bool = false):Void
  {
    if (backButton != null) remove(backButton);

    if (camControls == null)
    {
      camControls = new FunkinCamera('camControls');
      FlxG.cameras.add(camControls, false);
      camControls.bgColor = 0x0;
    }

    backButton = new FunkinBackButton(xPos, yPos, color, confirmCallback, restOpacity, instant);
    backButton.cameras = [camControls];
    add(backButton);
  }

  // this should get moved post ui update but this is easier rn lolll
  public function addOptionsButton(?xPos:Float = 0, ?yPos:Float = 0, ?confirmCallback:Void->Void = null, ?instant:Bool = false):Void
  {
    if (optionsButton != null) remove(optionsButton);

    if (camControls == null)
    {
      camControls = new FunkinCamera('camControls');
      FlxG.cameras.add(camControls, false);
      camControls.bgColor = 0x0;
    }

    optionsButton = new FunkinOptionsButton(xPos, yPos, confirmCallback, instant);
    optionsButton.cameras = [camControls];
    add(optionsButton);
  }
  #end

  override function create()
  {
    super.create();

    createWatermarkText();

    Conductor.beatHit.add(this.beatHit);
    Conductor.stepHit.add(this.stepHit);
    dispatchEvent(new ScriptEvent(STATE_CREATE));
  }

  public override function destroy():Void
  {
    super.destroy();

    #if mobile
    if (camControls != null) FlxG.cameras.remove(camControls);
    #end

    Conductor.beatHit.remove(this.beatHit);
    Conductor.stepHit.remove(this.stepHit);
  }

  function handleFunctionControls():Void
  {
    // Emergency exit button.
    if (FlxG.keys.justPressed.F4)
    {
      FlxG.switchState(() -> new MainMenuState());
      WindowUtil.setWindowTitle('Friday Night Funkin\'');
    }
  }

  /**
   * 转场帘幕是否已经在本次 State 里揭开过。
   *
   * 只在第一帧判断一次——`FlatWipe.reveal()` 自己也有 `isHolding()` 守卫，这里是为了避免
   * 每帧都去问一次。
   */
  var curtainChecked:Bool = false;

  override function update(elapsed:Float)
  {
    super.update(elapsed);

    // 跨 State 的帘幕（`FlatWipe.coverState()`）在这里揭开。
    //
    // 选 `update()` 第一帧而不是 `create()` 末尾：`create()` 是在子类的 `super.create()`
    // 里被调用的，那时子类还没 add 完自己的东西（周列表、模组列表、预览网格），
    // 掀开帘子会看到搭到一半的界面。`update()` 只会在 `create()` 完整跑完之后才第一次进来。
    // 没有前置 coverState 时 `isHolding()` 为 false，什么都不做。
    if (!curtainChecked)
    {
      curtainChecked = true;
      if (FlatWipe.isHolding()) FlatWipe.reveal();
    }

    dispatchEvent(new UpdateScriptEvent(elapsed));
  }

  override function onFocus():Void
  {
    super.onFocus();

    dispatchEvent(new FocusScriptEvent(FOCUS_GAINED));
  }

  override function onFocusLost():Void
  {
    super.onFocusLost();

    dispatchEvent(new FocusScriptEvent(FOCUS_LOST));
  }

  function createWatermarkText()
  {
    // Both have an xPos of 0, but a width equal to the full screen.
    // The rightWatermarkText is right aligned, which puts the text in the correct spot.
    // Their xPos is only changed when there's a notch on the device so it doesn't get covered by it.
    leftWatermarkText = new FlxText(funkin.ui.FullScreenScaleMode.gameNotchSize.x, FlxG.height - 18, FlxG.width, '', 12);
    rightWatermarkText = new FlxText(-(funkin.ui.FullScreenScaleMode.gameNotchSize.x), FlxG.height - 18, FlxG.width, '', 12);

    // 100,000 should be good enough.
    leftWatermarkText.zIndex = 100000;
    rightWatermarkText.zIndex = 100000;
    leftWatermarkText.scrollFactor.set(0, 0);
    rightWatermarkText.scrollFactor.set(0, 0);
    leftWatermarkText.setFormat(Paths.UI_FONT_PATH, 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    rightWatermarkText.setFormat(Paths.UI_FONT_PATH, 16, FlxColor.WHITE, RIGHT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);

    add(leftWatermarkText);
    add(rightWatermarkText);
  }

  /** Shared watermark/version-line font: ships CJK glyphs, so Chinese text does not vanish. */
  static final WATERMARK_TEXT_FONT:String = Paths.UI_FONT_PATH;

  // The three bottom-left version lines (main menu only), owned here so the plaque layout
  // lives in one place.
  public var chineseVersionText:Null<FlxText> = null;
  public var versionText:Null<FlxText> = null;
  public var engineVersionText:Null<FlxText> = null;

  /**
   * The translucent grey plaque the version lines sit on.
   */
  public var versionPanel:Null<FlxSprite> = null;

  /// STYLE OF THE VERSION PLAQUE ///
  ///
  /// Semi-transparent grey so the text stays readable on top of the busy `menuBG` artwork
  /// without becoming a solid black box. The light border keeps the edges visible wherever the
  /// background happens to be light too.
  static final VERSION_PANEL_FILL:FlxColor = 0xFF3C3C46;
  static final VERSION_PANEL_BORDER:FlxColor = 0xFFB4B4C8;
  static final VERSION_PANEL_ALPHA:Float = 0.5;
  static final VERSION_PANEL_RADIUS:Float = 8;
  static final VERSION_PANEL_PAD_X:Float = 10;
  static final VERSION_PANEL_PAD_Y:Float = 7;
  static final VERSION_LINE_GAP:Float = 1;

  /**
   * Distance from the bottom/left screen edge to the plaque.
   */
  static final VERSION_PANEL_EDGE:Float = 14;

  /**
   * The fallback height of one version line, used when the text field has not measured yet.
   */
  static final VERSION_LINE_HEIGHT:Float = 20;

  /**
   * Build the bottom-left version plaque: a semi-transparent grey rounded box holding the three
   * version lines, sized to the widest line and pinned to the bottom-left corner.
   *
   * Only the main menu calls this (`MainMenuState.create`); the plaque is the single place the
   * version numbers are shown, so the title screen and the watermark no longer repeat them.
   *
   * Call AFTER the state's background has been added: groups draw in add order and the
   * fullscreen backgrounds would cover anything added earlier. Safe to call repeatedly - the
   * lines are created once, afterwards the plaque is re-measured, redrawn and re-added so it
   * stays above whatever was added in between (the title intro's fullscreen background).
   */
  function createVersionTexts():Void
  {
    var cnText:FlxText;
    var fnfText:FlxText;
    var engineText:FlxText;

    if (chineseVersionText == null || versionText == null || engineVersionText == null)
    {
      // `Constants.VERSION` already carries the `v` prefix; `CN_VERSION` does not.
      var cnLabel:String = 'Funkin加强中文版 v' + funkin.util.Constants.CN_VERSION;
      #if FEATURE_DEBUG_FUNCTIONS
      cnLabel += ' · 测试版';
      #end

      // Same shape as `createWatermarkText`: fieldWidth = full screen, size set by `setFormat`.
      cnText = new FlxText(funkin.ui.FullScreenScaleMode.gameNotchSize.x, 0, FlxG.width, cnLabel, 16);
      fnfText = new FlxText(funkin.ui.FullScreenScaleMode.gameNotchSize.x, 0, FlxG.width, 'Friday Night Funkin ' + funkin.util.Constants.VERSION, 16);
      engineText = new FlxText(funkin.ui.FullScreenScaleMode.gameNotchSize.x, 0, FlxG.width, 'Micro Engine v' + funkin.util.Constants.ENGINE_VERSION, 16);

      for (text in [cnText, fnfText, engineText])
      {
        // 底板已经提供了对比度，描边只会让 16px 的小字发糊，所以只留纯白字。
        text.setFormat(WATERMARK_TEXT_FONT, 16, FlxColor.WHITE, flixel.text.FlxText.FlxTextAlign.LEFT);
        text.scrollFactor.set(0, 0);
        text.zIndex = 100000;
      }

      chineseVersionText = cnText;
      versionText = fnfText;
      engineVersionText = engineText;
    }
    else
    {
      // The condition above guarantees all three exist; null safety cannot track that pattern.
      cnText = cast chineseVersionText;
      fnfText = cast versionText;
      engineText = cast engineVersionText;
    }

    // Top to bottom: 中文版 -> FNF -> 引擎。Most relevant version first.
    var lines:Array<FlxText> = [cnText, fnfText, engineText];

    var textX:Float = funkin.ui.FullScreenScaleMode.gameNotchSize.x + VERSION_PANEL_EDGE;
    var contentWidth:Float = 0;
    var contentHeight:Float = 0;

    for (i in 0...lines.length)
    {
      var line:FlxText = lines[i];
      line.x = textX;

      // `FlxText.width` is the field width (a whole screen here), so the width the string itself
      // needs is what the plaque has to fit around; both live on the underlying `TextField`.
      contentWidth = Math.max(contentWidth, line.textField.textWidth);
      contentHeight += Math.max(line.textField.textHeight, VERSION_LINE_HEIGHT);
      if (i > 0) contentHeight += VERSION_LINE_GAP;
    }

    var panelWidth:Float = Math.ceil(Math.max(contentWidth, 60) + VERSION_PANEL_PAD_X * 2);
    var panelHeight:Float = Math.ceil(contentHeight + VERSION_PANEL_PAD_Y * 2);
    var panelX:Float = textX - VERSION_PANEL_PAD_X;
    var panelY:Float = FlxG.height - VERSION_PANEL_EDGE - panelHeight;

    var panel:FlxSprite = versionPanel ?? new FlxSprite();
    versionPanel = panel;

    // `FlxSpriteUtil.beginDraw` clears the sprite first, so the fill and the border have to be a
    // single call: drawing them one after another would wipe the fill.
    panel.makeGraphic(Std.int(panelWidth), Std.int(panelHeight), FlxColor.TRANSPARENT);
    FlxSpriteUtil.drawRoundRect(panel, 1, 1, panelWidth - 2, panelHeight - 2, VERSION_PANEL_RADIUS, VERSION_PANEL_RADIUS, VERSION_PANEL_FILL,
      {thickness: 2, color: VERSION_PANEL_BORDER});
    panel.setPosition(panelX, panelY);
    panel.alpha = VERSION_PANEL_ALPHA;
    panel.scrollFactor.set(0, 0);
    panel.zIndex = 99999;

    var lineY:Float = panelY + VERSION_PANEL_PAD_Y;
    for (line in lines)
    {
      line.y = lineY;
      lineY += Math.max(line.textField.textHeight, VERSION_LINE_HEIGHT) + VERSION_LINE_GAP;
    }

    // Draw order: plaque below, the lines on top of it. `add` refuses to re-position an existing
    // member, so everything is removed first.
    remove(panel);
    add(panel);
    for (text in lines)
    {
      remove(text);
      add(text);
    }
  }

  public function dispatchEvent(event:ScriptEvent)
  {
    ModuleHandler.callEvent(event);
  }

  // ---- 菜单节拍 bump ----
  // 音乐类菜单（标题/主菜单/Freeplay/故事/设置）按歌曲 BPM 每拍把主相机 zoom 抬高一点，
  // 再在帧间平滑衰减回基准，形成 PlayState 同款的"呼吸"手感。
  // 脉冲大小同时受**音量**（`MusicLevel` 实测的音乐响度）与 **BPM** 影响，见 `funkin.ui.MenuBump`。
  // 打开方式：menuBumpEnabled = true，beatHit 里调 menuBumpBeat()，update 里调 updateMenuBump()。
  // 强度档位由设置里的「节拍跳动」（Preferences.menuBumpIntensity）控制。
  public var menuBumpEnabled:Bool = false;
  /** 场景级强度系数（故事模式/设置界面用 0.5，其余 1.0）。 */
  public var menuBumpScale:Float = 1.0;
  /** zoom 衰减回的基准值。 */
  public var menuBumpBaseZoom:Float = 1.0;

  /** 在 beatHit 覆写里调用：给主相机一个向上的 zoom 脉冲。 */
  public function menuBumpBeat():Void
  {
    if (!menuBumpEnabled) return;
    // 音乐没在放（切歌间隙/静音）时不打拍子。
    if (FlxG.sound.music == null || !FlxG.sound.music.playing) return;

    MenuBump.beat(menuBumpScale, conductorInUse);
  }

  /** 在 update 覆写里调用：按音量与 BPM 衰减 zoom，落回基准值。 */
  public function updateMenuBump(elapsed:Float):Void
  {
    if (!menuBumpEnabled) return;

    MenuBump.update(elapsed, menuBumpBaseZoom, menuBumpScale);
  }

  function reloadAssets()
  {
    PolymodHandler.forceReloadAssets();

    // Create a new instance of the current state, so old data is cleared.
    FlxG.resetState();
  }

  public function stepHit():Bool
  {
    var event = new SongTimeScriptEvent(SONG_STEP_HIT, conductorInUse.currentBeat, conductorInUse.currentStep);

    dispatchEvent(event);

    if (event.eventCanceled) return false;

    return true;
  }

  public function beatHit():Bool
  {
    var event = new SongTimeScriptEvent(SONG_BEAT_HIT, conductorInUse.currentBeat, conductorInUse.currentStep);

    dispatchEvent(event);

    if (event.eventCanceled) return false;

    return true;
  }

  /**
   * Refreshes the state, by redoing the render order of all sprites.
   * It does this based on the `zIndex` of each prop.
   */
  public function refresh()
  {
    sort(SortUtil.byZIndex, FlxSort.ASCENDING);
  }

  @:nullSafety(Off)
  override function startOutro(onComplete:() -> Void):Void
  {
    var event = new StateChangeScriptEvent(STATE_CHANGE_BEGIN, null, true);

    dispatchEvent(event);

    if (event.eventCanceled)
    {
      return;
    }
    else
    {
      FunkinSound.stopAllAudio();

      onComplete();
    }
  }

  public override function openSubState(targetSubState:FlxSubState):Void
  {
    var event = new SubStateScriptEvent(SUBSTATE_OPEN_BEGIN, targetSubState, true);

    dispatchEvent(event);

    if (event.eventCanceled) return;

    super.openSubState(targetSubState);
  }

  function onOpenSubStateComplete(targetState:FlxSubState):Void
  {
    dispatchEvent(new SubStateScriptEvent(SUBSTATE_OPEN_END, targetState, true));
  }

  public override function closeSubState():Void
  {
    var event = new SubStateScriptEvent(SUBSTATE_CLOSE_BEGIN, this.subState, true);

    dispatchEvent(event);

    if (event.eventCanceled) return;

    super.closeSubState();
  }

  function onCloseSubStateComplete(targetState:FlxSubState):Void
  {
    dispatchEvent(new SubStateScriptEvent(SUBSTATE_CLOSE_END, targetState, true));
  }
}
