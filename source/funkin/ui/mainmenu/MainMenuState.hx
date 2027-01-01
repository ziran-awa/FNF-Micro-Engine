package funkin.ui.mainmenu;

import funkin.util.L10n;
import funkin.util.Constants;
import flixel.addons.transition.FlxTransitionableState;
#if FEATURE_DEBUG_MENU
import funkin.ui.debug.DebugMenuSubState;
#end
import flixel.FlxObject;
import flixel.FlxCamera;
import flixel.FlxSubState;
import flixel.FlxSprite;
import flixel.effects.FlxFlicker;
import flixel.util.typeLimit.NextState;
import flixel.util.FlxColor;
import flixel.tweens.FlxEase;
import funkin.graphics.FunkinCamera;
import funkin.audio.FunkinSound;
import funkin.util.SwipeUtil;
import funkin.util.InputUtil;
import flixel.tweens.FlxTween;
import funkin.ui.MusicBeatState;
import funkin.ui.UIStateMachine;
import funkin.ui.UIStateMachine.UIState;
import flixel.util.FlxTimer;
import funkin.ui.AtlasMenuList.AtlasMenuItem;
import funkin.ui.freeplay.FreeplayState;
import funkin.ui.transition.SwitchCurtain;
import funkin.ui.transition.FlatFlyIn;
import funkin.ui.MenuList.MenuTypedList;
import funkin.ui.MenuList.MenuListItem;
import funkin.ui.title.TitleState;
import funkin.ui.story.StoryMenuState;
import funkin.ui.Prompt;
import funkin.mobile.ui.FunkinButton;
import funkin.util.TouchUtil;
import funkin.input.Cursor;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.graphics.FlxGraphic;
import funkin.modding.PersonalizationAssets;
import openfl.display.BitmapData;
#if FEATURE_DISCORD_RPC
import funkin.api.discord.DiscordClient;
#end
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.text.FlxText.FlxTextBorderStyle;
import funkin.ui.cncredits.Creditscn;
import funkin.util.Messages;
import funkin.util.UserGreeting;
import funkin.ui.notifications.NotificationCenter;
import funkin.ui.flat.FlatDialog;
import funkin.ui.transition.FlatWipe;
import funkin.ui.mods.ModsMenu;

@:nullSafety
class MainMenuState extends MusicBeatState
{
  // 汉化版菜单项比原版多（cncredits / mods），列表里混有 AtlasMenuItem（图集美术字）
  // 和纯文字项（图集缺失时的回退），所以泛型用基类 MenuListItem。
  var menuItems:Null<MenuTypedList<MenuListItem>>;

  var bg:Null<FlxSprite>;
  var magenta:FlxSprite;
  var camFollow:FlxObject;

  var overrideMusic:Bool = false;
  var uiStateMachine:UIStateMachine = new UIStateMachine();
  var canInteract(get, never):Bool;

  // ---- 左对齐布局 ----
  // 菜单项左边缘的基准 X（原版是整列居中，汉化版按用户要求改为靠左对齐）。
  static inline final MENU_LEFT_X:Float = 140;
  // 进/出 Freeplay 时整列左右滑动的距离（px）。要够远到整列滑出屏幕左边缘，
  // 否则返回时会看到半截菜单挂在左边。
  static inline final MENU_SLIDE_DISTANCE:Float = 300;

  /** 回到主菜单时的「滑入」修饰距离。故意做得很短：补间被打断也不会把菜单推到看不见的地方。 */
  static inline final SLIDE_BACK_DISTANCE:Float = 36.0;
  /**
   * 进 Freeplay 前，帘幕扫入盖满画面所需的时间（秒）。
   *
   * 这段时间也是在给 `new FreeplayState()` 的同步 `create()` 争取「藏」的位置：
   * 帘子盖满之后才开子状态，遍历全部周/曲、建背景那些耗时都发生在画面被遮住的时候。
   * 太短会露出卡顿，太长玩家会觉得「按了没反应」。
   */
  static inline final FREEPLAY_COVER_DURATION:Float = 0.26;

  /** 离开主菜单（切到别的 State）时帘幕的扫入时长。比 Freeplay 那档再短一点——玩家已经等过一次按键反馈了。 */
  static inline final EXIT_COVER_DURATION:Float = 0.22;
  // 菜单项整体缩小，换取更松的纵向密度（图集帧高 94~145px 不等，1:1 时 7 项必然贴脸）。
  static inline final ITEM_BASE_SCALE:Float = 0.8;
  // 相邻两项边缘之间的固定空隙：布局按每项实际缩放高度流式堆叠，不再用统一中心距。
  static inline final ITEM_GAP:Float = 25;
  // 高度不够时的最小空隙，保证多项也能整列放进屏幕。
  static inline final ITEM_MIN_GAP:Float = 10;
  // 空隙压到底还放不下时，整体继续缩小的下限（再小就真的看不清了）。
  static inline final ITEM_MIN_SCALE:Float = 0.62;
  // 顶部留白。
  static inline final ITEM_TOP_MARGIN:Float = 16;
  // 底部给「版本底板」让出的高度（`MusicBeatState.createVersionTexts` 画的那块灰底）。
  // 不留的话最后一项会直接压在版本号上。
  static inline final ITEM_BOTTOM_RESERVED:Float = 96;
  // 选中反馈：位置不动，只在原地微放大（不用的探出位移已按需求移除，整列固定）。
  static inline final SELECTED_SCALE:Float = 1.06;

  // ---- 背景铺满 ----
  // 横向先按 1.2 倍宽缩放（视差余量），纵向不够再整体放大到盖满。
  static inline final BG_WIDTH_RATIO:Float = 1.2;

  // ---- 鼠标视差（镜头跟着鼠标走一点点）----
  // 镜头最多平移这么多 px：菜单项本身 `scrollFactor = 0`（不动，命中判定按屏幕坐标手算，
  // 见 `handleMouse`），动的是背景 / logo / 版本号这些带 scrollFactor 的层，形成视差。
  static inline final MOUSE_PARALLAX_X:Float = 20.0;
  static inline final MOUSE_PARALLAX_Y:Float = 13.0;
  // 收敛速度：太小像漂移，太大像抽动。4.5 大约 0.2s 跟到位。
  static inline final MOUSE_PARALLAX_RATE:Float = 4.5;
  // 背景层的视差系数（原来横向是 0 —— 镜头横向一动就完全看不出效果）。
  static inline final BG_PARALLAX:Float = 0.55;
  // logo 的视差系数（原版是 1.0，跟着镜头满速走；这里收到 0.75 免得贴着右边缘被裁）。
  static inline final LOGO_PARALLAX:Float = 0.75;
  // 版本号 / 水印这类贴边小字，动多了会跑出屏幕，给一点点就够。
  static inline final CHROME_PARALLAX:Float = 0.35;

  var mouseCamX:Float = 0;
  var mouseCamY:Float = 0;

  /**
   * 把一张铺底用的精灵放大到**至少**盖满逻辑视口，保持原始宽高比。
   *
   * `setGraphicSize(FlxG.width * 1.2)` 只保证宽度够：桌面 16:9 时纵向正好够，可换到
   * 20:9 的手机（逻辑高度被 `FullScreenScaleMode` 拉得比 720 高）或者竖屏平板时，
   * `menuBG` 的缩放后高度会小于 `FlxG.height`，屏幕上下露出相机 bgColor 的黑色。
   * 这里按"宽/高各自缺多少倍"取较大的那个补齐，绘制时再居中裁掉多出来的部分。
   */
  static function coverScreen(sprite:FlxSprite):Void
  {
    if (sprite == null || sprite.frameWidth <= 0 || sprite.frameHeight <= 0) return;

    final currentWidth:Float = sprite.frameWidth * sprite.scale.x;
    final currentHeight:Float = sprite.frameHeight * sprite.scale.y;
    if (currentWidth <= 0 || currentHeight <= 0) return;

    // 允许 1px 误差：`Std.int()` 取整后可能刚好差一个像素，不必再放大一次。
    final needX:Float = (FlxG.width + 1) / currentWidth;
    final needY:Float = (FlxG.height + 1) / currentHeight;
    final cover:Float = Math.max(1, Math.max(needX, needY));
    if (cover <= 1) return;

    sprite.scale.set(sprite.scale.x * cover, sprite.scale.y * cover);
    sprite.updateHitbox();
  }

  /**
   * 主菜单背景：玩家在「个性化」里挑了模组素材就用那张，否则原版 `menuBG`。
   *
   * 不走 `Paths.image()`：那是 Polymod 的合并池，同名图「谁先加载谁赢」。玩家明确选了
   * 某个模组的背景，就必须按 `<模组>/<相对路径>` 精确读那个文件。
   */
  static function createMenuBackground():FlxSprite
  {
    final id:String = Preferences.personalizedMenuBG;

    if (id.length > 0)
    {
      final bitmap:Null<BitmapData> = PersonalizationAssets.loadImage(id);

      if (bitmap != null)
      {
        final graphic:Null<FlxGraphic> = FlxG.bitmap.add(bitmap, false, 'personalization:menuBG:$id');
        if (graphic != null) return new FlxSprite(graphic);
      }

      trace(' WARNING '.warning() + '[MainMenuState] Personalized background "$id" could not be read; using menuBG.');
    }

    return new FlxSprite(Paths.image('menuBG'));
  }

  /**
   * 建一张已经摆好位置的主菜单整屏背景（含视差系数）。
   *
   * `MainMenuState.create()` 与 `TitleState` 的 logo 交接转场共用：转场里先在标题页淡入这张背景，
   * 切过来后真实背景和它是同一份布局，接得上、不会黑屏闪一下。
   */
  /**
   * 主菜单同款背景铺满整屏（不做视差、不留额外余量）。
   *
   * FlatUI 系页面（设置 / 模组 / 主题 / 编辑器…）的底图也走这里，和主菜单显示的是同一张
   * 图：原版 `menuBG` 或个性化里挑的模组背景，逻辑画布一变（旋转 / 拉伸）也能盖满。
   */
  public static function createMenuBackgroundCover():FlxSprite
  {
    final sprite:FlxSprite = createMenuBackground();
    // 宽度取 1.2 倍（视差余量），纵向由 `coverScreen()` 补足。
    // 只按宽度缩放时，超宽屏设备（安卓 20:9 的逻辑高度会被 `FullScreenScaleMode`
    // 拉到 720 以上）上 1280x720 的底图会矮于逻辑高度，上下露出相机 bgColor。
    // 同一个函数也给 magenta 闪屏用，两层尺寸永远一致。
    sprite.setGraphicSize(Std.int(FlxG.width * BG_WIDTH_RATIO));
    sprite.updateHitbox();
    coverScreen(sprite);
    sprite.setPosition(Math.round(-(sprite.width - FlxG.width) * 0.5), Math.round(-(sprite.height - FlxG.height) * 0.5));
    sprite.scrollFactor.set(0, 0);
    return sprite;
  }

  public static function createMenuBackgroundSprite():FlxSprite
  {
    final sprite:FlxSprite = createMenuBackgroundCover();
    // 移动端与桌面统一：背景横向也吃视差（`BG_PARALLAX`），不然镜头横向一动就只剩 logo 在漂。
    sprite.scrollFactor.set(BG_PARALLAX, BG_PARALLAX);
    // 鼠标视差会让整层上下各挪 ~7px，`coverScreen` 只保证「刚好盖满」，再放大 8% 留出余量，
    // 否则镜头一偏上下就露相机底色。
    sprite.scale.set(sprite.scale.x * 1.08, sprite.scale.y * 1.08);
    sprite.updateHitbox();
    sprite.setPosition(Math.round(-(sprite.width - FlxG.width) * 0.5), Math.round(-(sprite.height - FlxG.height) * 0.5));
    return sprite;
  }

  // ---- 确认后的「聚焦」演出 ----
  // 其余菜单项与界面装饰淡出的时长。
  static inline final FOCUS_HIDE_DURATION:Float = 0.16;
  // 镜头推近的目标 zoom。选中的那一项此时已经被摆到屏幕正中，镜头只绕中心放大，
  // 所以它一直是画面的焦点。
  static inline final FOCUS_ZOOM:Float = 1.9;
  // 镜头推近的时间。
  static inline final FOCUS_ZOOM_DURATION:Float = 0.45;

  // 确认后飞入中心演出用的置顶相机（后加入 FlxG.cameras 的相机绘制在最上层）。
  // ⚠ 现在确认演出会「隐藏其它所有元素 + 推近主相机」，选中的那一项必须留在主相机上，
  //   否则它不跟着 zoom 放大（置顶相机是 1 倍）。所以这里不再创建第二台相机。
  var flyingItem:Null<MenuListItem> = null;
  // Freeplay 菜单项的引用：它的转场是「整列滑出」，不参与「飞入中心」那套演出。
  var freeplayItem:Null<MenuListItem> = null;
  // 故事模式菜单项：内容层缺失时要拦住它（进去是一片空白），所以也要留引用。
  var storyItem:Null<MenuListItem> = null;
  // 菜单列是否处于「已滑出屏幕」状态（Freeplay 打开期间为 true）。
  var menuColumnSlid:Bool = false;
  // 正在播放「返回标题页」的 logo 飞回转场（防重复触发）。
  var goingToTitle:Bool = false;
  // 每项的基础 Y（用于从 Freeplay 子界面返回时复位飞行项）。
  var itemBaseY:Map<MenuListItem, Float> = new Map<MenuListItem, Float>();
  // 布局算出来的「基础缩放」（不含选中放大、也不含节拍脉冲）。
  var itemBaseScale:Map<MenuListItem, Float> = new Map<MenuListItem, Float>();
  // 选中放大系数：未选中 1.0 / 选中 SELECTED_SCALE。每帧指数逼近，不再用补间。
  var itemSelectFactor:Map<MenuListItem, Float> = new Map<MenuListItem, Float>();
  // 节拍脉冲系数：每拍置峰值，之后指数衰减回 1.0。
  var beatPulse:Float = 1.0;
  // 镜头推近的补间（离开/返回时取消，避免把 zoom 又拉回去）。
  var focusZoomTween:Null<FlxTween> = null;
  // 确认演出的「镜头跟随」位移：相机 scroll 缓动到「让飞行项的视觉中心落在屏幕正中」。
  // 由 `updateMouseParallax()` 每帧和鼠标视差一起写进 `FlxG.camera.scroll`。
  var focusScrollX:Float = 0;
  var focusScrollY:Float = 0;
  var focusScrollTween:Null<FlxTween> = null;
  // 聚焦演出时整列的收缩系数（1 → 0）。用缩放退场，不用 alpha —— 主菜单里不出现半透明。
  var focusCollapse:Float = 1.0;
  var focusCollapseTarget:Float = 1.0;
  // 聚焦演出前各装饰的 x 基准（推出去再拉回来，同样不用 alpha）。
  var chromeBaseX:Map<FlxSprite, Float> = new Map<FlxSprite, Float>();

  // ---- 右侧跳动 logo（仿 source-nf 的 logoBl）----
  // 目标宽度按屏幕宽度取比例，保证 720p / 1080p 下右边那块留白都塞得下。
  static inline final LOGO_WIDTH_RATIO:Float = 0.485;
  static inline final LOGO_RIGHT_MARGIN:Float = 40;
  // 从屏幕右侧外飞入。
  static inline final LOGO_OFFSCREEN_PADDING:Float = 60;
  var logoBl:Null<FlxSprite> = null;

  function get_canInteract():Bool
  {
    return uiStateMachine.canInteract();
  }

  static var rememberedSelectedIndex:Int = 0;

  // ---- 标题页 logo 交接（TitleState → MainMenuState）----
  /** `TitleState` 飞完 logo 后置位；下一次 `create()` 消费一次。 */
  static var pendingLogoHandoff:Bool = false;
  static var pendingLogoFrame:Int = -1;
  var titleHandoff:Bool = false;
  var titleHandoffLogoFrame:Int = -1;

  /**
   * 标题页的 logo 已经飞到主菜单落点：告诉下一次 `MainMenuState` 创建时直接接棒
   * （logo 停在落点、沿用当前动画帧，不再重播飞入）。
   */
  public static function prepareLogoHandoff(animFrame:Int = -1):Void
  {
    pendingLogoHandoff = true;
    pendingLogoFrame = animFrame;
  }

  /**
   * 右侧 logo 静止时的落位（`x/y` 与 `scale`）。`createLogo()` 与标题页 logo 交接转场共用。
   */
  public static function logoRestTransform(frameWidth:Float, frameHeight:Float):{x:Float, y:Float, scale:Float}
  {
    final targetWidth:Float = FlxG.width * LOGO_WIDTH_RATIO;
    final logoScale:Float = frameWidth > 0 ? targetWidth / frameWidth : 1.0;
    final logoWidth:Float = frameWidth * logoScale;
    final logoHeight:Float = frameHeight * logoScale;
    return {
      x: FlxG.width - LOGO_RIGHT_MARGIN - logoWidth,
      y: Math.max(0, (FlxG.height - logoHeight) * 0.5),
      scale: logoScale
    };
  }

  public function new(_overrideMusic:Bool = false)
  {
    super();
    overrideMusic = _overrideMusic;

    // Start in Entering state during screen fade in
    uiStateMachine.transition(EnteringMainMenu);

    magenta = new FlxSprite(Paths.image('menuBGMagenta'));
    camFollow = new FlxObject(0, 0, 1, 1);

    // TODO: enabling and disabling keys is a lil quirky,
    // we should move towards unifying the UI and it's inputs into this UIStateMachine managed system
    FlxG.keys.enabled = true;
  }

  override function create():Void
  {
    // 标题页 logo 交接：`TitleState` 在 logo 飞到落点后设置，这里消费一次（本实例创建时直接接棒）。
    titleHandoff = pendingLogoHandoff;
    titleHandoffLogoFrame = pendingLogoFrame;
    pendingLogoHandoff = false;
    pendingLogoFrame = -1;

    #if FEATURE_DISCORD_RPC
    DiscordClient.instance.setPresence({state: "In the Menus", details: null});
    #end

    FlxG.cameras.reset(new FunkinCamera('mainMenu'));

    // 主菜单现在支持鼠标交互（悬停选中、点击确认），InitState 启动时把光标藏了，这里开回来。
    // 退出本 State 时在 destroy() 里关掉，恢复"游戏内无光标"的默认。
    Cursor.show();

    transIn = FlxTransitionableState.defaultTransIn;
    transOut = FlxTransitionableState.defaultTransOut;

    if (!overrideMusic) playMenuMusic();

    // We want the state to always be able to begin with being able to accept inputs and show the anims of the menu items.
    persistentUpdate = true;
    persistentDraw = true;

    // 与 `TitleState` logo 交接转场共用同一份布局（那边会先在标题页淡入这张背景）。
    bg = createMenuBackgroundSprite();
    add(bg);

    add(camFollow);

    // 右侧的跳动 logo：在主菜单第一眼就摆在那儿，随拍子 bump（source-nf 的同款演出）。
    createLogo();

    // ⚠ 顺序很重要：FlxGroup 是按 add 顺序"正向"绘制的（后加入的在更上层），
    //    而 `bg`（menuBG）被 setGraphicSize + screenCenter 铺满整屏 ⇒ 任何在 add(bg) 之前 add 的东西
    //    都会被背景整个盖住。三行版本文字（+水印）必须在 add(bg) 之后再挂上来。
    createVersionTexts();
    applyChromeParallax();

    magenta.scrollFactor.copyFrom(bg.scrollFactor);
    // 和背景同尺寸、同位置：闪屏只是把 `menuBGMagenta` 盖在 `menuBG` 上，
    // 尺寸不一致时闪一下就能看出边缘错位。
    magenta.setGraphicSize(Std.int(bg.width));
    magenta.updateHitbox();
    coverScreen(magenta);
    magenta.x = bg.x;
    magenta.y = bg.y;
    magenta.visible = false;

    if (Preferences.flashingLights) add(magenta);

    menuItems = new MenuTypedList<MenuListItem>();
    add(menuItems);

    menuItems.onChange.add(onMenuItemChange);
    menuItems.onAcceptPress.add(item ->
    {
      uiStateMachine.transition(Interacting);

      // 「更多」只负责拉出侧边栏，不参与「闪屏 + 飞入中心 + 镜头推近」那套演出。
      if (item == moreItem) return;

      // 内容层整个在基础内容包（`mods/basegame`）里。没装 / 被关掉时 StoryMenu 连一个可显示的
      // 周都拼不出来，进去只会看到一片空白。这里让 `accept()` 直接走回调（`fireInstantly`）：
      // 不飞入中心、不闪屏 —— 否则会出现「选中项停在屏幕正中、整列被淡出」的残局，
      // 也就是玩家报的主菜单 bug。
      if (item == storyItem && !FreeplayState.hasContent())
      {
        item.fireInstantly = true;
        return;
      }

      // Freeplay / Story 都走 `SwitchCurtain`：控件 UI 直接覆盖在主菜单上，盖满后再切换/打开，
      // 不走「飞入中心 + 聚焦推近」，避免菜单项先飞到屏幕正中再突然盖面板的两段式卡顿。
      if (item == freeplayItem || item == storyItem) return;

      FlxFlicker.flicker(magenta, 1.1, 0.15, false, true);

      // 聚焦演出：除选中项外全部隐藏，镜头推近到飞到屏幕中心的那一项。
      focusOnAcceptedItem(item);

      // 飞行项留在主相机上，才能跟着镜头 zoom 一起放大。
      flyingItem = item;
    });

    menuItems.enabled = true;

    storyItem = createMenuItem('storymode', 'mainmenu/storymode', () ->
    {
      // 剧情模式比 Freeplay 严一档：周目（`data/levels/*.json`）与每首歌的过场都住在基础
      // 内容包里，没有它就是一片空白，进去只会看到空列表。Freeplay 则允许「只有模组歌」的情况
      // （见 `FreeplayState.hasContent()`），所以这里不能复用同一个判据。
      if (!funkin.modding.BaseGameHandler.hasSongs())
      {
        showContentMissingDialog(L10n.t('menu.ui_剧情模式需要基础内容包_a29d87'),
          funkin.modding.BaseGameHandler.explainMissing() + L10n.t('menu.ui_nn已安装的模组曲目仍然_490d9f'));
        return;
      }

      FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
      // 扁平控件入场：目标 Story 的主体真控件先飞到落位，再切根 State（不叠光效/文字面板）。
      rememberedSelectedIndex = menuItems?.selectedIndex ?? 0;
      uiStateMachine.transition(Exiting);
      if (menuItems != null) menuItems.enabled = false;
      FlatFlyIn.story(() ->
      {
        Cursor.hide();
        focusZoomTween?.cancel();
        focusZoomTween = null;
        menuBumpBaseZoom = 1.0;
        FlxG.camera.zoom = 1.0;
        resetCamStuff();

        FlxG.signals.preStateSwitch.addOnce(() ->
        {
          funkin.FunkinMemory.clearFreeplay();
          funkin.FunkinMemory.purgeCache();
        });

        SwitchCurtain.switchStateClean(() -> new StoryMenuState());
      });
    });

    freeplayItem = createMenuItem('freeplay', 'mainmenu/freeplay', function()
    {
      // 内容层整个在基础内容包（`mods/basegame`）里。包没装或被关掉时，连默认可玩角色都解析不出来，
      // `new FreeplayState()` 会在构造函数里抛异常，异常一路冒到 FlxGame —— 玩家看到的是
      // 「点一下 Freeplay，游戏直接消失」。所以拦在门口：不切状态，只给一条提示，主菜单继续可用。
      if (!FreeplayState.hasContent())
      {
        showContentMissingDialog();
        return;
      }

      // Freeplay 这一项常驻 `fireInstantly`（见下面 `freeplayItem.fireInstantly = true`），
      // 不走 `MenuList` 的确认音，这里自己补一声。
      FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);

      persistentDraw = true;
      persistentUpdate = false;
      rememberedSelectedIndex = menuItems?.selectedIndex ?? 0;
      // 这里原来有一对 `skipNextTransIn/Out = true`（注释写着「Freeplay 有自己的转场」）。
      // 但下面走的是 `openSubState()`：`FreeplayState` 继承 `MusicBeatSubState`
      // （→ `FlxSubState` → `FlxState`）**不消费**这两个静态标记 ⇒ 每进一次 Freeplay 就漏一次，
      // 之后某个界面（主菜单 / 故事模式 / 名单）的黑场淡入会被随机吃掉。
      // 转场现在由 `FlatWipe` 负责，不需要它们。

      // Since CUTOUT_WIDTH is static it might retain some old inccrect values so we update it before loading freeplay
      FreeplayState.CUTOUT_WIDTH = funkin.ui.FullScreenScaleMode.gameCutoutSize.x / 1.5;

      #if FEATURE_DEBUG_FUNCTIONS
      // Debug function: Hold SHIFT when selecting Freeplay to swap character without the char select menu
      var targetCharacter:Null<String> = FlxG.keys.pressed.SHIFT ? (FreeplayState.rememberedCharacterId == "pico" ? "bf" : "pico") : FreeplayState.rememberedCharacterId;
      #else
      var targetCharacter:Null<String> = FreeplayState.rememberedCharacterId;
      #end

      // `SwitchCurtain` 控件 UI 先覆盖在主菜单之上（这段时间主菜单照常绘制）；
      // 面板盖满、遮底不透明后才执行 `openSubState(FreeplayState)`，把遍历歌曲列表、建背景
      // 这些同步开销藏在面板下面。后半段由 Freeplay 的 `onDJIntroDone()` 揭开面板。
      if (menuItems != null) menuItems.enabled = false;
      FlatFlyIn.freeplay(() ->
      {
        slideMenuColumnOut();
        openSubState(new FreeplayState({
          character: targetCharacter
        }));
      });
    });

    // `fireInstantly` 让 `accept()` 立刻执行回调（跳过聚焦飞入演出），
    // 实现「控件 UI 立刻覆盖在原 State 上 → 盖满后再切换」的直观手感。
    if (freeplayItem != null) freeplayItem.fireInstantly = true;
    if (storyItem != null) storyItem.fireInstantly = true;

    // LAN 联机：没有专门的图集美术字，用文字项（视觉上和「更多」那类一致）。
    // 进菜单后先取用户名，再开房 / 加入；会话切到 Freeplay 后不会断。
    createTextMenuItem('online', L10n.t('menu.ui_联机_c31684'), function()
    {
      FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
      startExitState(() -> new funkin.ui.net.OnlineMenuState());
    });

    // 「周边（merch）」入口按需求移除：它只会打开外链商店页，对单机体验没有价值，
    // 却占掉菜单里最显眼的一行。`selectMerch` / `selectDonate` 和 `Referral` 依赖一并删掉。

    // 移动端与桌面一致：设置项一律出现在列表里（以前移动端靠屏幕上的浮钮进设置，
    // 列表里就把它藏起来了，两边菜单项数量对不上）。
    createMenuItem('options', 'mainmenu/options', function()
    {
      funkin.ui.options.OptionsState.prepareMobileEntry();
      startExitState(() -> new funkin.ui.options.OptionsState());
    });

    createMenuItem('credits', 'mainmenu/credits', function()
    {
      startExitState(() -> new funkin.ui.credits.CreditsState());
    });

    // ---- 低频入口统一收进「更多」侧边栏 ----
    // 汉化名单 / 模组 / 个性化 / 虚拟按键 / 模组下载 原本各占一行，列表被拉得很长，而它们都是
    // 低频入口。现在主菜单只留一项「更多」（左侧配 `publicui/more.png`），点开是右侧滑出的
    // 侧边栏，里面每一项也带 `publicui` 的图标。
    moreItem = createTextMenuItem('more', L10n.t('menu.ui_更多_0ec9ea'), openMoreSidebar);
    if (moreItem != null)
    {
      // 不走「飞入屏幕中心再进入」那套演出：它只是打开一个浮层，镜头推进去再弹面板会很怪。
      moreItem.fireInstantly = true;
      moreItem.flyToCenterOnAccept = false;
    }

    for (index => menuItem in menuItems)
    {
      // 左对齐：图集项在 createMenuItem 里已改为 centered=false（x 即左边缘），文字项天然左对齐。
      menuItem.x = MENU_LEFT_X;
      // 确认时走"飞入中心"演出：位置由**镜头跟随**负责（`focusOnAcceptedItem` 缓动
      // `FlxG.camera.scroll`），缩放交给相机 zoom，精灵自己只放到 1.0。
      menuItem.flyToCenterOnAccept = true;
      menuItem.cameraFollowOnAccept = true;
      menuItem.flyTargetScale = 1.0;
      // 整列固定：相机不跟选中项移动（只有确认演出时短暂跟随），scrollFactor 归零，
      // 桌面端与移动端表现一致。
      menuItem.scrollFactor.x = 0.0;
      menuItem.scrollFactor.y = 0.0;
    }

    layoutMenuItems();
    createMoreIcon();

    // 菜单项数量会因为「低频入口收进侧边栏」而变化，`MenuList.selectItem()` 对越界索引
    // 没有保护（直接 `members[index].available`），这里先夹到有效范围。
    final wantedIndex:Int = Std.int(Math.max(0, Math.min(rememberedSelectedIndex, menuItems.length - 1)));
    menuItems.selectItem(wantedIndex);

    // `layoutMenuItems()` 只记了基础缩放，选中放大 / 节拍脉冲由每帧的 `updateMenuScale()`
    // 负责；首帧之前先同步写一次，免得入场动画期间菜单项还是 1.0 倍。
    applyMenuScaleImmediate();

    // 从标题页 logo 交接进来：菜单列与版本信息不要「啪」地整屏弹出，做一次短距离归位/淡入。
    if (titleHandoff) playTitleHandoffMenuIntro();

    resetCamStuff();

    // reset camera when debug menu is closed
    subStateClosed.add(_ -> resetCamStuff(false));

    subStateClosed.add(_ ->
    {
      // 回到主菜单本身可交互，光标恢复显示。
      Cursor.show();

      // 从 Freeplay 等子界面返回：把飞行项复位（相机/位置/缩放/scrollFactor），
      // 菜单恢复可导航状态。
      clearFlyingItem();

      // 确认时其它项被淡掉了、镜头也推近了，这里整组恢复。
      restoreMenuFocus();
    });

    subStateOpened.add((sub:FlxSubState) ->
    {
      // 侧边栏与弹窗都要鼠标 / 触摸点，光标保持显示（它在 create 里也会再 show 一次）。
      if (Std.isOfType(sub, MoreSidebar) || Std.isOfType(sub, FlatDialog))
      {
        Cursor.show();
        return;
      }

      // 其余子界面（Freeplay / Prompt / 弹窗）自管交互，光标先藏掉，返回主菜单再开回来。
      Cursor.hide();

      if (Std.isOfType(sub, FreeplayState))
      {
        FlxTimer.wait(0.5, () ->
        {
          magenta.visible = false;
        });
      }
    });

    // FlxG.camera.setScrollBounds(bg.x, bg.x + bg.width, bg.y, bg.y + bg.height * 1.2);

    // 移动端与桌面一致：不再画悬浮的「返回 / 设置」按钮，也不再开陀螺仪视差。
    // 触屏玩家照样能点菜单项（`handleMouse`），设置就在列表里，返回走系统返回键。

    super.create();

    FlxTimer.wait(0.1, () ->
    {
      checkFridayNightTrigger();
    });

    // This has to come AFTER!
    initLeftWatermarkText();

    // Freeplay 打开时要一次性同步解析所有歌曲的全部变体元数据 JSON（几百首 mod 歌时是
    // 秒级卡顿）。主菜单通常闲着，这里开始逐帧预热注册表缓存，把大解析摊薄到空闲帧。
    startSongWarmup();

    // 更新检查是异步的：网络慢时结果可能等玩家进了主菜单才回来，这里补一次提示
    // （`UpdateChecker` 保证一次会话只弹一次，标题页已经弹过就不会再弹）。
    showUpdatePrompt();

    showGreetingToast();
  }

  /**
   * 更新提示（source-nf 的 `OutdatedState` 同款用途，只是改成项目统一的 `FlatDialog`）。
   *
   * 查询是异步的，进主菜单那一刻可能还没结果：隔一秒再问一次，最多几轮；查询一有结果
   * （成功或失败）就不再打扰。这期间玩家已经开了别的子界面就先跳过，等下次回主菜单再弹。
   */
  function showUpdatePrompt(attempt:Int = 0):Void
  {
    FlxTimer.wait(attempt == 0 ? 0.4 : 1.0, () ->
    {
      if (FlxG.state != this) return;

      if (subState == null && funkin.util.UpdateChecker.promptIfOutdated(this)) return;

      if (attempt < 4 && !funkin.util.UpdateChecker.finished) showUpdatePrompt(attempt + 1);
    });
  }

  /**
   * 本次启动是否已经打过招呼。从故事模式 / 设置返回主菜单会重新走 `create()`，
   * 不加这道闸门每次回来都会刷同一条 toast。
   */
  static var greetingShownThisSession:Bool = false;

  /**
   * 进主菜单时按本地时间发一条问候 toast，例如「早上好，heq11」。
   *
   * `NotificationCenter` 挂在 `FlxG.stage` 上、跨 State 存活，所以这里延时半秒等入场
   * 转场结束再发；若这半秒内玩家已经切走了，就不弹，免得问候打到别的界面上。
   */
  function showGreetingToast():Void
  {
    if (greetingShownThisSession) return;
    greetingShownThisSession = true;

    FlxTimer.wait(0.5, () ->
    {
      // 已经切走、或已经打开了子界面（Freeplay / 设置 / 侧边栏）就别弹。
      if (FlxG.state != this || subState != null) return;
      NotificationCenter.info(UserGreeting.greeting(), '', UserGreeting.GREETING_DURATION);
    });
  }

  var songWarmupIds:Array<String> = [];
  var songWarmupIndex:Int = 0;
  /** 下一次解析之前还要等多久（秒）。用来把解析摊开，避免连续几帧都在读盘。 */
  var songWarmupCooldown:Float = 0;

  function startSongWarmup():Void
  {
    // 与 FreeplayState.create() 相同的遍历顺序：level → songs。
    for (levelId in funkin.data.story.level.LevelRegistry.instance.listAllLevelIds())
    {
      var level:Null<funkin.ui.story.Level> = funkin.data.story.level.LevelRegistry.instance.fetchEntry(levelId);
      if (level == null) continue;

      for (songId in level.getSongs())
      {
        if (!songWarmupIds.contains(songId)) songWarmupIds.push(songId);
      }
    }
  }

  /**
   * 逐帧预热歌曲元数据缓存（Freeplay 一进去要一次性解析全部变体 JSON，几百首时是秒级卡顿）。
   *
   * 老实现是「每帧固定啃 2 首」——144Hz 下等于每秒解析 288 份 JSON，进主菜单的头一两秒帧率
   * 会持续往下掉；更糟的是玩家这时候正好在按方向键，按键就跟解析撞在同一帧上，
   * 表现为「刚进主菜单时菜单发滞、按了要等一下才动」。
   *
   * 现在改成三重闸门：
   * 1. 有节流间隔（`songWarmupCooldown`），每秒最多 20 首；
   * 2. 主菜单不处于「可交互」状态（入场演出、转场中）时完全不解析；
   * 3. 这一帧玩家有输入（鼠标动 / 按了上下确认返回）时跳过，让操作优先。
   *
   * 代价是预热整体慢几秒，但这种「空闲才做」的顺序才是对的：玩家感知不到预热，只感知到卡顿。
   */
  function updateSongWarmup(elapsed:Float):Void
  {
    if (songWarmupIndex >= songWarmupIds.length) return;

    if (songWarmupCooldown > 0)
    {
      songWarmupCooldown -= elapsed;
      return;
    }

    if (menuItems == null || menuItems.busy || !canInteract) return;

    // 有输入就让路：这一帧的响应比预热重要。
    if (FlxG.mouse.justMoved || FlxG.mouse.justPressed) return;
    if (controls.UI_UP_P || controls.UI_DOWN_P || controls.ACCEPT_P || controls.BACK_P) return;

    songWarmupCooldown = 0.05;

    final songId:String = songWarmupIds[songWarmupIndex];
    songWarmupIndex++;

    try
    {
      funkin.data.song.SongRegistry.instance.fetchEntry(songId);
    }
    catch (e:Dynamic)
    {
      // 预热失败不影响主菜单；Freeplay 打开时会走自己的报错路径。
      trace('[SongWarmup] WARNING: failed for (${songId}): ${e}');
    }
  }

  function checkFridayNightTrigger():Void
  {
    var now:Date = Date.now();
    var dayOfWeek:Int = now.getDay();
    var hour:Int = now.getHours();

    if (dayOfWeek == 5 && hour >= 20)
    {
      Messages.show("太应景了！", "真正的“周五夜放克”！");
    }
  }

  function initLeftWatermarkText():Void
  {
    if (leftWatermarkText == null) return;

    // 版本信息已经统一收进左下角的半透明底板（见 `MusicBeatState.createVersionTexts`），
    // 水印再打一遍就是同一个版本号出现两次。这里只放额外信息，没有额外信息时整行隐藏，
    // 把左下角完全让给底板。
    var extra:String = '';

    leftWatermarkText.text = extra;
    leftWatermarkText.visible = (extra.length > 0);
  }

  function playMenuMusic():Void
  {
    FunkinSound.playMusic('freakyMenu', {
      overrideExisting: true,
      restartTrack: false,
      // Continue playing this music between states, until a different music track gets played.
      persist: true
    });

    // 按 freakyMenu 的 BPM 每拍 bump 屏幕。
    menuBumpEnabled = true;
  }

  /**
   * 右侧那块「周五夜放克」logo：从屏幕右侧飞入，之后每拍重放一次 bump 动画。
   *
   * 位置跟 `bg` 一样固定（`scrollFactor` 归零），桌面版镜头完全不动，移动端的陀螺仪
   * 轻微视差也不会把 logo 带歪。
   */
  function createLogo():Void
  {
    logoBl = new FlxSprite(0, 0);
    // 与标题页同一份图集解析：玩家在个性化里换了模组 logo 时，主菜单也用那张，
    // 这样标题页 logo 飞过来接棒时是同一张图，不会在切换那一下换回原版。
    final atlas = TitleState.loadTitleLogoAtlas();
    if (atlas == null)
    {
      logoBl.visible = false;
      add(logoBl);
      return;
    }
    logoBl.frames = atlas.frames;
    // 不循环：每拍在 beatHit 里 force 重播一次，才跟得上音乐。
    logoBl.animation.addByPrefix('bump', atlas.prefix, 24, false);
    logoBl.animation.play('bump');
    logoBl.scrollFactor.set(LOGO_PARALLAX, LOGO_PARALLAX);
    logoBl.active = false;

    final rest = logoRestTransform(logoBl.frameWidth, logoBl.frameHeight);
    logoBl.scale.set(rest.scale, rest.scale);
    logoBl.updateHitbox();
    logoBl.y = rest.y;

    if (titleHandoff)
    {
      // 从标题页接棒：logo 已经由转场飞到落点上了，这里直接按同一位置/尺寸/动画帧落位，
      // 不再从屏幕右侧重新飞一遍。
      logoBl.x = rest.x;
      if (titleHandoffLogoFrame >= 0 && logoBl.animation.curAnim != null)
      {
        final frameCount:Int = logoBl.animation.curAnim.numFrames;
        if (frameCount > 0) logoBl.animation.curAnim.curFrame = titleHandoffLogoFrame % frameCount;
      }
      add(logoBl);
      return;
    }

    logoBl.x = FlxG.width + LOGO_OFFSCREEN_PADDING;
    add(logoBl);

    FlxTween.tween(logoBl, {x: rest.x}, 0.7, {ease: FlxEase.backOut});
  }

  /**
   * logo 静止时应该停在的 X（右边缘留 `LOGO_RIGHT_MARGIN`）。
   */
  function logoTargetX():Float
  {
    if (logoBl == null) return FlxG.width;
    return FlxG.width - LOGO_RIGHT_MARGIN - logoBl.width;
  }

  /**
   * 每拍让 logo 从头播一遍 bump 动画（图集一共 15 帧，24fps 下约 0.6s，正好跨一个拍）。
   */
  function beatLogo():Void
  {
    if (logoBl == null || logoBl.animation.curAnim == null) return;
    logoBl.animation.play('bump', true);
  }

  /**
   * 每拍给整列菜单项一个细微的缩放脉冲（source-nf 里是 0.63 → 0.6 的回落）。
   *
   * 这里只**置一个系数**，真正的 `scale` 写入统一在 {@link updateMenuScale} 里做。
   * 老实现是「每拍 cancel 掉该对象的 scale 补间、直接置峰值、再 tween 回基准」，
   * 结果和选中放大的补间抢同一个 `scale`：选中瞬间刚好踩到拍子，缩放会先跳到峰值再被
   * cancel 掉，看起来就是「卡一下」。乘法模型下两者可以共存，也不会有补间被清掉的问题。
   */
  function beatMenuItems():Void
  {
    if (menuItems == null || !canInteract) return;

    final level:Int = Preferences.menuBumpIntensity;
    if (level <= 0) return;

    beatPulse = level >= 3 ? 1.055 : (level == 2 ? 1.035 : 1.02);
  }

  /**
   * 每帧把 `基础缩放 × 选中系数 × 节拍脉冲` 写进每个菜单项的 `scale`。
   *
   * 帧率无关：两个系数都用 `1 - exp(-elapsed / tau)` 收敛，144Hz 与 60Hz 下观感一致。
   * 正在「飞入屏幕中心」的那一项跳过——`MenuListItem.flyToCenterAndAccept()` 自己在补间
   * `scale`，这里再写就是抢。
   */
  function updateMenuScale(elapsed:Float):Void
  {
    if (menuItems == null) return;

    // 选中放大：约 0.16s 到位（tau = 0.06）。
    final kSelect:Float = 1 - Math.exp(-elapsed / 0.06);
    // 节拍脉冲：约 0.24s 回落到 1.0。
    final kPulse:Float = 1 - Math.exp(-elapsed / 0.05);
    beatPulse += (1.0 - beatPulse) * kPulse;
    if (Math.abs(beatPulse - 1.0) < 0.0005) beatPulse = 1.0;

    // 聚焦收缩：确认后除飞行项外整列缩到 0（约 0.17s）。用缩放而不是 alpha，
    // 这样主菜单从头到尾没有任何半透明中间态。
    final kCollapse:Float = 1 - Math.exp(-elapsed / 0.055);
    focusCollapse += (focusCollapseTarget - focusCollapse) * kCollapse;
    if (Math.abs(focusCollapse - focusCollapseTarget) < 0.002) focusCollapse = focusCollapseTarget;

    final selectedIndex:Int = menuItems.selectedIndex;

    for (item in menuItems)
    {
      if (item == null || item == flyingItem) continue;

      final base:Float = itemBaseScale.get(item) ?? ITEM_BASE_SCALE;
      final want:Float = (item.ID == selectedIndex) ? SELECTED_SCALE : 1.0;
      final current:Float = itemSelectFactor.get(item) ?? want;

      final next:Float = Math.abs(want - current) < 0.002 ? want : current + (want - current) * kSelect;
      if (next != current) itemSelectFactor.set(item, next);

      final s:Float = base * next * beatPulse * focusCollapse;
      if (item.scale.x != s || item.scale.y != s) item.scale.set(s, s);

      // 缩到看不清时直接不画（省一批 0 缩放的绘制）。
      final wantVisible:Bool = focusCollapse > 0.02;
      if (item.visible != wantVisible) item.visible = wantVisible;
    }
  }

  /**
   * 把系数立刻拍到位并写一次 `scale`（不带过渡）。
   *
   * 用在复位路径上：`restoreMenuFocus()` / `resetMenuColumnImmediate()` 要求「同步生效」，
   * 不能等下一帧的指数逼近——万一那之前切了 State 就永远停在中间值。
   */
  function applyMenuScaleImmediate():Void
  {
    if (menuItems == null) return;

    beatPulse = 1.0;
    focusCollapse = 1.0;
    focusCollapseTarget = 1.0;
    final selectedIndex:Int = menuItems.selectedIndex;

    for (item in menuItems)
    {
      if (item == null) continue;
      final base:Float = itemBaseScale.get(item) ?? ITEM_BASE_SCALE;
      final factor:Float = (item.ID == selectedIndex) ? SELECTED_SCALE : 1.0;
      itemSelectFactor.set(item, factor);
      item.scale.set(base * factor, base * factor);
      if (!item.visible) item.visible = true;
    }
  }

  /**
   * 确认某个菜单项时的「聚焦」演出。
   *
   * 三件事：
   * 1. 除选中的那一项之外，其余菜单项和界面装饰（logo、版本底板、移动端按钮）全部收缩/推出隐藏；
   * 2. **镜头跟随选中项**：把它的 `scrollFactor` 切成 1，然后把 `FlxG.camera.scroll`
   *    缓动到「它的视觉中心正好落在屏幕正中」的位置；
   * 3. 同时把 zoom 推近到 {@link FOCUS_ZOOM}。scroll 对着它、zoom 绕着相机中心缩放，
   *    所以整个推近过程中它一直钉在画面中央并且越放越大 —— 这才是「镜头跟着选项飞进去」。
   *
   * 早先的写法是让精灵自己 tween 到 `FlxG.width / 2 - width / 2`，但菜单项 `scrollFactor = 0`，
   * 屏幕位置完全由「zoom 绕画面中心缩放」决定：zoom 一涨，它在世界里的偏移就被放大，
   * 看起来是「先被甩到屏幕左边、再一路扫回正中」，镜头完全没有跟随感。
   *
   * zoom 不能直接 tween `FlxG.camera.zoom`：`MenuBump` 每帧都会把它重写成
   * 「基准值 + 节拍脉冲」，直接 tween 会被下一帧顶掉。这里改的是基准值 `menuBumpBaseZoom`。
   */
  function focusOnAcceptedItem(item:MenuListItem):Void
  {
    final duration:Float = FOCUS_HIDE_DURATION;

    // 菜单项：不是淡出，而是**缩到 0**（`updateMenuScale()` 每帧乘 `focusCollapse`）。
    // 主菜单不使用不透明度，所以这里只改系数，不碰 alpha。
    focusCollapseTarget = 0.0;

    // 「更多」左侧那个图标是独立 sprite（不参与 `menuItems` 的缩放），这里跟着藏。
    // 它的位置由 `positionMoreIcon()` 按菜单项算，而菜单项正在缩到 0 —— 不藏的话
    // 会留一个孤零零的图标在屏幕左边。
    if (moreIcon != null && moreIcon.visible) moreIcon.visible = false;

    // 装饰（logo / 版本底板 / 水印）：往左推出屏幕，同样不用 alpha。
    // 它们的 x 在 `create()` 里定，第一次记录就是基准值。
    for (element in menuChrome())
    {
      if (!chromeBaseX.exists(element)) chromeBaseX.set(element, element.x);
      final baseX:Null<Float> = chromeBaseX.get(element);
      FlxTween.globalManager.cancelTweensOf(element);
      if (baseX != null) element.x = baseX;
      FlxTween.tween(element, {x: element.x - FlxG.width * 0.7}, duration, {ease: FlxEase.quadIn});
    }

    // ---- 镜头跟随 ----
    // 飞行项改成响应相机滚动（其余项保持 0，仍然「贴在屏幕上」）。切换这一下要先把视差
    // 残留清零：此时 `canInteract` 已经为 false，视差本身正在收敛到 0，直接清掉不会有跳变，
    // 但不清的话 scrollFactor 刚变 1 就会把 ±20px 的视差算进去，肉眼是一下小抖动。
    item.scrollFactor.set(1, 1);
    mouseCamX = 0;
    mouseCamY = 0;

    // 目标 scroll：让这一项的视觉中心正好压在画面中央。
    //
    // 「视觉中心」按两种菜单项各自的语义算 —— 它们缩放时的锚点不一样：
    // - 图集项（`AtlasMenuItem`，`centered = false`）：`origin` 在帧中心、`offset` 为 0，
    //   缩放绕帧中心 ⇒ 不论缩放多少，中心恒为 `x + width / 2`（`width` 是未缩放时的帧宽）。
    // - 文字项（`MenuListItem extends FlxText`）：`origin` 在左上角，缩放绕左上角
    //   ⇒ 中心 = `x + width * scale / 2`。
    // 判据用 `frameWidth > 0`（有图集帧就是第一种）。写错这一项，最终落点会偏几十像素，
    // 表现出来是「选项飞到了中间但稍微偏左」。
    final hasFrame:Bool = item.frameWidth > 0;
    final visualW:Float = hasFrame ? item.width : item.width * item.scale.x;
    final visualH:Float = hasFrame ? item.height : item.height * item.scale.y;
    final targetScrollX:Float = item.x + visualW * 0.5 - FlxG.width * 0.5;
    final targetScrollY:Float = item.y + visualH * 0.5 - FlxG.height * 0.5;

    focusScrollTween?.cancel();
    final scrollProxy = {x: focusScrollX, y: focusScrollY};
    focusScrollTween = FlxTween.tween(scrollProxy, {x: targetScrollX, y: targetScrollY}, FOCUS_ZOOM_DURATION, {
      ease: FlxEase.quintOut,
      onUpdate: function(_:FlxTween)
      {
        focusScrollX = scrollProxy.x;
        focusScrollY = scrollProxy.y;
      }
    });

    focusZoomTween?.cancel();

    // 用一个代理对象推 zoom 基准值：FlxTween 需要可写的字段，而 `menuBumpBaseZoom`
    // 在 MenuBump 里每帧被读走，这里只负责把它平滑地推上去。
    final proxy = {zoom: menuBumpBaseZoom};
    focusZoomTween = FlxTween.tween(proxy, {zoom: FOCUS_ZOOM}, FOCUS_ZOOM_DURATION, {
      ease: FlxEase.quintOut,
      onUpdate: function(_:FlxTween) menuBumpBaseZoom = proxy.zoom
    });
  }

  /**
   * 主菜单里「背景之外的所有东西」：跳动的 logo、版本底板与三行版本号、左下角水印。
   */
  function menuChrome():Array<FlxSprite>
  {
    var result:Array<FlxSprite> = [];

    if (logoBl != null) result.push(logoBl);
    if (versionPanel != null) result.push(versionPanel);
    if (chineseVersionText != null) result.push(chineseVersionText);
    if (versionText != null) result.push(versionText);
    if (engineVersionText != null) result.push(engineVersionText);
    if (leftWatermarkText != null) result.push(leftWatermarkText);

    return result;
  }

  /**
   * 把「正在飞入中心的菜单项」同步复位并把标记清空。
   *
   * `scrollFactor` 一定要还原成 0：确认演出为了让镜头跟随它，临时把它切成了 1。
   * 忘了还原的话，回到主菜单后这一项会跟着鼠标视差独自漂 ±20px，其它项不动 —— 看着像错位。
   */
  function clearFlyingItem():Void
  {
    final item:Null<MenuListItem> = flyingItem;
    flyingItem = null;
    if (item == null) return;

    FlxTween.globalManager.cancelTweensOf(item);
    FlxTween.globalManager.cancelTweensOf(item.scale);
    item.cameras = [FlxG.camera];
    item.scrollFactor.set(0, 0);
    item.x = MENU_LEFT_X;
    item.y = itemBaseY.get(item) ?? item.y;

    final base:Float = itemBaseScale.get(item) ?? ITEM_BASE_SCALE;
    item.scale.set(base * SELECTED_SCALE, base * SELECTED_SCALE);
  }

  /**
   * 撤销 {@link focusOnAcceptedItem}：菜单项与装饰恢复显示，镜头回到 1 倍。
   *
   * 从 Freeplay 这类子界面返回时必须调一次，否则菜单还是"只剩一项 + 镜头怼在脸上"的状态。
   *
   * **复位必须是同步的、不能只靠补间**：`FreeplayState.goBack()` 一进门就是
   * `FlxTween.globalManager.clear()`，以前「从屏幕外滑回原位」的补间撞上任何一次全局清理，
   * 菜单就永久停在「x 在屏幕外 + alpha 0」——也就是「从 Freeplay 回主菜单后选项全都不见了」。
   */
  function restoreMenuFocus():Void
  {
    focusZoomTween?.cancel();
    focusZoomTween = null;
    menuBumpBaseZoom = 1.0;
    FlxG.camera.zoom = 1.0;
    resetCamStuff();

    for (element in menuChrome())
    {
      FlxTween.globalManager.cancelTweensOf(element);
      // 装饰在聚焦演出里被推出屏幕 / 在滑出菜单列时被藏起来，这里同步还原。
      final baseX:Null<Float> = chromeBaseX.get(element);
      if (baseX != null) element.x = baseX;
      if (!element.visible) element.visible = true;
    }
    chromeBaseX = new Map<FlxSprite, Float>();

    // 只恢复可见性：位置交给下面的 `resetMenuColumnImmediate()`（它末尾会 `positionMoreIcon()`），
    // 这里此刻菜单项还是收缩后的 scale，按它算出来的位置是错的。
    if (moreIcon != null && !moreIcon.visible) moreIcon.visible = true;

    if (menuItems == null) return;

    final wasSlid:Bool = menuColumnSlid;
    menuColumnSlid = false;

    // 第一步：同步硬复位（可见 / 原位 / 正确 alpha / 正确缩放）。这一步必须生效。
    resetMenuColumnImmediate();

    if (!wasSlid) return;

    // 第二步：只做一个短距离滑入（36px）当修饰，**alpha 不参与补间**。
    // 这样即使补间半路被清掉，最坏结果也只是整列偏左 36px，仍然看得见、点得到。
    var index:Int = 0;
    for (item in menuItems)
    {
      if (item == null)
      {
        index++;
        continue;
      }

      final settleX:Float = MENU_LEFT_X;
      item.x = settleX - SLIDE_BACK_DISTANCE;
      FlxTween.tween(item, {x: settleX}, 0.26, {
        ease: FlxEase.quartOut,
        startDelay: index * 0.03,
        onComplete: function(_) item.x = settleX
      });
      index++;
    }
  }

  /**
   * 「整列看起来已经复位了」的快速判断：全部可见、alpha 不是 0、x 没被推到屏幕外面。
   *
   * 阈值 60 是留给 `restoreMenuFocus()` 那个 36px 滑入修饰的余量。
   */
  function menuColumnLooksRestored():Bool
  {
    if (menuItems == null) return false;

    for (item in menuItems)
    {
      if (item == null) continue;
      if (!item.visible) return false;
      if (item.x < MENU_LEFT_X - 60) return false;
    }

    return true;
  }

  /**
   * 把整列菜单项**同步**拉回「可见 / 原位 / 正确 alpha / 正确缩放与 y」。
   *
   * 不复用 `onMenuItemChange`：它用补间推缩放，而这里要的是「立刻生效」。
   * 缩放也不能写死 `ITEM_BASE_SCALE` —— `layoutMenuItems()` 在项太多时会整体缩小
   * （一路压到 `ITEM_MIN_SCALE`），所以先让它重算一遍，再单独给选中项补上放大。
   */
  function resetMenuColumnImmediate():Void
  {
    if (menuItems == null) return;

    final selectedIndex:Int = menuItems.selectedIndex;

    for (item in menuItems)
    {
      if (item == null) continue;
      FlxTween.globalManager.cancelTweensOf(item);
      FlxTween.globalManager.cancelTweensOf(item.scale);
      item.visible = true;
      item.x = MENU_LEFT_X;
      // **不写 alpha**。原来这里按选中态写 1.0 / 0.6，但图集项本来就有
      // `idle` / `selected` 两套帧，再乘 0.6 只会让未选中的那几项发灰
      // （看起来像「没加载完」）。选中态统一交给 `select()` / `idle()`：
      // 图集项切帧、文字项改颜色，alpha 全程保持 1.0。
      item.alpha = 1.0;
      if (item.ID == selectedIndex) item.select();
      else item.idle();
    }

    // 按当前项数重算缩放 / y（顺带刷新 `itemBaseY` / `itemBaseScale`）。
    layoutMenuItems();

    // 系数同步拍到位再写一次 scale：不能等下一帧的指数逼近。
    applyMenuScaleImmediate();

    positionMoreIcon();
  }

  /**
   * 主菜单 → Freeplay：把整列菜单项挪到屏幕左侧外面。
   *
   * 现在是**同步**的，不再滑出去：这个调用发生在 `FlatWipe.cover()` 完成之后，画面已经被
   * 帘子完全盖住，滑动过程玩家一个像素都看不到；而 Freeplay 退出时 `goBack()` 第一件事就是
   * `FlxTween.globalManager.clear()`，原来那 7 个滑出补间本来就有概率半路被清掉，把整列留在
   * 屏幕中间（返回时再撞上 `restoreMenuFocus()` 的滑入，就是「菜单错位」）。
   *
   * 返回时 `restoreMenuFocus()` 照样会读 `menuColumnSlid` 做 36px 的滑入修饰。
   */
  function slideMenuColumnOut():Void
  {
    if (menuItems == null) return;

    menuColumnSlid = true;

    for (item in menuItems)
    {
      if (item == null) continue;
      FlxTween.globalManager.cancelTweensOf(item);
      // 只移出屏幕左边界，**不动 alpha**：主菜单不该出现「半透明」这种中间态，
      // 而且这样返回时也不需要再从 0 淡回来（少一条可能被 `globalManager.clear()`
      // 掐断的补间）。此刻画面已经被帘幕完全盖住，移出屏幕的过程玩家看不到。
      item.x = MENU_LEFT_X - MENU_SLIDE_DISTANCE;
    }

    for (element in menuChrome())
    {
      FlxTween.globalManager.cancelTweensOf(element);
      // 帘子已经盖住了，直接不画；返回时 `restoreMenuFocus()` 会重新打开。
      // 不写 alpha —— 主菜单里不该出现「半透明」这种中间态。
      if (element.visible) element.visible = false;
    }

    // 「更多」左侧那个独立图标不参与 `menuItems`，得手动跟上。
    // 用**位置**跟上而不是 alpha：alpha 一改，返回时就得靠补间淡回来，
    // 而那条补间随时可能被 `globalManager.clear()` 掐掉。
    if (moreIcon != null) positionMoreIcon();
  }

  /**
   * 内容层缺失（没装 / 被关掉基础内容包）时的提示弹窗。
   *
   * 走统一的 {@link FlatDialog}：跟设置页（HaxeUI + `FlatUI`）同一套扁平视觉，也和
   * Freeplay 的歌曲设置弹窗是同一个组件。以前这里发的是 `NotificationCenter` 的 toast，
   * 但 toast 只是「浮一条消息」，玩家点完 Freeplay 还是会看到一个空界面 / 直接退出，
   * 说不清怎么回事。
   */
  function showContentMissingDialog(?title:String, ?body:String):Void
  {
    abortAcceptedItem();
    openSubState(FlatDialog.info(title ?? L10n.t('menu.ui_没有可玩内容_9bcb9e'), body ?? funkin.modding.BaseGameHandler.explainMissing()));
  }

  /**
   * 「按了确认但进不去」时把主菜单同步复位。
   *
   * `MenuList.accept()` 对所有 `flyToCenterOnAccept` 的项都会**先**把选中项飞到屏幕正中、
   * 停留 0.6s，**再**执行回调。回调里直接 `return`（比如内容缺失、或者 entry 被关掉）就会
   * 留下「那一项停在屏幕中央、其余项被淡出、镜头还推近着」的残局 —— 玩家看到的就是
   * 「主菜单有 bug，点完 Freeplay 菜单全没了」。
   *
   * 复位必须**同步**：`restoreMenuFocus()` 里已经处理过「补间被全局清理掉」的情况，
   * 这里只要保证飞行标记清空、列表脱离 busy，然后交给它。
   */
  function abortAcceptedItem():Void
  {
    clearFlyingItem();

    focusZoomTween?.cancel();
    focusZoomTween = null;
    menuBumpBaseZoom = 1.0;
    FlxG.camera.zoom = 1.0;

    if (menuItems != null)
    {
      menuItems.busy = false;
      menuItems.cancelAccept();
    }

    // 确认时的闪屏（`FlxFlicker.flicker(magenta, ...)`）可能还没播完，硬藏掉。
    magenta.visible = false;

    restoreMenuFocus();
  }

  function resetCamStuff(snap:Bool = true):Void
  {
    // 镜头平时不跟随选中项（整列固定），只做鼠标视差；这里把视差和确认演出的
    // 「跟随位移」一起归零兜底。
    // 注意不能调 snapToTarget()：flixel 的实现是无条件读 target 的坐标
    // （updateFollow() 第一行 target.getMidpoint()，不判空），target 为 null 会直接 NRE。
    mouseCamX = 0;
    mouseCamY = 0;
    focusScrollTween?.cancel();
    focusScrollTween = null;
    focusScrollX = 0;
    focusScrollY = 0;
    FlxG.camera.scroll.set(0, 0);
  }

  /**
   * 给贴着屏幕边缘的小字一点视差系数（版本号 / 水印 / 版本底板）。
   *
   * 它们默认 `scrollFactor = 1`，跟着镜头满速走；镜头一偏就会顶出屏幕边缘，
   * 所以收一档（`CHROME_PARALLAX`）。菜单项本身保持 0 —— 命中判定按屏幕坐标手算（见 `handleMouse`），
   * 不让它们动最省事。
   */
  function applyChromeParallax():Void
  {
    for (element in menuChrome())
    {
      if (element == null || element == logoBl) continue;
      element.scrollFactor.set(CHROME_PARALLAX, CHROME_PARALLAX);
    }
  }

  /**
   * 镜头跟着鼠标微微移动。
   *
   * 鼠标在屏幕中心时镜头回正；往右偏镜头右移 20px、往下偏下移 13px（二阶平滑，不抖）。
   * 不可交互时（确认演出推近、子界面打开）目标归零，免得和「推近到屏幕中心」的演出打架。
   *
   * 桌面端限定：移动端没有鼠标，`FlxG.mouse` 恒在 (0,0) 会把镜头永久顶在左上角。
   */
  function updateMouseParallax(elapsed:Float):Void
  {
    var targetX:Float = 0;
    var targetY:Float = 0;

    #if !mobile
    if (canInteract && FlxG.mouse != null)
    {
      // 鼠标在右 → 镜头往右看（scroll 减小 = 世界向右移），形成「跟着鼠标转一点」的感觉。
      final nx:Float = FlxG.mouse.x / Math.max(1, FlxG.width) - 0.5;
      final ny:Float = FlxG.mouse.y / Math.max(1, FlxG.height) - 0.5;

      targetX = -nx * MOUSE_PARALLAX_X * 2;
      targetY = -ny * MOUSE_PARALLAX_Y * 2;
    }
    #end

    final k:Float = 1 - Math.exp(-elapsed * MOUSE_PARALLAX_RATE);

    mouseCamX += (targetX - mouseCamX) * k;
    mouseCamY += (targetY - mouseCamY) * k;

    // 吸附：差不到 0.02px 就写死目标，省得永远差一点点。
    if (Math.abs(targetX - mouseCamX) < 0.02) mouseCamX = targetX;
    if (Math.abs(targetY - mouseCamY) < 0.02) mouseCamY = targetY;

    // 确认演出时还要叠上「镜头跟随选中项」的那一段位移（`focusScroll*` 由补间推进）。
    FlxG.camera.scroll.set(mouseCamX + focusScrollX, mouseCamY + focusScrollY);
  }

  function createMenuItem(name:String, atlas:String, callback:Void->Void, fireInstantly:Bool = false):Null<AtlasMenuItem>
  {
    if (menuItems == null) return null;

    var item:AtlasMenuItem = new AtlasMenuItem(name, Paths.getSparrowAtlas(atlas), callback);
    item.fireInstantly = fireInstantly;
    item.ID = menuItems.length;
    item.scrollFactor.set();

    // 左对齐布局：不做 origin 居中，x 直接是左边缘。
    item.centered = false;
    item.changeAnim('idle');
    menuItems.addItem(name, item);
    return item;
  }

  /**
   * 没有图集美术字的菜单项回退：VCR 中文描边文字，视觉上跟在图集项后面也协调。
   * 选中/未选中沿用 MenuListItem 的 alpha 机制（0.6 / 1.0）。
   */
  function createTextMenuItem(name:String, label:String, callback:Void->Void):Null<MenuListItem>
  {
    if (menuItems == null) return null;

    var item:MenuListItem = new MenuListItem(0, 0, label, callback);
    item.setFormat(Paths.uiFont(), 38, FlxColor.WHITE, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    item.borderSize = 3;
    item.ID = menuItems.length;
    item.scrollFactor.set();
    // 主菜单不用不透明度表达选中：未选中的项保持 100% 不透明，改用文字深浅区分。
    item.useAlphaDim = false;
    item.idle();
    menuItems.addItem(name, item);
    return item;
  }

  /**
   * 建「更多」项左侧的图标。
   *
   * 图标是独立 sprite（不随菜单项飞入中心，也不参与 `menuItems` 的输入），
   * 只跟着 `moreItem` 的视觉位置与 alpha 走。
   */
  function createMoreIcon():Void
  {
    if (moreItem == null) return;

    moreIcon = funkin.ui.publicui.PublicUiIcons.sprite('more', funkin.ui.publicui.PublicUiIcons.DEFAULT_COLOR, MORE_ICON_SIZE);
    if (moreIcon == null) return;

    // 必须和菜单项一样固定在屏幕上：`positionMoreIcon()` 每帧按菜单项的**世界坐标**贴过去，
    // 而菜单项 `scrollFactor = 0`。图标若保持 1，镜头一偏就会和它左边那个「更多」错开。
    moreIcon.scrollFactor.set(0, 0);
    // 压在菜单项之上（`add(menuItems)` 在前）。
    add(moreIcon);
    positionMoreIcon();
  }

  /**
   * 把「更多」图标贴到菜单项左侧。
   *
   * `FlxSprite` 的 `x/width` 不含 `scale`，而菜单项是绕**中心**缩放的（`origin` 默认居中），
   * 所以视觉左边缘是 `x + width * (1 - scale) / 2`，纵向同理取视觉高度去居中。
   */
  function positionMoreIcon():Void
  {
    if (moreIcon == null || moreItem == null) return;

    final visualLeft:Float = moreItem.x + moreItem.width * (1 - moreItem.scale.x) * 0.5;
    final visualTop:Float = moreItem.y + moreItem.height * (1 - moreItem.scale.y) * 0.5;
    final visualHeight:Float = moreItem.height * moreItem.scale.y;

    moreIcon.x = visualLeft - moreIcon.width - MORE_ICON_GAP;
    moreIcon.y = visualTop + (visualHeight - moreIcon.height) * 0.5;
    // 项的 alpha 就是选中状态（0.6 / 1.0），图标跟着一起亮暗。
    moreIcon.alpha = moreItem.alpha;
  }

  /**
   * 侧边栏里那几项低频入口。
   *
   * 图标全部来自 `assets/preload/images/publicui/`：`themes` 油漆桶 = 个性化，
   * `mods` 网格 = 模组管理，`modsdown` 袋子 = 在线下载，`keys` 键盘 = 虚拟按键。
   * 「汉化名单」没有对应素材，`icon` 传空串 —— 这一行只写字，但仍然缩进到图标列之后保持对齐。
   */
  function buildSidebarEntries():Array<SidebarEntry>
  {
    final list:Array<SidebarEntry> = [];

    // 个性化：用模组素材替换菜单背景 / 暂停曲 / BF、GF，独立一页、每项带预览。
    list.push({
      icon: 'themes',
      label: L10n.t('menu.ui_个性化_45b21b'),
      callback: function() startExitState(() -> new funkin.ui.personalization.PersonalizationState())
    });

    // mods 图集（mainmenu/mods.png）在资源里不存在，一直是文字项。
    list.push({
      icon: 'mods',
      label: L10n.t('menu.ui_模组_b58ac8'),
      callback: function()
      {
        if (funkin.system.PsychSourceRuntime.openModsMenu(() -> new funkin.ui.mainmenu.MainMenuState())) return;
        if (funkin.system.CneRuntime.openModsMenu(() -> new funkin.ui.mainmenu.MainMenuState())) return;
        startExitState(() -> new funkin.ui.mods.ModsMenu());
      }
    });

    // 在线模组浏览器：连 GameBanana 搜、下、解包到 mods/ 一条龙。
    list.push({
      icon: 'modsdown',
      label: L10n.t('menu.ui_模组下载_4a2487'),
      callback: function() startExitState(() -> new funkin.ui.mods.browser.ModBrowserState())
    });

    // 虚拟按键（自定义触屏按键）入口。设置在浮层里，关掉就回到主菜单。
    #if (mobile || virtual_controls)
    list.push({
      icon: 'keys',
      label: L10n.t('menu.ui_虚拟按键_ab6a07'),
      callback: function()
      {
        final editor:funkin.ui.options.CustomControlsSubState = new funkin.ui.options.CustomControlsSubState();
        editor.returnLabel = L10n.t('menu.ui_返回主菜单_5fd6a5');
        // 侧边栏刚关掉就立刻 openSubState 会被 flixel 的「同一帧只认一个子状态」吃掉，
        // 推一帧再开。
        FlxTimer.wait(0.06, () -> openSubState(editor));
      }
    });
    #end

    // 汉化组名单：没有专属图集美术字，与 credits 共用图集又会视觉重复，所以一直是文字项。
    // `publicui/` 里暂时也没有对应素材 —— 以后往里丢一张 `credits.png` 就自动带上图标。
    list.push({
      icon: funkin.ui.publicui.PublicUiIcons.exists('credits') ? 'credits' : '',
      label: L10n.t('menu.ui_汉化名单_aff6ad'),
      callback: function() startExitState(() -> new funkin.ui.cncredits.Creditscn())
    });

    // 直接进入 Psych / Codename 源码界面：预加载后端后在当前界面上覆盖过渡，不必先改全局引擎重启。
    if (funkin.system.PsychSourceRuntime.canOpenSourceMenu())
    {
      list.push({
        icon: 'themes',
        label: '进入 Psych Source 界面',
        callback: function()
        {
          funkin.system.PsychSourceRuntime.openSourceMenu(() -> new funkin.ui.mainmenu.MainMenuState());
        }
      });
    }
    if (funkin.system.CneRuntime.canOpenSourceMenu())
    {
      list.push({
        icon: 'mods',
        label: '进入 Codename Source 界面',
        callback: function()
        {
          funkin.system.CneRuntime.openSourceMenu(() -> new funkin.ui.mainmenu.MainMenuState());
        }
      });
    }

    return list;
  }

  /**
   * 打开「更多」侧边栏。
   *
   * 侧边栏是 `FlxSubState`，父状态（本 State）会被暂停但继续绘制，滑入时能看到底下的菜单。
   */
  function openMoreSidebar():Void
  {
    Cursor.show();
    openSubState(new MoreSidebar(buildSidebarEntries()));
  }

  var buttonGrp:Array<FlxSprite> = [];

  /** 「更多」菜单项：它不飞入中心，而是打开侧边栏。 */
  var moreItem:Null<MenuListItem> = null;

  /**
   * 「更多」左侧的 `publicui/more.png` 图标。
   *
   * `MenuListItem` 是 `FlxText`，装不下子精灵，所以图标只能作为独立 sprite 叠在菜单项旁边，
   * 位置由 {@link positionMoreIcon} 按菜单项的「视觉矩形」反算出来（项会绕中心缩放）。
   */
  var moreIcon:Null<FlxSprite> = null;

  /** 「更多」项图标与文字的间距。 */
  static inline final MORE_ICON_SIZE:Float = 30;
  static inline final MORE_ICON_GAP:Float = 12;

  function createMenuButtion(name:String, atlas:String, callback:Void->Void):Void
  {
    var item:FunkinButton = new FunkinButton(Math.round(FlxG.width * 0.8), Math.round(FlxG.height * 0.7));
    item.makeGraphic(250, 250, FlxColor.BLUE);
    item.onDown.add(callback);
    buttonGrp.push(item);
  }

  override function closeSubState():Void
  {
    magenta.visible = false;

    final closing:Null<FlxSubState> = subState;

    // when we are in Transition (fade in on new FlxState) we don't really care about substate closing
    // this fixes issue when Entering w/ fade -> interacting -> fade ends, so it transitions to Idle on our substate end here
    if (!(closing is flixel.addons.transition.Transition))
    {
      uiStateMachine.transition(Idle);
    }

    super.closeSubState();

    // 兜底复位：`subStateClosed` 里的那套还原（飞行项归位 + 菜单重新显示）只要被任何异常
    // 打断一次，主菜单就会永久停在「整列消失 / 只剩一项」的状态。这里按标记判断一次，
    // 已经还原过就跳过（标记都清了），不会重复触发、也不会打断滑入动画。
    if (menuColumnSlid || flyingItem != null)
    {
      clearFlyingItem();
      restoreMenuFocus();
    }

    if (Std.isOfType(closing, FreeplayState))
    {
      // 兜底：进 Freeplay 的帘幕若因任何原因还挂着（比如 Freeplay 在 reveal 途中崩溃退出），
      // 这里强制收掉，否则整块色板会永远盖在主菜单上。
      FlatWipe.cancel();

      // Freeplay 会同时关掉父 State 的 persistentUpdate / persistentDraw，不还回来
      // 主菜单就连节拍脉冲和输入都不再更新。
      persistentUpdate = true;
      persistentDraw = true;
      FlxG.camera.zoom = 1.0;
      resetCamStuff();
      Cursor.show();

      // Freeplay 退场时会把 `FlxTween` 全局表清空（`goBack()` 一进门就 clear），
      // 万一还原没生效（补间被清掉 / `subStateClosed` 里抛过异常），这里检查一次
      // 「看得见 + 在屏内」，不满足才硬复位 —— 无条件复位会把刚布置好的滑入修饰也取消掉。
      if (menuItems != null && !menuColumnLooksRestored()) resetMenuColumnImmediate();

      // 顺手把列表从 busy 里解放出来，否则返回后菜单看着在、点却没反应。
      if (menuItems != null)
      {
        menuItems.busy = false;
        menuItems.cancelAccept();
      }
    }
  }

  /**
   * 从标题页 logo 交接进来时的一次性入场修饰：
   * 菜单列从左侧 56px 逐项滑回原位，版本号与底板淡入。
   */
  function playTitleHandoffMenuIntro():Void
  {
    if (menuItems != null)
    {
      var index:Int = 0;
      for (item in menuItems)
      {
        if (item == null)
        {
          index++;
          continue;
        }
        final settleX:Float = MENU_LEFT_X;
        item.x = settleX - 56;
        FlxTween.tween(item, {x: settleX}, 0.26, {
          ease: FlxEase.quartOut,
          startDelay: 0.04 + index * 0.026,
          onComplete: function(_:FlxTween) item.x = settleX
        });
        index++;
      }
    }

    positionMoreIcon();

    fadeInChrome(versionPanel, 0.24, 0.10);
    fadeInChrome(chineseVersionText, 0.24, 0.10);
    fadeInChrome(versionText, 0.24, 0.10);
    fadeInChrome(engineVersionText, 0.24, 0.10);
  }

  function fadeInChrome(element:Null<FlxSprite>, duration:Float, delay:Float):Void
  {
    if (element == null) return;
    final targetAlpha:Float = element.alpha;
    if (targetAlpha <= 0) return;
    element.alpha = 0;
    FlxTween.tween(element, {alpha: targetAlpha}, duration, {ease: FlxEase.quadOut, startDelay: delay});
  }

  function onMenuItemChange(selected:MenuListItem)
  {
    // 镜头固定不动（桌面/移动一致），选中反馈只改缩放。
    //
    // 缩放**不在这里**做补间：`updateMenuScale()` 每帧按「基础缩放 × 选中系数 × 节拍脉冲」
    // 重算，这里什么都不用写。以前这里对每个 item 的 `scale` 建补间，每换一次选中就新建
    // 7 条，还要先 cancel 同一个属性上的旧补间（其中包含节拍脉冲那批），一次换选就产生
    // 十几条一次性补间对象——高频上下翻歌单时 GC 抖动明显，观感上就是「翻菜单不跟手」。
    if (menuItems == null) return;

    // 换选/点按给一下短脉冲：`MenuList` 里原来对 `item.scale` 建的「弹一下」补间会被
    // `updateMenuScale()` 每帧覆盖（见那边的注释），反馈统一走这个乘法系数。
    // 取 `max`，别把节拍刚打出来的大脉冲压小。
    if (canInteract) beatPulse = Math.max(beatPulse, 1.03);

    // 缩放一变，「更多」图标的对齐位置就得跟着重算。
    positionMoreIcon();
  }

  /**
   * 纵向布局：每项统一缩到 ITEM_BASE_SCALE，再按各自实际（缩放后）高度流式堆叠，
   * 相邻项边缘留 ITEM_GAP 空隙，整列在「顶部留白 ~ 版本底板上沿」之间垂直居中。
   * 图集帧高差异大（94~145px），固定中心距会让高帧项贴脸，流式堆叠才能保证间隙一致。
   *
   * 两个细节：
   * 1) `FlxSprite.height` 是帧高，不含 `scale`，直接拿它堆叠会把整列算得比实际高一截，
   *    最后一项被推出屏幕 —— 所以这里乘上 ITEM_BASE_SCALE 用真实占位高度。
   * 2) 项多到放不下时先压缩空隙（最低 ITEM_MIN_GAP），再整体居中，保证整列既不压住
   *    左下角的版本底板，也不会有一头被裁掉。
   */
  function layoutMenuItems():Void
  {
    if (menuItems == null) return;

    // 第一遍只取"未缩放高度"。FlxSprite 的 `height` 是 hitbox 尺寸，不随 `scale` 变，
    // 所以先量再定缩放，不会出现重复乘法。
    var baseHeights:Array<Float> = [];
    var totalBase:Float = 0;

    for (item in menuItems)
    {
      if (item == null) continue;
      baseHeights.push(item.height);
      totalBase += item.height;
    }

    var count:Int = baseHeights.length;
    if (count == 0) return;

    var available:Float = FlxG.height - ITEM_BOTTOM_RESERVED - ITEM_TOP_MARGIN;

    // 汉化版比原版多三项（汉化名单 / 模组 / 模组下载）。空隙压到 ITEM_MIN_GAP 还放不下时，
    // 继续整体缩小，而不是让最后一项压到左下角的版本底板上。
    var scale:Float = ITEM_BASE_SCALE;
    while (scale > ITEM_MIN_SCALE && totalBase * scale + ITEM_MIN_GAP * (count - 1) > available)
    {
      scale -= 0.02;
    }

    var heights:Array<Float> = [];
    var contentHeight:Float = 0;

    for (item in menuItems)
    {
      if (item == null) continue;
      // 只记「基础缩放」，实际的 `scale` 由 `updateMenuScale()` 每帧写
      // （还要乘上选中系数和节拍脉冲）。这里直接写 scale 的话，下一帧就会被覆盖回去。
      itemBaseScale.set(item, scale);
      var itemHeight:Float = item.height * scale;
      heights.push(itemHeight);
      contentHeight += itemHeight;
    }

    var gap:Float = ITEM_GAP;
    if (count > 1)
    {
      var maxGap:Float = (available - contentHeight) / (count - 1);
      gap = Math.min(ITEM_GAP, Math.max(ITEM_MIN_GAP, maxGap));
    }

    var total:Float = contentHeight + gap * (count - 1);
    var y:Float = ITEM_TOP_MARGIN + Math.max(0, (available - total) / 2);

    var index:Int = 0;
    for (item in menuItems)
    {
      if (item == null) continue;
      itemBaseY.set(item, y);
      item.y = y;
      y += heights[index] + gap;
      index++;
    }
  }

  // 这里原本是 `selectDonate()` / `selectMerch()`（`#if FEATURE_OPEN_URL`）。
  // 两个入口都没有菜单项在用了（merch 已按需求移除，donate 从未接线），整块删除。

  public function openPrompt(prompt:Prompt, onClose:Void->Void):Void
  {
    uiStateMachine.transition(Interacting);
    persistentUpdate = false;

    prompt.closeCallback = function()
    {
      // in our closeSubstate override, we set the uiStateMachine, so no need to set here
      if (onClose != null) onClose();
    }

    openSubState(prompt);
  }

  /**
   * 离开主菜单，切到别的 State（故事模式 / 设置 / 名单 / 模组 / 个性化…）。
   *
   * 转场走 {@link FlatWipe.coverState}：帘子盖满之后才 `switchState()`。这样下一个 State 的
   * 同步 `create()`（StoryMenu 要遍历全部周、ModsMenu 要扫 mods 目录、个性化要建预览网格）
   * 掉帧发生在被遮住的画面里，而不是玩家盯着旧菜单发呆。
   *
   * 原来的做法是「菜单项逐个 alpha 淡出 + logo 滑出 + `FlxTimer.wait(0.4)` 再切」：
   * 一是那 0.4 秒白等（玩家按了键却什么都进不去），二是补间可能被 `globalManager.clear()`
   * 清掉，三是切完之后还有 flixel 自己的 transOut 黑场——三层叠在一起就是「按了设置要顿一下」。
   *
   * 揭开由 `MusicBeatState.update()` 的第一帧负责（判断 `FlatWipe.isHolding()`）。
   */
  function startExitState(state:NextState):Void
  {
    if (menuItems == null) return;

    uiStateMachine.transition(Exiting);
    rememberedSelectedIndex = menuItems.selectedIndex;

    // 离开主菜单恢复"无光标"的默认。不放在 destroy() 里：flixel 切 State 时新旧
    // create/destroy 的先后顺序不定，destroy 里的 hide 可能把下一个 State 刚 show 的
    // 光标又关掉（需要鼠标的界面都会自己在 create 里 Cursor.show()）。
    Cursor.hide();

    FlatWipe.coverState(EXIT_COVER_DURATION, () ->
    {
      trace('Exiting MainMenuState...');
      // 聚焦演出（`focusOnAcceptedItem`）把镜头推近、还平移了 scroll，下一个 State 不一定会重置
      // 这两样：切场前先还原，否则故事模式/设置界面会继承一个 1.9 倍、还偏着的镜头。
      focusZoomTween?.cancel();
      focusZoomTween = null;
      menuBumpBaseZoom = 1.0;
      FlxG.camera.zoom = 1.0;
      resetCamStuff();

      // 目标如果是 `FlxTransitionableState` 子类（故事模式 / 主菜单 / 名单），它自己的
      // 黑场淡入会叠在帘幕扫出下面（黑场画在主相机上，帘幕画在 stage 上，后者在上）——
      // 结果就是「帘子在扫，缝里透出来的还是黑的」，所以那一趟的黑场要跳过。
      //
      // 但不能无条件设：`OptionsState` / `ModsMenu` 走的是 HaxeUI 的 `UIState`
      // （→ `FlxState`，没有 `transitionIn()`），标记不会被消费、只会漏给下一个界面，
      // 把它的黑场淡入随机吃掉——「设置界面转场很割裂」有一半是这么来的。
      // `skipTransInForNextState()` 挂在 `preStateCreate` 上，按真实类型判断。
      FlatWipe.skipTransInForNextState();
      FlatWipe.skipOutroForCurrentState();

      FlxG.switchState(state);
    });
  }

  override function beatHit():Bool
  {
    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    menuBumpBeat();
    beatLogo();
    beatMenuItems();
    return true;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    Conductor.instance.update();

    updateMenuBump(elapsed);

    // 没在跟拍（overrideMusic 之类的路径下 menuBumpEnabled 为 false）时，MenuBump 不会写 zoom，
    // 那样确认演出的推近就没有输出了，这里补一手。
    if (!menuBumpEnabled) FlxG.camera.zoom = menuBumpBaseZoom;

    // 镜头跟着鼠标微微移动（背景 / logo / 版本号按各自的 scrollFactor 形成视差；
    // 菜单项固定不动，命中判定照旧）。
    updateMouseParallax(elapsed);

    if ((FlxG.sound.music?.volume ?? 1.0) < 0.8)
    {
      FlxG.sound.music.volume += 0.5 * elapsed;
    }
    updateSongWarmup(elapsed);
    // 菜单项的缩放统一在这里写：基础缩放 × 选中系数 × 节拍脉冲（见 `updateMenuScale`）。
    updateMenuScale(elapsed);
    // 图标对齐得跟在缩放之后，否则会晚一帧。
    positionMoreIcon();
    handleInputs();
    #if FLX_MOUSE
    handleMouse();
    #end

    if (menuItems != null) menuItems.busy = !canInteract;
  }

  function handleInputs():Void
  {
    // 子状态（Freeplay / 侧边栏 / 弹窗 / Prompt）打开时，本 State 仍在 update，
    // 不拦的话返回键会直接把主菜单切走、调试热键也会在弹窗底下触发。
    if (subState != null) return;
    if (!canInteract) return;

    #if FEATURE_DEBUG_MENU
    // Open the debug menu, defaults to ` / ~
    // This includes stuff like the Chart Editor, so it should be present on all builds.
    if (controls.DEBUG_MENU)
    {
      persistentUpdate = false;
      uiStateMachine.transition(Interacting);

      // Cancel the currently flickering menu item because it's about to call a state switch
      if (menuItems != null && menuItems.busy) menuItems.cancelAccept();

      FlxG.state.openSubState(new DebugMenuSubState());
    }
    #end

    #if FEATURE_DEBUG_FUNCTIONS
    // Ctrl+Alt+Shift+P = Character Unlock screen
    // Ctrl+Alt+Shift+W = Meet requirements for Pico Unlock
    // Ctrl+Alt+Shift+M = Revoke requirements for Pico Unlock
    // Ctrl+Alt+Shift+R = Score/Rank conflict test
    // Ctrl+Alt+Shift+N = Mark all characters as not seen
    // Ctrl+Alt+Shift+E = Dump save data
    // Ctrl+Alt+Shift+L = Force crash and create a log dump

    if (InputUtil.allPressedWithDebounce([CONTROL, ALT, SHIFT, P]))
    {
      FlxG.switchState(() -> new funkin.ui.charSelect.CharacterUnlockState('pico'));
    }

    if (InputUtil.allPressedWithDebounce([CONTROL, ALT, SHIFT, W]))
    {
      FunkinSound.playOnce(Paths.sound('confirmMenu'));
      // Give the user a score of 1 point on Weekend 1 story mode (Easy difficulty).
      // This makes the level count as cleared and displays the songs in Freeplay.
      funkin.save.Save.instance.setLevelScore('weekend1', 'easy', {
        score: 1,
        tallies: {
          sick: 0,
          good: 0,
          bad: 0,
          shit: 0,
          missed: 0,
          combo: 0,
          maxCombo: 0,
          totalNotesHit: 0,
          totalNotes: 0,
        }
      });
    }

    if (InputUtil.allPressedWithDebounce([CONTROL, ALT, SHIFT, M]))
    {
      FunkinSound.playOnce(Paths.sound('confirmMenu'));
      // Give the user a score of 0 points on Weekend 1 story mode (all difficulties).
      // This makes the level count as uncleared and no longer displays the songs in Freeplay.
      for (diff in ['easy', 'normal', 'hard'])
      {
        funkin.save.Save.instance.setLevelScore('weekend1', diff, {
          score: 0,
          tallies: {
            sick: 0,
            good: 0,
            bad: 0,
            shit: 0,
            missed: 0,
            combo: 0,
            maxCombo: 0,
            totalNotesHit: 0,
            totalNotes: 0,
          }
        });
      }
    }

    if (InputUtil.allPressedWithDebounce([CONTROL, ALT, SHIFT, R]))
    {
      // Give the user a hypothetical overridden score,
      // and see if we can maintain that golden P rank.
      funkin.save.Save.instance.setSongScore('tutorial', 'easy', {
        score: 1234567,
        tallies: {
          sick: 0,
          good: 0,
          bad: 0,
          shit: 1,
          missed: 0,
          combo: 0,
          maxCombo: 0,
          totalNotesHit: 1,
          totalNotes: 10,
        }
      });
    }

    if (InputUtil.allPressedWithDebounce([CONTROL, ALT, SHIFT, N]))
    {
      @:privateAccess
      {
        funkin.save.Save.instance.data.unlocks.charactersSeen = ["bf"];
        funkin.save.Save.instance.oldChar.value = false;
      }
    }

    if (InputUtil.allPressedWithDebounce([CONTROL, ALT, SHIFT, E]))
    {
      funkin.save.Save.instance.debug_dumpSaveJsonSave();
    }
    #end

    if (controls.BACK_P) goBack();
  }

  #if FLX_MOUSE
  /**
   * 鼠标交互：悬停即选中（只在鼠标移动的那一帧判定，避免和键盘导航互相抢焦点），
   * 点击未选中项先选中再确认，点击已选中项直接确认。
   *
   * 命中用「缩放后的视觉矩形」手算，而不是 `FlxG.mouse.overlaps`：FlxSprite 的
   * `width`/`height` 不含 `scale`（本页菜单项统一缩到 0.8），直接判会把空隙也算进项里。
   * flixel 的缩放绕 origin（默认中心）进行，所以视觉左上角是
   * `x + width * (1 - scale) / 2`；相机固定 scroll=0、zoom=1，视图坐标即屏幕坐标。
   */
  function handleMouse():Void
  {
    // 弹窗打开时不要再让点击穿透到菜单项（否则点「确定」会顺手确认后面那一项）。
    if (subState != null) return;
    if (!canInteract || menuItems == null) return;

    final mx:Float = FlxG.mouse.viewX;
    final my:Float = FlxG.mouse.viewY;

    var hovered:Null<MenuListItem> = null;
    for (item in menuItems)
    {
      if (item == null || !item.available) continue;

      final left:Float = item.x + item.width * (1 - item.scale.x) / 2;
      final top:Float = item.y + item.height * (1 - item.scale.y) / 2;

      if (mx >= left && mx <= left + item.width * item.scale.x && my >= top && my <= top + item.height * item.scale.y)
      {
        hovered = item;
        break;
      }
    }

    if (hovered == null) return;

    if (menuItems.selectedIndex != hovered.ID)
    {
      // 悬停选中：只在鼠标真的动了的时候切，防止键盘选中后光标停在别的项上把焦点拽回去。
      if (FlxG.mouse.justMoved)
      {
        FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
        menuItems.selectItem(hovered.ID);
      }
    }

    // 点击确认：点在已选中的项上直接进，点在别的项上先切过去再进。
    if (FlxG.mouse.justPressed)
    {
      if (menuItems.selectedIndex != hovered.ID)
      {
        FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
        menuItems.selectItem(hovered.ID);
      }
      menuItems.accept();
    }
  }
  #end

  function goOptions():Void
  {
    trace("OPTIONS: Interact complete.");
    funkin.ui.options.OptionsState.prepareMobileEntry();
    startExitState(() -> new funkin.ui.options.OptionsState());
  }

  /**
   * 主菜单 → 标题页：logo 从右侧落点飞回标题页左上角并放大回原尺寸，
   * 主菜单背景与菜单列淡出到黑，飞完那一刻切回 `TitleState` 并接棒（沿用动画帧）。
   */
  function goBack():Void
  {
    if (goingToTitle) return;
    goingToTitle = true;

    uiStateMachine.transition(Exiting);
    rememberedSelectedIndex = menuItems?.selectedIndex ?? 0;
    FunkinSound.playOnce(Paths.sound('cancelMenu'));

    // 帘幕（进 Freeplay 的那一套）挂在主菜单上时，切 State 会连同它一起销毁。
    FlatWipe.cancel();

    Cursor.hide();

    final speed:Float = titleTransitionSpeedScale();
    final logoReady:Bool = logoBl != null && logoBl.exists && logoBl.visible && logoBl.frameWidth > 0;

    // 「转场速度 = 关」或 logo 不可用：直接切回标题页。
    if (speed <= 0 || !logoReady)
    {
      switchToTitle();
      return;
    }

    // 冻结主菜单镜头（节拍跳动 / 鼠标视差），保证 logo 坐标与标题页 1:1 对齐。
    menuBumpEnabled = false;
    menuBumpBaseZoom = 1.0;
    FlxG.camera.zoom = 1.0;
    resetCamStuff();

    final flightDur:Float = 0.66 * speed;
    final fadeDur:Float = 0.30 * speed;

    // 菜单列与界面装饰淡出（logo 单独飞回去，不跟着淡）。
    if (menuItems != null)
    {
      for (item in menuItems)
      {
        if (item == null) continue;
        FlxTween.tween(item, {alpha: 0}, fadeDur, {ease: FlxEase.quadIn});
      }
    }
    for (element in menuChrome())
    {
      if (element == null || element == logoBl) continue;
      FlxTween.tween(element, {alpha: 0}, fadeDur, {ease: FlxEase.quadIn});
    }

    // 背景淡到黑，露出标题页的纯黑底。
    if (bg != null) FlxTween.tween(bg, {alpha: 0}, flightDur, {ease: FlxEase.quadInOut});
    if (magenta != null) magenta.visible = false;

    // 缩放锚点改到左上角（当前缩放下的视觉位置不变，见 `getGraphicBounds` 公式），
    // 这样往返两个方向的缩放都以左上角为准，落点才会和标题页 logo 完全一致。
    final flyingLogo:Null<FlxSprite> = logoBl;
    if (flyingLogo == null)
    {
      switchToTitle();
      return;
    }
    flyingLogo.origin.set(0, 0);
    flyingLogo.offset.set(0, 0);

    final dest = TitleState.titleLogoRestTransform();
    FlxTween.tween(flyingLogo, {x: dest.x, y: dest.y, "scale.x": dest.scale, "scale.y": dest.scale}, flightDur, {
      ease: FlxEase.cubeInOut,
      onComplete: function(_:FlxTween)
      {
        final frame:Int = (flyingLogo.animation != null && flyingLogo.animation.curAnim != null) ? flyingLogo.animation.curAnim.curFrame : -1;
        TitleState.prepareLogoHandoff(frame);
        switchToTitle();
      }
    });
  }

  /** 切回标题页（跳过默认黑场转场；标题页会消费 logo 交接标记直接接棒）。 */
  function switchToTitle():Void
  {
    SwitchCurtain.switchStateClean(() -> new TitleState());
  }

  static function titleTransitionSpeedScale():Float
  {
    return switch (Preferences.transitionSpeed)
    {
      case 'Off': 0.0;
      case 'Fast': 0.65;
      case 'Slow': 1.4;
      default: 1.0;
    };
  }
}
