package funkin.ui.theme;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxState;
import flixel.util.FlxTimer;
import funkin.Preferences;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.theme.ThemePresets.ThemePreset;
import funkin.ui.transition.FlatWipe;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.events.MouseEvent;

/**
 * 主题色切换界面。
 *
 * 只有一块真状态：`Preferences.accentColor`。点一下色卡就写盘，并且顺手换掉
 * `Constants.COLOR_ACCENT`（游戏内 HUD：进度条、toast、判定光）和 `FlatUI.ACCENT`
 * （设置 / Mod 菜单 / 本界面）。所以这里**不缓存**"当前色"，每次都从 Preferences 读 ——
 * 从别处改了再回来也不会显示旧的。
 *
 * ### 为什么切颜色不重建界面
 *
 * 颜色只影响少量控件（色卡、预览按钮、预览进度条、选中行底色），重建整个 HaxeUI 树既慢
 * 又会把滚动位置和焦点丢掉。所以这些控件的引用一直留着，换色时改 `customStyle` 再
 * `FlatUI.repaint()`（`repaint` 会重算样式并只在真正变化时才重画）。
 *
 * 明暗（`uiTheme`）是另一回事：整套调色板都会变，已经烤进 `customStyle` 的旧颜色没法
 * 逐个改，所以走「下一帧 `FlxG.resetState()`」重建。返回目标用静态字段记着，重建不会丢。
 *
 * ### 入口
 *
 * - 选歌界面底部功能条的「主题」；
 * - 设置 → 图形 → 主题色。
 */
@:nullSafety
class ThemeState extends FlatUIState
{
  /// 左侧颜色列表宽度。和 `flatScaffold()` 的 sidebarWidth 必须一致。
  static final SIDEBAR_WIDTH:Float = 300;

  /// 一颗色卡的槽高。
  static final SWATCH_SLOT:Float = 54;

  /**
   * 上一次的返回目标。
   *
   * 切明暗会 `FlxG.resetState()`，新实例拿不到构造参数；没有它的话「从选歌进来 → 切亮色 →
   * 返回」会跑到主菜单去。
   */
  static var lastReturnTo:Null<Void->FlxState> = null;

  var returnTo:Null<Void->FlxState> = null;

  var colorScroll:Null<FlatScroll> = null;
  var statusLabel:Null<Label> = null;

  /// 明暗两颗按钮：要跟着当前 `uiTheme` 显示主/次样式。
  var darkButton:Null<Button> = null;
  var lightButton:Null<Button> = null;

  // ---- 预览区控件（换色时只改它们的颜色，不重建） ----
  var previewSwatch:Null<Box> = null;
  var previewSelectedRow:Null<Box> = null;
  var previewSelectedLabel:Null<Label> = null;
  var previewIdleLabel:Null<Label> = null;
  var previewButton:Null<Button> = null;
  var previewBarFill:Null<Box> = null;
  var previewInfo:Null<Label> = null;

  public function new(?returnTo:Void->FlxState)
  {
    super();
    if (returnTo != null) this.returnTo = returnTo;
  }

  override function create():Void
  {
    super.create();

    if (lastReturnTo == null && returnTo != null) lastReturnTo = returnTo;

    // 别的入口可能改过 `uiTheme` 而没重排 FlatUI 的静态调色板（`Preferences.uiTheme` 只是落盘），
    // 这里对齐一次，否则本界面的底色和按钮色会对不上。
    FlatUI.applyThemePreference();

    final body:HBox = flatScaffold(L10n.t('theme.ui_主题色_b47707'), L10n.t('theme.ui_返回ESC_554497'), leave, SIDEBAR_WIDTH);

    buildSidebar();
    buildPreview(body);

    setStatus(L10n.t('theme.ui_点一下色卡立即生效选歌界_f377d8'));
  }

  // ---- 左侧 ----

  function buildSidebar():Void
  {
    final sidebar:Null<VBox> = flatSidebar;
    if (sidebar == null) return;

    sidebar.addComponent(FlatUI.sectionTitle(L10n.t('theme.ui_界面明暗_cb1ae4')));

    final modeRow:HBox = new HBox();
    modeRow.percentWidth = 100;
    modeRow.horizontalSpacing = 8;
    flatApplyFont(modeRow);
    sidebar.addComponent(modeRow);

    darkButton = FlatUI.button(L10n.t('theme.ui_暗色_adb7e5'), false);
    darkButton.onClick = function(_:MouseEvent) applyThemeMode(true);
    modeRow.addComponent(darkButton);

    lightButton = FlatUI.button(L10n.t('theme.ui_亮色_a32b3b'), false);
    lightButton.onClick = function(_:MouseEvent) applyThemeMode(false);
    modeRow.addComponent(lightButton);

    refreshModeButtons();

    final reset:Button = FlatUI.button(L10n.t('theme.ui_恢复默认色_a41b27'));
    reset.onClick = function(_:MouseEvent) applyColor(ThemePresets.DEFAULT_COLOR);
    sidebar.addComponent(reset);

    sidebar.addComponent(FlatUI.sectionTitle(L10n.t('theme.ui_主题色_b47707')));

    final holder:Box = new Box();
    holder.percentWidth = 100;
    holder.percentHeight = 100;
    sidebar.addComponent(holder);

    colorScroll = flatCreateScrollList(holder);
    if (colorScroll != null) colorScroll.slotHeight = SWATCH_SLOT;

    rebuildColorList();
  }

  /**
   * 重建色卡列表。
   *
   * 选中行用 `ACCENT_SOFT` 打底、文字提亮；未选中行保持默认。颜色变了必须重建一遍，
   * 因为行底色是在建 row 时就写进 `customStyle` 的。
   */
  function rebuildColorList():Void
  {
    if (colorScroll == null) return;

    colorScroll.clearRows();

    final current:Int = Preferences.accentColor;

    for (preset in ThemePresets.ALL)
    {
      colorScroll.addRow(makeColorRow(preset, (preset.color & 0xFFFFFF) == (current & 0xFFFFFF)));
    }

    // 存档里是自定义色（不在预设表里）时补一行，否则玩家看不到"当前是什么"。
    if (ThemePresets.indexOf(current) < 0)
    {
      colorScroll.addRow(makeCustomRow(current));
    }
  }

  function makeColorRow(preset:ThemePreset, selected:Bool):Box
  {
    final row:Box = FlatUI.row(selected ? FlatUI.ACCENT_SOFT : -1);
    row.paddingLeft = 12;
    row.paddingRight = 12;

    // `FlatUI.row()` 是**垂直**堆叠的 Box，一行多列必须自己再套一个 HBox，
    // 直接往里 add 会变成上下排（色卡压在文字上面）。
    final line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.horizontalSpacing = 12;
    line.verticalAlign = 'center';
    flatApplyFont(line);
    row.addComponent(line);

    // 色卡本身：直接画预设色，不受主题影响。
    final swatch:Box = FlatUI.solid(preset.color, 9, 26, 26);
    line.addComponent(swatch);

    final label:Label = FlatUI.caption(preset.label, 16, selected ? FlatUI.TEXT : FlatUI.TEXT_BODY);
    line.addComponent(label);

    line.addComponent(FlatUI.stretch());

    final hexLabel:Label = FlatUI.caption('#${ThemePresets.hex(preset.color)}', 13, selected ? FlatUI.TEXT : FlatUI.TEXT_DIM);
    line.addComponent(hexLabel);

    row.onClick = function(_:MouseEvent) applyColor(preset.color);
    return row;
  }

  function makeCustomRow(color:Int):Box
  {
    final row:Box = FlatUI.row(FlatUI.ACCENT_SOFT);
    row.paddingLeft = 12;
    row.paddingRight = 12;

    final line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.horizontalSpacing = 12;
    line.verticalAlign = 'center';
    flatApplyFont(line);
    row.addComponent(line);

    final swatch:Box = FlatUI.solid(color, 9, 26, 26);
    line.addComponent(swatch);

    final label:Label = FlatUI.caption(L10n.t('theme.ui_自定义_f1d4ff'), 16, FlatUI.TEXT);
    line.addComponent(label);

    line.addComponent(FlatUI.stretch());

    final hexLabel:Label = FlatUI.caption('#${ThemePresets.hex(color)}', 13, FlatUI.TEXT_DIM);
    line.addComponent(hexLabel);

    return row;
  }

  // ---- 右侧预览 ----

  function buildPreview(body:HBox):Void
  {
    final panel:Box = FlatUI.panel();
    body.addComponent(panel);

    final column:VBox = FlatUI.stack(26, 16);
    panel.addComponent(column);

    final title:Label = FlatUI.caption(L10n.t('theme.ui_预览_645dbc'), 22, FlatUI.TEXT);
    title.customStyle.fontBold = true;
    column.addComponent(title);
    column.addComponent(FlatUI.note(L10n.t('theme.ui_下面是几个会跟着主题色变_c1408e')));

    // 大色卡 + 色值
    final swatchRow:HBox = new HBox();
    swatchRow.percentWidth = 100;
    swatchRow.horizontalSpacing = 14;
    // HBox 的 `verticalAlign` 控制子项在**行内**的垂直位置。
    swatchRow.verticalAlign = 'center';
    flatApplyFont(swatchRow);
    column.addComponent(swatchRow);

    previewSwatch = FlatUI.solid(Preferences.accentColor, 14, 56, 56);
    swatchRow.addComponent(previewSwatch);

    previewInfo = FlatUI.caption('', 18, FlatUI.TEXT);
    swatchRow.addComponent(previewInfo);

    // 选中 / 未选中两行：选歌列表的样子
    column.addComponent(FlatUI.sectionTitle(L10n.t('theme.ui_列表行_3a846d')));

    final selectedRow:Box = FlatUI.row(-1);
    selectedRow.percentWidth = 100;
    selectedRow.height = 52;
    selectedRow.paddingLeft = 16;
    previewSelectedRow = selectedRow;
    column.addComponent(selectedRow);

    final selectedLabel:Label = FlatUI.caption(L10n.t('theme.ui_选中的歌曲_673118'), 16, FlatUI.TEXT);
    // 行是 Box（垂直布局），Label 要撑满高度才会垂直居中。
    selectedLabel.percentHeight = 100;
    previewSelectedLabel = selectedLabel;
    selectedRow.addComponent(selectedLabel);

    final idleRow:Box = FlatUI.row(-1);
    idleRow.percentWidth = 100;
    idleRow.height = 52;
    idleRow.paddingLeft = 16;
    column.addComponent(idleRow);

    final idleLabel:Label = FlatUI.caption(L10n.t('theme.ui_未选中的歌曲_4f60d6'), 16, FlatUI.TEXT_BODY);
    idleLabel.percentHeight = 100;
    previewIdleLabel = idleLabel;
    idleRow.addComponent(idleLabel);

    // 强调按钮
    column.addComponent(FlatUI.sectionTitle(L10n.t('theme.ui_按钮_fa9663')));
    final buttonRow:HBox = new HBox();
    buttonRow.percentWidth = 100;
    buttonRow.horizontalSpacing = 10;
    flatApplyFont(buttonRow);
    column.addComponent(buttonRow);

    previewButton = FlatUI.button(L10n.t('theme.ui_开始游戏_debb67'), true);
    buttonRow.addComponent(previewButton);

    final plain:Button = FlatUI.button(L10n.t('theme.ui_返回_5f4112'));
    buttonRow.addComponent(plain);

    // 进度条
    column.addComponent(FlatUI.sectionTitle(L10n.t('theme.ui_进度条_e2e33e')));
    final track:Box = FlatUI.solid(FlatUI.TRACK, 4);
    track.percentWidth = 100;
    track.height = 10;
    column.addComponent(track);

    final fill:Box = FlatUI.solid(FlatUI.ACCENT, 4);
    // 只画 62%：满格的进度条看不出"已走 / 未走"的分界。
    fill.percentWidth = 62;
    fill.height = 10;
    previewBarFill = fill;
    track.addComponent(fill);

    column.addComponent(FlatUI.stretch());

    statusLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    column.addComponent(statusLabel);

    refreshPreview();
  }

  /**
   * 把预览控件刷成当前主题色。
   *
   * 只有 `customStyle` + `repaint` 这条路：`Label.color` 是直接生效的，但 `Box/Button` 的
   * 底色要走样式重算，改完必须 `invalidateComponentStyle()`。
   */
  function refreshPreview():Void
  {
    final accent:Int = Preferences.accentColor;
    final soft:Int = FlatUI.ACCENT_SOFT;

    if (previewSwatch != null)
    {
      previewSwatch.customStyle.backgroundColor = accent;
      FlatUI.repaint(previewSwatch);
    }

    if (previewSelectedRow != null)
    {
      previewSelectedRow.customStyle.backgroundColor = soft;
      FlatUI.repaint(previewSelectedRow);
    }

    if (previewSelectedLabel != null) previewSelectedLabel.color = FlatUI.TEXT;
    if (previewIdleLabel != null) previewIdleLabel.color = FlatUI.TEXT_BODY;

    if (previewButton != null)
    {
      previewButton.customStyle.backgroundColor = accent;
      previewButton.customStyle.backgroundColorEnd = accent;
      previewButton.color = ThemePresets.contrastText(accent);
      FlatUI.repaint(previewButton);
    }

    if (previewBarFill != null)
    {
      previewBarFill.customStyle.backgroundColor = accent;
      FlatUI.repaint(previewBarFill);
    }

    if (previewInfo != null) previewInfo.text = '${ThemePresets.labelFor(accent)}   #${ThemePresets.hex(accent)}';
  }

  // ---- 动作 ----

  /**
   * 应用一个主题色。
   *
   * `Preferences.accentColor` 的 setter 会把 `Constants.COLOR_ACCENT`（HUD）和
   * `FlatUI.ACCENT`（扁平界面）一起换掉并落盘，所以这里只做界面侧的刷新。
   */
  function applyColor(color:Int):Void
  {
    final previous:Int = Preferences.accentColor;
    Preferences.accentColor = color;

    if ((previous & 0xFFFFFF) != (color & 0xFFFFFF))
    {
      rebuildColorList();
      refreshPreview();
      refreshModeButtons();
    }

    setStatus(L10n.t('theme.ui_已应用ThemePres_91a6c9', [ThemePresets.labelFor(color), ThemePresets.hex(color)]));
  }

  function applyThemeMode(dark:Bool):Void
  {
    if (dark == !Preferences.isLightTheme()) return;

    Preferences.uiTheme = dark ? 'Dark' : 'Light';
    FlatUI.applyThemePreference();

    // 当场 `resetState()` 会把正在派发点击事件的 HaxeUI 根组件拆掉（OptionsState 吃过这个亏），
    // 必须延后一帧。
    FlxTimer.wait(0, () ->
    {
      if (FlxG.state == this) FlxG.resetState();
    });

    setStatus(L10n.t('theme.switching', [dark ? L10n.t('theme.ui_暗色_adb7e5') : L10n.t('theme.ui_亮色_a32b3b')]));
  }

  function refreshModeButtons():Void
  {
    final light:Bool = Preferences.isLightTheme();

    if (darkButton != null)
    {
      darkButton.customStyle.backgroundColor = light ? FlatUI.RAISED : FlatUI.ACCENT;
      darkButton.customStyle.backgroundColorEnd = darkButton.customStyle.backgroundColor;
      darkButton.color = light ? FlatUI.TEXT_BODY : ThemePresets.contrastText(FlatUI.ACCENT);
      FlatUI.repaint(darkButton);
    }

    if (lightButton != null)
    {
      lightButton.customStyle.backgroundColor = light ? FlatUI.ACCENT : FlatUI.RAISED;
      lightButton.customStyle.backgroundColorEnd = lightButton.customStyle.backgroundColor;
      lightButton.color = light ? ThemePresets.contrastText(FlatUI.ACCENT) : FlatUI.TEXT_BODY;
      FlatUI.repaint(lightButton);
    }
  }

  function setStatus(message:String):Void
  {
    if (statusLabel != null) statusLabel.text = message;
  }

  // ---- 每帧 ----

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      leave();
      return;
    }

    // 左右切色：比去点色卡快，手柄 / 键盘也能用。
    if (FlxG.keys.justPressed.RIGHT) stepColor(1);
    else if (FlxG.keys.justPressed.LEFT) stepColor(-1);
  }

  function stepColor(delta:Int):Void
  {
    final current:Int = Preferences.accentColor;
    var index:Int = ThemePresets.indexOf(current);
    // 当前是自定义色：从"默认色"那一档开始数，避免 -1 跳到最后。
    if (index < 0) index = ThemePresets.indexOf(ThemePresets.DEFAULT_COLOR);

    final count:Int = ThemePresets.ALL.length;
    final next:Int = ((index + delta) % count + count) % count;
    applyColor(ThemePresets.ALL[next].color);

    // 列表滚到选中那行，方向键连续按时不会"选中了但看不见"。
    if (colorScroll != null) colorScroll.scrollTo(next);
  }

  // ---- 退出 ----

  function leave():Void
  {
    final next:Null<Void->FlxState> = returnTo ?? lastReturnTo;
    FlatWipe.leaveTo(next != null ? next : () -> new MainMenuState());
  }
}
