package funkin.ui.flat;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxRect;
import funkin.Paths;
import haxe.ui.components.Button;
import haxe.ui.components.Image;
import haxe.ui.components.Label;
import haxe.ui.constants.ScaleMode;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.core.Component;
import openfl.display.BitmapData;
import openfl.geom.Matrix;

/**
 * 平面化 UI 的配色、尺寸与控件工厂。
 *
 * 这里只放「纯色 + 圆角」的零件，不带任何渐变、阴影、描边 —— haxeui 自带主题的立体感
 * 全部来自渐变背景与多层描边，逐项覆盖既繁琐又容易漏，所以设置、Mod 等界面统一改为
 * 从这套零件拼装。
 *
 * 所有方法都是静态的，任何 `UIState`（包括 mod 注册的设置页）都能直接调用，不需要继承。
 */
class FlatUI
{
  // ---- 配色：只有一档强调色 + 三档灰 ----
  //
  // 这些是 **运行期可变** 的：`setTheme()` 会在亮/暗两套调色板之间整体切换，所以必须是
  // `var` 而不是 `inline final`。代价是它们不能出现在默认参数里（Haxe 要求默认值编译期
  // 常量），所以下面那些带颜色默认值的方法都改成了「传 -1 表示用当前主题色」。
  /// 强调色（选中行、滑块已走部分、主按钮）。Win11 深色高亮蓝。
  public static var ACCENT:Int = 0x4CC2FF;
  /// 强调色的低饱和版本，用于选中行底色。
  public static var ACCENT_SOFT:Int = 0x26343D;
  /// 整屏暗底（配合 backgroundOpacity 压住背景图）。
  public static var BG:Int = 0x202020;
  /// 页面大面板（Win11 卡片）。比行暗一档，行才会「浮」出来。
  public static var PANEL:Int = 0x272727;
  /// 单行 / 单卡的底色。**必须和 PANEL 拉开差距**，同色会让整页糊成一片。
  public static var ROW:Int = 0x333333;
  public static var ROW_HOVER:Int = 0x3E3E3E;
  /// 比 ROW 更亮一档，用于按钮与图标底座。
  public static var RAISED:Int = 0x3A3A3A;
  public static var DIVIDER:Int = 0x404040;
  public static var TRACK:Int = 0x3A3A3A;
  public static var THUMB:Int = 0x8A8A8A;

  public static var TEXT:Int = 0xFFFFFF;
  public static var TEXT_BODY:Int = 0xE6E6E6;
  public static var TEXT_DIM:Int = 0xA0A0A0;

  /**
   * 当前是不是暗色主题。
   *
   * 默认 `true`（本项目一直以来的观感），`setTheme(false)` 切到亮色。
   */
  public static var isDark(default, null):Bool = true;

  /**
   * 主题版本号。每次 `setTheme()` 改变主题就 +1。
   *
   * 界面是在 `create()` 里一次性按当前配色搭出来的，切主题后旧界面上的颜色是**烤死**在
   * `customStyle` 里的，光改静态变量不会自己变。调用方可以记住这个号，发现变了就重建
   * （见 `OptionsState` 的主题行）。
   */
  public static var revision(default, null):Int = 0;

  /**
   * 把设置界面的强调色换成玩家自选的主题色。
   *
   * 与整套 `setTheme` 分开：主题切换时会顺带重写 ACCENT，所以调用顺序必须是
   * 「先 setTheme、再 setAccent」。只改两个色值并推进 `revision`，控件重建由调用方负责。
   */
  public static function setAccent(value:Int):Void
  {
    if (value == ACCENT) return;

    ACCENT = value;
    // 柔和版：把主题色压暗一档，用于选中行背景等大块低对比场景。
    ACCENT_SOFT = blend(ACCENT, isDark ? BG : PANEL, 0.72);
    revision++;
  }

  /**
   * 把 `color` 朝 `base` 方向混合 `amount`（0..1），结果取整。
   */
  static function blend(color:Int, base:Int, amount:Float):Int
  {
    var r:Int = Std.int(((color >> 16) & 0xFF) * (1 - amount) + ((base >> 16) & 0xFF) * amount);
    var g:Int = Std.int(((color >> 8) & 0xFF) * (1 - amount) + ((base >> 8) & 0xFF) * amount);
    var b:Int = Std.int((color & 0xFF) * (1 - amount) + (base & 0xFF) * amount);
    return (0xFF << 24) | (r << 16) | (g << 8) | b;
  }

  /**
   * 切换整套配色。
   *
   * 亮色不是把暗色简单取反：白底上要压住对比度，正文用近黑（0x14…）而不是纯黑，行底色比
   * 面板**深**一档（暗色主题里是**浅**一档），这样层次才反过来。
   *
   * 只改本类的静态字段，不碰任何已存在的控件 —— 重建由调用方负责（`revision` 就是给它的信号）。
   */
  public static function setTheme(dark:Bool):Void
  {
    if (dark == isDark && revision > 0) return;

    isDark = dark;
    revision++;

    if (dark)
    {
      // Win11 深色：窗口 #202020、卡片 #2B2B2B、悬停 #333333、描边 #3A3A3A，
      // 强调色用深色主题的高亮蓝 #4CC2FF。
      ACCENT = 0x4CC2FF;
      ACCENT_SOFT = 0x26343D;
      BG = 0x202020;
      // 面板比行暗一档：行要能从面板上「浮」出来（同色会糊成一片）。
      PANEL = 0x272727;
      ROW = 0x333333;
      ROW_HOVER = 0x3E3E3E;
      RAISED = 0x3A3A3A;
      DIVIDER = 0x404040;
      TRACK = 0x3A3A3A;
      THUMB = 0x8A8A8A;

      TEXT = 0xFFFFFF;
      TEXT_BODY = 0xE6E6E6;
      TEXT_DIM = 0xA0A0A0;
    }
    else
    {
      // Win11 浅色：底 #F3F3F3、卡片 #FFFFFF、悬停 #F0F0F0、描边 #E5E5E5。
      ACCENT = 0x0067C0;
      ACCENT_SOFT = 0xE5F1FB;
      BG = 0xF3F3F3;
      PANEL = 0xFFFFFF;
      // 行与卡片同色，靠 1px 分隔线区分（Win11 列表就是这样）。
      ROW = 0xFFFFFF;
      ROW_HOVER = 0xF0F0F0;
      RAISED = 0xEBEBEB;
      DIVIDER = 0xE5E5E5;
      TRACK = 0xE5E5E5;
      THUMB = 0x8A8A8A;

      TEXT = 0x1B1B1B;
      TEXT_BODY = 0x3B3B3B;
      TEXT_DIM = 0x6E6E6E;
    }
  }

  /**
   * 把「设置里的主题」应用到两套 UI 上：
   * - `FlatUI` 自己的调色板（`setTheme`）；
   * - HaxeUI 自带主题（暗色 `dark` / 亮色 `default`）。
   *
   * 两处必须一起换，否则会出现「面板变白、里面的开关还是黑的」这种半截效果。
   * 存档还没加载时 `Preferences.uiTheme` 会退回 `Dark`，所以启动早期调用是安全的，
   * 存档就绪后再调一次即可（`InitState` 里会调）。
   */
  public static function applyThemePreference():Void
  {
    var light:Bool = funkin.Preferences.isLightTheme();

    #if FEATURE_HAXEUI
    try
    {
      haxe.ui.Toolkit.theme = light ? 'default' : 'dark';
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[FlatUI] Could not switch HaxeUI theme: $e');
    }
    #end

    setTheme(!light);

    // 主题色在主题之后应用：`setTheme` 会按亮暗重写 ACCENT，后调的自选色才能压得住。
    setAccent(funkin.Preferences.accentColor);
  }

  /**
   * 把 `-1`（"没指定"）解析成当前主题色。
   */
  static inline function orDefault(value:Int, fallback:Int):Int
  {
    return value >= 0 ? value : fallback;
  }

  // ---- 尺寸 ----
  /// 侧栏项、设置行的统一视觉高度。等高等宽是滚动能「整行吸附」的前提。
  public static inline final ROW_HEIGHT:Float = 52;
  /// Win11 的列表行圆角是 4~8px：8 在缩放后的窗口里既看得出圆角，又不会显得「胶囊化」。
  public static inline final ROW_RADIUS:Float = 8;
  /// Win11 卡片的圆角固定 8px（原来是 14，偏圆）。
  public static inline final PANEL_RADIUS:Float = 8;

  public static inline final TEXT_SIZE:Int = 17;
  public static inline final DESC_SIZE:Int = 13;
  public static inline final TITLE_SIZE:Int = 21;

  /**
   * 行的说明文字是否直接显示在行里。
   *
   * 默认 `false`：说明改为鼠标悬停时的 tip（见 `FlatTip`），行内腾出来的宽度给名称和控件，
   * 这是这次扁平化的方向 —— 行里只留「这是什么」和「怎么改」，解释按需出现。
   * 想回到旧观感（说明常驻在名称右边）就改成 `true`。
   */
  public static inline final INLINE_DESC:Bool = false;

  /**
   * 全局 UI 字体（`Atlas.ttf` = MiSans Bold）。
   *
   * 传的是 **资产路径**，不是族名 —— 见 `Paths.uiFontFamily()` 的注释：HaxeUI 的
   * `AssetsImpl#getFontInternal` 只对「资产路径」这种形式做 `Assets.getFont()` 并取出真实
   * 族名；传 `'MiSans'` 反而依赖别处先注册过，时序一错就静默回退到零 CJK 的默认字体，
   * 中文全变方块。
   *
   * 文件名里的 `Bold` 属于这款字体自带的字重，不需要再叠 `fontBold`。
   */
  public static inline final FONT:String = Paths.UI_FONT_PATH;

  public static function applyFont(component:Component):Void
  {
    if (component == null) return;
    component.customStyle.fontName = FONT;
  }

  /**
   * 全局补充样式：只处理 haxeui 自己弹出的那一层「浮层」。
   *
   * `DropDown` 的候选列表不是下拉框的子控件 —— `DropDown.hx#showDropDown()` 里是新建一个
   * `Box` 直接 `Screen.instance.addComponent(_wrapper)`，所以：
   *
   * 1. 它不在下拉框的子树里，`applyFont(dropDown)` 到不了它；
   * 2. `Screen` 本身不是我们建的组件，没有字体；
   * 3. 它也不会从父级继承字体（haxeui 的样式只有 CSS + `customStyle`，没有继承）。
   *
   * 结果就是弹层文本用的是 haxeui 后端的默认字体，中文全部渲染成空框/方块。这条 CSS 是
   * **兜底**：`OptionsState.addEnumRow()` 还会把字体直接烤进 itemRenderer 模板（弹层每一项
   * 都是它的克隆），那条路不经过任何样式表，更可靠 —— 这里防的是其它地方建的裸下拉框。
   *
   * 补的办法是在全局样式表里加规则，直接命中浮层与收起态的文本。要点：
   *
   * - 用独立表名 `funkincn`，不要写进 `user`：调试菜单进编辑器时会
   *   `Toolkit.styleSheet.clear("user")`，写在那里会被清掉。
   * - 必须在 `Toolkit.init()` 且主题设置完之后调用，这样这张表排在主题之后合入，
   *   `font-name` 不会被主题里的同类声明覆盖。
   * - 收起态的选中项也是 itemRenderer（`DropDownBuilder.create()` 默认塞一个
   *   `BasicItemRenderer`），主题只给它颜色不给字体，一并命中。
   * - `.textfield` 是给 `searchable` 下拉的搜索框用的，一起补上。
   *
   * 幂等：重复调用只做一次（`_stylesReady`）。
   */
  public static function initStyles():Void
  {
    if (_stylesReady) return;
    _stylesReady = true;

    // 三类文本面，逐一命中：
    // - `.dropdown-popup .label` —— 弹出列表里的候选项（BasicItemRenderer 内层的 Label）；
    // - `.dropdown .itemrenderer .label` —— 收起态显示当前选中项的 Label，主题的
    //   `.dropdown .itemrenderer .label` 只给了颜色没给字体，不补就会用默认字体渲染成空框；
    // - `.dropdown-popup .textfield` —— `searchable` 下拉的搜索框。
    //
    // 注意值是**带引号的资产路径**：`haxe.ui.styles.ValueTools.parse()` 会把成对的双/单引号
    // 剥掉变成 `VString`，所以路径里的 `/` 和 `.` 不会被当成别的值类型解析，最终仍然原样
    // 传给 `fontName`。
    var css:String = '.dropdown-popup .label, .dropdown .itemrenderer .label, .dropdown-popup .textfield { font-name: "$FONT"; }';
    haxe.ui.Toolkit.styleSheet.parse(css, 'funkincn');
  }

  static var _stylesReady:Bool = false;

  /**
   * 让组件按当前的 `customStyle` 重画。
   *
   * **不要用 `invalidateComponentStyle(true)`**（force）。这是本项目踩过的坑：force 会把组件
   * 内部的 `_style` 置成 `null`，而 haxeui-flixel 后端在创建文本显示对象时会挂一个延迟回调
   * `Toolkit.callLater(() -> applyFilters(style))`（见 `ComponentImpl.createTextDisplay`），
   * 这个回调在下一帧读 `style` 且**不判空**。只要中间有一帧 `_style` 是 null，就崩在
   * `applyFilters` 的 `style.filter` 上：
   *
   * ```
   * Null Object Reference
   *   in haxe/ui/backend/ComponentImpl.hx#406   (style.filter)
   *   in haxe/ui/backend/ComponentImpl.hx#620   (applyFilters(style))
   *   in haxe/ui/backend/CallLaterImpl.hx#30    (Toolkit.callLater 队列)
   * ```
   *
   * 不用 force 一样能刷：`validateComponentStyle()` 每次都会重新 `buildStyleFor()` 并
   * `s.apply(customStyle)`，再与旧 `_style` 比较，不同才 `applyStyle()` —— 颜色、圆角、
   * 背景不透明度都会更新，只是省掉"先清空再重建"的那一帧空窗期。
   *
   * 另外，还没进过第一次验证的组件直接跳过：它的样式会在首次验证时按 `customStyle` 一并算出，
   * 这一刻标脏只是白排队。
   */
  public static function repaint(component:Component, recursive:Bool = false):Void
  {
    if (component == null) return;
    if (!component.isReady) return;
    component.invalidateComponentStyle(false, recursive);
  }

  /**
   * 一块纯色圆角矩形。`height` 传 0 表示由内容撑开。
   */
  public static function solid(color:Int, radius:Float = 0, width:Float = -1, height:Float = -1):Box
  {
    var box:Box = new Box();
    box.padding = 0;
    box.customStyle.backgroundColor = color;
    if (radius > 0) box.customStyle.borderRadius = radius;
    if (width >= 0) box.width = width;
    if (height >= 0) box.height = height;
    applyFont(box);
    return box;
  }

  /**
   * 面板：设置页右侧那一整块。
   *
   * `fill` 传 -1 表示用当前主题的 `PANEL`（默认参数不能引用可变静态字段，所以走哨兵值）。
   */
  public static function panel(fill:Int = -1, radius:Float = PANEL_RADIUS):Box
  {
    var box:Box = solid(orDefault(fill, PANEL), radius);
    box.percentWidth = 100;
    box.percentHeight = 100;
    return box;
  }

  /**
   * 页面淡入。
   *
   * HaxeUI 的 `Component.fadeIn()` 是基于 `opacity` 的过渡；如果组件已经是 1，它会直接跳过
   * （见 haxeui-core `Component.fadeIn` 开头那个 `if (opacity == 1) return`），所以这里先压到 0
   * 再交给它。动画期间页面照常可以操作，不做输入锁。
   */
  public static function fadeIn(component:Component, ?show:Bool = true):Void
  {
    if (component == null) return;

    component.opacity = 0;
    component.fadeIn(null, show);
  }

  /**
   * 一行设置的底板：深一档的圆角块，行与行之间留 4px 缝（缝由 `FlatScroll` 的槽高提供）。
   */
  public static function row(fill:Int = -1, radius:Float = ROW_RADIUS):Box
  {
    var box:Box = solid(orDefault(fill, ROW), radius);
    box.percentWidth = 100;
    box.height = ROW_HEIGHT;
    return box;
  }

  /**
   * 平面按钮：纯色底 + 圆角，没有渐变、没有描边、没有按下位移。
   *
   * 主题的 `.button` 用 `background: A B vertical` 声明了渐变，只覆盖 `backgroundColor`
   * 仍然会渐变回主题色，所以 `backgroundColorEnd` 必须写成同一个值。
   */
  public static function button(text:String, accent:Bool = false):Button
  {
    var fillColor:Int = accent ? ACCENT : RAISED;

    var button:Button = new Button();
    button.text = text;
    button.fontSize = 16;
    button.paddingLeft = 16;
    button.paddingRight = 16;
    button.paddingTop = 9;
    button.paddingBottom = 9;
    button.customStyle.backgroundColor = fillColor;
    button.customStyle.backgroundColorEnd = fillColor;
    button.customStyle.borderSize = 0;
    button.customStyle.borderRadius = 9;
    button.color = accent ? 0xFFFFFF : TEXT_BODY;
    applyFont(button);
    return button;
  }

  /**
   * 把 `microui/` 这套 PNG 做成 HaxeUI 能显示的 `Image`（行内徽标、过滤分片上的小图标）。
   *
   * **为什么不能直接把路径丢给 `image.resource`**：haxeui-flixel 的 `getImageInternal` 只做
   * `FlxGraphic.fromAssetKey()` —— 那是按 key 查**内存**，不打资源库；本工程这套
   * `microui/freeplay/*.png` 走 `openfl.Assets`（安卓上资源在 APK 里，没有磁盘文件）。
   * 所以要自己取 `BitmapData`，再把 `FlxFrame` 交给 `resource`（`Variant.@:from fromImageData`）。
   *
   * 三件必做的事：
   * - **先缩后显示**：`BitmapData.draw(..., smoothing)` 缩到目标尺寸，别让渲染期重采样（手机上糊/锯齿）；
   * - **`persist = true`**：`purgeTextureCache()` 会回收没人引用的贴图，不钉住第二次进界面图就没了；
   * - **按「资源 + 尺寸」缓存帧**：列表每次重建都会问几十遍，逐次解码又慢又涨贴图。
   *
   * @param assetKey 相对 `microui/` 的路径（例如 `freeplay/lua_colored`），不带 `.png`。
   * @param size 显示边长（正方形）。
   * @return 素材缺失时返回 `null`，调用方自行降级（例如退回单字母）。
   */
  public static function icon(assetKey:String, size:Int):Null<Image>
  {
    if (assetKey == null || assetKey.length == 0 || size <= 0) return null;

    final frame:Null<FlxFrame> = iconFrame(assetKey, size);
    if (frame == null) return null;

    final image:Image = new Image();
    image.resource = frame;
    image.width = size;
    image.height = size;
    // 已经是正方形，`FIT_INSIDE` 只是防止外层布局压扁时图变形（没有 `FIT` 这个值）。
    image.scaleMode = ScaleMode.FIT_INSIDE;
    return image;
  }

  /** 已缩放到目标尺寸的图标帧，按「资源 + 尺寸」缓存。 */
  static var iconFrames:Map<String, FlxFrame> = new Map<String, FlxFrame>();

  static function iconFrame(assetKey:String, size:Int):Null<FlxFrame>
  {
    final cacheKey:String = '$assetKey:$size';
    final cached:Null<FlxFrame> = iconFrames.get(cacheKey);
    if (cached != null) return cached;

    try
    {
      final asset:String = Paths.image('microui/$assetKey');
      if (!openfl.Assets.exists(asset))
      {
        trace(' WARNING '.warning() + '[FlatUI] 缺少素材 $asset');
        return null;
      }

      final source:Null<BitmapData> = openfl.Assets.getBitmapData(asset);
      if (source == null || source.width <= 0 || source.height <= 0) return null;

      final scaled:BitmapData = new BitmapData(size, size, true, 0x00000000);
      scaled.draw(source, new Matrix(size / source.width, 0, 0, size / source.height), null, null, null, true);

      final graphic:Null<FlxGraphic> = FlxG.bitmap.add(scaled, false, 'flatui-icon:$cacheKey');
      // 缓存里可能留着上一次被回收过的壳子：那上面没有可用位图。
      if (graphic == null || graphic.isDestroyed || graphic.bitmap == null) return null;
      graphic.persist = true;
      graphic.destroyOnNoUse = false;

      // **不要用 `graphic.imageFrame.frame`。** `FlxG.bitmap` 命中同一个 key 时给回的是旧的
      // `FlxGraphic`，它上面那个 `FlxImageFrame` 里的 `frame`（一个 `FlxRect`）可能已经被回收
      // 池置成 null；HaxeUI 的 `AssetsImpl.imageInfoFromImageData()` 第一行就是
      // `Std.int(imageData.frame.width)` ⇒ Null Object Reference。
      // 症状：一进 `SongScriptSelectState`（或任何带图标的行）整局崩在
      // `haxe/ui/backend/AssetsImpl.hx#96`，界面上一个图标都看不到。
      // 自己造帧并显式写 rect：这条路径不依赖任何缓存状态，`frame.frame` 一定非空。
      final frame:FlxFrame = new FlxFrame(graphic);
      frame.frame = FlxRect.get(0, 0, size, size);
      frame.sourceSize.set(size, size);

      if (frame.frame == null) return null;

      iconFrames.set(cacheKey, frame);
      return frame;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[FlatUI] 图标加载失败 ($assetKey): $e');
      return null;
    }
  }

  public static function caption(text:String, size:Int = TEXT_SIZE, color:Int = -1):Label
  {
    var label:Label = new Label();
    label.text = text;
    label.fontSize = size;
    label.color = orDefault(color, TEXT_BODY);
    label.verticalAlign = 'center';
    applyFont(label);
    return label;
  }

  /**
   * 区块标题：小字号、暗灰、左对齐，比正文低一级，只用来分组。
   */
  public static function sectionTitle(text:String):Label
  {
    var label:Label = caption(text, 13, TEXT_DIM);
    label.percentWidth = 100;
    label.paddingLeft = 6;
    return label;
  }

  public static function divider(color:Int = -1, opacity:Float = 0.7):Box
  {
    var line:Box = new Box();
    line.percentWidth = 100;
    line.height = 1;
    line.padding = 0;
    line.customStyle.backgroundColor = orDefault(color, DIVIDER);
    line.customStyle.backgroundOpacity = opacity;
    return line;
  }

  /**
   * 占满剩余宽度的透明填充，用于把后面的元素推到右侧。
   */
  public static function stretch():Box
  {
    var box:Box = new Box();
    box.percentWidth = 100;
    box.padding = 0;
    return box;
  }

  /**
   * 包一层薄薄的 `VBox`，把所有子控件塞进去。
   *
   * 为什么需要它：**一个父容器只装一个子容器**时，haxeui 的布局算法把子容器的
   * `percentWidth/percentHeight` 解析成"父容器内容区"，尺寸是对的；但只要往**同一个**
   * 父容器里继续 add 第二个子组件，两个 `percentWidth: 100` 的子组件就会互相拉扯，
   * 后加的那个反而可能量出 0 宽 —— 安卓上表现为"整页空白/点了没反应"。
   * 所有"一整页"的容器都用这个包一层，保证每一级只有一个百分比子节点。
   */
  public static function stack(padding:Float = 0, spacing:Float = 0):VBox
  {
    var box:VBox = new VBox();
    box.percentWidth = 100;
    box.percentHeight = 100;
    box.padding = padding;
    box.verticalSpacing = spacing;
    return box;
  }

  /**
   * 一行小字说明（可换行）。高度由内容撑开，调用方自己决定放不放得下。
   */
  public static function note(text:String, size:Int = DESC_SIZE, color:Int = -1):Label
  {
    var label:Label = caption(text, size, orDefault(color, TEXT_DIM));
    label.percentWidth = 100;
    label.wordWrap = true;
    label.verticalAlign = 'top';
    return label;
  }

  /**
   * 一行 `[名称] [描述] [控件]` 的布局骨架，返回装配好的行底板（高 `ROW_HEIGHT`）。
   *
   * `desc` 默认不进布局，而是注册成鼠标悬停时的 tip（`FlatTip`）：这样长说明不会再被
   * 挤在 26% 的宽度里截断，行内的名称和控件也能拿到更多空间。
   * 需要旧观感时把 `INLINE_DESC` 改成 `true`。
   */
  public static function settingRow(name:String, desc:String, control:Component, nameWidth:Float = 30, descWidth:Float = 30):Box
  {
    var card:Box = row();
    card.paddingLeft = 18;
    card.paddingRight = 14;

    var hasDesc:Bool = desc != '';
    if (hasDesc) FlatTip.bind(card, desc);

    var inlineDesc:Bool = INLINE_DESC && hasDesc;
    // 说明挪进 tip 后，原本留给它的那一列宽度并回名称列，避免右侧控件被推得太靠左。
    var usedNameWidth:Float = nameWidth + ((hasDesc && !inlineDesc) ? descWidth : 0);

    var line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.padding = 0;
    line.horizontalSpacing = 12;
    applyFont(line);
    card.addComponent(line);

    var nameLabel:Label = caption(name, TEXT_SIZE, TEXT_BODY);
    nameLabel.percentWidth = usedNameWidth;
    line.addComponent(nameLabel);

    if (inlineDesc)
    {
      var descLabel:Label = caption(desc, DESC_SIZE, TEXT_DIM);
      descLabel.percentWidth = descWidth;
      line.addComponent(descLabel);
    }

    // 定宽控件（开关、下拉框、按钮）不能靠 percentWidth 拉伸：给它一个撑满剩余宽度的
    // 水平宿主，前面塞一个吃满空间的透明块，把控件顶到右边缘。
    // 百分比必须加起来等于 100：HBox 不会自动收缩超额的 percentWidth，超了会把控件挤没。
    var host:HBox = new HBox();
    host.percentWidth = 100 - usedNameWidth;
    host.percentHeight = 100;
    host.padding = 0;
    applyFont(host);

    // percentWidth 已被调用方显式设置时说明它要铺满（滑块行），此时不能再插 stretch，
    // 否则两个 100% 会各分一半。
    if (control.percentWidth == null) host.addComponent(stretch());

    host.addComponent(control);
    line.addComponent(host);

    control.verticalAlign = 'center';

    return card;
  }
}
