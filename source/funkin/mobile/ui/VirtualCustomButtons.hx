package funkin.mobile.ui;

#if (mobile || virtual_controls)
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.group.FlxSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.Preferences;
import funkin.graphics.FunkinCamera;
import funkin.input.Controls.Control;
import funkin.mobile.input.VirtualKeys;
import funkin.mobile.ui.FunkinHitbox;
import funkin.play.notes.NoteDirection;
import funkin.save.Save.SaveDataMobileCustomButton;
import funkin.util.TouchUtil;

/**
 * 全局自定义虚拟按键浮层。
 *
 * 自定义按键（`CustomControlsSubState` 编辑的那套圆键）现在带「显示范围」：
 * - **仅游戏内**（`scope = 'game'`）：进歌后的 PlayState 由 `FunkinHitbox` 渲染，行为不变。
 * - **全局**（`scope = 'global'`）：除 PlayState 外的每个界面由本类渲染 —— 主菜单、Freeplay、
 *   设置、模组浏览……让玩家在菜单里也能有一批顺手键（比如映射成 ESC 的「返回」、映射成
 *   方向键的快速导航）。
 *
 * 装机方式与 `VirtualNavBar` 完全同款：挂在 `FlxG.signals.preStateSwitch/postStateSwitch` 上，
 * 对每一个 State 生效（包括 HaxeUI 写的设置页）；PlayState 里跳过（那里是 hitbox 的地盘，
 * 否则会和音符判定区抢触摸）。
 *
 * 输入派发同样合成真实键盘事件（`VirtualKeys.press/release`）：
 * - `key:X` 映射 → 直接合成 X 键；
 * - `note:*` 映射 → 合成玩家改键后「界面方向键」对应的键盘键（菜单导航），改键跟着变。
 * 这样不需要知道当前在哪个界面，`FlxG.keys` 轮询 / `Controls` 键盘绑定 / mod 脚本的
 * `keyPressed` 全都能收到。
 *
 * `CustomControlsSubState` 打开时调 `setEditingMode(true)`：浮层整体摘掉，避免编辑拖动时
 * 浮层在底下偷偷吃触摸；关闭时恢复并按最新布局重建。
 */
class VirtualCustomButtons extends FlxSpriteGroup
{
  /**
   * 当前挂着的实例。切 State 前必须摘掉，否则相机留在 `FlxG.cameras` 里越积越多。
   */
  static var current:Null<VirtualCustomButtons> = null;
  /// 已经装过信号，`install()` 可以重复调用。
  static var installed:Bool = false;
  /// 按键编辑器打开时为 true：浮层整体摘掉，编辑器关闭后重建。
  static var editing:Bool = false;

  var cam:Null<FunkinCamera> = null;
  var ownerState:Null<FlxState> = null;
  var buttons:Array<CustomGlobalButton> = [];

  public function new()
  {
    super();
  }

  // ========================================================================
  // 安装 / 卸载
  // ========================================================================

  /**
   * 挂到全局信号上。重复调用是安全的。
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
   * 给当前 State 装一份「全局」自定义按键。已经装过时先卸掉旧的。
   *
   * 没有配置任何全局键、当前是 PlayState、或者编辑器开着 —— 都不装。
   */
  public static function attachToCurrentState():Void
  {
    #if (mobile || virtual_controls)
    detach();

    if (editing) return;

    var state:Null<FlxState> = FlxG.state;
    if (state == null) return;

    // 游戏内是 FunkinHitbox 的地盘：音符判定区占了下半屏，再叠浮层按键会互相抢触摸。
    if (Std.isOfType(state, funkin.play.PlayState)) return;

    #if mobile
    // 移动端设置页为竖屏界面，全局自定义按键不覆盖在上面，避免坐标错位。
    if (Std.isOfType(state, funkin.ui.options.OptionsState)) return;
    #end

    final entries:Array<SaveDataMobileCustomButton> = Preferences.getCustomButtonsFor(Preferences.CUSTOM_BUTTON_SCOPE_GLOBAL);
    if (entries.length == 0) return;

    var overlay:VirtualCustomButtons = new VirtualCustomButtons();
    overlay.ownerState = state;

    for (entry in entries)
    {
      final button:CustomGlobalButton = new CustomGlobalButton(entry);
      overlay.buttons.push(button);
      overlay.add(button);
    }

    overlay.cam = new FunkinCamera('camVirtualCustom');
    overlay.cam.bgColor = 0x00000000;
    overlay.cam.setSize(FlxG.width, FlxG.height);
    FlxG.cameras.add(overlay.cam, false);

    overlay.cameras = [overlay.cam];
    state.add(overlay);

    overlay.layout();

    current = overlay;
    #end
  }

  /**
   * 摘掉当前实例（切 State 前、编辑器打开时）。
   */
  public static function detach():Void
  {
    #if (mobile || virtual_controls)
    var overlay:Null<VirtualCustomButtons> = current;
    current = null;
    if (overlay == null) return;

    // 松手时可能还按着，别把合成键卡在按下状态。
    overlay.releaseAll();

    if (overlay.cam != null)
    {
      FlxG.cameras.remove(overlay.cam);
      overlay.cam = null;
    }

    // `Splice = false`：从显示列表摘掉但不顺手 destroy，下面自己 destroy（要带走子按键）。
    if (overlay.ownerState != null)
    {
      overlay.ownerState.remove(overlay, false);
      overlay.ownerState = null;
    }

    overlay.kill();
    overlay.destroy();
    #end
  }

  /**
   * 布局 / 存档变了之后重建（设置页、编辑器关闭时调用）。
   */
  public static function refresh():Void
  {
    #if (mobile || virtual_controls)
    attachToCurrentState();
    #end
  }

  /**
   * 按键编辑器（`CustomControlsSubState`）开关时调用：
   * `true` 摘掉浮层（编辑器里自己画预览，浮层留在底下只会抢触摸），
   * `false` 按最新布局重建。
   */
  public static function setEditingMode(value:Bool):Void
  {
    #if (mobile || virtual_controls)
    editing = value;
    if (value) detach(); else attachToCurrentState();
    #end
  }

  // ========================================================================
  // 布局与输入
  // ========================================================================

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 相机跟着逻辑分辨率走（转屏 / 改窗口大小后会自动变），按键位置按归一化坐标重摆。
    if (cam != null && (cam.width != FlxG.width || cam.height != FlxG.height))
    {
      cam.setSize(FlxG.width, FlxG.height);
      layout();
    }

    var touch = TouchUtil.touch;
    if (touch == null) return;

    for (button in buttons)
    {
      if (button == null) continue;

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
  }

  /**
   * 按存档里的归一化位置摆放每个按键（换设备、转屏都不会跑出屏幕）。
   */
  public function layout():Void
  {
    for (button in buttons)
    {
      if (button == null) continue;
      button.placeAt(button.entry.x * FlxG.width, button.entry.y * FlxG.height);
    }
  }

  /**
   * 松开所有合成键（切 State / 编辑器接管时调用）。
   */
  public function releaseAll():Void
  {
    for (button in buttons)
    {
      if (button != null) button.setHeld(false);
    }
  }
}

/**
 * 一颗全局自定义按键：圆形（和游戏里同一套配色/半径算法）+ 中文标签。
 *
 * 按下 / 松开时合成对应的真实键盘事件；标签与视觉颜色来自 `VirtualKeys`，
 * 与 `FunkinHitbox` 里的按键完全一致，不会「编辑器里一个样、菜单里另一个样」。
 */
class CustomGlobalButton extends FlxSpriteGroup
{
  public var entry(default, null):SaveDataMobileCustomButton;
  public var held(default, null):Bool = false;

  var circle:FlxSprite;
  var label:FlxText;
  /// 按下时合成的键盘键（`note:*` 映射已折算成玩家改键后的方向键绑定）。
  var pressKey:FlxKey = FlxKey.NONE;

  static inline final REST_OPACITY:Float = 0.55;

  public function new(entry:SaveDataMobileCustomButton)
  {
    super();
    this.entry = entry;

    final map:String = (entry.map == null || entry.map.length == 0) ? 'note:left' : entry.map;
    final radius:Float = FunkinHitbox.customButtonRadius(entry.size ?? 1.0);
    final color:FlxColor = VirtualKeys.colorOf(map);
    pressKey = resolveKey(map);

    circle = new FlxSprite();
    circle.loadGraphic(FunkinHitbox.createHintCircleGraphic(radius, Std.int(Math.max(3, radius * 0.09)), color));
    add(circle);

    final fontSize:Int = Std.int(FlxMath.bound(radius * 0.55, 12, 20));
    label = new FlxText(0, 0, radius * 2, VirtualKeys.describe(map), fontSize);
    label.setFormat(funkin.Paths.uiFont(), fontSize, FlxColor.WHITE, CENTER);
    label.borderStyle = OUTLINE;
    label.borderColor = 0x80000000;
    label.borderSize = 2;
    add(label);

    alpha = REST_OPACITY;
  }

  /**
   * 映射 → 应该合成的键盘键。
   *
   * 键盘映射直接用配置里的键；方向映射取玩家改键后的「界面方向」键盘绑定
   * （菜单导航用 UI_*），没改过就是默认的箭头键。
   */
  static function resolveKey(map:String):FlxKey
  {
    if (!VirtualKeys.isNoteMap(map)) return VirtualKeys.keyOf(map);

    return switch (VirtualKeys.directionOf(map))
    {
      case NoteDirection.LEFT: VirtualNavBar.keyForControl(Control.UI_LEFT, FlxKey.LEFT);
      case NoteDirection.RIGHT: VirtualNavBar.keyForControl(Control.UI_RIGHT, FlxKey.RIGHT);
      case NoteDirection.UP: VirtualNavBar.keyForControl(Control.UI_UP, FlxKey.UP);
      case NoteDirection.DOWN: VirtualNavBar.keyForControl(Control.UI_DOWN, FlxKey.DOWN);
    };
  }

  /**
   * 把按键中心摆到屏幕坐标 `(cx, cy)`（归一化坐标 × 当前分辨率）。
   *
   * 标签按 `fieldWidth` 居中：文字对齐在 `fieldWidth` 宽的框里居中，用实际 `width`
   * 会随内容变化导致左右微微偏。
   */
  public function placeAt(cx:Float, cy:Float):Void
  {
    circle.setPosition(cx - circle.width * 0.5, cy - circle.height * 0.5);
    label.setPosition(cx - label.fieldWidth * 0.5, cy - label.height * 0.5);
  }

  /// 点是否落在圆内（屏幕坐标，相机无缩放）。
  public function hitTest(px:Float, py:Float):Bool
  {
    if (!visible || !exists || circle == null) return false;

    var radius:Float = circle.width * 0.5;
    var cx:Float = circle.x + radius;
    var cy:Float = circle.y + circle.height * 0.5;
    var dx:Float = px - cx;
    var dy:Float = py - cy;
    return dx * dx + dy * dy <= radius * radius;
  }

  public function setHeld(value:Bool):Void
  {
    if (held == value) return;
    held = value;

    alpha = value ? 1.0 : REST_OPACITY;

    if (pressKey == FlxKey.NONE) return;
    if (value) VirtualKeys.press(pressKey);
    else
      VirtualKeys.release(pressKey);
  }
}
#end
