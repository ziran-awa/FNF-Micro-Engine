package funkin.ui;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxColor;
import flixel.effects.FlxFlicker;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.util.FlxSignal.FlxTypedSignal;
import flixel.util.FlxTimer;
import funkin.audio.FunkinSound;
import funkin.util.TouchUtil;
import funkin.util.SwipeUtil;
import funkin.ui.Page.PageName;
import flixel.tweens.FlxEase;
import funkin.util.HapticUtil;
import flixel.tweens.FlxTween;
import flixel.text.FlxText;

@:nullSafety
class MenuTypedList<T:MenuListItem> extends FlxTypedGroup<T>
{
  // Pause input variable
  public static var pauseInput:Bool = false;

  public var selectedIndex(default, null):Int = 0;
  public var selectedItem(get, never):T;

  /** Called when a new item is highlighted */
  public var onChange(default, null) = new FlxTypedSignal<T->Void>();

  /** Called when an item is accepted */
  public var onAcceptPress(default, null) = new FlxTypedSignal<T->Void>();

  /** The navigation control scheme to use */
  public var navControls:NavControls;

  /** Set to false to disable nav control */
  public var enabled:Bool = true;

  /**  */
  public var wrapMode:WrapMode = Both;

  var byName = new Map<String, T>();

  /** Set to true, internally to disable controls, without affecting vars like `enabled` */
  public var busy:Bool = false;

  // bit awkward because BACK is also a menu control and this doesn't affect that
  // #if mobile

  /** touchBuddy over here helps with the touch input! Because overlap for touch does not account for the graphic, only the hitbox.
   * And, `FlxG.pixelPerfectOverlap` uses two FlxSprites, so we can't use the `FlxTouch` object */
  public var touchBuddy:FlxSprite;

  // #end

  /** Only used in Options, basically acts the same as OptionsState's `currentName`, it's the current name of the current page in OptionsState.
   * Why is it needed? Because touch control's a bitch. Thats why. */
  public var currentPage:Null<PageName>;

  // Helper variable
  var _isMainMenuState:Bool = false;

  public function new(navControls:NavControls = Vertical, ?wrapMode:WrapMode)
  {
    this.navControls = navControls;

    if (wrapMode != null) this.wrapMode = wrapMode;
    else
    {
      this.wrapMode = switch (navControls)
      {
        case Horizontal: Horizontal;
        case Vertical: Vertical;
        default: Both;
      }
    }

    touchBuddy = new FlxSprite().makeGraphic(10, 10);
    _isMainMenuState = Std.isOfType(FlxG.state, funkin.ui.mainmenu.MainMenuState);

    super();
  }

  public function addItem(name:String, item:T):T
  {
    if (length == selectedIndex) item.select();

    byName[name] = item;
    return add(item);
  }

  public function resetItem(oldName:String, newName:String, ?callback:Void->Void):Null<T>
  {
    var item = byName[oldName];
    if (item == null) throw 'No item named: $oldName';
    byName.remove(oldName);
    byName[newName] = item;
    item.setItem(newName, callback);

    return item;
  }

  override function update(elapsed:Float)
  {
    super.update(elapsed);

    if (enabled && !busy && !pauseInput) updateControls();
  }

  inline function updateControls():Void
  {
    var controls = PlayerSettings.player1.controls;

    var wrapX = wrapMode.match(Horizontal | Both);
    var wrapY = wrapMode.match(Vertical | Both);

    var newIndex = 0;

    // Define unified input handlers
    final inputUp:Bool = controls.UI_UP_P || (!_isMainMenuState && SwipeUtil.swipeUp);
    final inputDown:Bool = controls.UI_DOWN_P || (!_isMainMenuState && SwipeUtil.swipeDown);
    final inputLeft:Bool = controls.UI_LEFT_P || (!_isMainMenuState && SwipeUtil.swipeLeft);
    final inputRight:Bool = controls.UI_RIGHT_P || (!_isMainMenuState && SwipeUtil.swipeRight);

    // Keepin' these for keyboard/controller support on mobile platforms
    newIndex = switch (navControls)
    {
      case Vertical: navList(inputUp, inputDown, wrapY);
      case Horizontal: navList(inputLeft, inputRight, wrapX);
      case Both: navList(inputLeft || inputUp, inputRight || inputDown, !wrapMode.match(None));

      case Columns(num): navGrid(num, inputLeft, inputRight, wrapX, inputUp, inputDown, wrapY);
      case Rows(num): navGrid(num, inputUp, inputDown, wrapY, inputLeft, inputRight, wrapX);
    };

    #if FEATURE_TOUCH_CONTROLS
    // Update touch position
    if (TouchUtil.pressed)
    {
      touchBuddy.setPosition(TouchUtil.touch.x, TouchUtil.touch.y);
    }

    if (funkin.mobile.input.ControlsHandler.usingExternalInputDevice)
    {
      if (newIndex != selectedIndex)
      {
        FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
        selectItem(newIndex);
      }
    }
    else if (TouchUtil.pressed)
    {
      for (i in 0...members.length)
      {
        final item = members[i];
        final menuCamera = FlxG.cameras.list[1];

        final itemOverlaps:Bool = !_isMainMenuState && TouchUtil.overlaps(item, menuCamera);
        final itemPixelOverlap:Bool = _isMainMenuState && FlxG.pixelPerfectOverlap(touchBuddy, item, 0);

        final isTouchingItem:Bool = itemOverlaps || itemPixelOverlap;

        if (item.available && isTouchingItem && TouchUtil.justPressed)
        {
          var prevIndex:Int = selectedIndex;

          if (!_isMainMenuState && selectedIndex != i)
          {
            newIndex = i;
            break;
          }
          else
          {
            FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
            selectItem(i);
          }

          if (_isMainMenuState)
          {
            // 这里原来会对 `item.scale` 建一对「弹一下」的补间（1.1→1 / 0.94→1）。
            // 但主菜单的缩放现在由 `MainMenuState.updateMenuScale()` **每帧**按
            // 「基础 × 选中系数 × 节拍脉冲」重算，那两条补间下一帧就被覆盖，
            // 属于无效代码；真有补间没被覆盖的帧还会造成跳变。
            // 点按反馈改由 `beatPulse` 承担（见 `MainMenuState.onMenuItemChange()`）。
            if (prevIndex == i)
            {
              HapticUtil.vibrate(0, 0.05, 1);
              accept();
            }
            else
            {
              HapticUtil.vibrate(0, 0.01, 0.5);
            }
          }
          else
          {
            accept();
          }

          break;
        }
      }
    }

    if (newIndex != selectedIndex && !_isMainMenuState)
    {
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      selectItem(newIndex);
    }
    #else
    if (newIndex != selectedIndex)
    {
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      selectItem(newIndex);
    }
    #end

    // Todo: bypass popup blocker on firefox
    if (controls.ACCEPT_P) accept();

    return;
  }

  function navAxis(index:Int, size:Int, prev:Bool, next:Bool, allowWrap:Bool):Int
  {
    if (prev == next) return index;

    if (prev)
    {
      if (index > 0) index--;
      else if (allowWrap) index = size - 1;
    }
    else
    {
      if (index < size - 1) index++;
      else if (allowWrap) index = 0;
    }

    return index;
  }

  /**
   * Controls navigation on a linear list of items such as Vertical.
   * @param prev
   * @param next
   * @param allowWrap
   */
  inline function navList(prev:Bool, next:Bool, allowWrap:Bool)
  {
    return navAxis(selectedIndex, length, prev, next, allowWrap);
  }

  /**
   * Controls navigation on a grid
   * @param latSize   The size of the fixed axis of the grid, or the "lateral axis"
   * @param latPrev   Whether the 'prev' key is pressed along the fixed-lengthed axis. eg: "left" in Column mode
   * @param latNext   Whether the 'next' key is pressed along the fixed-lengthed axis. eg: "right" in Column mode
   * @param prev      Whether the 'prev' key is pressed along the variable-lengthed axis. eg: "up" in Column mode
   * @param next      Whether the 'next' key is pressed along the variable-lengthed axis. eg: "down" in Column mode
   * @param allowWrap unused
   */
  function navGrid(latSize:Int, latPrev:Bool, latNext:Bool, latAllowWrap:Bool, prev:Bool, next:Bool, allowWrap:Bool):Int
  {
    // The grid length along the variable-length axis
    var size = Math.ceil(length / latSize);
    // The selected position along the variable-length axis
    var index = Math.floor(selectedIndex / latSize);
    // The selected position along the fixed axis
    var latIndex = selectedIndex % latSize;

    latIndex = navAxis(latIndex, latSize, latPrev, latNext, latAllowWrap);
    index = navAxis(index, size, prev, next, allowWrap);

    return Std.int(Math.min(length - 1, index * latSize + latIndex));
  }

  public function accept():Void
  {
    var menuItem:T = members[selectedIndex];

    if (!menuItem.available) return;

    onAcceptPress.dispatch(menuItem);

    if (menuItem.fireInstantly) menuItem.callback();
    else if (menuItem.flyToCenterOnAccept)
    {
      // 主菜单式进场：不闪烁，飞到屏幕中心放大后再进入。
      busy = true;
      FunkinSound.playOnce(Paths.sound('confirmMenu'));
      menuItem.flyToCenterAndAccept(() ->
      {
        busy = false;
        menuItem.callback();
      });
    }
    else
    {
      busy = true;
      FunkinSound.playOnce(Paths.sound('confirmMenu'));
      FlxFlicker.flicker(menuItem, 1, 0.06, true, false, function(_)
      {
        busy = false;
        menuItem.callback();
      });
    }
  }

  public function cancelAccept():Void
  {
    FlxFlicker.stopFlickering(members[selectedIndex]);
    busy = false;
  }

  /**
   * Selects an item in the list. If the item is not available, it will select the next available item.
   * @param index The index of the item to select.
   */
  public function selectItem(index:Int):Void
  {
    members[selectedIndex].idle();

    if (!members[index].available)
    {
      if (index < selectedIndex)
      {
        final newIndex:Int = (index - 1 < 0) ? index + 1 : index - 1;
        selectItem(newIndex);
        return;
      }
      else if (index > selectedIndex)
      {
        final newIndex:Int = (index + 1 > members.length) ? index - 1 : index + 1;
        selectItem(newIndex);
        return;
      }
    }

    selectedIndex = index;

    var selectedMenuItem:T = members[selectedIndex];
    selectedMenuItem.select();
    onChange.dispatch(selectedMenuItem);
  }

  public function has(name:String):Bool
  {
    return byName.exists(name);
  }

  public function getItem(name:String):Null<T>
  {
    return byName[name];
  }

  override function destroy():Void
  {
    super.destroy();
    byName.clear();
    onChange.removeAll();
    onAcceptPress.removeAll();
  }

  inline function get_selectedItem():T
  {
    return members[selectedIndex];
  }
}

@:nullSafety
class MenuListItem extends FlxText
{
  public var callback:Void->Void;
  public var name:String;
  public var available:Bool;
  public var fireInstantly:Bool = false;

  /**
   * 为 true 时，确认后不用闪烁，而是非线性飞到屏幕中心、放大后执行回调
   * （主菜单的"选中项飞入中央再进入"效果）。由具体界面置顶显示（如独立相机）。
   */
  public var flyToCenterOnAccept:Bool = false;

  /**
   * 飞到屏幕中心后的目标缩放。
   *
   * 主菜单把「放大」交给了镜头（`MainMenuState.FOCUS_ZOOM`），所以那边会设成 1.0，
   * 免得精灵缩放和相机 zoom 叠在一起把字撑爆。
   */
  public var flyTargetScale:Float = 1.35;

  /**
   * 为 true 时，「飞入中心」由**调用方移动相机**完成，这一项自己在原地不动。
   *
   * 主菜单用的是这一套：飞行项把 `scrollFactor` 切成 1，`MainMenuState` 把 `FlxG.camera.scroll`
   * 缓动到「让它的视觉中心落在屏幕正中」，同时推近 zoom —— 也就是真正的「镜头跟随选项」。
   *
   * 之前是让精灵自己 tween 到 `FlxG.width / 2 - width / 2`：它 `scrollFactor = 0`，屏幕位置
   * 完全由「相机 zoom 绕画面中心缩放」决定，于是 zoom 一涨、它在世界里的偏移就被放大，
   * 看上去是「先被甩到屏幕左边，再一路扫回正中」，和镜头没有任何关系。
   */
  public var cameraFollowOnAccept:Bool = false;

  public var selected(get, never):Bool;

  /**
   * 是否用 alpha 表达「未选中」。默认 `true` = 原版行为（0.6 / 1.0）。
   *
   * 主菜单把它关掉：那边的图集项本来就有 `idle` / `selected` 两套帧，
   * 再乘一层 0.6 的 alpha 只会让没选中的那几项发灰、看起来像「没加载完」。
   * 关掉之后 alpha 恒为 1.0，文字项的选中态改用颜色深浅（{@link IDLE_COLOR}）。
   */
  public var useAlphaDim(default, set):Bool = true;

  /** 未选中（`useAlphaDim = false` 时）的文字颜色。 */
  static inline var IDLE_COLOR:Int = 0xFF8B96AE;

  /** 选中状态。`useAlphaDim` 为 `false` 时用它代替 `alpha == 1.0` 的判断。 */
  var selectedState:Bool = false;

  function get_selected() return useAlphaDim ? alpha == 1.0 : selectedState; // 无 inline，允许子类覆写

  /**
   * 文字贴图被外部回收后的自愈。
   *
   * `FlxText` 的每一串字都是一张独立的 `FlxGraphic`，而这张贴图**不是**由本对象独占的：
   *
   * - `FlxG.bitmap.clearCache()` / `removeIfNoUse()` 会在 `useCount` 归零时销毁它；
   * - `regenGraphic()` 换尺寸时直接 `oldGraphic.destroy()`，不问还有没有别人在用；
   * - `setEmptyBackground()` 用的底片按 `宽x高:颜色` 命名，是**多个精灵共享**的。
   *
   * 只要有一张被提前销毁，下一次 `draw()` 就会在 `FlxCamera.startQuadBatch()` 里抛
   * `Cannot queue <key>. This sprite was destroyed.` —— 菜单就这么把整个游戏带崩了
   * （见 `export/release/windows/bin/logs/crash-2026-12-01-12-23-52.log`，崩在
   * `DebugMenuSubState` 那个 `TextMenuList` 上）。
   *
   * 这里在画之前体检：贴图没了就先放掉引用、重建一张同内容/同尺寸的底片，再照常画这一帧。
   */
  static function repairTextGraphic(text:Null<FlxText>):Void
  {
    if (text == null) return;

    final graphic:Null<FlxGraphic> = text.graphic;
    if (graphic == null || !graphic.isDestroyed) return;

    // 走 `set_graphic(null)`：把这张已销毁的贴图从 bitmap 缓存里摘掉。重复 destroy 由
    // flixel 自己的 `isDestroyed` 判断兜住；用 `Reflect` 是因为 setter 参数是非空类型。
    Reflect.setProperty(text, 'graphic', null);

    // 菜单项有自己的一套规则（见 `rebuildLostGraphic()`），纯 `FlxText` 直接重烤。
    final item:Null<MenuListItem> = Std.downcast(text, MenuListItem);
    if (item != null) item.rebuildLostGraphic();
    else rebakeText(text);
  }

  /** 按当前文字重新烤一张位图（等价于 `regenGraphic()` 的换尺寸分支）。 */
  static function rebakeText(text:FlxText):Void
  {
    @:privateAccess
    {
      text._regen = true;
      text.regenGraphic();
    }
  }

  /**
   * 自己那张底片被销毁后重建。
   *
   * 默认按文字重烤；`MenuTypedItem` 在「只用 label」状态下会覆写成重建 1×1 透明底片，
   * 否则 16px 的底层文字会从 42px 的 label 背后露出来。
   */
  function rebuildLostGraphic():Void
  {
    rebakeText(this);
  }

  override function draw():Void
  {
    repairTextGraphic(this);
    super.draw();
  }

  function set_useAlphaDim(value:Bool):Bool
  {
    if (useAlphaDim == value) return value;
    useAlphaDim = value;
    // 立刻按当前选中态重刷一次：老的 0.6 已经写在 alpha 上了，不重刷会一直半透明。
    if (selectedState) select();
    else idle();
    return value;
  }

  public function new(x:Float = 0, y:Float = 0, text:String, callback:Void->Void, available:Bool = true, size:Int = 16, ?font:String)
  {
    super(x, y, 0, text, size);

    // 初始化所有实例字段（必须放在调用 setter 之前）
    this.name = text;
    this.callback = callback;
    this.available = available;

    // 现在可以安全调用 setter
    if (font != null) this.font = font;

    // 保持状态一致
    setData(text, callback, available);
    idle();
  }

  function setData(name:String, ?callback:Void->Void, available:Bool):Void
  {
    this.name = name;
    this.text = name;
    if (callback != null) this.callback = callback;
    this.available = available;
  }

  public function setItem(name:String, ?callback:Void->Void):Void
  {
    setData(name, callback, available);
    if (selected) select();
    else
      idle();
  }

  public function idle():Void
  {
    selectedState = false;
    alpha = useAlphaDim ? 0.6 : 1.0;
    if (!useAlphaDim) color = IDLE_COLOR;
  }

  public function select():Void
  {
    selectedState = true;
    alpha = 1.0;
    if (!useAlphaDim) color = 0xFFFFFFFF;
  }

  /**
   * 确认后的进场演出：以 quintOut 非线性缓动飞到屏幕正中并放大，
   * 在中心停留 `centerHoldTime` 秒（滞留演出）后再执行 `onDone`。
   * `onDone` 语义与 FlxFlicker 完成回调一致（通常是 `busy = false; callback();`）。
   */
  public var centerHoldTime:Float = 0.6;

  public function flyToCenterAndAccept(onDone:Void->Void):Void
  {
    final targetScale:Float = flyTargetScale;

    FlxTween.globalManager.cancelTweensOf(scale);

    // 「镜头跟随」模式：位置交给调用方（主菜单缓动 `FlxG.camera.scroll` 追着这一项走），
    // 这里只把缩放推到目标值，然后原地等镜头推完。
    if (cameraFollowOnAccept)
    {
      FlxTween.tween(scale, {x: targetScale, y: targetScale}, 0.45, {
        ease: FlxEase.quintOut,
        onComplete: _ -> holdThenAccept(onDone)
      });
      return;
    }

    // flixel 的 scale 围绕 origin（默认在精灵中心）缩放：视觉中心 = x + width/2，与缩放无关。
    // 之前按「从左上角扩展」算落点（x = W/2 - baseW*scale/2），导致落点整体偏左上不居中。
    // 这里直接把视觉中心对到屏幕/世界中心，任意相机 zoom 下都成立（zoom 以世界中心为锚）。
    final targetX:Float = FlxG.width / 2 - width / 2;
    final targetY:Float = FlxG.height / 2 - height / 2;

    FlxTween.tween(scale, {x: targetScale, y: targetScale}, 0.45, {ease: FlxEase.quintOut});
    FlxTween.tween(this, {
      x: targetX,
      y: targetY
    }, 0.45, {
      ease: FlxEase.quintOut,
      onComplete: _ -> holdThenAccept(onDone)
    });
  }

  /** 到达中心后滞留一小段，让放大定格看得清，再进入目标界面。 */
  function holdThenAccept(onDone:Void->Void):Void
  {
    new FlxTimer().start(centerHoldTime, function(_)
    {
      if (onDone != null) onDone();
    });
  }
}

@:nullSafety
class MenuTypedItem<T:FlxText> extends MenuListItem
{
  public var label(default, set):Null<T>;

  /** 已经调过 `setEmptyBackground()`：自己的底片是一张不可见的 1×1。 */
  var emptyBackground:Bool = false;

  /** `setEmptyBackground()` 时记下的尺寸，底片重建后要还原（排版与相机聚焦都读宽高）。 */
  var emptyWidth:Float = 0;

  var emptyHeight:Float = 0;

  public function new(x = 0.0, y = 0.0, label:T, name:String, callback, available:Bool = true)
  {
    super(x, y, name, callback, available);
    // set label after super otherwise setters fuck up
    this.label = label;
  }

  /**
   * Use this when you only want to show the label
   *
   * 底片必须 `Unique`（`makeGraphic` 的第 4 个参数）：不带 key 的 `makeGraphic` 会按
   * `宽x高:颜色` 命名，于是**所有**用这一招的文本项共用同一张 `1x1:0`。而
   * `FlxText.regenGraphic()` 换尺寸时对它直接 `destroy()`，不问还有谁在用 ——
   * 剩下的项下一次绘制就在 `FlxCamera.startQuadBatch()` 里抛
   * `Cannot queue 1x1:0. This sprite was destroyed.`。改成 unique 之后各拿一张。
   */
  public function setEmptyBackground()
  {
    var oldWidth = width;
    var oldHeight = height;
    makeGraphic(1, 1, 0x0, true);
    width = oldWidth;
    height = oldHeight;

    // 记住「我在只用 label 的状态」：底片被回收后要重建的是透明图，不是文字。
    emptyBackground = true;
    emptyWidth = oldWidth;
    emptyHeight = oldHeight;
  }

  /**
   * 底片丢了：`super` 会按文字重烤，但这一项本来是**故意不显示自己文字**的
   * （`setEmptyBackground()`），重烤会把 16px 的底层字从 42px 的 label 背后露出来。
   * 所以这里改成再补一张 1×1 透明图，尺寸保持原样（菜单排版和相机聚焦都读 `width/height`）。
   */
  override function rebuildLostGraphic():Void
  {
    if (!emptyBackground)
    {
      super.rebuildLostGraphic();
      return;
    }

    makeGraphic(1, 1, 0x0, true);
    width = emptyWidth;
    height = emptyHeight;
  }

  function set_label(value:Null<T>):Null<T>
  {
    if (value != null)
    {
      value.x = x;
      value.y = y;
      value.alpha = alpha;
    }
    return this.label = value;
  }

  override function update(elapsed:Float)
  {
    super.update(elapsed);
    if (label != null) label.update(elapsed);
  }

  override function draw()
  {
    // 自身是 `FlxText`（`MenuListItem.draw()` 会体检），这里再管挂在外面的 `label`：
    // 它由调用方创建，可能被更早的一次贴图回收波及，同样会抛
    // `Cannot queue <key>. This sprite was destroyed.`
    MenuListItem.repairTextGraphic(label);
    super.draw();
    if (label != null)
    {
      label.cameras = cameras;
      label.scrollFactor.copyFrom(scrollFactor);
      label.draw();
    }
  }

  override function set_alpha(value:Float):Float
  {
    super.set_alpha(value);

    if (label != null) label.alpha = alpha;

    return alpha;
  }

  override function set_x(value:Float):Float
  {
    super.set_x(value);

    if (label != null) label.x = x;

    return x;
  }

  override function set_y(Value:Float):Float
  {
    super.set_y(Value);

    if (label != null) label.y = y;

    return y;
  }
}

enum NavControls
{
  Horizontal;
  Vertical;
  Both;
  Columns(num:Int);
  Rows(num:Int);
}

enum WrapMode
{
  Horizontal;
  Vertical;
  Both;
  None;
}
