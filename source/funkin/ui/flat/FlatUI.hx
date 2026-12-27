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
class FlatUI extends FlatTheme
{
  // 配色与主题状态都在 FlatTheme（本类继承它），这里只负责 HaxeUI 控件工厂。
  //
  // Haxe 的静态字段不能通过子类名访问，所以下面这些转发是「旧调用点 `FlatUI.ACCENT`
  // 继续可用」的兼容层；真实值只有 FlatTheme 一份。

  public static var ACCENT(get, set):Int;

  static inline function get_ACCENT():Int return FlatTheme.ACCENT;

  static inline function set_ACCENT(value:Int):Int return FlatTheme.ACCENT = value;

  public static var ACCENT_SOFT(get, set):Int;

  static inline function get_ACCENT_SOFT():Int return FlatTheme.ACCENT_SOFT;

  static inline function set_ACCENT_SOFT(value:Int):Int return FlatTheme.ACCENT_SOFT = value;

  public static var BG(get, set):Int;

  static inline function get_BG():Int return FlatTheme.BG;

  static inline function set_BG(value:Int):Int return FlatTheme.BG = value;

  public static var PANEL(get, set):Int;

  static inline function get_PANEL():Int return FlatTheme.PANEL;

  static inline function set_PANEL(value:Int):Int return FlatTheme.PANEL = value;

  public static var ROW(get, set):Int;

  static inline function get_ROW():Int return FlatTheme.ROW;

  static inline function set_ROW(value:Int):Int return FlatTheme.ROW = value;

  public static var ROW_HOVER(get, set):Int;

  static inline function get_ROW_HOVER():Int return FlatTheme.ROW_HOVER;

  static inline function set_ROW_HOVER(value:Int):Int return FlatTheme.ROW_HOVER = value;

  public static var RAISED(get, set):Int;

  static inline function get_RAISED():Int return FlatTheme.RAISED;

  static inline function set_RAISED(value:Int):Int return FlatTheme.RAISED = value;

  public static var DIVIDER(get, set):Int;

  static inline function get_DIVIDER():Int return FlatTheme.DIVIDER;

  static inline function set_DIVIDER(value:Int):Int return FlatTheme.DIVIDER = value;

  public static var TRACK(get, set):Int;

  static inline function get_TRACK():Int return FlatTheme.TRACK;

  static inline function set_TRACK(value:Int):Int return FlatTheme.TRACK = value;

  public static var THUMB(get, set):Int;

  static inline function get_THUMB():Int return FlatTheme.THUMB;

  static inline function set_THUMB(value:Int):Int return FlatTheme.THUMB = value;

  public static var TEXT(get, set):Int;

  static inline function get_TEXT():Int return FlatTheme.TEXT;

  static inline function set_TEXT(value:Int):Int return FlatTheme.TEXT = value;

  public static var TEXT_BODY(get, set):Int;

  static inline function get_TEXT_BODY():Int return FlatTheme.TEXT_BODY;

  static inline function set_TEXT_BODY(value:Int):Int return FlatTheme.TEXT_BODY = value;

  public static var TEXT_DIM(get, set):Int;

  static inline function get_TEXT_DIM():Int return FlatTheme.TEXT_DIM;

  static inline function set_TEXT_DIM(value:Int):Int return FlatTheme.TEXT_DIM = value;

  public static var isDark(get, never):Bool;

  static inline function get_isDark():Bool return FlatTheme.isDark;

  public static var revision(get, never):Int;

  static inline function get_revision():Int return FlatTheme.revision;

  public static inline function setTheme(dark:Bool):Void FlatTheme.setTheme(dark);

  public static inline function setAccent(value:Int):Void FlatTheme.setAccent(value);

  static inline function orDefault(value:Int, fallback:Int):Int return FlatTheme.orDefault(value, fallback);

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

  // ---- PNG 皮肤（设置界面不再用代码画圆角/底色，统一读 `assets/preload/images/options/*.png`） ----

  static var registeredSkins:Map<String, String> = new Map<String, String>();

  /**
   * 把 `assets/preload/images/options/<key>.png` 注册进 `FlxG.bitmap`，
   * 返回给 HaxeUI `backgroundImage` 用的资源 key。
   *
   * haxeui-flixel 的 `AssetsImpl.getImage()` 走 `FlxGraphic.fromAssetKey()`（只查内存），
   * 所以必须先按「资产路径」为 key 把 PNG 注册进去。
   */
  public static function registerSkin(key:String):String
  {
    if (key == null || key.length == 0) return '';
    final cached:String = registeredSkins.get(key);
    if (cached != null) return cached;

    final asset:String = Paths.image('options/$key');
    try
    {
      if (FlxG.bitmap.get(asset) == null)
      {
        if (!openfl.Assets.exists(asset)) return '';
        final raw:BitmapData = openfl.Assets.getBitmapData(asset);
        if (raw == null) return '';
        final graphic:FlxGraphic = FlxG.bitmap.add(raw, false, asset);
        if (graphic == null) return '';
        graphic.persist = true;
        graphic.destroyOnNoUse = false;
      }
    }
    catch (e:Dynamic)
    {
      return '';
    }

    registeredSkins.set(key, asset);
    return asset;
  }

  /**
   * 给组件套一张 PNG 背景。
   *
   * 传 9-slice 的四条切线（源图像素坐标 left/top/right/bottom）；不传则整图拉伸。
   * 会把代码绘制的底色/圆角/描边压成透明，避免混在 PNG 下面。
   */
  public static function applySkin(component:Component, key:String, sliceL:Float = 0, sliceT:Float = 0, sliceR:Float = 0, sliceB:Float = 0):Bool
  {
    if (component == null) return false;
    final asset:String = registerSkin(key);
    if (asset.length == 0) return false;

    component.customStyle.backgroundColor = 0x000000;
    component.customStyle.backgroundColorEnd = 0x000000;
    component.customStyle.backgroundOpacity = 0.0;
    component.customStyle.borderSize = 0;
    component.customStyle.borderRadius = 0;
    component.customStyle.backgroundImage = asset;

    if (sliceL > 0 && sliceT > 0 && sliceR > 0 && sliceB > 0)
    {
      component.customStyle.backgroundImageSliceLeft = sliceL;
      component.customStyle.backgroundImageSliceTop = sliceT;
      component.customStyle.backgroundImageSliceRight = sliceR;
      component.customStyle.backgroundImageSliceBottom = sliceB;
      component.customStyle.backgroundImageRepeat = null;
    }
    else
    {
      component.customStyle.backgroundImageRepeat = 'stretch';
    }
    return true;
  }

  /** 清掉 PNG 背景（FlatNavItem 在未选中/未悬停时用）。 */
  public static function clearSkin(component:Component):Void
  {
    if (component == null) return;
    component.customStyle.backgroundImage = null;
    component.customStyle.backgroundColor = 0x000000;
    component.customStyle.backgroundOpacity = 0.0;
  }

  /**
   * 面板：设置页右侧那一整块（PNG 9-slice 贴图，不再代码绘制圆角）。
   *
   * `fill` 传 -1 表示用当前主题（默认参数不能引用可变静态字段，所以走哨兵值）。
   */
  public static function panel(fill:Int = -1, radius:Float = PANEL_RADIUS):Box
  {
    var box:Box = new Box();
    box.padding = 0;
    box.percentWidth = 100;
    box.percentHeight = 100;
    applyFont(box);
    if (!applySkin(box, isDark ? 'panel_dark' : 'panel_light', 16, 16, 48, 48))
    {
      box.customStyle.backgroundColor = orDefault(fill, PANEL);
      if (radius > 0) box.customStyle.borderRadius = radius;
      box.customStyle.backgroundOpacity = 0.75;
    }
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
    var box:Box = new Box();
    box.padding = 0;
    box.percentWidth = 100;
    box.height = ROW_HEIGHT;
    applyFont(box);
    if (!applySkin(box, isDark ? 'row_dark' : 'row_light', 12, 12, 52, 40))
    {
      box.customStyle.backgroundColor = orDefault(fill, ROW);
      if (radius > 0) box.customStyle.borderRadius = radius;
      box.customStyle.backgroundOpacity = isDark ? 0.72 : 0.86;
    }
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

  /** 运行时绘制的下拉箭头帧（按颜色/尺寸/线宽缓存）。 */
  static var chevronFrames:Map<String, FlxFrame> = new Map<String, FlxFrame>();

  /**
   * 生成一枚平滑的「向下箭头」图标帧（替代 HaxeUI 默认的蓝色上下排序小箭头）。
   * 直接画进透明 BitmapData，不依赖外部素材，Android / Windows 表现一致。
   */
  public static function chevronIcon(color:Int = 0xFFFFFF, size:Int = 18, thickness:Float = 2.2):Null<FlxFrame>
  {
    final cacheKey:String = '$color:$size:$thickness';
    final cached:Null<FlxFrame> = chevronFrames.get(cacheKey);
    if (cached != null && cached.frame != null) return cached;

    try
    {
      if (size < 6) size = 6;
      final bmp:BitmapData = new BitmapData(size, size, true, 0x00000000);
      final shape:openfl.display.Shape = new openfl.display.Shape();
      shape.graphics.lineStyle(thickness, 0xFF000000 | (color & 0xFFFFFF), 1.0, false);
      shape.graphics.moveTo(Math.round(size * 0.24), Math.round(size * 0.38));
      shape.graphics.lineTo(Math.round(size * 0.5), Math.round(size * 0.64));
      shape.graphics.lineTo(Math.round(size * 0.76), Math.round(size * 0.38));
      bmp.draw(shape);

      final graphic:Null<FlxGraphic> = FlxG.bitmap.add(bmp, false, 'flatui-chevron:$cacheKey');
      if (graphic == null || graphic.isDestroyed || graphic.bitmap == null) return null;
      graphic.persist = true;
      graphic.destroyOnNoUse = false;

      final frame:FlxFrame = new FlxFrame(graphic);
      frame.frame = FlxRect.get(0, 0, size, size);
      frame.sourceSize.set(size, size);
      if (frame.frame == null) return null;

      chevronFrames.set(cacheKey, frame);
      return frame;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[FlatUI] 下拉箭头生成失败：$e');
      return null;
    }
  }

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
