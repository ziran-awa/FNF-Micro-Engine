package funkin.ui.notifications;

import flixel.tweens.FlxEase;
import funkin.Paths;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;

/**
 * A single Windows-style toast: dark rounded card, accent icon, title, wrapped body and a
 * progress bar that drains over `duration`.
 *
 * This is a plain OpenFL sprite on purpose. Flixel states get destroyed on every transition, so
 * anything parented to a state disappears with it. A toast has to outlive the state it was posted
 * from (that is the whole point of a global notification), hence the layer lives on `FlxG.stage`
 * and this class draws itself without Flixel's camera.
 *
 * All coordinates are in *game* units (1280x720 by default); the owning `NotificationLayer`
 * scales itself to the real window size.
 */
class NotificationToast extends Sprite
{
  public static inline final WIDTH:Float = 340;
  static inline final PADDING:Float = 14;
  static inline final ICON_SIZE:Float = 32;
  static inline final ICON_GAP:Float = 12;
  static inline final TITLE_SIZE:Int = 17;
  static inline final BODY_SIZE:Int = 14;
  static inline final BAR_HEIGHT:Float = 2;
  static inline final RADIUS:Float = 10;

  public final data:NotificationData;

  /**
   * Total height of the card, measured once at construction.
   */
  public var contentHeight(default, null):Float = 0;

  /**
   * 动画时长。三条动画（滑入 / 换槽 / 滑出）全部由 {@link update} 用 elapsed 推进，
   * **不用 `FlxTween` / `FlxTimer`**。
   *
   * 原因见 {@link NotificationLayer}：toast 挂在 `FlxG.stage` 上、要跨场景存活，但
   * `FlxTween.num` / `new FlxTimer()` 走的是 **全局** manager，本项目在切场景时会
   * `FlxTween.globalManager.clear()` / `FlxTimer.globalManager.clear()`（`InitState`、
   * `PlayState`、`FreeplayState`、`ResultState` 都有），于是滑入动画停在一半、倒计时永远
   * 不结束，卡片就卡死在屏幕上了。自己数时间就与切场景完全无关。
   */
  static inline final ENTER_DURATION:Float = 0.40;

  static inline final EXIT_DURATION:Float = 0.22;

  var titleField:TextField;
  var bodyField:Null<TextField> = null;
  var progress:Shape;

  // ---- 动画状态（全部按 elapsed 推进） ----
  var enterT:Float = 0;
  var enterFromX:Float = 0;
  var enterToX:Float = 0;

  /** 滑入是否还在进行。 */
  public var entering(default, null):Bool = false;

  var exitT:Float = 0;
  var exitFromX:Float = 0;
  var exitCallback:Null<Void->Void> = null;

  /** 是否正在滑出。滑出结束后 {@link finished} 变 true。 */
  public var exiting(default, null):Bool = false;

  var life:Float = 0;
  var lifeTotal:Float = 0;

  /** 倒计时是否已经开始（滑入到 75% 才启动，和旧行为一致）。 */
  public var draining(default, null):Bool = false;

  var moveFromY:Float = 0;
  var moveToY:Float = 0;
  var moveT:Float = 1;
  var moveDuration:Float = 0;

  /** 滑出动画播放完毕，可以从舞台上摘掉了。 */
  public var finished(default, null):Bool = false;

  /** 倒计时走完，应该开始滑出。由 layer 每帧询问。 */
  public var lifeExpired(default, null):Bool = false;

  /**
   * Family name of the shared UI font, resolved once from the embedded TTF.
   */
  static var family:String = null;

  /**
   * Whether {@link family} refers to an embedded font (which is the only case where
   * `TextField.embedFonts` may be turned on).
   */
  static var embedded:Bool = false;

  public function new(data:NotificationData):Void
  {
    super();

    resolveFont();

    this.data = data;
    this.mouseChildren = false;
    this.mouseEnabled = false;
    this.alpha = 0;

    // 主题色优先：设置界面可调，toast 跟着一起变（与进度条、设置按钮同一来源）。
    var accent:Int = funkin.util.Constants.COLOR_ACCENT;
    var textLeft:Float = PADDING + ICON_SIZE + ICON_GAP;
    var textWidth:Float = WIDTH - textLeft - PADDING;
    var y:Float = PADDING;

    // --- title -------------------------------------------------------------
    titleField = createField(data.title, TITLE_SIZE, 0xFFFFFFFF, textWidth, false);
    titleField.x = textLeft;
    titleField.y = y;
    titleField.height = measureHeight(titleField, data.title, textWidth, TITLE_SIZE);
    y += titleField.height;

    // --- body --------------------------------------------------------------
    var bodyText:String = data.body == null ? '' : StringTools.trim(data.body);
    if (bodyText.length > 0)
    {
      y += 4;
      bodyField = createField(bodyText, BODY_SIZE, 0xFFC7C7D2, textWidth, true);
      bodyField.x = textLeft;
      bodyField.y = y;
      bodyField.height = measureHeight(bodyField, bodyText, textWidth, BODY_SIZE);
      y += bodyField.height;
    }

    contentHeight = y + PADDING;

    // --- card --------------------------------------------------------------
    var panel:Shape = new Shape();
    panel.graphics.beginFill(0x1B1B22, 0.96);
    panel.graphics.drawRoundRect(0, 0, WIDTH, contentHeight, RADIUS, RADIUS);
    panel.graphics.endFill();
    panel.graphics.lineStyle(1, 0xFFFFFF, 0.08);
    panel.graphics.drawRoundRect(0.5, 0.5, WIDTH - 1, contentHeight - 1, RADIUS, RADIUS);
    addChild(panel);

    // --- icon --------------------------------------------------------------
    // `assets/preload/images/microui/notice/` 里的三张 PNG 自带底色和配色，
    // 直接等比缩到 ICON_SIZE 即可，不用再画 accent 方块。图片没打进包时
    // 退回原来的「圆角方块 + 文字」画法，保证 toast 不会开天窗或崩掉。
    final iconBitmap:Null<Bitmap> = loadIconBitmap(data.kind);
    if (iconBitmap != null)
    {
      iconBitmap.x = PADDING;
      iconBitmap.y = PADDING;
      addChild(iconBitmap);
    }
    else drawFallbackIcon(accent);

    // --- text --------------------------------------------------------------
    addChild(titleField);
    if (bodyField != null) addChild(bodyField);

    // --- progress bar ------------------------------------------------------
    progress = new Shape();
    progress.graphics.beginFill(accent, 0.75);
    progress.graphics.drawRect(0, 0, WIDTH - PADDING * 2, BAR_HEIGHT);
    progress.x = PADDING;
    progress.y = contentHeight - BAR_HEIGHT - 5;
    addChild(progress);
  }

  /**
   * 从右侧滑入并淡入，同时记下卡片要停留多久。
   *
   * @param fromX    起始 x（通常在屏幕右外）
   * @param toX      落位 x
   * @param duration 完全显现后停留的秒数（<=0 表示不自动消失）
   */
  public function playEnter(fromX:Float, toX:Float, duration:Float):Void
  {
    enterFromX = fromX;
    enterToX = toX;
    enterT = 0;
    entering = true;

    x = fromX;
    alpha = 0;

    lifeTotal = duration > 0 ? duration : 0;
    life = lifeTotal;
    draining = false;
    lifeExpired = false;

    progress.scaleX = 1;
  }

  /**
   * 滑到新的槽位（有新卡片插入 / 离开时其余卡片要挪位）。
   */
  public function slideTo(targetY:Float, duration:Float = 0.28):Void
  {
    if (duration <= 0 || Math.abs(y - targetY) < 0.5)
    {
      y = targetY;
      moveT = 1;
      return;
    }

    moveFromY = y;
    moveToY = targetY;
    moveT = 0;
    moveDuration = duration;
  }

  /**
   * 滑出并淡出。`onComplete` 在动画走完后由 {@link update} 触发一次。
   */
  public function playExit(onComplete:Void->Void):Void
  {
    if (exiting) return;

    exitCallback = onComplete;
    exitFromX = x;
    exitT = 0;
    exiting = true;
    finished = false;
  }

  /**
   * 推进本帧动画。由 `NotificationLayer` 每帧用 clamped elapsed 调用。
   *
   * 三条动画互不挤占：滑入写 x/alpha，换槽只写 y，滑出写 x/alpha 并置 {@link finished}。
   */
  public function update(elapsed:Float):Void
  {
    if (elapsed <= 0) return;

    // ---- 滑入 ----
    if (entering)
    {
      enterT += elapsed / ENTER_DURATION;

      if (enterT >= 1)
      {
        enterT = 1;
        entering = false;
        x = enterToX;
        alpha = 1;
      }
      else
      {
        // quintOut：起步快、收尾稳，比线性更有"弹进来"的手感。
        final eased:Float = FlxEase.quintOut(enterT);
        x = enterFromX + (enterToX - enterFromX) * eased;
        alpha = Math.min(1, enterT * 1.6);
      }
    }

    // ---- 换槽 ----
    if (moveT < 1 && moveDuration > 0)
    {
      moveT = Math.min(1, moveT + elapsed / moveDuration);
      y = moveFromY + (moveToY - moveFromY) * FlxEase.quintOut(moveT);
    }

    // ---- 倒计时 ----
    // 滑入到 75% 才开始扣时间：卡片还在飞的时候不应该算作"已显示"。
    if (!draining && !lifeExpired && lifeTotal > 0 && (!entering || enterT >= 0.75)) draining = true;

    if (draining)
    {
      life -= elapsed;
      progress.scaleX = lifeTotal > 0 ? Math.max(0, life / lifeTotal) : 0;

      if (life <= 0)
      {
        life = 0;
        draining = false;
        lifeExpired = true;
      }
    }

    // ---- 滑出 ----
    if (exiting)
    {
      exitT += elapsed / EXIT_DURATION;

      final t:Float = exitT >= 1 ? 1 : exitT;
      x = exitFromX + 36 * FlxEase.quadIn(t);
      alpha = 1 - t;

      if (t >= 1)
      {
        exiting = false;
        finished = true;

        final done:Null<Void->Void> = exitCallback;
        exitCallback = null;
        if (done != null) done();
      }
    }
  }

  /**
   * 关掉所有动画句柄。形状本身随 sprite 一起被 GC 回收。
   */
  public function dispose():Void
  {
    entering = false;
    exiting = false;
    draining = false;
    exitCallback = null;
    mouseEnabled = false;
    mouseChildren = false;
  }

  /**
   * Load the PNG icon for this notification kind.
   *
   * Toasts are plain OpenFL sprites (no FlxSprite, no camera), so the art comes from
   * `Assets.getBitmapData(Paths.image(...))` — the same route the volume tray uses. The PNGs are
   * 300x300 with an alpha background; scaling them to 32px needs `smoothing` or the round edges
   * turn into visible stair steps.
   *
   * Returns null when the asset is missing, so the caller can fall back to the drawn square.
   */
  static function loadIconBitmap(kind:NotificationKind):Null<Bitmap>
  {
    final path:String = Paths.image(kind.iconKey());

    try
    {
      if (!funkin.Assets.exists(path, openfl.utils.AssetType.IMAGE)) return null;

      final source:Null<BitmapData> = funkin.Assets.getBitmapData(path);
      if (source == null || source.width <= 0 || source.height <= 0) return null;

      final bitmap:Bitmap = new Bitmap(source);
      bitmap.smoothing = true;
      final scale:Float = ICON_SIZE / Math.max(source.width, source.height);
      bitmap.scaleX = scale;
      bitmap.scaleY = scale;
      return bitmap;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[Notifications] Could not load toast icon "$path": $e');
      return null;
    }
  }

  /**
   * Fallback when the PNG icons are unavailable (e.g. an asset bundle that predates them).
   * Kept so an incomplete export still produces a readable toast instead of an empty icon slot.
   */
  function drawFallbackIcon(accent:Int):Void
  {
    var icon:Shape = new Shape();
    icon.graphics.beginFill(accent, 0.20);
    icon.graphics.drawRoundRect(0, 0, ICON_SIZE, ICON_SIZE, 8, 8);
    icon.graphics.endFill();
    icon.graphics.lineStyle(1.5, accent, 0.85);
    icon.graphics.drawRoundRect(0.75, 0.75, ICON_SIZE - 1.5, ICON_SIZE - 1.5, 8, 8);
    icon.x = PADDING;
    icon.y = PADDING;
    addChild(icon);

    var glyph:TextField = new TextField();
    glyph.autoSize = TextFieldAutoSize.LEFT;
    glyph.selectable = false;
    glyph.mouseEnabled = false;
    glyph.embedFonts = embedded;
    glyph.defaultTextFormat = new TextFormat(family, 18, accent, true);
    glyph.text = data.kind.glyph();
    glyph.x = icon.x + (ICON_SIZE - glyph.width) / 2;
    glyph.y = icon.y + (ICON_SIZE - glyph.height) / 2;
    addChild(glyph);
  }

  /**
   * Create a text field with the shared UI font.
   */
  static function createField(text:String, size:Int, color:Int, width:Float, wrap:Bool):TextField
  {
    var field:TextField = new TextField();
    field.selectable = false;
    field.mouseEnabled = false;
    field.multiline = wrap;
    field.wordWrap = wrap;
    field.width = width;
    field.embedFonts = embedded;
    field.defaultTextFormat = new TextFormat(family, size, color);
    field.text = text;
    return field;
  }

  /**
   * Resolve the family name of `Paths.uiFont()` once, through OpenFL's asset system.
   *
   * A raw `TextField` does not know about Flixel's font handling: it needs both the family name
   * *and* `embedFonts = true`, otherwise it silently falls back to a system font — which on
   * Windows would be a serif face, and on Android may not have CJK glyphs at all. Getting the
   * `Font` object here also registers it with OpenFL as a side effect, so this works even on the
   * very first frame (a toast posted by the mod loader, before any `FlxText` exists).
   */
  static function resolveFont():Void
  {
    if (family != null) return;

    family = Paths.UI_FONT_PATH;
    embedded = false;

    try
    {
      var font:Null<openfl.text.Font> = openfl.utils.Assets.getFont(Paths.uiFont());
      if (font != null && font.fontName != null && font.fontName.length > 0)
      {
        family = font.fontName;
        embedded = true;
      }
    }
    catch (e:Dynamic)
    {
      // Keep the fallback above: a system font is worse than the right one, but far better than
      // an invisible toast.
      trace(' WARNING '.warning() + '[Notifications] Could not resolve the UI font: $e');
    }
  }

  /**
   * Height of a text field, with a rough estimate as a fallback.
   *
   * Some targets report `textHeight == 0` until the field has been rendered once. Without the
   * fallback the toast would be built with zero body height and the text would spill over the
   * card's border.
   */
  static function measureHeight(field:TextField, text:String, width:Float, size:Int):Float
  {
    var exact:Float = field.textHeight + 4;
    if (exact > size) return Math.ceil(exact);

    // Rough estimate: a CJK glyph is about one em wide, Latin about half.
    var perLine:Int = Std.int(Math.max(1.0, width / (size * 0.8)));
    var lines:Int = Std.int(Math.max(1.0, Math.ceil(text.length / perLine)));
    return Math.ceil(lines * size * 1.45 + 4);
  }
}
