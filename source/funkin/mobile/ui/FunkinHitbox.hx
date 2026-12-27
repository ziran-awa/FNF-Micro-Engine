package funkin.mobile.ui;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import flixel.input.actions.FlxActionInput;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxPoint;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxDestroyUtil;
import flixel.util.FlxSignal;
import funkin.graphics.shaders.HSVShader;
import funkin.graphics.FunkinSprite;
import funkin.mobile.input.ControlsHandler;
import funkin.mobile.input.VirtualKeys;
import funkin.play.notes.NoteDirection;
import funkin.save.Save;
import funkin.save.Save.SaveDataMobileCustomButton;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Matrix;
import openfl.Vector;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.play.notes.notestyle.NoteStyle;
import funkin.data.animation.AnimationData;
import funkin.util.assets.FlxAnimationUtil;
import funkin.ui.FullScreenScaleMode;

enum FunkinHintAlphaStyle
{
  INVISIBLE_TILL_PRESS;
  VISIBLE_TILL_PRESS;
  /**
   * source-nf `FlxHitbox.createHint()` 的做法：onDown/onUp 直接改 `alpha`，不跑补间。
   * 按下与松开都在当帧生效，多指快速连打时不会互相吃掉 tween。
   */
  INSTANT_TILL_PRESS;
}

/**
 * The `FunkinHint` class represents a button with HSV color properties, allowing hue and saturation adjustments.
 */
@:nullSafety
class FunkinHint extends FunkinButton
{
  /**
   * A map defining different alpha styles for hint visibility during press and release states.
   *
   * Each style is represented as a key with an associated array of two alpha values:
   * - The first value corresponds to the alpha when the hint is pressed.
   * - The second value corresponds to the alpha when the hint is not pressed.
   * - The third value corresponds to the duratuon it'll take to tween between the two values.
   */
  static final HINT_ALPHA_STYLE:Map<FunkinHintAlphaStyle,
    Array<Float>> = [INVISIBLE_TILL_PRESS => [0.3, 0.00001, 0.01], VISIBLE_TILL_PRESS => [0.4, 0.2, 0.08],
      INSTANT_TILL_PRESS => [0.5, 0.00001, 0]];

  /**
   * Indicates whether the hint is pixel.
   */
  public var isPixel:Bool = false;

  /**
   * The direction of the note associated with the button.
   */
  var noteDirection:NoteDirection;

  /**
   * 自定义按键的映射字符串（`note:left` / `key:SPACE`）。内置方案的按键留空。
   *
   * `ControlsHandler.setupHitbox()` 靠它判断该不该把这个按键绑到某个音符方向：映射成键盘键的
   * 自定义按钮只合成键盘事件，绝不能顺带把「左」也按下去。
   */
  public var map:String = '';

  /**
   * 这个按键是否应该参与音符方向的绑定（内置按键 / 映射成方向的按键）。
   */
  public var mapsToNote(get, never):Bool;

  function get_mapsToNote():Bool
  {
    return map == null || map.length == 0 || VirtualKeys.isNoteMap(map);
  }

  /**
   * The label associated with the button.
   */
  var label:Null<FunkinSprite>;

  /**
   * The tween used to animate the alpha changes of the button.
   */
  var labelAlphaTween:Null<FlxTween>;

  /**
   * The HSV shader used to adjust the hue and saturation of the button.
   */
  var hsvShader:HSVShader;

  /**
   * The tween used to animate the alpha changes of the button.
   */
  var alphaTween:Null<FlxTween>;

  var followTarget:Null<FunkinSprite>;

  var followTargetSize:Bool = false;

  /**
   * The alpha style in use, kept so `applyAlphaMultiplier` can recompute the resting alpha.
   */
  var alphaStyle:FunkinHintAlphaStyle = VISIBLE_TILL_PRESS;

  /**
   * Player-configured opacity multiplier, applied on top of the style's own alphas.
   */
  var alphaMultiplier:Float = 1.0;

  /**
   * 键盘键帽模式：>= 0 时，label 始终保持这个 alpha（再乘玩家的透明度设置），
   * 不参与主图那种「静止隐藏 / 按下显现」的渐隐逻辑。
   * 默认 -1 = 老行为。Hitbox 方案用它让四个键帽一直看得见。
   */
  public var labelRestAlpha:Float = -1;

  /**
   * Unscaled artwork size, captured once so the layout can be recomputed any number of times.
   */
  var baseWidth:Float = 0;
  var baseHeight:Float = 0;
  var labelBaseWidth:Float = 0;
  var labelBaseHeight:Float = 0;

  /**
   * Unscaled hit area. The touch test runs against these, so they have to scale with the artwork
   * or the visible button and the clickable zone would drift apart.
   */
  var basePolygon:Null<Array<Float>> = null;
  var baseRadius:Float = 0;

  /**
   * Creates a new `FunkinHint` object.
   *
   * @param x The x position of the button.
   * @param y The y position of the button.
   * @param noteDirection The direction of the note the button represents (e.g. left, right).
   * @param label An graphic to display as the label on the button.
   */
  public function new(x:Float, y:Float, noteDirection:NoteDirection, label:Null<FlxGraphic>):Void
  {
    super(x, y);

    this.noteDirection = noteDirection;

    if (label != null)
    {
      this.label = new FunkinSprite(x, y);
      this.label.loadGraphic(label);
    }

    hsvShader = new HSVShader();
    hsvShader.hue = 1.0;
    hsvShader.saturation = 1.0;
    hsvShader.value = 1.0;
    shader = hsvShader;
  }

  /**
   * Initializes alpha tween animations for the button.
   *
   * @param style The alpha style to use.
   */
  public function initTween(style:FunkinHintAlphaStyle):Void
  {
    alphaStyle = style;

    final hintAlpha:Null<Array<Float>> = HINT_ALPHA_STYLE.get(style);
    final swapValues:Bool = style == VISIBLE_TILL_PRESS;

    if (hintAlpha == null || hintAlpha.length < 2) return;

    function createTween(targetAlpha:Float, transitionTime:Float, isPressed:Bool):Void
    {
      alphaTween?.cancel();
      if (label != null) labelAlphaTween?.cancel();

      final labelTarget:Float = labelRestAlpha >= 0
        ? labelRestAlpha * alphaMultiplier
        : ((hintAlpha[0] + hintAlpha[1]) - targetAlpha) * alphaMultiplier;

      // source-nf 的 FlxHitbox 就是直接赋 alpha。transitionTime == 0 时走同一条路，
      // 不再创建 tween（flixel 对 0 时长补间的行为在各版本间不一致）。
      if (transitionTime <= 0)
      {
        alpha = targetAlpha * alphaMultiplier;
        if (label != null) label.alpha = labelTarget;
        return;
      }

      // `alphaMultiplier` is read here, not captured, so a later opacity change still applies to
      // presses/releases that happen after it.
      alphaTween = FlxTween.tween(this, {alpha: targetAlpha * alphaMultiplier}, transitionTime, {ease: FlxEase.circInOut});

      if (label != null)
      {
        labelAlphaTween = FlxTween.tween(label, {alpha: labelTarget}, transitionTime, {ease: FlxEase.circInOut});
      }
    }

    onDown.add(createTween.bind(hintAlpha[swapValues ? 1 : 0], hintAlpha[2], true));
    onUp.add(createTween.bind(hintAlpha[swapValues ? 0 : 1], hintAlpha[2], false));
    onOut.add(createTween.bind(hintAlpha[swapValues ? 0 : 1], hintAlpha[2], false));

    alpha = hintAlpha[swapValues ? 0 : 1] * alphaMultiplier;

    if (label != null && hintAlpha != null) label.alpha = (labelRestAlpha >= 0 ? labelRestAlpha : hintAlpha[0]) * alphaMultiplier;
  }

  /**
   * Remember the artwork size and hit area, so `applyLayout()` can rescale from the original
   * values instead of compounding every time the player drags a slider.
   *
   * Must be called once, right after the hint has been given its graphic.
   */
  public function captureBaseLayout():Void
  {
    baseWidth = frameWidth;
    baseHeight = frameHeight;
    basePolygon = polygon == null ? null : polygon.copy();
    baseRadius = radius;

    if (label != null)
    {
      labelBaseWidth = label.width;
      labelBaseHeight = label.height;
    }
  }

  /**
   * Move the button and scale its artwork, keeping the touch area in sync.
   *
   * @param x The new x position.
   * @param y The new y position.
   * @param scale Scale relative to the captured base layout (1 = as authored by the scheme).
   */
  public function applyLayout(x:Float, y:Float, scale:Float):Void
  {
    final targetScale:Float = scale <= 0 ? 1.0 : scale;

    if (baseWidth > 0 && baseHeight > 0)
    {
      // `setGraphicSize` derives its own scale from the frame, so calling it again with the same
      // number is idempotent - no drift while a slider is being dragged.
      setGraphicSize(Std.int(baseWidth * targetScale), Std.int(baseHeight * targetScale));
      updateHitbox();

      if (label != null && labelBaseWidth > 0 && labelBaseHeight > 0)
      {
        label.setGraphicSize(Std.int(labelBaseWidth * targetScale), Std.int(labelBaseHeight * targetScale));
        label.updateHitbox();
      }
    }

    if (basePolygon != null && basePolygon.length >= 6)
    {
      var scaled:Array<Float> = [];
      for (vertex in basePolygon)
      {
        scaled.push(vertex * targetScale);
      }
      polygon = scaled;
    }

    if (baseRadius > 0) radius = baseRadius * targetScale;

    setPosition(x, y);
  }

  /**
   * Apply the player's opacity on top of the current alpha style.
   * `0` hides the button while keeping its touch zone alive.
   */
  public function applyAlphaMultiplier(multiplier:Float):Void
  {
    alphaMultiplier = multiplier.clamp(0, 1);

    final hintAlpha:Null<Array<Float>> = HINT_ALPHA_STYLE.get(alphaStyle);
    if (hintAlpha == null || hintAlpha.length < 2)
    {
      alpha = alphaMultiplier;
      if (label != null) label.alpha = alphaMultiplier;
      return;
    }

    final swapValues:Bool = alphaStyle == VISIBLE_TILL_PRESS;
    alphaTween?.cancel();
    alpha = hintAlpha[swapValues ? 0 : 1] * alphaMultiplier;

    if (label != null)
    {
      labelAlphaTween?.cancel();
      label.alpha = (labelRestAlpha >= 0 ? labelRestAlpha : hintAlpha[0]) * alphaMultiplier;
    }
  }

  /**
   * Makes the hitbox follow the specified sprite.
   *
   * @param sprite The FunkinSprite instance that the hitbox should follow.
   * @param followTargetSize A boolean indicating whether the hitbox should adjust to the target's size. Default is true.
   */
  public function follow(sprite:FunkinSprite, followTargetSize:Bool = true):Void
  {
    this.followTargetSize = followTargetSize;
    followTarget = sprite;
  }

  /**
   * Desaturates the button, setting its saturation to 0.2.
   */
  public function desaturate():Void
  {
    hsvShader.saturation = 0.2;
  }

  /**
   * Sets the hue of the button.
   *
   * @param hue The new hue value.
   */
  public function setHue(hue:Float):Void
  {
    hsvShader.hue = hue;
  }

  public override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (followTarget != null)
    {
      final widthMultiplier:Float = isPixel ? 1.35 : 1.35;
      final heightMultiplier:Float = 8;

      final xOffset:Float = isPixel ? 43.265 : 0;
      final yOffset:Float = isPixel ? 57.65 : 0;

      // TODO: THIS feels off when playing on regular notes but it's fine for pixel notes? Hard to explain needs more testing
      if (followTargetSize)
      {
        setSize(followTarget.width * widthMultiplier + (isPixel ? 93.05 : 0), followTarget.height * heightMultiplier + (isPixel ? 118 : 0));
      }

      setPosition((followTarget.x - (followTarget.width * ((widthMultiplier - 1) / 2))) - xOffset, (followTarget.y - 220) - yOffset);
    }
  }

  public override function draw():Void
  {
    super.draw();

    if (label != null && label.visible)
    {
      label.cameras = _cameras;
      label.draw();
    }
  }

  #if FLX_DEBUG
  public override function drawDebug():Void
  {
    super.drawDebug();

    if (label != null) label.drawDebug();
  }
  #end

  /**
   * Cleans up memory used by the `FunkinHint`.
   */
  public override function destroy():Void
  {
    if (alphaTween != null) alphaTween = FlxDestroyUtil.destroy(alphaTween);

    if (labelAlphaTween != null) labelAlphaTween = FlxDestroyUtil.destroy(labelAlphaTween);

    if (label != null) label = FlxDestroyUtil.destroy(label);

    super.destroy();
  }

  override function set_x(v:Float):Float
  {
    super.set_x(v);

    if (label != null) label.x = x;

    return x;
  }

  override function set_y(v:Float):Float
  {
    super.set_y(v);

    if (label != null) label.y = y;

    return y;
  }
}

enum abstract FunkinHitboxControlSchemes(String) from String to String
{
  var FourLanes = 'Four Lanes';
  var DoubleThumbTriangle = 'Double Thumb Triangle';
  var DoubleThumbSquare = 'Double Thumb Square';
  var DoubleThumbDPad = 'Double Thumb DPad';
  var Arrows = 'Arrows';
  /**
   * 经典 hitbox：四块贴边的透明大判定区，区域中央只画一个键盘键帽。
   * 键帽内容取自玩家为该方向绑定的四个箭头键，其它绑定（WASD 等）不显示。
   */
  var Hitbox = 'Hitbox';
  /**
   * 玩家自定义：按键全部由玩家自己添加、摆放、映射（含任意键盘键）。
   */
  var Custom = 'Custom';
}

/**
 * This class represents a zone with four buttons, designed to be easily customizable in layout.
 */
@:nullSafety
class FunkinHitbox extends FlxTypedSpriteGroup<FunkinHint>
{
  /**
   * Indicates whether the hitbox is pixel.
   */
  public var isPixel(default, set):Bool = false;

  /**
   * A `FlxTypedSignal` that triggers every time a button is pressed.
   */
  public var onHintDown:FlxTypedSignal<FunkinHint->Void> = new FlxTypedSignal<FunkinHint->Void>();

  /**
   * A `FlxTypedSignal` that triggers every time a button is released.
   */
  public var onHintUp:FlxTypedSignal<FunkinHint->Void> = new FlxTypedSignal<FunkinHint->Void>();

  /**
   * The list of tracked inputs for the hitbox.
   */
  var trackedInputs:Array<FlxActionInput> = [];

  /**
   * Default resting opacity of the buttons, used when the save file has no value yet.
   */
  public static final DEFAULT_OPACITY:Float = 0.7;

  /**
   * The scheme this hitbox was built with.
   */
  public var schemeName:String = FunkinHitboxControlSchemes.Arrows;

  /**
   * 自定义方案按键的显示范围过滤（见构造器 `customScope` 参数）：
   * `'game'` 只显示「仅游戏内」的键（默认，PlayState 语义），`'global'` 只显示全局键，
   * `'all'` 不过滤（设置里的方案预览）。「全局」按键平时由 `VirtualCustomButtons` 渲染。
   */
  public var customButtonScope:String = Preferences.CUSTOM_BUTTON_SCOPE_GAME;

  /**
   * 等价 source-nf `MobileControls.current` / `CurrentManager`：不管当前是哪个按键方案，
   * 都能按方向拿到对应的那一个 hint，调用方不用自己去遍历 `members`。
   */
  public var current(default, null):Null<FunkinHitboxCurrent> = null;

  /**
   * The position each button was authored at, so the player's offsets can be applied relative to
   * the scheme instead of stacking on top of the previous application.
   */
  var basePositions:Array<FlxPoint> = [];

  /**
   * 桌面端（`virtual_controls` 但没有 `mobile`）不会构造 `FunkinHitbox` —— 按键布局由
   * `CustomControlsSubState` 自己的预览绘制，所以这里只需要一个空壳让类能编译过。
   */
  #if (!mobile && virtual_controls)
  public function new(?schemeOverride:String, ?showGradint:Bool = true, ?directionsOverride:Array<NoteDirection>, ?colorsOverride:Array<FlxColor>,
      ?customScope:String):Void
  {
    super();

    schemeName = (schemeOverride == null || schemeOverride.length == 0) ? Preferences.controlsScheme : schemeOverride;
    customButtonScope = (customScope == null || customScope.length == 0) ? Preferences.CUSTOM_BUTTON_SCOPE_GAME : customScope.toLowerCase();
    current = new FunkinHitboxCurrent(this);
  }
  #else
  /**
   * Creates a new `FunkinHitbox` object.
   *
   * @param customScope 自定义方案按键的显示范围过滤：`'game'`（默认，仅游戏内）、`'global'`、
   *        或 `'all'`（预览界面用，不过滤）。
   */
  public function new(?schemeOverride:String, ?showGradint:Bool = true, ?directionsOverride:Array<NoteDirection>, ?colorsOverride:Array<FlxColor>,
      ?customScope:String):Void
  {
    super();

    customButtonScope = (customScope == null || customScope.length == 0) ? Preferences.CUSTOM_BUTTON_SCOPE_GAME : customScope.toLowerCase();

    final hintsColors:Array<FlxColor> = (colorsOverride == null || colorsOverride.length == 0) ? [0xFFC34B9A, 0xFF00FFFF, 0xFF12FB06, 0xFFF9393F] : colorsOverride;
    final hintsNoteDirections:Array<NoteDirection> = (directionsOverride == null || directionsOverride.length == 0) ? [NoteDirection.LEFT, NoteDirection.DOWN, NoteDirection.UP, NoteDirection.RIGHT] : directionsOverride;

    #if mobile
    final controlsScheme:String = (schemeOverride == null || schemeOverride.length == 0) ? Preferences.controlsScheme : schemeOverride;
    schemeName = controlsScheme;

    switch (controlsScheme)
    {
      case FunkinHitboxControlSchemes.FourLanes:
        final hintWidth:Int = Math.floor(FlxG.width / hintsNoteDirections.length);
        final hintHeight:Int = FlxG.height;

        for (i in 0...hintsNoteDirections.length)
        {
          add(createHintLane(i * hintWidth, 0, hintsNoteDirections[i % hintsNoteDirections.length], hintWidth, hintHeight,
            hintsColors[i % hintsColors.length], true, showGradint));
        }
      case FunkinHitboxControlSchemes.DoubleThumbTriangle:
        final screenHalf:Int = Math.floor(FlxG.width / 2);

        for (i in 0...2)
        {
          final xOffset:Int = (i == 1) ? screenHalf : 0;

          add(createHintTriangle(xOffset, 0, hintsNoteDirections[0], Math.floor(FlxG.width / 4), FlxG.height, hintsColors[0], showGradint));
          add(createHintTriangle(xOffset, FlxG.height / 2, hintsNoteDirections[1], Math.floor(FlxG.width / 2), Math.floor(FlxG.height / 2), hintsColors[1],
            showGradint));
          add(createHintTriangle(xOffset, 0, hintsNoteDirections[2], Math.floor(FlxG.width / 2), Math.floor(FlxG.height / 2), hintsColors[2], showGradint));
          add(createHintTriangle(xOffset + Math.floor(FlxG.width / 4), 0, hintsNoteDirections[3], Math.floor(FlxG.width / 4), FlxG.height, hintsColors[3],
            showGradint));
        }
      case FunkinHitboxControlSchemes.DoubleThumbSquare:
        final screenHalf:Int = Math.floor(FlxG.width / 2);

        final hintWidth:Int = Math.floor((FlxG.width / hintsNoteDirections.length) / 2);
        final hintHeight:Int = FlxG.height;

        final boxWidth:Int = Math.floor(hintWidth * 2);
        final boxHeight:Int = Math.floor(hintHeight / 2);

        for (i in 0...2)
        {
          final xOffset:Int = (i == 1) ? screenHalf : 0;

          for (j in 0...hintsNoteDirections.length)
          {
            if (j == 1 || j == 2)
            {
              add(createHintLane(xOffset + hintWidth, (j == 1) ? boxHeight : 0, hintsNoteDirections[j], boxWidth, boxHeight,
                hintsColors[j % hintsColors.length], false, showGradint));
            }
            else
            {
              add(createHintLane(xOffset + (j == 0 ? 0 : hintWidth + boxWidth), 0, hintsNoteDirections[j], hintWidth, hintHeight,
                hintsColors[j % hintsColors.length], false, showGradint));
            }
          }
        }
      case FunkinHitboxControlSchemes.DoubleThumbDPad:
        final hintSize:Int = 75;
        final outlineThickness:Int = 5;
        final hintsAngles:Array<Float> = [Math.PI, Math.PI / 2, Math.PI * 1.5, 0];
        final hintsZoneRadius:Int = 115;

        for (i in 0...2)
        {
          for (j in 0...hintsAngles.length)
          {
            final x:Float = ((i == 1) ? FlxG.width - (hintSize * 4) : hintSize * 2) + Math.cos(hintsAngles[j]) * hintsZoneRadius;
            final y:Float = (FlxG.height - (hintSize * 3.75)) + Math.sin(hintsAngles[j]) * hintsZoneRadius;

            add(createHintCircle(i == 0 ? x + FullScreenScaleMode.gameNotchSize.x : x - FullScreenScaleMode.gameNotchSize.x, y,
              hintsNoteDirections[j % hintsNoteDirections.length], hintSize, outlineThickness, hintsColors[j % hintsColors.length]));
          }
        }
      case FunkinHitboxControlSchemes.Hitbox:
        // 经典 hitbox：四块贴边的大判定区，不画彩色条，只在每块中央显示一个键帽。
        // 键帽是这个方案唯一的视觉提示，所以「显示按键」关掉时四块会完全透明。
        final hitboxLaneWidth:Int = Math.floor(FlxG.width / hintsNoteDirections.length);
        for (i in 0...hintsNoteDirections.length)
        {
          final direction:NoteDirection = hintsNoteDirections[i % hintsNoteDirections.length];
          add(createHintBox(i * hitboxLaneWidth, 0, direction, hitboxLaneWidth, FlxG.height,
            hintsColors[i % hintsColors.length], boundArrowLabel(direction)));
        }
      case FunkinHitboxControlSchemes.Arrows:
        final hintWidth:Int = 146;
        final hintHeight:Int = 149;
        final noteSpacing:Int = 80;

        final xPos:Int = Math.floor((FlxG.width - (hintWidth + noteSpacing) * hintsNoteDirections.length) / 2);
        final yPos:Int = Math.floor(FlxG.height - hintHeight * 2 - 24);

        for (i in 0...hintsNoteDirections.length)
        {
          add(createHintTransparentNote(xPos + i * hintWidth + noteSpacing * i, yPos, hintsNoteDirections[i % hintsNoteDirections.length], hintWidth,
            hintHeight));
        }
      case FunkinHitboxControlSchemes.Custom:
        // 玩家自己摆的按键：位置按屏幕比例存，映射可以是四方向，也可以是任意键盘键。
        // 每个键带显示范围（scope）：'game' 只进歌显示（就是本类），'global' 由
        // `VirtualCustomButtons` 在菜单等界面渲染；本类按构造参数过滤。
        for (entry in Preferences.getCustomButtons())
        {
          if (!matchesCustomScope(entry.scope)) continue;
          add(createHintCustom(entry));
        }
    }
    #end

    scrollFactor.set();

    // Remember what the scheme laid out, then let the player's saved customisation move it.
    captureBasePositions();

    ControlsHandler.setupHitbox(PlayerSettings.player1.controls, this, trackedInputs);

    #if mobile
    applyCustomisation();
    #end

    current = new FunkinHitboxCurrent(this);
  }
  #end

  /**
   * Record where every button currently sits, and its unscaled artwork/hit area.
   */
  function captureBasePositions():Void
  {
    basePositions = [];

    forEachOfType(FunkinHint, function(hint:FunkinHint):Void
    {
      hint.captureBaseLayout();
      basePositions.push(FlxPoint.get(hint.x, hint.y));
    });
  }

  /**
   * Apply the player's hitbox customisation (position, scale, per-button tweaks, opacity).
   *
   * Runs from the constructor, and again whenever the settings page changes a value. Everything is
   * computed from `basePositions` rather than from the current values, so calling it repeatedly is
   * safe and never accumulates drift.
   *
   * The `Arrows` scheme is excluded from the layout work: those hints follow the player's strum
   * notes every frame, which would overwrite anything set here. Opacity still applies.
   */
  public function applyCustomisation():Void
  {
    #if mobile
    // `hitboxVisible` only controls the artwork; the touch zones must keep working either way.
    final opacity:Float = Preferences.hitboxVisible ? Preferences.hitboxOpacity : 0.0;
    final globalScale:Float = Preferences.hitboxScale;
    final followsStrumline:Bool = (schemeName == FunkinHitboxControlSchemes.Arrows);
    // 自定义方案的位置就是玩家自己摆的位置；Hitbox 方案是四块贴边全屏区域，
    // 两者再套整体缩放/偏移都会把布局挪走（区域之间会露出缝或直接跑出屏幕）。
    // 它们只吃透明度。
    final customLayout:Bool = (schemeName == FunkinHitboxControlSchemes.Custom
      || schemeName == FunkinHitboxControlSchemes.Hitbox);
    final centerX:Float = FlxG.width * 0.5;
    final centerY:Float = FlxG.height * 0.5;

    var index:Int = 0;
    forEachOfType(FunkinHint, function(hint:FunkinHint):Void
    {
      hint.applyAlphaMultiplier(opacity);

      if (!followsStrumline && !customLayout && index < basePositions.length)
      {
        final base:FlxPoint = basePositions[index];
        // Buttons are numbered left, down, up, right - schemes with two thumbs repeat that cycle,
        // so `index % 4` addresses the same setting for both sides.
        final slot:Int = index % 4;
        final offset:Array<Float> = Preferences.getHitboxButtonOffset(slot);

        final x:Float = centerX + (base.x - centerX) * globalScale + Preferences.hitboxOffsetX + offset[0];
        final y:Float = centerY + (base.y - centerY) * globalScale + Preferences.hitboxOffsetY + offset[1];

        hint.applyLayout(x, y, globalScale * Preferences.getHitboxButtonScale(slot));
      }

      index++;
    });
    #end
  }

  /**
   * 等价 source-nf `MobileControls.updateButtonsColors()`：把四个方向色同步到对应 hint。
   * 默认色板取自 `FlxHitbox.getColor()` 的 4K 回退值（紫 / 青 / 绿 / 红）。
   */
  public function updateButtonsColors(?colors:Null<Array<FlxColor>>):Void
  {
    final palette:Array<FlxColor> = (colors == null || colors.length < 4)
      ? [0xFFC24B99, 0xFF00FFFF, 0xFF12FA05, 0xFFF9393F] : colors;
    final order:Array<NoteDirection> = [NoteDirection.LEFT, NoteDirection.DOWN, NoteDirection.UP, NoteDirection.RIGHT];

    for (i in 0...order.length)
    {
      final hint:Null<FunkinHint> = getFirstHintByDirection(order[i]);
      if (hint != null) hint.color = palette[i];
    }
  }

  public function getFirstHintByDirection(direction:NoteDirection):Null<FunkinHint>
  {
    var result:Null<FunkinHint> = null;
    forEachOfType(FunkinHint, function(hint:FunkinHint):Void
    {
      @:privateAccess
      if (hint.noteDirection == direction) result = hint;
    });

    return result;
  }

  // ========================================================================
  // Hitbox 模式：四块透明大判定区 + 四个键盘键帽
  // ========================================================================

  /** 键帽贴图缓存，按「尺寸 + 键名 + 方向色」复用；`persist = true` 防止跨场景被回收。 */
  static var keycapCache:Map<String, FlxGraphic> = [];
  static var keycapFont:Null<String> = null;
  static var keycapFontEmbedded:Bool = false;

  /**
   * 某个音符方向该显示哪个键帽。
   *
   * 「只显示绑定的四个箭头方向键」：四个区域各至多一个键帽，内容只可能是
   * LEFT / DOWN / UP / RIGHT 这四个箭头键对应的 ← / ↓ / ↑ / →。
   * 从玩家当前的键盘绑定里查该方向，箭头键在就画它；箭头键被解绑（比如只留 WASD）时
   * 返回 null，那块就是纯透明判定区，绝不会拿 WASD 之类的字母键顶上。
   * 因此画出来的键帽永远都是「确实绑定着的箭头方向键」，不会有第五个，也不会有非箭头键。
   */
  static function boundArrowLabel(direction:NoteDirection):Null<String>
  {
    final action:funkin.input.Controls.Action = switch (direction)
    {
      case NoteDirection.DOWN: funkin.input.Controls.Action.NOTE_DOWN;
      case NoteDirection.UP: funkin.input.Controls.Action.NOTE_UP;
      case NoteDirection.RIGHT: funkin.input.Controls.Action.NOTE_RIGHT;
      default: funkin.input.Controls.Action.NOTE_LEFT;
    };

    final arrowKey:FlxKey = switch (direction)
    {
      case NoteDirection.DOWN: FlxKey.DOWN;
      case NoteDirection.UP: FlxKey.UP;
      case NoteDirection.RIGHT: FlxKey.RIGHT;
      default: FlxKey.LEFT;
    };

    try
    {
      final controls:Null<funkin.input.Controls> = funkin.PlayerSettings.player1.controls;
      if (controls != null)
      {
        for (key in controls.getKeysForAction(action))
        {
          if (key == arrowKey) return VirtualKeys.keyLabel(key);
        }
      }
    }
    catch (e:Dynamic) {}

    // 该方向没绑箭头键：不画键帽，保留纯透明判定区。
    return null;
  }

  /** 键帽文字用 MiSans：openfl 的 TextFormat 只认族名，不认资产路径。 */
  static function keycapFontFamily():String
  {
    if (keycapFont != null) return keycapFont;

    keycapFont = funkin.Paths.UI_FONT_FAMILY;
    keycapFontEmbedded = false;

    try
    {
      final font:Null<openfl.text.Font> = openfl.utils.Assets.getFont(funkin.Paths.uiFont());
      if (font != null && font.fontName != null && font.fontName.length > 0)
      {
        keycapFont = font.fontName;
        keycapFontEmbedded = true;
      }
    }
    catch (e:Dynamic) {}

    return keycapFont;
  }

  /**
   * 画一张和判定区同样大的透明图，中央放一个键盘键帽。
   * label 与 hint 同坐标（`FunkinHint.set_x/y` 会同步），所以键帽位置直接算在这张大图里。
   */
  static function createKeycapGraphic(width:Int, height:Int, label:Null<String>, color:FlxColor):Null<FlxGraphic>
  {
    if (width <= 0 || height <= 0) return null;
    // 分开写：Haxe 的 null-safety 不会在 `a == null || a.length` 这种短路里收窄。
    if (label == null) return null;
    final labelText:String = label;
    if (labelText.length == 0) return null;

    final key:String = 'hitbox:keycap:${width}x${height}:${labelText}:${Std.string(color)}';
    final cached:Null<FlxGraphic> = keycapCache.get(key);
    if (cached != null && !cached.isDestroyed) return cached;

    try
    {
      final capW:Int = Std.int(Math.min(width * 0.62, 116));
      final capH:Int = Std.int(Math.min(capW * 0.72, 92));
      final capX:Float = (width - capW) * 0.5;
      // 放在判定区下半部：上半部是判定线附近，键帽压上去会挡音符。
      final capY:Float = height * 0.60;

      final shape:Shape = new Shape();
      shape.graphics.lineStyle(3, 0xFFFFFFFF, 0.85);
      shape.graphics.beginFill(0xFF101422, 0.80);
      shape.graphics.drawRoundRect(capX, capY, capW, capH, 16, 16);
      shape.graphics.endFill();

      // 顶部一条方向色，和四个音符方向一一对应。
      shape.graphics.beginFill(color.rgb, 0.92);
      shape.graphics.drawRoundRect(capX + 8, capY + 8, capW - 16, 6, 3, 3);
      shape.graphics.endFill();

      final data:BitmapData = new BitmapData(width, height, true, 0);
      data.draw(shape, null, null, null, null, true);

      final family:String = keycapFontFamily();
      final fontSize:Int = Std.int(Math.min(capH * 0.55, 46));
      final field:openfl.text.TextField = new openfl.text.TextField();
      field.width = capW;
      field.height = capH;
      field.selectable = false;
      field.text = labelText;
      final format:openfl.text.TextFormat = new openfl.text.TextFormat(family, fontSize, 0xFFFFFFFF, true);
      format.align = openfl.text.TextFormatAlign.CENTER;
      field.defaultTextFormat = format;
      field.embedFonts = keycapFontEmbedded;
      field.setTextFormat(format);
      // 没上屏的 TextField 不会自己排版；读一次 textWidth 触发布局，否则 draw 出来是空白。
      if (field.textWidth > capW) field.wordWrap = true;

      final matrix:Matrix = new Matrix();
      matrix.translate(capX, capY + (capH - fontSize * 1.35) * 0.5);
      data.draw(field, matrix, null, null, null, true);

      final graphic:Null<FlxGraphic> = FlxGraphic.fromBitmapData(data, false, key, false);
      if (graphic != null) graphic.persist = true;
      keycapCache.set(key, graphic);
      return graphic;
    }
    catch (e:Dynamic)
    {
      trace('[FunkinHitbox] 生成键盘键帽失败 ($key): ' + Std.string(e));
      return null;
    }
  }

  /**
   * Hitbox 方案的单块：整块都是触摸区，静止时只看见中央的键帽，按下时整块亮一下方向色。
   */
  function createHintBox(x:Float, y:Float, noteDirection:NoteDirection, width:Int, height:Int,
      color:FlxColor, keyLabel:Null<String>):FunkinHint
  {
    final hint:FunkinHint = new FunkinHint(x, y, noteDirection, createKeycapGraphic(width, height, keyLabel, color));
    // 仿 source-nf `FlxHitbox.createHintGraphic()`: 一张白色描边矩形，再用 `color` 乘上方向色。
    // 白色底是必须的 —— 乘色只能变暗，深色底图染不出方向色。
    hint.loadGraphic(createHintBoxGraphic(width, height));
    hint.color = color;
    hint.onDown.add(onHintDown.dispatch.bind(hint));
    hint.onUp.add(onHintUp.dispatch.bind(hint));
    hint.onOut.add(onHintUp.dispatch.bind(hint));
    // 键帽常亮，不跟着主图一起藏起来；`applyCustomisation()` 也认这个字段。
    hint.labelRestAlpha = 0.92;
    // 按下/松开当帧生效（source-nf 不用补间），快速连打更跟手。
    hint.initTween(INSTANT_TILL_PRESS);
    return hint;
  }

  /**
   * Creates a new `FunkinHint` lane button along side a graphic label with specified properties.
   *
   * @param x The x position of the button.
   * @param y The y position of the button.
   * @param noteDirection The direction of the note the button represents (e.g. left, right).
   * @param width The width of the button.
   * @param height The height of the button.
   * @param id The ID of the button.
   * @param color The color of the button.
   * @return A new `FunkinHint` object.
   */
  function createHintLane(x:Float, y:Float, noteDirection:NoteDirection, width:Int, height:Int, color:FlxColor = 0xFFFFFFFF, label:Bool = true,
      gradient:Bool = true):FunkinHint
  {
    final hint:FunkinHint = new FunkinHint(x, y, noteDirection, label ? createHintLaneLabelGraphic(width, height, Math.floor(height * 0.035), color) : null);
    hint.loadGraphic(createHintLaneGraphic(width, height, color, gradient));
    hint.onDown.add(onHintDown.dispatch.bind(hint));
    hint.onUp.add(onHintUp.dispatch.bind(hint));
    hint.onOut.add(onHintUp.dispatch.bind(hint));
    hint.initTween(INVISIBLE_TILL_PRESS);
    return hint;
  }

  /**
   * Creates a new `FunkinHint` triangle button with specified properties.
   *
   * @param x The x position of the triangle button.
   * @param y The y position of the triangle button.
   * @param noteDirection The direction of the note the button represents (e.g. left, right).
   * @param size The size of the triangle (base length).
   * @param upright A boolean indicating if the triangle is upright (true) or inverted (false).
   * @param id The unique ID of the triangle button.
   * @param color The color of the triangle button (default is white).
   * @return A new `FunkinHint` triangle object.
   */
  function createHintTriangle(x:Float, y:Float, noteDirection:NoteDirection, width:Int, height:Int, color:FlxColor = 0xFFFFFFFF,
      gradient:Bool = true):FunkinHint
  {
    final hint:FunkinHint = new FunkinHint(x, y, noteDirection, null);
    hint.loadGraphic(createHintTriangleGraphic(width, height, noteDirection, color, gradient));
    hint.onDown.add(onHintDown.dispatch.bind(hint));
    hint.onUp.add(onHintUp.dispatch.bind(hint));
    hint.onOut.add(onHintUp.dispatch.bind(hint));
    hint.initTween(INVISIBLE_TILL_PRESS);
    hint.polygon = getTriangleVertices(width, height, noteDirection);
    return hint;
  }

  /**
   * Creates a new `FunkinHint` circular button with specified properties.
   *
   * @param x The x position of the circular button.
   * @param y The y position of the circular button.
   * @param noteDirection The direction of the note the button represents (e.g., left, right).
   * @param radius The radius of the circular button.
   * @param outlineThickness The thickness of the outline for the circle.
   * @param color The color of the circular button (default is white).
   * @return A new `FunkinHint` circular object.
   */
  function createHintCircle(x:Float, y:Float, noteDirection:NoteDirection, radius:Float, outlineThickness:Int, color:FlxColor = 0xFFFFFFFF):FunkinHint
  {
    final hint:FunkinHint = new FunkinHint(x, y, noteDirection, null);
    hint.loadGraphic(createHintCircleGraphic(radius, outlineThickness, color));
    hint.limitToBounds = false;
    hint.radius = radius;
    hint.onDown.add(onHintDown.dispatch.bind(hint));
    hint.onUp.add(onHintUp.dispatch.bind(hint));
    hint.onOut.add(onHintUp.dispatch.bind(hint));
    hint.initTween(VISIBLE_TILL_PRESS);
    return hint;
  }

  /**
   * 自定义按键的半径：以屏幕短边为基准，跟着 `size` 缩放。
   *
   * 用短边而不是宽高分别缩放，竖屏/横屏、手机/平板拿到的按键都能按得着，也不会在超宽屏上被拉成椭圆。
   */
  public static function customButtonRadius(size:Float = 1.0):Float
  {
    final shortSide:Float = Math.min(FlxG.width, FlxG.height);
    final scale:Float = (size <= 0) ? 1.0 : size;
    return Math.max(22.0, shortSide * 0.085 * scale);
  }

  /**
   * 这个按键配置是否落在构造时给定的显示范围里。
   *
   * `customButtonScope == 'all'`（预览）时全部通过；否则按存档里的 scope 精确匹配，
   * 老存档（`null`）按 `'game'` 处理。
   */
  function matchesCustomScope(scope:Null<String>):Bool
  {
    if (customButtonScope == 'all') return true;
    return Preferences.normalizeCustomButtonScope(scope) == customButtonScope;
  }

  /**
   * 用一条玩家配置造出一个自定义按键。
   *
   * 位置存的是归一化坐标（按键中心），这里乘回屏幕尺寸，再按「圆心 → 左上角」摆好 ——
   * `FunkinButton` 的圆形命中测试算的是 `x + width / 2`，摆错半格手指就会觉得"按不准"。
   */
  function createHintCustom(entry:SaveDataMobileCustomButton):FunkinHint
  {
    final map:String = (entry.map == null || entry.map.length == 0) ? VirtualKeys.noteMap(NoteDirection.LEFT) : entry.map;
    final direction:NoteDirection = VirtualKeys.directionOf(map);
    final radius:Float = customButtonRadius(entry.size);
    final centerX:Float = entry.x * FlxG.width;
    final centerY:Float = entry.y * FlxG.height;

    final hint:FunkinHint = createHintCircle(centerX - radius, centerY - radius, direction, radius, Std.int(Math.max(3, radius * 0.09)),
      VirtualKeys.colorOf(map));
    hint.map = map;
    hint.setPosition(centerX - hint.width * 0.5, centerY - hint.height * 0.5);

    if (!VirtualKeys.isNoteMap(map))
    {
      // 键盘映射：合成真实键盘事件，任何读键盘的代码（含 mod 脚本）都能收到。
      final key:FlxKey = VirtualKeys.keyOf(map);
      hint.onDown.add(() -> VirtualKeys.press(key));
      hint.onUp.add(() -> VirtualKeys.release(key));
      hint.onOut.add(() -> VirtualKeys.release(key));
    }

    return hint;
  }

  /**
   * Creates a new `FunkinHint` representing a transparent note corresponding to the note from the scene.
   * @param x The x position of the button.
   * @param y The y position of the button.
   * @param noteDirection The direction of the note the button represents (e.g. left, right).
   * @param width The width of the button.
   * @param height The height of the button.
   * @return A new `FunkinHint` object.
   */
  function createHintTransparentNote(x:Float, y:Float, noteDirection:NoteDirection, width:Int, height:Int):FunkinHint
  {
    final hint:FunkinHint = new FunkinHint(x, y, noteDirection, null);
    hint.alpha = 0;
    hint.setSize(width, height);
    hint.onDown.add(onHintDown.dispatch.bind(hint));
    hint.onUp.add(onHintUp.dispatch.bind(hint));
    hint.onOut.add(onHintUp.dispatch.bind(hint));

    var noteStyle:NoteStyle = NoteStyleRegistry.instance.fetchDefault();
    @:privateAccess
    @:nullSafety(Off)
    {
      hint.frames = Paths.getSparrowAtlas(noteStyle.getStrumlineAssetPath() ?? '', noteStyle.getAssetLibrary(noteStyle.getStrumlineAssetPath(true)));
      FlxAnimationUtil.addAtlasAnimations(hint, noteStyle.getStrumlineAnimationData(noteDirection));
    }

    hint.animation.play('static', true);

    hint.onDown.add(() ->
    {
      hint.animation.play('press', true);
      hint.centerOrigin();
      hint.centerOffsets();
    });

    hint.onUp.add(() ->
    {
      hint.animation.play('static', true);
      hint.centerOrigin();
      hint.centerOffsets();
    });

    hint.onOut.add(() ->
    {
      hint.animation.play('static', true);
      hint.centerOrigin();
      hint.centerOffsets();
    });

    hint.centerOffsets();
    hint.centerOrigin();

    return hint;
  }

  /**
   * Creates a lane graphic for a hint button.
   *
   * @param width The width of the graphic.
   * @param height The height of the graphic.
   * @param baseColor The base color of the graphic.
   * @return A `FlxGraphic` object representing the button graphic.
   */
  /**
   * source-nf `FlxHitbox.createHintGraphic()`：白色 3px 描边 + 极淡填充，交给 `hint.color`
   * 染成方向色。四块静止时几乎全透明，按下才亮起。
   */
  function createHintBoxGraphic(width:Int, height:Int):FlxGraphic
  {
    final shape:Shape = new Shape();
    shape.graphics.lineStyle(3, 0xFFFFFF, 1);
    shape.graphics.beginFill(0xFFFFFF, 0.10);
    // 圆角判定区：比直角框更贴近移动端 / iOS 的圆润风格。
    shape.graphics.drawRoundRect(1.5, 1.5, Math.max(0, width - 3), Math.max(0, height - 3), 16, 16);
    shape.graphics.endFill();

    final graphicData:BitmapData = new BitmapData(width, height, true, 0);
    graphicData.draw(shape, true);
    return FlxGraphic.fromBitmapData(graphicData, false, null, false);
  }

  function createHintLaneGraphic(width:Int, height:Int, baseColor:FlxColor = 0xFFFFFFFF, gradient:Bool = true):FlxGraphic
  {
    final shape:Shape = new Shape();

    if (gradient)
    {
      final matrix:Matrix = new Matrix();
      matrix.createGradientBox(width, height, 0, 0, 0);
      shape.graphics.beginGradientFill(RADIAL, [baseColor.rgb, baseColor.rgb], [0, baseColor.alphaFloat], [60, 255], matrix, PAD, RGB, 0);
    }
    else
    {
      shape.graphics.beginFill(baseColor.rgb, baseColor.alphaFloat);
    }

    shape.graphics.drawRect(0, 0, width, height);
    shape.graphics.endFill();

    final graphicData:BitmapData = new BitmapData(width, height, true, 0);
    graphicData.draw(shape, true);
    return FlxGraphic.fromBitmapData(graphicData, false, null, false);
  }

  function createHintLaneLabelGraphic(width:Int, height:Int, labelHeight:Int, baseColor:FlxColor = 0xFFFFFFFF):FlxGraphic
  {
    final shape:Shape = new Shape();
    shape.graphics.beginFill(0, 0);
    shape.graphics.drawRect(0, 0, width, height);
    shape.graphics.endFill();

    final matrix:Matrix = new Matrix();
    matrix.createGradientBox(width, labelHeight, Math.PI / 2, 0, 0);
    shape.graphics.beginGradientFill(LINEAR, [baseColor.rgb, baseColor.rgb], [baseColor.alphaFloat, 0], [0, 255], matrix);
    shape.graphics.drawRect(0, 0, width, labelHeight);
    shape.graphics.endFill();

    final matrix:Matrix = new Matrix();
    matrix.createGradientBox(width, labelHeight, Math.PI / 2, 0, height - labelHeight);
    shape.graphics.beginGradientFill(LINEAR, [baseColor.rgb, baseColor.rgb], [0, baseColor.alphaFloat], [0, 255], matrix);
    shape.graphics.drawRect(0, height - labelHeight, width, labelHeight);
    shape.graphics.endFill();

    final graphicData:BitmapData = new BitmapData(width, height, true, 0);
    graphicData.draw(shape, true);
    return FlxGraphic.fromBitmapData(graphicData, false, null, false);
  }

  /**
   * Creates a triangle graphic for a hint button.
   *
   * @param size The base length of the triangle.
   * @param upright A boolean indicating if the triangle is upright (true) or inverted (false).
   * @param baseColor The base color of the triangle graphic (default is white).
   * @return A `FlxGraphic` object representing the triangle button graphic.
   */
  function createHintTriangleGraphic(width:Int, height:Int, facing:NoteDirection, baseColor:FlxColor = 0xFFFFFFFF, gradient:Bool = true):FlxGraphic
  {
    final shape:Shape = new Shape();

    if (gradient)
    {
      final matrix:Matrix = new Matrix();
      matrix.createGradientBox(width, height, 0, 0, 0);
      shape.graphics.beginGradientFill(RADIAL, [baseColor.rgb, baseColor.rgb], [0, baseColor.alphaFloat], [60, 255], matrix, PAD, RGB, 0);
    }
    else
    {
      shape.graphics.beginFill(baseColor.rgb, baseColor.alphaFloat);
    }

    shape.graphics.drawRect(width / 2, height / 2, width / 2, height / 2);
    shape.graphics.drawTriangles(Vector.ofArray(getTriangleVertices(width, height, facing)), Vector.ofArray([0, 1, 2]));
    shape.graphics.endFill();

    final graphicData:BitmapData = new BitmapData(width, height, true, 0);
    graphicData.draw(shape, true);
    return FlxGraphic.fromBitmapData(graphicData, false, null, false);
  }

  /**
   * Creates a circular graphic for a hint button.
   *
   * @param radius The radius of the circle.
   * @param baseColor The base color of the circle graphic (default is white).
   * @param outlineThickness The thickness of the outline for the circle.
   * @return A `FlxGraphic` object representing the circular button graphic.
   */
  public static function createHintCircleGraphic(radius:Float, outlineThickness:Int, baseColor:FlxColor = 0xFFFFFFFF):FlxGraphic
  {
    var brightColor:FlxColor = baseColor;
    brightColor.brightness += 0.6;

    if (baseColor.brightness >= 0.75) baseColor.alphaFloat -= baseColor.brightness * 0.35;

    final shape:Shape = new Shape();
    shape.graphics.beginFill(baseColor.rgb, baseColor.alphaFloat);
    shape.graphics.lineStyle(outlineThickness, brightColor.rgb, brightColor.alpha);
    shape.graphics.drawCircle(radius, radius, radius);
    shape.graphics.endFill();
    // 内圈高光：让圆形按键看起来更像带玻璃质感的实体键帽。
    shape.graphics.beginFill(0xFFFFFF, 0.14);
    shape.graphics.drawCircle(radius, radius, radius * 0.66);
    shape.graphics.endFill();
    shape.graphics.lineStyle(Math.max(1, outlineThickness * 0.45), 0xFFFFFF, 0.38);
    shape.graphics.drawCircle(radius, radius, radius * 0.78);

    final matrix:Matrix = new Matrix();
    matrix.translate(outlineThickness, outlineThickness);

    final graphicData:BitmapData = new BitmapData(Math.floor((radius + outlineThickness) * 2), Math.floor((radius + outlineThickness) * 2), true, 0);
    graphicData.draw(shape, matrix, true);
    return FlxGraphic.fromBitmapData(graphicData, false, null, false);
  }

  /**
   * Сalculates vertices in a given direction
   * @param width width of triangle
   * @param height height of triangle
   * @param facing The side the triangle faces
   * @return array of vertices
   */
  function getTriangleVertices(width:Int, height:Int, facing:NoteDirection):Array<Float>
  {
    if (facing == UP) facing = DOWN;
    else if (facing == DOWN) facing = UP;

    return switch (facing)
    {
      case UP: [width / 2, 0, 0, height, width, height];
      case DOWN: [0, 0, width, 0, width / 2, height];
      case LEFT: [0, 0, width, height / 2, 0, height];
      case RIGHT: [width, 0, 0, height / 2, width, height];
    }
  }

  /**
   * Cleans up memory used by the `FunkinHitbox`.
   */
  public override function destroy():Void
  {
    if (trackedInputs != null && trackedInputs.length > 0) ControlsHandler.removeCachedInput(PlayerSettings.player1.controls, trackedInputs);

    // 自定义按键映射的键盘键是「合成」出来的：销毁时如果不松开，那个键会永远卡在按下状态
    // （暂停/退出时正按着按键就会踩到）。
    VirtualKeys.releaseAll();

    FlxDestroyUtil.destroy(onHintDown);
    FlxDestroyUtil.destroy(onHintUp);

    super.destroy();
  }

  @:noCompletion
  function set_isPixel(value:Bool):Bool
  {
    isPixel = value;
    forEachOfType(FunkinHint, function(hint:FunkinHint):Void
    {
      hint.isPixel = value;
    });
    return value;
  }
}


/**
 * 移植自 `source-nf/mobile/objects/MobileControls.hx` 的 `CurrentManager`。
 *
 * source-nf 里 `virtualPad` 和 `hitbox` 是两套对象，靠这个类统一暴露 `buttonLeft/Down/Up/Right`；
 * 本工程所有方案都收在 `FunkinHitbox` 里，所以只保留「按方向解析」这一层。
 */
@:nullSafety
class FunkinHitboxCurrent
{
  public var buttonLeft:Null<FunkinHint> = null;
  public var buttonDown:Null<FunkinHint> = null;
  public var buttonUp:Null<FunkinHint> = null;
  public var buttonRight:Null<FunkinHint> = null;

  public function new(hitbox:FunkinHitbox):Void
  {
    buttonLeft = hitbox.getFirstHintByDirection(NoteDirection.LEFT);
    buttonDown = hitbox.getFirstHintByDirection(NoteDirection.DOWN);
    buttonUp = hitbox.getFirstHintByDirection(NoteDirection.UP);
    buttonRight = hitbox.getFirstHintByDirection(NoteDirection.RIGHT);
  }
}
