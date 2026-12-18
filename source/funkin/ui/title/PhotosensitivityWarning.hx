package funkin.ui.title;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.graphics.FlxGraphic;
import flixel.input.gamepad.FlxGamepad;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import openfl.Assets;
import funkin.Paths;
import funkin.Preferences;
#if mobile
import funkin.util.TouchUtil;
#end

/**
 * Photosensitivity warning shown once, on the very first launch, before the title screen starts
 * its intro.
 *
 * Games with flashing visuals are expected to show this, and the title screen's own intro is a
 * full-screen strobe, so it belongs *before* that rather than in a settings page nobody opens.
 *
 * 「只显示一次」走的是存档：{@link Preferences.seenPhotosensitivityWarning} 一旦写 `true`
 * 就再也不会弹（关掉游戏重开也一样），所以不能只用内存里的 static 标记。
 *
 * Dismissed by any key / tap / gamepad ACCEPT, and auto-closes after {@link AUTO_CLOSE} seconds so
 * it can never trap the player. The input lockout for the first {@link MIN_DISPLAY} seconds stops
 * the keypress that launched the game from skipping it instantly.
 */
class PhotosensitivityWarning extends FlxSubState
{
  /**
   * 本次运行里是否已经处理过警告（弹过、或被模组脚本的子状态顶掉）。
   *
   * 存档标记是真正的「只弹一次」，这个内存标记只用来避免同一进程里重复走启动流程。
   */
  public static var shownThisSession:Bool = false;

  /** `microui/notice/warning.png`（500×500，黄色三角 + 黑描边）。 */
  static inline final ICON_KEY:String = 'microui/notice/warning';

  /** 图标的显示边长。 */
  static inline final ICON_SIZE:Float = 88;

  static inline final MIN_DISPLAY:Float = 0.9;

  static inline final AUTO_CLOSE:Float = 25.0;


  /**
   * Called after the fade-out finished, so the title screen can start its intro.
   */
  var onDismiss:Null<Void->Void> = null;

  var overlay:FlxSprite;

  /**
   * Everything that fades out together on dismiss.
   */
  var fadeTargets:Array<FlxSprite> = [];

  var elapsedTotal:Float = 0;

  var canClose:Bool = false;
  var closing:Bool = false;

  public function new(?onDismiss:Void->Void):Void
  {
    super();

    this.onDismiss = onDismiss;
  }

  override function create():Void
  {
    super.create();

    overlay = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF050507);
    overlay.alpha = 0;
    add(overlay);

    // 屏幕矮的时候（安卓竖屏 / 小窗口）正文会顶到提示行上，按高度把字号和间距一起收一档。
    var compact:Bool = FlxG.height < 640;
    var iconSize:Float = compact ? 64 : ICON_SIZE;

    // 警示图标（microui/notice/warning.png）替代原来的细横线：开场就是强闪烁，
    // 一眼能认出来的三角警示比一条黄线有效得多。
    var icon:Null<FlxSprite> = makeWarningIcon(iconSize);
    if (icon != null) add(icon);

    var titleY:Float = (icon == null) ? FlxG.height * (compact ? 0.14 : 0.20) : (icon.y + iconSize + (compact ? 12 : 22));

    var titleSize:Int = compact ? 34 : 46;
    var title:FlxText = new FlxText(0, titleY, FlxG.width, '光敏性癫痫警告', titleSize);
    title.setFormat(Paths.uiFont(), titleSize, 0xFFF4F4F4, "center");
    add(title);

    var subtitle:FlxText = new FlxText(0, title.y + (compact ? 44 : 62), FlxG.width, 'Photosensitivity Warning', compact ? 15 : 18);
    subtitle.setFormat(Paths.uiFont(), compact ? 15 : 18, 0xFF8C8C99, "center");
    add(subtitle);

    var bodySize:Int = compact ? 16 : 20;
    var body:FlxText = new FlxText(0, subtitle.y + (compact ? 30 : 46), FlxG.width, '', bodySize);
    body.setFormat(Paths.uiFont(), bodySize, 0xFFB9B9C6, "center");
    body.wordWrap = true;
    body.fieldWidth = Math.min(900, FlxG.width - 120);
    body.text = '本游戏包含闪烁的画面、快速变化的图案与强烈的声光效果。\n'
      + '极少数人在观看这类内容时可能出现光敏性癫痫发作，即使此前没有相关病史。\n\n'
      + '如果你或家人有癫痫病史，请在游玩前咨询医生。\n'
      + '若出现头晕、视线模糊、眼睛或面部抽动、肢体抽搐、意识混乱或短暂失去意识，请立即停止游戏并就医。\n\n'
      + '建议在光线充足的房间内游玩，并与屏幕保持适当距离。';
    body.screenCenter(X);
    add(body);

    var hint:FlxText = new FlxText(0, FlxG.height * 0.86, FlxG.width, '按任意键或点击屏幕继续', 18);
    hint.setFormat(Paths.uiFont(), 18, 0xFF7E7E8C, "center");
    add(hint);

    fadeTargets = [title, subtitle, body, hint];
    if (icon != null) fadeTargets.push(icon);

    // Gentle pulse on the hint so it reads as "there is something to do here".
    FlxTween.tween(hint, {alpha: 0.45}, 1.1, {ease: FlxEase.sineInOut, type: PINGPONG});

    FlxTween.tween(overlay, {alpha: 1}, 0.45, {ease: FlxEase.quadOut});
  }

  /**
   * 加载 `microui/notice/warning.png` 并居中摆好。
   *
   * 素材缺失时返回 `null`，布局自己退回「只有文字」的老样子，而不是整个警告崩掉。
   */
  function makeWarningIcon(size:Float):Null<FlxSprite>
  {
    var path:String = Paths.image(ICON_KEY);
    if (!Assets.exists(path)) return null;

    var graphic:Null<FlxGraphic> = FlxG.bitmap.add(path);
    if (graphic == null) return null;

    // 切 State 时 FunkinMemory 会回收没人引用的贴图；这个图标每次启动只可能出现一次，
    // 但仍要 persist，否则淡出动画期间被回收会闪一下黑块。
    graphic.persist = true;

    var sprite:FlxSprite = new FlxSprite(0, FlxG.height * (size < ICON_SIZE ? 0.06 : 0.085), graphic);
    sprite.setGraphicSize(Std.int(size), Std.int(size));
    sprite.updateHitbox();
    sprite.screenCenter(X);
    return sprite;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (closing) return;

    elapsedTotal += elapsed;

    if (!canClose)
    {
      if (elapsedTotal >= MIN_DISPLAY) canClose = true;
      return;
    }

    if (elapsedTotal >= AUTO_CLOSE)
    {
      dismiss();
      return;
    }

    var accepted:Bool = FlxG.keys.justPressed.ANY || FlxG.mouse.justPressed;

    var gamepad:FlxGamepad = FlxG.gamepads.lastActive;
    if (gamepad != null && (gamepad.justPressed.ACCEPT || gamepad.justPressed.START)) accepted = true;

    #if mobile
    if (TouchUtil.justReleased) accepted = true;
    #end

    if (accepted) dismiss();
  }

  /**
   * 把「已看过」写进存档（外加进程内的 {@link shownThisSession}）。
   *
   * 存档标记才是真正的只弹一次：退出游戏再进来同样不该重复。
   */
  public static function markSeen():Void
  {
    shownThisSession = true;

    if (Preferences.seenPhotosensitivityWarning) return;

    Preferences.seenPhotosensitivityWarning = true;
  }

  /**
   * Fade out, then close and hand control back to the title screen.
   */
  function dismiss():Void
  {
    if (closing) return;
    closing = true;

    // 玩家确实看到了，写进存档：这是「只在第一次启动时显示」的落点。
    markSeen();

    // The hint has a ping-pong tween running; it would fight the fade-out.
    for (target in fadeTargets)
    {
      FlxTween.cancelTweensOf(target);
      FlxTween.tween(target, {alpha: 0}, 0.3, {ease: FlxEase.quadIn});
    }

    FlxTween.tween(overlay, {alpha: 0}, 0.3, {
      ease: FlxEase.quadIn,
      onComplete: function(_:FlxTween):Void
      {
        var callback:Null<Void->Void> = onDismiss;
        onDismiss = null;

        close();

        if (callback != null) callback();
      }
    });
  }

  override function destroy():Void
  {
    for (target in fadeTargets)
    {
      FlxTween.cancelTweensOf(target);
    }
    FlxTween.cancelTweensOf(overlay);

    super.destroy();
  }
}
