package funkin.ui.options;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxState;
import flixel.FlxSprite;
import flixel.input.gamepad.FlxGamepadInputID;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import flixel.util.FlxTimer;
import funkin.audio.FunkinSound;
import funkin.graphics.shaders.HSVShader;
import funkin.input.Controls.Control;
import funkin.input.Controls.Device;
import funkin.input.Cursor;
import funkin.PlayerSettings;
import funkin.data.freeplay.player.PlayerRegistry;
import funkin.modding.ModFormat;
import funkin.ui.transition.FlatWipe;
import funkin.modding.ModInfo;
import funkin.modding.ModRegistry;
import funkin.modding.PolymodHandler;
import funkin.save.Save;
import lime.system.System;
import lime.ui.Window;
import funkin.ui.AtlasText.AtlasFont;
import funkin.ui.Codex;
import funkin.ui.Page;
import funkin.ui.TextMenuList;
import funkin.ui.TextMenuList.TextMenuItem;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.debug.FunkinDebugDisplay.DebugDisplayMode;
import funkin.util.AudioDeviceUtil;
import funkin.util.FileUtil;
import funkin.util.HapticUtil.HapticsMode;
import funkin.util.InputUtil;
import funkin.util.WindowUtil;
import funkin.util.logging.CrashHandler;
import haxe.ui.components.Button;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.HorizontalSlider;
import haxe.ui.components.Label;
import haxe.ui.components.Slider;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.core.BasicItemRenderer;
import haxe.ui.core.Component;
import haxe.ui.core.ItemRenderer;
import haxe.ui.events.DragEvent;
import haxe.ui.events.MouseEvent;
import haxe.ui.events.UIEvent;
import funkin.ui.flat.FlatNavItem;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatTip;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import lime.ui.WindowVSyncMode;
import funkin.mobile.input.VirtualKeys;
import funkin.mobile.ui.FunkinHitbox;
import funkin.play.notes.NoteDirection;
import funkin.save.Save.SaveDataMobileCustomButton;

/**
 * 设置界面（HaxeUI 版）。
 *
 * 左侧为分类列表，右侧为当前分类的 HaxeUI 表单页；延迟调整是重交互的校准小游戏，
 * 仍由 FlxG 实现，选择后切换到 `OffsetCalibrationHostState`。
 * 所有偏好项直接读写 `Preferences`（与旧版逐字段一致，存档结构不变）。
 */
class OptionsState extends FlatUIState
{
  public static var instance:Null<OptionsState> = null;

  // 鼓点背景音（主音量为 0，随节拍淡入；给设置界面提供节奏感）。
  public var drumsBG:FunkinSound;

  // ---- UI 引用 ----
  var pageContainer:Box;
  var sidebarButtons:Map<String, FlatNavItem> = [];
  var sidebarOrder:Array<String> = [];
  var currentPageId:String = '';

  /**
   * 当前页面的内容列表（等槽虚拟滚动，见 `FlatScroll`）。
   * 之前是左右两列摊开，因为 haxeui-flixel 没有滚动容器 —— 选项一多就会顶到屏幕外。
   */
  var pageScroll:Null<FlatScroll> = null;

  var legacyModOptionsActive:Bool = false;
  var legacyModOptionsBackdrop:Null<FlxSprite> = null;
  var legacyModOptionsHint:Null<FlxText> = null;
  var legacyModOptionsPages:Array<Page<OptionsMenuPageName>> = [];

  /// 底部选项解释条（仿 source-nf：悬停选项时在底栏显示完整说明）。
  var optionDescText:Null<FlxText> = null;
  var lastOptionDescText:String = '';

  // ---- 背景视差 / 滑动选中框 / 切页动画（仿 source-nf）----
  var optionsBG:Null<FlxSprite> = null;
  var optionsBGWidth:Float = 0;
  var optionsBGHeight:Float = 0;
  var optionsBGOffsetX:Float = 0;
  var optionsBGOffsetY:Float = 0;

  var navSelectionBg:Null<FlxSprite> = null;
  var navSelectionBar:Null<FlxSprite> = null;
  var selectedSidebarItem:Null<FlatNavItem> = null;
  var navSelectionX:Float = 0;
  var navSelectionY:Float = 0;
  var navSelectionW:Int = 0;
  var navSelectionH:Int = 0;
  var navSelectionInited:Bool = false;

  var rowSelectionFrame:Null<FlxSprite> = null;
  var rowFrameX:Float = 0;
  var rowFrameY:Float = 0;
  var rowFrameW:Int = 0;
  var rowFrameH:Int = 0;
  var rowFrameInited:Bool = false;
  var selectableRows:Array<Component> = [];
  var selectedRow:Null<Component> = null;
  var pageTitleRows:Array<Component> = [];
  var rowFadeTweens:Array<FlxTween> = [];

  // ---- source-nf 风格顶栏搜索 / 重置 / 侧栏折叠 ----
  var searchBox:Null<Box> = null;
  var searchLabel:Null<Label> = null;
  var searchQuery:String = '';
  var searchFocused:Bool = false;
  var sidebarMembersOpen:Bool = true;
  var sidebarScrollHeight:Float = 0;

  var resetBtn:Null<Button> = null;
  var resetConfirmArmed:Bool = false;
  var resetConfirmTimer:Float = 0;
  var specialBtn:Null<Button> = null;

  /// 当前页的「重置」回调（记录页面打开时的初始值，重置后重建页面）。
  var pageResetActions:Array<Void->Void> = [];

  /// 当前页各行的搜索文本（makeRow 注册，搜索时过滤不匹配的行）。
  var rowSearchEntries:Array<{view:Component, text:String}> = [];

  /**
   * 侧栏容器与「mod 自定义页」按钮的宿主（mod 页面是运行期才注册的，需要能后加按钮）。
   */
  var sidebarScroll:Null<FlatScroll> = null;

  /// mod 注册的分类行插到这个下标之前（也就是「退出」之前）。
  var sidebarInsertIndex:Int = 0;

  /**
   * 旧版「偏好设置」页。mod 会往它上面加选项（`createPrefItemCheckbox` 等），
   * 这些选项由 `ModPreferenceItem` 记录后镜像到 HaxeUI 页面。
   */
  var legacyPreferencesPage:Null<PreferencesMenu> = null;

  /**
   * 已经加进侧栏的 mod 页面名。
   */
  var registeredModPages:Array<String> = [];

  /**
   * 上一次的 mod 选项签名（数量/内容），用于发现 mod 新增选项后重画当前页。
   */
  var lastModPrefSignature:String = '';

  /**
   * 节流计数器：mod 页面同步隔帧执行（见 `syncModPages`）。
   */
  var syncTick:Int = 0;

  // ---- 旧版菜单兼容层 ----
  // 部分 mod 脚本（qt-rewired、Creepypasta JP、SKY REBORN 等）会在进入设置时往
  // optionsCodex 里挂接自定义页面。Codex 默认隐藏，并从「V-Slice 自定义选项」入口显示。
  public var optionsCodex:Codex<OptionsMenuPageName>;

  // 旧版菜单记住的光标位置（部分 mod 脚本会读写）。
  public static var rememberedSelectedIndex:Int = 0;

  /**
   * 下次进入设置时要停在哪个分类，用完即清。
   *
   * 现在浮层关掉后父 State 还在（见 {@link openCustomHitboxEditor}），这里主要是给
   * 从别处（脚本 / 其它页面）直接跳进设置页时指定落点用。
   */
  public static var pendingPage:Null<String> = null;

  /**
   * 进入设置界面前调用：在转场黑幕覆盖期间提前把 Android 屏幕切到竖屏，
   * 这样 `OptionsState.create()` 第一帧就能按竖屏尺寸构建，无需再显示竖屏加载页。
   */
  public static function prepareMobileEntry():Void
  {
    #if mobile
    funkin.mobile.util.MobileOrientation.setPortrait(true);
    #end
  }

  // ---- 彩蛋（输入 DEBUG 触发，仿 TitleState） ----
  final allowedKeys:String = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  final easterEggKeys:Array<String> = ['debug'];
  var easterEggKeysBuffer:String = '';
  var easterEggTriggered:Bool = false;

  static inline final UI_FONT_SIZE:Int = 22;

  // ========================================================================
  // 移动端竖屏（iOS 设置风格）
  // ========================================================================
  var mobileLayout:Bool = false;
  var mobileCanvasWidth:Int = 0;
  var mobileCanvasHeight:Int = 0;
  var mobileBgScrim:Null<FlxSprite> = null;
  var mobileWaitBg:Null<FlxSprite> = null;
  var mobileWaitAccent:Null<FlxSprite> = null;
  var mobileWaitText:Null<FlxText> = null;
  var mobileRootPage:Bool = true;
  var mobileTitleLabel:Null<Label> = null;
  var mobileBackButton:Null<Button> = null;
  var mobileCategories:Array<{id:String, label:String, section:String}> = [];
  var mobileLeavingTo:Null<Void->FlxState> = null;
  var mobilePendingAction:Null<Void->Void> = null;
  var mobileLeaveElapsed:Float = 0;
  var mobileTitleTween:Null<FlxTween> = null;

  /// 当前页面/按钮上的按压反馈补间（切页或销毁时统一取消并复位）。
  var buttonFxTweens:Array<{tween:FlxTween, target:Component, baseY:Float}> = [];

  // ---- 下拉框弹层动画 / 外观 ----
  var dropdownPopups:Map<DropDown, Box> = new Map();
  var dropdownTweens:Map<DropDown, FlxTween> = new Map();
  var dropdownTargetTops:Map<DropDown, Float> = new Map();
  var suppressDropDownFx:Bool = false;

  // ---- HaxeUI 滑块：扁平样式 + 拖动光环动效 ----
  var sliderGlow:Null<FlxSprite> = null;
  var sliderGlowTween:Null<FlxTween> = null;
  var sliderRingSize:Float = 0;
  var activeSlider:Null<Slider> = null;
  var sliderThumbs:Map<Slider, Component> = new Map();

  static inline final MOBILE_ROW_SLOT:Float = 132;
  static inline final MOBILE_ROW_HEIGHT:Float = 124;
  static inline final MOBILE_ROW_RADIUS:Float = 22;
  static inline final MOBILE_PAD_X:Float = 44;
  static inline final MOBILE_NAV_HEIGHT:Float = 150;

  public function new()
  {
    super();
    instance = this;
  }

  override function create():Void
  {
    // Psych/Codename 进歌后可能清过 FlxG.bitmap，HaxeUI 缓存里的旧 ImageInfo 会指向已释放的
    // FlxGraphic（空 bitmap），复用时会崩在 FlxStyleHelper.paintBackroundImage。进入设置页前清空图片缓存。
    try
    {
      @:privateAccess if (haxe.ui.Toolkit.assets != null) haxe.ui.Toolkit.assets._imageCache = null;
    }
    catch (e:Dynamic) {}

    // HaxeUI 根组件（MusicBeatState 基类 + haxeui-flixel root Box）。
    super.create();

    #if mobile
    mobileLayout = true;
    // 入口处通常已经提前调用过 setPortrait(true)；这里再保险一次，但不再等待/显示加载页。
    funkin.mobile.util.MobileOrientation.setPortrait(true);
    #end

    // 鼓点背景音。
    drumsBG = FunkinSound.load(Paths.music('offsetsLoop/drumsLoop'), 0, true, false, false, false);

    if (!mobileLayout)
    {
      // 背景：菜单同款 menuBG。仿 source-nf 的 `ChangeSprite` + `MoveSprite`：
      // 按 1.05 倍铺满屏幕，再在 update 里跟随指针做指数缓动（非线性、帧率无关）。
      optionsBG = new FlxSprite().loadGraphic(Paths.image('menuBG'));
      optionsBG.antialiasing = true;
      optionsBG.scrollFactor.set();
      optionsBG.zIndex = -100;
      add(optionsBG);
      layoutOptionsBackground();

      // 侧栏选中高亮：整块由 State 画，切换分类时平滑滑到新项（FlatNavItem 设 externalSelection）。
      navSelectionBg = new FlxSprite();
      navSelectionBg.loadGraphic(Paths.image('options/nav_selected'));
      navSelectionBg.antialiasing = true;
      navSelectionBg.scrollFactor.set();
      navSelectionBg.visible = false;
      navSelectionBg.zIndex = 105;
      add(navSelectionBg);

      // 选中项左侧的蓝色竖条也跟选中底共用同一套缓动坐标，切分类时一起非线性滑过去。
      navSelectionBar = new FlxSprite();
      navSelectionBar.loadGraphic(Paths.image('options/accent_bar'));
      navSelectionBar.antialiasing = true;
      navSelectionBar.scrollFactor.set();
      navSelectionBar.visible = false;
      navSelectionBar.zIndex = 106;
      add(navSelectionBar);

      // 行选中框：仿参考图的圆角描边，切换选中行时非线性滑动到新行。
      rowSelectionFrame = new FlxSprite();
      rowSelectionFrame.antialiasing = true;
      rowSelectionFrame.scrollFactor.set();
      rowSelectionFrame.visible = false;
      rowSelectionFrame.zIndex = 115;
      add(rowSelectionFrame);

      final bgScrim:FlxSprite = new FlxSprite(0, 0);
      bgScrim.makeGraphic(FlxG.width + 4, FlxG.height + 4, 0x33000000);
      bgScrim.scrollFactor.set();
      bgScrim.active = false;
      bgScrim.zIndex = -90;
      add(bgScrim);

      // source-nf 三块深色半透明底板：左侧分组栏 / 右侧顶栏 / 底部说明栏（全部用 PNG 贴图）。
      add(makeSkinBar(0, 0, SIDEBAR_WIDTH + 1, FlxG.height + 1, 'bar_bg'));
      add(makeSkinBar(SIDEBAR_WIDTH, 0, FlxG.width - SIDEBAR_WIDTH + 1, BAR_HEIGHT + 1, 'bar_bg'));
      add(makeSkinBar(0, FlxG.height - BAR_HEIGHT, FlxG.width + 1, BAR_HEIGHT + 1, 'down_bg'));
    }
    else
    {
      // 移动端竖屏：直接创建背景，不再先画「正在切换竖屏设置…」等待页。
      createMobileBackground();
    }

    FlatTip.suppressTooltip = true;
    listenSearchText(true);

    // HaxeUI 需要鼠标。
    Cursor.show();

    // 直接在当前帧构建界面（无加载页）；若此时屏幕尚未旋到竖屏，
    // update 里检测到画布尺寸变化后会无缝重排一次并播放入场动画。
    buildUI();
    buildOptionDescBar();

    // ---- 旧版菜单兼容层（不加入显示列表，仅供 mod 脚本挂接） ----
    optionsCodex = new Codex<OptionsMenuPageName>(Options);
    optionsCodex.addPage(Options, new OptionsMenu());
    var preferencesPage:PreferencesMenu = new PreferencesMenu();
    optionsCodex.addPage(PreferencesPage, preferencesPage);
    legacyPreferencesPage = preferencesPage;
    optionsCodex.addPage(Controls, new ControlsMenu());
    optionsCodex.exists = false;
    optionsCodex.visible = false;
    add(optionsCodex);

    // mod 脚本在 `onStateChangeEnd` 里往 codex 挂页面/选项（比 create 晚一帧），
    // 所以先同步一次，再在 update 里轮询增量。
    syncModPages();

    // 滑块拖动光环（zIndex 在 HaxeUI root 之上，只在拖动时显示）。
    ensureSliderGlowSprite();

    // 按 zIndex 重排绘制顺序：root(zIndex=110) 必须绘制在 menuBG(zIndex=-100) 之上。
    // （FlxState 不会自动按 zIndex 排序，ChartEditorState 同样在 create 末尾调用 refresh()。）
    refresh();

    if (mobileLayout)
    {
      mobileCanvasWidth = Std.int(FlxG.width);
      mobileCanvasHeight = Std.int(FlxG.height);
      // 首次进入不再有等待页：直接让设置页标题 + 分组卡片做淡入/滑入入场动画。
      startMobileEntrance();
    }

    // 注意：这里【不能】开 menuBump。HaxeUI 的 root 挂在 default camera 上，
    // 而 menuBump 每拍缩放 FlxG.camera.zoom —— UI 会跟着抖，且 haxeui-flixel 的
    // MouseHelper 用 stage 坐标做命中判定，zoom != 1 时点击位置会整体偏移。
    // menuBumpEnabled 保持 false（MusicBeatState 默认值）。
  }

  function updateMusicAndEasterEgg(elapsed:Float):Void
  {
    // 主音量统一调到 0.5（从游戏内返回时可能被调低过）。
    if (FlxG.sound.music != null) FlxG.sound.music.volume = Math.min(FlxG.sound.music.volume + 0.5 * elapsed, 0.5);
    if (drumsBG != null) drumsBG.volume = Math.min(drumsBG.volume + 0.5 * elapsed, 0.5);

    // 键位绑定捕获期间不做彩蛋检测。
    if (easterEggTriggered || pendingBind != null) return;
    var firstKey:FlxKey = FlxG.keys.firstJustPressed();
    if (firstKey == FlxKey.NONE) return;

    var keyName:String = Std.string(firstKey);
    if (allowedKeys.contains(keyName))
    {
      easterEggKeysBuffer += keyName;
      if (easterEggKeysBuffer.length > 32) easterEggKeysBuffer = easterEggKeysBuffer.substring(1);

      for (wordRaw in easterEggKeys)
      {
        var word:String = wordRaw.toUpperCase();
        if (easterEggKeysBuffer.contains(word))
        {
          // ---- 触发彩蛋 ----
          easterEggTriggered = true;
          FlxG.sound.play(Paths.sound('meme1'));
          FlxG.camera.flash(FlxColor.WHITE, 0.5);

          var easterEggText:FlxText = new FlxText(0, FlxG.height / 2 - 20, FlxG.width, "FUNK YOU DONT DO THIS!!!!!!");
          easterEggText.setFormat(Paths.uiFont(), 48, FlxColor.YELLOW, CENTER);
          easterEggText.alignment = CENTER;
          easterEggText.screenCenter();
          add(easterEggText);

          // ---- 跳转到 B 站（沿袭旧版行为） ----
          new FlxTimer().start(0.5, function(timer:FlxTimer)
          {
            WindowUtil.openURL("https://space.bilibili.com/1229491958");
          });
        }
      }
    }
  }

  // ========================================================================
  // 主布局：顶栏 + 左侧分类 + 右侧页面容器
  // ========================================================================
  /// 扁平化配色：只有三档灰 + 一个强调蓝，不再叠加主题自带的渐变与描边。
  //
  // ⚠ 这几个**不能**写成 `inline final`：设置页支持亮/暗两套配色（见 `FlatUI.setTheme`），
  // 颜色烤成编译期常量之后，切到亮色主题会变成「白面板 + 浅灰字」= 整页看不见。
  // 改成读 `FlatUI` 的静态属性，页面重建时自然拿到当前主题的颜色。
  //
  static var UI_ACCENT(get, never):Int;
  static var UI_PANEL(get, never):Int;
  static var UI_DIVIDER(get, never):Int;
  static var UI_RAISED(get, never):Int;
  static var UI_TEXT_DIM(get, never):Int;
  static var UI_TEXT_BODY(get, never):Int;

  static function get_UI_ACCENT():Int return FlatUI.ACCENT;
  static function get_UI_PANEL():Int return FlatUI.PANEL;
  static function get_UI_DIVIDER():Int return FlatUI.DIVIDER;
  static function get_UI_RAISED():Int return FlatUI.RAISED;
  static function get_UI_TEXT_DIM():Int return FlatUI.TEXT_DIM;
  static function get_UI_TEXT_BODY():Int return FlatUI.TEXT_BODY;

  /// 分类栏尺寸：仿 source-nf 左侧分组栏（20% 屏宽、深色半透明底、顶部组名 + 底部返回）。
  static inline final SIDEBAR_FRACTION:Float = 0.2;
  static inline final BAR_FRACTION:Float = 0.1;

  static var SIDEBAR_WIDTH(get, never):Float;

  static inline function get_SIDEBAR_WIDTH():Float
  {
    return Math.round(FlxG.width * SIDEBAR_FRACTION);
  }

  static var BAR_HEIGHT(get, never):Float;

  static inline function get_BAR_HEIGHT():Float
  {
    return Math.round(FlxG.height * BAR_FRACTION);
  }

  static inline final SIDEBAR_SLOT:Float = 48;
  static inline final SIDEBAR_ROW:Float = 44;

  /// source-nf 的主色（深紫灰）：侧栏/顶栏/底栏/分类卡片底色。
  static inline final NF_MAIN_COLOR:Int = 0x24232C;
  static inline final NF_PANEL_OPACITY:Float = 0.78;

  /// 枚举下拉框的尺寸。默认控件按内容量宽高，中文长选项会被截断、弹出层一行只有 28px，
  /// 1080p / 手机上都小得看不清 —— 统一在这里定，所有 `addEnumRow` 调用点一次改完。
  static inline final ENUM_DROPDOWN_WIDTH:Float = 248;
  static inline final ENUM_DROPDOWN_HEIGHT:Float = 40;
  static inline final ENUM_ITEM_HEIGHT:Float = 36;
  static inline final ENUM_FONT_SIZE:Int = 16;

  // ========================================================================
  // 移动端竖屏布局（iOS Settings 风格）
  // ========================================================================

  function createMobileBackground():Void
  {
    // 移动端竖屏背景：menuBG 等比铺满 + 指针视差，再压一层半透明遮罩保证卡片和文字可读。
    optionsBG = new FlxSprite().loadGraphic(Paths.image('menuBG'));
    optionsBG.antialiasing = true;
    optionsBG.scrollFactor.set();
    optionsBG.zIndex = -100;
    add(optionsBG);
    layoutOptionsBackground();

    mobileBgScrim = new FlxSprite(0, 0);
    mobileBgScrim.makeGraphic(Std.int(FlxG.width) + 4, Std.int(FlxG.height) + 4, FlatUI.isDark ? 0x8C000000 : 0x59000000);
    mobileBgScrim.scrollFactor.set();
    mobileBgScrim.active = false;
    mobileBgScrim.zIndex = -90;
    add(mobileBgScrim);
  }

  /**
   * 首次进入 / 旋转完成后播放设置页入场：标题淡入 + 分组卡片依次滑入淡入。
   * 替代原来的「正在切换竖屏设置…」等待加载页。
   */
  function startMobileEntrance():Void
  {
    animateMobileTitle();
    if (pageScroll != null) animatePageRowsIn(1);
  }

  /**
   * 进入设置时若 Android 还没旋完屏（比如从站内其它页面返回），
   * 画布尺寸变化后把 HaxeUI 页面重排到新尺寸，不显示加载页也不留错位。
   */
  function relayoutMobileForCanvas():Void
  {
    if (!mobileLayout) return;
    mobileCanvasWidth = Std.int(FlxG.width);
    mobileCanvasHeight = Std.int(FlxG.height);

    if (mobileBgScrim != null)
    {
      mobileBgScrim.makeGraphic(Std.int(FlxG.width) + 4, Std.int(FlxG.height) + 4, FlatUI.isDark ? 0x8C000000 : 0x59000000);
    }
    layoutOptionsBackground();

    final prevPage:String = currentPageId != '' ? currentPageId : 'root';
    suppressDropDownFx = true;
    cancelRowFadeTweens();
    pageScroll = null;
    pageContainer = null;
    mobileBackButton = null;
    mobileTitleLabel = null;
    resetBtn = null;

    root.removeAllComponents();
    buildMobileUI();
    if (prevPage != 'root')
    {
      showMobilePage(prevPage, false);
    }

    try
    {
      @:privateAccess haxe.ui.core.Screen.instance.onContainerResize();
    }
    catch (e:Dynamic) {}

    refresh();
    suppressDropDownFx = false;
    startMobileEntrance();
  }

  function addMobileCategory(id:String, label:String, section:String):Void
  {
    mobileCategories.push({id: id, label: label, section: section});
  }

  function mobileCategoryLabel(id:String):String
  {
    for (cat in mobileCategories)
    {
      if (cat.id == id) return cat.label;
    }
    if (id.startsWith('modpage:')) return id.substr('modpage:'.length);
    return '设置';
  }

  function buildMobileUI():Void
  {
    root.percentWidth = 100;
    root.percentHeight = 100;
    root.zIndex = 110;
    root.padding = 0;
    applyFont(root);
    root.customStyle.fontSize = 38;
    root.customStyle.backgroundColor = FlatUI.BG;
    // 根容器透明，让下面的 menuBG 背景透出来（遮罩由 createMobileBackground 的 bgScrim 负责）。
    root.customStyle.backgroundOpacity = 0.0;

    // 分类与桌面端保持同一组入口（移动端隐藏「开发人员」、保留「虚拟按键」）。
    mobileCategories = [];
    addMobileCategory('preferences', L10n.t('options.ui_偏好设置_074629'), '通用');
    addMobileCategory('graphics', L10n.t('options.ui_图形_9be72b'), '通用');
    addMobileCategory('audio', L10n.t('options.ui_音频_726dd5'), '通用');
    addMobileCategory('personalization', L10n.t('options.ui_个性化_45b21b'), '通用');
    addMobileCategory('controls', L10n.t('options.ui_键位_b29ac5'), '游玩');
    #if (mobile || virtual_controls)
    addMobileCategory('hitbox', L10n.t('options.ui_虚拟按键_ab6a07'), '游玩');
    #end
    addMobileCategory('psychSettings', 'Psych 设置', '引擎');
    addMobileCategory('codenameSettings', 'Codename 设置', '引擎');
    #if FEATURE_LAG_ADJUSTMENT
    addMobileCategory('offsets', L10n.t('options.ui_延迟调整_df0d9a'), '游玩');
    #end
    addMobileCategory('mods', L10n.t('options.ui_Mod管理_575492'), '模组');
    addMobileCategory('modSettings', L10n.t('options.ui_Mod设置_5888d9'), '模组');
    addMobileCategory('vsliceModOptions', L10n.t('options.ui_VSlice自定义选项_d31090'), '模组');
    #if android
    addMobileCategory('dataFolder', L10n.t('options.ui_打开数据文件夹_48c214'), '系统');
    #end
    addMobileCategory('mystery', L10n.t('options.ui_作弊码_e31b3b'), '系统');

    final page:VBox = new VBox();
    page.percentWidth = 100;
    page.percentHeight = 100;
    page.paddingLeft = MOBILE_PAD_X;
    page.paddingRight = MOBILE_PAD_X;
    page.paddingTop = 54;
    page.paddingBottom = 64;
    page.verticalSpacing = 18;
    applyFont(page);
    root.addComponent(page);

    // iOS 风格顶部导航栏：左侧返回 / 中间大标题 / 右侧重置。
    var nav:HBox = new HBox();
    nav.percentWidth = 100;
    nav.height = MOBILE_NAV_HEIGHT;
    nav.verticalAlign = 'center';
    nav.horizontalSpacing = 18;
    applyFont(nav);
    page.addComponent(nav);

    mobileBackButton = new Button();
    mobileBackButton.text = '‹ 返回';
    mobileBackButton.fontSize = 48;
    mobileBackButton.color = FlatUI.ACCENT;
    mobileBackButton.paddingLeft = 12;
    mobileBackButton.paddingRight = 12;
    mobileBackButton.paddingTop = 10;
    mobileBackButton.paddingBottom = 10;
    mobileBackButton.customStyle.backgroundColor = FlatUI.BG;
    mobileBackButton.customStyle.backgroundColorEnd = FlatUI.BG;
    mobileBackButton.customStyle.backgroundOpacity = 0.0;
    mobileBackButton.customStyle.borderSize = 0;
    applyFont(mobileBackButton);
    mobileBackButton.onClick = function(_:MouseEvent)
    {
      if (mobileRootPage) exitToMainMenu();
      else showPage('root');
    };
    attachPressFx(mobileBackButton, 0.55, 0.82);
    nav.addComponent(mobileBackButton);

    mobileTitleLabel = FlatUI.caption('设置', 84, FlatUI.TEXT);
    mobileTitleLabel.customStyle.fontBold = true;
    mobileTitleLabel.verticalAlign = 'center';
    mobileTitleLabel.percentWidth = 60;
    applyFont(mobileTitleLabel);
    nav.addComponent(mobileTitleLabel);

    nav.addComponent(FlatUI.stretch());

    resetBtn = makeFlatButton(L10n.t('options.ui_重置_8c2d14'), false);
    resetBtn.width = 220;
    resetBtn.height = 92;
    resetBtn.fontSize = 40;
    resetBtn.horizontalAlign = 'center';
    resetBtn.verticalAlign = 'center';
    resetBtn.onClick = function(_:MouseEvent)
    {
      onResetButtonClicked();
    };
    applyFont(resetBtn);
    attachPressFx(resetBtn);
    nav.addComponent(resetBtn);

    pageContainer = new Box();
    pageContainer.percentWidth = 100;
    pageContainer.percentHeight = 100;
    pageContainer.padding = 0;
    applyFont(pageContainer);
    page.addComponent(pageContainer);

    final initialPage:Null<String> = pendingPage;
    pendingPage = null;
    showPage(initialPage ?? 'root');
  }

  function updateMobileNav(title:String, isRoot:Bool):Void
  {
    mobileRootPage = isRoot;
    if (mobileTitleLabel != null)
    {
      mobileTitleLabel.text = title;
      FlatUI.repaint(mobileTitleLabel);
    }
    if (mobileBackButton != null)
    {
      mobileBackButton.text = isRoot ? '‹ 返回' : '‹ 设置';
      FlatUI.repaint(mobileBackButton);
    }
    if (resetBtn != null) resetBtn.visible = !isRoot;
  }

  function showMobilePage(id:String, animateSwitch:Bool):Void
  {
    final wasRoot:Bool = mobileRootPage;
    final goingBack:Bool = (id == 'root' && !wasRoot);
    mobileRootPage = (id == 'root');
    suppressDropDownFx = true;
    cancelRowFadeTweens();
    pageResetActions = [];
    rowSearchEntries = [];
    selectableRows = [];
    pageTitleRows = [];
    selectedRow = null;
    selectedSidebarItem = null;
    pageContainer.removeAllComponents();

    pageScroll = new FlatScroll();
    pageScroll.slotHeight = MOBILE_ROW_SLOT;
    pageContainer.addComponent(pageScroll);

    if (id == 'root')
    {
      currentPageId = 'root';
      updateMobileNav('设置', true);
      buildMobileRootPage(pageScroll);
    }
    else
    {
      updateMobileNav(mobileCategoryLabel(id), false);
      try
      {
        buildPageContent(id);
      }
      catch (error:Dynamic)
      {
        trace(' WARNING '.warning() + '[OptionsState] 构建页面 "$id" 失败：$error');
        var hint:Label = FlatUI.caption('这一页加载失败：$error', 26, FlatUI.TEXT_DIM);
        hint.percentWidth = 100;
        hint.wordWrap = true;
        hint.height = 120;
        addPageRow(hint, 2);
      }
    }

    selectedRow = selectableRows.length > 0 ? selectableRows[0] : null;
    attachPageButtonFx();
    if (animateSwitch)
    {
      animateMobileTitle();
      animatePageRowsIn(goingBack ? -1 : 1);
    }
    else
    {
      for (row in selectableRows)
      {
        if (row != null) row.alpha = 1;
      }
    }
    suppressDropDownFx = false;
  }

  function animateMobileTitle():Void
  {
    if (mobileTitleLabel == null) return;
    if (mobileTitleTween != null)
    {
      if (mobileTitleTween.active) mobileTitleTween.cancel();
      mobileTitleTween = null;
    }
    mobileTitleLabel.alpha = 0.0;
    final tw:FlxTween = FlxTween.tween(mobileTitleLabel, {alpha: 1}, 0.32, {
      ease: FlxEase.cubeOut,
      startDelay: 0.03
    });
    mobileTitleTween = tw;
    tw.onComplete = function(_:FlxTween)
    {
      if (mobileTitleTween == tw) mobileTitleTween = null;
    };
  }

  function buildMobileRootPage(scroll:FlatScroll):Void
  {
    var lastSection:String = '';
    for (cat in mobileCategories)
    {
      if (cat.section != lastSection)
      {
        lastSection = cat.section;
        var header:Label = FlatUI.caption(cat.section, 40, FlatUI.TEXT_DIM);
        header.percentWidth = 100;
        header.paddingLeft = 16;
        header.paddingTop = 24;
        header.verticalAlign = 'bottom';
        applyFont(header);
        addPageRow(header, 1);
      }

      var card:Box = new Box();
      card.percentWidth = 100;
      card.paddingLeft = 30;
      card.paddingRight = 26;
      applyFont(card);
      card.customStyle.backgroundColor = FlatUI.isDark ? 0x1C1C1E : 0xFFFFFF;
      card.customStyle.backgroundOpacity = 1.0;
      card.customStyle.borderRadius = MOBILE_ROW_RADIUS;
      card.customStyle.borderSize = 0;

      var row:HBox = new HBox();
      row.percentWidth = 100;
      row.percentHeight = 100;
      row.verticalAlign = 'center';
      applyFont(row);
      card.addComponent(row);

      var label:Label = FlatUI.caption(cat.label, 48, FlatUI.TEXT);
      label.verticalAlign = 'center';
      applyFont(label);
      row.addComponent(label);

      var spacer:Box = FlatUI.stretch();
      row.addComponent(spacer);

      var chevron:Label = FlatUI.caption('›', 64, FlatUI.TEXT_DIM);
      chevron.verticalAlign = 'center';
      applyFont(chevron);
      row.addComponent(chevron);

      final catId:String = cat.id;
      card.onClick = function(_:MouseEvent)
      {
        selectCategory(catId);
      };
      attachPressFx(card, 0.72, 0.94);

      rowSearchEntries.push({view: card, text: cat.label});
      addPageRow(card, 1);
    }
  }

  function buildUI():Void
  {
    if (mobileLayout)
    {
      buildMobileUI();
      return;
    }
    root.percentWidth = 100;
    root.percentHeight = 100;
    root.zIndex = 110;
    root.padding = 0;
    applyFont(root);
    // 全局基准字号：未显式设置 fontSize 的控件（复选框/滑块/下拉框/按钮等）从此级联。
    root.customStyle.fontSize = UI_FONT_SIZE;
    // 根容器完全透明，让下面的 menuBG 透出来（面板/行各自带半透明底色，见 FlatUI.panel/row）。
    root.customStyle.backgroundColor = FlatUI.BG;
    root.customStyle.backgroundOpacity = 0.0;

    // source-nf 式布局：左侧整高分组栏（顶部组名 + 可折叠成员 + 底部返回），
    // 右侧 = 顶栏（搜索 + 重置） + 中间分类卡片 + 底栏（说明文字 + 清除数据按钮）。
    final sidebarW:Float = SIDEBAR_WIDTH;
    final barH:Float = BAR_HEIGHT;
    final rightW:Float = FlxG.width - sidebarW;

    var layout:HBox = new HBox();
    layout.percentWidth = 100;
    layout.percentHeight = 100;
    layout.padding = 0;
    layout.horizontalSpacing = 0;
    applyFont(layout);
    root.addComponent(layout);

    // ---- 左侧分组栏 ----
    var sidebar:VBox = new VBox();
    sidebar.width = sidebarW;
    sidebar.height = FlxG.height;
    sidebar.padding = 0;
    sidebar.verticalSpacing = 0;
    applyFont(sidebar);
    layout.addComponent(sidebar);

    // 组头（仿 NaviGroup）：主题色竖条 + 组名 + 折叠箭头。
    var groupHeader:HBox = new HBox();
    groupHeader.width = sidebarW;
    groupHeader.height = barH;
    groupHeader.paddingLeft = 18;
    groupHeader.paddingRight = 12;
    groupHeader.horizontalSpacing = 10;
    applyFont(groupHeader);
    sidebar.addComponent(groupHeader);

    var groupStripe:Box = new Box();
    groupStripe.width = 5;
    groupStripe.height = Math.round(barH * 0.42);
    groupStripe.verticalAlign = 'center';
    FlatUI.applySkin(groupStripe, 'accent_bar');
    applyFont(groupStripe);
    groupHeader.addComponent(groupStripe);

    var groupTitle:Label = FlatUI.caption(L10n.t('options.ui_设置_e366cc'), 22, FlatUI.TEXT);
    groupTitle.customStyle.fontBold = true;
    groupTitle.verticalAlign = 'center';
    applyFont(groupTitle);
    groupHeader.addComponent(groupTitle);

    var groupArrowSpacer:Box = FlatUI.stretch();
    groupHeader.addComponent(groupArrowSpacer);

    var groupArrow:Label = FlatUI.caption('▾', 20, FlatUI.ACCENT);
    groupArrow.verticalAlign = 'center';
    applyFont(groupArrow);
    groupHeader.addComponent(groupArrow);

    // 成员列表（仿 NaviMember）：默认展开，点击组头折叠/展开。
    sidebarScroll = new FlatScroll();
    sidebarScroll.slotHeight = SIDEBAR_SLOT;
    sidebarScroll.width = sidebarW;
    sidebarScrollHeight = FlxG.height - barH * 2;
    sidebarScroll.height = sidebarScrollHeight;
    sidebar.addComponent(sidebarScroll);

    groupHeader.onClick = function(_:MouseEvent)
    {
      sidebarMembersOpen = !sidebarMembersOpen;
      sidebarScroll.visible = sidebarMembersOpen;
      if (sidebarScroll.visible) sidebarScroll.height = sidebarScrollHeight;
      groupArrow.text = sidebarMembersOpen ? '▾' : '▸';
      FlatUI.repaint(groupArrow);
    };

    // 底部返回按钮（仿 GeneralBack，占侧栏底部 10% 高）。
    var backButton:Button = makeNfBarButton(L10n.t('freeplay.ui_返回_5f4112'), 22);
    backButton.width = sidebarW;
    backButton.height = barH;
    backButton.horizontalAlign = 'center';
    backButton.verticalAlign = 'center';
    backButton.customStyle.borderRadius = 0;
    backButton.onClick = function(_:MouseEvent)
    {
      exitToMainMenu();
    };
    attachPressFx(backButton);
    sidebar.addComponent(backButton);

    // ---- 右侧区域 ----
    var right:VBox = new VBox();
    right.width = rightW;
    right.height = FlxG.height;
    right.padding = 0;
    right.verticalSpacing = 0;
    applyFont(right);
    layout.addComponent(right);

    // 顶栏（仿 specBG + SearchButton + ResetButton）
    final sidePad:Float = Math.round(FlxG.width * 0.02);
    final topRowH:Float = Math.round(barH * 0.6);
    final searchW:Float = Math.round(rightW * 0.5);
    final resetW:Float = rightW - sidePad * 2 - searchW - 12;

    var topBar:HBox = new HBox();
    topBar.width = rightW;
    topBar.height = barH;
    topBar.paddingLeft = sidePad;
    topBar.paddingRight = sidePad;
    topBar.paddingTop = Math.round((barH - topRowH) * 0.5);
    topBar.paddingBottom = Math.round((barH - topRowH) * 0.5);
    topBar.horizontalSpacing = 12;
    applyFont(topBar);
    right.addComponent(topBar);

    searchBox = new HBox();
    searchBox.width = searchW;
    searchBox.height = topRowH;
    searchBox.paddingLeft = 16;
    searchBox.paddingRight = 16;
    FlatUI.applySkin(searchBox, 'search', 16, 16, 48, 28);
    applyFont(searchBox);
    searchBox.onClick = function(_:MouseEvent)
    {
      searchFocused = true;
      updateSearchLabel();
    };
    topBar.addComponent(searchBox);

    searchLabel = FlatUI.caption(L10n.t('options.ui_搜索设置_3fa1b6'), 18, 0xFFFFFF);
    searchLabel.percentWidth = 100;
    searchLabel.verticalAlign = 'center';
    applyFont(searchLabel);
    searchBox.addComponent(searchLabel);

    resetBtn = makeNfBarButton(L10n.t('options.ui_重置_8c2d14'), 20);
    resetBtn.width = resetW;
    resetBtn.height = topRowH;
    resetBtn.horizontalAlign = 'center';
    resetBtn.verticalAlign = 'center';
    FlatUI.applySkin(resetBtn, 'button', 12, 12, 52, 24);
    applyFont(resetBtn);
    resetBtn.onClick = function(_:MouseEvent)
    {
      onResetButtonClicked();
    };
    applyFont(resetBtn);
    attachPressFx(resetBtn);
    topBar.addComponent(resetBtn);

    // 中间内容卡片（仿 OptionCata：深色半透明圆角卡片 + 2% 左右留白）
    final midH:Float = FlxG.height - barH * 2;
    var contentWrap:HBox = new HBox();
    contentWrap.width = rightW;
    contentWrap.height = midH;
    contentWrap.paddingLeft = sidePad;
    contentWrap.paddingRight = sidePad;
    contentWrap.paddingTop = 10;
    contentWrap.paddingBottom = 10;
    applyFont(contentWrap);
    right.addComponent(contentWrap);

    pageContainer = FlatUI.panel();
    pageContainer.paddingLeft = 18;
    pageContainer.paddingRight = 18;
    pageContainer.paddingTop = 14;
    pageContainer.paddingBottom = 14;
    applyFont(pageContainer);
    contentWrap.addComponent(pageContainer);

    // 底栏右侧的「清除数据」功能按钮（仿 source-nf 右下角 Special Function）。
    var bottomBar:HBox = new HBox();
    bottomBar.width = rightW;
    bottomBar.height = barH;
    bottomBar.paddingRight = sidePad;
    bottomBar.paddingLeft = sidePad;
    bottomBar.paddingTop = Math.round((barH - topRowH) * 0.5);
    bottomBar.paddingBottom = Math.round((barH - topRowH) * 0.5);
    applyFont(bottomBar);
    right.addComponent(bottomBar);

    bottomBar.addComponent(FlatUI.stretch());

    specialBtn = makeNfBarButton(L10n.t('options.ui_清除数据_d81f0b'), 17);
    specialBtn.width = Math.round(FlxG.width * 0.15);
    specialBtn.height = topRowH;
    specialBtn.horizontalAlign = 'center';
    specialBtn.verticalAlign = 'center';
    FlatUI.applySkin(specialBtn, 'button', 12, 12, 52, 24);
    applyFont(specialBtn);
    specialBtn.onClick = function(_:MouseEvent)
    {
      clearDataPrompt();
    };
    applyFont(specialBtn);
    attachPressFx(specialBtn);
    bottomBar.addComponent(specialBtn);

    updateSearchLabel();

    // ---- 分类按钮（仿 source-nf 的 NaviMember 列表；返回与清除数据已移到上下栏/底栏） ----
    addCategory('preferences', L10n.t('options.ui_偏好设置_074629'));
    addCategory('graphics', L10n.t('options.ui_图形_9be72b'));
    addCategory('audio', L10n.t('options.ui_音频_726dd5'));
    addCategory('personalization', L10n.t('options.ui_个性化_45b21b'));
    #if !mobile
    addCategory('developer', L10n.t('options.ui_开发人员_c5a5cf'));
    #end
    addCategory('controls', L10n.t('options.ui_键位_b29ac5'));
    #if (mobile || virtual_controls)
    addCategory('hitbox', L10n.t('options.ui_虚拟按键_ab6a07'));
    #end
    addCategory('psychSettings', 'Psych 设置');
    addCategory('codenameSettings', 'Codename 设置');
    addCategory('mods', L10n.t('options.ui_Mod管理_575492'));
    addCategory('modSettings', L10n.t('options.ui_Mod设置_5888d9'));
    addCategory('vsliceModOptions', L10n.t('options.ui_VSlice自定义选项_d31090'));
    #if FEATURE_LAG_ADJUSTMENT
    addCategory('offsets', L10n.t('options.ui_延迟调整_df0d9a'));
    #end
    #if android
    addCategory('dataFolder', L10n.t('options.ui_打开数据文件夹_48c214'));
    #end
    addCategory('mystery', L10n.t('options.ui_作弊码_e31b3b'));

    // mod 注册的自定义设置页插到列表末尾。
    sidebarInsertIndex = (sidebarScroll == null) ? 0 : sidebarScroll.getRowCount();

    // 从独立子页面（自定义按键编辑器）回来时直接停在那页。
    final initialPage:Null<String> = pendingPage;
    pendingPage = null;
    showPage(initialPage ?? 'preferences');
  }

  /** 顶栏/底栏按钮：source-nf 的深色实心矩形按钮。 */
  function makeNfBarButton(text:String, fontSize:Int):Button
  {
    var button:Button = new Button();
    button.text = text;
    button.fontSize = mobileLayout ? Math.round(fontSize * 2.0) : fontSize;
    button.color = 0xFFFFFF;
    button.paddingLeft = 12;
    button.paddingRight = 12;
    applyFont(button);
    flattenButton(button);
    FlatUI.applySkin(button, 'button', 12, 12, 52, 24);
    button.color = 0xFFFFFF;
    return button;
  }

  function addCategory(id:String, label:String):Void
  {
    if (mobileLayout) return;
    var item:FlatNavItem = makeSidebarItem(label);
    item.onClick = function(_:MouseEvent)
    {
      selectCategory(id);
    };
    if (sidebarScroll != null) sidebarScroll.addRow(item);
    sidebarButtons.set(id, item);
    if (sidebarOrder.indexOf(id) < 0) sidebarOrder.push(id);
  }

  /**
   * 侧栏项：纯文字 + 半透明圆角底（见 `FlatNavItem`）。
   */
  function makeSidebarItem(label:String):FlatNavItem
  {
    final item:FlatNavItem = new FlatNavItem(label, SIDEBAR_ROW);
    // 选中底由 `navSelectionBg` 整块滑动绘制，避免新旧两项同时亮起/硬切。
    item.externalSelection = true;
    attachPressFx(item);
    return item;
  }

  /**
   * 扁平按钮：纯色底 + 圆角，没有渐变、没有描边。
   *
   * 主题里的 `.button` 用 `background: A B vertical` 声明了渐变，只覆盖 `backgroundColor`
   * 仍会从新颜色渐变回主题色，所以 `backgroundColorEnd` 必须一起写成同一个值。
   */
  /** 用 PNG 贴图铺一块背景条（替代 makeGraphic 代码绘色）。 */
  function makeSkinBar(x:Float, y:Float, w:Float, h:Float, key:String):FlxSprite
  {
    final sprite:FlxSprite = new FlxSprite(x, y);
    sprite.loadGraphic(Paths.image('options/$key'));
    sprite.setGraphicSize(Std.int(w), Std.int(h));
    sprite.updateHitbox();
    sprite.scrollFactor.set();
    sprite.active = false;
    sprite.zIndex = -86;
    return sprite;
  }

  /** 用 `divider.png` 拉一条分割线（替代代码填色 Box）。 */
  function makePngDivider():Box
  {
    var line:Box = new Box();
    line.percentWidth = 100;
    line.height = 1;
    line.padding = 0;
    FlatUI.applySkin(line, 'divider');
    return line;
  }

  /**
   * 底部选项解释文字（仿 source-nf TipButton）：底栏背景已由 downBG 提供，
   * 这里只放主题色文字，悬停选项时显示完整解释。
   */
  function buildOptionDescBar():Void
  {
    if (mobileLayout) return;
    final x:Float = SIDEBAR_WIDTH + Math.round(FlxG.width * 0.02);
    final w:Int = Std.int(Math.max(160, FlxG.width - x - Math.round(FlxG.width * 0.15) - Math.round(FlxG.width * 0.02) - 16));
    final barH:Float = BAR_HEIGHT;
    final fontSize:Int = 18;

    optionDescText = new FlxText(x, FlxG.height - barH + Std.int((barH - fontSize * 1.25) * 0.5), w, '', fontSize);
    optionDescText.setFormat(Paths.UI_FONT_PATH, fontSize, 0xFF000000 | FlatUI.ACCENT, LEFT, FlxColor.TRANSPARENT);
    optionDescText.scrollFactor.set(0, 0);
    optionDescText.zIndex = 133;
    add(optionDescText);

    lastOptionDescText = '';
    updateOptionDescBar();
  }

  function updateOptionDescBar():Void
  {
    if (optionDescText == null) return;

    final visible:Bool = !legacyModOptionsActive;
    optionDescText.visible = visible;
    if (!visible) return;

    final hovered:String = FlatTip.hoveredText();
    final text:String = (hovered != null && hovered.length > 0) ? hovered : 'N/A';
    if (text != lastOptionDescText)
    {
      lastOptionDescText = text;
      optionDescText.text = text;
      optionDescText.color = 0xFF000000 | FlatUI.ACCENT;
    }
  }

  // ---- source-nf 顶栏：搜索 / 重置 ----

  function listenSearchText(listen:Bool):Void
  {
    final window:Null<Window> = FlxG.stage?.window;
    if (window == null) return;
    window.onTextInput.remove(handleSearchText);
    if (listen) window.onTextInput.add(handleSearchText);
  }

  function handleSearchText(text:String):Void
  {
    if (!searchFocused || text == null || text.length == 0) return;

    final buf:StringBuf = new StringBuf();
    for (i in 0...text.length)
    {
      final code:Int = StringTools.fastCodeAt(text, i);
      if (code >= 32 && code != 127) buf.addChar(code);
    }
    if (buf.length == 0) return;
    setSearchQuery(searchQuery + buf.toString());
  }

  function setSearchQuery(query:String):Void
  {
    if (query.length > 32) query = query.substr(0, 32);
    if (query == searchQuery) return;
    searchQuery = query;
    updateSearchLabel();
    if (currentPageId != '') showPage(currentPageId);
  }

  function updateSearchLabel():Void
  {
    if (searchLabel == null || searchBox == null) return;
    searchLabel.text = searchQuery.length > 0 ? searchQuery : L10n.t('options.ui_搜索设置_3fa1b6');
    searchLabel.alpha = searchQuery.length > 0 ? 1.0 : 0.62;
    searchLabel.color = searchFocused ? FlatUI.ACCENT : 0xFFFFFF;
    if (searchFocused) FlatUI.applySkin(searchBox, 'search_focus', 16, 16, 48, 28);
    else FlatUI.applySkin(searchBox, 'search', 16, 16, 48, 28);
    FlatUI.repaint(searchLabel);
    FlatUI.repaint(searchBox);
  }

  function onResetButtonClicked():Void
  {
    if (resetBtn == null) return;
    if (!resetConfirmArmed)
    {
      resetConfirmArmed = true;
      resetConfirmTimer = 2.0;
      resetBtn.text = L10n.t('options.ui_确认_6e4b2a');
      FlatUI.repaint(resetBtn);
      return;
    }

    resetConfirmArmed = false;
    resetConfirmTimer = 0;
    resetBtn.text = L10n.t('options.ui_重置_8c2d14');
    FlatUI.repaint(resetBtn);

    if (pageResetActions.length > 0)
    {
      for (action in pageResetActions) action();
      showPage(currentPageId);
    }
  }

  function rowSearchKey(view:Component):Null<String>
  {
    for (entry in rowSearchEntries)
    {
      if (entry.view == view) return entry.text;
    }
    return null;
  }

  override function destroy():Void
  {
    if (mobileLayout) funkin.mobile.util.MobileOrientation.setPortrait(false);
    suppressDropDownFx = true;
    // 还开着确认框就直接离开设置页：先正常关掉它（清掉按钮动效并移除 overlay），
    // 别让入场淡入补间在销毁后还往已销毁的组件上写 alpha。
    closeConfirm();
    cancelRowFadeTweens();
    listenSearchText(false);
    FlatTip.suppressTooltip = false;
    super.destroy();
  }

  function makeFlatButton(text:String, accent:Bool):Button
  {
    var button:Button = makeNfBarButton(text, 16);
    button.paddingLeft = mobileLayout ? 26 : 16;
    button.paddingRight = mobileLayout ? 26 : 16;
    button.paddingTop = mobileLayout ? 16 : 9;
    button.paddingBottom = mobileLayout ? 16 : 9;
    if (accent) FlatUI.applySkin(button, 'button_accent', 12, 12, 52, 24);
    return button;
  }

  function selectCategory(id:String):Void
  {
    switch (id)
    {
      case 'offsets':
        // 校准小游戏（重交互）保留 FlxG 实现。
        switchOutTo(() -> new OffsetCalibrationHostState());
      case 'vsliceModOptions':
        openLegacyModOptions();
      case 'dataFolder':
        // 安卓上 mod 在手机存储根目录的 `.Microengine/mods`，不能再拼 applicationStorageDirectory。
        FileUtil.openFolder(ModRegistry.modsRoot() ?? PolymodHandler.getModFolder());
      case 'mystery':
        NumberCodeSubState.openLinkUI();
      case 'clearData':
        clearDataPrompt();
      case 'exit':
        exitToMainMenu();
      default:
        showPage(id);
    }
  }

  function showPage(id:String):Void
  {
    if (mobileLayout)
    {
      showMobilePage(id, currentPageId != '' && currentPageId != id);
      return;
    }
    final previousPageId:String = currentPageId;
    final animateSwitch:Bool = previousPageId != '' && previousPageId != id;

    suppressDropDownFx = true;

    // 高亮当前分类（仅视觉提示）。
    selectedSidebarItem = null;
    for (catId => item in sidebarButtons)
    {
      final isSelected:Bool = (catId == id);
      item.selected = isSelected;
      if (isSelected) selectedSidebarItem = item;
    }

    cancelRowFadeTweens();
    pageResetActions = [];
    rowSearchEntries = [];
    selectableRows = [];
    pageTitleRows = [];
    selectedRow = null;
    pageContainer.removeAllComponents();

    // 单列 + 等槽滚动列表。不能直接用 haxeui 的 ScrollView：flixel 后端没有它的实现，
    // 内容完全不渲染；也没有裁剪能力，内容上移会直接画出面板外。`FlatScroll` 用「整行
    // 槽位 + 只显示视口内的行」实现等效滚动，行高统一成 52（槽 56）。
    pageScroll = new FlatScroll();
    pageContainer.addComponent(pageScroll);

    // 页面构建整体兜一层 try/catch：某一页抛异常时，玩家看到的是**一块写着原因的提示**
    // 而不是"点了没反应/整页空白"（后者会被当成"进不去"，且日志里除了栈没有任何线索）。
    try
    {
      buildPageContent(id);
    }
    catch (error:Dynamic)
    {
      trace(' WARNING '.warning() + '[OptionsState] 构建页面 "$id" 失败：$error');
      var hint:Label = FlatUI.caption(L10n.t('options.ui_这一页加载失败error_0b4ad3', [error]), 15, FlatUI.TEXT_DIM);
      hint.percentWidth = 100;
      hint.wordWrap = true;
      hint.height = 80;
      hint.paddingLeft = 8;
      addPageRow(hint, 2);
    }

    // 选中框默认落在第一行（和参考图一致：鼠标不在列表上时也保留一个当前项）。
    selectedRow = selectableRows.length > 0 ? selectableRows[0] : null;
    attachPageButtonFx();

    if (animateSwitch)
    {
      // 桌面也按侧栏先后顺序给方向：往下切分类从右滑入，往回切从左滑入（原来恒传 1）。
      final fromIdx:Int = sidebarOrder.indexOf(previousPageId);
      final toIdx:Int = sidebarOrder.indexOf(id);
      final direction:Int = (fromIdx >= 0 && toIdx >= 0 && toIdx < fromIdx) ? -1 : 1;
      animatePageRowsIn(direction);
    }
    else
    {
      for (row in selectableRows)
      {
        if (row != null) row.alpha = 1;
      }
    }
    suppressDropDownFx = false;
  }

  function cancelRowFadeTweens():Void
  {
    for (tw in rowFadeTweens)
    {
      if (tw != null) tw.cancel();
    }
    rowFadeTweens = [];

    if (pageScroll != null) pageScroll.cancelIntro();

    if (mobileTitleTween != null)
    {
      if (mobileTitleTween.active) mobileTitleTween.cancel();
      mobileTitleTween = null;
    }

    for (fx in buttonFxTweens)
    {
      if (fx.tween != null && fx.tween.active) fx.tween.cancel();
      if (fx.target == null) continue;
      // 目标可能已经被 HaxeUI 销毁（例如确认框关闭时把「确定/取消」按钮连同 overlay 一起
      // `removeComponent` 掉了）：销毁后 `_surface` 为空，再写 alpha 会空引用崩溃。
      try
      {
        fx.target.alpha = 1;
        fx.target.y = fx.baseY;
      }
      catch (e:Dynamic) {}
    }
    buttonFxTweens = [];

    cancelDropDownFx();
    cancelSliderGlow();
  }

  /**
   * 切换分类时的新页入场：行按顺序淡入 + 侧向轻滑入位。
   * `direction = 1` 从右滑入（进入设置分组 / 切换分类），`-1` 从左滑入（返回设置首页）。
   * 只对真正切页触发；搜索过滤/重置重建同一页不抖。
   */
  function animatePageRowsIn(direction:Int = 1):Void
  {
    if (pageScroll == null) return;
    final rows:Array<Component> = pageScroll.getRowViews();
    final stagger:Float = mobileLayout ? 0.028 : 0.018;
    final duration:Float = mobileLayout ? 0.3 : 0.24;
    pageScroll.playIntro(direction, mobileLayout ? 0.36 : 0.28, mobileLayout ? 48 : 28, stagger);

    var index:Int = 0;
    for (row in rows)
    {
      if (row != null)
      {
        row.alpha = 0;
        final delay:Float = index * stagger;
        final current:Component = row;
        final tw:FlxTween = FlxTween.tween(current, {alpha: 1}, duration, {
          ease: FlxEase.cubeOut,
          startDelay: delay,
          onComplete: function(_:FlxTween)
          {
            current.alpha = 1;
          }
        });
        rowFadeTweens.push(tw);
        index++;
      }
    }
  }

  /**
   * 给当前页里的所有 Button 挂上按压动画（按下微沉 + 回弹），
   * 覆盖页面内直接 `new Button()` 的控件，不需要逐个改造。
   */
  function attachPageButtonFx():Void
  {
    if (pageScroll == null) return;
    attachButtonFxRecursive(pageScroll);
  }

  function attachButtonFxRecursive(component:Component):Void
  {
    if (component == null) return;
    // Slider 内部的拇指/轨道是 HaxeUI 自己管理的 Button，不能被通用按压动画改 alpha/y。
    if (Std.isOfType(component, Slider)) return;
    if (Std.isOfType(component, Button)) attachPressFx(component);
    for (child in component.childComponents)
    {
      attachButtonFxRecursive(child);
    }
  }

  /**
   * 通用按压/悬停反馈：
   * - 悬停：轻微提亮（透明度微降，桌面端）；
   * - 按下：0.06s 快速压暗 + 向下沉 2~5px；
   * - 松开：backOut 回弹到原位。
   * 用 alpha + y（FlxSpriteGroup 子位移）实现，不触碰 HaxeUI 的布局尺寸，避免命中框漂移。
   */
  /**
   * HaxeUI 组件是否仍然存活（未销毁）。
   *
   * 确认框/整页重建会把按钮连同 HaxeUI 后端 surface 一起销毁，但 `MouseHelper` 的悬停目标
   * 仍可能短暂指向这个已销毁组件、下一帧补发 MOUSE_OUT 给它；事件监听若再建 FlxTween 写
   * alpha/y，`VarTween.update` 就会打在 `_surface == null` 的组件上空引用崩溃。
   */
  static function isComponentAlive(c:Null<Component>):Bool
  {
    if (c == null) return false;
    try
    {
      final impl:haxe.ui.backend.ComponentImpl = cast c;
      final surface:Null<FlxSprite> = @:privateAccess impl._surface;
      return surface != null;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  function attachPressFx(component:Component, pressAlpha:Float = 0.68, hoverAlpha:Float = 0.93):Void
  {
    if (component == null) return;
    final baseY:Float = component.y;
    final pressOffset:Float = mobileLayout ? 5 : 2;
    var pressed:Bool = false;
    var hovered:Bool = false;
    var alphaTween:Null<FlxTween> = null;
    var moveTween:Null<FlxTween> = null;

    function track(tw:FlxTween, isAlpha:Bool):Void
    {
      final entry = {tween: tw, target: component, baseY: baseY};
      buttonFxTweens.push(entry);
      tw.onComplete = function(_:FlxTween)
      {
        buttonFxTweens.remove(entry);
        if (isAlpha)
        {
          if (alphaTween == tw) alphaTween = null;
        }
        else
        {
          if (moveTween == tw) moveTween = null;
        }
      };
    }

    function toAlpha(target:Float, duration:Float, ease:Float->Float):Void
    {
      // 组件已销毁就别再建补间（见 isComponentAlive 注释）。
      if (!isComponentAlive(component)) return;
      if (alphaTween != null)
      {
        if (alphaTween.active) alphaTween.cancel();
        alphaTween = null;
      }
      if (Math.abs(component.alpha - target) < 0.001)
      {
        component.alpha = target;
        return;
      }
      final tw:FlxTween = FlxTween.tween(component, {alpha: target}, duration, {ease: ease});
      alphaTween = tw;
      track(tw, true);
    }

    function toY(target:Float, duration:Float, ease:Float->Float):Void
    {
      if (!isComponentAlive(component)) return;
      if (moveTween != null)
      {
        if (moveTween.active) moveTween.cancel();
        moveTween = null;
      }
      if (Math.abs(component.y - target) < 0.001)
      {
        component.y = target;
        return;
      }
      final tw:FlxTween = FlxTween.tween(component, {y: target}, duration, {ease: ease});
      moveTween = tw;
      track(tw, false);
    }

    component.registerEvent(MouseEvent.MOUSE_OVER, function(_:MouseEvent)
    {
      hovered = true;
      if (!pressed) toAlpha(hoverAlpha, 0.12, FlxEase.quadOut);
    });

    component.registerEvent(MouseEvent.MOUSE_OUT, function(_:MouseEvent)
    {
      hovered = false;
      pressed = false;
      toAlpha(1.0, 0.16, FlxEase.quadOut);
      toY(baseY, 0.16, FlxEase.quadOut);
    });

    component.registerEvent(MouseEvent.MOUSE_DOWN, function(_:MouseEvent)
    {
      pressed = true;
      toAlpha(pressAlpha, 0.06, FlxEase.quadOut);
      toY(baseY + pressOffset, 0.06, FlxEase.quadOut);
    });

    component.registerEvent(MouseEvent.MOUSE_UP, function(_:MouseEvent)
    {
      if (!pressed) return;
      pressed = false;
      toAlpha(hovered ? hoverAlpha : 1.0, 0.22, FlxEase.backOut);
      toY(baseY, 0.24, FlxEase.backOut);
    });
  }

  // ========================================================================
  // HaxeUI 滑块：扁平轨道/填充/圆形滑块 + 拖动光环动效
  // ========================================================================

  function ensureSliderGlowSprite():Void
  {
    if (sliderGlow != null) return;
    sliderGlow = new FlxSprite();
    sliderGlow.scrollFactor.set();
    sliderGlow.antialiasing = true;
    sliderGlow.visible = false;
    sliderGlow.zIndex = 112;
    add(sliderGlow);
  }

  /**
   * 统一下拉条（HorizontalSlider）的外观：
   * - 轨道：主题 TRACK 圆角细条（移动端加粗），去掉默认渐变描边和内阴影；
   * - 已填充部分：主题 ACCENT 圆角条；
   * - 滑块：白色圆形按钮 + 细描边（移动端触控尺寸更大）；
   * - 拖动时在滑块周围显示一圈主题色光环（见 onSliderDrag）。
   */
  function styleFlatSlider(slider:Slider):Void
  {
    if (slider == null) return;
    ensureSliderGlowSprite();

    final trackH:Float = mobileLayout ? 16 : 8;
    final knob:Float = mobileLayout ? 44 : 18;

    slider.paddingLeft = mobileLayout ? 6 : 4;
    slider.paddingRight = mobileLayout ? 6 : 4;
    slider.paddingTop = 0;
    slider.paddingBottom = 0;
    slider.verticalAlign = 'center';

    final range:Null<Component> = slider.findComponent('range', Component, true);
    if (range != null)
    {
      range.height = trackH;
      range.verticalAlign = 'center';
      range.customStyle.height = trackH;
      range.customStyle.backgroundColor = FlatUI.TRACK;
      range.customStyle.backgroundColorEnd = FlatUI.TRACK;
      range.customStyle.backgroundOpacity = 1.0;
      range.customStyle.borderSize = 0;
      range.customStyle.borderRadius = trackH / 2;
      range.customStyle.filter = [];
      FlatUI.repaint(range);
    }

    final fill:Null<Component> = slider.findComponent('range-value', Component, true);
    if (fill != null)
    {
      fill.customStyle.backgroundColor = FlatUI.ACCENT;
      fill.customStyle.backgroundColorEnd = FlatUI.ACCENT;
      fill.customStyle.backgroundOpacity = 1.0;
      fill.customStyle.borderSize = 0;
      fill.customStyle.borderRadius = trackH / 2;
      fill.customStyle.filter = [];
      FlatUI.repaint(fill);
    }

    final thumb:Null<Component> = slider.findComponent('end-thumb', Component, true);
    if (thumb != null)
    {
      thumb.width = knob;
      thumb.height = knob;
      thumb.paddingLeft = 0;
      thumb.paddingRight = 0;
      thumb.paddingTop = 0;
      thumb.paddingBottom = 0;
      thumb.customStyle.width = knob;
      thumb.customStyle.height = knob;
      thumb.customStyle.backgroundColor = 0xFFFFFF;
      thumb.customStyle.backgroundColorEnd = 0xFFFFFF;
      thumb.customStyle.backgroundOpacity = 1.0;
      thumb.customStyle.borderSize = 1;
      thumb.customStyle.borderColor = FlatUI.isDark ? 0x8E8E93 : 0xC7C7CC;
      thumb.customStyle.borderRadius = knob / 2;
      thumb.customStyle.filter = [];
      FlatUI.repaint(thumb);
      sliderThumbs.set(slider, thumb);
    }

    slider.registerEvent(DragEvent.DRAG_START, function(_:DragEvent)
    {
      onSliderDrag(slider, true);
    });
    slider.registerEvent(DragEvent.DRAG_END, function(_:DragEvent)
    {
      onSliderDrag(slider, false);
    });
  }

  function onSliderDrag(slider:Slider, started:Bool):Void
  {
    if (started)
    {
      activeSlider = slider;
      showSliderGlow(slider);
      return;
    }

    if (activeSlider == slider)
    {
      activeSlider = null;
      fadeSliderGlow();
    }
  }

  function showSliderGlow(slider:Slider):Void
  {
    ensureSliderGlowSprite();
    final ringSize:Float = mobileLayout ? 66 : 36;
    if (sliderRingSize != ringSize)
    {
      sliderRingSize = ringSize;
      final px:Int = Std.int(ringSize);
      sliderGlow.makeGraphic(px, px, FlxColor.TRANSPARENT);
      FlxSpriteUtil.drawRoundRect(sliderGlow, 2, 2, px - 4, px - 4, px - 4, px - 4, FlxColor.TRANSPARENT,
        {thickness: mobileLayout ? 4 : 2.5, color: 0xFF000000 | FlatUI.ACCENT});
      sliderGlow.origin.set(px * 0.5, px * 0.5);
      sliderGlow.offset.set(0, 0);
    }

    updateSliderGlowPosition();

    if (sliderGlowTween != null)
    {
      if (sliderGlowTween.active) sliderGlowTween.cancel();
      sliderGlowTween = null;
    }

    sliderGlow.visible = true;
    sliderGlow.alpha = 0;
    sliderGlow.scale.set(0.75, 0.75);
    // 注意：FlxSprite 没有 scaleX/scaleY 属性（VarTween 会因找不到字段直接崩溃），
    // 缩放必须走 FlxPoint scale.set() 回调。
    var tw:Null<FlxTween> = null;
    tw = FlxTween.num(0.0, 1.0, 0.14, {ease: FlxEase.cubeOut}, function(t:Float)
    {
      if (sliderGlow == null) return;
      sliderGlow.alpha = 0.95 * t;
      final s:Float = 0.75 + 0.25 * t;
      sliderGlow.scale.set(s, s);
    });
    tw.onComplete = function(_:FlxTween)
    {
      if (sliderGlowTween == tw) sliderGlowTween = null;
    };
    sliderGlowTween = tw;
  }

  function fadeSliderGlow():Void
  {
    if (sliderGlow == null || !sliderGlow.visible) return;
    if (sliderGlowTween != null)
    {
      if (sliderGlowTween.active) sliderGlowTween.cancel();
      sliderGlowTween = null;
    }

    var tw:Null<FlxTween> = null;
    tw = FlxTween.num(0.0, 1.0, 0.18, {ease: FlxEase.cubeOut}, function(t:Float)
    {
      if (sliderGlow == null) return;
      sliderGlow.alpha = 0.95 * (1 - t);
      final s:Float = 1.0 + 0.2 * t;
      sliderGlow.scale.set(s, s);
    });
    tw.onComplete = function(_:FlxTween)
    {
      if (sliderGlowTween == tw) sliderGlowTween = null;
      if (sliderGlow != null)
      {
        sliderGlow.visible = false;
        sliderGlow.scale.set(1.0, 1.0);
      }
    };
    sliderGlowTween = tw;
  }

  function updateSliderGlowPosition():Void
  {
    if (sliderGlow == null || !sliderGlow.visible || activeSlider == null) return;
    final thumb:Null<Component> = sliderThumbs.get(activeSlider);
    if (thumb == null || !isComponentShown(thumb)) return;

    final tw:Float = thumb.width > 1 ? thumb.width : (mobileLayout ? 44 : 18);
    final th:Float = thumb.height > 1 ? thumb.height : (mobileLayout ? 44 : 18);
    final cx:Float = thumb.screenLeft + tw * 0.5;
    final cy:Float = thumb.screenTop + th * 0.5;
    sliderGlow.x = cx - sliderRingSize * 0.5;
    sliderGlow.y = cy - sliderRingSize * 0.5;
  }

  function cancelSliderGlow():Void
  {
    activeSlider = null;
    if (sliderGlowTween != null)
    {
      if (sliderGlowTween.active) sliderGlowTween.cancel();
      sliderGlowTween = null;
    }
    if (sliderGlow != null)
    {
      sliderGlow.visible = false;
      sliderGlow.alpha = 0;
      sliderGlow.scale.set(1.0, 1.0);
    }
    sliderThumbs = new Map();
  }

  // ========================================================================
  // 下拉框弹层：扁平化外观 + 淡入/淡出上浮动画
  // ========================================================================

  function setupDropDownFx(dropDown:DropDown, itemHeight:Float, itemFontSize:Int):Void
  {
    if (dropDown == null) return;
    dropDown.registerEvent(UIEvent.OPEN, function(_:UIEvent)
    {
      onDropDownOpened(dropDown, itemHeight, itemFontSize);
    });
    dropDown.registerEvent(UIEvent.CLOSE, function(_:UIEvent)
    {
      onDropDownClosed(dropDown);
    });
  }

  function findOpenDropDownPopup():Null<Box>
  {
    try
    {
      final roots:Array<Component> = @:privateAccess haxe.ui.core.Screen.instance.rootComponents;
      if (roots == null) return null;
      var i:Int = roots.length - 1;
      while (i >= 0)
      {
        final c:Component = roots[i];
        if (c != null && Std.isOfType(c, Box) && c.hasClass('dropdown-popup') && !c.hidden) return cast c;
        i--;
      }
    }
    catch (e:Dynamic) {}
    return null;
  }

  function collectDropDownRenderers(component:Component, out:Array<ItemRenderer>):Void
  {
    if (component == null) return;
    for (child in component.childComponents)
    {
      if (child == null) continue;
      if (Std.isOfType(child, ItemRenderer)) out.push(cast child);
      collectDropDownRenderers(child, out);
    }
  }

  function collectLabels(component:Component, out:Array<Label>):Void
  {
    if (component == null) return;
    for (child in component.childComponents)
    {
      if (child == null) continue;
      if (Std.isOfType(child, Label)) out.push(cast child);
      collectLabels(child, out);
    }
  }

  /**
   * 弹层打开后统一换成与设置页一致的扁平圆角外观：
   * 圆角卡片底板、透明列表、选中项柔和主题色高亮、文字使用 MiSans。
   */
  function styleDropDownPopup(wrapper:Box, dropDown:DropDown, itemHeight:Float, itemFontSize:Int):Void
  {
    final popupBg:Int = FlatUI.isDark ? 0x1C1C1E : 0xFFFFFF;

    wrapper.customStyle.backgroundColor = popupBg;
    wrapper.customStyle.backgroundColorEnd = popupBg;
    wrapper.customStyle.backgroundOpacity = 1.0;
    wrapper.customStyle.borderSize = 0;
    wrapper.customStyle.borderRadius = mobileLayout ? 26 : 10;
    wrapper.padding = mobileLayout ? 6 : 2;
    FlatUI.repaint(wrapper);

    final listView:Null<Component> = wrapper.findComponent(null, haxe.ui.containers.ListView, true);
    if (listView != null)
    {
      listView.customStyle.backgroundColor = 0x000000;
      listView.customStyle.backgroundColorEnd = 0x000000;
      listView.customStyle.backgroundOpacity = 0.0;
      listView.customStyle.borderSize = 0;
      listView.customStyle.borderRadius = 0;
      FlatUI.repaint(listView);
    }

    final renderers:Array<ItemRenderer> = [];
    collectDropDownRenderers(wrapper, renderers);
    final selectedIndex:Int = dropDown.selectedIndex;
    var index:Int = 0;
    for (r in renderers)
    {
      final selected:Bool = r.hasClass(':selected') || index == selectedIndex;
      r.height = itemHeight;
      r.paddingLeft = mobileLayout ? 30 : 12;
      r.paddingRight = mobileLayout ? 30 : 12;
      r.customStyle.backgroundColor = selected ? (FlatUI.isDark ? FlatUI.ACCENT_SOFT : 0xE5F1FB) : popupBg;
      r.customStyle.backgroundColorEnd = r.customStyle.backgroundColor;
      r.customStyle.backgroundOpacity = 1.0;
      r.customStyle.borderSize = 0;
      r.customStyle.borderRadius = mobileLayout ? 18 : 6;
      FlatUI.repaint(r);

      final labels:Array<Label> = [];
      collectLabels(r, labels);
      for (label in labels)
      {
        applyFont(label);
        label.fontSize = itemFontSize;
        label.color = selected ? FlatUI.ACCENT : FlatUI.TEXT;
        label.verticalAlign = 'center';
        FlatUI.repaint(label);
      }
      index++;
    }
  }

  function onDropDownOpened(dropDown:DropDown, itemHeight:Float, itemFontSize:Int):Void
  {
    if (suppressDropDownFx) return;
    final wrapper:Null<Box> = findOpenDropDownPopup();
    if (wrapper == null) return;

    cancelDropDownTween(dropDown);

    // 清理上一次可能还挂着的旧弹层，避免重开时叠两层。
    final previous:Null<Box> = dropdownPopups.get(dropDown);
    if (previous != null && previous != wrapper) removePopupFromScreen(previous);

    dropdownPopups.set(dropDown, wrapper);
    wrapper.customStyle.pointerEvents = null;
    styleDropDownPopup(wrapper, dropDown, itemHeight, itemFontSize);

    final targetTop:Float = wrapper.top != null ? wrapper.top : 0.0;
    dropdownTargetTops.set(dropDown, targetTop);
    final offset:Float = mobileLayout ? 30 : 12;
    wrapper.top = targetTop + offset;
    wrapper.alpha = 0.0;

    // 用 FlxTween.num 手动写 alpha/top：HaxeUI 组件属性走 VarTween 容易因反射不到字段崩溃。
    var tw:Null<FlxTween> = null;
    tw = FlxTween.num(0.0, 1.0, 0.24, {ease: FlxEase.cubeOut}, function(t:Float)
    {
      if (wrapper == null) return;
      wrapper.alpha = t;
      wrapper.top = targetTop + offset * (1 - t);
    });
    tw.onComplete = function(_:FlxTween)
    {
      if (dropdownTweens.get(dropDown) == tw) dropdownTweens.remove(dropDown);
      wrapper.alpha = 1.0;
      wrapper.top = targetTop;
    };
    dropdownTweens.set(dropDown, tw);
  }

  function onDropDownClosed(dropDown:DropDown):Void
  {
    if (suppressDropDownFx) return;
    final wrapper:Null<Box> = dropdownPopups.get(dropDown);
    if (wrapper == null) return;

    cancelDropDownTween(dropDown);

    // HaxeUI 收起时已经把弹层从 Screen 移除；这里临时挂回去做一段淡出，再真正移除。
    try
    {
      final roots:Array<Component> = @:privateAccess haxe.ui.core.Screen.instance.rootComponents;
      if (roots != null && roots.indexOf(wrapper) == -1)
      {
        haxe.ui.core.Screen.instance.addComponent(wrapper);
      }
    }
    catch (e:Dynamic) {}

    // 消失过程中不再接收点击，避免淡出的残影被误触。
    wrapper.customStyle.pointerEvents = 'none';

    final targetTop:Float = dropdownTargetTops.get(dropDown) ?? (wrapper.top != null ? wrapper.top : 0.0);
    final offset:Float = mobileLayout ? 20 : 8;
    wrapper.alpha = 1.0;
    wrapper.top = targetTop;

    var tw:Null<FlxTween> = null;
    tw = FlxTween.num(0.0, 1.0, 0.16, {ease: FlxEase.quadIn}, function(t:Float)
    {
      if (wrapper == null) return;
      wrapper.alpha = 1 - t;
      wrapper.top = targetTop + offset * t;
    });
    tw.onComplete = function(_:FlxTween)
    {
      if (dropdownTweens.get(dropDown) == tw) dropdownTweens.remove(dropDown);
      if (dropdownPopups.get(dropDown) == wrapper) dropdownPopups.remove(dropDown);
      dropdownTargetTops.remove(dropDown);
      removePopupFromScreen(wrapper);
      wrapper.alpha = 1.0;
    };
    dropdownTweens.set(dropDown, tw);
  }

  function cancelDropDownTween(dropDown:DropDown):Void
  {
    final tw:Null<FlxTween> = dropdownTweens.get(dropDown);
    if (tw != null)
    {
      if (tw.active) tw.cancel();
      dropdownTweens.remove(dropDown);
    }
  }

  function removePopupFromScreen(wrapper:Box):Void
  {
    if (wrapper == null) return;
    try
    {
      final roots:Array<Component> = @:privateAccess haxe.ui.core.Screen.instance.rootComponents;
      if (roots != null && roots.indexOf(wrapper) != -1)
      {
        haxe.ui.core.Screen.instance.removeComponent(wrapper, false);
      }
    }
    catch (e:Dynamic) {}
  }

  function cancelDropDownFx():Void
  {
    for (dd => tw in dropdownTweens)
    {
      if (tw != null && tw.active) tw.cancel();
    }
    dropdownTweens = new Map();

    for (dd => popup in dropdownPopups)
    {
      if (popup != null) removePopupFromScreen(popup);
    }
    dropdownPopups = new Map();
    dropdownTargetTops = new Map();
  }

  /**
   * 真正把某一页的内容塞进 `pageScroll`。放到独立函数里，好让 `showPage` 统一兜异常。
   */
  function buildPageContent(id:String):Void
  {
    if (id.startsWith('modpage:'))
    {
      // mod 通过 `optionsCodex.addPage(name, new PreferencesMenu())` 注册的自定义设置页。
      currentPageId = id;
      buildModPageRows(pageScroll, id.substr('modpage:'.length));
      return;
    }

    switch (id)
    {
      case 'preferences':
        currentPageId = 'preferences';
        buildPreferencesPage(pageScroll);
      case 'graphics':
        currentPageId = 'graphics';
        buildGraphicsPage(pageScroll);
      case 'audio':
        currentPageId = 'audio';
        buildAudioPage(pageScroll);
      case 'personalization':
        currentPageId = 'personalization';
        buildPersonalizationPage(pageScroll);
      #if !mobile
      case 'developer':
        currentPageId = 'developer';
        buildDeveloperPage(pageScroll);
      #end
      case 'controls':
        currentPageId = 'controls';
        buildControlsPage(pageScroll);
      // 注意：这里必须和 `addCategory('hitbox', ...)`、`buildHitboxPage()` 用同一个条件。
      // 只放宽那两处而漏了这一个，表现就是「侧栏有『虚拟按键』，点进去一片空白」。
      #if (mobile || virtual_controls)
      case 'hitbox':
        currentPageId = 'hitbox';
        buildHitboxPage(pageScroll);
      #end
      case 'psychSettings':
        currentPageId = 'psychSettings';
        buildPsychSettingsPage(pageScroll);
      case 'codenameSettings':
        currentPageId = 'codenameSettings';
        buildCodenameSettingsPage(pageScroll);
      case 'mods':
        currentPageId = 'mods';
        buildModsPage(pageScroll);
      case 'modSettings':
        currentPageId = 'modSettings';
        buildModSettingsPage(pageScroll);
      case 'saveData':
        currentPageId = 'saveData';
        buildSaveDataPage(pageScroll);
    }
  }

  /**
   * 把一行加进当前页面。`slots` 是这一行占几个槽：默认 1（52px），内容更高的行
   * （多行说明、按钮组）传 2，高度仍然对齐槽位，滚动时不会出现半行。
   */
  function addPageRow(row:Component, slots:Int = 1):Void
  {
    if (pageScroll == null) return;
    // 移动端顶部导航栏已经显示页面标题，不再占用列表行。
    if (mobileLayout && pageTitleRows.contains(row)) return;

    // 搜索过滤：只对注册了搜索文本的选项行生效，标题/说明行保持可见。
    if (searchQuery.length > 0)
    {
      final key:String = rowSearchKey(row);
      if (key != null && !key.toLowerCase().contains(searchQuery.toLowerCase())) return;
    }

    pageScroll.addRow(row, slots);

    // 页面大标题/纯文字提示不参与「行选中框」，其余设置行、按钮行都可被选中框跟随。
    if (!Std.isOfType(row, Label) && !pageTitleRows.contains(row))
    {
      selectableRows.push(row);
    }
  }

  /**
   * 离开设置页时的帘幕时长。
   *
   * 设置页是 HaxeUI 的 `UIState`（`root` 是一个大 sprite），进出都**没有** flixel 的
   * `transIn/transOut` —— 原来所有出口都是硬切：按「返回」的那一帧，整屏设置界面直接
   * 消失、主菜单直接出现。这就是「设置界面转场很割裂」的直接原因。
   */
  inline static var EXIT_COVER_DURATION:Float = 0.22;

  /**
   * 统一出口：帘幕盖上 → 再 `switchState()`。
   *
   * 设置页里往下走的目标五花八门（`MainMenuState` / `PersonalizationState` 是
   * `MusicBeatState`，`FlatGalleryState` 是 `FlatUIState`，`InitState` 是裸 `FlxState`），
   * 只有前一类会消费 `skipNextTransIn`。所以跳过黑场这件事交给
   * `FlatWipe.skipTransInForNextState()` 按真实类型判断，别在这里写死。
   */
  function switchOutTo(next:Void->FlxState):Void
  {
    // 移动端设置页是竖屏：先切回横屏并等 FlxG 逻辑画布恢复，再创建目标界面，
    // 否则目标界面会按竖屏尺寸布局，旋转后在横屏里错位。
    if (mobileLayout && funkin.mobile.util.MobileOrientation.isLogicalPortrait())
    {
      if (mobileLeavingTo != null || mobilePendingAction != null) return;
      mobileLeavingTo = next;
      beginMobileLeaveWait();
      return;
    }
    FlatWipe.leaveTo(next, EXIT_COVER_DURATION);
  }

  /** 在竖屏设置页里触发需要切到横屏界面的操作（例如进入源码主菜单）时，先恢复横屏再执行。 */
  function runAfterLandscape(action:Void->Void):Void
  {
    if (mobileLayout && funkin.mobile.util.MobileOrientation.isLogicalPortrait())
    {
      if (mobileLeavingTo != null || mobilePendingAction != null) return;
      mobilePendingAction = action;
      beginMobileLeaveWait();
      return;
    }
    if (action != null) action();
  }

  function beginMobileLeaveWait():Void
  {
    mobileLeaveElapsed = 0;
    funkin.mobile.util.MobileOrientation.setPortrait(false);

    // 恢复横屏期间逻辑画布尺寸在变：先铺一块全屏实色遮板把半旋转的 UI 挡住，
    // 只留居中的提示文字与进度条，不再让文字裸奔在错位的界面上。
    if (mobileWaitBg == null)
    {
      mobileWaitBg = new FlxSprite().makeGraphic(4, 4, 0xFF10131E);
      mobileWaitBg.scrollFactor.set();
      add(mobileWaitBg);
    }
    if (mobileWaitText == null)
    {
      mobileWaitText = new FlxText(0, 0, FlxG.width, '正在恢复横屏…', 28);
      mobileWaitText.setFormat(Paths.UI_FONT_PATH, 28, 0xFFFFFFFF, CENTER, FlxColor.TRANSPARENT);
      mobileWaitText.scrollFactor.set();
      add(mobileWaitText);
    }
    if (mobileWaitAccent == null)
    {
      mobileWaitAccent = new FlxSprite().makeGraphic(180, 4, 0xFF5AD2FF);
      mobileWaitAccent.scrollFactor.set();
      add(mobileWaitAccent);
    }
    updateMobileLeaveOverlay();
  }

  function updateMobileLeaveOverlay():Void
  {
    if (mobileWaitBg != null)
    {
      mobileWaitBg.setGraphicSize(Std.int(FlxG.width) + 8, Std.int(FlxG.height) + 8);
      mobileWaitBg.updateHitbox();
      mobileWaitBg.x = -4;
      mobileWaitBg.y = -4;
    }
    if (mobileWaitText != null)
    {
      mobileWaitText.fieldWidth = Std.int(FlxG.width);
      mobileWaitText.screenCenter();
    }
    if (mobileWaitAccent != null)
    {
      mobileWaitAccent.x = (FlxG.width - mobileWaitAccent.width) * 0.5;
      mobileWaitAccent.y = FlxG.height * 0.5 + 36;
      mobileWaitAccent.alpha = 0.55 + 0.45 * Math.sin(mobileLeaveElapsed * 10);
    }
  }

  function exitToMainMenu():Void
  {
    Cursor.hide();
    switchOutTo(() -> new MainMenuState());
  }

  function openLegacyModOptions():Void
  {
    if (optionsCodex == null) return;

    // 侧栏的「当前分类」由 FlatNavItem.selected 表达，不再用整体 opacity 压暗：
    // 新版侧栏底色是半透明的，再乘一次 0.6 会把文字一起洗淡。
    legacyModOptionsActive = true;
    root.hidden = true;
    hideSelectionVisuals();

    legacyModOptionsBackdrop = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
    legacyModOptionsBackdrop.zIndex = -50;
    add(legacyModOptionsBackdrop);

    optionsCodex.exists = true;
    optionsCodex.visible = true;
    optionsCodex.zIndex = 0;
    legacyModOptionsHint = new FlxText(20, 16, 0, L10n.t('options.ui_ESC返回设置_58d9ae'), 24);
    legacyModOptionsHint.zIndex = 1;
    add(legacyModOptionsHint);

    bindLegacyModOptionPages();
    refresh();
  }

  function bindLegacyModOptionPages():Void
  {
    for (member in optionsCodex.members)
    {
      if (member == null || !Std.isOfType(member, Page)) continue;

      var page:Page<OptionsMenuPageName> = cast member;
      if (legacyModOptionsPages.contains(page)) continue;

      page.onExit.add(closeLegacyModOptions);
      legacyModOptionsPages.push(page);
    }
  }

  function closeLegacyModOptions():Void
  {
    if (!legacyModOptionsActive) return;

    legacyModOptionsActive = false;
    optionsCodex.exists = false;
    optionsCodex.visible = false;
    root.hidden = false;

    if (legacyModOptionsBackdrop != null)
    {
      remove(legacyModOptionsBackdrop, true);
      legacyModOptionsBackdrop = null;
    }
    if (legacyModOptionsHint != null)
    {
      remove(legacyModOptionsHint, true);
      legacyModOptionsHint = null;
    }
    refresh();
  }

  // ========================================================================
  // mod 自定义设置（旧版 PreferencesMenu 兼容）
  // ========================================================================

  /**
   * 把 mod 脚本注册到旧版 codex 上的页面/选项同步进 HaxeUI 设置界面。
   *
   * 两类 mod 写法都要覆盖：
   * - `optionsCodex.addPage('名字', new PreferencesMenu())` 新建一页，再 `createPrefItem*`；
   * - 直接往内置的 `preferences` 页追加选项（比如 Sky Redux 的「Toggle Redux UI」）。
   *
   * mod 的注入时机是 `STATE_CHANGE_END`，晚于本 state 的 `create()`，因此这里每帧做一次
   * 增量检查：新页面加一个侧栏分类，选项数量变化就重画当前页。
   */
  function syncModPages():Void
  {
    if (optionsCodex == null) return;

    // 每帧扫一遍页面表并拼签名太浪费（cpp 上每帧都在分配字符串）。mod 只在进设置后很短一段时间内
    // 注入，隔 15 帧检查一次完全够用。
    if (syncTick++ % 15 != 0) return;

    var builtinPages:Array<String> = ['options', 'preferences', 'controls'];

    for (rawName in optionsCodex.listPageNames())
    {
      var pageName:String = Std.string(rawName);
      if (builtinPages.contains(pageName)) continue;
      if (registeredModPages.contains(pageName)) continue;

      var page:Page<OptionsMenuPageName> = optionsCodex.getPage(rawName);
      if (page == null) continue;

      if (Std.isOfType(page, PreferencesMenu))
      {
        var prefPage:PreferencesMenu = cast page;
        prefPage.isModPage = true;
        prefPage.modPageName = pageName;
      }

      registeredModPages.push(pageName);
      addModPageCategory(pageName);
    }

    var signature:String = modPrefSignature();
    if (signature == lastModPrefSignature) return;
    lastModPrefSignature = signature;

    // 一行日志就够定位「模组到底有没有把选项交过来」：签名变化说明有页面新增了项，
    // 用户反馈「选项没出现」时先看这行，再看是不是渲染层的问题。
    trace('[OptionsState] Mod option signature: $signature');

    // 当前正在看的页面多了选项 —— 重画它，否则用户要切出去再切回来才看得到。
    if (currentPageId == 'preferences' || currentPageId.startsWith('modpage:'))
    {
      showPage(currentPageId);
    }
  }

  /**
   * 所有 mod 选项的签名（各页选项数量拼接），用于低成本检测「有没有新选项」。
   */
  function modPrefSignature():String
  {
    var parts:Array<String> = [];

    if (legacyPreferencesPage != null) parts.push('preferences:${legacyPreferencesPage.modPrefItems.length}');

    for (pageName in registeredModPages)
    {
      var page:Page<OptionsMenuPageName> = optionsCodex.getPage(cast pageName);
      if (page == null || !Std.isOfType(page, PreferencesMenu)) continue;
      parts.push('$pageName:${(cast page : PreferencesMenu).modPrefItems.length}');
    }

    return parts.join(',');
  }

  /**
   * 给 mod 自定义设置页在侧栏加一个分类按钮。
   */
  function addModPageCategory(pageName:String):Void
  {
    var id:String = 'modpage:$pageName';
    if (sidebarButtons.exists(id)) return;

    if (mobileLayout)
    {
      mobileCategories.push({id: id, label: pageName, section: '模组自定义'});
      sidebarButtons.set(id, makeSidebarItem(pageName));
      if (currentPageId == 'root') showPage('root');
      trace('[OptionsState] Registered mod options page "$pageName"');
      return;
    }

    var item:FlatNavItem = makeSidebarItem(pageName);
    item.onClick = function(_:MouseEvent)
    {
      selectCategory(id);
    };

    if (sidebarScroll != null)
    {
      sidebarScroll.insertRowAt(sidebarInsertIndex, item);
      sidebarInsertIndex++;
    }

    sidebarButtons.set(id, item);
    trace('[OptionsState] Registered mod options page "$pageName"');
  }

  /**
   * 画一个 mod 自定义设置页的全部选项。
   */
  function buildModPageRows(page:Component, pageName:String):Void
  {
    addPageRow(makePageTitle(pageName));

    var codexPage:Page<OptionsMenuPageName> = optionsCodex?.getPage(cast pageName);
    if (codexPage == null || !Std.isOfType(codexPage, PreferencesMenu))
    {
      addPageRow(makeHintLabel(L10n.t('options.ui_这个页面没有可显示的设置_720a74')));
      return;
    }

    var prefPage:PreferencesMenu = cast codexPage;
    if (prefPage.modPrefItems.length == 0)
    {
      addPageRow(makeHintLabel(L10n.t('options.ui_这个模组还没有注册任何设_e71b58')));
      return;
    }

    buildModPrefRows(prefPage.modPrefItems);
  }

  /**
   * 把 mod 登记的偏好项画成 HaxeUI 行。
   */
  function buildModPrefRows(items:Array<ModPreferenceItem>):Void
  {
    for (item in items)
    {
      if (item == null) continue;
      // 模组用 `available = false` 声明「这个平台不适用」（Qt Rewired 的移动端开关就是这样），
      // 原生菜单会把它留在列表里但禁用；在 HaxeUI 里那只是一个点不动的坏行，直接不画。
      if (!item.available) continue;

      if (item.isNumber)
      {
        var formatter:Null<Float->String> = item.numberFormatter;
        var precision:Int = item.numberPrecision;

        addNumberRow(pageScroll, item.name, item.desc, item.numberMin, item.numberMax, item.numberStep, precision, function()
        {
          return item.numberValue;
        }, function(value:Float)
        {
          item.numberValue = value;
          if (item.onChangeNumber != null) item.onChangeNumber(value);
          persistModOptions();
        });
      }
      else if (item.isCheckbox)
      {
        addBoolRow(pageScroll, item.name, item.desc, function()
        {
          return item.boolValue;
        }, function(value:Bool)
        {
          item.boolValue = value;
          if (item.onChangeBool != null) item.onChangeBool(value);
          persistModOptions();
        });
      }
      else
      {
        var options:Array<
          {label:String, value:Dynamic}> = [for (key in item.enumKeys) {label: key, value: key}];
        var currentIndex:Int = item.enumKeys.indexOf(item.enumCurrentKey);
        if (currentIndex < 0) currentIndex = 0;

        addEnumRow(pageScroll, item.name, item.desc, options, currentIndex, function(value:Dynamic)
        {
          var key:String = Std.string(value);
          item.enumCurrentKey = key;
          if (item.onChangeEnum != null) item.onChangeEnum(key, item.enumValues.get(key));
          persistModOptions();
        });
      }
    }
  }

  /**
   * mod 的选项回调大多自己写存档，但有些只改内存，这里统一刷一次盘。
   */
  function persistModOptions():Void
  {
    Save.instance.flush();
  }

  function makeHintLabel(text:String):Label
  {
    var label:Label = FlatUI.caption(text, mobileLayout ? 36 : 14, UI_TEXT_DIM);
    label.percentWidth = 100;
    label.paddingLeft = mobileLayout ? 24 : 8;
    return label;
  }

  /**
   * 分类标题（仿 source-nf Option.addTitle）：主题色竖条 + 主题色标题 + 细分割线。
   */
  function makePageTitle(text:String):Component
  {
    var box:VBox = new VBox();
    box.percentWidth = 100;
    box.verticalSpacing = 4;
    box.paddingLeft = 4;
    box.paddingRight = 4;
    box.paddingTop = 4;
    applyFont(box);

    var row:HBox = new HBox();
    row.percentWidth = 100;
    row.horizontalSpacing = 10;
    applyFont(row);
    box.addComponent(row);

    var stripe:Box = new Box();
    stripe.width = 5;
    stripe.height = 24;
    stripe.verticalAlign = 'center';
    FlatUI.applySkin(stripe, 'accent_bar');
    applyFont(stripe);
    row.addComponent(stripe);

    var label:Label = FlatUI.caption(text, 24, FlatUI.ACCENT);
    label.customStyle.fontBold = true;
    label.verticalAlign = 'center';
    applyFont(label);
    row.addComponent(label);

    var line:Box = makePngDivider();
    box.addComponent(line);
    pageTitleRows.push(box);
    return box;
  }

  /**
   * 一行设置：`[名称] [描述] [控件]`。
   *
   * 每一行是一块 `#24242D` 的圆角卡片（高 52），行与行之间留 4px 缝，由 `FlatScroll` 的
   * 槽高提供 —— 不再用分隔线，也不用背景框套背景框。参考 Android 设置的分组列表。
   */
  function makeRow(name:String, desc:String, control:Component):Component
  {
    if (mobileLayout)
    {
      // iOS Settings 风格行：左侧标题，右侧开关 / 数值 / 箭头控件，整行一块圆角分组卡片。
      final isSwitch:Bool = Std.isOfType(control, FlatSwitch);
      control.verticalAlign = 'center';
      if (!isSwitch) control.percentWidth = 100;

      var card:Box = new Box();
      card.percentWidth = 100;
      card.paddingLeft = 30;
      card.paddingRight = 26;
      card.paddingTop = 0;
      card.paddingBottom = 0;
      applyFont(card);
      card.customStyle.backgroundColor = FlatUI.isDark ? 0x1C1C1E : 0xFFFFFF;
      card.customStyle.backgroundOpacity = 1.0;
      card.customStyle.borderRadius = MOBILE_ROW_RADIUS;
      card.customStyle.borderSize = 0;

      var line:HBox = new HBox();
      line.percentWidth = 100;
      line.percentHeight = 100;
      line.verticalAlign = 'center';
      line.horizontalSpacing = 18;
      applyFont(line);
      card.addComponent(line);

      var nameLabel:Label = FlatUI.caption(name, 46, FlatUI.TEXT);
      if (isSwitch)
      {
        nameLabel.percentWidth = 64;
      }
      else
      {
        nameLabel.percentWidth = 50;
      }
      nameLabel.verticalAlign = 'center';
      applyFont(nameLabel);
      line.addComponent(nameLabel);

      var host:HBox = new HBox();
      if (isSwitch)
      {
        host.percentWidth = 36;
        host.percentHeight = 100;
        host.verticalAlign = 'center';
        applyFont(host);
        host.addComponent(FlatUI.stretch());
      }
      else
      {
        host.percentWidth = 50;
        host.percentHeight = 100;
        host.verticalAlign = 'center';
        applyFont(host);
      }
      host.addComponent(control);
      line.addComponent(host);

      rowSearchEntries.push({view: card, text: name + ' ' + desc});
      return card;
    }

    // source-nf 风格行：黑色 0.35 半透明圆角卡，上方小字（说明摘要）+ 分割线 + 主名称，
    // 右侧 36% 放控件；完整说明仍走底栏提示。
    if (!Std.isOfType(control, FlatSwitch))
    {
      control.percentWidth = 100;
    }
    control.verticalAlign = 'center';

    var card:Box = new Box();
    card.percentWidth = 100;
    card.height = FlatUI.ROW_HEIGHT;
    card.paddingLeft = 14;
    card.paddingRight = 12;
    card.paddingTop = 5;
    card.paddingBottom = 5;
    applyFont(card);
    FlatUI.applySkin(card, FlatUI.isDark ? 'row_dark' : 'row_light', 12, 12, 52, 40);
    if (desc != '') FlatTip.bind(card, desc);

    var line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.horizontalSpacing = 12;
    applyFont(line);
    card.addComponent(line);

    var left:VBox = new VBox();
    left.percentWidth = 64;
    left.percentHeight = 100;
    left.verticalSpacing = 2;
    left.padding = 0;
    applyFont(left);
    line.addComponent(left);

    var topText:String = desc != '' ? desc : name;
    if (topText.length > 44) topText = topText.substr(0, 43) + '…';
    var topLabel:Label = FlatUI.caption(topText, 11, UI_TEXT_DIM);
    topLabel.alpha = 0.72;
    topLabel.verticalAlign = 'bottom';
    applyFont(topLabel);
    left.addComponent(topLabel);

    var divider:Box = makePngDivider();
    left.addComponent(divider);

    var nameLabel:Label = FlatUI.caption(name, 17, FlatUI.TEXT);
    nameLabel.customStyle.fontBold = true;
    nameLabel.verticalAlign = 'center';
    applyFont(nameLabel);
    left.addComponent(nameLabel);

    var host:HBox = new HBox();
    host.percentWidth = 36;
    host.percentHeight = 100;
    host.horizontalSpacing = 8;
    applyFont(host);
    if (Std.isOfType(control, FlatSwitch)) host.addComponent(FlatUI.stretch());
    host.addComponent(control);
    line.addComponent(host);

    rowSearchEntries.push({view: card, text: name + ' ' + desc});
    return card;
  }

  function addBoolRow(page:Component, name:String, desc:String, getter:Void->Bool, setter:Bool->Void):Void
  {
    final initial:Bool = getter();
    var toggle:FlatSwitch = new FlatSwitch(initial, mobileLayout ? 2.5 : 1);
    toggle.onToggled = function()
    {
      setter(toggle.selected);
    };
    pageResetActions.push(function()
    {
      setter(initial);
    });
    addPageRow(makeRow(name, desc, toggle));
  }

  /** 数值行两侧的小方块按钮（仿 source-nf NumButton 的红减 / 绿加）。 */
  function makeStepButton(symbol:String, color:Int, onClick:Void->Void):Button
  {
    var button:Button = new Button();
    button.text = symbol;
    button.width = mobileLayout ? 84 : 28;
    button.height = mobileLayout ? 84 : 28;
    button.fontSize = mobileLayout ? 46 : 18;
    button.color = 0xFFFFFF;
    button.horizontalAlign = 'center';
    button.verticalAlign = 'center';
    button.onClick = function(_:MouseEvent)
    {
      onClick();
    };
    applyFont(button);
    FlatUI.applySkin(button, symbol == '−' ? 'button_red' : 'button_green', 10, 10, 38, 22);
    button.color = 0xFFFFFF;
    return button;
  }

  function addPercentRow(page:Component, name:String, desc:String, getter:Void->Int, setter:Int->Void):Void
  {
    final initial:Int = getter();
    var row:HBox = new HBox();
    row.percentWidth = 100;
    row.horizontalSpacing = 6;
    applyFont(row);

    var valueLabel:Label = new Label();
    valueLabel.width = mobileLayout ? 150 : 56;
    valueLabel.text = '${getter()}%';
    valueLabel.fontSize = mobileLayout ? 42 : 18;
    valueLabel.color = UI_TEXT_BODY;
    valueLabel.verticalAlign = 'center';
    applyFont(valueLabel);

    var slider:Slider = new HorizontalSlider();
    slider.percentWidth = 100;
    slider.min = 0;
    slider.max = 100;
    slider.step = 1;
    slider.pos = getter();
    slider.height = mobileLayout ? 76 : 28;
    slider.verticalAlign = 'center';
    applyFont(slider);
    styleFlatSlider(slider);

    function applyValue(v:Int):Void
    {
      if (v < 0) v = 0;
      if (v > 100) v = 100;
      slider.pos = v;
      valueLabel.text = '$v%';
      setter(v);
    }

    slider.onChange = function(_:UIEvent)
    {
      var value:Int = Std.int(slider.pos);
      valueLabel.text = '$value%';
      setter(value);
    };

    row.addComponent(makeStepButton('−', 0xFF617E, () -> applyValue(Std.int(slider.pos) - 1)));
    row.addComponent(slider);
    row.addComponent(makeStepButton('+', 0x6DFF6D, () -> applyValue(Std.int(slider.pos) + 1)));
    row.addComponent(valueLabel);

    pageResetActions.push(function()
    {
      setter(initial);
    });
    addPageRow(makeRow(name, desc, row));
  }

  function addNumberRow(page:Component, name:String, desc:String, min:Float, max:Float, step:Float, precision:Int, getter:Void->Float, setter:Float->Void):Void
  {
    final initial:Float = getter();
    var row:HBox = new HBox();
    row.percentWidth = 100;
    row.horizontalSpacing = 6;
    applyFont(row);

    var valueLabel:Label = new Label();
    valueLabel.width = mobileLayout ? 150 : 56;
    valueLabel.text = '${FlxMath.roundDecimal(getter(), precision)}';
    valueLabel.fontSize = mobileLayout ? 42 : 18;
    valueLabel.color = UI_TEXT_BODY;
    valueLabel.verticalAlign = 'center';
    applyFont(valueLabel);

    var slider:Slider = new HorizontalSlider();
    slider.percentWidth = 100;
    slider.min = min;
    slider.max = max;
    slider.step = step;
    slider.pos = getter();
    slider.height = mobileLayout ? 76 : 28;
    slider.verticalAlign = 'center';
    applyFont(slider);
    styleFlatSlider(slider);

    function applyValue(v:Float):Void
    {
      if (v < min) v = min;
      if (v > max) v = max;
      v = FlxMath.roundDecimal(v, precision);
      slider.pos = v;
      valueLabel.text = '$v';
      setter(v);
    }

    slider.onChange = function(_:UIEvent)
    {
      var value:Float = FlxMath.roundDecimal(slider.pos, precision);
      valueLabel.text = '$value';
      setter(value);
    };

    row.addComponent(makeStepButton('−', 0xFF617E, () -> applyValue(slider.pos - step)));
    row.addComponent(slider);
    row.addComponent(makeStepButton('+', 0x6DFF6D, () -> applyValue(slider.pos + step)));
    row.addComponent(valueLabel);

    pageResetActions.push(function()
    {
      setter(initial);
    });
    addPageRow(makeRow(name, desc, row));
  }

  function addEnumRow(page:Component, name:String, desc:String, options:Array<
    {label:String, value:Dynamic}>, currentIndex:Int, setter:Dynamic->Void, ?gate:Dynamic->(Bool->Void)->Void):Void
  {
    var dropDown:DropDown = new DropDown();
    applyFont(dropDown);

    final itemHeight:Float = mobileLayout ? 88 : ENUM_ITEM_HEIGHT;
    final itemFontSize:Int = mobileLayout ? 40 : ENUM_FONT_SIZE;
    final ddWidth:Float = mobileLayout ? 460 : ENUM_DROPDOWN_WIDTH;
    final ddHeight:Float = mobileLayout ? 92 : ENUM_DROPDOWN_HEIGHT;

    // 弹出列表里的每一项都是 itemRenderer 模板的克隆（ListView 走 `Box` 的
    // `itemRenderer.cloneComponent()`，克隆会原样带走 customStyle），所以把字体直接
    // 烤进模板是弹层中文最可靠的来源 —— 不依赖 FlatUI.initStyles() 那条全局 CSS 兜底。
    // 注意 Label 在渲染器内层的 HBox 里，findComponent 必须显式 recursive。
    var renderer:ItemRenderer = new BasicItemRenderer();
    applyFont(renderer);
    // 弹层每一项的行高：默认 28 在 1080p 下挤成一团，字也小。定成 36 + 16px 字号，
    // 拇指点得中、中文也读得清（列表高度足够时一屏能放 9 项）。移动端竖屏再放大一档。
    renderer.height = itemHeight;
    renderer.paddingLeft = mobileLayout ? 30 : 12;
    renderer.paddingRight = mobileLayout ? 30 : 12;
    var rendererLabel:Null<Label> = renderer.findComponent(null, Label, true);
    if (rendererLabel != null)
    {
      applyFont(rendererLabel);
      rendererLabel.fontSize = itemFontSize;
      rendererLabel.color = FlatUI.TEXT;
      rendererLabel.verticalAlign = 'center';
    }
    dropDown.itemRenderer = renderer;

    for (option in options)
    {
      dropDown.dataSource.add({text: option.label});
    }
    dropDown.selectedIndex = currentIndex;

    // 控件本体：默认宽度是「内容和内边距」，三个字以上就被截断，下拉箭头也贴着字。
    // 这里按桌面 / 移动端分别定宽高，保证一行内垂直居中。
    dropDown.width = ddWidth;
    dropDown.height = ddHeight;
    dropDown.customStyle.fontSize = itemFontSize;
    // 扁平化外观：与设置行一致的圆角底色 + 自绘 accent 色箭头（替换主题自带的小排序箭头）。
    final controlBg:Int = FlatUI.isDark ? 0x2C2C2E : 0xE9E9EB;
    dropDown.customStyle.backgroundColor = controlBg;
    dropDown.customStyle.backgroundColorEnd = controlBg;
    dropDown.customStyle.backgroundOpacity = 1.0;
    dropDown.customStyle.borderSize = 0;
    dropDown.customStyle.borderRadius = mobileLayout ? 18 : 8;
    dropDown.color = FlatUI.TEXT;
    dropDown.paddingLeft = mobileLayout ? 24 : 12;
    dropDown.paddingRight = mobileLayout ? 46 : 32;
    dropDown.customStyle.iconPosition = 'far-right';
    final arrowFrame:Null<flixel.graphics.frames.FlxFrame> = FlatUI.chevronIcon(FlatUI.ACCENT, mobileLayout ? 30 : 18, mobileLayout ? 3.0 : 2.0);
    if (arrowFrame != null)
    {
      dropDown.customStyle.icon = arrowFrame;
      dropDown.icon = arrowFrame;
    }
    // 弹出列表：比控件更宽一点（长选项名不至于被截），高度按「一屏 9 项」给。
    dropDown.dropdownWidth = ddWidth + 32;
    dropDown.dropdownHeight = itemHeight * 9;
    dropDown.dropdownSize = 9;
    setupDropDownFx(dropDown, itemHeight, itemFontSize);

    // 记住「上一次真正生效的下标」，用来吃掉**同值事件**。
    // HaxeUI 的后端在控件首次校验/挂载时可能补发一次 change（`selectedIndex` 是在
    // `onChange` 赋值之前设的，事件却可能延后一帧才来）。对「主题」这种带副作用的 setter
    // 来说，这一下就等于「刚打开图形页就被 resetState 弹回偏好设置」——也就是"进不去"。
    var lastIndex:Int = currentIndex;
    var syncingIndex:Bool = false;

    dropDown.onChange = function(_:UIEvent)
    {
      if (syncingIndex) return;
      final index:Int = dropDown.selectedIndex;
      if (index < 0 || index >= options.length) return;
      if (index == lastIndex) return;
      if (gate != null)
      {
        // 需要二次确认的行（例如切换全局引擎源）：取消时把下拉框选中原样退回，不让 UI 与配置错位。
        final prev:Int = lastIndex;
        gate(options[index].value, function(accepted:Bool):Void
        {
          if (accepted)
          {
            lastIndex = index;
          }
          else
          {
            syncingIndex = true;
            dropDown.selectedIndex = prev;
            lastIndex = prev;
            syncingIndex = false;
          }
        });
      }
      else
      {
        lastIndex = index;
        setter(options[index].value);
      }
    };
    if (currentIndex >= 0 && currentIndex < options.length)
    {
      final resetValue:Dynamic = options[currentIndex].value;
      pageResetActions.push(function()
      {
        setter(resetValue);
      });
    }
    addPageRow(makeRow(name, desc, dropDown));
  }

  // ========================================================================
  // 偏好设置页
  // ========================================================================

  /** 设置页直达源码界面的行：右侧固定一个「进入」按钮。 */
  function addSourceInterfaceRow(labelText:String, descText:String, onClick:Void->Void):Void
  {
    final button:Button = makeFlatButton('进入', true);
    button.width = mobileLayout ? 240 : 128;
    if (mobileLayout)
    {
      button.height = 92;
      button.fontSize = 36;
    }
    button.horizontalAlign = 'center';
    button.verticalAlign = 'center';
    button.onClick = function(_:MouseEvent) onClick();

    final host:HBox = new HBox();
    host.percentWidth = 100;
    host.percentHeight = 100;
    host.padding = 0;
    applyFont(host);
    host.addComponent(FlatUI.stretch());
    host.addComponent(button);

    addPageRow(makeRow(labelText, descText, host));
  }

  static function engineLabelOf(mode:String):String
  {
    return switch (mode)
    {
      case 'codename': L10n.t('options.ui_Codename引擎_7a1c65');
      case 'psychsource': L10n.t('options.ui_Psych源码引擎_4b9e27');
      default: L10n.t('options.ui_本体引擎_3d7e42');
    };
  }

  /**
   * 切换全局引擎源（无需重启进程，无遮罩直接生效）：
   * 写 `chain.json` + 内存 `preferredMode` + 恢复前端运行环境 → 重建当前设置页（刷新「全局引擎」下拉框）。
   * 用 `preUpdate` 延后一帧执行，避免在 HaxeUI 确认框/下拉的事件回调栈里销毁并重建页面组件。
   */
  function runSourceModeSwitch(mode:String):Void
  {
    FlxG.signals.preUpdate.addOnce(function():Void
    {
      try
      {
        funkin.system.EngineMode.requestMode(mode, true);
        Save.instance.flush();
      }
      catch (e:Dynamic)
      {
        trace('[OptionsState] Engine mode switch failed: $e');
      }

      try funkin.system.PsychSourceRuntime.restoreFrontend() catch (e:Dynamic) {}
      try funkin.system.CneRuntime.restoreFrontend() catch (e:Dynamic) {}

      final pageId:String = currentPageId != '' ? currentPageId : 'preferences';
      showPage(pageId);
    });
  }

  function buildPreferencesPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_偏好设置_074629')));

    // 语言：目前覆盖联机 / 公告 / 每日一言等新界面，老界面文案仍是写死的中文。
    addEnumRow(page, L10n.t('options.ui_界面语言_7a0878'), L10n.t('options.ui_选择界面文字语言目前联机_5da433'),
      [{label: L10n.t('options.ui_简体中文_d688a3'), value: 'zh'}, {label: 'English', value: 'en'}], Preferences.LANGUAGES.indexOf(Preferences.language),
      function(value:Dynamic):Void
      {
        Preferences.language = cast value;
      });

    // 全局引擎切换：确认后用炫酷的 Source 切换面板即时切换（无需重启进程），
    // 取消确认时由 gate 自动把下拉框退回原选中项（修复旧版取消重启后内存已改、UI 与配置不一致的坑）。
    final engineOptions:Array<{label:String, value:Dynamic}> = [
      {label: L10n.t('options.ui_本体引擎_3d7e42'), value: funkin.system.EngineMode.MODE_SOURCE},
      {label: L10n.t('options.ui_Codename引擎_7a1c65'), value: funkin.system.EngineMode.MODE_CODENAME},
      {label: L10n.t('options.ui_Psych源码引擎_4b9e27'), value: funkin.system.EngineMode.MODE_PSYCH_SOURCE}
    ];
    final engineIndex:Int = funkin.system.EngineMode.isCodeNameRequested() ? 1 : (funkin.system.EngineMode.isPsychSourceRequested() ? 2 : 0);
    addEnumRow(page, L10n.t('options.ui_全局引擎_9f3a21'), L10n.t('options.ui_切换全局运行引擎选择后需_8b4c10'), engineOptions, engineIndex,
      function(value:Dynamic):Void {}, function(value:Dynamic, done:Bool->Void):Void
      {
        final mode:String = cast value;
        if (mode == funkin.system.EngineMode.currentMode())
        {
          done(true);
          return;
        }
        showConfirm(L10n.t('options.ui_engine_live_switch_confirm_8c31d2', [engineLabelOf(mode)]),
          L10n.t('options.ui_switch_now_4e71b8'),
          function():Void
          {
            runSourceModeSwitch(mode);
            done(true);
          },
          function():Void
          {
            done(false);
          });
      });

    // 源码界面直达入口：预加载后端后在当前界面上覆盖进入，按返回回到设置页。
    addSourceInterfaceRow('进入 Psych Source 界面', '预加载并进入 Psych 源码菜单（无需重启）', function():Void
    {
      runAfterLandscape(function() funkin.system.PsychSourceRuntime.openSourceMenu(() -> new OptionsState()));
    });
    addSourceInterfaceRow('进入 Codename Source 界面', '预加载并进入 Codename 源码菜单（无需重启）', function():Void
    {
      runAfterLandscape(function() funkin.system.CneRuntime.openSourceMenu(() -> new OptionsState()));
    });

    #if FEATURE_NAUGHTYNESS
    addBoolRow(page, L10n.t('options.ui_低俗内容_ccf212'), L10n.t('options.ui_启用后游戏将包含低俗内容_6518bd'), () -> Preferences.naughtyness, function(value:Bool):Void
    {
      Preferences.naughtyness = value;
    });
    #end

    addBoolRow(page, L10n.t('options.ui_下落式_260e1b'), L10n.t('options.ui_启用后游戏中的音符将从顶_277f58'), () -> Preferences.downscroll, function(value:Bool):Void
    {
      Preferences.downscroll = value;
    });

    addPercentRow(page, L10n.t('options.ui_轨道背景_59a8e7'), L10n.t('options.ui_不透明度0100数值越高_44edc9'), () -> Preferences.strumlineBackgroundOpacity, function(value:Int):Void
    {
      Preferences.strumlineBackgroundOpacity = value;
    });

    #if FEATURE_HAPTICS
    var hapticsOptions:Array<
      {label:String, value:Dynamic}> = [{label: L10n.t('options.ui_全部_a8b0c2'), value: HapticsMode.ALL}, {label: L10n.t('options.ui_仅音符_6c5af6'), value: HapticsMode.NOTES_ONLY}, {
        label: L10n.t('options.ui_无_d81bb2'),
        value: HapticsMode.NONE
      }];
    var hapticsCurrentLabel:String = switch (Preferences.hapticsMode)
    {
      case HapticsMode.ALL: L10n.t('options.ui_全部_a8b0c2');
      case HapticsMode.NOTES_ONLY: L10n.t('options.ui_仅音符_6c5af6');
      case HapticsMode.NONE: L10n.t('options.ui_无_d81bb2');
    };
    var hapticsIndex:Int = 0;
    for (i in 0...hapticsOptions.length)
    {
      if (hapticsOptions[i].label == hapticsCurrentLabel) hapticsIndex = i;
    }
    addEnumRow(page, L10n.t('options.ui_触觉反馈_60c5cb'), L10n.t('options.ui_启用后游戏将播放触觉反馈_d520e1'), hapticsOptions, hapticsIndex, function(value:Dynamic):Void
    {
      Preferences.hapticsMode = value;
    });

    addNumberRow(page, L10n.t('options.ui_触觉强度_f15cd1'), L10n.t('options.ui_触觉反馈的强度数值越大触_03e003'), 0.1, 5, 0.1, 1, () -> Preferences.hapticsIntensityMultiplier, function(value:Float):Void
    {
      Preferences.hapticsIntensityMultiplier = value;
    });
    #end

    addBoolRow(page, L10n.t('options.ui_闪烁灯光_69e155'), L10n.t('options.ui_启用后游戏将播放闪烁灯光_e90bd2'), () -> Preferences.flashingLights, function(value:Bool):Void
    {
      Preferences.flashingLights = value;
    });

    addBoolRow(page, L10n.t('options.ui_镜头缩放_d7209d'), L10n.t('options.ui_启用后特定剧情时镜头会放_005e1c'), () -> Preferences.zoomCamera, function(value:Bool):Void
    {
      Preferences.zoomCamera = value;
    });

    addBoolRow(page, L10n.t('options.ui_启动弹窗公告_2b5d71'), L10n.t('options.ui_启用后进入游戏时会在标题_c01095'), () -> Preferences.showAnnouncements,
      function(value:Bool):Void
      {
        Preferences.showAnnouncements = value;
      });

    addEnumRow(page, L10n.t('options.ui_节拍跳动_a03015'), L10n.t('options.ui_控制菜单是否随节拍跳动数_29630f'), [{label: L10n.t('options.ui_关_d58a55'), value: 0}, {label: L10n.t('options.ui_轻_9b0f2e'), value: 1}, {label: L10n.t('options.ui_标准_544fac'), value: 2}, {label: L10n.t('options.ui_强_7d0096'), value: 3}],
      Preferences.menuBumpIntensity, function(value:Dynamic):Void
    {
      Preferences.menuBumpIntensity = value;
    });

    // Psych 的 timeBarType 四档：剩余时间 / 已播放时间 / 歌曲名 / 关闭。
    var timeBarOptions:Array<
      {label:String, value:Dynamic}> = [{label: L10n.t('options.ui_剩余时间_0445c1'), value: 'Time Left'}, {label: L10n.t('options.ui_已播放时间_f933e3'), value: 'Time Elapsed'}, {label: L10n.t('options.ui_歌曲名_a60879'),
        value: 'Song Name'}, {label: L10n.t('options.ui_关闭_b15d91'), value: 'Disabled'}];
    addEnumRow(page, L10n.t('options.ui_歌曲时间条_de7373'), L10n.t('options.ui_歌曲进行时在HUD上显示_c4dbdd'), timeBarOptions, Preferences.TIME_BAR_TYPES.indexOf(Preferences.timeBarType),
      function(value:Dynamic):Void
      {
        Preferences.timeBarType = cast value;
      });

    addBoolRow(page, L10n.t('options.ui_空按不扣分_fee713'), L10n.t('options.ui_启用后游戏将在玩家按下按_9e4a1d'), () -> Preferences.ghostTapping, function(value:Bool):Void
    {
      Preferences.ghostTapping = value;
    });

    addBoolRow(page, L10n.t('options.ui_打击音效_e53913'), L10n.t('options.ui_击中音符时播放打击音效_8b40f0'), () -> Preferences.hitSound, function(value:Bool):Void
    {
      Preferences.hitSound = value;
    });

    addBoolRow(page, L10n.t('options.ui_暂停音乐_d1e3a7'), L10n.t('options.ui_暂停时播放音乐_48c6f2'), () -> Preferences.pauseMusic, function(value:Bool):Void
    {
      Preferences.pauseMusic = value;
    });

    var healthBarOptions:Array<
      {label:String, value:Dynamic}> = [{label: L10n.t('options.ui_原版血条_30d890'), value: 'classic'}, {label: L10n.t('options.ui_图标数值_228bef'), value: 'compact'}];
    addEnumRow(page, L10n.t('options.ui_生命条显示_d9b5fc'), L10n.t('options.ui_选择游玩时血条与角色的显_f788d7'), healthBarOptions, Preferences.healthBarStyle == 'compact' ? 1 : 0, function(value:Dynamic):Void
    {
      Preferences.healthBarStyle = value;
    });

    addBoolRow(page, L10n.t('options.ui_多押残影_90a660'), L10n.t('options.ui_按住多个按键时所有按键都_4a87ed'), () -> Preferences.multiPressGhost, function(value:Bool):Void
    {
      Preferences.multiPressGhost = value;
    });

    addBoolRow(page, L10n.t('options.ui_字幕_a8c3cc'), L10n.t('options.ui_启用后游戏将显示剧情字幕_6f1fc1'), () -> Preferences.subtitles, function(value:Bool):Void
    {
      Preferences.subtitles = value;
    });

    #if !mobile
    addBoolRow(page, L10n.t('options.ui_失去焦点时暂停_81d855'), L10n.t('options.ui_窗口失去焦点点击其他程序_092bbf'), () -> Preferences.autoPause, function(value:Bool):Void
    {
      Preferences.autoPause = value;
    });
    #end

    #if FEATURE_SCREENSHOTS
    addBoolRow(page, L10n.t('options.ui_隐藏鼠标_b32f01'), L10n.t('options.ui_游戏中隐藏鼠标光标截图操_99be2c'), () -> Preferences.shouldHideMouse, function(value:Bool):Void
    {
      Preferences.shouldHideMouse = value;
    });

    addBoolRow(page, L10n.t('options.ui_精美预览_90b7db'), L10n.t('options.ui_截图时展示预览图_835d71'), () -> Preferences.fancyPreview, function(value:Bool):Void
    {
      Preferences.fancyPreview = value;
    });

    addBoolRow(page, L10n.t('options.ui_保存时预览_160581'), L10n.t('options.ui_截图保存到磁盘后展示预览_cba4cf'), () -> Preferences.previewOnSave, function(value:Bool):Void
    {
      Preferences.previewOnSave = value;
    });
    #end

    // mod 脚本直接往内置 preferences 页追加的选项（不新建页面）。
    appendLegacyPreferencesModRows();

    // ---- 退出游戏 ----
    // 移动端主菜单已经和桌面统一（不再有悬浮返回键），桌面版也没有窗口外的退出入口，
    // 所以这里给两端都留一个正经的退出路径。
    #if sys
    addPageRow(makePageTitle(L10n.t('options.ui_结束_12f1d7')));
    var quitBtn:Button = makeFlatButton(L10n.t('options.ui_退出游戏_0eca40'), true);
    quitBtn.percentWidth = 100;
    quitBtn.onClick = function(_:MouseEvent)
    {
      showConfirm(L10n.t('options.ui_确定要退出游戏吗_3d1712'), L10n.t('options.ui_退出_c39922'), function()
      {
        System.exit(0);
      });
    };
    addPageRow(quitBtn);
    #end
  }

  /**
   * 把 mod 往内置 preferences 页追加的选项也画出来。
   */
  function appendLegacyPreferencesModRows():Void
  {
    if (legacyPreferencesPage == null) return;
    if (legacyPreferencesPage.modPrefItems.length == 0) return;

    addPageRow(makePageTitle(L10n.t('options.ui_模组设置_c5720a')));
    buildModPrefRows(legacyPreferencesPage.modPrefItems);
  }

  // ========================================================================
  // 图形页
  // ========================================================================

  function buildGraphicsPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_图形_9be72b')));

    // 界面主题：整套浮动面板的配色（+ haxeui 自带主题）。改完直接重建当前界面，
    // 否则已经烤进 customStyle 的旧颜色不会变，会看到"白面板里塞着黑开关"。
    var themeOptions:Array<{label:String, value:Dynamic}> = [{label: L10n.t('options.ui_暗色_adb7e5'), value: 'Dark'}, {label: L10n.t('options.ui_亮色_a32b3b'), value: 'Light'}];
    var themeIndex:Int = Preferences.isLightTheme() ? 1 : 0;

    addEnumRow(page, L10n.t('options.ui_界面主题_311e51'), L10n.t('options.ui_设置Mod菜单等界面的配_adeec3'), themeOptions, themeIndex,
      function(value:Dynamic):Void
      {
        final next:String = cast value;
        // 值没变就不重建界面：重建会 `resetState()`，而它一旦在错误时机触发，
        // 表现就是「点了图形，闪一下又回到偏好设置」。
        if (next == Preferences.uiTheme) return;

        Preferences.uiTheme = next;
        funkin.ui.flat.FlatUI.applyThemePreference();

        // 重建界面，让所有控件按新调色板重新生成。
        // **必须延后一帧**：这里还在下拉框自己的 `onChange` 里，当场 `resetState()` 会把正在
        // 派发事件的 HaxeUI 根组件拆掉（表现就是"点了没反应/整页消失"）。
        FlxTimer.wait(0, () ->
        {
          // 重建后要停在「图形」页，而不是被 `create()` 丢回偏好设置。
          pendingPage = 'graphics';
          if (FlxG.state != null) FlxG.resetState();
        });
      });

    // 主题色：单独一页（色卡 + 实时预览 + 明暗）。做成下拉框就没法"点一下看效果"，
    // 而且以后还会加更多预设。
    final accentButton:Button = makeFlatButton(L10n.t('options.ui_打开主题色_dcb970'), false);
    accentButton.onClick = function(_:MouseEvent) switchOutTo(() -> new funkin.ui.theme.ThemeState(() -> new OptionsState()));
    addPageRow(makeRow(L10n.t('options.ui_主题色_b47707'), L10n.t('options.ui_强调色按钮进度条选歌界面_41497b'), accentButton));

    var qualityOptions:Array<
      {label:String, value:Dynamic}> = [{label: L10n.t('options.ui_高_4296d7'), value: 'High'}, {label: L10n.t('options.ui_中_aed1df'), value: 'Medium'}, {label: L10n.t('options.ui_低_19ac67'), value: 'Low'}];
    var qualityIndex:Int = switch (Preferences.graphicsQuality)
    {
      case 'Medium': 1;
      case 'Low': 2;
      default: 0;
    };
    addEnumRow(page, L10n.t('options.ui_画质_0e705f'), L10n.t('options.ui_数值越高游戏看起来越好性_2e965a'), qualityOptions, qualityIndex, function(value:Dynamic):Void
    {
      Preferences.graphicsQuality = value;
    });

    #if !(mobile || web)
    var vsyncOptions:Array<
      {label:String, value:Dynamic}> = [{label: L10n.t('options.ui_关闭_b15d91'), value: WindowVSyncMode.OFF}, {label: L10n.t('options.ui_开启_cc42dd'), value: WindowVSyncMode.ON}, {
        label: L10n.t('options.ui_自适应_07c60b'),
        value: WindowVSyncMode.ADAPTIVE
      }];
    var vsyncIndex:Int = switch (Preferences.vsyncMode)
    {
      case WindowVSyncMode.ON: 1;
      case WindowVSyncMode.ADAPTIVE: 2;
      default: 0;
    };
    addEnumRow(page, L10n.t('options.ui_垂直同步_ad17b0'), L10n.t('options.ui_启用后防止游戏中出现画面_881cc4'), vsyncOptions, vsyncIndex, function(value:Dynamic):Void
    {
      Preferences.vsyncMode = value;
    });

    addBoolRow(page, L10n.t('options.ui_无限制帧率_cd25c5'), L10n.t('options.ui_不限制游戏帧率启用后下面_7f3daf'), () -> Preferences.unlockedFramerate, function(value:Bool):Void
    {
      Preferences.unlockedFramerate = value;
    });

    addBoolRow(page, L10n.t('options.ui_渲染独立_2f9c61'), L10n.t('options.ui_将更新与绘制分开_7ae3d4'), () -> Preferences.independentRender, function(value:Bool):Void
    {
      Preferences.independentRender = value;
    });

    addNumberRow(page, L10n.t('options.ui_更新帧率_4d8b12'), L10n.t('options.ui_每秒逻辑更新次数_b31e70'), 30, 500, 5, 0, () -> Preferences.framerate, function(value:Float):Void
    {
      Preferences.framerate = Std.int(value);
    });

    addNumberRow(page, L10n.t('options.ui_渲染帧率_9a1f05'), L10n.t('options.ui_独立渲染帧率说明_c6d2e8'), 30, 500, 5, 0, () -> Preferences.drawFramerate, function(value:Float):Void
    {
      Preferences.drawFramerate = Std.int(value);
    });
    #end

    // 转场速度：切场景时的黑场淡出/淡入。`Off` 是硬切，适合嫌等待的玩家；
    // 「慢」是给录屏/直播用的。改完立刻生效（`InitState.applyTransitionSettings` 之外，
    // 这里再套一次，避免要重启）。
    var transitionOptions:Array<
      {label:String, value:Dynamic}> = [{label: L10n.t('options.ui_关闭硬切_ecdee3'), value: 'Off'}, {label: L10n.t('options.ui_快_8fcedb'), value: 'Fast'}, {label: L10n.t('options.ui_标准_544fac'), value: 'Normal'},
        {label: L10n.t('options.ui_慢_e0b665'), value: 'Slow'}];
    var transitionIndex:Int = switch (Preferences.transitionSpeed)
    {
      case 'Off': 0;
      case 'Fast': 1;
      case 'Slow': 3;
      default: 2;
    };
    addEnumRow(page, L10n.t('options.ui_转场速度_02faff'), L10n.t('options.ui_切换界面时转场动画的时长_86bb9b'), transitionOptions,
      transitionIndex,
      function(value:Dynamic):Void
      {
        Preferences.transitionSpeed = Std.string(value);
        funkin.InitState.applyTransitionSettings();
      });

    #if !mobile
    addBoolRow(page, L10n.t('options.ui_启动时全屏_bee386'), L10n.t('options.ui_游戏启动时自动全屏_6afb74'), () -> Preferences.autoFullscreen, function(value:Bool):Void
    {
      Preferences.autoFullscreen = value;
    });
    #end
  }

  // ========================================================================
  // 音频页
  // ========================================================================

  function buildAudioPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_音频_726dd5')));

    addPercentRow(page, L10n.t('options.ui_主音量_5f5aaa'), L10n.t('options.ui_游戏的整体音量_901199'), () -> Std.int(Preferences.masterVolume * 100), function(value:Int):Void
    {
      Preferences.masterVolume = value / 100;
    });

    addPercentRow(page, L10n.t('options.ui_音乐音量_90a699'), L10n.t('options.ui_游戏音乐的整体音量_2ac605'), () -> Std.int(Preferences.musicVolume * 100), function(value:Int):Void
    {
      Preferences.musicVolume = value / 100;
    });

    addPercentRow(page, L10n.t('options.ui_音效音量_56ac95'), L10n.t('options.ui_游戏音效的整体音量_f7df6f'), () -> Std.int(Preferences.sfxVolume * 100), function(value:Int):Void
    {
      Preferences.sfxVolume = value / 100;
    });

    addBoolRow(page, L10n.t('options.ui_静音_351cb1'), L10n.t('options.ui_启用后游戏将静音_d0ce7c'), () -> Preferences.muted, function(value:Bool):Void
    {
      Preferences.muted = value;
    });

    // 输出设备：Windows 特供。列表 = 默认设备 + 所有设备；丢失的已存设备显示为 "(不可用)"。
    final DEFAULT_DEVICE_LABEL = "默认设备";
    var savedDevice:String = Preferences.audioOutputDevice;
    var currentList:Array<String> = AudioDeviceUtil.getDevicesForMenu();

    var deviceLabels:Array<String> = [DEFAULT_DEVICE_LABEL];
    for (device in currentList)
    {
      deviceLabels.push(device);
    }

    var deviceIndex:Int = 0;
    if (savedDevice != null && savedDevice != '')
    {
      var deviceMissing:Bool = true;
      for (i in 0...deviceLabels.length)
      {
        if (deviceLabels[i] == savedDevice)
        {
          deviceIndex = i;
          deviceMissing = false;
          break;
        }
      }
      if (deviceMissing)
      {
        deviceLabels.push(L10n.t('options.ui_savedDevice不_4712e1', [savedDevice]));
        deviceIndex = deviceLabels.length - 1;
      }
    }

    var deviceOptions:Array<
      {label:String, value:Dynamic}> = [];
    for (i in 0...deviceLabels.length)
    {
      var label:String = deviceLabels[i];
      // 把「(不可用)」后缀还原成真实设备名，存档值保持原始字符串。
      var value:String = (i == deviceIndex && deviceLabels[i].endsWith(L10n.t('options.ui_不可用_6a9126'))) ? savedDevice : label;
      deviceOptions.push({label: label, value: value});
    }

    addEnumRow(page, L10n.t('options.ui_输出设备_5f55c1'), L10n.t('options.ui_游戏音频的输出设备需要重_e938a1'), deviceOptions, deviceIndex, function(value:Dynamic):Void
    {
      Preferences.audioOutputDevice = value;
    });
  }

  // ========================================================================
  // 个性化页
  // ========================================================================

  /**
   * 个性化已经搬到主菜单的独立页面（`PersonalizationState`，带大图预览）。
   *
   * 这里只留一个入口，方便从设置里也能进去；真正的编辑界面在那边。
   */
  function buildPersonalizationPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_个性化_45b21b')));

    var line:Label = new Label();
    line.text = L10n.t('options.ui_主菜单背景暂停音乐BFG_d4b50e');
    line.customStyle.fontSize = 17;
    line.color = UI_TEXT_BODY;
    line.percentWidth = 100;
    line.height = 72;
    line.paddingLeft = 8;
    applyFont(line);
    addPageRow(line, 2);

    var button:Button = makeFlatButton(L10n.t('options.ui_打开个性化_c54eb8'), true);
    button.onClick = function(_:MouseEvent)
    {
      openPersonalization();
    };
    addPageRow(makeRow(L10n.t('options.ui_个性化设置_831709'), L10n.t('options.ui_带预览地调整菜单外观_761eb8'), button));
  }

  /**
   * 跳到独立页面。
   *
   * 沿用「自定义按键」那套做法：先把 root 藏掉，断掉 `MouseHelper` 的伪造 MOUSE_UP 链
   * （否则同一次点击会把 `switchState` 触发两次，表现成闪一下就回来），下一帧再切。
   */
  function openPersonalization():Void
  {
    // 顺序很重要：**先**让帘幕盖满，再藏 root。原来是先 `root.hidden = true`，
    // 玩家会先看到设置页整屏消失、黑一下，然后才轮到转场 —— 那一下空白就是割裂感的来源。
    FlatWipe.coverState(EXIT_COVER_DURATION, () ->
    {
      root.hidden = true;

      // 仍然等一帧再切：HaxeUI 在切换时会补发一次 MOUSE_UP/MOUSE_MOVE，
      // 不等就会「闪一下就回来」。帘幕这时候还在盖着（`HOLD_TIMEOUT` 兜底），
      // 所以这一帧的空档玩家看不到。
      FlxTimer.wait(0, () ->
      {
        Cursor.hide();
        FlatWipe.skipTransInForNextState();
        FlxG.switchState(() -> new funkin.ui.personalization.PersonalizationState());
      });
    });
  }

  // ========================================================================
  // 开发人员页
  // ========================================================================
  #if !mobile
  function buildDeveloperPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_开发人员_c5a5cf')));

    #if FEATURE_DEBUG_DISPLAY
    var displayOptions:Array<
      {label:String, value:Dynamic}> = [
        {label: L10n.t('options.ui_详细_1f0a3a'), value: DebugDisplayMode.Advanced},
        {label: L10n.t('options.ui_简单_d517ac'), value: DebugDisplayMode.Simple},
        {label: L10n.t('options.ui_仅FPS_f1910d'), value: DebugDisplayMode.Fps},
        {label: L10n.t('options.ui_关闭_b15d91'), value: DebugDisplayMode.Off}
    ];
    var displayIndex:Int = switch (Preferences.debugDisplay)
    {
      case DebugDisplayMode.Advanced: 0;
      case DebugDisplayMode.Simple: 1;
      case DebugDisplayMode.Fps: 2;
      default: 3;
    };
    addEnumRow(page, L10n.t('options.ui_调试信息显示_5f7ce5'), L10n.t('options.ui_左上角调试信息的显示模式_6fa3e8'), displayOptions, displayIndex, function(value:Dynamic):Void
    {
      Preferences.debugDisplay = value;
    });

    final fpsModeOptions:Array<{label:String, value:Dynamic}> = [
      {label: 'TPS', value: 'TPS'},
      {label: 'FPS', value: 'FPS'}
    ];
    final fpsModeIndex:Int = Preferences.fpsDisplayMode == 'FPS' ? 1 : 0;
    addEnumRow(page, L10n.t('options.ui_帧率显示类型_3c7a52'), L10n.t('options.ui_选择FPS或TPS_8e1d64'), fpsModeOptions, fpsModeIndex, function(value:Dynamic):Void
    {
      Preferences.fpsDisplayMode = Std.string(value);
    });

    addPercentRow(page, L10n.t('options.ui_调试信息背景_6ab6e1'), L10n.t('options.ui_调试信息背景的不透明度_6155c3'), () -> Std.int(Preferences.debugDisplayBGOpacity), function(value:Int):Void
    {
      Preferences.debugDisplayBGOpacity = value;
    });
    #end

    #if FEATURE_DEBUG_FUNCTIONS
    addBoolRow(page, L10n.t('options.ui_显示碰撞箱_6ce061'), L10n.t('options.ui_启用后物件将显示碰撞箱_c345cc'), () -> Preferences.debugDrawBoxes, function(value:Bool):Void
    {
      Preferences.debugDrawBoxes = value;
    });

    addBoolRow(page, L10n.t('options.ui_引擎调试浮层_a38009'), L10n.t('options.ui_启用后将显示引擎的实时调_58ff47'), () -> Preferences.debugStatsOverlay, function(value:Bool):Void
    {
      Preferences.debugStatsOverlay = value;
    });
    #end

    #if sys
    var modsFolderBtn:Button = new Button();
    modsFolderBtn.text = L10n.t('options.ui_打开mods文件夹_3821fe');
    modsFolderBtn.percentWidth = 100;
    applyFont(modsFolderBtn);
    modsFolderBtn.onClick = function(_:MouseEvent)
    {
      // 用绝对路径：桌面端 cwd 就是 bin 目录，但安卓上 `getModFolder()` 才是那个可写的绝对目录。
      FileUtil.openFolder(ModRegistry.modsRoot() ?? PolymodHandler.getModFolder());
    };
    addPageRow(modsFolderBtn);

    var gameDirBtn:Button = new Button();
    gameDirBtn.text = L10n.t('options.ui_打开游戏目录_795b6d');
    gameDirBtn.percentWidth = 100;
    applyFont(gameDirBtn);
    gameDirBtn.onClick = function(_:MouseEvent)
    {
      FileUtil.openFolder(Sys.getCwd());
    };
    addPageRow(gameDirBtn);

    var logDirBtn:Button = new Button();
    logDirBtn.text = L10n.t('options.ui_打开日志文件夹_260fd9');
    logDirBtn.percentWidth = 100;
    applyFont(logDirBtn);
    logDirBtn.onClick = function(_:MouseEvent)
    {
      FileUtil.openFolder(CrashHandler.LOG_FOLDER);
    };
    addPageRow(logDirBtn);
    #end

    // 平面 UI 预览：这套零件（卡片 / 设置行 / 胶囊开关 / 等槽滚动）的用法示例，
    // 其它 State 要复用时可以直接看那个文件的 create()。
    var galleryButton:Button = makeFlatButton(L10n.t('options.ui_打开_d7098f'), true);
    galleryButton.onClick = function(_:MouseEvent)
    {
      switchOutTo(() -> new funkin.ui.flat.FlatGalleryState());
    };
    addPageRow(FlatUI.settingRow(L10n.t('options.ui_平面UI预览_d9c648'), L10n.t('options.ui_扁平控件与滚动列表示例_2006ed'), galleryButton));
  }
  #end

  // ========================================================================
  // 键位页（HaxeUI 版，绑定逻辑与旧版 ControlsMenu 一致）
  // ========================================================================
  // 键位页的一行：一个操作 + 两列键位（键盘 / 手柄各两列）。类型定义见文件末尾的 ControlRow。
  // 每个操作显示的键位列数（与旧版 ControlsMenu 一致）。
  public static inline final COLUMNS:Int = 2;

  // 冲突组（与旧版 ControlsMenu 一致）：组内任意两个操作绑了同一键时自动交换。
  static final CONTROL_GROUPS:Array<Array<Control>> = [[NOTE_UP, NOTE_DOWN, NOTE_LEFT, NOTE_RIGHT], [UI_UP, UI_DOWN, UI_LEFT, UI_RIGHT, ACCEPT, BACK], [CUTSCENE_ADVANCE], [FREEPLAY_FAVORITE, FREEPLAY_LEFT, FREEPLAY_RIGHT, FREEPLAY_CHAR_SELECT], [WINDOW_FULLSCREEN, #if FEATURE_SCREENSHOTS WINDOW_SCREENSHOT, #end], [VOLUME_UP, VOLUME_DOWN, VOLUME_MUTE], [#if FEATURE_DEBUG_MENU DEBUG_MENU, #end#if FEATURE_CHART_EDITOR DEBUG_CHART, #end#if FEATURE_STAGE_EDITOR DEBUG_STAGE, #end DEBUG_DISPLAY]];

  var controlRows:Array<ControlRow> = [];
  var controlGroups:Array<Array<Int>> = []; // 组 -> 行下标列表（冲突交换用）
  var currentDevice:Device = Device.Keys;
  var pendingBind:Null<
    {row:ControlRow, col:Int, keyUsedToEnter:Int}> = null;
  var actionPrevented:Bool = false;
  var controlsStatusLabel:Null<Label> = null;

  function buildControlsPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_键位_b29ac5')));

    controlsStatusLabel = new Label();
    controlsStatusLabel.percentWidth = 100;
    controlsStatusLabel.fontSize = 18;
    controlsStatusLabel.text = L10n.t('options.ui_点击右侧键位按钮后按任意_88a9a2');
    applyFont(controlsStatusLabel);
    addPageRow(controlsStatusLabel);

    // 设备切换（存在手柄时；与旧版一致：键盘 + 第一个活动手柄）。
    if (FlxG.gamepads.numActiveGamepads > 0)
    {
      var deviceBox:HBox = new HBox();
      deviceBox.percentWidth = 100;
      applyFont(deviceBox);
      addPageRow(deviceBox);

      var keysBtn:Button = new Button();
      keysBtn.text = L10n.t('options.ui_键盘_c35755');
      applyFont(keysBtn);
      keysBtn.onClick = function(_:MouseEvent)
      {
        currentDevice = Device.Keys;
        rebuildControlsRows();
      };
      deviceBox.addComponent(keysBtn);

      var padBtn:Button = new Button();
      padBtn.text = L10n.t('options.ui_手柄_6f9590');
      applyFont(padBtn);
      padBtn.onClick = function(_:MouseEvent)
      {
        currentDevice = Device.Gamepad(FlxG.gamepads.firstActive.id);
        rebuildControlsRows();
      };
      deviceBox.addComponent(padBtn);
    }

    buildControlRows();
  }

  /**
   * 切换键盘/手柄后重建整个页面。
   *
   * 键位行现在直接挂在 `FlatScroll` 里（每行一个槽，才能滚动），没有「只清空的子容器」
   * 可以复用，整页重建最省事；滚动位置回到顶部，正好也符合切换设备后重新看一遍的预期。
   */
  function rebuildControlsRows():Void
  {
    showPage('controls');
  }

  function buildControlRows():Void
  {
    controlRows = [];
    controlGroups = [];

    // 与旧版一致：解锁角色不足 2 个时跳过角色选择操作。
    var freeplayCharacterCount:Int = countUnlockedCharacters();
    var skipFreeplayCharSelect:Bool = freeplayCharacterCount <= 1;

    var lastPrefix:String = '';
    var headerIndex:Int = 0;

    for (control in Control.createAll())
    {
      if (skipFreeplayCharSelect && control == Control.FREEPLAY_CHAR_SELECT) continue;

      var prefix:String = control.getName().split('_')[0];
      if (prefix != lastPrefix)
      {
        var headerText:String = switch (prefix)
        {
          case 'UI': L10n.t('options.ui_界面_785abc');
          case 'NOTE': L10n.t('options.ui_音符_dd32f4');
          case 'CUTSCENE': L10n.t('options.ui_过场动画_7258e4');
          case 'FREEPLAY': L10n.t('options.ui_自由游玩_892a30');
          case 'WINDOW': L10n.t('options.ui_窗口_5e68f5');
          case 'VOLUME': L10n.t('options.ui_音量_09b095');
          case 'DEBUG': L10n.t('options.ui_调试_b7c0bf');
          default: prefix;
        };

        var header:Label = new Label();
        header.text = headerText;
        header.fontSize = 24;
        header.customStyle.fontBold = true;
        header.paddingTop = 10;
        applyFont(header);
        addPageRow(header);
        lastPrefix = prefix;
      }

      var rowIndex:Int = controlRows.length;
      var row:ControlRow = {
        control: control,
        name: control.getName(),
        buttons: [],
        inputs: [],
        groups: []
      };

      for (col in 0...COLUMNS)
      {
        var button:Button = new Button();
        button.width = 220;
        applyFont(button);
        final r:ControlRow = row;
        final c:Int = col;
        button.onClick = function(_:MouseEvent)
        {
          onSelectControl(r, c);
        };
        row.buttons.push(button);
      }

      var line:HBox = new HBox();
      line.percentWidth = 100;
      applyFont(line);

      var nameLabel:Label = new Label();
      nameLabel.text = getControlDisplayName(control.getName());
      // 百分比宽 ≤100%：此前 100% 会把右侧键位按钮挤出容器导致不可见。
      nameLabel.percentWidth = 40;
      nameLabel.fontSize = UI_FONT_SIZE;
      nameLabel.verticalAlign = 'center';
      applyFont(nameLabel);
      line.addComponent(nameLabel);

      for (button in row.buttons)
      {
        button.verticalAlign = 'center';
        line.addComponent(button);
      }

      addPageRow(line);
      controlRows.push(row);
    }

    // 冲突组（与旧版一致）：组内任意两个操作绑了同一键时自动交换。
    for (groupControls in CONTROL_GROUPS)
    {
      var groupRows:Array<Int> = [];
      for (groupControl in groupControls)
      {
        for (rowIndex in 0...controlRows.length)
        {
          if (controlRows[rowIndex].control == groupControl)
          {
            groupRows.push(rowIndex);
            controlRows[rowIndex].groups.push(controlGroups.length);
          }
        }
      }
      if (groupRows.length > 0) controlGroups.push(groupRows);
    }

    refreshControlInputs();
  }

  function refreshControlInputs():Void
  {
    var controls = PlayerSettings.player1.controls;
    for (row in controlRows)
    {
      var list:Array<Int> = controls.getInputsFor(row.control, currentDevice).distinct();
      row.inputs = [for (i in 0...COLUMNS) i < list.length ? list[i] : -1];
      for (col in 0...row.buttons.length)
      {
        row.buttons[col].text = getControlInputLabel(row.inputs[col]);
      }
    }
  }

  function refreshControlRow(row:ControlRow):Void
  {
    for (col in 0...row.buttons.length)
    {
      row.buttons[col].text = getControlInputLabel(row.inputs[col]);
    }
  }

  function getControlInputLabel(input:Int):String
  {
    return input == -1 ? '---' : InputUtil.format(input, currentDevice);
  }

  function getControlDisplayName(controlName:String):String
  {
    return switch (controlName)
    {
      case 'NOTE_UP': L10n.t('options.ui_上_af767b');
      case 'NOTE_LEFT': L10n.t('options.ui_左_d2aff1');
      case 'NOTE_RIGHT': L10n.t('options.ui_右_4d9c32');
      case 'NOTE_DOWN': L10n.t('options.ui_下_3850a1');
      case 'UI_UP': L10n.t('options.ui_上界面_2830b9');
      case 'UI_LEFT': L10n.t('options.ui_左界面_56ebe8');
      case 'UI_RIGHT': L10n.t('options.ui_右界面_9a92fa');
      case 'UI_DOWN': L10n.t('options.ui_下界面_6c6c89');
      case 'ACCEPT': L10n.t('options.ui_确认_e83a25');
      case 'BACK': L10n.t('options.ui_返回_5f4112');
      case 'PAUSE': L10n.t('options.ui_暂停_8d63ef');
      case 'RESET': L10n.t('options.ui_重置_4b9c32');
      case 'CUTSCENE_ADVANCE': L10n.t('options.ui_跳过对话_73db92');
      case 'FREEPLAY_FAVORITE': L10n.t('options.ui_收藏_ae336c');
      case 'FREEPLAY_LEFT': L10n.t('options.ui_自由游玩左_0e363b');
      case 'FREEPLAY_RIGHT': L10n.t('options.ui_自由游玩右_af3a51');
      case 'FREEPLAY_CHAR_SELECT': L10n.t('options.ui_角色选择_c2076c');
      case 'FREEPLAY_JUMP_TO_TOP': L10n.t('options.ui_跳到顶部_abe695');
      case 'FREEPLAY_JUMP_TO_BOTTOM': L10n.t('options.ui_跳到底部_6eb0a8');
      case 'WINDOW_FULLSCREEN': L10n.t('options.ui_全屏_185926');
      case 'WINDOW_SCREENSHOT': L10n.t('options.ui_截图_369abf');
      case 'VOLUME_UP': L10n.t('options.ui_音量_c90e17');
      case 'VOLUME_DOWN': L10n.t('options.ui_音量_69b06d');
      case 'VOLUME_MUTE': L10n.t('options.ui_静音_351cb1');
      case 'DEBUG_MENU': L10n.t('options.ui_调试菜单_aed4f3');
      case 'DEBUG_CHART': L10n.t('options.ui_谱面编辑器_883023');
      case 'DEBUG_STAGE': L10n.t('options.ui_舞台编辑器_1190b2');
      case 'DEBUG_DISPLAY': L10n.t('options.ui_调试显示_1b6bc3');
      default: controlName;
    }
  }

  function countUnlockedCharacters():Int
  {
    return PlayerRegistry.instance.countUnlockedCharacters();
  }

  function onSelectControl(row:ControlRow, col:Int):Void
  {
    if (pendingBind != null) return;
    if (actionPrevented) return;

    var keyUsed:Int = FlxG.keys.firstJustPressed();
    pendingBind = {row: row, col: col, keyUsedToEnter: keyUsed};

    if (controlsStatusLabel != null)
    {
      controlsStatusLabel.text = L10n.t('options.ui_按任意键重新绑定getC_ccfdcc', [getControlDisplayName(row.name), col + 1]);
    }
  }

  function cancelBind():Void
  {
    pendingBind = null;
    actionPrevented = false;
    if (controlsStatusLabel != null)
    {
      controlsStatusLabel.text = L10n.t('options.ui_点击右侧键位按钮后按任意_88a9a2');
    }
  }

  /**
   * 与旧版 ControlsMenu 的绑定逻辑逐行对应（冲突组交换 / 同列查重 / 防解绑保护 / 左右列交换）。
   */
  function onInputSelect(row:ControlRow, col:Int, input:Int):Void
  {
    var controls = PlayerSettings.player1.controls;

    // 防解绑：UI 组的右列绑定在左列存在时不可解绑（旧版语义）。
    if (input == -1 && !(controlRows.indexOf(row) == 0 && col == 1))
    {
      var rightNeighbor:Null<Int> = null;
      if (col == 0)
      {
        rightNeighbor = row.inputs[1];
      }
      else
      {
        var nextIndex:Int = controlRows.indexOf(row) + 1;
        if (nextIndex < controlRows.length) rightNeighbor = controlRows[nextIndex].inputs[0];
      }
      var inUIGroup:Bool = false;
      for (groupIndex in row.groups)
      {
        if (groupIndex == 1) inUIGroup = true;
      }
      if (inUIGroup && rightNeighbor != null && rightNeighbor != -1)
      {
        actionPrevented = true;
        if (controlsStatusLabel != null)
        {
          controlsStatusLabel.text = L10n.t('options.ui_你不能解绑那个键ESC关_7ec459');
        }
        return;
      }
    }

    // 同行查重：两列不能绑同一个键。
    if (input != -1)
    {
      for (otherCol in 0...COLUMNS)
      {
        if (row.inputs[otherCol] == input) return;
      }
    }

    // 冲突组交换：组内其他操作绑了同一键时，把那个键换成当前列的原绑定。
    var oldInput:Int = row.inputs[col];
    for (groupIndex in row.groups)
    {
      var group:Array<Int> = controlGroups[groupIndex];
      for (otherRowIndex in group)
      {
        var otherRow:ControlRow = controlRows[otherRowIndex];
        if (otherRow == row) continue;
        for (otherCol in 0...COLUMNS)
        {
          if (otherRow.inputs[otherCol] == input)
          {
            controls.replaceBinding(otherRow.control, currentDevice, oldInput, otherRow.inputs[otherCol]);
            otherRow.inputs[otherCol] = oldInput;
            refreshControlRow(otherRow);
          }
        }
      }
    }

    if (input == -1)
    {
      controls.replaceBinding(row.control, currentDevice, FlxKey.NONE, row.inputs[col]);
      row.inputs[col] = -1;
      refreshControlRow(row);
      PlayerSettings.player1.saveControls();
      cancelBind();
      return;
    }

    // 右列：若左列为空，先把新绑定挪到左列。
    if (col == 1 && row.inputs[0] == -1)
    {
      controls.replaceBinding(row.control, currentDevice, input, row.inputs[1]);
      row.inputs[1] = row.inputs[0];
      row.inputs[0] = input;
      refreshControlRow(row);
      PlayerSettings.player1.saveControls();
      cancelBind();
      return;
    }

    // 左列解绑时若右列有绑定，把右列的挪到左列。
    if (col == 0 && input == -1 && row.inputs[1] != -1)
    {
      controls.replaceBinding(row.control, currentDevice, FlxKey.NONE, row.inputs[0]);
      row.inputs[0] = row.inputs[1];
      row.inputs[1] = -1;
      refreshControlRow(row);
      PlayerSettings.player1.saveControls();
      cancelBind();
      return;
    }

    controls.replaceBinding(row.control, currentDevice, input, row.inputs[col]);
    row.inputs[col] = input;
    refreshControlRow(row);
    PlayerSettings.player1.saveControls();
    cancelBind();
  }

  // ========================================================================
  // 存档数据页
  // ========================================================================

  function buildSaveDataPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_保存数据设置_4567cb')));

    var clearBtn:Button = new Button();
    clearBtn.text = L10n.t('options.ui_清除数据_d81f0b');
    clearBtn.percentWidth = 100;
    applyFont(clearBtn);
    clearBtn.onClick = function(_:MouseEvent)
    {
      confirmAndClearData();
    };
    addPageRow(clearBtn);
  }

  function clearDataPrompt():Void
  {
    confirmAndClearData();
  }

#if (mobile || virtual_controls)
  // ========================================================================
  // 触屏按键（hitbox）页
  // ========================================================================

  /**
   * 4 个方向在 hitbox 里的序号：左 / 下 / 上 / 右（与 `FunkinHitbox` 的创建顺序一致）。
   */
  // 存 key、用时再翻：`static final` 在类首次加载时求值，那时资源库可能还没注册，
  // 直接调 `L10n.t()` 会把翻译永久定格（切语言也不变）。
  static final HITBOX_BUTTON_LABEL_KEYS:Array<String> = ['options.ui_左键_8b3630', 'options.ui_下键_060e06', 'options.ui_上键_714a2a', 'options.ui_右键_97df31'];

  // ========================================================================
  // Psych / Codename 引擎设置（复用前端设置界面，写入各自引擎的存档）
  // ========================================================================
  static var psychPrefsLoaded:Bool = false;
  static var cnePrefsLoaded:Bool = false;

  /** 只从存档读取字段，不触发 Psych 自己的帧率/音量/键位副作用。 */
  function ensurePsychPrefsLoaded():Void
  {
    if (psychPrefsLoaded) return;
    psychPrefsLoaded = true;
    try
    {
      if (FlxG.save.data != null)
      {
        final data = backend.ClientPrefs.data;
        for (key in Reflect.fields(data))
        {
          if (key == 'gameplaySettings') continue;
          if (Reflect.hasField(FlxG.save.data, key)) Reflect.setField(data, key, Reflect.field(FlxG.save.data, key));
        }
      }
    }
    catch (e:Dynamic)
    {
      trace('[Options] 加载 Psych 设置失败: ' + Std.string(e));
    }
  }

  function savePsychPrefs():Void
  {
    try
    {
      final data = backend.ClientPrefs.data;
      for (key in Reflect.fields(data)) Reflect.setField(FlxG.save.data, key, Reflect.field(data, key));
      FlxG.save.flush();
    }
    catch (e:Dynamic) {}
  }

  /** 读取 CNE 自己的 Options 存档，但不调用 applySettings()（避免改写前端键位/帧率）。 */
  function ensureCodenamePrefsLoaded():Void
  {
    if (cnePrefsLoaded) return;
    cnePrefsLoaded = true;
    try
    {
      @:privateAccess codename.funkin.options.Options.bindSave();
      codename.funkin.options.Options.__load();
    }
    catch (e:Dynamic)
    {
      trace('[Options] 加载 Codename 设置失败: ' + Std.string(e));
    }
  }

  function saveCodenamePrefs():Void
  {
    try codename.funkin.options.Options.__flush() catch (e:Dynamic) {}
  }

  function addEngineNote(page:Component, text:String, height:Float = 46):Void
  {
    var note:Label = new Label();
    note.percentWidth = 100;
    note.fontSize = 14;
    note.wordWrap = true;
    note.height = height;
    note.text = text;
    applyFont(note);
    addPageRow(note);
  }

  function buildPsychSettingsPage(page:Component):Void
  {
    ensurePsychPrefsLoaded();
    final d = backend.ClientPrefs.data;
    addPageRow(makePageTitle('Psych Engine 设置'));
    addEngineNote(page, '对应 Psych Engine 原版设置，进入 Psych 源码模式时生效。');

    addBoolRow(page, '下滚 (Downscroll)', '音符从上往下滚动', () -> d.downScroll, v -> { d.downScroll = v; savePsychPrefs(); });
    addBoolRow(page, '中置滚动条', '四轨向左偏移并显示中间滚动条', () -> d.middleScroll, v -> { d.middleScroll = v; savePsychPrefs(); });
    addBoolRow(page, '显示对手轨道', '显示对手一侧的箭头', () -> d.opponentStrums, v -> { d.opponentStrums = v; savePsychPrefs(); });
    addBoolRow(page, '显示 FPS', '在右上角显示帧率', () -> d.showFPS, v -> { d.showFPS = v; savePsychPrefs(); });
    addBoolRow(page, '闪屏', '允许闪烁 / 闪光效果', () -> d.flashing, v -> { d.flashing = v; savePsychPrefs(); });
    addBoolRow(page, '自动暂停', '切出游戏时自动暂停', () -> d.autoPause, v -> { d.autoPause = v; savePsychPrefs(); });
    addBoolRow(page, '抗锯齿', '开启图形抗锯齿', () -> d.antialiasing, v -> { d.antialiasing = v; savePsychPrefs(); });
    addBoolRow(page, '镜头缩放', '随节拍缩放镜头', () -> d.camZooms, v -> { d.camZooms = v; savePsychPrefs(); });
    addBoolRow(page, '隐藏 HUD', '隐藏血条与分数等界面', () -> d.hideHud, v -> { d.hideHud = v; savePsychPrefs(); });
    addBoolRow(page, '幽灵点击 (Ghost Tapping)', '空按不扣血', () -> d.ghostTapping, v -> { d.ghostTapping = v; savePsychPrefs(); });
    addBoolRow(page, '分数缩放动画', '命中时分数数字弹跳', () -> d.scoreZoom, v -> { d.scoreZoom = v; savePsychPrefs(); });
    addBoolRow(page, '禁用快速重置', '禁止按 R 直接重开', () -> d.noReset, v -> { d.noReset = v; savePsychPrefs(); });
    addBoolRow(page, '低质量模式', '降低画面质量提升帧率', () -> d.lowQuality, v -> { d.lowQuality = v; savePsychPrefs(); });
    addBoolRow(page, '着色器', '启用歌曲 / 舞台着色器', () -> d.shaders, v -> { d.shaders = v; savePsychPrefs(); });
    addBoolRow(page, '加载画面', '进歌前显示加载画面', () -> d.loadingScreen, v -> { d.loadingScreen = v; savePsychPrefs(); });
    addBoolRow(page, 'Discord 状态', 'Discord Rich Presence', () -> d.discordRPC, v -> { d.discordRPC = v; savePsychPrefs(); });

    addNumberRow(page, '判定偏移 (ms)', '正值让判定整体延后', -200, 200, 1, 0, () -> d.noteOffset * 1.0, v ->
    {
      d.noteOffset = Std.int(v);
      savePsychPrefs();
    });

    addPercentRow(page, '血条透明度', '', () -> Std.int(d.healthBarAlpha * 100), v ->
    {
      d.healthBarAlpha = v / 100;
      savePsychPrefs();
    });
    addPercentRow(page, '按键音音量', '', () -> Std.int(d.hitsoundVolume * 100), v ->
    {
      d.hitsoundVolume = v / 100;
      savePsychPrefs();
    });
    addPercentRow(page, '音符溅射透明度', '', () -> Std.int(d.splashAlpha * 100), v ->
    {
      d.splashAlpha = v / 100;
      savePsychPrefs();
    });

    final barOptions:Array<{label:String, value:Dynamic}> = [
      {label: '剩余时间', value: 'Time Left'},
      {label: '已用时间', value: 'Time Elapsed'},
      {label: '歌曲名称', value: 'Song Name'}
    ];
    var barIndex:Int = 0;
    for (i in 0...barOptions.length)
      if (barOptions[i].value == d.timeBarType) barIndex = i;
    addEnumRow(page, '时间条样式', '', barOptions, barIndex, v ->
    {
      d.timeBarType = Std.string(v);
      savePsychPrefs();
    });

    addNumberRow(page, '帧率上限', 'Psych 模式下的目标帧率', 30, 240, 10, 0, () -> d.framerate * 1.0, v ->
    {
      d.framerate = Std.int(v);
      savePsychPrefs();
    });
  }

  function buildCodenameSettingsPage(page:Component):Void
  {
    ensureCodenamePrefsLoaded();
    final o = codename.funkin.options.Options;
    addPageRow(makePageTitle('Codename Engine 设置'));
    addEngineNote(page, '对应 Codename Engine 原版设置，进入 Codename 源码模式时生效。');

    addBoolRow(page, '下滚 (Downscroll)', '音符从上往下滚动', () -> o.downscroll, v -> { o.downscroll = v; saveCodenamePrefs(); });
    addBoolRow(page, '幽灵点击 (Ghost Tapping)', '空按不扣血', () -> o.ghostTapping, v -> { o.ghostTapping = v; saveCodenamePrefs(); });
    addBoolRow(page, '节拍镜头缩放', '随节拍缩放镜头', () -> o.camZoomOnBeat, v -> { o.camZoomOnBeat = v; saveCodenamePrefs(); });
    addBoolRow(page, '菜单闪烁', '允许菜单闪烁效果', () -> o.flashingMenu, v -> { o.flashingMenu = v; saveCodenamePrefs(); });
    addBoolRow(page, '显示 FPS', '显示帧率计数器', () -> o.fpsCounter, v -> { o.fpsCounter = v; saveCodenamePrefs(); });
    addBoolRow(page, '自动暂停', '切出游戏时自动暂停', () -> o.autoPause, v -> { o.autoPause = v; saveCodenamePrefs(); });
    addBoolRow(page, '抗锯齿', '开启图形抗锯齿', () -> o.antialiasing, v -> { o.antialiasing = v; saveCodenamePrefs(); });
    addBoolRow(page, '彩色血条', '血条按角色染色', () -> o.colorHealthBar, v -> { o.colorHealthBar = v; saveCodenamePrefs(); });
    addBoolRow(page, '游戏内着色器', '启用在游戏内着色器', () -> o.gameplayShaders, v -> { o.gameplayShaders = v; saveCodenamePrefs(); });
    addBoolRow(page, '低内存模式', '释放更多缓存资源', () -> o.lowMemoryMode, v -> { o.lowMemoryMode = v; saveCodenamePrefs(); });
    addBoolRow(page, '音符溅射', '命中时显示溅射特效', () -> o.splashesEnabled, v -> { o.splashesEnabled = v; saveCodenamePrefs(); });
    addBoolRow(page, '跳过启动视频', '进入 Codename 时跳过开场视频', () -> o.skipTitleVideo, v -> { o.skipTitleVideo = v; saveCodenamePrefs(); });
    addBoolRow(page, '鼠标特效', '指针拖尾与点击特效', () -> o.mouseEffects, v -> { o.mouseEffects = v; saveCodenamePrefs(); });
    addBoolRow(page, '流式音乐', '音乐以流方式播放（省内存）', () -> o.streamedMusic, v -> { o.streamedMusic = v; saveCodenamePrefs(); });
    addBoolRow(page, '流式人声', '人声以流方式播放（省内存）', () -> o.streamedVocals, v -> { o.streamedVocals = v; saveCodenamePrefs(); });
    addBoolRow(page, '配置警告', '使用异常配置时弹出提示', () -> o.allowConfigWarning, v -> { o.allowConfigWarning = v; saveCodenamePrefs(); });

    addNumberRow(page, '歌曲偏移 (ms)', '正值让判定整体延后', -200, 200, 1, 0, () -> o.songOffset, v ->
    {
      o.songOffset = v;
      saveCodenamePrefs();
    });
    addPercentRow(page, '音乐音量', '', () -> Std.int(o.volumeMusic * 100), v ->
    {
      o.volumeMusic = v / 100;
      saveCodenamePrefs();
    });
    addPercentRow(page, '音效音量', '', () -> Std.int(o.volumeSFX * 100), v ->
    {
      o.volumeSFX = v / 100;
      saveCodenamePrefs();
    });

    final qualityOptions:Array<{label:String, value:Dynamic}> = [
      {label: '低（关闭抗锯齿/着色器）', value: 0},
      {label: '正常', value: 1}
    ];
    addEnumRow(page, '画质', '', qualityOptions, o.quality == 0 ? 0 : 1, v ->
    {
      o.quality = Std.int(v);
      saveCodenamePrefs();
    });

    final frameOptions:Array<{label:String, value:Dynamic}> = [];
    for (fps in [30, 60, 90, 120, 144, 240])
      frameOptions.push({label: '$fps FPS', value: fps});
    var frameIndex:Int = 1;
    for (i in 0...frameOptions.length)
      if (frameOptions[i].value == o.framerate) frameIndex = i;
    addEnumRow(page, '帧率上限', '', frameOptions, frameIndex, v ->
    {
      o.framerate = Std.int(v);
      saveCodenamePrefs();
    });

    #if TOUCH_CONTROLS
    addPageRow(makePageTitle('虚拟控件 (Novaflare)'));
    addPercentRow(page, '虚拟按键透明度', '', () -> Std.int(o.touchPadAlpha * 100), v ->
    {
      o.touchPadAlpha = v / 100;
      saveCodenamePrefs();
    });
    addBoolRow(page, '经典按键贴图', '使用旧版 virtualpad 贴图', () -> o.oldPadTexture, v ->
    {
      o.oldPadTexture = v;
      saveCodenamePrefs();
    });
    addPercentRow(page, '判定区透明度', '', () -> Std.int(o.hitboxAlpha * 100), v ->
    {
      o.hitboxAlpha = v / 100;
      saveCodenamePrefs();
    });
    addBoolRow(page, '判定区在顶部', '开启时旁路判定区移到上四分之一', () -> o.hitboxPos, v ->
    {
      o.hitboxPos = v;
      saveCodenamePrefs();
    });
    final hitboxTypeOptions:Array<{label:String, value:Dynamic}> = [
      {label: '渐变', value: 'gradient'},
      {label: '无渐变', value: 'noGradient'},
      {label: '旧版无渐变', value: 'noGradientOld'},
      {label: '隐藏', value: 'hidden'}
    ];
    var hitboxTypeIndex:Int = 0;
    for (i in 0...hitboxTypeOptions.length)
      if (hitboxTypeOptions[i].value == o.hitboxType) hitboxTypeIndex = i;
    addEnumRow(page, '判定区样式', '', hitboxTypeOptions, hitboxTypeIndex, v ->
    {
      o.hitboxType = Std.string(v);
      saveCodenamePrefs();
    });
    final extraOptions:Array<{label:String, value:Dynamic}> = [
      {label: '无', value: 'NONE'},
      {label: '单个', value: 'SINGLE'},
      {label: '两个', value: 'DOUBLE'}
    ];
    var extraIndex:Int = 0;
    for (i in 0...extraOptions.length)
      if (extraOptions[i].value == o.extraHints) extraIndex = i;
    addEnumRow(page, '额外按键', '', extraOptions, extraIndex, v ->
    {
      o.extraHints = Std.string(v);
      saveCodenamePrefs();
    });
    #end

    #if mobile
    addBoolRow(page, '自动息屏', '允许设备按系统策略休眠屏幕', () -> o.screenTimeOut, v ->
    {
      o.screenTimeOut = v;
      saveCodenamePrefs();
    });
    addBoolRow(page, '着色器自动转换', '自动为当前 GLES 转换桌面着色器', () -> o.autoShaderConversion, v ->
    {
      o.autoShaderConversion = v;
      saveCodenamePrefs();
    });
    #end
  }

  function buildHitboxPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_触屏按键_16441c')));

    var note:Label = new Label();
    note.percentWidth = 100;
    note.fontSize = 14;
    note.wordWrap = true;
    note.height = 40;
    note.text = L10n.t('options.ui_手机平板的按键样式与位置_51c355');
    applyFont(note);
    addPageRow(note);

    // ---- 方案 ----
    var schemes:Array<{label:String, value:Dynamic}> = [];
    for (scheme in [
      FunkinHitboxControlSchemes.FourLanes,
      FunkinHitboxControlSchemes.DoubleThumbTriangle,
      FunkinHitboxControlSchemes.DoubleThumbSquare,
      FunkinHitboxControlSchemes.DoubleThumbDPad,
      FunkinHitboxControlSchemes.Hitbox,
      FunkinHitboxControlSchemes.Custom,
      FunkinHitboxControlSchemes.Arrows
    ])
    {
      schemes.push({label: schemeLabel(scheme), value: scheme});
    }

    var currentIndex:Int = 0;
    for (i in 0...schemes.length)
    {
      if (schemes[i].value == Preferences.controlsScheme) currentIndex = i;
    }

    addEnumRow(page, L10n.t('options.ui_按键方案_21823e'), '', schemes, currentIndex, function(value:Dynamic)
    {
      Preferences.controlsScheme = Std.string(value);
      // 自定义方案多出一整块编辑入口，选完重画页面。
      // 必须延到下一帧：这里还在下拉框自己的 onChange 里，立刻销毁整页会把正在用的控件拆掉。
      FlxTimer.wait(0, () -> showPage('hitbox'));
    });

    // ---- 显示 / 透明度 ----
    addBoolRow(page, L10n.t('options.ui_显示按键_ecdb33'), L10n.t('options.ui_关掉后按键不画出来但触摸_3903d4'), () -> Preferences.hitboxVisible, value -> Preferences.hitboxVisible = value);

    addPercentRow(page, L10n.t('options.ui_透明度_34dac4'), '', () -> Std.int(Preferences.hitboxOpacity * 100), function(value:Int)
    {
      Preferences.hitboxOpacity = value / 100;
    });

    // ---- 自定义方案的编辑器入口已挪到主菜单（见 `MainMenuState`）----
    // 设置页这里只保留方案选择与整体参数；实际「加键 / 映射 / 拖动 / 大小」在主菜单的
    // 「虚拟按键」里改。以前这个浮层入口埋在设置页、还被 HaxeUI 切换的鼠标事件卡住打不开。
    final isCustomScheme:Bool = (Preferences.controlsScheme == FunkinHitboxControlSchemes.Custom);

    if (isCustomScheme)
    {
      var customNote:Label = new Label();
      customNote.percentWidth = 100;
      customNote.fontSize = 13;
      customNote.wordWrap = true;
      customNote.height = 74;
      customNote.text = L10n.t('options.ui_映射可以是左下上右跟着游_c72fe8')
        + L10n.t('options.ui_mod脚本里的keyPr_1de16c')
        + L10n.t('options.ui_全局会在游玩之外的所有界_b35fd8');
      applyFont(customNote);
      addPageRow(customNote);

      var resetCustomBtn:Button = makeFlatButton(L10n.t('options.ui_恢复默认自定义按键_7954b2'), true);
      resetCustomBtn.percentWidth = 100;
      resetCustomBtn.onClick = function(_:MouseEvent)
      {
        Preferences.resetCustomButtons();
        // 默认布局全是「仅游戏内」：全局浮层里如果挂着旧按键，这里要同步摘掉。
        funkin.mobile.ui.VirtualCustomButtons.refresh();
        showPage('hitbox');
      };
      addPageRow(resetCustomBtn);

      return;
    }

    // Hitbox 模式：四块贴边全屏判定区，整体缩放/位置/单键调整对它都无效（会把区域挪出屏幕），
    // 所以这里只留「显示按键 / 透明度」两个通用开关 + 一段说明，然后收尾。
    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Hitbox)
    {
      var hitboxNote:Label = new Label();
      hitboxNote.percentWidth = 100;
      hitboxNote.fontSize = 13;
      hitboxNote.wordWrap = true;
      hitboxNote.height = 84;
      hitboxNote.text = L10n.t('options.ui_经典Hitbox屏幕分成_ddc1a0')
        + L10n.t('options.ui_每块中央最多一个键帽只显_2f82d9')
        + L10n.t('options.ui_WASD等第二绑定不会显_06a074');
      applyFont(hitboxNote);
      addPageRow(hitboxNote);
      return;
    }

    // ---- 整体缩放 ----
    // 界面上是百分比，存档里存 0.5~2.0 的倍率。
    addNumberRow(page, L10n.t('options.ui_整体缩放_550a26'), L10n.t('options.ui_按键大小与间距一起缩放_8120ca'), 50, 200, 5, 0, () -> Preferences.hitboxScale * 100, function(value:Float)
    {
      Preferences.hitboxScale = value / 100;
    });

    // ---- 整体位置 ----
    addNumberRow(page, L10n.t('options.ui_水平位置_a3069a'), L10n.t('options.ui_正数向右_621501'), -400, 400, 5, 0, () -> Preferences.hitboxOffsetX, function(value:Float)
    {
      Preferences.hitboxOffsetX = value;
    });

    addNumberRow(page, L10n.t('options.ui_垂直位置_200ea5'), L10n.t('options.ui_正数向下_af4992'), -400, 400, 5, 0, () -> Preferences.hitboxOffsetY, function(value:Float)
    {
      Preferences.hitboxOffsetY = value;
    });

    // ---- 拖动摆放 ----
    var dragBtn:Button = new Button();
    dragBtn.text = L10n.t('options.ui_拖动摆放_05f029');
    applyFont(dragBtn);
    dragBtn.onClick = function(_:MouseEvent)
    {
      openHitboxEditor();
    };
    addPageRow(makeRow(L10n.t('options.ui_拖动摆放_03f9a1'), L10n.t('options.ui_直接拖动每个按键松手即保_fd84e4'), dragBtn));

    // ---- 每个键独立调整 ----
    addPageRow(makePageTitle(L10n.t('options.ui_单个按键_d88c6c')));

    for (index in 0...HITBOX_BUTTON_LABEL_KEYS.length)
    {
      addHitboxButtonRow(index);
    }

    // ---- 全局「确认 / 返回」虚拟按键 ----
    // 这两个键不属于音符判定区，而是任何界面都能用的导航键（合成 ENTER / ESC 键盘事件）。
    addPageRow(makePageTitle(L10n.t('options.ui_确认返回_cba9c1')));

    var navNote:Label = new Label();
    navNote.percentWidth = 100;
    navNote.fontSize = 13;
    navNote.wordWrap = true;
    navNote.height = 60;
    navNote.text = L10n.t('options.ui_屏幕上的确认返回两个圆键_5e5bc3')
      + L10n.t('options.ui_它们发的键跟着你在键位里_306eaf');
    applyFont(navNote);
    addPageRow(navNote);

    addBoolRow(page, L10n.t('options.ui_显示确认返回键_2e6ec6'), L10n.t('options.ui_关掉后这两个圆键不再出现_4833c0'), () -> Preferences.virtualNavVisible,
      function(value:Bool):Void
      {
        Preferences.virtualNavVisible = value;
        funkin.mobile.ui.VirtualNavBar.refresh();
      });

    addNumberRow(page, L10n.t('options.ui_确认返回大小_cd40e5'), L10n.t('options.ui_两个圆键的直径百分比_c43b0e'), 60, 200, 5, 0, () -> Preferences.virtualNavScale * 100,
      function(value:Float):Void
      {
        Preferences.virtualNavScale = value / 100;
        funkin.mobile.ui.VirtualNavBar.refresh();
      });

    addPercentRow(page, L10n.t('options.ui_确认返回透明度_8d6a5b'), L10n.t('options.ui_静止时的不透明度按下会自_c162c2'), () -> Std.int(Preferences.virtualNavOpacity * 100),
      function(value:Int):Void
      {
        Preferences.virtualNavOpacity = value / 100;
        funkin.mobile.ui.VirtualNavBar.refresh();
      });

    var navDragBtn:Button = new Button();
    navDragBtn.text = L10n.t('options.ui_拖动摆放_05f029');
    applyFont(navDragBtn);
    navDragBtn.onClick = function(_:MouseEvent)
    {
      openVirtualNavEditor();
    };
    addPageRow(makeRow(L10n.t('options.ui_确认返回位置_461184'), L10n.t('options.ui_直接把两个圆键拖到顺手的_af2321'), navDragBtn));

    var navResetBtn:Button = makeFlatButton(L10n.t('options.ui_重置确认返回键_de8046'), true);
    navResetBtn.percentWidth = 100;
    navResetBtn.onClick = function(_:MouseEvent)
    {
      Preferences.resetVirtualNav();
      funkin.mobile.ui.VirtualNavBar.refresh();
      showPage('hitbox');
    };
    addPageRow(navResetBtn);

    // ---- 重置 ----
    var resetBtn:Button = makeFlatButton(L10n.t('options.ui_重置触屏按键_453974'), true);
    resetBtn.percentWidth = 100;
    resetBtn.onClick = function(_:MouseEvent)
    {
      Preferences.resetHitboxCustomisation();
      showPage('hitbox');
    };
    addPageRow(resetBtn);

    if (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows)
    {
      var arrowsNote:Label = new Label();
      arrowsNote.percentWidth = 100;
      arrowsNote.fontSize = 13;
      arrowsNote.wordWrap = true;
      arrowsNote.height = 36;
      arrowsNote.text = L10n.t('options.ui_箭头方案的按键跟随判定线_7a6bda');
      applyFont(arrowsNote);
      addPageRow(arrowsNote);
    }
  }

  /**
   * 打开「确认 / 返回」按键的拖动摆放界面。
   *
   * 和 `openHitboxEditor` 一样要把 HaxeUI 根组件藏起来（它是 State 里的一个 sprite，
   * 留着会盖在浮层上面把触摸吃掉），并且**临时关掉全局按键的输入** —— 否则拖「返回」的时候
   * 会顺手发出 ESC，浮层当场就关了。
   */
  function openVirtualNavEditor():Void
  {
    root.hidden = true;

    final globalBar:Null<funkin.mobile.ui.VirtualNavBar> = funkin.mobile.ui.VirtualNavBar.currentBar();
    if (globalBar != null) globalBar.inputEnabled = false;

    var editor:funkin.ui.options.VirtualNavLayoutSubState = new funkin.ui.options.VirtualNavLayoutSubState();
    editor.onClosed = function()
    {
      if (globalBar != null) globalBar.inputEnabled = true;
      root.hidden = false;
      showPage('hitbox');
    };
    openSubState(editor);
  }

  /**
   * 打开拖动编辑器。
   *
   * 编辑期间把 HaxeUI 根组件藏起来：haxeui-flixel 的 `root` 就是 State 里的一个 sprite，
   * 留着它会盖在浮层底下参与命中，点哪都先被它吃掉。
   */
  function openHitboxEditor():Void
  {
    root.hidden = true;

    var editor:funkin.ui.options.HitboxLayoutEditor = new funkin.ui.options.HitboxLayoutEditor();
    editor.onClosed = function()
    {
      root.hidden = false;
      showPage('hitbox');
    };
    openSubState(editor);
  }

  /**
   * 打开「自定义」按键的编辑界面（{@link funkin.ui.options.CustomControlsSubState}）。
   *
   * 要改位置/大小/映射的键可能有十几个，所以占满整屏，但它**是浮层不是 State**：
   * 从 HaxeUI 页面 `switchState()` 到一个纯 flixel State 时，两侧对鼠标/触摸的判定会打架
   * （HaxeUI 在切换时还会补一次 MOUSE_UP/MOUSE_MOVE），表现就是「点了没反应」「闪一下就回到
   * 设置页」。浮层没有状态切换，`close()` 直接回来。
   *
   * 打开期间把 HaxeUI 根组件藏起来：`root` 就是 State 里的一个 sprite，留着它会盖在浮层
   * 底下参与命中，点哪都先被它吃掉。
   */
  function openCustomHitboxEditor():Void
  {
    root.hidden = true;

    var editor:funkin.ui.options.CustomControlsSubState = new funkin.ui.options.CustomControlsSubState();
    editor.onClosed = function()
    {
      root.hidden = false;
      showPage('hitbox');
    };
    openSubState(editor);
  }

  /**
   * 一个按键的 X / Y 偏移与大小，三个滑块挤在同一行（4 个键共 4 行）。
   */
  function addHitboxButtonRow(index:Int):Void
  {
    var sliders:HBox = new HBox();
    sliders.percentWidth = 100;
    sliders.horizontalSpacing = 6;
    applyFont(sliders);

    var offset:Array<Float> = Preferences.getHitboxButtonOffset(index);

    sliders.addComponent(hitboxSlider('X', -200, 200, offset[0], function(value:Float)
    {
      var current:Array<Float> = Preferences.getHitboxButtonOffset(index);
      Preferences.setHitboxButtonOffset(index, value, current[1]);
    }));

    sliders.addComponent(hitboxSlider('Y', -200, 200, offset[1], function(value:Float)
    {
      var current:Array<Float> = Preferences.getHitboxButtonOffset(index);
      Preferences.setHitboxButtonOffset(index, current[0], value);
    }));

    sliders.addComponent(hitboxSlider(L10n.t('options.ui_大小_58f966'), 50, 200, Preferences.getHitboxButtonScale(index) * 100, function(value:Float)
    {
      Preferences.setHitboxButtonScale(index, value / 100);
    }));

    addPageRow(makeRow(L10n.t(HITBOX_BUTTON_LABEL_KEYS[index]), '', sliders));
  }

  /**
   * 带短标签的滑块（形如 `X 20 ──●──`），给上面那一行三滑块用。
   */
  function hitboxSlider(tag:String, min:Float, max:Float, initial:Float, onChange:Float->Void):Component
  {
    var box:HBox = new HBox();
    box.percentWidth = 33;
    box.horizontalSpacing = 2;
    applyFont(box);

    var tagLabel:Label = new Label();
    tagLabel.width = 32;
    tagLabel.fontSize = 13;
    tagLabel.color = UI_TEXT_DIM;
    tagLabel.text = tag;
    tagLabel.verticalAlign = 'center';
    applyFont(tagLabel);
    box.addComponent(tagLabel);

    var valueLabel:Label = new Label();
    valueLabel.width = 36;
    valueLabel.fontSize = 13;
    valueLabel.color = UI_TEXT_BODY;
    valueLabel.text = '${Std.int(initial)}';
    valueLabel.verticalAlign = 'center';
    applyFont(valueLabel);
    box.addComponent(valueLabel);

    var slider:Slider = new HorizontalSlider();
    slider.percentWidth = 100;
    slider.min = min;
    slider.max = max;
    slider.step = 1;
    slider.pos = initial;
    slider.height = 24;
    slider.verticalAlign = 'center';
    applyFont(slider);
    styleFlatSlider(slider);
    slider.onChange = function(_:UIEvent)
    {
      var value:Float = Math.round(slider.pos);
      valueLabel.text = '${Std.int(value)}';
      onChange(value);
    };
    box.addComponent(slider);

    return box;
  }

  function schemeLabel(scheme:String):String
  {
    // 用 if 链而不是 switch：Haxe 只允许 inline / 只读字段作为 match 模式，
    // `FunkinHitboxControlSchemes` 的常量属于普通静态字段，写成 case 会报
    // "Only inline or read-only fields can be used as a pattern"。
    if (scheme == FunkinHitboxControlSchemes.FourLanes) return L10n.t('options.ui_四轨道_f5cdce');
    if (scheme == FunkinHitboxControlSchemes.DoubleThumbTriangle) return L10n.t('options.ui_双拇指三角_b654d1');
    if (scheme == FunkinHitboxControlSchemes.DoubleThumbSquare) return L10n.t('options.ui_双拇指方块_974839');
    if (scheme == FunkinHitboxControlSchemes.DoubleThumbDPad) return L10n.t('options.ui_双拇指十字键_e8565a');
    if (scheme == FunkinHitboxControlSchemes.Hitbox) return L10n.t('options.ui_Hitbox键盘按键_7ca367');
    if (scheme == FunkinHitboxControlSchemes.Custom) return L10n.t('options.ui_自定义_f1d4ff');
    return L10n.t('options.ui_箭头跟随判定线_5a99cd');
  }

#end

  // ========================================================================
  // Mod 管理页
  // ========================================================================
  // dirName -> 是否启用（页面构建时初始化，复选框实时更新）。
  var modSelection:Map<String, Bool> = [];

  function buildModsPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_Mod管理_575492')));

    var hint:Label = new Label();
    hint.percentWidth = 100;
    hint.fontSize = 14;
    hint.text = L10n.t('options.ui_勾选要启用的Mod点击保_865ce2');
    applyFont(hint);
    addPageRow(hint);

    // 初始化选择状态：玩家从未配置过（存档无列表）时按默认行为显示为"全部启用"。
    // 列表来自 `ModRegistry`，与 Psych 侧读的是同一份扫描结果，所以第一次安装、还没生成
    // `_polymod_meta.json` 的 Psych mod 也能在这里出现并开关。
    ModRegistry.refresh();
    var mods:Array<ModInfo> = ModRegistry.all();

    for (mod in mods)
    {
      modSelection[mod.dirName] = ModRegistry.isEnabled(mod.dirName);
    }

    // 每个 Mod 一行：标题 + 开关（作者放描述位）。
    for (mod in mods)
    {
      var dirName:String = mod.dirName;
      var authorText:String = (mod.author != null && mod.author.length > 0) ? L10n.t('options.ui_作者modauthor_a1755c', [mod.author]) : '';
      // 格式角标：MicroMod 是「一个模组只做一件事」的轻量格式，和 Psych 一样在模组列表里标出来，
      // 否则玩家看到一堆同名作者的条目分不清哪种是哪种。
      if (mod.format == ModFormat.Psych) authorText = (authorText.length > 0 ? authorText + '    ' : '') + 'PSYCH';
      else if (mod.format == ModFormat.MicroMod) authorText = (authorText.length > 0 ? authorText + '    ' : '') + 'MICROMOD';

      var toggle:FlatSwitch = new FlatSwitch(modSelection[dirName] == true);
      toggle.onToggled = function()
      {
        modSelection[dirName] = toggle.selected;
      };

      addPageRow(makeRow(mod.title, authorText, toggle));
    }

    if (mods.length == 0)
    {
      var emptyLabel:Label = new Label();
      emptyLabel.percentWidth = 100;
      emptyLabel.fontSize = 16;
      emptyLabel.text = L10n.t('options.ui_mods文件夹里没有检测_48a516');
      applyFont(emptyLabel);
      addPageRow(emptyLabel);
      return;
    }

    // ---- 操作按钮 ----
    var actions:HBox = new HBox();
    actions.percentWidth = 100;
    actions.horizontalSpacing = 10;
    actions.paddingTop = 6;
    applyFont(actions);

    var enableAllBtn:Button = makeFlatButton(L10n.t('options.ui_全部启用_f9e60a'), false);
    enableAllBtn.percentWidth = 30;
    enableAllBtn.onClick = function(_:MouseEvent)
    {
      for (dir in modSelection.keys())
      {
        modSelection[dir] = true;
      }
      showPage('mods'); // 重建页面刷新开关
    };
    actions.addComponent(enableAllBtn);

    var disableAllBtn:Button = makeFlatButton(L10n.t('options.ui_全部禁用_ed3af9'), false);
    disableAllBtn.percentWidth = 30;
    disableAllBtn.onClick = function(_:MouseEvent)
    {
      for (dir in modSelection.keys())
      {
        modSelection[dir] = false;
      }
      showPage('mods');
    };
    actions.addComponent(disableAllBtn);

    var applyBtn:Button = makeFlatButton(L10n.t('options.ui_保存并重启游戏_26ac1c'), true);
    applyBtn.percentWidth = 35;
    applyBtn.onClick = function(_:MouseEvent)
    {
      applyModSelection(mods);
    };
    actions.addComponent(applyBtn);

    addPageRow(actions);
  }

  /**
   * 构建"Mod 设置"页面：列出所有已启用 Mod 在 `data/settings.json` 里声明的设置项。
   *
   * 读写 Psych 原版同款存档路径 `FlxG.save.data.modSettings`（按 mod 文件夹分组），
   * 与 `getModSetting` / `setModSetting`（PsychLuaApi）及 hscript 侧（PsychHScript）打通：
   * 已保存值优先，未保存回退 settings.json 声明的默认 `value`。
   */
  function buildModSettingsPage(page:Component):Void
  {
    addPageRow(makePageTitle(L10n.t('options.ui_Mod设置_5888d9')));

    var hint:Label = new Label();
    hint.percentWidth = 100;
    hint.fontSize = 14;
    hint.text = L10n.t('options.ui_这里显示各Mod在dat_ff93d1');
    applyFont(hint);
    addPageRow(hint);

    // 设置项是 Psych 特性(`data/settings.json`)，所以只列 Psych 格式的 mod；
    // 列表与开关状态都来自 `ModRegistry`，和 Psych 运行时读到的是同一份判定。
    // MicroMod 也放进来：`getModSetting` 读的就是 `mods/<目录>/data/settings.json`，与格式无关，
    // 所以一个自带 settings.json 的 MicroMod 在 Lua 里能拿到默认值，这里也该能改。
    ModRegistry.refresh();
    var mods:Array<ModInfo> = ModRegistry.all();
    if (mods.length == 0)
    {
      var emptyLabel:Label = new Label();
      emptyLabel.percentWidth = 100;
      emptyLabel.fontSize = 16;
      emptyLabel.text = L10n.t('options.ui_mods文件夹里没有检测_48a516');
      applyFont(emptyLabel);
      addPageRow(emptyLabel);
      return;
    }

    var any:Bool = false;
    for (mod in mods)
    {
      if (mod.format != ModFormat.Psych && mod.format != ModFormat.MicroMod) continue;
      if (!ModRegistry.isEnabled(mod.dirName)) continue;

      var entries:Null<Array<Dynamic>> = readModSettingsFile(mod.dirName);
      if (entries == null) continue;

      any = true;

      var section:Label = new Label();
      section.percentWidth = 100;
      section.fontSize = 20;
      section.customStyle.fontBold = true;
      section.text = mod.title;
      applyFont(section);
      addPageRow(section);

      for (entry in entries)
      {
        if (entry == null) continue;

        var tag:Dynamic = Reflect.field(entry, 'save');
        if (tag == null || Std.string(tag).length == 0) continue;
        var saveTag:String = Std.string(tag);

        var name:Dynamic = Reflect.field(entry, 'name');
        var desc:Dynamic = Reflect.field(entry, 'description');
        var type:Dynamic = Reflect.field(entry, 'type');
        var typeName:String = type == null ? '' : Std.string(type);
        var defValue:Dynamic = Reflect.field(entry, 'value');

        var rowLabel:String = (name != null && Std.string(name).length > 0) ? Std.string(name) : saveTag;
        var rowDesc:String = (desc != null && Std.string(desc).length > 0) ? Std.string(desc) : '';

        var saved:Dynamic = savedModSettingValue(mod.dirName, saveTag);
        var current:Dynamic = saved != null ? saved : defValue;

        if (typeName == 'bool')
        {
          addPageRow(makeRow(rowLabel, rowDesc, makeBoolSetting(mod.dirName, saveTag, current == true)));
        }
        else if (typeName == 'keybind' || typeName == 'key')
        {
          // 键位类设置依赖原生按键绑定流程，这里只读展示，不提供编辑。
          var note:Label = new Label();
          note.percentWidth = 100;
          note.fontSize = 13;
          note.text = L10n.t('options.ui_rowLabel键位设置_92abeb', [rowLabel]);
          applyFont(note);
          addPageRow(note);
        }
        else
        {
          addPageRow(makeRow(rowLabel, rowDesc, makeTextSetting(mod.dirName, saveTag, typeName, current)));
        }
      }
    }

    if (!any)
    {
      var emptyLabel:Label = new Label();
      emptyLabel.percentWidth = 100;
      emptyLabel.fontSize = 16;
      emptyLabel.text = L10n.t('options.ui_已启用的Mod里没有声明_e36430');
      applyFont(emptyLabel);
      addPageRow(emptyLabel);
    }
  }

  /**
   * 读取某 Mod 的 `data/settings.json`，返回设置项数组；文件缺失或解析失败返回 null。
   */
  function readModSettingsFile(dirName:String):Null<Array<Dynamic>>
  {
    #if sys
    var path:Null<String> = funkin.modding.psych.PsychMods.mods('$dirName/data/settings.json');
    if (path == null || !sys.FileSystem.exists(path)) return null;
    try
    {
      var parsed:Dynamic = funkin.modding.PsychJson.parse(sys.io.File.getContent(path));
      var list:Array<Dynamic> = cast parsed;
      return list == null ? null : list;
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * 读取存档里的 mod 设置值（`FlxG.save.data.modSettings[folder][saveTag]`），无则 null。
   */
  function savedModSettingValue(folder:String, saveTag:String):Null<Dynamic>
  {
    var modSettings:Dynamic = Reflect.field(FlxG.save.data, 'modSettings');
    if (modSettings == null || !Std.isOfType(modSettings, haxe.Constraints.IMap)) return null;
    var map:Map<String, Map<String, Dynamic>> = cast modSettings;
    var perMod:Null<Map<String, Dynamic>> = map.get(folder);
    return perMod == null ? null : perMod.get(saveTag);
  }

  /**
   * 把值写入存档 `FlxG.save.data.modSettings[folder][saveTag]` 并落盘。
   */
  function saveModSettingValue(folder:String, saveTag:String, value:Dynamic):Void
  {
    var modSettings:Dynamic = Reflect.field(FlxG.save.data, 'modSettings');
    var map:Map<String, Map<String, Dynamic>>;
    if (modSettings != null && Std.isOfType(modSettings, haxe.Constraints.IMap))
    {
      map = cast modSettings;
    }
    else
    {
      map = new Map<String, Map<String, Dynamic>>();
      Reflect.setField(FlxG.save.data, 'modSettings', map);
    }

    var perMod:Null<Map<String, Dynamic>> = map.get(folder);
    if (perMod == null)
    {
      perMod = new Map<String, Dynamic>();
      map.set(folder, perMod);
    }
    perMod.set(saveTag, value);
    FlxG.save.flush();
  }

  /**
   * 布尔设置：切换后立即写入存档。
   */
  function makeBoolSetting(folder:String, saveTag:String, initial:Bool):FlatSwitch
  {
    var toggle:FlatSwitch = new FlatSwitch(initial, mobileLayout ? 2.5 : 1);
    toggle.onToggled = function()
    {
      saveModSettingValue(folder, saveTag, toggle.selected);
    };
    return toggle;
  }

  /**
   * 文本/数字等设置：flixel 后端的 HaxeUI 没有可用的文本输入组件（TextInput 不是
   * Component，无法参与布局），这里只读展示当前值；bool 类型走上方复选框可编辑。
   */
  function makeTextSetting(folder:String, saveTag:String, typeName:String, current:Dynamic):Label
  {
    var label:Label = new Label();
    label.text = (current == null ? L10n.t('options.ui_未设置_19e218') : Std.string(current)) + L10n.t('options.ui_只读_543be2');
    label.fontSize = mobileLayout ? 34 : 14;
    applyFont(label);
    return label;
  }

  /**
   * 应用当前的 mod 勾选并存档（按扫描顺序写入，顺序即加载顺序），然后重启游戏。
   */
  function applyModSelection(mods:Array<ModInfo>):Void
  {
    var dirs:Array<String> = [];
    for (mod in mods)
    {
      if (modSelection[mod.dirName] == true) dirs.push(mod.dirName);
    }
    Save.instance.setEnabledModDirs(dirs); // 空列表自动存为"全部禁用"哨兵
    Save.instance.flush();
    // 同步写回 `mods/modsList.txt`（Psych 格式），让 mods 文件夹可双向交换。
    ModRegistry.writeModsList();
    restartGame();
  }

  /**
   * 重启整个游戏进程 —— Mod 只在启动时（FunkinPreloader）加载，
   * FlxG.resetGame() 不会重跑 preloader，必须拉起新进程。
   */
  function restartGame():Void
  {
    #if sys
    // Sys.command 会阻塞等待子进程退出，经 cmd start 分离启动后立即退出本进程。
    Sys.command('cmd', ['/c', 'start', '', Sys.programPath()]);
    #end
    System.exit(0);
  }

  function confirmAndClearData():Void
  {
    showConfirm(L10n.t('options.ui_这将删除你的所有游玩数据_04cecf'), L10n.t('options.ui_清除_4403fc'), function():Void
    {
      Save.clearData();
      switchOutTo(() -> new funkin.InitState());
    });
  }

  // ---- 确认对话框 ----
  var confirmOverlay:Null<Box> = null;

  function showConfirm(text:String, confirmText:String, onConfirm:Void->Void, ?onCancel:Void->Void):Void
  {
    closeConfirm();

    var overlay:Box = new Box();
    overlay.percentWidth = 100;
    overlay.percentHeight = 100;
    overlay.styleString = 'background-color: rgba(0, 0, 0, 0.75); horizontal-alignment: center; vertical-alignment: center;';
    applyFont(overlay);

    var dialog:Box = new Box();
    dialog.width = mobileLayout ? Math.round(FlxG.width * 0.84) : 760;
    dialog.padding = mobileLayout ? 40 : 24;
    dialog.styleString = 'background-color: #1b1b1f; horizontal-alignment: center;';
    if (mobileLayout) dialog.customStyle.borderRadius = 28;
    applyFont(dialog);
    overlay.addComponent(dialog);

    var textLabel:Label = new Label();
    textLabel.text = text;
    textLabel.percentWidth = 100;
    textLabel.fontSize = mobileLayout ? 44 : 22;
    applyFont(textLabel);
    dialog.addComponent(textLabel);

    var buttons:HBox = new HBox();
    buttons.percentWidth = 100;
    buttons.paddingTop = mobileLayout ? 36 : 16;
    buttons.horizontalSpacing = mobileLayout ? 24 : 0;
    applyFont(buttons);
    dialog.addComponent(buttons);

    var yesBtn:Button = new Button();
    yesBtn.text = confirmText;
    yesBtn.width = mobileLayout ? 340 : 200;
    yesBtn.height = mobileLayout ? 104 : 32;
    yesBtn.fontSize = mobileLayout ? 40 : 16;
    yesBtn.horizontalAlign = 'center';
    yesBtn.verticalAlign = 'center';
    applyFont(yesBtn);
    var closedWithAction:Bool = false;
    yesBtn.onClick = function(_:MouseEvent)
    {
      if (closedWithAction) return;
      closedWithAction = true;
      closeConfirm();
      onConfirm();
    };
    attachPressFx(yesBtn);
    buttons.addComponent(yesBtn);

    var noBtn:Button = new Button();
    noBtn.text = L10n.t('options.ui_取消_625fb2');
    noBtn.width = mobileLayout ? 340 : 200;
    noBtn.height = mobileLayout ? 104 : 32;
    noBtn.fontSize = mobileLayout ? 40 : 16;
    noBtn.horizontalAlign = 'center';
    noBtn.verticalAlign = 'center';
    applyFont(noBtn);
    noBtn.onClick = function(_:MouseEvent)
    {
      if (closedWithAction) return;
      closedWithAction = true;
      closeConfirm();
      if (onCancel != null) onCancel();
    };
    attachPressFx(noBtn);
    buttons.addComponent(noBtn);

    confirmOverlay = overlay;
    root.addComponent(overlay);

    // 确认框入场：面板与遮罩轻淡入（只动 alpha，不触发 HaxeUI 重排）。
    overlay.alpha = 0.0;
    dialog.alpha = 0.0;
    FlxTween.num(0.0, 1.0, 0.2, {ease: FlxEase.cubeOut}, function(t:Float)
    {
      if (confirmOverlay != overlay || !isComponentAlive(overlay)) return;
      overlay.alpha = t;
      dialog.alpha = Math.min(1.0, t * 1.15);
    });
  }

  function closeConfirm():Void
  {
    if (confirmOverlay != null)
    {
      // 确认框里的「确定/取消」挂了按压/回弹动效（`buttonFxTweens`）：壳一移除，按钮会被
      // HaxeUI 一起销毁。先清掉这些动效，别让表里留指向已销毁组件的项。
      cancelRowFadeTweens();
      root.removeComponent(confirmOverlay);
      confirmOverlay = null;
    }
  }

  // ========================================================================
  // 字体与按键捕获
  // ========================================================================
  // HaxeUI 文本统一使用全局 UI 字体（Atlas.ttf，见 Paths.UI_FONT_*）。
  // fontName 传【资产路径】：HaxeUI 的 AssetsImpl#getFontInternal 见路径就 Assets.getFont()
  // 并取出真实族名（MiSans），一次走通；传族名则要求别处先注册过，时序一错就静默回退到
  // 零 CJK 的默认字体，中文全变方块。详见 Paths.uiFontFamily()。
  public static inline final UI_FONT_ASSET:String = Paths.UI_FONT_PATH;

  function applyFont(component:Component):Void
  {
    // customStyle 是内联样式，优先级最高；组件首次 validate 前赋值即可生效。
    component.customStyle.fontName = UI_FONT_ASSET;

    // 所有按钮统一走扁平样式：主题按钮自带渐变、描边和阴影，是设置页里最"立体"的一类控件。
    if (Std.isOfType(component, Button)) flattenButton(cast component);
  }

  /**
   * 去掉按钮的渐变与描边。只在调用方没有指定底色时补一个中性灰，
   * 这样强调色按钮（`makeFlatButton(..., true)`）保留自己的颜色与白字。
   */
  function flattenButton(button:Button):Void
  {
    var hasFill:Bool = (button.customStyle.backgroundColor != null);

    if (!hasFill)
    {
      button.customStyle.backgroundColor = UI_RAISED;
      button.color = UI_TEXT_BODY;
    }

    // 主题用 `background: A B vertical` 声明渐变，只改起始色会从新色渐变回主题色。
    button.customStyle.backgroundColorEnd = button.customStyle.backgroundColor;
    button.customStyle.borderSize = 0;
    button.customStyle.borderRadius = 8;
  }

  /**
   * 侧栏与页面各是一个 `FlatScroll`。滚轮按「鼠标所在的那一块」分派；没有滚轮时
   * 交给列表自己判断按住拖动。两者都每帧重排一次（内部有变化检测，不会重复计算）。
   */
  function updateScrollInput():Void
  {
    if (sidebarScroll != null) sidebarScroll.refresh();
    if (pageScroll != null) pageScroll.refresh();

    var wheel:Int = FlxG.mouse.wheel;

    // 指针统一走 `PointerUtil`：手机上 `FlxG.mouse` 可能收不到触摸（平台不一定做鼠标模拟），
    // 直接读它就是「手指按住列表拖不动」。
    final pointerX:Float = funkin.util.PointerUtil.x();
    final pointerY:Float = funkin.util.PointerUtil.y();

    if (wheel != 0)
    {
      if (sidebarScroll != null && sidebarScroll.hovering(pointerX, pointerY))
      {
        sidebarScroll.scrollBy(-wheel * 2);
      }
      else if (pageScroll != null && pageScroll.hovering(pointerX, pointerY))
      {
        pageScroll.scrollBy(-wheel * 3);
      }
      return;
    }

    if (sidebarScroll != null) sidebarScroll.handleInput(pointerX, pointerY, 0);
    if (pageScroll != null) pageScroll.handleInput(pointerX, pointerY, 0);
  }

  // ---- 背景视差 / 滑动选中框（仿 source-nf）----

  /** menuBG 按 1.05 倍等比铺满（给指针视差留余量），与 source-nf `MoveSprite.updateSize` 一致。 */
  function layoutOptionsBackground():Void
  {
    if (optionsBG == null) return;
    // 旧版本用纯色 makeGraphic 兜底过，没有 frameWidth；这种背景不需要视差排布。
    if (optionsBG.graphic == null) return;
    final frameW:Float = optionsBG.frameWidth;
    final frameH:Float = optionsBG.frameHeight;
    if (!(frameW > 0) || !(frameH > 0)) return;

    final coverScale:Float = Math.max((FlxG.width * 1.05) / frameW, (FlxG.height * 1.05) / frameH);
    optionsBG.setGraphicSize(Std.int(frameW * coverScale), Std.int(frameH * coverScale));
    optionsBG.updateHitbox();
    optionsBGWidth = optionsBG.width;
    optionsBGHeight = optionsBG.height;
    optionsBG.x = (FlxG.width - optionsBGWidth) * 0.5;
    optionsBG.y = (FlxG.height - optionsBGHeight) * 0.5;
  }

  function updateOptionsBackground(elapsed:Float):Void
  {
    if (optionsBG == null || !(optionsBGWidth > 0) || !(optionsBGHeight > 0)) return;

    final pointerX:Float = funkin.util.PointerUtil.x();
    final pointerY:Float = funkin.util.PointerUtil.y();
    final centerX:Float = FlxG.width * 0.5;
    final centerY:Float = FlxG.height * 0.5;
    final rangeX:Float = Math.max(0, (optionsBGWidth - FlxG.width) * 0.5);
    final rangeY:Float = Math.max(0, (optionsBGHeight - FlxG.height) * 0.5);
    final targetX:Float = FlxMath.bound((pointerX - centerX) / centerX, -0.99, 0.99) * rangeX;
    final targetY:Float = FlxMath.bound((pointerY - centerY) / centerY, -0.99, 0.99) * rangeY;

    // 与 source-nf `MoveSprite` 同一套指数缓动：非线性、和帧率无关。
    final factor:Float = Math.exp(-Math.max(0, elapsed) * 15.0);
    if (Math.abs(optionsBGOffsetX - targetX) > 0.25) optionsBGOffsetX = FlxMath.lerp(targetX, optionsBGOffsetX, factor);
    else optionsBGOffsetX = targetX;
    if (Math.abs(optionsBGOffsetY - targetY) > 0.25) optionsBGOffsetY = FlxMath.lerp(targetY, optionsBGOffsetY, factor);
    else optionsBGOffsetY = targetY;

    optionsBG.x = (FlxG.width - optionsBGWidth) * 0.5 + optionsBGOffsetX;
    optionsBG.y = (FlxG.height - optionsBGHeight) * 0.5 + optionsBGOffsetY;
  }

  function hideSelectionVisuals():Void
  {
    if (navSelectionBg != null) navSelectionBg.visible = false;
    if (navSelectionBar != null) navSelectionBar.visible = false;
    if (rowSelectionFrame != null) rowSelectionFrame.visible = false;
  }

  /** 组件自身和所有祖先都可见才算在屏幕上（FlatScroll 用 visible 裁掉视口外的行）。 */
  function isComponentShown(component:Component):Bool
  {
    var cur:Null<Component> = component;
    var guard:Int = 0;
    while (cur != null && guard < 32)
    {
      if (!cur.visible || cur.hidden) return false;
      cur = cur.parentComponent;
      guard++;
    }
    return cur == null;
  }

  /** 侧栏选中底 + 蓝色竖条：从旧分类非线性滑到新分类，随侧栏滚动 / 拖拽一起跟住。 */
  function updateSidebarSelection(elapsed:Float):Void
  {
    if (mobileLayout || navSelectionBg == null) return;
    if (legacyModOptionsActive || confirmOverlay != null || root == null || root.hidden)
    {
      navSelectionBg.visible = false;
      if (navSelectionBar != null) navSelectionBar.visible = false;
      return;
    }

    final item:Null<FlatNavItem> = selectedSidebarItem;
    if (item == null || !isComponentShown(item) || item.width < 2 || item.height < 2 || sidebarScroll == null || !sidebarScroll.visible)
    {
      navSelectionBg.visible = false;
      if (navSelectionBar != null) navSelectionBar.visible = false;
      navSelectionInited = false;
      return;
    }

    final targetX:Float = item.screenLeft;
    final targetY:Float = item.screenTop;
    final w:Int = Std.int(Math.ceil(item.width));
    final h:Int = Std.int(Math.ceil(item.height));
    if (navSelectionW != w || navSelectionH != h)
    {
      navSelectionW = w;
      navSelectionH = h;
      // 直接在目标尺寸上画圆角矩形：旧实现把 32×32 贴图 setGraphicSize 后还把 origin 清成 0，
      // updateHitbox 留下的负 offset 会让选中框整体偏移，圆角也被横向拉扁。
      navSelectionBg.makeGraphic(w, h, FlxColor.TRANSPARENT);
      FlxSpriteUtil.drawRoundRect(navSelectionBg, 0, 0, w, h, 8, 8, 0x1EFEFEFE);
      navSelectionBg.origin.set(0, 0);
      navSelectionBg.offset.set(0, 0);
    }

    if (!navSelectionInited)
    {
      navSelectionX = targetX;
      navSelectionY = targetY;
      navSelectionInited = true;
    }
    else
    {
      final k:Float = 1 - Math.exp(-Math.max(0, elapsed) * 16.0);
      navSelectionX += (targetX - navSelectionX) * k;
      navSelectionY += (targetY - navSelectionY) * k;
    }

    navSelectionBg.x = Math.round(navSelectionX);
    navSelectionBg.y = Math.round(navSelectionY);
    navSelectionBg.visible = true;

    // 蓝色竖条和选中底共用 `navSelectionX/Y`，所以切项时一起做同一段非线性滑动，
    // 不会出现「底滑过去了、竖条还留在旧项」的割裂感。
    if (navSelectionBar != null)
    {
      final barW:Int = 4;
      final barH:Int = Math.round(item.height * 0.55);
      if (Math.round(navSelectionBar.width) != barW || Math.round(navSelectionBar.height) != barH)
      {
        navSelectionBar.makeGraphic(barW, barH, FlxColor.TRANSPARENT);
        FlxSpriteUtil.drawRoundRect(navSelectionBar, 0, 0, barW, barH, barW, barW, 0xFF000000 | FlatUI.ACCENT);
        navSelectionBar.origin.set(0, 0);
        navSelectionBar.offset.set(0, 0);
      }
      // 与 FlatNavItem 内部的 marker 完全对齐：paddingLeft = 16，垂直居中。
      navSelectionBar.x = Math.round(navSelectionX + 16);
      navSelectionBar.y = Math.round(navSelectionY + (h - barH) * 0.5);
      navSelectionBar.visible = true;
    }
  }

  function rowUnderPointer(pointerX:Float, pointerY:Float):Null<Component>
  {
    if (pageScroll == null || !pageScroll.hovering(pointerX, pointerY)) return null;

    var hit:Null<Component> = null;
    var hitArea:Float = 0;
    for (row in selectableRows)
    {
      if (row == null || !isComponentShown(row)) continue;
      final w:Float = row.width;
      final h:Float = row.height;
      if (!(w > 0) || !(h > 0)) continue;
      final left:Float = row.screenLeft;
      final top:Float = row.screenTop;
      if (pointerX < left || pointerX > left + w || pointerY < top || pointerY > top + h) continue;
      final area:Float = w * h;
      if (hit == null || area < hitArea)
      {
        hit = row;
        hitArea = area;
      }
    }
    return hit;
  }

  function rowForFocusedControl():Null<Component>
  {
    var cur:Null<Component> = null;
    try
    {
      cur = cast haxe.ui.focus.FocusManager.instance.focus;
    }
    catch (e:Dynamic)
    {
      cur = null;
    }

    var guard:Int = 0;
    while (cur != null && guard < 16)
    {
      if (selectableRows.contains(cur)) return cur;
      cur = cur.parentComponent;
      guard++;
    }
    return null;
  }

  /** 行选中框：描边跟着当前悬停/焦点行，指数缓动（非线性）滑过去。 */
  function updateRowSelection(elapsed:Float):Void
  {
    if (mobileLayout || rowSelectionFrame == null) return;
    if (legacyModOptionsActive || confirmOverlay != null || root == null || root.hidden || pageScroll == null)
    {
      rowSelectionFrame.visible = false;
      return;
    }

    final pointerX:Float = funkin.util.PointerUtil.x();
    final pointerY:Float = funkin.util.PointerUtil.y();
    final hovered:Null<Component> = rowUnderPointer(pointerX, pointerY);
    if (hovered != null)
    {
      selectedRow = hovered;
    }
    else
    {
      final focusRow:Null<Component> = rowForFocusedControl();
      if (focusRow != null) selectedRow = focusRow;
    }

    if (selectedRow != null && !selectableRows.contains(selectedRow)) selectedRow = null;
    if (selectedRow == null && selectableRows.length > 0) selectedRow = selectableRows[0];
    if (selectedRow == null || !isComponentShown(selectedRow))
    {
      rowSelectionFrame.visible = false;
      rowFrameInited = false;
      return;
    }

    final targetX:Float = selectedRow.screenLeft;
    final targetY:Float = selectedRow.screenTop;
    final w:Int = Std.int(Math.ceil(selectedRow.width));
    final h:Int = Std.int(Math.ceil(selectedRow.height));
    if (w < 2 || h < 2)
    {
      rowSelectionFrame.visible = false;
      return;
    }

    if (rowFrameW != w || rowFrameH != h)
    {
      rowFrameW = w;
      rowFrameH = h;
      rowSelectionFrame.makeGraphic(w, h, FlxColor.TRANSPARENT);
      FlxSpriteUtil.drawRoundRect(rowSelectionFrame, 1, 1, w - 2, h - 2, 9, 9, FlxColor.TRANSPARENT,
        {thickness: 2, color: 0xFF000000 | FlatUI.ACCENT});
      rowSelectionFrame.origin.set(0, 0);
    }

    if (!rowFrameInited)
    {
      rowFrameX = targetX;
      rowFrameY = targetY;
      rowFrameInited = true;
    }
    else
    {
      final k:Float = 1 - Math.exp(-Math.max(0, elapsed) * 16.0);
      rowFrameX += (targetX - rowFrameX) * k;
      rowFrameY += (targetY - rowFrameY) * k;
    }

    rowSelectionFrame.x = Math.round(rowFrameX);
    rowSelectionFrame.y = Math.round(rowFrameY);
    rowSelectionFrame.visible = true;
  }

  override function update(elapsed:Float):Void
  {
    if (mobileLeavingTo != null || mobilePendingAction != null)
    {
      super.update(elapsed);
      // 退出竖屏设置时也主动同步画布，避免 Event.RESIZE 丢失导致一直等到 1.2s 超时。
      funkin.mobile.util.MobileOrientation.syncCanvasToStage();
      mobileLeaveElapsed += elapsed;
      updateMobileLeaveOverlay();
      if (!funkin.mobile.util.MobileOrientation.isLogicalPortrait() || mobileLeaveElapsed >= 1.2)
      {
        final next:Null<Void->FlxState> = mobileLeavingTo;
        final pending:Null<Void->Void> = mobilePendingAction;
        mobileLeavingTo = null;
        mobilePendingAction = null;
        for (spr in [mobileWaitText, mobileWaitBg, mobileWaitAccent])
        {
          if (spr != null) remove(spr, true);
        }
        mobileWaitText = null;
        mobileWaitBg = null;
        mobileWaitAccent = null;
        if (next != null) FlatWipe.leaveTo(next, EXIT_COVER_DURATION);
        else if (pending != null) pending();
      }
      return;
    }

    if (mobileLayout)
    {
      // 安卓旋转后 Event.RESIZE 可能没送到 FlxGame：主动把逻辑画布同步到物理窗口尺寸。
      funkin.mobile.util.MobileOrientation.syncCanvasToStage();

      if (Std.int(FlxG.width) != mobileCanvasWidth || Std.int(FlxG.height) != mobileCanvasHeight)
      {
        // 尺寸变了（首次进入时旋转刚完成 / 设备尺寸变化）：重排 UI 并重播入场动画。
        relayoutMobileForCanvas();
      }
    }

    var wasLegacyModOptionsActive:Bool = legacyModOptionsActive;
    if (wasLegacyModOptionsActive) bindLegacyModOptionPages();
    super.update(elapsed);

    // menuBG 视差：无论哪一页都让背景跟着指针做指数缓动，不再是死图。
    updateOptionsBackground(elapsed);

    // 重置按钮二次确认倒计时。
    if (resetConfirmArmed)
    {
      resetConfirmTimer -= elapsed;
      if (resetConfirmTimer <= 0)
      {
        resetConfirmArmed = false;
        if (resetBtn != null)
        {
          resetBtn.text = L10n.t('options.ui_重置_8c2d14');
          FlatUI.repaint(resetBtn);
        }
      }
    }

    // 顶栏搜索框输入（仿 source-nf SearchButton）：点框聚焦，输入即过滤当前页选项。
    if (searchFocused)
    {
      if (FlxG.keys.justPressed.BACKSPACE && searchQuery.length > 0)
      {
        setSearchQuery(searchQuery.substr(0, searchQuery.length - 1));
        return;
      }
      if (FlxG.keys.justPressed.ESCAPE)
      {
        searchFocused = false;
        updateSearchLabel();
        return;
      }
      if (FlxG.keys.justPressed.ENTER)
      {
        searchFocused = false;
        updateSearchLabel();
      }

      // 点到搜索框以外的地方就失焦。
      if (FlxG.mouse.justPressed)
      {
        final inSearchBar:Bool = FlxG.mouse.y < BAR_HEIGHT && FlxG.mouse.x >= SIDEBAR_WIDTH;
        if (!inSearchBar)
        {
          searchFocused = false;
          updateSearchLabel();
        }
      }
    }

    updateMusicAndEasterEgg(elapsed);

    // mod 脚本在 STATE_CHANGE_END 才注入 optionsCodex（晚于本 state 的 create()），
    // 所以要每帧做一次增量检查。
    if (!wasLegacyModOptionsActive) syncModPages();

    if (wasLegacyModOptionsActive)
    {
      if (legacyModOptionsActive && FlxG.keys.justPressed.ESCAPE) closeLegacyModOptions();
      hideSelectionVisuals();
      updateOptionDescBar();
      return;
    }

    // ---- 键位绑定捕获态 ----
    if (pendingBind != null)
    {
      var gamepad = FlxG.gamepads.firstActive;
      var key:FlxKey = FlxG.keys.firstJustReleased();
      var button:FlxGamepadInputID = gamepad != null ? gamepad.firstJustReleasedID() : FlxGamepadInputID.NONE;

      if (key != FlxKey.NONE || button != FlxGamepadInputID.NONE)
      {
        var isEscape:Bool = FlxG.keys.justReleased.ESCAPE;
        var isBack:Bool = gamepad != null && gamepad.justReleased.BACK;
        var isBackspace:Bool = FlxG.keys.justReleased.BACKSPACE;

        if (isEscape || (isBack && !isBackspace))
        {
          cancelBind();
        }
        else if (isBackspace || (isBack && isBackspace))
        {
          onInputSelect(pendingBind.row, pendingBind.col, -1);
        }
        else if (gamepad == null && key != FlxKey.NONE && key != pendingBind.keyUsedToEnter)
        {
          onInputSelect(pendingBind.row, pendingBind.col, key);
        }
        else if (gamepad != null && button != FlxGamepadInputID.BACK && button != FlxGamepadInputID.NONE)
        {
          onInputSelect(pendingBind.row, pendingBind.col, button);
        }
      }
    }

    // actionPrevented 提示用 ESC 关闭。
    if (actionPrevented && FlxG.keys.justPressed.ESCAPE)
    {
      actionPrevented = false;
      cancelBind();
    }

    // ---- HaxeUI 键盘导航（haxeui-flixel 后端没有方向键焦点导航，这里补上） ----
    if (pendingBind == null && confirmOverlay == null && !searchFocused)
    {
      handleHaxeUINavigation();
    }

    // ---- 滚动：鼠标落在哪个列表上就滚哪个 ----
    if (confirmOverlay == null) updateScrollInput();

    // 底部解释条跟着当前悬停的选项刷新（FlatTip 在 super.update 里已经算好命中）。
    updateOptionDescBar();

    // 侧栏选中底 / 行选中框：用指数缓动（非线性）滑到当前目标。
    updateSidebarSelection(elapsed);
    updateRowSelection(elapsed);
    updateSliderGlowPosition();

    // ---- ESC / 返回键：移动端子页面先回设置首页，其余返回主菜单 ----
    if (pendingBind == null && confirmOverlay == null && !searchFocused
      && (FlxG.keys.justPressed.ESCAPE || (mobileLayout && FlxG.keys.justPressed.BACKSPACE)))
    {
      if (mobileLayout && !mobileRootPage) showPage('root');
      else exitToMainMenu();
    }
  }

  /**
   * 键盘导航：↑/↓ 在可聚焦控件间移动焦点，ENTER 激活（按钮/复选框），
   * ←/→ 调整滑块值。焦点遍历用 HaxeUI 内建的 FocusManager（它按
   * componentTabIndex 遍历 allowFocus 且未禁用的组件，隐藏页面自动排除）。
   */
  function handleHaxeUINavigation():Void
  {
    var focusManager:haxe.ui.focus.FocusManager = haxe.ui.focus.FocusManager.instance;

    if (FlxG.keys.justPressed.UP)
    {
      focusManager.focusPrev();
    }
    else if (FlxG.keys.justPressed.DOWN)
    {
      focusManager.focusNext();
    }
    else if (FlxG.keys.justPressed.ENTER)
    {
      var focused:Component = cast focusManager.focus;
      if (focused != null)
      {
        if (Std.isOfType(focused, Button))
        {
          focused.dispatch(new MouseEvent(MouseEvent.CLICK));
        }
        else if (Std.isOfType(focused, CheckBox))
        {
          var checkBox:CheckBox = cast focused;
          checkBox.selected = !checkBox.selected; // onChange 自动触发 setter
        }
      }
    }
    else if (FlxG.keys.justPressed.LEFT || FlxG.keys.justPressed.RIGHT)
    {
      var dir:Int = FlxG.keys.justPressed.LEFT ? -1 : 1;
      var focused:Component = cast focusManager.focus;
      if (focused != null && Std.isOfType(focused, Slider))
      {
        var slider:Slider = cast focused;
        var step:Float = slider.step > 0 ? slider.step : 1;
        slider.pos = FlxMath.bound(slider.pos + dir * step, slider.min, slider.max);
      }
    }
  }
}

/**
 * 键位页的一行：一个操作 + 两列键位（键盘 / 手柄各两列）。
 */
typedef ControlRow =
{
  control:Control,
  name:String,
  buttons:Array<Button>,
  inputs:Array<Int>,
  groups:Array<Int>
}

/**
 * 页面名称（保留旧版枚举；OffsetMenu/ColorsMenu/ModMenu 仍以它作为 Page 泛型参数）。
 */
enum abstract OptionsMenuPageName(String) to Page.PageName
{
  var Options = "options";
  var Controls = "controls";
  var Colors = "colors";
  var Mods = "mods";
  var PreferencesPage = "preferences";
  var Offsets = "offsets";
  var SaveData = "saveData";
}

/**
 * 旧版设置主菜单页（兼容层）：mod 脚本通过 `optionsCodex.pages.get('options')` 往
 * 这里 createItem 添加入口。不加入显示列表，因此不做相机跟随、不响应输入。
 */
class OptionsMenu extends Page<OptionsMenuPageName>
{
  var items:TextMenuList;

  /**
   * Camera focus point
   */
  var camFocusPoint:FlxObject;

  public function new()
  {
    super();
    add(items = new TextMenuList());

    createItem("PREFERENCES", function() codex.switchPage(PreferencesPage));
    createItem("CONTROLS", function() codex.switchPage(Controls));
    #if FEATURE_LAG_ADJUSTMENT
    createItem("LAG ADJUSTMENT", function()
    {
      FlxG.sound.music.fadeOut(0.5, 0, function(tw)
      {
        FunkinSound.playMusic('offsetsLoop', {
          startingVolume: 0,
          overrideExisting: true,
          restartTrack: true,
          loop: true
        });
        OptionsState.instance.drumsBG.play(true);
        FlxG.sound.music.fadeIn(1, 1);
      });

      codex.switchPage(Offsets);
    });
    #end

    // Create an object for the camera to track.
    camFocusPoint = new FlxObject(0, 0, 140, 70);
    add(camFocusPoint);

    // 自定义选项入口显示此页时使用，不单独注册相机。

    // Move the camera when the menu is scrolled.
    items.onChange.add(onMenuChange);

    onMenuChange(items.members[0]);

    items.selectItem(OptionsState.rememberedSelectedIndex);
  }

  function onMenuChange(selected:TextMenuItem):Void
  {
    camFocusPoint.y = selected.y;
  }

  function createItem(name:String, callback:Void->Void, fireInstantly = false):TextMenuItem
  {
    var item = items.createItem(0, 100 + items.length * 100, name, BOLD, callback);
    item.fireInstantly = fireInstantly;
    item.screenCenter(X);
    return item;
  }

  /**
   * 旧版 TextMenuList 的重新排布入口。
   *
   * mod 脚本在 `options` 页插入自己的入口后通常按上游写法调用
   * `ReflectUtil.callMethod(options, 'repositionItems', [])` 让菜单重新堆叠。本页的
   * `createItem` 会在创建/插入时按 `items.length` 直接给出 y 坐标，所以这里只需要保证
   * 方法存在（缺失时脚本会抛错并中止后续选项注册），再顺手把现有项对齐一遍。
   */
  public function repositionItems():Void
  {
    if (items == null) return;

    for (i in 0...items.length)
    {
      var item:Null<TextMenuItem> = items.members[i];
      if (item == null) continue;
      item.y = 100 + i * 100;
      item.screenCenter(X);
    }

    if (camFocusPoint != null && items.selectedIndex >= 0 && items.selectedIndex < items.length)
    {
      camFocusPoint.y = items.members[items.selectedIndex].y;
    }
  }

  override function update(elapsed:Float):Void
  {
    if ((FlxG.sound.music?.volume ?? 1.0) < 0.8)
    {
      FlxG.sound.music.volume += 0.5 * elapsed;
    }
    super.update(elapsed);
  }

  override function set_enabled(value:Bool):Bool
  {
    items.enabled = value;
    return super.set_enabled(value);
  }

  /**
   * True if this page has multiple options, excluding the exit option.
   * If false, there's no reason to ever show this page.
   */
  public function hasMultipleOptions():Bool
  {
    return items.length > 2;
  }
}
