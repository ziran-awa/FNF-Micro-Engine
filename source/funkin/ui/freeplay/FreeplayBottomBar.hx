package funkin.ui.freeplay;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.util.TouchUtil;
import openfl.display.BitmapData;
import openfl.display.BlendMode;

/**
 * 选歌界面底部的斜切功能条（仿 NovaFlare Freeplay）。
 *
 * 结构对照截图：
 * - 屏幕最底下一条 `0x242A2E` 半透明暗条（高 49px）；
 * - 左下角一颗斜切「Back」大按钮（195×65）；
 * - 右侧六颗 140×80 斜切按钮（options / mod / changer / editor / reset / random），
 *   顶部高过暗条 16px，底部有 15px 探出屏幕外；
 * - 每颗按钮 = 深色斜切圆角块 + 主题色渐变高光（ADD）+ 底部主题色短条 + 主题色图标 + 白色小写单词。
 *
 * 仍然只负责画和判点击，动作全部来自构造时传入的回调。
 */
@:nullSafety
class FreeplayBottomBar extends FlxSpriteGroup
{
  // ---- 尺寸（沿用 source-nf 的数值）----
  public static inline final BACK_WIDTH:Int = 195;
  public static inline final BACK_HEIGHT:Int = 65;
  public static inline final FUNC_WIDTH:Int = 140;
  public static inline final FUNC_HEIGHT:Int = 80;
  public static inline final FUNC_GAP:Float = 20;
  public static inline final FUNC_START_X:Float = BACK_WIDTH + 10;
  /** 按钮顶边距屏幕底边 65px（底部 15px 在屏幕外）。 */
  public static final RESERVED_HEIGHT:Float = 65;
  /** 暗条距屏幕底边的距离。 */
  static inline final STRIP_TOP_OFFSET:Float = 16;

  static inline final FUNC_SLANT:Float = -10;
  static inline final FUNC_RADIUS:Float = 20;
  static inline final BACK_COLOR:Int = 0x8FA3FF;
  static inline final FUNC_BG:Int = 0x312F3B;
  /** 六颗功能按钮的主题色（与截图一致）。 */
  static final FUNC_COLORS:Array<Int> = [0x63d6ff, 0xd1fc52, 0xff354e, 0xff617e, 0xfd6dff, 0x6dff6d];

  static inline final ENTER_OFFSET:Float = 48;
  static inline final ENTER_DURATION:Float = 0.42;

  // ---- 运行时 ----
  final buttons:Array<BottomBarButton> = [];
  final hitboxes:Array<FlxObject> = [];
  var strip:FlxSprite;

  var entered:Bool = false;
  var dismissed:Bool = false;
  var assignedCamera:Null<flixel.FlxCamera> = null;

  public function new(?callbacks:BottomBarCallbacks, ?palette:Array<Int>)
  {
    super(0, 0);
    scrollFactor.set(0, 0);

    final cb:BottomBarCallbacks = callbacks ?? {};

    // 底部暗条：顶边在按钮上方 16px，高度 51（最底下 2px 溢出屏幕也没关系）。
    strip = new FlxSprite(0, STRIP_TOP_OFFSET);
    redrawStrip();
    strip.active = false;
    strip.scrollFactor.set(0, 0);
    add(strip);

    // 左下角 Back。
    addButton({icon: '', label: L10n.t('freeplay.ui_返回_5f4112'), color: BACK_COLOR, action: cb.onBack, isBack: true}, 0, 0, BACK_WIDTH, BACK_HEIGHT);

    // 六颗功能按钮。
    final specs:Array<{icon:String, label:String, action:Null<Void->Void>}> = [
      {icon: 'setting', label: L10n.t('freeplay.ui_选项_ea15ae'), action: cb.onOptions},
      {icon: 'mod', label: L10n.t('freeplay.ui_模组_b58ac8'), action: cb.onMods},
      {icon: 'character', label: L10n.t('freeplay.ui_角色_464f3d'), action: cb.onCharacter},
      {icon: 'edit', label: L10n.t('freeplay.ui_编辑_3f1e91'), action: cb.onEditor},
      {icon: 'rest', label: L10n.t('freeplay.ui_重置_4b9c32'), action: cb.onReset},
      {icon: 'random', label: L10n.t('freeplay.ui_随机_3bde44'), action: cb.onRandom},
    ];

    for (i in 0...specs.length)
    {
      final s = specs[i];
      final color:Int = i < FUNC_COLORS.length ? FUNC_COLORS[i] : 0xFFFFFFFF;
      final x:Float = FUNC_START_X + (FUNC_WIDTH + FUNC_GAP) * i;
      addButton({icon: s.icon, label: s.label, color: color, action: s.action, isBack: false}, x, 0, FUNC_WIDTH, FUNC_HEIGHT);
    }

    y = FlxG.height - RESERVED_HEIGHT + ENTER_OFFSET;
    alpha = 0;
    visible = false;
    active = false;
  }

  function redrawStrip():Void
  {
    final w:Int = Std.int(FlxG.width) + 10;
    final art:Null<FlxGraphic> = RoundRectArt.getFill(w, 51, 0, 0xCC242A2E);
    if (art != null) strip.loadGraphic(art);
  }

  function addButton(spec:BottomBarSpec, x:Float, y:Float, width:Int, height:Int):Void
  {
    final button:BottomBarButton = new BottomBarButton(x, y, width, height, spec);
    add(button.visuals);
    buttons.push(button);

    final hit:FlxObject = new FlxObject(x, y, width, height);
    hit.scrollFactor.set(0, 0);
    hit.active = false;
    hitboxes.push(hit);
  }

  public function setAssignedCamera(cam:flixel.FlxCamera):Void
  {
    assignedCamera = cam;
  }

  public function playEnter(delay:Float = 0.0):Void
  {
    if (entered || dismissed) return;
    entered = true;
    visible = true;

    final restY:Float = FlxG.height - RESERVED_HEIGHT;
    y = restY + ENTER_OFFSET;
    alpha = 0;

    FlxTween.cancelTweensOf(this);
    FlxTween.tween(this, {y: restY}, ENTER_DURATION, {ease: FlxEase.quartOut, startDelay: delay});
    FlxTween.tween(this, {alpha: 1}, ENTER_DURATION * 0.8, {ease: FlxEase.quadOut, startDelay: delay});
  }

  /** 直接落位（控件飞入转场接管入场时，不再播从底部滑上的补间）。 */
  public function snapEntered():Void
  {
    FlxTween.cancelTweensOf(this);
    entered = true;
    dismissed = false;
    visible = true;
    alpha = 1;
    y = FlxG.height - RESERVED_HEIGHT;
  }

  public function playExit(duration:Float = 0.3):Void
  {
    if (dismissed) return;
    dismissed = true;

    for (hit in hitboxes)
      if (hit != null) hit.active = false;

    FlxTween.cancelTweensOf(this);
    FlxTween.tween(this, {y: FlxG.height + 20}, duration, {ease: FlxEase.quartIn});
    FlxTween.tween(this, {alpha: 0}, duration * 0.8, {ease: FlxEase.quadIn});
  }

  public function onResized():Void
  {
    if (dismissed) return;
    FlxTween.cancelTweensOf(this);
    redrawStrip();
    y = FlxG.height - RESERVED_HEIGHT;
    if (entered) alpha = 1;
  }

  public function tick(?enabled:Bool = true):Void
  {
    if (!visible || dismissed) return;

    final cam:Null<flixel.FlxCamera> = assignedCamera ?? FlxG.camera;
    final canPress:Bool = enabled && entered && alpha > 0.5;

    for (i in 0...buttons.length)
    {
      final button:BottomBarButton = buttons[i];
      final hit:Null<FlxObject> = i < hitboxes.length ? hitboxes[i] : null;
      if (hit == null) continue;

      button.applyBackgroundHitbox(hit, x, y);
      final usable:Bool = canPress && button.available;
      hit.active = usable;

      button.setHighlight(usable, usable && TouchUtil.overlapsComplex(hit, cam));
    }

    if (!canPress || !TouchUtil.justReleased) return;

    for (i in 0...buttons.length)
    {
      final button:BottomBarButton = buttons[i];
      final hit:Null<FlxObject> = i < hitboxes.length ? hitboxes[i] : null;
      if (hit == null || !button.available) continue;
      if (!TouchUtil.overlaps(hit, cam)) continue;

      button.press();
      return;
    }
  }
}

/** 功能条的动作表；不传的那几颗会显示成「不可用」。 */
typedef BottomBarCallbacks =
{
  @:optional var onBack:Null<Void->Void>;
  @:optional var onOptions:Null<Void->Void>;
  @:optional var onMods:Null<Void->Void>;
  @:optional var onCharacter:Null<Void->Void>;
  @:optional var onEditor:Null<Void->Void>;
  @:optional var onScripts:Null<Void->Void>;
  @:optional var onTheme:Null<Void->Void>;
  @:optional var onReset:Null<Void->Void>;
  @:optional var onRandom:Null<Void->Void>;
}

typedef BottomBarSpec =
{
  var icon:String;
  var label:String;
  var color:Int;
  var action:Null<Void->Void>;
  var isBack:Bool;
}

/**
 * 功能条里的单颗按钮：斜切圆角块 + 主题色高光 + 底部短条 + 图标 + 文字。
 */
class BottomBarButton
{
  public final visuals:FlxSpriteGroup;
  public final localX:Float;
  public final localY:Float;
  public final available:Bool;

  final action:Null<Void->Void>;
  final block:FlxSprite;
  final normalColor:Int;
  final hoverColor:Int;
  final label:FlxText;
  final icon:Null<FlxSprite>;

  /** 点击区域跟随当前背景（斜切圆角块）的实际位置与缩放。 */
  public function applyBackgroundHitbox(hit:FlxObject, baseX:Float, baseY:Float):Void
  {
    final scaleX:Float = block.scale.x;
    final scaleY:Float = block.scale.y;
    final hitW:Float = block.width * scaleX;
    final hitH:Float = block.height * scaleY;
    final left:Float = block.x + block.origin.x * (1 - scaleX);
    final top:Float = block.y + block.origin.y * (1 - scaleY);
    hit.setPosition(baseX + localX + left, baseY + localY + top);
    hit.setSize(hitW, hitH);
  }

  public function new(x:Float, y:Float, width:Int, height:Int, spec:BottomBarSpec)
  {
    localX = x;
    localY = y;
    available = spec.action != null;
    action = spec.action;
    normalColor = spec.color;
    hoverColor = brighten(spec.color, spec.isBack ? 1.18 : 1.45);

    visuals = new FlxSpriteGroup(x, y);
    visuals.scrollFactor.set(0, 0);

    // 斜切块的几何：Back 比按钮框小一圈（185×55，左边缩进 10），功能按钮铺满 140×80。
    final shapeW:Float = spec.isBack ? width - 10 : width;
    final shapeH:Float = spec.isBack ? height - 10 : height;
    final shapeX:Float = spec.isBack ? 10 : 0;
    final radius:Float = spec.isBack ? Math.min(shapeH, shapeW) * 0.25 : 20;
    final skew:Float = -10;

    // 白色剪影 + color 染色，悬停时只改 color，不用重新生成位图。
    final blockArt:Null<FlxGraphic> = SkewArt.getFill(shapeW, shapeH, radius, skew, 0xFFFFFFFF);
    block = new FlxSprite(shapeX, 0, blockArt);
    block.color = normalColor;
    block.alpha = available ? 1 : 0.4;
    block.scrollFactor.set(0, 0);
    block.active = false;
    block.antialiasing = true;
    visuals.add(block);

    final targetW:Float = shapeW + Math.abs(Math.tan(skew * Math.PI / 180) * shapeH);
    final centerX:Float = shapeX + targetW * 0.5;

    if (spec.isBack)
    {
      // 轻微的白色高光，让按钮有一点立体感。
      final sheen:Null<FlxGraphic> = SkewArt.getGradient(shapeW, shapeH, radius, skew, [[0.2, 0.2, 0.3], [1, 0.8, 0]]);
      if (sheen != null)
      {
        final sheenSpr:FlxSprite = new FlxSprite(shapeX, 0, sheen);
        sheenSpr.color = 0xFFFFFFFF;
        sheenSpr.blend = BlendMode.ADD;
        sheenSpr.alpha = 0.5;
        sheenSpr.active = false;
        visuals.add(sheenSpr);
      }

      final backLabel = new FlxText(shapeX + 8, 15, Std.int(shapeW) - 16, spec.label, 24);
      backLabel.font = Paths.UI_FONT_PATH;
      backLabel.alignment = flixel.text.FlxText.FlxTextAlign.CENTER;
      backLabel.color = 0xFFFFFFFF;
      backLabel.alpha = available ? 1 : 0.5;
      backLabel.active = false;
      visuals.add(backLabel);
      label = backLabel;
      icon = null;
      return;
    }

    // 主题色渐变高光（仿 FuncButton 的 light + ADD）。
    final lightArt:Null<FlxGraphic> = SkewArt.getGradient(shapeW, shapeH, radius, skew, [[0.5, 1, 0.5], [0.5, 0.2, 0]], 1);
    if (lightArt != null)
    {
      final light:FlxSprite = new FlxSprite(shapeX, 0, lightArt);
      light.color = spec.color;
      light.alpha = available ? 0.8 : 0.3;
      light.blend = BlendMode.ADD;
      light.active = false;
      visuals.add(light);
    }

    // 底部主题色短条。
    final downArt:Null<FlxGraphic> = RoundRectArt.getFill(95, 10, 5, spec.color);
    if (downArt != null)
    {
      final bar:FlxSprite = new FlxSprite(centerX - 95 * 0.5 - 5, 62, downArt);
      bar.alpha = available ? 1 : 0.4;
      bar.active = false;
      visuals.add(bar);
    }

    // 白色图标（microui/freeplay/<key> 黑色剪影重上白色）。
    final ic:Null<FlxSprite> = spec.icon.length == 0 ? null : recolorIcon(spec.icon, 0xFFFFFFFF, 25);
    if (ic != null)
    {
      ic.x = centerX - ic.width * 0.5;
      ic.y = height * 0.25 - ic.height * 0.5 - 2;
      ic.alpha = available ? 1 : 0.5;
      visuals.add(ic);
    }

    // 白色小写单词。
    final labelSize:Int = Std.int(height * 0.25);
    final lbl = new FlxText(shapeX, height / 3 * 2 - labelSize * 0.5 - 7, Std.int(targetW), spec.label, labelSize);
    lbl.font = Paths.UI_FONT_PATH;
    lbl.alignment = flixel.text.FlxText.FlxTextAlign.CENTER;
    lbl.color = 0xFFFFFFFF;
    lbl.alpha = available ? 1 : 0.5;
    lbl.active = false;
    visuals.add(lbl);

    icon = ic;
    label = lbl;
  }

  public function setHighlight(usable:Bool, hovered:Bool):Void
  {
    if (!available) return;
    final target:Int = hovered ? hoverColor : normalColor;
    if (block.color != target) block.color = target;
  }

  public function press():Void
  {
    if (action == null) return;

    FunkinSound.playOnce(Paths.sound('confirmMenu'));

    FlxTween.cancelTweensOf(visuals.scale);
    visuals.scale.set(1, 1);
    FlxTween.tween(visuals.scale, {x: 0.94, y: 0.94}, 0.06, {
      ease: FlxEase.quadOut,
      onComplete: _ -> FlxTween.tween(visuals.scale, {x: 1, y: 1}, 0.12, {ease: FlxEase.quadOut})
    });

    action();
  }

  static function brighten(color:Int, factor:Float):Int
  {
    final r:Int = clampByte(Std.int(((color >> 16) & 0xFF) * factor));
    final g:Int = clampByte(Std.int(((color >> 8) & 0xFF) * factor));
    final b:Int = clampByte(Std.int((color & 0xFF) * factor));
    return 0xFF000000 | (r << 16) | (g << 8) | b;
  }

  static inline function clampByte(v:Int):Int
  {
    return v < 0 ? 0 : (v > 255 ? 255 : v);
  }

  // ---- 图标重上色（复用旧实现：黑色剪影换 RGB、保留 alpha、按 key 缓存）----
  static var iconCache:Map<String, FlxGraphic> = [];

  static function recolorIcon(key:String, rgb:Int, size:Float):Null<FlxSprite>
  {
    if (key == null || key.length == 0) return null;

    final cacheKey:String = '$key:${rgb & 0xFFFFFF}';
    var graphic:Null<FlxGraphic> = iconCache.get(cacheKey);

    if (graphic == null || graphic.isDestroyed)
    {
      try
      {
        final asset:String = Paths.image('microui/freeplay/$key');
        if (openfl.Assets.exists(asset))
        {
          final source:BitmapData = openfl.Assets.getBitmapData(asset);
          graphic = FlxG.bitmap.add(recolorBitmap(source, rgb), false, 'microui-freeplay:$cacheKey');
          if (graphic != null)
          {
            graphic.persist = true;
            iconCache.set(cacheKey, graphic);
          }
        }
        else
        {
          trace(' WARNING '.warning() + '[FreeplayBottomBar] 缺少素材 microui/freeplay/$key.png');
        }
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[FreeplayBottomBar] 图标加载失败 ($key): $e');
      }
    }

    if (graphic == null) return null;

    final sprite:FlxSprite = new FlxSprite(0, 0, graphic);
    if (size > 0)
    {
      sprite.setGraphicSize(Std.int(size), Std.int(size));
      sprite.updateHitbox();
    }
    sprite.antialiasing = true;
    sprite.active = false;
    return sprite;
  }

  static function recolorBitmap(source:BitmapData, rgb:Int):BitmapData
  {
    final out:BitmapData = source.clone();
    final r:Int = (rgb >> 16) & 0xFF;
    final g:Int = (rgb >> 8) & 0xFF;
    final b:Int = rgb & 0xFF;

    for (y in 0...out.height)
    {
      for (x in 0...out.width)
      {
        final argb:Int = out.getPixel32(x, y);
        final alpha:Int = (argb >>> 24) & 0xFF;
        if (alpha == 0) continue;
        out.setPixel32(x, y, (alpha << 24) | (r << 16) | (g << 8) | b);
      }
    }
    return out;
  }
}
