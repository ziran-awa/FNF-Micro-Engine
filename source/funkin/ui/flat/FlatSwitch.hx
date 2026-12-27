package funkin.ui.flat;

import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import haxe.ui.containers.Absolute;
import haxe.ui.containers.Box;
import haxe.ui.events.MouseEvent;

/**
 * 扁平胶囊开关。
 *
 * haxeui 自带的 `Switch` 完全依赖主题里的图片 skin 与关键帧动画，在 haxeui-flixel 后端上
 * 只会得到一个错位的方块；默认 `CheckBox` 则是「深色小方框 + 勾」的立体按钮观感。
 * 这里用两个圆角 `Box` 自绘：外层是胶囊轨道，内层是圆形滑块，只用纯色与圆角，
 * 不依赖任何主题资源，也不参与布局（`Absolute` 不会重新定位子组件）。
 *
 * 尺寸按「一行 52px 也能一眼看清」来定：轨道 64×36，滑块 28。
 * 移动端竖屏布局可以通过 `scaleFactor` 等比放大。
 *
 * 切换时滑块用 `FlxTween` 做 0.12s 的滑动补间（`animPos` 0→1），轨道/滑块配色在同一帧
 * 直接切到目标色 —— 颜色逐帧插值需要每帧重建位图，得不偿失，观感上也看不出区别。
 */
class FlatSwitch extends Absolute
{
  /// 轨道尺寸。滑块直径比轨道矮 8px，两侧各留 4px 内边距。
  public static inline final WIDTH:Float = 64;
  public static inline final HEIGHT:Float = 36;

  static inline final KNOB_SIZE:Float = 28;
  static inline final KNOB_PAD:Float = 4;

  /// 滑块滑动时长（秒）。再长就会拖慢连续点击的手感。
  static inline final ANIM_TIME:Float = 0.12;

  /// 纯 RGB（不带 alpha）：haxeui-flixel 后端会把 alpha 单独按背景不透明度合成。
  static inline final TRACK_ON:Int = 0x3B9EFF;
  static inline final TRACK_OFF:Int = 0x3E3E4C;
  static inline final KNOB_ON:Int = 0xFFFFFF;
  static inline final KNOB_OFF:Int = 0xBFBFCC;

  /// 切换后回调；调用方在这里把值写回 Preferences / 存档。
  public var onToggled:Null<Void->Void> = null;

  var knob:Box;

  /// 按 scaleFactor 计算的实例尺寸（默认即 64×36 / 28 / 4）。
  public var trackWidth:Float = WIDTH;
  public var trackHeight:Float = HEIGHT;
  public var knobSize:Float = KNOB_SIZE;
  public var knobPad:Float = KNOB_PAD;

  /// 滑块当前进度：0 = 关，1 = 开。补间只改这个值，再由 `layoutKnob()` 落到布局上。
  var animPos:Float = 0;
  var animTween:Null<FlxTween> = null;

  var _selected:Bool = false;

  public var selected(get, set):Bool;

  public function new(initial:Bool = false, scaleFactor:Float = 1)
  {
    super();

    if (scaleFactor <= 0) scaleFactor = 1;
    trackWidth = Math.round(WIDTH * scaleFactor);
    trackHeight = Math.round(HEIGHT * scaleFactor);
    knobSize = Math.round(KNOB_SIZE * scaleFactor);
    knobPad = Math.max(2, Math.round(KNOB_PAD * scaleFactor));

    width = trackWidth;
    height = trackHeight;
    padding = 0;
    // `Absolute` 只画自己，不会替子组件排版；轨道背景就画在这个容器上。
    // 后端绘制时会再 +1，所以这里留 1px，避免圆角半径超过轨道高度的一半。
    customStyle.borderRadius = (trackHeight / 2) - 1;

    knob = new Box();
    knob.width = knobSize;
    knob.height = knobSize;
    knob.top = (trackHeight - knobSize) / 2;
    knob.customStyle.borderRadius = Math.max(1, (knobSize / 2) - 1);
    addComponent(knob);

    // 点击命中会先落在最上层组件（滑块或轨道）上，后端把事件冒泡给父组件，
    // 所以只在这里注册一次就够。
    onClick = function(_:MouseEvent) toggle();

    _selected = initial;
    animPos = _selected ? 1 : 0;
    applyState(false);
  }

  function toggle():Void
  {
    selected = !_selected;
  }

  function get_selected():Bool
  {
    return _selected;
  }

  function set_selected(value:Bool):Bool
  {
    if (_selected == value) return value;

    _selected = value;
    applyState(true);

    if (onToggled != null) onToggled();
    return value;
  }

  /**
   * 把当前状态画出来。改完样式要显式让组件失效，否则后端沿用上一帧的位图。
   *
   * `animate` 只在用户点击时为 true：初始化和代码赋值（例如重置设置）都直接落位，
   * 否则刚进页面就会看到一串滑块自己滑动。
   */
  function applyState(animate:Bool):Void
  {
    customStyle.backgroundColor = _selected ? TRACK_ON : TRACK_OFF;
    FlatUI.repaint(this);

    knob.customStyle.backgroundColor = _selected ? KNOB_ON : KNOB_OFF;
    FlatUI.repaint(knob);

    var target:Float = _selected ? 1 : 0;

    if (animTween != null)
    {
      animTween.cancel();
      animTween = null;
    }

    if (!animate || Math.abs(target - animPos) < 0.0001)
    {
      animPos = target;
      layoutKnob();
      return;
    }

    animTween = FlxTween.num(animPos, target, ANIM_TIME, {ease: FlxEase.quadOut}, function(value:Float)
    {
      animPos = value;
      layoutKnob();
    });

    animTween.onComplete = function(_:FlxTween)
    {
      animPos = target;
      layoutKnob();
      animTween = null;
    };
  }

  /**
   * 按 `animPos` 摆放滑块。`left` 每帧改一次会触发父容器的布局校验，
   * 但这里只有两个子组件，开销可以忽略。
   */
  function layoutKnob():Void
  {
    var minX:Float = knobPad;
    var maxX:Float = trackWidth - knobSize - knobPad;
    knob.left = minX + (maxX - minX) * animPos;
  }

  override function destroy():Void
  {
    if (animTween != null)
    {
      animTween.cancel();
      animTween = null;
    }
    super.destroy();
  }
}
