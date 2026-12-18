package funkin.ui.mods;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup.FlxTypedGroup;
import funkin.Paths;
import funkin.PlayerSettings;
import funkin.audio.FunkinSound;
import funkin.input.Controls;
import funkin.input.Cursor;
import funkin.input.Cursor.CursorMode;
import funkin.modding.ModFormat;
import funkin.modding.ModInfo;
import funkin.modding.ModRegistry;
import funkin.modding.PolymodHandler;
import funkin.modding.PsychModHandler;
import funkin.save.Save;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatSwitch;
import funkin.ui.flat.FlatTip;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.mods.dialogs.PsychModWizardDialog;
import funkin.ui.transition.FlatWipe;
import funkin.ui.notifications.NotificationCenter;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.core.Component;
import haxe.ui.events.MouseEvent;
import openfl.display.BitmapData;
import openfl.utils.ByteArray;

/**
 * 模组管理：列出 `mods/` 里的每一个 MOD，左边选择、右边看详情，开关直接改启用状态。
 *
 * 界面与「设置」完全同源 —— 继承 `FlatUIState`，面板用 `FlatUI.panel()`、列表用 `FlatScroll`
 * 的等槽滚动、开关用 `FlatSwitch`，颜色全部取自 `FlatUI` 的那三档灰 + 一个强调蓝。
 * 之前这一页是手画的 `FlxSprite` / `FlxText`，和 HaxeUI 的页面放在一起连字体、行高、
 * 圆角都对不上，所以整页重写，不再保留任何手摆像素。
 *
 * 数据只走 `ModRegistry`：它一次扫描就给每个文件夹定性（`pack.json` 优先），
 * 所以这一页、Psych 运行时、Polymod 加载三者不可能对"某个文件夹是什么"产生分歧。
 *
 * 改动会立刻写进存档，但 MOD 只在启动时加载，因此页面会提示重启；退出时若还有未生效的
 * 改动，会弹一层确认框。
 *
 * 不开 `@:nullSafety`：控件都是"create() 里建、之后一直存在"的形状，强制可空只会把每处
 * 访问都写成 `?.`（与 `OptionsState` / `ModBrowserState` 一致）。
 */
class ModsMenu extends FlatUIState
{
  // ---- 布局 ----
  /// 左侧列表占的宽度（百分比）。详情区拿剩下的。
  static inline final LIST_WIDTH:Float = 44;
  /// 列表槽高：行高 60 + 4px 缝。
  static inline final ROW_SLOT:Float = 64;
  static inline final PANEL_PADDING:Float = 10;
  static inline final ROW_PADDING:Float = 12;
  /// 列表右侧留给滚动条的宽度（`FlatScroll` 的 4px 条 + 10px 间隙）。
  static inline final SCROLL_BAR_SPACE:Float = 14;
  static inline final TAG_WIDTH:Float = 76;
  static inline final ICON_SIZE:Float = 150;
  static inline final GAP:Float = 10;

  // ---- 配色：只补 `FlatUI` 里没有的语义色 ----
  static inline final TAG_PSYCH:Int = 0xFF9A3D;
  static inline final TAG_VSLICE:Int = 0x6FD3FF;
  static inline final TAG_CODENAME:Int = 0xB58CFF;
  static inline final TAG_ASSETSMOD:Int = 0x7BE0A3;
  static inline final TAG_BASEGAME:Int = 0xFF7AB6;
  static inline final TAG_MICROMOD:Int = 0x45E0D0;
  static inline final TAG_UNKNOWN:Int = 0xFBBF24;
  static inline final ENABLED_COLOR:Int = 0x4ADE80;
  static inline final DISABLED_COLOR:Int = 0xF87171;
  static inline final WARN_COLOR:Int = 0xFBBF24;
  static inline final ICON_BG:Int = 0x0C0C12;

  // ---- 数据 ----
  var mods:Array<ModInfo> = [];
  /// 当前的启用列表（本页的工作副本，改动立刻写回存档）。
  var enabledDirs:Array<String> = [];
  /// 有过改动、还没重启。
  var restartRequired:Bool = false;

  // ---- 热加载 ----
  /// 正在跑 `forceReloadAssets()`（它会重入本类的重建逻辑，加锁防止点两下跑两遍）。
  var hotReloading:Bool = false;
  /// 上一次看到的 `mods/` 指纹，用来发现"玩家在游戏运行时拖进了新模组"。
  var watchSignature:Null<String> = null;
  /// 距离下次检查目录指纹还有多久（秒）。目录扫描不必每帧做。
  var watchAccum:Float = 0;

  /// 自动检查 `mods/` 变化的间隔（秒）。
  static inline final WATCH_INTERVAL:Float = 1.0;

  // ---- 列表 ----
  var listScroll:FlatScroll;
  var rows:Array<ModRow> = [];
  var selectedIndex:Int = 0;
  var hoveredIndex:Int = -1;
  /// 程序化同步开关状态时置位，避免 `onToggled` 回调再走一遍写存档。
  var syncingRow:Bool = false;

  // ---- 详情 ----
  var detailTitle:Label;
  var detailTag:Label;
  var detailAuthor:Label;
  var detailDesc:Label;
  var pathLabel:Label;
  var iconBox:Box;
  var iconGroup:FlxTypedGroup<FlxSprite> = new FlxTypedGroup<FlxSprite>();
  var iconCache:Map<String, FlxSprite> = [];
  var currentIcon:Null<FlxSprite> = null;

  // ---- 顶栏 / 底栏 ----
  var summaryLabel:Label;
  var noticeLabel:Label;
  /**
   * 顶栏的「返回」按钮。
   *
   * 名字不能叫 `backButton`：`MusicBeatState` 在 `#if mobile` 下已经有一个同名的
   * `FunkinBackButton` 字段，子类再声明一次在安卓构建里会直接报
   * "Redefinition of variable ... in subclass is not allowed"。
   */
  var flatBackButton:Button;
  var restartButton:Button;
  var hotReloadButton:Button;
  var enableAllButton:Button;
  var disableAllButton:Button;
  var newModButton:Button;
  /**
   * 安卓专用：跳去系统设置授予「所有文件访问」。
   *
   * 没有这个权限就读不到 `/storage/emulated/0/.Microengine/mods`（targetSdk 35 的分区存储会拦），
   * 只显示在确实没授权的时候。
   */
  var storageButton:Null<Button> = null;
  var cursorTargets:Array<Component> = [];

  // ---- 确认框 ----
  var confirmOverlay:Null<Box> = null;

  /// 上一次排版用的窗口宽度：窗口被拉伸时详情文字要重新折行。
  var lastLayoutWidth:Float = -1;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    // HaxeUI 根组件 + 整屏暗底 + 提示层（`FlatUIState.create`）。
    super.create();

    // 主菜单/标题画面会隐藏系统光标，而这一页是鼠标驱动的，进来先打开，离开再关掉。
    Cursor.show();

    buildLayout();

    // 图标是 flixel 精灵（HaxeUI 的 `Image` 只吃内嵌资源帧），后加进 State 才画在 UI 之上。
    add(iconGroup);

    reload();
  }

  override function destroy():Void
  {
    Cursor.hide();
    super.destroy();
  }

  // ========================================================================
  // 布局
  // ========================================================================

  function buildLayout():Void
  {
    var layout:VBox = new VBox();
    layout.percentWidth = 100;
    layout.percentHeight = 100;
    layout.padding = 24;
    layout.verticalSpacing = 14;
    FlatUI.applyFont(layout);
    root.addComponent(layout);

    layout.addComponent(buildHeader());

    var body:HBox = new HBox();
    body.percentWidth = 100;
    body.percentHeight = 100;
    body.horizontalSpacing = 16;
    FlatUI.applyFont(body);
    layout.addComponent(body);

    body.addComponent(buildListPanel());
    body.addComponent(buildDetailPanel());

    layout.addComponent(buildFooter());

    cursorTargets = [flatBackButton, newModButton, restartButton, enableAllButton, disableAllButton];
  }

  function buildHeader():HBox
  {
    var header:HBox = new HBox();
    header.percentWidth = 100;
    header.height = 44;
    header.horizontalSpacing = 12;
    header.verticalAlign = 'center';
    FlatUI.applyFont(header);

    var title:Label = FlatUI.caption(L10n.t('mods.ui_模组_b58ac8'), 28, FlatUI.TEXT);
    title.customStyle.fontBold = true;
    header.addComponent(title);

    summaryLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    header.addComponent(summaryLabel);

    header.addComponent(FlatUI.stretch());

    newModButton = FlatUI.button('新建 Psych 模组');
    newModButton.onClick = function(_:MouseEvent) openPsychModWizard();
    FlatTip.bind(newModButton, '按 Psych 的目录约定生成一个新模组（pack.json + data/songs/images/...）');
    header.addComponent(newModButton);

    flatBackButton = FlatUI.button(L10n.t('mods.ui_返回ESC_554497'));
    flatBackButton.onClick = function(_:MouseEvent) exitMenu();
    header.addComponent(flatBackButton);

    return header;
  }

  function buildListPanel():Box
  {
    var panel:Box = FlatUI.panel();
    panel.percentWidth = LIST_WIDTH;
    panel.padding = PANEL_PADDING;
    FlatUI.applyFont(panel);

    listScroll = new FlatScroll();
    listScroll.slotHeight = ROW_SLOT;
    panel.addComponent(listScroll);

    // 交给基类驱动滚轮 / 拖动 / 滚动条。
    flatScroll = listScroll;

    return panel;
  }

  function buildDetailPanel():Box
  {
    var panel:Box = FlatUI.panel();
    panel.percentWidth = 100 - LIST_WIDTH;
    panel.padding = 20;
    FlatUI.applyFont(panel);

    var column:VBox = new VBox();
    column.percentWidth = 100;
    column.percentHeight = 100;
    column.verticalSpacing = 8;
    FlatUI.applyFont(column);
    panel.addComponent(column);

    var titleRow:HBox = new HBox();
    titleRow.percentWidth = 100;
    titleRow.horizontalSpacing = 10;
    FlatUI.applyFont(titleRow);
    column.addComponent(titleRow);

    detailTitle = FlatUI.caption('', 24, FlatUI.TEXT);
    detailTitle.customStyle.fontBold = true;
    detailTitle.percentWidth = 100;
    titleRow.addComponent(detailTitle);

    detailTag = FlatUI.caption('', 12, FlatUI.TEXT_DIM);
    titleRow.addComponent(detailTag);

    detailAuthor = FlatUI.caption('', 14, FlatUI.TEXT_DIM);
    detailAuthor.percentWidth = 100;
    column.addComponent(detailAuthor);

    column.addComponent(FlatUI.divider());

    var bodyRow:HBox = new HBox();
    bodyRow.percentWidth = 100;
    bodyRow.percentHeight = 100;
    bodyRow.horizontalSpacing = 18;
    FlatUI.applyFont(bodyRow);
    column.addComponent(bodyRow);

    // 图标（flixel 精灵）贴在这块占位方块上，见 `layoutIcon()`。
    iconBox = FlatUI.solid(ICON_BG, 12, ICON_SIZE, ICON_SIZE);
    bodyRow.addComponent(iconBox);

    var textColumn:VBox = new VBox();
    textColumn.percentWidth = 100;
    textColumn.percentHeight = 100;
    textColumn.verticalSpacing = 6;
    FlatUI.applyFont(textColumn);
    bodyRow.addComponent(textColumn);

    detailDesc = FlatUI.caption('', 15, FlatUI.TEXT_BODY);
    detailDesc.percentWidth = 100;
    textColumn.addComponent(detailDesc);

    pathLabel = FlatUI.caption('', 12, FlatUI.TEXT_DIM);
    pathLabel.percentWidth = 100;
    column.addComponent(pathLabel);

    return panel;
  }

  function buildFooter():HBox
  {
    var footer:HBox = new HBox();
    footer.percentWidth = 100;
    footer.height = 40;
    footer.horizontalSpacing = 10;
    footer.verticalAlign = 'center';
    FlatUI.applyFont(footer);

    noticeLabel = FlatUI.caption('', 14, WARN_COLOR);
    noticeLabel.percentWidth = 100;
    footer.addComponent(noticeLabel);

    enableAllButton = FlatUI.button(L10n.t('mods.ui_全部启用_f9e60a'));
    enableAllButton.height = 38;
    enableAllButton.onClick = function(_:MouseEvent) enableAll();
    footer.addComponent(enableAllButton);

    disableAllButton = FlatUI.button(L10n.t('mods.ui_全部禁用_ed3af9'));
    disableAllButton.height = 38;
    disableAllButton.onClick = function(_:MouseEvent) disableAll();
    footer.addComponent(disableAllButton);

    restartButton = FlatUI.button(L10n.t('mods.ui_重启游戏_30aa77'), true);
    restartButton.height = 38;
    restartButton.onClick = function(_:MouseEvent) restartGame();
    footer.addComponent(restartButton);

    // 热加载按钮：F5 的可见入口（触屏 / 手机上没有键盘，只能点）。
    // 和「重启游戏」并排放在最后，动作都是"让改动生效"，但代价差一个数量级。
    hotReloadButton = FlatUI.button(L10n.t('mods.ui_热加载_c65c3c'));
    hotReloadButton.height = 38;
    hotReloadButton.onClick = function(_:MouseEvent) hotReload();
    FlatTip.bind(hotReloadButton, L10n.t('mods.ui_重新读取mods与全部资_8a0d83'));
    footer.addComponent(hotReloadButton);

    #if android
    storageButton = FlatUI.button(L10n.t('mods.ui_授予存储权限_c79e17'), true);
    storageButton.height = 38;
    storageButton.onClick = function(_:MouseEvent) PolymodHandler.requestRootStorageAccess();
    // 只有真的没授权时才占位，否则底栏会多出一个没用的按钮。
    storageButton.visible = !PolymodHandler.hasRootStorageAccess();
    footer.addComponent(storageButton);
    #end

    return footer;
  }

  // ========================================================================
  // 数据
  // ========================================================================

  /**
   * 重新读一遍 `mods/` 并重建界面。
   *
   * 扫描走 `ModRegistry`：`PsychModHandler.scan()` 顺带把 Psych 的周目信息读进缓存，
   * 详情面板直接用它。这样"新装的 MOD 现开现看"不需要重开游戏。
   *
   * 注意顺序：`scan()` 自己**不再**清任何缓存（那样每次扫描都要把整个 `mods/` 重读一遍），
   * 所以"我要重新读盘"必须先走唯一的失效入口 `ModRegistry.refresh()`，它会顺带把
   * `PsychModHandler` 的周目/目录缓存置空，下面的 `scan()` 才是真的重读。
   */
  function reload():Void
  {
    ModRegistry.refresh();
    PsychModHandler.scan();

    mods = ModRegistry.all();
    enabledDirs = ModRegistry.enabledDirs(null);
    restartRequired = false;

    if (selectedIndex >= mods.length) selectedIndex = mods.length - 1;
    if (selectedIndex < 0) selectedIndex = 0;
    hoveredIndex = -1;

    rebuildRows();
    updateSummary();
    updatePath();
    updateNotice();
    updateRestartButton();
    refreshDetails();

    // 重新读盘之后指纹也变了，更新基线，免得下一帧又报"有变化"。
    watchSignature = ModRegistry.folderSignature();
  }

  /**
   * 热加载：把 `mods/` 重新交给 Polymod 载入一次，**不重启游戏**。
   *
   * 覆盖三种常见迭代场景：
   * - 刚把新模组拖进 `mods/`；
   * - 改了模组里的 Lua 脚本 / 图片 / 谱面；
   * - 开关了一组模组，想立刻看效果（而不是重启）。
   *
   * `forceReloadAssets()` 会 `Polymod.clearScripts()` + `loadEnabledMods()` 再把各个注册表
   * （歌、关卡、角色、事件、贴纸…）重新读一遍，所以是"真正的"热加载；代价是有一秒左右的卡顿。
   */
  function hotReload():Void
  {
    if (hotReloading) return;
    hotReloading = true;

    final dirsBefore:Int = ModRegistry.installedDirs().length;

    try
    {
      PolymodHandler.forceReloadAssets();
    }
    catch (e:Dynamic)
    {
      hotReloading = false;
      trace(' WARNING '.warning() + '[ModsMenu] Hot reload failed: $e');
      NotificationCenter.error(L10n.t('mods.ui_热加载失败_a4e71b'), '' + e);
      return;
    }

    reload();

    hotReloading = false;

    final dirsAfter:Int = ModRegistry.installedDirs().length;
    NotificationCenter.success(L10n.t('mods.ui_模组已热加载_5c0890'), L10n.t('mods.ui_已重新读取dirsAft_16b937', [dirsAfter]));

    trace('[ModsMenu] Hot reload: $dirsBefore -> $dirsAfter mod(s).');
  }

  function rebuildRows():Void
  {
    if (listScroll == null) return;

    listScroll.clearRows();
    rows = [];

    if (mods.length == 0)
    {
      var empty:Label = FlatUI.caption(L10n.t('mods.ui_没有检测到任何MODn把_324d7d'), 15, FlatUI.TEXT_DIM);
      empty.percentWidth = 100;
      empty.textAlign = 'center';
      // 空状态占两个槽，文字就是两行。
      empty.height = ROW_SLOT * 2 - 8;
      listScroll.addRow(empty, 2);
      return;
    }

    for (index in 0...mods.length)
    {
      rows.push(buildRow(index));
    }

    refreshRowVisuals();
    scrollSelectionIntoView();
  }

  function buildRow(index:Int):ModRow
  {
    var entry:ModInfo = mods[index];
    var enabled:Bool = isEnabled(entry.dirName);

    var card:Box = FlatUI.row(FlatUI.ROW);
    card.paddingLeft = ROW_PADDING;
    card.paddingRight = ROW_PADDING;
    FlatUI.applyFont(card);

    var line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.horizontalSpacing = GAP;
    FlatUI.applyFont(line);
    card.addComponent(line);

    var tag:Label = FlatUI.caption(formatTag(entry.format), 12, formatColor(entry.format));
    tag.width = TAG_WIDTH;
    line.addComponent(tag);

    var name:Label = FlatUI.caption('', 16, FlatUI.TEXT);
    name.percentWidth = 100;
    line.addComponent(name);

    // 状态只有"已启用/已禁用"两句话，开关本身已经画出来了，所以这里不再留一列文字宽度，
    // 把宽度留给标题（MOD 名字普遍很长）。
    var toggle:FlatSwitch = new FlatSwitch(enabled);
    toggle.verticalAlign = 'center';
    line.addComponent(toggle);

    card.onClick = function(_:MouseEvent) select(index);

    // 点开关会冒泡到行上（选中的那行也跟着刷新），但只有开关会改状态。
    toggle.onToggled = function()
    {
      if (syncingRow) return;
      setEnabled(entry.dirName, toggle.selected);
    };

    listScroll.addRow(card);

    var row:ModRow = {
      card: card,
      tag: tag,
      name: name,
      toggle: toggle,
      fill: FlatUI.ROW
    };

    name.text = fitText(entry.title, nameWidth(), 16);
    return row;
  }

  function isEnabled(dirName:String):Bool
  {
    return enabledDirs.contains(dirName);
  }

  /**
   * 改一个 MOD 的启用状态：写存档、标重启、刷新界面。
   */
  function setEnabled(dirName:String, value:Bool):Void
  {
    if (isEnabled(dirName) == value) return;

    if (value)
    {
      if (!enabledDirs.contains(dirName)) enabledDirs.push(dirName);
    }
    else
    {
      enabledDirs.remove(dirName);
    }

    playConfirm();
    persist();
    refreshRowVisuals();
    updateSummary();
    updateNotice();
    updateRestartButton();
    refreshDetails();
  }

  function enableAll():Void
  {
    if (mods.length == 0) return;

    enabledDirs = [for (entry in mods) entry.dirName];
    playConfirm();
    persist();
    refreshRowVisuals();
    updateSummary();
    updateNotice();
    updateRestartButton();
    refreshDetails();
  }

  /**
   * 打开「新建 Psych 模组」向导。
   *
   * 生成的是 Psych 标准目录，而不是一个只有 `pack.json` 的空壳 —— 模组作者接着就能把
   * 铺面、角色、舞台放进对应文件夹，调试菜单里的编辑器也能直接读写这些 JSON。
   */
  function openPsychModWizard():Void
  {
    new PsychModWizardDialog(function(folder:String)
    {
      // 向导已经在磁盘上建好目录，这里只负责让模组菜单和启用列表看到它。
      ModRegistry.refresh();
      reload();

      var index:Int = -1;
      for (i in 0...mods.length)
      {
        if (mods[i].dirName == folder)
        {
          index = i;
          break;
        }
      }

      if (index >= 0)
      {
        setEnabled(folder, true);
        select(index);
      }

      noticeLabel.text = '已创建模组：“$folder”。重启游戏后加载内容。';
      updateRestartButton();
    }).showDialog(true);
  }

  function disableAll():Void
  {
    if (mods.length == 0) return;

    enabledDirs = [];
    playConfirm();
    persist();
    refreshRowVisuals();
    updateSummary();
    updateNotice();
    updateRestartButton();
    refreshDetails();
  }

  /**
   * 把启用列表写回存档。
   *
   * 空列表在存档里的含义是"从没配置过"（等于全开），所以 `Save.setEnabledModDirs()`
   * 会把它换成 `polymod:none` 哨兵；这里只负责排序（同时就是 Polymod 的加载顺序）。
   */
  function persist():Void
  {
    var sorted:Array<String> = enabledDirs.copy();
    sorted.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    enabledDirs = sorted;

    Save.instance.setEnabledModDirs(enabledDirs);
    // 同步写回 `mods/modsList.txt`（Psych 的格式），让这份 mods 文件夹在 Psych 里也能保持同样的
    // 开关与加载顺序，同时给下次启动的「新装 mod 自动启用」留一个对比基准。
    ModRegistry.writeModsList();
    restartRequired = true;
  }

  // ========================================================================
  // 列表外观
  // ========================================================================

  function refreshRowVisuals():Void
  {
    for (index in 0...rows.length)
    {
      refreshRow(index);
    }
  }

  function refreshRow(index:Int):Void
  {
    if (index < 0 || index >= rows.length || index >= mods.length) return;

    var row:ModRow = rows[index];
    var entry:ModInfo = mods[index];
    var enabled:Bool = isEnabled(entry.dirName);
    var selected:Bool = (index == selectedIndex);
    var hovered:Bool = (index == hoveredIndex);

    var fill:Int = selected ? FlatUI.ACCENT_SOFT : (hovered ? FlatUI.ROW_HOVER : FlatUI.ROW);
    if (row.fill != fill)
    {
      row.fill = fill;
      row.card.customStyle.backgroundColor = fill;
      FlatUI.repaint(row.card);
    }

    row.name.color = enabled ? FlatUI.TEXT : FlatUI.TEXT_DIM;

    // 程序化同步开关：不加标志的话 `onToggled` 会把这次刷新当成用户点击，再写一次存档。
    if (row.toggle.selected != enabled)
    {
      syncingRow = true;
      row.toggle.selected = enabled;
      syncingRow = false;
    }
  }

  function select(index:Int):Void
  {
    if (index < 0 || index >= mods.length) return;
    if (index == selectedIndex) return;

    selectedIndex = index;
    playScroll();
    refreshRowVisuals();
    refreshDetails();
    scrollSelectionIntoView();
  }

  function moveSelection(delta:Int):Void
  {
    if (mods.length == 0 || delta == 0) return;

    var next:Int = selectedIndex + delta;
    if (next >= mods.length) next = 0;
    if (next < 0) next = mods.length - 1;

    if (next == selectedIndex) return;

    selectedIndex = next;
    playScroll();
    refreshRowVisuals();
    refreshDetails();
    scrollSelectionIntoView();
  }

  function scrollSelectionIntoView():Void
  {
    if (listScroll == null) return;

    var visibleRows:Int = Std.int(listScroll.height / listScroll.slotHeight);
    if (visibleRows < 1) visibleRows = 1;

    if (selectedIndex < listScroll.scrollOffset) listScroll.scrollTo(selectedIndex);
    else if (selectedIndex >= listScroll.scrollOffset + visibleRows) listScroll.scrollTo(selectedIndex - visibleRows + 1);
  }

  function toggleSelected():Void
  {
    if (mods.length == 0) return;

    var entry:ModInfo = mods[selectedIndex];
    setEnabled(entry.dirName, !isEnabled(entry.dirName));
  }

  // ========================================================================
  // 详情面板
  // ========================================================================

  function refreshDetails():Void
  {
    if (mods.length == 0)
    {
      detailTitle.text = L10n.t('mods.ui_没有检测到MOD_dde955');
      detailTitle.color = FlatUI.TEXT_DIM;
      detailTag.text = '';
      detailAuthor.text = L10n.t('mods.ui_把MOD文件夹放进游戏的_12f87c');
      detailDesc.text = '';
      detailDesc.height = 0;
      showIcon(null);
      return;
    }

    var entry:ModInfo = mods[selectedIndex];
    var textWidth:Float = detailTextWidth();

    detailTitle.text = fitText(entry.title, detailTitleWidth(), 24);
    detailTitle.color = formatColor(entry.format);
    detailTag.text = formatTag(entry.format);
    detailTag.color = formatColor(entry.format);

    detailAuthor.text = L10n.t('mods.ui_作者_e7eefe') + (entry.author.length > 0 ? entry.author : L10n.t('mods.ui_未注明_83c916'));

    // 详情区只放作者 + 介绍。格式/版本/API/许可证/文件夹/内容清单/周目明细这些
    // 「模组详细内容」不再显示 —— 玩家在这一页只需要知道这个 MOD 是什么、讲什么。
    detailDesc.text = wrapText(entry.description.length > 0 ? entry.description : L10n.t('mods.ui_该MOD没有提供描述_448926'), textWidth, 15, 8);
    detailDesc.height = countLines(detailDesc.text) * 22;

    showIcon(entry);
  }

  function updateSummary():Void
  {
    var counts: {psych:Int, vslice:Int, codename:Int, micro:Int, unknown:Int} = ModRegistry.countByFormat();

    var parts:Array<String> = ['Psych ' + counts.psych, 'V-Slice ' + counts.vslice];
    if (counts.codename > 0) parts.push('Codename ' + counts.codename);
    if (counts.micro > 0) parts.push('MicroMod ' + counts.micro);
    if (counts.unknown > 0) parts.push(L10n.t('mods.ui_未知_247287') + counts.unknown);

    summaryLabel.text = parts.join('  ·  ') + L10n.t('mods.ui_已启用_edb9b8') + enabledDirs.length + '/' + mods.length;
  }

  /**
   * 显示 MOD 真正被读取的目录。
   *
   * 桌面端调试构建的模组目录与 release 一致，都是 exe 同级的 `mods/`
   * （core assets 仍重定向到仓库根 `assets/`，但模组不再指向 `example_mods`）；
   * macOS 调试构建仍重定向到仓库根的 `example_mods/`。
   * 写清真实路径是回答"我该把 MOD 放哪"最快的办法。
   */
  function updatePath():Void
  {
    var root:Null<String> = ModRegistry.modsRoot();
    var label:String = L10n.t('mods.ui_MOD目录_6272b5') + (root ?? PolymodHandler.getModFolder());

    #if android
    // 根目录 mod 需要「所有文件访问」，没授权时直接把原因写在路径后面，
    // 比让玩家看到"空列表"要好懂得多。
    if (!PolymodHandler.hasRootStorageAccess())
    {
      label = L10n.t('mods.ui_MOD目录_6272b5') + PolymodHandler.androidRootModFolder() + L10n.t('mods.ui_未授权点右下授予存储权限_490709');
    }
    #end

    pathLabel.text = ellipsizePath(label, detailPanelWidth() - 40, 12);
  }

  /// 底栏左侧那句话：没改动时是操作提示，有改动时变成重启提醒。
  function updateNotice():Void
  {
    noticeLabel.text = restartRequired ? L10n.t('mods.ui_MOD列表已修改重启游戏_e3b4cd') : L10n.t('mods.ui_选择Enter启用禁用E_9f8882');
    noticeLabel.color = restartRequired ? WARN_COLOR : FlatUI.TEXT_DIM;
  }

  /// 「重启游戏」在有未生效改动时变成警告色，否则是普通按钮。
  function updateRestartButton():Void
  {
    if (restartButton == null) return;

    var fill:Int = restartRequired ? WARN_COLOR : FlatUI.ACCENT;
    restartButton.customStyle.backgroundColor = fill;
    restartButton.customStyle.backgroundColorEnd = fill;
    restartButton.color = restartRequired ? 0x101010 : FlatUI.TEXT;
    FlatUI.repaint(restartButton);
  }

  // ========================================================================
  // 图标
  // ========================================================================

  function showIcon(entry:Null<ModInfo>):Void
  {
    // 图标是懒加载的（启动扫描不再读 pack.png），所以这里判 null 必须走注册表。
    if (entry == null || ModRegistry.iconBytesOf(entry.dirName) == null)
    {
      currentIcon = null;
      iconGroup.forEach(function(icon:FlxSprite) icon.visible = false);
      return;
    }

    var icon:FlxSprite = fetchIcon(entry);
    currentIcon = icon;

    iconGroup.forEach(function(other:FlxSprite) other.visible = (other == icon));
    layoutIcon();
  }

  /**
   * 把当前图标摆进左侧那块 150×150 的占位方块中央。
   *
   * 每帧调一次：HaxeUI 的布局可能比 `create()` 晚一帧才算出真实位置，只算一次会摆歪。
   */
  function layoutIcon():Void
  {
    if (currentIcon == null) return;

    if (iconBox == null || !(iconBox.width > 1) || !(iconBox.height > 1))
    {
      currentIcon.visible = false;
      return;
    }

    currentIcon.visible = iconGroup.visible;

    var width:Float = currentIcon.frameWidth * currentIcon.scale.x;
    var height:Float = currentIcon.frameHeight * currentIcon.scale.y;

    currentIcon.x = iconBox.screenLeft + (iconBox.width - width) / 2;
    currentIcon.y = iconBox.screenTop + (iconBox.height - height) / 2;
  }

  /**
   * 取（并缓存）一个 MOD 的图标精灵。
   *
   * 每个 MOD 一个精灵、图形装好就不再换：`loadGraphic()` 会销毁被替换掉的帧数据，
   * 而 Flixel 的位图缓存也可能回收被多个精灵共享的图形，共用一个精灵迟早会拿到空帧。
   */
  function fetchIcon(entry:ModInfo):FlxSprite
  {
    var existing:Null<FlxSprite> = iconCache.get(entry.dirName);
    if (existing != null) return existing;

    var icon:FlxSprite = new FlxSprite();
    icon.antialiasing = true;
    icon.scrollFactor.set(0, 0);

    var graphic:Null<FlxGraphic> = null;
    var iconBytes:Null<haxe.io.Bytes> = ModRegistry.iconBytesOf(entry.dirName);

    if (iconBytes != null)
    {
      try
      {
        var bitmapData:BitmapData = BitmapData.fromBytes(ByteArray.fromBytes(iconBytes));
        if (bitmapData != null) graphic = FlxG.bitmap.add(bitmapData, false, 'modIcon:${entry.dirName}');
      }
      catch (e:Dynamic)
      {
        trace('[ModsMenu] 无法解码 mod "${entry.dirName}" 的图标：$e');
      }
    }

    if (graphic != null)
    {
      var sheetWidth:Int = graphic.width;
      var sheetHeight:Int = graphic.height;

      // Psych 允许 `pack.png` 是横向序列帧（每格正方形），只显示第一格而不是整条压扁。
      if (sheetHeight > 0 && sheetWidth > sheetHeight)
      {
        icon.loadGraphic(graphic, true, sheetHeight, sheetHeight);
      }
      else
      {
        icon.loadGraphic(graphic, false, sheetWidth, sheetHeight);
      }

      // 统一塞进 150×150：小图不放大，大图等比缩小。
      var scaleFactor:Float = Math.min(1.0, ICON_SIZE / Math.max(icon.frameWidth, icon.frameHeight));
      icon.scale.set(scaleFactor, scaleFactor);
    }
    else
    {
      icon.makeGraphic(Std.int(ICON_SIZE), Std.int(ICON_SIZE), 0x2A2A3A);
    }

    icon.updateHitbox();
    icon.visible = false;

    iconCache.set(entry.dirName, icon);
    iconGroup.add(icon);
    return icon;
  }

  // ========================================================================
  // 操作
  // ========================================================================

  function restartGame():Void
  {
    playConfirm();
    closeConfirm();

    if (FlxG.sound.music != null) FlxG.sound.music.fadeOut(0.3, 0);

    FlxG.camera.fade(0xFF000000, 0.5, false, function()
    {
      FlxG.resetGame();
    }, false);
  }

  function exitMenu():Void
  {
    // 改动只有重启才生效，所以先问一句，而不是直接回主菜单假装什么都没发生。
    if (restartRequired)
    {
      playCancel();
      showConfirm();
      return;
    }

    leaveMenu();
  }

  function leaveMenu():Void
  {
    Cursor.hide();
    // 帘幕盖住之后再重建主菜单（它要重建菜单列并开始预热歌单）。
    // `leaveTo` 内部会按目标类型决定是否跳过 `MainMenuState` 的黑场淡入。
    FlatWipe.leaveTo(() -> new MainMenuState());
  }

  function showConfirm():Void
  {
    closeConfirm();

    var overlay:Box = new Box();
    overlay.percentWidth = 100;
    overlay.percentHeight = 100;
    // `styleString` 才能写 rgba；圆角与配色跟设置页的确认框保持一致。
    overlay.styleString = 'background-color: rgba(0, 0, 0, 0.72); horizontal-alignment: center; vertical-alignment: center;';
    FlatUI.applyFont(overlay);

    root.addComponent(overlay);

    var dialog:Box = FlatUI.solid(FlatUI.PANEL, 14, 620, 176);
    dialog.padding = 24;
    FlatUI.applyFont(dialog);
    overlay.addComponent(dialog);

    var column:VBox = new VBox();
    column.percentWidth = 100;
    column.percentHeight = 100;
    column.verticalSpacing = 12;
    FlatUI.applyFont(column);
    dialog.addComponent(column);

    var title:Label = FlatUI.caption(L10n.t('mods.ui_MOD列表已修改_2acab3'), 22, FlatUI.TEXT);
    title.customStyle.fontBold = true;
    title.percentWidth = 100;
    title.textAlign = 'center';
    column.addComponent(title);

    var desc:Label = FlatUI.caption(L10n.t('mods.ui_MOD只在游戏启动时加载_72c367'), 14, FlatUI.TEXT_DIM);
    desc.percentWidth = 100;
    desc.textAlign = 'center';
    desc.height = 22;
    column.addComponent(desc);

    var buttons:HBox = new HBox();
    buttons.percentWidth = 100;
    buttons.horizontalSpacing = 12;
    FlatUI.applyFont(buttons);
    column.addComponent(buttons);

    // 两个按钮都用定宽：HBox 不会替超额的 percentWidth 收缩，50/50 再加间隔会溢出对话框。
    var restart:Button = FlatUI.button(L10n.t('mods.ui_重启游戏_30aa77'), true);
    restart.width = 272;
    restart.height = 40;
    restart.onClick = function(_:MouseEvent) restartGame();
    buttons.addComponent(restart);

    var back:Button = FlatUI.button(L10n.t('mods.ui_返回主菜单_5fd6a5'));
    back.width = 272;
    back.height = 40;
    back.onClick = function(_:MouseEvent)
    {
      closeConfirm();
      leaveMenu();
    };
    buttons.addComponent(back);

    // 图标精灵是 flixel 对象，画在 HaxeUI 之上（见 `create()`），弹框时先收起来。
    iconGroup.visible = false;

    cursorTargets.push(restart);
    cursorTargets.push(back);

    confirmOverlay = overlay;
  }

  function closeConfirm():Void
  {
    if (confirmOverlay != null)
    {
      // 弹框里的两个按钮从光标命中列表里去掉，避免弹框关掉后还残留手型判定。
      while (cursorTargets.length > 4)
        cursorTargets.pop();

      root.removeComponent(confirmOverlay);
      confirmOverlay = null;
    }

    iconGroup.visible = true;
  }

  function playScroll():Void
  {
    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.6);
  }

  function playConfirm():Void
  {
    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.8);
  }

  function playCancel():Void
  {
    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.8);
  }

  // ========================================================================
  // 每帧
  // ========================================================================

  override function update(elapsed:Float):Void
  {
    // 基类负责滚轮 / 拖动 / 滚动条与提示层。
    super.update(elapsed);

    updateHover();
    updateCursor();
    layoutIcon();
    handleKeys();
    watchModsFolder(elapsed);

    // 窗口被拉伸：详情文字要按新宽度重新折行。
    if (lastLayoutWidth > 0 && Math.abs(FlxG.width - lastLayoutWidth) > 1)
    {
      lastLayoutWidth = FlxG.width;
      refreshDetails();
      updatePath();
    }
    else if (lastLayoutWidth < 0 && iconBox != null && iconBox.width > 1)
    {
      lastLayoutWidth = FlxG.width;
      refreshDetails();
      updatePath();
    }
  }

  /**
   * 悬停高亮。
   *
   * 不用 HaxeUI 的 `onMouseOver`：行里还嵌着 `Label` 和开关，指针在子组件之间移动时会反复
   * in/out，高亮会闪。这里每帧拿屏幕矩形自己判断（行数最多几十个，开销可忽略）。
   */
  function updateHover():Void
  {
    var found:Int = -1;

    for (index in 0...rows.length)
    {
      if (hoveringComponent(rows[index].card, FlxG.mouse.x, FlxG.mouse.y))
      {
        found = index;
        break;
      }
    }

    if (found == hoveredIndex) return;

    var previous:Int = hoveredIndex;
    hoveredIndex = found;

    refreshRow(previous);
    refreshRow(found);
  }

  /// 压在可点的东西上换成手型，否则普通箭头。
  function updateCursor():Void
  {
    var pointer:Bool = false;

    for (target in cursorTargets)
    {
      if (hoveringComponent(target, FlxG.mouse.x, FlxG.mouse.y))
      {
        pointer = true;
        break;
      }
    }

    if (!pointer && hoveredIndex >= 0 && hoveredIndex < rows.length)
    {
      pointer = hoveringComponent(rows[hoveredIndex].card, FlxG.mouse.x, FlxG.mouse.y);
    }

    var mode:CursorMode = pointer ? Pointer : Default;
    if (Cursor.cursorMode != mode) Cursor.cursorMode = mode;
  }

  /// 屏幕坐标是否落在这个组件上，且它（含所有祖先）当前可见。
  static function hoveringComponent(comp:Null<Component>, mouseX:Float, mouseY:Float):Bool
  {
    if (comp == null) return false;

    var width:Float = comp.width;
    var height:Float = comp.height;
    if (!(width > 0) || !(height > 0)) return false;

    // 滚动列表用 `visible` 裁掉视口外的行，隐藏的行不该抢光标。
    var cur:Null<Component> = comp;
    var guard:Int = 0;
    while (cur != null && guard < 32)
    {
      if (!cur.visible || cur.hidden) return false;
      cur = cur.parentComponent;
      guard++;
    }

    var left:Float = comp.screenLeft;
    var top:Float = comp.screenTop;
    return mouseX >= left && mouseX <= left + width && mouseY >= top && mouseY <= top + height;
  }

  function handleKeys():Void
  {
    var p1:Controls = PlayerSettings.player1.controls;

    // 热加载：F5（桌面）。放在最前面，任何时候都能用，包括有弹框时。
    if (FlxG.keys.justPressed.F5)
    {
      if (confirmOverlay != null) closeConfirm();
      hotReload();
      return;
    }

    // 弹框优先，其余输入全部忽略。
    if (confirmOverlay != null)
    {
      if (p1.BACK_P) closeConfirm();
      else if (p1.ACCEPT_P) restartGame();
      return;
    }

    if (p1.BACK_P)
    {
      exitMenu();
      return;
    }

    if (mods.length == 0) return;

    if (p1.UI_UP_P) moveSelection(-1);
    else if (p1.UI_DOWN_P) moveSelection(1);
    else if (p1.ACCEPT_P) toggleSelected();
  }

  /**
   * 盯着 `mods/` 目录，发现外部变化就自动重扫。
   *
   * 场景：玩家在游戏运行时把新模组拖进 `mods/`、删掉一个、或者用编辑器改了里面的文件。
   * 以前必须退出重进（甚至重启游戏）才看得见；现在最多 1 秒后列表自己刷新并弹一条提示。
   *
   * 只做 `readDirectory` + 每个目录一次 `stat`，不做 JSON 解析 —— 真正昂贵的分类被
   * `ModRegistry` 的 mtime 缓存挡住了，所以 1 秒一次也不会掉帧。
   */
  function watchModsFolder(elapsed:Float):Void
  {
    if (hotReloading) return;

    watchAccum += elapsed;
    if (watchAccum < WATCH_INTERVAL) return;
    watchAccum = 0;

    var signature:String = ModRegistry.folderSignature();

    if (watchSignature == null)
    {
      watchSignature = signature;
      return;
    }

    if (watchSignature == signature) return;

    watchSignature = signature;

    final before:Int = mods.length;
    reload();

    final added:Int = mods.length - before;
    if (added > 0)
    {
      NotificationCenter.info(L10n.t('mods.ui_检测到新模组_a6f663'), L10n.t('mods.ui_已自动加入列表共mods_ad1728', [mods.length]));
    }
    else
    {
      // 少了或改了内容：不打扰玩家，只更新列表。
      trace('[ModsMenu] mods/ changed on disk, list refreshed (${mods.length} mod(s)).');
    }
  }

  // ========================================================================
  // 排版小工具
  // ========================================================================

  /// 列表与详情里显示的格式标记。
  static function formatTag(format:ModFormat):String
  {
    switch (format)
    {
      case ModFormat.Psych:
        return 'PSYCH';
      case ModFormat.VSlice:
        return 'V-SLICE';
      case ModFormat.Codename:
        return 'CODENAME';
      case ModFormat.AssetsMod:
        return L10n.t('mods.ui_资源包_66e3b5');
      case ModFormat.BaseGame:
        return L10n.t('mods.ui_内容包_8fcf4c');
      case ModFormat.MicroMod:
        return 'MICROMOD';
      default:
        return L10n.t('mods.ui_未知_1622dc');
    }
  }

  /// 格式对应的颜色，让人不用读字也能分辨两种引擎。
  static function formatColor(format:ModFormat):Int
  {
    switch (format)
    {
      case ModFormat.Psych:
        return TAG_PSYCH;
      case ModFormat.VSlice:
        return TAG_VSLICE;
      case ModFormat.Codename:
        return TAG_CODENAME;
      case ModFormat.AssetsMod:
        return TAG_ASSETSMOD;
      case ModFormat.BaseGame:
        return TAG_BASEGAME;
      case ModFormat.MicroMod:
        return TAG_MICROMOD;
      default:
        return TAG_UNKNOWN;
    }
  }

  /// 列表行的内容宽度：面板宽 - 内边距 - 滚动条 - 行的左右内边距。
  function listRowWidth():Float
  {
    var panelWidth:Float = FlxG.width * LIST_WIDTH / 100;
    return Math.max(120, panelWidth - PANEL_PADDING * 2 - SCROLL_BAR_SPACE - ROW_PADDING * 2);
  }

  /// 行内标题可用宽度：扣掉格式标签、开关和两段间隔。
  function nameWidth():Float
  {
    return Math.max(60, listRowWidth() - TAG_WIDTH - FlatSwitch.WIDTH - GAP * 2);
  }

  function detailPanelWidth():Float
  {
    return FlxG.width * (100 - LIST_WIDTH) / 100;
  }

  /// 详情正文的宽度：面板宽 - 内边距 - 与图标的间隔 - 图标。
  function detailTextWidth():Float
  {
    return Math.max(160, detailPanelWidth() - 40 - 18 - ICON_SIZE);
  }

  /// 标题与格式标签同处一行，标题让出标签的位置。
  function detailTitleWidth():Float
  {
    return Math.max(120, detailPanelWidth() - 40 - 70);
  }

  static function countLines(text:Null<String>):Int
  {
    if (text == null || text.length == 0) return 0;

    var lines:Int = 1;
    for (i in 0...text.length)
    {
      if (text.charCodeAt(i) == 10) lines++;
    }
    return lines;
  }

  /**
   * 按像素宽度折行。
   *
   * HaxeUI 的 `Label` 在固定宽度下确实会自己换行，但 flixel 后端"先量高度再定宽"的顺序
   * 会让第一帧算成单行，随后又不会重新量 —— 结果就是长描述被截成一行。这里手工插入换行符
   * 再显式给高度，跨后端行为一致，也和 `ModBrowserState` 的文字估算口径相同。
   */
  static function wrapText(text:String, maxWidth:Float, fontSize:Float, maxLines:Int = 16):String
  {
    if (text == null) return '';
    if (!(maxWidth > 8)) return text;

    var output:Array<String> = [];

    for (paragraph in text.split('\n'))
    {
      if (paragraph.length == 0)
      {
        output.push('');
        continue;
      }

      var line:String = '';
      var width:Float = 0;

      for (i in 0...paragraph.length)
      {
        var ch:String = paragraph.charAt(i);
        var advance:Float = charWidth(ch, fontSize);

        if (width + advance > maxWidth && line.length > 0)
        {
          output.push(line);
          line = '';
          width = 0;
        }

        line += ch;
        width += advance;
      }

      if (line.length > 0) output.push(line);
    }

    if (output.length > maxLines)
    {
      output = output.slice(0, maxLines);
      output[maxLines - 1] = ellipsizeLine(output[maxLines - 1], maxWidth, fontSize);
    }

    return output.join('\n');
  }

  /// 单行截断并补省略号（列表标题用）。
  static function fitText(text:String, maxWidth:Float, fontSize:Float):String
  {
    if (text == null) return '';
    if (!(maxWidth > 8)) return text;
    if (measureText(text, fontSize) <= maxWidth) return text;

    var trimmed:String = text;
    while (trimmed.length > 1 && measureText(trimmed, fontSize) + fontSize > maxWidth)
    {
      trimmed = trimmed.substr(0, trimmed.length - 1);
    }

    return trimmed + '…';
  }

  /**
   * 路径从**前面**截断，保住最后一段。
   *
   * `D:\…\mods` 才有用，因为玩家要知道的就是最后那个文件夹名。
   */
  static function ellipsizePath(value:String, maxWidth:Float, fontSize:Float):String
  {
    if (value == null) return '';
    if (!(maxWidth > 8)) return value;
    if (measureText(value, fontSize) <= maxWidth) return value;

    var trimmed:String = value;
    while (trimmed.length > 1 && measureText(trimmed, fontSize) + fontSize > maxWidth)
    {
      trimmed = trimmed.substr(1);
    }

    return '…' + trimmed;
  }

  static function ellipsizeLine(line:String, maxWidth:Float, fontSize:Float):String
  {
    if (measureText(line, fontSize) + fontSize <= maxWidth) return line + '…';

    var trimmed:String = line;
    while (trimmed.length > 1 && measureText(trimmed, fontSize) + fontSize > maxWidth)
    {
      trimmed = trimmed.substr(0, trimmed.length - 1);
    }

    return trimmed + '…';
  }

  static function measureText(text:String, fontSize:Float):Float
  {
    if (text == null || text.length == 0) return 0;

    var width:Float = 0;
    for (i in 0...text.length)
    {
      width += charWidth(text.charAt(i), fontSize);
    }
    return width;
  }

  /// CJK 按全宽、其余按约 0.56 宽估算（与 `ModBrowserState.fitText` 同一口径）。
  static function charWidth(ch:String, fontSize:Float):Float
  {
    return ch.charCodeAt(0) < 0x2E80 ? fontSize * 0.56 : fontSize;
  }
}

/**
 * 列表行的句柄：卡片 + 标签 + 标题 + 开关，外加当前底色（避免每帧重复触发重绘）。
 */
private typedef ModRow =
{
  card:Box,
  tag:Label,
  name:Label,
  toggle:FlatSwitch,
  fill:Int
}
