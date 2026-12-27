package funkin.mobile.ui;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.group.FlxSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import funkin.PlayerSettings;
import funkin.graphics.FunkinCamera;
import funkin.input.Controls.Control;
import funkin.input.Controls.Device;
import funkin.mobile.input.VirtualKeys;
import funkin.util.TouchUtil;

/**
 * 全局「确认 / 返回」虚拟按键。
 *
 * 手机上没有键盘，而游戏里有一批交互**只认键盘**：主菜单「更多」侧边栏的快捷键、对话框的
 * 回车确认、各类界面的 ESC 返回……没有这两个键，这些入口在触屏上等于不存在。
 *
 * 做法是**合成真实的键盘事件**（`VirtualKeys.press/release` → `FlxG.stage.dispatchEvent`），
 * 而不是自己去找当前 State 调方法：`FlxG.keys` 轮询、`Controls` 的键盘绑定、Psych Lua 的
 * `keyPressed` 全都监听同一个 Stage 事件，一次派发就能喂饱全部三套输入系统，也不需要知道
 * 现在停留在哪个界面。
 *
 * 按下的键**取自玩家的实际改键**（`Controls.getInputsFor(ACCEPT, Keys)`），所以玩家把
 * 「确认」改成空格之后，这个按钮跟着变。
 *
 * 装机方式见 `install()`：挂在 `FlxG.signals.postStateSwitch` 上，对每一个 State 生效
 * （包括 HaxeUI 写的设置页 —— 那不是 `MusicBeatState`，注入在基类里会漏掉）。
 */
class VirtualNavBar extends FlxSpriteGroup
{
  // ---- 外观 ----
  /// 按键直径（未缩放）。
  public static inline final BUTTON_SIZE:Float = 96;
  /// 两个键之间的最小间距，防止被拖到完全重叠。
  public static inline final MIN_GAP:Float = 8;

  public static inline final FILL:Int = 0x1C1C24;
  public static inline final BORDER:Int = 0xE8E8F2;
  public static inline final FILL_HELD:Int = 0x3B9EFF;
  public static inline final TEXT_COLOR:Int = 0xFFFFFF;

  /// 按下时额外放大的比例。
  public static inline final PRESSED_POP:Float = 1.12;

  /**
   * 当前挂着的实例。切 State 前必须把它连同相机一起摘掉，否则相机会留在
   * `FlxG.cameras` 里越积越多。
   */
  static var current:Null<VirtualNavBar> = null;
  /// 已经装过信号，`install()` 可以重复调用。
  static var installed:Bool = false;

  /// 左边「返回」，右边「确认」。
  public var backButton:NavButton;
  public var enterButton:NavButton;

  var cam:Null<FunkinCamera> = null;
  var ownerState:Null<FlxState> = null;

  /// 编辑器把这里关掉后，按键不再合成键盘事件（否则拖动时会一路按着 ESC）。
  public var inputEnabled:Bool = true;

  public function new()
  {
    super();

    backButton = new NavButton('back', '返回');
    add(backButton);
    enterButton = new NavButton('enter', '确认');
    add(enterButton);

    backButton.onPressed = () -> triggerKey(backButton, true);
    backButton.onReleased = () -> triggerKey(backButton, false);
    enterButton.onPressed = () -> triggerKey(enterButton, true);
    enterButton.onReleased = () -> triggerKey(enterButton, false);

    layout();
  }

  // ========================================================================
  // 安装 / 卸载
  // ========================================================================

  /**
   * 挂到全局信号上。重复调用是安全的。
   *
   * 只在需要触屏按键的构建里生效（`mobile` / `virtual_controls`），桌面保持原样。
   */
  public static function install():Void
  {
    #if (mobile || virtual_controls)
    if (installed) return;
    installed = true;

    FlxG.signals.preStateSwitch.add(detach);
    FlxG.signals.postStateSwitch.add(attachToCurrentState);
    #end
  }

  /**
   * 给当前 State 装一份。已经装过时先卸掉旧的。
   */
  public static function attachToCurrentState():Void
  {
    #if (mobile || virtual_controls)
    detach();

    if (!Preferences.virtualNavVisible) return;

    var state:Null<FlxState> = FlxG.state;
    if (state == null) return;

    // 游戏内的音符判定区已经占了整个下半屏，再叠两个键会互相抢触摸；暂停也有专门的暂停键。
    if (Std.isOfType(state, funkin.play.PlayState)) return;

    #if mobile
    // 移动端设置页是竖屏 iOS 风格界面，自带顶部返回按钮；避免虚拟按键按横屏尺寸挂在竖屏上错位。
    if (Std.isOfType(state, funkin.ui.options.OptionsState)) return;
    #end

    var bar:VirtualNavBar = new VirtualNavBar();
    bar.ownerState = state;

    bar.cam = new FunkinCamera('camVirtualNav');
    bar.cam.bgColor = 0x00000000;
    bar.cam.setSize(FlxG.width, FlxG.height);
    FlxG.cameras.add(bar.cam, false);

    bar.cameras = [bar.cam];
    state.add(bar);

    bar.layout();

    current = bar;
    #end
  }

  /**
   * 摘掉当前实例（切 State 前、或关掉这个功能时）。
   */
  public static function detach():Void
  {
    var bar:Null<VirtualNavBar> = current;
    current = null;
    if (bar == null) return;

    // 松手时可能还按着，别把键卡在按下状态。
    bar.releaseAll();

    if (bar.cam != null)
    {
      FlxG.cameras.remove(bar.cam);
      bar.cam = null;
    }

    // `Splice = false`：从显示列表摘掉但不顺手 destroy，下面自己 destroy（要带走子按键）。
    if (bar.ownerState != null)
    {
      bar.ownerState.remove(bar, false);
      bar.ownerState = null;
    }

    bar.kill();
    bar.destroy();
  }

  /**
   * 设置页改完「显示 / 大小 / 透明度 / 位置」后调一次，立刻看到效果。
   */
  public static function refresh():Void
  {
    #if (mobile || virtual_controls)
    attachToCurrentState();
    #end
  }

  /// 当前实例（编辑器要直接操作它）。
  public static function currentBar():Null<VirtualNavBar>
  {
    return current;
  }

  // ========================================================================
  // 布局
  // ========================================================================

  /**
   * 按存档里的归一化位置摆放两个键。
   *
   * 位置是**按键中心**的归一化值（0..1），所以换设备、转屏、刘海屏偏移都不会把键挤出屏幕；
   * 摆放时按半径往里收一收，保证在任何屏幕比下都在屏幕内。
   */
  public function layout():Void
  {
    if (backButton == null || enterButton == null) return;

    var scale:Float = Preferences.virtualNavScale;
    var opacity:Float = Preferences.virtualNavOpacity;

    placeButton(backButton, Preferences.getVirtualNavPosition('back'), scale, opacity);
    placeButton(enterButton, Preferences.getVirtualNavPosition('enter'), scale, opacity);
  }

  function placeButton(button:NavButton, normalized:Array<Float>, scale:Float, opacity:Float):Void
  {
    button.applyScale(scale);

    // 按键只能待在屏幕内：把中心往回收一个半径（+4px 余量）。
    var half:Float = button.width * 0.5;
    var cx:Float = normalized[0] * FlxG.width;
    var cy:Float = normalized[1] * FlxG.height;
    cx = Math.max(half + 4, Math.min(FlxG.width - half - 4, cx));
    cy = Math.max(half + 4, Math.min(FlxG.height - half - 4, cy));

    button.setCenter(cx, cy);
    button.restOpacity = opacity;
    if (!button.held) button.alpha = opacity;
  }

  // ========================================================================
  // 输入
  // ========================================================================

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 相机跟着逻辑分辨率走（转屏 / 改窗口大小后会自动变）。
    if (cam != null && (cam.width != FlxG.width || cam.height != FlxG.height))
    {
      cam.setSize(FlxG.width, FlxG.height);
      layout();
    }

    if (!inputEnabled) return;

    updateButton(backButton);
    updateButton(enterButton);
  }

  /**
   * 每个键自己判命中。
   *
   * 不用 `FunkinButton` 是刻意的：它只读 `FlxG.touches`，桌面（鼠标）永远是空的，而这个键在
   * 桌面构建里也要能点（方便调布局）。`TouchUtil.touch` 会按平台退回鼠标。
   */
  function updateButton(button:Null<NavButton>):Void
  {
    if (button == null) return;

    var touch = TouchUtil.touch;
    if (touch == null) return;

    var inside:Bool = button.hitTest(touch.viewX, touch.viewY);

    if (touch.justPressed && inside && !button.held)
    {
      button.setHeld(true);
    }
    else if (button.held && (!touch.pressed || !inside))
    {
      // 手指滑出按键也算松手：否则键会一直按着。
      button.setHeld(false);
    }
  }

  function triggerKey(button:NavButton, down:Bool):Void
  {
    var key:FlxKey = button.resolveKey();
    if (key == FlxKey.NONE) return;

    if (down) VirtualKeys.press(key);
    else
      VirtualKeys.release(key);
  }

  /**
   * 松开所有合成键（切 State / 编辑器接管时调用）。
   */
  public function releaseAll():Void
  {
    if (backButton != null) backButton.setHeld(false);
    if (enterButton != null) enterButton.setHeld(false);
    VirtualKeys.releaseAll();
  }

  /**
   * 「确认」/「返回」在当前改键下对应的键盘键。
   *
   * 玩家把确认键改成空格之后，这个按钮也就跟着发空格 —— 不写死 ENTER，改键才有意义。
   */
  public static function keyForControl(control:Control, fallback:FlxKey):FlxKey
  {
    var keys:Array<Int> = PlayerSettings.player1.controls.getInputsFor(control, Device.Keys);
    if (keys == null || keys.length == 0) return fallback;

    for (code in keys)
    {
      if (code != FlxKey.NONE) return cast code;
    }
    return fallback;
  }
}

/**
 * 一个圆形虚拟按键：深色底 + 白色描边 + 中文标签，按下时变强调色并微微放大。
 */
class NavButton extends FlxSprite
{
  public var onPressed:Void->Void = null;
  public var onReleased:Void->Void = null;

  /// 静止透明度（玩家可调）。
  public var restOpacity:Float = 0.55;

  /// 当前是否被按住。
  public var held(default, null):Bool = false;

  var label:FlxText;
  var which:String;
  var scaleFactor:Float = 1.0;
  var popTween:Null<FlxTween> = null;

  public function new(which:String, text:String)
  {
    super();
    this.which = which;

    scrollFactor.set(0, 0);

    var size:Int = Std.int(VirtualNavBar.BUTTON_SIZE);
    makeGraphic(size, size, FlxColor.TRANSPARENT);
    // 一圈画完「填充 + 描边」：`FlxSpriteUtil.drawCircle` 内部会先清空画布，分两次画会把填充抹掉。
    FlxSpriteUtil.drawCircle(this, size * 0.5, size * 0.5, size * 0.5 - 2, VirtualNavBar.FILL,
      {thickness: 2, color: VirtualNavBar.BORDER});

    setGraphicSize(size, size);
    updateHitbox();
    centerOrigin();

    label = new FlxText(0, 0, size, text, 20);
    label.setFormat(Paths.uiFont(), 20, VirtualNavBar.TEXT_COLOR, CENTER);
    label.scrollFactor.set(0, 0);
    label.borderStyle = OUTLINE;
    label.borderColor = FlxColor.BLACK;
    label.borderSize = 1;

    alpha = restOpacity;
  }

  /**
   * 圆形底 + 描边。画在**图集原始尺寸**上，所以缩放多少次都从同一个基线重画。
   */
  function drawCircleShape(fill:Int):Void
  {
    var radius:Float = Math.min(frameWidth, frameHeight) * 0.5 - 2;
    FlxSpriteUtil.drawCircle(this, frameWidth * 0.5, frameHeight * 0.5, radius, fill, {thickness: 2, color: VirtualNavBar.BORDER});
  }

  /**
   * 按整体缩放应用尺寸。**从基线重算**，不要在当前位置上反复乘（拖滑块会指数漂移）。
   */
  public function applyScale(factor:Float):Void
  {
    scaleFactor = factor;

    var size:Float = VirtualNavBar.BUTTON_SIZE;
    setGraphicSize(Std.int(size * factor), Std.int(size * factor));
    updateHitbox();
    centerOrigin();

    // 标签跟着按键一起缩：直接 scale 文字会糊，改字号更清楚。
    label.fieldWidth = Math.ceil(width);
    var textSize:Int = Std.int(20 * factor);
    if (textSize < 12) textSize = 12;
    label.setFormat(Paths.uiFont(), textSize, VirtualNavBar.TEXT_COLOR, CENTER);
    centerLabel();
  }

  /// 把按键中心摆到屏幕坐标 `(cx, cy)`。
  public function setCenter(cx:Float, cy:Float):Void
  {
    setPosition(cx - width * 0.5, cy - height * 0.5);
    centerLabel();
  }

  function centerLabel():Void
  {
    if (label == null) return;
    label.x = x;
    label.y = y + (height - label.height) * 0.5;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    // 位置可能被编辑器拖动改过，标签每帧对齐（一次属性写入，代价可忽略）。
    centerLabel();
  }

  /// 点是否落在圆内（屏幕坐标，相机无缩放）。
  public function hitTest(px:Float, py:Float):Bool
  {
    if (!visible || !exists) return false;

    var radius:Float = width * 0.5;
    var cx:Float = x + radius;
    var cy:Float = y + radius;
    var dx:Float = px - cx;
    var dy:Float = py - cy;
    return dx * dx + dy * dy <= radius * radius;
  }

  public function resolveKey():FlxKey
  {
    if (which == 'enter') return VirtualNavBar.keyForControl(Control.ACCEPT, FlxKey.ENTER);
    return VirtualNavBar.keyForControl(Control.BACK, FlxKey.ESCAPE);
  }

  public function setHeld(value:Bool):Void
  {
    if (held == value) return;
    held = value;

    drawCircleShape(value ? VirtualNavBar.FILL_HELD : VirtualNavBar.FILL);

    popTween?.cancel();
    var target:Float = scaleFactor * (value ? VirtualNavBar.PRESSED_POP : 1.0);
    var proxy: {s:Float} = {s: scale.x};
    popTween = FlxTween.tween(proxy, {s: target}, 0.08, {
      ease: FlxEase.quadOut,
      onUpdate: function(_:FlxTween)
      {
        scale.set(proxy.s, proxy.s);
      },
      onComplete: function(_:FlxTween)
      {
        popTween = null;
      }
    });

    alpha = value ? 1.0 : restOpacity;

    if (value)
    {
      if (onPressed != null) onPressed();
    }
    else if (onReleased != null)
    {
      onReleased();
    }
  }
}
