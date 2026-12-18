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

/**
 * 选歌界面屏幕底部的斜切功能条（仿 NovaFlare freeplay 底部那排色块）。
 *
 * 九个按钮从左到右：返回 / 选项 / 模组 / 角色 / Lua / 脚本 / 主题 / 重置歌曲成绩 / 随机选曲。
 *
 * 第五颗写「Lua」而不是「编辑器」：它开的是**这首歌的运行脚本**编辑器
 * （`SongLuaEditorState`），谱面编辑器另有 `InitState` / 暂停菜单两个入口。
 *
 * 第六颗「脚本」是**选择**界面（`SongScriptSelectState`）：哪几个 Lua / HScript / Shader 在这首歌里跑，
 * 可以从别的模组借。和「Lua」分开是因为两件事的心理模型不同 —— 一个改内容，一个改范围。
 *
 * 每颗按钮 = 一张**放大铺满的 `microui/freeplay/button.png` 底片**（按主题色相乘染色）+ 一个图标 + 一行单词。
 *
 * 底片素材是 600×400 的白色圆角矩形，真正的图形只占 (35,90)-(564,335) 这 530×246，
 * 四周全是透明留白。直接拉伸整张图会让按钮看起来缩在中间一小块，所以载入时先裁掉留白，
 * 再把 530×246 拉到按钮尺寸（`setGraphicSize`），这就是「放大」的实际含义。
 *
 * 三条设计约定：
 * - 整条是 HUD：`scrollFactor = 0`，挂在 `funnyCam` 上（`FreeplayState.pinHudToScreen()` 兜底）。
 * - 只负责**画**和**判点击**：八个动作全是构造时传进来的回调，这个类不认识
 *   `FreeplayState` 的任何内部状态。
 * - 没有常驻 tween：入场 / 退场各一条一次性 tween，悬停只改底色 `alpha`。
 *
 * 配色默认是下面那 8 个写死的颜色；调用方传入 `palette` 时整排改用**主题色派生**的一组
 * （见 `ThemePresets.barPalette()`），这样玩家换主题色后这里也会跟着变。
 */
@:nullSafety
class FreeplayBottomBar extends FlxSpriteGroup
{
  // ---- 尺寸 ----
  /**
   * 单块色块的**最大**宽度。
   *
   * 9 颗按钮在 1280 宽里能分到 `(1280 - 18*2 - 8*5) / 9 ≈ 133`，所以这个值就是「铺满整行」，
   * 正常分辨率下实际宽度会被 `layout()` 夹到 133。原来写 112 只用了 1048/1280，
   * 两侧各空出 116px，按钮看着又小又散；玩家在手机上点不中也主要是这个原因。
   */
  public static inline final BTN_WIDTH:Int = 132;
  /** 色块高度。和宽度一起放大，手指的命中区才够大（高度同时被 `BTN_ASPECT` 夹）。 */
  public static inline final BTN_HEIGHT:Int = 88;
  /** 高宽比上限：再高就会把底片的圆角矩形拉成长条。 */
  static inline final BTN_ASPECT:Float = 0.66;
  /** 相邻色块的间隙。 */
  public static inline final BTN_GAP:Float = 5;
  /** 斜切量：顶边相对底边右移这么多。 */
  public static inline final SLANT:Float = 15;
  /** 图标边长。 */
  public static inline final ICON_SIZE:Int = 34;
  /** 单词字号。 */
  public static inline final LABEL_SIZE:Int = 16;
  /** 色块距屏幕底边的距离。 */
  static inline final BOTTOM_MARGIN:Float = 14;
  /** 小窗口两侧的安全留白。 */
  static inline final EDGE_MARGIN:Float = 18;

  /**
   * 功能条占掉的屏幕高度（含底边留白）。
   *
   * `FreeplayState` 拿它算歌单滚动条 / 详情面板的可用高度，免得被这条栏压住。
   */
  public static final RESERVED_HEIGHT:Float = BOTTOM_MARGIN + BTN_HEIGHT + 10;

  // ---- 配色（对齐截图的分色，整体压暗一档） ----
  //
  // 这是**没有主题色派生时**的兜底。正常路径由 `ThemePresets.barPalette()` 按当前主题色
  // 现算一组传进来 —— 玩家换了主题色，底栏不变的话会以为"主题没生效"。
  static inline final COLOR_BACK:Int = 0xFF4A7BD8;
  static inline final COLOR_OPTIONS:Int = 0xFF35B8C8;
  static inline final COLOR_MODS:Int = 0xFF43B25E;
  static inline final COLOR_CHARACTER:Int = 0xFFD2503C;
  static inline final COLOR_EDITOR:Int = 0xFF9E5B62;
  static inline final COLOR_SCRIPTS:Int = 0xFF5B8F9E;
  static inline final COLOR_THEME:Int = 0xFFB58A32;
  static inline final COLOR_RESET:Int = 0xFF8A5BC8;
  static inline final COLOR_RANDOM:Int = 0xFF52B043;

  /** 功能条按钮数量。`palette` 长度不足时按这个数补默认色。 */
  static inline final BUTTON_COUNT:Int = 9;

  /** 常态 / 悬停时的底色透明度；不可用时压到很淡。 */
  public static inline final ALPHA_IDLE:Float = 0.96;
  public static inline final ALPHA_HOVER:Float = 1.0;
  public static inline final ALPHA_DISABLED:Float = 0.34;

  /** 入场：整条从屏幕下方滑上来。 */
  static inline final ENTER_OFFSET:Float = 48;
  static inline final ENTER_DURATION:Float = 0.42;

  // ---- 运行时 ----
  final buttons:Array<BottomBarButton> = [];
  final hitboxes:Array<FlxObject> = [];

  var entered:Bool = false;
  var dismissed:Bool = false;
  var assignedCamera:Null<flixel.FlxCamera> = null;

  /**
   * @param callbacks 九个动作；值为 `null` 的那颗建成「不可用」（压暗 + 点了不触发）。
   * @param palette 可选的 9 个颜色（`0xAARRGGBB` 或 `0xRRGGBB` 都行）。一般传
   *                `ThemePresets.barPalette()`；不传就用内置的那 9 个固定色。
   */
  public function new(?callbacks:BottomBarCallbacks, ?palette:Array<Int>)
  {
    super(0, 0);
    scrollFactor.set(0, 0);

    final cb:BottomBarCallbacks = callbacks ?? {};
    final colors:Array<Int> = resolvePalette(palette);

    // 图标来自 `microui/freeplay/`：黑色剪影在载入时逐像素换成浅色并缓存。
    layout([
      {icon: 'back', label: L10n.t('freeplay.ui_返回_5f4112'), color: colors[0], action: cb.onBack},
      {icon: 'setting', label: L10n.t('freeplay.ui_选项_ea15ae'), color: colors[1], action: cb.onOptions},
      {icon: 'mod', label: L10n.t('freeplay.ui_模组_b58ac8'), color: colors[2], action: cb.onMods},
      {icon: 'character', label: L10n.t('freeplay.ui_角色_464f3d'), color: colors[3], action: cb.onCharacter},
      {icon: 'edit', label: 'Lua', color: colors[4], action: cb.onEditor},
      // 第六颗是「脚本选择」（`SongScriptSelectState`：哪几个 Lua / HScript / Shader 在这首歌里跑），
      // 所以图标用 `script.png` 这张文件稿，而不是 `notes.png`（那是谱面/音符的意思）。
      {icon: 'script', label: L10n.t('freeplay.ui_脚本_ba311d'), color: colors[5], action: cb.onScripts},
      {icon: 'bluestar', label: L10n.t('freeplay.ui_主题_9970ad'), color: colors[6], action: cb.onTheme},
      {icon: 'rest', label: L10n.t('freeplay.ui_重置_4b9c32'), color: colors[7], action: cb.onReset},
      {icon: 'random', label: L10n.t('freeplay.ui_随机_3bde44'), color: colors[8], action: cb.onRandom},
    ]);

    y = FlxG.height - RESERVED_HEIGHT + ENTER_OFFSET;
    alpha = 0;
    visible = false;
    active = false;
  }

  /** 把调用方给的颜色表补齐成 9 个不透明色；长度为 0 / 缺失时退回内置色。 */
  static function resolvePalette(?palette:Null<Array<Int>>):Array<Int>
  {
    final fallback:Array<Int> = [
      COLOR_BACK,
      COLOR_OPTIONS,
      COLOR_MODS,
      COLOR_CHARACTER,
      COLOR_EDITOR,
      COLOR_SCRIPTS,
      COLOR_THEME,
      COLOR_RESET,
      COLOR_RANDOM
    ];

    if (palette == null || palette.length == 0) return fallback;

    final result:Array<Int> = [];
    for (i in 0...BUTTON_COUNT)
    {
      if (i >= palette.length)
      {
        result.push(fallback[i]);
        continue;
      }

      final color:Int = palette[i];
      // 派生色只有 RGB：补上不透明 alpha，否则整颗按钮会透明。
      result.push((color & 0xFF000000) == 0 ? (0xFF000000 | (color & 0xFFFFFF)) : color);
    }
    return result;
  }

  /** 触摸判定用和绘制同一台相机。 */
  public function setAssignedCamera(cam:flixel.FlxCamera):Void
  {
    assignedCamera = cam;
  }

  /** 按顺序从左往右铺开，整排水平居中。 */
  function layout(specs:Array<BottomBarSpec>):Void
  {
    final count:Int = specs.length;
    if (count == 0) return;

    // 在窄窗口里自动缩窄按钮，避免底栏被裁出屏幕；正常分辨率下铺满整行（约 133×88）。
    final availableWidth:Float = Math.max(1, FlxG.width - EDGE_MARGIN * 2 - (count - 1) * BTN_GAP);
    final buttonWidth:Int = Std.int(Math.max(72, Math.min(BTN_WIDTH, availableWidth / count)));
    // 高度跟着宽度走，但保留上下限：窄窗口也要塞得下 34px 图标 + 16px 文字。
    final buttonHeight:Int = Std.int(Math.max(58, Math.min(BTN_HEIGHT, buttonWidth * BTN_ASPECT)));
    final totalWidth:Float = count * buttonWidth + (count - 1) * BTN_GAP;
    final startX:Float = Math.max(EDGE_MARGIN, (FlxG.width - totalWidth) * 0.5);

    for (i in 0...count)
    {
      final spec:BottomBarSpec = specs[i];
      final bx:Float = startX + i * (buttonWidth + BTN_GAP);

      final button:BottomBarButton = new BottomBarButton(bx, 0, buttonWidth, buttonHeight, spec);
      add(button.visuals);
      buttons.push(button);

      // 命中区贴在功能条上：功能条自己会用 tween 改 y，命中区在 `tick()` 里跟着抄坐标。
      final hit:FlxObject = new FlxObject(bx - 3, 0, buttonWidth + 6, buttonHeight + 4);
      hit.scrollFactor.set(0, 0);
      hit.active = false;
      hitboxes.push(hit);
    }
  }

  /** 入场：整条从下方滑上来。重复调用无副作用。 */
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

  /** 退场：往下沉出屏幕，和 `playEnter()` 对称。 */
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

  /** 分辨率变化：重新落位（安卓旋转 / 窗口缩放）。 */
  public function onResized():Void
  {
    if (dismissed) return;
    FlxTween.cancelTweensOf(this);
    y = FlxG.height - RESERVED_HEIGHT;
    if (entered) alpha = 1;
  }

  /**
   * 每帧：同步命中区、刷新可用 / 悬停状态、处理点击。
   *
   * @param enabled 界面此刻能不能吃点击（入场动画期间 / 子界面打开时传 false）。
   */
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

      // 功能条自己会动（入场 / 退场），命中区跟着抄世界坐标。
      hit.setPosition(x + button.localX, y + button.localY);

      final usable:Bool = canPress && button.available;
      hit.active = usable;

      button.setHighlight(usable, usable && TouchUtil.overlapsComplex(hit, cam));
    }

    if (!canPress || !TouchUtil.justReleased) return;

    // `justReleased`：和歌曲行同一个理由 —— 开按瞬间不该触发，松手才作数，
    // 也不会跟「在歌单上按住拖动」的手势打架。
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
}

/**
 * 功能条里的单颗按钮：斜切色块 + 图标 + 单词。
 *
 * 只管画和「按下」的反馈；点击判定在 {@link FreeplayBottomBar.tick()} 里统一做。
 */
@:nullSafety
class BottomBarButton
{
  public final visuals:FlxSpriteGroup;
  public final localX:Float;
  public final localY:Float = 0;
  public final available:Bool;

  final action:Null<Void->Void>;
  final block:FlxSprite;
  final icon:Null<FlxSprite>;
  final label:FlxText;

  public function new(x:Float, y:Float, width:Int, height:Int, spec:BottomBarSpec)
  {
    localX = x;
    available = spec.action != null;
    action = spec.action;

    visuals = new FlxSpriteGroup(x, y);
    visuals.scrollFactor.set(0, 0);

    // 底片：`microui/freeplay/button.png` 裁掉透明留白后**放大铺满**整块按钮区域。
    // 素材内芯是纯白，所以直接用主题色相乘染色（`color` 是乘色，白 × 主题色 = 主题色），
    // 灰色描边同步变成主题色的暗调，圆角与描边都保留。
    // 素材缺失时退回程序化斜切色块，按钮不会空掉。
    final blockGraphic:Null<FlxGraphic> = BottomBarButton.buttonGraphic();
    if (blockGraphic != null)
    {
      block = new FlxSprite(0, 0, blockGraphic);
      block.setGraphicSize(width, height);
      block.updateHitbox();
    }
    else
    {
      final fallback:Null<FlxGraphic> = slantFill(width, height, FreeplayBottomBar.SLANT);
      block = new FlxSprite(0, 0, fallback);
      if (fallback == null) block.makeGraphic(width, height, 0xFFFFFFFF);
    }
    block.color = spec.color;
    block.scrollFactor.set(0, 0);
    block.active = false;
    block.antialiasing = true;
    block.alpha = available ? FreeplayBottomBar.ALPHA_IDLE : FreeplayBottomBar.ALPHA_DISABLED;
    visuals.add(block);

    // 图标：`microui/freeplay/<key>`，黑色剪影逐像素染成近白。
    // 素材缺失时这一格留空，文字照样看得见。
    icon = BottomBarButton.microIcon(spec.icon, 0xFFF4F8FF, FreeplayBottomBar.ICON_SIZE);
    if (icon != null)
    {
      // 底片是圆角矩形（不再斜切），图标/文字/命中区都按正中排。
      icon.x = (width - FreeplayBottomBar.ICON_SIZE) * 0.5;
      icon.y = Math.max(7, height * 0.14);
      icon.alpha = available ? 1 : 0.55;
      visuals.add(icon);
    }

    label = new FlxText(0, height - FreeplayBottomBar.LABEL_SIZE - 8, width, spec.label, FreeplayBottomBar.LABEL_SIZE);
    label.font = Paths.UI_FONT_PATH;
    label.alignment = flixel.text.FlxText.FlxTextAlign.CENTER;
    label.color = 0xFFF4F8FF;
    label.alpha = available ? 1 : 0.55;
    label.active = false;
    visuals.add(label);
  }

  /** 悬停 / 可用状态：只改底色透明度（文字忽明忽暗很廉价）。 */
  public function setHighlight(usable:Bool, hovered:Bool):Void
  {
    if (!available) return;
    final target:Float = hovered ? FreeplayBottomBar.ALPHA_HOVER : FreeplayBottomBar.ALPHA_IDLE;
    if (Math.abs(block.alpha - target) < 0.02) return;
    block.alpha = target;
  }

  /** 按下：轻推一下 + 触发动作。 */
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

  /** `microui/freeplay/<key>` 的图标缓存（按「文件名 + 颜色」）。 */
  static var iconCache:Map<String, FlxGraphic> = [];

  /** `microui/freeplay/button.png` 裁掉透明留白后的底片，整局只载入一次。 */
  static var buttonSourceGraphic:Null<FlxGraphic> = null;
  static var buttonSourceMissing:Bool = false;

  /**
   * 取 `microui/freeplay/<key>` 的图标并染成 `rgb`。
   *
   * 那套素材是「透明底 + 黑色剪影」，而 `FlxSprite.color` 是**乘色** —— 黑 × 任何颜色还是黑。
   * 所以直接在 `BitmapData` 上把不透明像素的 RGB 换成目标色、alpha 原样保留（抗锯齿边缘不硬），
   * 再按 key 缓存：一张图只处理一次。缺素材返回 `null`，由调用方决定降级方式。
   */
  static function microIcon(key:String, rgb:Int, size:Float):Null<FlxSprite>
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
          graphic = FlxG.bitmap.add(recolor(source, rgb), false, 'microui-freeplay:$cacheKey');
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

  /**
   * 载入 `microui/freeplay/button.png` 并**裁掉四周全透明的留白**，整局只做一次。
   *
   * 原图 600×400，真正的圆角矩形只有中间的 530×246：直接拉到 112×66 会把按钮缩成一小块，
   * 所以先裁后拉。`persist = true` 是必须的——`purgeTextureCache()` 会回收没人引用的贴图，
   * 不钉住的话第二次进 Freeplay 整条功能栏会变空白。
   */
  static function buttonGraphic():Null<FlxGraphic>
  {
    if (buttonSourceGraphic != null && !buttonSourceGraphic.isDestroyed) return buttonSourceGraphic;
    if (buttonSourceMissing) return null;

    try
    {
      // `Paths.image()` 在这个引擎里返回的是资源 key 字符串，必须过 `FlxG.bitmap.add()` 才拿到 `FlxGraphic`。
      final raw:Null<FlxGraphic> = FlxG.bitmap.add(Paths.image('microui/freeplay/button'));
      if (raw == null || raw.bitmap == null || raw.width < 4 || raw.height < 4)
      {
        buttonSourceMissing = true;
        trace(' WARNING '.warning() + '[FreeplayBottomBar] 缺少素材 microui/freeplay/button.png，退回斜切色块');
        return null;
      }

      final trimmed:Null<FlxGraphic> = trimTransparent(raw.bitmap, 'freeplay-bottom-button-trimmed');
      buttonSourceGraphic = trimmed != null ? trimmed : raw;
      buttonSourceGraphic.persist = true;
      return buttonSourceGraphic;
    }
    catch (e:Dynamic)
    {
      buttonSourceMissing = true;
      trace(' WARNING '.warning() + '[FreeplayBottomBar] 底片加载失败: $e');
      return null;
    }
  }

  /**
   * 把 bitmap 四周全透明的留白裁掉，结果注册进 `FlxG.bitmap` 缓存。
   *
   * 只跑一次（静态缓存），所以逐像素扫没有性能顾虑。本来就贴边、或整张全透明时返回 `null`，
   * 调用方退回原图 / 程序化底片。
   */
  static function trimTransparent(source:BitmapData, cacheKey:String):Null<FlxGraphic>
  {
    if (source == null || source.width < 2 || source.height < 2) return null;

    final alphaThreshold:Int = 8;

    var left:Int = source.width;
    var right:Int = -1;
    var top:Int = source.height;
    var bottom:Int = -1;

    for (y in 0...source.height)
    {
      for (x in 0...source.width)
      {
        if ((source.getPixel32(x, y) >>> 24) <= alphaThreshold) continue;

        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }

    if (right < left || bottom < top) return null;

    final w:Int = right - left + 1;
    final h:Int = bottom - top + 1;
    if (w < 4 || h < 4) return null;

    if (left == 0 && top == 0 && w == source.width && h == source.height) return null;

    final cropped:BitmapData = new BitmapData(w, h, true, 0x00000000);
    cropped.copyPixels(source, new openfl.geom.Rectangle(left, top, w, h), new openfl.geom.Point(0, 0));

    return FlxG.bitmap.add(cropped, true, cacheKey);
  }

  /** 把不透明像素的 RGB 换成 `rgb`，alpha 原样保留。 */
  static function recolor(source:BitmapData, rgb:Int):BitmapData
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

  /**
   * 渐变生成失败时的斜切纯色回退底片。
   *
   * 按「尺寸 + 斜切」缓存、`persist = true`：切场景时 `purgeTextureCache()` 会回收没人引用的
   * 贴图，不钉住的话第二次进 Freeplay 整条功能栏会变空白。
   */
  static function slantFill(width:Int, height:Int, slant:Float):Null<flixel.graphics.FlxGraphic>
  {
    final key:String = 'freeplay-bottom-bar:${width}x$height:s${Std.int(slant)}';
    final cached:Null<flixel.graphics.FlxGraphic> = FlxG.bitmap.get(key);
    if (cached != null && !cached.isDestroyed) return cached;

    try
    {
      final bitmap:BitmapData = new BitmapData(width, height, true, 0x00000000);

      final shape:openfl.display.Shape = new openfl.display.Shape();
      shape.graphics.beginFill(0xFFFFFFFF);
      shape.graphics.moveTo(slant, 0);
      shape.graphics.lineTo(width, 0);
      shape.graphics.lineTo(width - slant, height);
      shape.graphics.lineTo(0, height);
      shape.graphics.lineTo(slant, 0);
      shape.graphics.endFill();
      bitmap.draw(shape);

      final graphic:Null<flixel.graphics.FlxGraphic> = FlxG.bitmap.add(bitmap, false, key);
      if (graphic != null) graphic.persist = true;
      return graphic;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[FreeplayBottomBar] 斜切底色生成失败: $e');
      return null;
    }
  }
}
