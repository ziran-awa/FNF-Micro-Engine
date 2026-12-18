package funkin.ui.debug.charting.ui;

import flixel.util.FlxColor;

/**
 * 编辑器「Codename 风格」UI 的配色与尺寸。
 *
 * ## 为什么单独一个类
 *
 * 仿 Codename 的 charter 编辑器时，最先要定的是**一套能复用的度量**：
 * 面板底色、悬浮/按下时的亮度、字号、内边距、行高。散在各个控件里写死的话，
 * 改一次主题要翻八个文件，而且必然出现「这个面板比那个深一点点」。
 *
 * ## 风格取向（对齐 Codename）
 *
 * - **扁平**：没有描边、没有渐变、没有圆角阴影。层级靠**明度差**表达。
 * - **深色**：底色接近纯黑蓝，控件比底色亮一档，悬浮再亮一档，按下反而变暗
 *   （按下=凹进去，不是高亮）。
 * - **窄行高**：Codename 的信息面板一行紧挨一行，不做行间距。
 */
class ChartUiTheme
{
  /** 面板底色（比编辑器背景亮，才能看出边界）。 */
  public static inline final PANEL:FlxColor = 0xFF1B1D26;

  /** 面板标题栏（比面板再亮一档）。 */
  public static inline final PANEL_HEADER:FlxColor = 0xFF262A36;

  /** 控件常态。 */
  public static inline final BUTTON:FlxColor = 0xFF2E3342;

  /** 悬浮：亮一档。 */
  public static inline final BUTTON_HOVER:FlxColor = 0xFF3C4356;

  /** 按下：比常态更暗（凹进去）。 */
  public static inline final BUTTON_PRESSED:FlxColor = 0xFF20242F;

  /** 选中态（例如当前吸附精度）：用强调色，一眼能看出「现在是哪个」。 */
  public static inline final BUTTON_ACTIVE:FlxColor = 0xFF4A6FE3;

  /** 主要文字。 */
  public static inline final TEXT:FlxColor = 0xFFE6E9F0;

  /** 次要文字（标签名、单位）。 */
  public static inline final TEXT_DIM:FlxColor = 0xFF9AA1B2;

  /** 强调色（当前精度、播放头等）。 */
  public static inline final ACCENT:FlxColor = 0xFF4A6FE3;

  /** 危险/警告（在面板里用，例如缺失资源）。 */
  public static inline final WARN:FlxColor = 0xFFE3A34A;

  /** 面板内边距。 */
  public static inline final PAD:Int = 8;

  /** 信息面板的行高。 */
  public static inline final ROW_H:Int = 16;

  /** 小组件（按钮）的默认高度。 */
  public static inline final BUTTON_H:Int = 20;

  /** 小组件之间的间距。 */
  public static inline final GAP:Int = 4;

  /** 正文与按钮文字的字号。 */
  public static inline final FONT_SIZE:Int = 12;

  /** 面板标题的字号。 */
  public static inline final TITLE_SIZE:Int = 13;

  /** 悬浮方块的明暗过渡速度（0 = 瞬间切换，Codename 是瞬间的）。 */
  public static inline final FADE:Float = 0.0;
}
