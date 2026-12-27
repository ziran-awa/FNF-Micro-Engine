package backend;

#if mobile
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.graphics.FlxGraphic;
import flixel.input.touch.FlxTouch;
import flixel.math.FlxMath;
import flixel.util.FlxColor;
import flixel.util.FlxDestroyUtil;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.InterpolationMethod;
import openfl.display.Shape;
import openfl.display.SpreadMethod;

/**
 * Psych 源码模式的移动端虚拟控件（Novaflare 风格）。
 *
 * 视觉与交互沿用 Novaflare / Codename 的那套虚拟控件：
 * - 四条纵向全屏判定区，按下时以对应方向色高亮（左紫 / 下青 / 上绿 / 右红）；
 * - 右上角一个 Novaflare 的圆盘暂停键（贴图来自 `assets/images/touchpad/bg.png` + `P.png`）。
 * 输入直接读 `FlxG.touches`，多指同时按多个轨道互不干扰；判定结果由 `Psych PlayState`
 * 在 update/keysCheck 中合并到原有按键逻辑里（长条、连打、回放录制都能正常工作）。
 */
class PsychTouchControls extends FlxGroup
{
  static final LANE_COLORS:Array<FlxColor> = [0xFFC24B99, 0xFF00FFFF, 0xFF12FA05, 0xFFF9393F];
  static final PAD_BUTTON_SCALE:Float = 0.243;
  static final PRESS_LERP:Float = 22.0;

  public var touchCamera(default, null):FlxCamera;

  var laneSprites:Array<FlxSprite> = [];
  var laneDown:Array<Bool> = [false, false, false, false];
  var lanePrevDown:Array<Bool> = [false, false, false, false];
  var laneJustDown:Array<Bool> = [false, false, false, false];
  var laneJustUp:Array<Bool> = [false, false, false, false];

  var pauseSprite:FlxSprite;
  var pauseLabel:FlxSprite;
  var pauseHit:FlxSprite;
  var pauseDown:Bool = false;
  var pausePrevDown:Bool = false;
  public var pauseJustPressed:Bool = false;

  /** 进入界面时手指可能还按在上一屏，等全部松手后才接受输入。 */
  var awaitingRelease:Bool = true;

  public function new()
  {
    super();

    touchCamera = new FlxCamera();
    touchCamera.bgColor = 0; // 透明相机，叠在游戏画面之上
    FlxG.cameras.add(touchCamera, false);
    this.cameras = [touchCamera];

    final rawLaneWidth:Int = Std.int(FlxG.width / 4);
    final laneWidth:Int = rawLaneWidth < 1 ? 1 : rawLaneWidth;
    for (i in 0...4)
    {
      final sprite:FlxSprite = new FlxSprite(i * laneWidth, 0);
      final graphic:FlxGraphic = buildLaneGraphic(laneWidth, FlxG.height);
      if (graphic != null) sprite.loadGraphic(graphic);
      sprite.color = LANE_COLORS[i];
      sprite.alpha = 0.00001;
      sprite.scrollFactor.set();
      sprite.cameras = [touchCamera];
      add(sprite);
      laneSprites.push(sprite);
    }

    // Novaflare 虚拟按键（圆盘底 + P 字母）
    pauseSprite = new FlxSprite();
    final bgGraphic:FlxGraphic = backend.Paths.image('touchpad/bg');
    if (bgGraphic != null)
    {
      pauseSprite.loadGraphic(bgGraphic);
      pauseSprite.scale.set(PAD_BUTTON_SCALE, PAD_BUTTON_SCALE);
      pauseSprite.updateHitbox();
    }
    pauseSprite.setPosition(FlxG.width - 124, 2);
    pauseSprite.alpha = 0.85;
    pauseSprite.scrollFactor.set();
    pauseSprite.cameras = [touchCamera];
    add(pauseSprite);

    pauseLabel = new FlxSprite();
    final labelGraphic:FlxGraphic = backend.Paths.image('touchpad/P');
    if (labelGraphic != null)
    {
      pauseLabel.loadGraphic(labelGraphic);
      pauseLabel.scale.set(PAD_BUTTON_SCALE, PAD_BUTTON_SCALE);
      pauseLabel.updateHitbox();
    }
    pauseLabel.color = 0xFFE5DE00;
    pauseLabel.alpha = 0.9;
    pauseLabel.scrollFactor.set();
    pauseLabel.cameras = [touchCamera];
    add(pauseLabel);
    centerPauseLabel();

    // 放大触摸热区，避免圆盘太小不好按
    pauseHit = new FlxSprite();
    final hitSize:Int = Std.int(Math.max(110, Math.max(pauseSprite.width, pauseSprite.height)));
    pauseHit.makeGraphic(hitSize, hitSize, FlxColor.TRANSPARENT);
    pauseHit.setPosition(pauseSprite.x + (pauseSprite.width - pauseHit.width) * 0.5, pauseSprite.y + (pauseSprite.height - pauseHit.height) * 0.5);
    pauseHit.visible = false;
    pauseHit.cameras = [touchCamera];
    add(pauseHit);
  }

  function centerPauseLabel():Void
  {
    if (pauseLabel == null || pauseSprite == null) return;
    pauseLabel.setPosition(pauseSprite.x + (pauseSprite.width - pauseLabel.width) * 0.5,
      pauseSprite.y + (pauseSprite.height - pauseLabel.height) * 0.5);
  }

  public function isPressed(lane:Int):Bool
    return lane >= 0 && lane < 4 && laneDown[lane];

  public function isJustPressed(lane:Int):Bool
    return lane >= 0 && lane < 4 && laneJustDown[lane];

  public function isJustReleased(lane:Int):Bool
    return lane >= 0 && lane < 4 && laneJustUp[lane];

  override public function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 每帧先清空边沿
    for (i in 0...4)
    {
      laneJustDown[i] = false;
      laneJustUp[i] = false;
    }
    pauseJustPressed = false;

    var anyTouchDown:Bool = false;
    final nowDown:Array<Bool> = [false, false, false, false];
    var nowPause:Bool = false;

    for (touch in FlxG.touches.list)
    {
      if (touch == null || !touch.pressed) continue;
      anyTouchDown = true;
      if (touchOver(touch, pauseHit))
      {
        nowPause = true;
        continue;
      }
      for (i in 0...4)
      {
        if (touchOver(touch, laneSprites[i]))
        {
          nowDown[i] = true;
          break;
        }
      }
    }

    if (awaitingRelease)
    {
      if (!anyTouchDown) awaitingRelease = false;
      for (i in 0...4)
      {
        laneDown[i] = false;
        lanePrevDown[i] = false;
      }
      pauseDown = false;
      pausePrevDown = false;
    }
    else
    {
      for (i in 0...4)
      {
        final wasDown:Bool = lanePrevDown[i];
        laneJustDown[i] = nowDown[i] && !wasDown;
        laneJustUp[i] = !nowDown[i] && wasDown;
        laneDown[i] = nowDown[i];
        lanePrevDown[i] = nowDown[i];

        final targetAlpha:Float = nowDown[i] ? 0.42 : 0.00001;
        final sprite:FlxSprite = laneSprites[i];
        sprite.alpha = FlxMath.lerp(sprite.alpha, targetAlpha, Math.min(1, elapsed * PRESS_LERP));
      }

      pauseJustPressed = nowPause && !pausePrevDown;
      pauseDown = nowPause;
      pausePrevDown = nowPause;
    }

    // 暂停键按下反馈
    if (pauseSprite != null)
    {
      final targetAlpha:Float = pauseDown ? 1.0 : 0.85;
      pauseSprite.alpha = FlxMath.lerp(pauseSprite.alpha, targetAlpha, Math.min(1, elapsed * PRESS_LERP));
    }
  }

  function touchOver(touch:FlxTouch, object:FlxSprite):Bool
  {
    if (object == null) return false;
    return touch.overlaps(object, touchCamera);
  }

  static function buildLaneGraphic(width:Int, height:Int):FlxGraphic
  {
    try
    {
      final canvas:Shape = new Shape();
      final g = canvas.graphics;
      g.beginFill(0xFFFFFF);
      g.lineStyle(3, 0xFFFFFF, 1);
      g.drawRect(0, 0, width, height);
      g.lineStyle(0, 0, 0);
      g.drawRect(3, 3, width - 6, height - 6);
      g.endFill();

      g.beginGradientFill(GradientType.RADIAL, [0xFFFFFF, 0x000000], [1, 0], [0, 255], null, SpreadMethod.PAD, InterpolationMethod.RGB, 0.5);
      g.drawRect(3, 3, width - 6, height - 6);
      g.endFill();

      final bitmap:BitmapData = new BitmapData(width, height, true, 0);
      bitmap.draw(canvas);
      return FlxG.bitmap.add(bitmap);
    }
    catch (e:Dynamic)
    {
      trace('[PsychTouchControls] 构建判定区贴图失败: $e');
      return null;
    }
  }

  override public function destroy():Void
  {
    if (touchCamera != null)
    {
      if (FlxG.cameras.list.contains(touchCamera)) FlxG.cameras.remove(touchCamera, false);
      touchCamera.destroy();
      touchCamera = null;
    }
    laneSprites = [];
    pauseSprite = FlxDestroyUtil.destroy(pauseSprite);
    pauseLabel = FlxDestroyUtil.destroy(pauseLabel);
    pauseHit = FlxDestroyUtil.destroy(pauseHit);
    super.destroy();
  }
}
#end
