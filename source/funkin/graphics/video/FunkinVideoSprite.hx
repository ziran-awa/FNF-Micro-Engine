package funkin.graphics.video;

#if hxvlc
import funkin.play.PlayState;
import hxvlc.flixel.FlxVideoSprite;

/**
 * Not to be confused with FlxVideo, this is a hxvlc based video class.
 */
@:nullSafety
class FunkinVideoSprite extends FlxVideoSprite
{
  public function new(x:Float = 0, y:Float = 0)
  {
    super(x, y);

    if (bitmap != null)
    {
      bitmap.onOpening.add(function():Void
      {
        if (bitmap != null)
        {
          if (PlayState.instance != null)
          {
            bitmap.rate = PlayState.instance.playbackRate;
          }
        }
      });
    }
  }

  /**
   * `playOnLoad = false` 的过场：先 `load()` 占位、等脚本到点再播。
   *
   * 这种情况下 sprite 在**还没有任何解码帧**时就已经进了显示列表，这时如果它是 visible，
   * 每帧都会走一遍 `FlxSprite.draw()` 的绘制分支（hxvlc 的纹理要到 onFormatSetup 才建好）。
   * 让它先不可见、真正 `play()` 时再显出来，既省掉无效绘制，也避免在纹理未就绪时碰
   * GL 边界 —— 那类问题是静默的原生崩溃，没有 Haxe 栈可查。
   */
  override public function play():Bool
  {
    visible = true;
    return super.play();
  }
}
#end
