package funkin.ui.flat;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import haxe.ui.backend.flixel.UIState;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.core.Component;
import haxe.ui.events.MouseEvent;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;

/**
 * 平面化界面基类。
 *
 * 任何想用这套零件（卡片 / 设置行 / 胶囊开关 / 等槽滚动列表）的 State 都可以继承它，
 * 也可以在普通 State 里直接调 `FlatUI.*` 静态工厂 —— 两者不冲突。
 *
 * 继承后自动获得：
 * - 整屏暗底 + 统一字体（`flatStyleRoot`）；
 * - 一套「标题栏 + 左侧导航 + 右侧内容」的骨架（`flatScaffold`）；
 * - 一个等槽滚动列表，滚轮/按住拖动自动生效（`flatCreateScrollList`）；
 * - 滚轮输入与可见行重排（`update` 里已完成，子类只要照常 `super.update()`）。
 *
 * 参考实现见 `FlatGalleryState`。
 */
class FlatUIState extends UIState
{
  /// 当前页面唯一的滚动列表；`State.update()` 自动喂输入。
  public var flatScroll:Null<FlatScroll> = null;

  /// 悬停提示层；由 `update` 每帧驱动，行说明由 `FlatUI.settingRow` 自动注册。
  public var flatTip:Null<FlatTip> = null;

  /// 左侧导航容器，分类项由 `flatAddNavItem()` 追加。
  public var flatSidebar:Null<VBox> = null;

  /**
   * 是否让侧栏列表吃掉 PageUp/PageDown/Home/End。
   *
   * 页面上有别的控件也要用这几个键时（例如 Lua 编辑器的文本区）把它关掉，
   * 否则一次翻页会同时翻文本和翻列表。
   */
  public var flatScrollKeysEnabled:Bool = true;

  public function new()
  {
    super();
  }

  /// 整屏底图（和主菜单同一张 `menuBG`，含个性化里选的模组背景）。
  var flatBg:Null<FlxSprite> = null;

  /// 根组件压在底图上的暗色蒙版不透明度：底图透出来但压暗，保证侧栏透明文字/标题的对比度。
  static inline final FLAT_BG_SCRIM_OPACITY:Float = 0.55;

  override function create():Void
  {
    super.create();
    flatCreateBackground();
    flatStyleRoot();
    // 整页淡入（HaxeUI 的 opacity 过渡）。以前是瞬间出现，切换分类时观感很生硬。
    FlatUI.fadeIn(root);
    // 提示层最后加到 State 上：haxeui 的组件也是独立 sprite，越晚添加画得越靠上。
    flatTip = FlatTip.attach(this);
  }

  override function destroy():Void
  {
    FlatTip.detach(flatTip);
    flatTip = null;
    super.destroy();
  }

  /**
   * 整页底图：与主菜单同款的那张 `menuBG`（原版图或个性化里选的模组背景）。
   *
   * 必须插在 HaxeUI 根组件**之前**：HaxeUI 的组件都是独立 sprite，越早加入画得越靠后，
   * 否则底图会盖在整页控件上面。
   */
  function flatCreateBackground():Void
  {
    flatBg = MainMenuState.createMenuBackgroundCover();
    final rootIndex:Int = members.indexOf(root);
    insert(rootIndex >= 0 ? rootIndex : 0, flatBg);
    // 和 HaxeUI 根组件的淡入（`FlatUI.fadeIn(root)`）一起出现，别让底图单独「啪」一下。
    flatBg.alpha = 0;
    FlxTween.tween(flatBg, {alpha: 1}, 0.2, {ease: FlxEase.quadOut});
  }

  /**
   * 整屏暗底：根组件铺一层半透明暗色蒙版压住底图亮度（不像以前那样把底图完全盖死），
   * 侧栏透明文字、标题与卡片之间仍保持对比度。
   */
  function flatStyleRoot():Void
  {
    root.percentWidth = 100;
    root.percentHeight = 100;
    root.padding = 0;
    root.customStyle.fontName = FlatUI.FONT;
    root.customStyle.fontSize = 20;
    root.customStyle.backgroundColor = FlatUI.BG;
    root.customStyle.backgroundOpacity = FLAT_BG_SCRIM_OPACITY;
  }

  function flatApplyFont(component:Component):Void
  {
    FlatUI.applyFont(component);
  }

  /**
   * 搭一个「标题栏 + 左导航 + 右内容」的骨架。
   *
   * 返回右侧内容区的父容器：往里 addComponent 一块面板即可（面板用 `FlatUI.panel()`）。
   * `backText` 传空字符串表示不显示返回按钮。
   */
  function flatScaffold(titleText:String, backText:String, onBack:Void->Void, sidebarWidth:Float = 250):HBox
  {
    var layout:VBox = new VBox();
    layout.percentWidth = 100;
    layout.percentHeight = 100;
    layout.padding = 26;
    layout.verticalSpacing = 18;
    flatApplyFont(layout);
    root.addComponent(layout);

    var header:HBox = new HBox();
    header.percentWidth = 100;
    header.horizontalSpacing = 12;
    flatApplyFont(header);
    layout.addComponent(header);

    var title:Label = FlatUI.caption(titleText, 28, FlatUI.TEXT);
    title.customStyle.fontBold = true;
    title.verticalAlign = 'center';
    header.addComponent(title);

    header.addComponent(FlatUI.stretch());

    if (backText != '')
    {
      var back:Button = FlatUI.button(backText);
      back.verticalAlign = 'center';
      back.onClick = function(_:MouseEvent) onBack();
      header.addComponent(back);
    }

    var body:HBox = new HBox();
    body.percentWidth = 100;
    body.percentHeight = 100;
    body.horizontalSpacing = 18;
    flatApplyFont(body);
    layout.addComponent(body);

    if (sidebarWidth > 0)
    {
      flatSidebar = new VBox();
      flatSidebar.width = sidebarWidth;
      flatSidebar.percentHeight = 100;
      flatSidebar.verticalSpacing = 4;
      flatApplyFont(flatSidebar);
      body.addComponent(flatSidebar);
    }

    return body;
  }

  /**
   * 往侧栏加一项。
   */
  function flatAddNavItem(label:String, onClick:Void->Void):FlatNavItem
  {
    var item:FlatNavItem = new FlatNavItem(label);
    item.onClick = function(_:MouseEvent) onClick();
    if (flatSidebar != null) flatSidebar.addComponent(item);
    return item;
  }

  /**
   * 建一个等槽滚动列表并挂到 `parent` 上。全 State 只保留一个，`update` 里自动驱动。
   */
  function flatCreateScrollList(parent:Component):FlatScroll
  {
    flatScroll = new FlatScroll();
    parent.addComponent(flatScroll);
    return flatScroll;
  }

  /**
   * 键位列表等长页面的翻页快捷键（PageUp/PageDown/Home/End）。
   * 上下键留给 HaxeUI 的焦点导航，这里只接管整页跳转，避免抢焦点。
   */
  function flatHandleScrollKeys():Void
  {
    if (flatScroll == null) return;

    if (FlxG.keys.justPressed.PAGEUP)
    {
      flatScroll.scrollBy(-6);
    }
    else if (FlxG.keys.justPressed.PAGEDOWN)
    {
      flatScroll.scrollBy(6);
    }
    else if (FlxG.keys.justPressed.HOME && FlxG.keys.pressed.CONTROL)
    {
      flatScroll.scrollToTop();
    }
    else if (FlxG.keys.justPressed.END && FlxG.keys.pressed.CONTROL)
    {
      flatScroll.scrollTo(9999);
    }
  }

  /**
   * 已经进来多少帧。用来给转场帘幕挑一个「HaxeUI 布局已经排好」的时机。
   *
   * 和 `MusicBeatState` 那边的第一帧不同：HaxeUI 的布局走 `Toolkit.callLater`，
   * `create()` 返回时组件位置还没算出来。第一帧就掀帘子会看到一片没排版的空白，
   * 所以这里等到第二帧。
   */
  var curtainFrames:Int = 0;

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 跨 State 的转场帘幕（`FlatWipe.coverState()`）在这里揭开。
    // 没有前置 coverState 时 `isHolding()` 为 false，什么都不做。
    if (curtainFrames < 2)
    {
      curtainFrames++;
      if (curtainFrames >= 2 && FlatWipe.isHolding()) FlatWipe.reveal();
    }

    var listVisible:Bool = flatScroll == null
      || (flatScroll.visible && flatScroll.parentComponent != null && flatScroll.parentComponent.visible);

    // 指针统一走 `PointerUtil`：手机上没有鼠标模拟时 `FlxG.mouse` 拿不到触摸，
    // 手指按住列表就是拖不动。
    final pointerX:Float = funkin.util.PointerUtil.x();
    final pointerY:Float = funkin.util.PointerUtil.y();

    if (flatScroll != null)
    {
      // 弹出对话框 / 旧版菜单接管屏幕时不响应，否则滚轮会隔着弹窗滚动列表。
      if (listVisible)
      {
        flatScroll.handleInput(pointerX, pointerY, FlxG.mouse.wheel);
        if (flatScrollKeysEnabled) flatHandleScrollKeys();
        flatScroll.refresh();
      }
    }

    // 提示层同样受可见性约束：行自身被滚动隐藏时 `FlatTip` 的命中检测也会跳过它。
    FlatTip.tick(pointerX, pointerY, listVisible);
  }
}
