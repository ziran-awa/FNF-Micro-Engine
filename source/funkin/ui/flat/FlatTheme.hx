package funkin.ui.flat;

/**
 * 扁平 UI 的调色板与主题状态。
 *
 * 这一层**不依赖 haxe.ui**：`FlatDialog`、`FlatWipe`、`SongSettingsSubState` 这类纯 Flixel
 * 组件直接读这里的颜色；HaxeUI 那一侧（{@link FlatUI}）继承本类，继续提供控件工厂。
 * 这样「扁平视觉」和「HaxeUI 控件」是两件独立的事，想彻底去掉 HaxeUI 时只需删控件工厂，
 * 色板/主题不用再动。
 *
 * 所有颜色都是 `0xRRGGBB`（没有 alpha），给位图/`FlxText` 用之前要自己补 `0xFF000000`。
 */
class FlatTheme
{
  // ---- 配色：只有一档强调色 + 三档灰 ----
  //
  // 这些是 **运行期可变** 的：`setTheme()` 会在亮/暗两套调色板之间整体切换，所以必须是
  // `var` 而不是 `inline final`。代价是它们不能出现在默认参数里（Haxe 要求默认值编译期
  // 常量），所以带颜色默认值的方法都用「传 -1 表示用当前主题色」。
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
   * 主题版本号。每次 `setTheme()` / `setAccent()` 改变主题就 +1。
   *
   * 界面是在 `create()` 里一次性按当前配色搭出来的，切主题后旧界面上的颜色是**烤死**在
   * 控件属性里的，光改静态变量不会自己变。调用方可以记住这个号，发现变了就重建。
   */
  public static var revision(default, null):Int = 0;

  /**
   * 把界面的强调色换成玩家自选的主题色。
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
  public static function blend(color:Int, base:Int, amount:Float):Int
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
   * 把 `-1`（"没指定"）解析成当前主题色。
   */
  public static inline function orDefault(value:Int, fallback:Int):Int
  {
    return value >= 0 ? value : fallback;
  }
}
