package funkin.ui.mods.browser;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.text.FlxInputText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxTimer;
import flixel.util.FlxColor;
import funkin.api.gamebanana.GameBanana;
import funkin.api.gamebanana.GameBananaFile;
import funkin.api.gamebanana.GameBananaFileList;
import funkin.api.gamebanana.GameBananaMod;
import funkin.api.gamebanana.GameBananaPage;
import funkin.api.gamebanana.GameBananaRequest;
import funkin.Paths;
import funkin.input.Cursor;
import funkin.input.Cursor.CursorMode;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.util.FileUtil;
import funkin.util.WindowUtil;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.containers.Absolute;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.core.Component;
import haxe.ui.events.MouseEvent;
import lime.utils.Bytes;
import openfl.display.BitmapData;

/**
 * 在线模组浏览器：从 GameBanana 拉 FNF 的 mod 列表，选中后直接下载并解包进 `mods/`。
 *
 * 界面沿用扁平化那一套（`FlatUI` / `FlatScroll` / `FlatUIState`），左侧列表、右侧详情。
 *
 * 几个绕不开的实现约束（都在后面各自的注释里写了原因）：
 * - 预览图/进度条不走 HaxeUI：haxeui-flixel 后端的 `Image` 只吃内嵌资源帧，进度条也没皮肤，
 *   所以这两样用 flixel 自己画，按 HaxeUI 占位控件的屏幕矩形贴上去；
 * - 搜索框用 `FlxInputText`（flixel 自带的输入框），HaxeUI 的 `TextField` 在这个后端上
 *   拿不到键盘；
 * - 下载走 `GameBananaRequest`（lime 的 URLLoader），解包在 `ModInstaller`。
 *
 * 入口：主菜单 → 模组下载。
 *
 * 不开 `@:nullSafety`：这里的控件字段都是"create() 里建、之后一直存在"的形状，
 * 强制让它们可空会把每一处访问都写成 `?.`，反而看不清真正的空值风险（与 `OptionsState` 一致）。
 */
class ModBrowserState extends FlatUIState
{
  // ---- 布局 ----
  static inline final LIST_WIDTH:Float = 45; // 百分比
  static inline final ROW_SLOT:Float = 64;
  static inline final ROW_RADIUS:Float = 10;
  static inline final PREVIEW_HEIGHT:Float = 246;

  // ---- 配色：行的两档底色直接取 `FlatUI`，与「设置」「模组」两页保持同一块色板 ----
  static inline final PREVIEW_BG:Int = 0x0C0C12;

  // ---- 字体 ----
  /// 搜索框是 flixel 的 `FlxInputText`（HaxeUI 的输入框在这个后端拿不到键盘），
  /// 它自己加载字体文件，所以这里要的是路径而不是 HaxeUI 的族名。
  static inline final INPUT_FONT:String = Paths.UI_FONT_FILE;

  // ---- 数据 ----
  var mods:Array<GameBananaMod> = [];
  var selectedIndex:Int = -1;
  var currentPage:Int = 1;
  var sortId:String = 'default';
  var searchKeyword:String = '';
  var hasMorePages:Bool = false;
  var loadingList:Bool = false;
  var installed:Map<Int, String> = [];

  var files:Array<GameBananaFile> = [];
  var fileIndex:Int = 0;
  var loadingFiles:Bool = false;
  var downloading:Bool = false;

  // ---- 界面 ----
  var listScroll:FlatScroll;
  var rowCards:Array<Box> = [];
  var rowTitles:Array<Label> = [];
  var rowTags:Array<Label> = [];
  /// 每行当前底色：悬停事件会连发，记下来就只在真正变色时重绘。
  var rowFills:Array<Int> = [];

  var pageLabel:Label;
  var prevButton:Button;
  var nextButton:Button;
  var refreshButton:Button;
  var statusLabel:Label;
  var downloadButton:Button;
  var folderButton:Button;
  var siteButton:Button;

  var nameLabel:Label;
  var metaLabel:Label;
  var fileLabel:Label;
  var previewHint:Label;

  var previewBox:Box;
  var progressTrack:Box;
  var progressFill:Box;
  var progressGroup:Absolute;

  var sortButtons:Array<Button> = [];

  /// 鼠标移上去要变成"手型"的控件（按钮 / 列表行 / 预览图 / 搜索框）。
  /// 每帧做一次矩形命中，不依赖 haxeui 的 hover 事件（那个在子组件之间会抖）。
  var clickables:Array<Component> = [];

  /// 搜索框（flixel 原生输入框，浮在 HaxeUI 上方）。
  var searchInput:FlxInputText;
  var searchBox:Box;
  var searchPlaceholder:Label;

  // ---- 自定义链接下载 ----
  /// 「链接下载」整行（藏在 `body` 与 `footer` 之间；HaxeUI 的 `visible=false` 不占布局）。
  var urlRow:HBox;
  var urlBox:Box;
  /// 自定义直链的输入框（flixel 原生输入框，同 `searchInput` 的原因）。
  var urlInput:FlxInputText;
  var urlPlaceholder:Label;
  var urlVisible:Bool = false;
  var linkButton:Button;
  /// 自定义直链体积未知时，进度条走假进度动画（服务器不回 Content-Length 时 ratio 拿不到）。
  var progressIndeterminate:Bool = false;

  /// 预览图（flixel 绘制，按 `previewBox` 的矩形摆放）。
  var previewSprite:FlxSprite;
  var previewGraphic:Null<FlxGraphic> = null;
  /// 预览图请求序号：切换 mod 时旧图的回调要能丢弃，否则会串图。
  /// 上次做 contain 缩放时的框尺寸与图，用来避免每帧重算。
  var previewFitWidth:Float = -1;
  var previewFitHeight:Float = -1;
  var previewFitGraphic:Null<FlxGraphic> = null;
  var previewToken:Int = 0;
  var previewCursor:Int = 0;

  /// 正在写盘：这段时间不接受新的下载请求。
  var installing:Bool = false;

  /// 下载进度 0~1，由 `applyProgressWidth()` 换算成像素宽度。
  var progressRatio:Float = 0;

  /// 本次下载实际用了几条连接（只用于状态栏显示）。
  var activeConnections:Int = 1;

  /// 上次刷新进度文字的时间戳（秒），配合 `STATUS_INTERVAL` 做节流。
  var lastStatusTime:Float = -999;
  static inline final STATUS_INTERVAL:Float = 0.125;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    // 主菜单/标题画面是不显示鼠标的（`TitleState` 里 `Cursor.hide()`），而这一页**全靠鼠标**：
    // 点行选中、点按钮翻页下载、点预览图换图。所以进来第一件事就是把系统光标打开，
    // 退出时再关掉（`Cursor.hide()`），否则回到主菜单会留着一个多余的光标。
    Cursor.show();

    installed = ModInstaller.scanInstalled();

    buildLayout();

    // 预览图与输入框要盖在 HaxeUI 之上：haxeui 的组件按 add 顺序绘制，
    // 后加进 State 的 flixel 对象才会画在最上面。
    previewSprite = new FlxSprite();
    previewSprite.scrollFactor.set(0, 0);
    previewSprite.visible = false;
    add(previewSprite);

    buildSearchInput();
    buildUrlInput();

    reload(1);
  }

  override function destroy():Void
  {
    GameBananaRequest.cancelAll();
    disposePreviewGraphic();
    // 兜底：不管从哪条路离开（ESC / 返回按钮 / 被别的 State 顶掉），光标都要恢复隐藏。
    Cursor.hide();
    super.destroy();
  }

  //************************************************************************************************
  // 布局
  //************************************************************************************************

  function buildLayout():Void
  {
    var layout:VBox = new VBox();
    layout.percentWidth = 100;
    layout.percentHeight = 100;
    layout.padding = 24;
    layout.verticalSpacing = 12;
    FlatUI.applyFont(layout);
    root.addComponent(layout);

    layout.addComponent(buildHeader());

    var body:HBox = new HBox();
    body.percentWidth = 100;
    body.percentHeight = 100;
    body.horizontalSpacing = 14;
    FlatUI.applyFont(body);
    layout.addComponent(body);

    body.addComponent(buildListPanel());
    body.addComponent(buildDetailPanel());

    layout.addComponent(buildUrlBar());
    layout.addComponent(buildFooter());

    // 建完之后统一收集一次按钮：这样后面再加按钮也不用挨个登记。
    clickables = [];
    collectButtons(layout);
    clickables.push(previewBox);
    clickables.push(searchBox);
    clickables.push(urlBox);
  }

  function collectButtons(comp:Component):Void
  {
    if (comp == null) return;
    if (Std.isOfType(comp, Button)) clickables.push(comp);
    for (child in comp.childComponents)
    {
      collectButtons(child);
    }
  }

  function buildHeader():HBox
  {
    var header:HBox = new HBox();
    header.percentWidth = 100;
    header.height = 44;
    header.horizontalSpacing = 12;
    header.verticalAlign = 'center';
    FlatUI.applyFont(header);

    var title:Label = FlatUI.caption('模组下载', 26, FlatUI.TEXT);
    title.customStyle.fontBold = true;
    header.addComponent(title);

    var subtitle:Label = FlatUI.caption('来源 GameBanana · 下载后自动解包到 mods/', 12, FlatUI.TEXT_DIM);
    subtitle.verticalAlign = 'center';
    header.addComponent(subtitle);

    header.addComponent(FlatUI.stretch());

    // 排序：三个胶囊按钮，当前项用强调色。
    for (sort in GameBanana.SORTS)
    {
      var button:Button = FlatUI.button(sort.label);
      button.height = 34;
      button.paddingTop = 6;
      button.paddingBottom = 6;
      button.fontSize = 13;
      var id:String = sort.id;
      button.onClick = function(_:MouseEvent)
      {
        if (sortId == id) return;
        sortId = id;
        refreshSortButtons();
        reload(1);
      };
      sortButtons.push(button);
      header.addComponent(button);
    }
    refreshSortButtons();

    // 搜索框的底板：真正的输入框是浮在上面的 `FlxInputText`。
    searchBox = FlatUI.solid(0x23232D, 9, 240, 34);
    searchBox.onClick = function(_:MouseEvent)
    {
      searchInput.startFocus();
    };
    header.addComponent(searchBox);

    // 占位文字放进一个撑满的 HBox：`verticalAlign` 是"子组件在父容器里的对齐"，
    // 直接塞给 Box 不一定生效，套一层横向容器就稳定了。
    var placeholderRow:HBox = new HBox();
    placeholderRow.percentWidth = 100;
    placeholderRow.percentHeight = 100;
    placeholderRow.paddingLeft = 12;
    FlatUI.applyFont(placeholderRow);
    searchBox.addComponent(placeholderRow);

    searchPlaceholder = FlatUI.caption('搜索（回车）', 13, FlatUI.TEXT_DIM);
    searchPlaceholder.verticalAlign = 'center';
    placeholderRow.addComponent(searchPlaceholder);

    return header;
  }

  function buildListPanel():Box
  {
    var panel:Box = FlatUI.panel();
    panel.percentWidth = LIST_WIDTH;
    panel.padding = 10;
    FlatUI.applyFont(panel);

    listScroll = new FlatScroll();
    listScroll.slotHeight = ROW_SLOT;
    panel.addComponent(listScroll);

    // 交给基类驱动滚轮与滚动条。
    flatScroll = listScroll;
    return panel;
  }

  function buildDetailPanel():Box
  {
    var panel:Box = FlatUI.panel();
    panel.percentWidth = 100 - LIST_WIDTH;
    panel.paddingLeft = 20;
    panel.paddingRight = 20;
    panel.paddingTop = 18;
    panel.paddingBottom = 18;
    FlatUI.applyFont(panel);

    var column:VBox = new VBox();
    column.percentWidth = 100;
    column.percentHeight = 100;
    column.verticalSpacing = 10;
    FlatUI.applyFont(column);
    panel.addComponent(column);

    // 预览图占位：真正画图的是 `previewSprite`，这里只提供一块矩形并显示占位文字。
    previewBox = FlatUI.solid(PREVIEW_BG, 12);
    previewBox.percentWidth = 100;
    previewBox.height = PREVIEW_HEIGHT;
    previewBox.onClick = function(_:MouseEvent) cyclePreview();
    column.addComponent(previewBox);

    var hintRow:HBox = new HBox();
    hintRow.percentWidth = 100;
    hintRow.percentHeight = 100;
    FlatUI.applyFont(hintRow);
    previewBox.addComponent(hintRow);

    previewHint = FlatUI.caption('', 12, 0x6A6A78);
    previewHint.percentWidth = 100;
    previewHint.textAlign = 'center';
    previewHint.verticalAlign = 'center';
    hintRow.addComponent(previewHint);

    nameLabel = FlatUI.caption('', 21, FlatUI.TEXT);
    nameLabel.customStyle.fontBold = true;
    nameLabel.percentWidth = 100;
    nameLabel.height = 30;
    nameLabel.customStyle.wordWrap = false;
    column.addComponent(nameLabel);

    metaLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    metaLabel.percentWidth = 100;
    metaLabel.height = 20;
    column.addComponent(metaLabel);

    fileLabel = FlatUI.caption('', 13, FlatUI.TEXT_BODY);
    fileLabel.percentWidth = 100;
    fileLabel.height = 20;
    column.addComponent(fileLabel);

    // 把下面的按钮推到底部。
    var spacer:Box = new Box();
    spacer.percentWidth = 100;
    spacer.percentHeight = 100;
    spacer.padding = 0;
    column.addComponent(spacer);

    progressGroup = buildProgressBar();
    column.addComponent(progressGroup);

    statusLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    statusLabel.percentWidth = 100;
    statusLabel.height = 20;
    column.addComponent(statusLabel);

    var actions:HBox = new HBox();
    actions.percentWidth = 100;
    actions.horizontalSpacing = 10;
    actions.verticalAlign = 'center';
    FlatUI.applyFont(actions);
    column.addComponent(actions);

    downloadButton = FlatUI.button('下载并安装', true);
    downloadButton.onClick = function(_:MouseEvent) startDownload();
    actions.addComponent(downloadButton);

    folderButton = FlatUI.button('打开 mods 文件夹');
    folderButton.onClick = function(_:MouseEvent) FileUtil.openFolder(ModInstaller.modsRoot());
    actions.addComponent(folderButton);

    #if FEATURE_OPEN_URL
    siteButton = FlatUI.button('网页');
    siteButton.onClick = function(_:MouseEvent)
    {
      var mod:Null<GameBananaMod> = selectedMod();
      if (mod != null && mod.profileUrl != '') WindowUtil.openURL(mod.profileUrl);
    };
    actions.addComponent(siteButton);
    #end

    actions.addComponent(FlatUI.stretch());

    var hint:Label = FlatUI.caption('↑↓ 选择 · 回车下载 · ←→ 翻页 · ESC 返回', 12, 0x5E5E6C);
    hint.verticalAlign = 'center';
    actions.addComponent(hint);

    return panel;
  }

  /**
   * 进度条：`Absolute` + 两个纯色圆角块。
   *
   * 不用 HaxeUI 的 `Progress`：主题里没有它的皮肤，flixel 后端画不出来。这里直接改
   * `progressFill.width`（像素），父级是绝对布局，不会和别的子组件抢宽度。
   */
  function buildProgressBar():Absolute
  {
    var host:Absolute = new Absolute();
    host.percentWidth = 100;
    host.height = 6;
    host.visible = false;

    progressTrack = FlatUI.solid(FlatUI.TRACK, 3);
    progressTrack.percentWidth = 100;
    progressTrack.height = 6;
    progressTrack.left = 0;
    progressTrack.top = 0;
    host.addComponent(progressTrack);

    progressFill = FlatUI.solid(FlatUI.ACCENT, 3);
    progressFill.width = 0;
    progressFill.height = 6;
    progressFill.left = 0;
    progressFill.top = 0;
    host.addComponent(progressFill);

    return host;
  }

  function buildFooter():HBox
  {
    var footer:HBox = new HBox();
    footer.percentWidth = 100;
    footer.height = 38;
    footer.horizontalSpacing = 10;
    footer.verticalAlign = 'center';
    FlatUI.applyFont(footer);

    pageLabel = FlatUI.caption('第 1 页', 13, FlatUI.TEXT_DIM);
    pageLabel.verticalAlign = 'center';
    footer.addComponent(pageLabel);

    footer.addComponent(FlatUI.stretch());

    prevButton = FlatUI.button('上一页');
    prevButton.height = 34;
    prevButton.paddingTop = 6;
    prevButton.paddingBottom = 6;
    prevButton.fontSize = 13;
    prevButton.onClick = function(_:MouseEvent) reload(currentPage - 1);
    footer.addComponent(prevButton);

    nextButton = FlatUI.button('下一页');
    nextButton.height = 34;
    nextButton.paddingTop = 6;
    nextButton.paddingBottom = 6;
    nextButton.fontSize = 13;
    nextButton.onClick = function(_:MouseEvent) reload(currentPage + 1);
    footer.addComponent(nextButton);

    refreshButton = FlatUI.button('刷新');
    refreshButton.height = 34;
    refreshButton.paddingTop = 6;
    refreshButton.paddingBottom = 6;
    refreshButton.fontSize = 13;
    refreshButton.onClick = function(_:MouseEvent) reload(currentPage);
    footer.addComponent(refreshButton);

    // 自定义直链下载：GameBanana 之外的 zip（网盘直链 / 自建服务器都行）。
    linkButton = FlatUI.button('链接下载');
    linkButton.height = 34;
    linkButton.paddingTop = 6;
    linkButton.paddingBottom = 6;
    linkButton.fontSize = 13;
    linkButton.onClick = function(_:MouseEvent) toggleUrlBar();
    footer.addComponent(linkButton);

    var back:Button = FlatUI.button('返回 (ESC)');
    back.height = 34;
    back.paddingTop = 6;
    back.paddingBottom = 6;
    back.fontSize = 13;
    back.onClick = function(_:MouseEvent) exitToMenu();
    footer.addComponent(back);

    return footer;
  }

  /**
   * 「链接下载」输入行：藏在列表区与底栏之间，点底栏的「链接下载」才展开。
   *
   * 不做成弹窗：haxeui-flixel 后端的 Dialog 皮肤不全，而且这里复用与搜索框同一套
   * 「HaxeUI 占位 + FlxInputText 浮层」的输入方案，展开行让布局自己重排最省事。
   */
  function buildUrlBar():HBox
  {
    urlRow = new HBox();
    urlRow.percentWidth = 100;
    urlRow.height = 34;
    urlRow.verticalAlign = 'center';
    urlRow.visible = false;
    FlatUI.applyFont(urlRow);

    urlBox = FlatUI.solid(0x23232D, 9);
    urlBox.percentWidth = 100;
    urlBox.height = 34;
    urlBox.onClick = function(_:MouseEvent)
    {
      urlInput.startFocus();
    };
    urlRow.addComponent(urlBox);

    var placeholderRow:HBox = new HBox();
    placeholderRow.percentWidth = 100;
    placeholderRow.percentHeight = 100;
    placeholderRow.paddingLeft = 12;
    FlatUI.applyFont(placeholderRow);
    urlBox.addComponent(placeholderRow);

    urlPlaceholder = FlatUI.caption('粘贴 mod 压缩包（.zip）直链，回车开始下载', 13, FlatUI.TEXT_DIM);
    urlPlaceholder.verticalAlign = 'center';
    placeholderRow.addComponent(urlPlaceholder);

    return urlRow;
  }

  /**
   * 搜索框：flixel 的 `FlxInputText`。
   *
   * 没有用它包一层 HaxeUI：haxeui-flixel 的 `TextField` 走 `FlxInputText` 时是被放进组件
   * 自己的绘制层里的，层级与焦点都不好控制；直接用 flixel 的输入框，位置按 `searchBox`
   * 的屏幕矩形每帧对齐就够。
   */
  function buildSearchInput():Void
  {
    searchInput = new FlxInputText(0, 0, 200, '', 14, FlxColor.WHITE, FlxColor.TRANSPARENT);
    searchInput.font = Paths.font(INPUT_FONT);
    searchInput.borderStyle = FlxTextBorderStyle.NONE;
    searchInput.fieldBorderThickness = 0;
    searchInput.background = false;
    searchInput.maxChars = 40;
    searchInput.scrollFactor.set(0, 0);

    searchInput.onEnter.add(function(text:String)
    {
      searchKeyword = text ?? '';
      searchInput.endFocus();
      reload(1);
    });

    searchInput.onTextChange.add(function(text:String, _)
    {
      // 清空输入就等于清空搜索条件，不用再按回车。
      if ((text ?? '') == '' && searchKeyword != '')
      {
        searchKeyword = '';
        reload(1);
      }
      updateSearchPlaceholder();
    });

    add(searchInput);
    updateSearchPlaceholder();
  }

  function updateSearchPlaceholder():Void
  {
    if (searchPlaceholder == null) return;

    var empty:Bool = (searchInput == null) || ((searchInput.text ?? '') == '');
    searchPlaceholder.visible = empty;
    searchPlaceholder.text = searchKeyword != '' ? '搜索：' + searchKeyword : '搜索（回车）';
  }

  //************************************************************************************************
  // 自定义链接下载
  //************************************************************************************************

  function buildUrlInput():Void
  {
    urlInput = new FlxInputText(0, 0, 200, '', 14, FlxColor.WHITE, FlxColor.TRANSPARENT);
    urlInput.font = Paths.font(INPUT_FONT);
    urlInput.borderStyle = FlxTextBorderStyle.NONE;
    urlInput.fieldBorderThickness = 0;
    urlInput.background = false;
    // 直链可能很长（带 token 的网盘地址），上限放宽。
    urlInput.maxChars = 400;
    urlInput.scrollFactor.set(0, 0);
    // 初始隐藏（`urlVisible` 默认 false）：不隐藏的话它会挡在屏幕左上角抢点击。
    urlInput.visible = false;
    urlInput.active = false;

    urlInput.onEnter.add(function(_:String)
    {
      startCustomDownload(urlInput.text);
    });

    urlInput.onTextChange.add(function(text:String, _)
    {
      if (urlPlaceholder != null) urlPlaceholder.visible = (text ?? '') == '';
    });

    add(urlInput);
  }

  function toggleUrlBar(?force:Null<Bool>):Void
  {
    urlVisible = force != null ? force : !urlVisible;
    if (urlRow != null) urlRow.visible = urlVisible;

    // 输入框本体是浮在 HaxeUI 上的 flixel 对象，不跟着 urlRow 一起藏的话，
    // 收起后它还会留在旧位置参与鼠标命中（点一下就又抢到焦点）。
    if (urlInput != null)
    {
      urlInput.visible = urlVisible;
      urlInput.active = urlVisible;
    }

    if (urlVisible)
    {
      setStatus('粘贴下载直链后回车；GameBanana 页面地址不是直链', FlatUI.TEXT_DIM);
      if (urlInput != null && !urlInput.hasFocus) urlInput.startFocus();
    }
    else
    {
      if (urlInput != null && urlInput.hasFocus) urlInput.endFocus();
      setStatus('', FlatUI.TEXT_DIM);
    }
  }

  /**
   * 从自定义直链下载 zip 并安装。
   *
   * 与 GameBanana 路径的区别：体积未知（没有 API 预告 size），所以走**单连接** `fetchBytes`
   * 并把超时放宽到 300 秒（直链服务器一般没有 GameBanana 那种限速，单连接足够）。
   */
  function startCustomDownload(rawUrl:String):Void
  {
    var url:String = StringTools.trim(rawUrl ?? '');
    if (url == '')
    {
      setStatus('请先粘贴下载链接', 0xFBBF24);
      return;
    }

    if (!StringTools.startsWith(url, 'http://') && !StringTools.startsWith(url, 'https://'))
    {
      setStatus('链接必须以 http:// 或 https:// 开头', 0xF87171);
      return;
    }

    if (downloading || installing)
    {
      setStatus('已有下载任务在进行，等它结束再试', 0xFBBF24);
      return;
    }

    #if !sys
    setStatus('当前平台不支持自动安装', 0xF87171);
    return;
    #end

    downloading = true;
    progressIndeterminate = true;
    activeConnections = 1;
    lastStatusTime = -999;
    updateButtons();
    updateProgress(0, true);
    setStatus('正在下载（直链，体积未知）…', FlatUI.TEXT_BODY);

    GameBananaRequest.fetchBytes(url, function(ratio:Float)
    {
      downloading = true;
      reportCustomProgress(ratio);
    }, function(bytes:Bytes)
    {
      onCustomDownloaded(bytes, url);
    }, function(error:String)
    {
      downloading = false;
      progressIndeterminate = false;
      updateButtons();
      updateProgress(0, false);
      setStatus('下载失败：' + error, 0xF87171);
    }, 300.0);
  }

  function reportCustomProgress(ratio:Float):Void
  {
    var clamped:Float = Math.max(0, Math.min(1, ratio));
    // 服务器没回 Content-Length 时 ratio 恒为 0 —— 进度条切假进度动画。
    progressIndeterminate = !(ratio > 0);
    updateProgress(clamped, true);

    var now:Float = haxe.Timer.stamp();
    if (now - lastStatusTime < STATUS_INTERVAL && clamped < 1) return;
    lastStatusTime = now;

    if (ratio > 0) setStatus('下载中 ${Std.int(clamped * 100)}%…', FlatUI.TEXT_BODY);
    else setStatus('下载中…（服务器未报告体积）', FlatUI.TEXT_BODY);
  }

  function onCustomDownloaded(bytes:Bytes, url:String):Void
  {
    downloading = false;
    installing = true;
    progressIndeterminate = false;
    updateButtons();
    updateProgress(1, true);

    setStatus('下载完成（' + GameBanana.formatSize(bytes.length) + '），正在解包…', FlatUI.TEXT_BODY);

    // 同 `onDownloaded`：解包是同步阻塞的，先让状态文字画出来再干活。
    new FlxTimer().start(0.15, function(_:FlxTimer)
    {
      installCustom(bytes, url);
    });
  }

  function installCustom(bytes:Bytes, url:String):Void
  {
    installing = false;
    updateProgress(0, false);
    updateButtons();

    // 常见错误：粘贴的是 GameBanana 页面 / 网盘分享页，服务器返回 HTML。
    // 提前拦下来，别等 zip 解析报一串二进制错误。
    var head:String = bytes.sub(0, Std.int(Math.min(16, bytes.length))).toString().toLowerCase();
    if (StringTools.ltrim(head).startsWith('<'))
    {
      setStatus('这个链接返回的是网页而不是 zip，请粘贴压缩包直链', 0xF87171);
      return;
    }

    var folderName:String = ModInstaller.sanitizeFolderName(customFolderNameFromUrl(url));
    var meta:String = haxe.Json.stringify({
      modName: folderName,
      source: url,
      installedAt: Math.round(Date.now().getTime() / 1000)
    });

    var result:InstallResult = ModInstaller.install(bytes, folderName, meta);

    if (!result.ok)
    {
      setStatus('解包失败：' + result.message, 0xF87171);
      return;
    }

    // 自定义直链没有 modId，`scanInstalled()` 不会把它标成"已安装"——这是有意的：
    // 直链下载不像 GameBanana 有稳定 id，重复下载时由 `uniqueFolderPath` 自动加 (2)。
    installed = ModInstaller.scanInstalled();
    setStatus('已安装到 mods/' + result.folder + '（' + result.fileCount + ' 个文件），重启游戏后生效', 0x4ADE80);
  }

  /// 从直链地址猜 mod 目录名：去掉 query / fragment / 扩展名，取最后一段。
  static function customFolderNameFromUrl(url:String):String
  {
    var clean:String = StringTools.trim(url ?? '').split('#')[0].split('?')[0];
    var name:String = haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(clean));
    return name != '' ? name : 'Custom Mod';
  }

  //************************************************************************************************
  // 数据加载
  //************************************************************************************************

  function reload(page:Int):Void
  {
    if (loadingList) return;

    if (page < 1) page = 1;
    currentPage = page;
    loadingList = true;
    hasMorePages = false;
    updateFooter();

    setStatus('正在从 GameBanana 获取列表…', FlatUI.TEXT_DIM);

    var url:String = GameBanana.listUrl(currentPage, sortId, searchKeyword);
    GameBananaRequest.fetchText(url, function(text:String)
    {
      loadingList = false;

      var result:Null<GameBananaPage> = null;
      try
      {
        result = GameBanana.parseList(text);
      }
      catch (error:Dynamic)
      {
        setStatus('解析列表失败：' + Std.string(error), 0xF87171);
        return;
      }

      if (result == null) return;

      mods = result.mods;
      hasMorePages = result.hasMore;

      buildRows();
      updateFooter();

      if (mods.length == 0)
      {
        setStatus(searchKeyword != '' ? '没有找到匹配的 mod，换个关键词试试' : '这一页没有 mod，试试翻页', FlatUI.TEXT_DIM);
        clearDetail();
      }
      else
      {
        setStatus('本页 ${mods.length} 个 mod', FlatUI.TEXT_DIM);
        selectMod(0);
      }
    }, function(error:String)
    {
      loadingList = false;
      updateFooter();
      setStatus(error, 0xF87171);
    });
  }

  function reloadFiles(mod:GameBananaMod):Void
  {
    files = [];
    fileIndex = 0;
    loadingFiles = true;
    downloading = false;
    updateButtons();
    updateProgress(0, false);
    setStatus('正在获取下载信息…', FlatUI.TEXT_DIM);

    var modId:Int = mod.id;
    GameBananaRequest.fetchText(GameBanana.filesUrl(modId), function(text:String)
    {
      // 期间用户可能已经切到别的 mod 了。
      if (selectedMod() == null || selectedMod().id != modId) return;

      loadingFiles = false;

      var list:Null<GameBananaFileList> = null;
      try
      {
        list = GameBanana.parseFiles(text);
      }
      catch (error:Dynamic)
      {
        setStatus('解析文件信息失败：' + Std.string(error), 0xF87171);
        return;
      }

      if (list == null) return;

      files = list.files;
      fileIndex = 0;
      updateButtons();
      updateFileLabel();

      if (files.length == 0)
      {
        setStatus('这个 mod 没有可下载的文件', 0xFBBF24);
      }
      else if (installed.exists(modId))
      {
        // 这里**不能**再调 `selectMod()`：它会重新拉一次文件清单，直接变成无限请求。
        // 按钮文案由 `updateButtons()` 负责，这里只报状态。
        updateButtons();
        setStatus('已安装到 mods/' + (installed.get(modId) ?? '') + '，重启游戏后生效', 0x4ADE80);
      }
      else
      {
        var file:GameBananaFile = files[0];
        setStatus('${GameBanana.formatSize(file.sizeBytes)} · 下载 ${GameBanana.formatCount(file.downloadCount)} 次', FlatUI.TEXT_DIM);
      }
    }, function(error:String)
    {
      loadingFiles = false;
      updateButtons();
      setStatus(error, 0xF87171);
    });
  }

  //************************************************************************************************
  // 列表行
  //************************************************************************************************

  function buildRows():Void
  {
    listScroll.clearRows();
    rowCards = [];
    rowTitles = [];
    rowTags = [];
    rowFills = [];

    for (index in 0...mods.length)
    {
      var mod:GameBananaMod = mods[index];

      var card:Box = FlatUI.solid(FlatUI.ROW, ROW_RADIUS);
      card.paddingLeft = 14;
      card.paddingRight = 12;
      card.paddingTop = 8;
      card.paddingBottom = 8;

      var column:VBox = new VBox();
      column.percentWidth = 100;
      column.percentHeight = 100;
      column.verticalSpacing = 3;
      FlatUI.applyFont(column);
      card.addComponent(column);

      var name:Label = FlatUI.caption(fitText(mod.name, cardWidthGuess(), 16), 16, FlatUI.TEXT_BODY);
      name.percentWidth = 100;
      column.addComponent(name);

      var metaLine:HBox = new HBox();
      metaLine.percentWidth = 100;
      metaLine.horizontalSpacing = 8;
      FlatUI.applyFont(metaLine);
      column.addComponent(metaLine);

      var meta:String = 'by ' + mod.author;
      if (mod.version != '') meta += ' · v' + mod.version;
      meta += ' · ♥ ' + GameBanana.formatCount(mod.likeCount);

      var metaLabel:Label = FlatUI.caption(fitText(meta, cardWidthGuess(), 12), 12, FlatUI.TEXT_DIM);
      metaLine.addComponent(metaLabel);

      // 「已安装」角标：从标记文件读出来的，只在本机装过才显示。
      var tag:Label = FlatUI.caption(installed.exists(mod.id) ? '已安装' : '', 11, 0x4ADE80);
      tag.verticalAlign = 'center';
      metaLine.addComponent(tag);

      var rowIndex:Int = index;
      card.onClick = function(_:MouseEvent) selectMod(rowIndex);
      card.onMouseOver = function(_:MouseEvent) refreshRow(rowIndex, true);
      card.onMouseOut = function(_:MouseEvent) refreshRow(rowIndex, false);

      rowCards.push(card);
      rowTitles.push(name);
      rowTags.push(tag);
      rowFills.push(FlatUI.ROW);

      listScroll.addRow(card);
    }

    listScroll.scrollToTop();
  }

  /// 行内文字可用的宽度估算（`buildRows` 时还没布局，拿不到真实宽度）。
  function cardWidthGuess():Float
  {
    return FlxG.width * (LIST_WIDTH / 100) - 40;
  }

  var hoveredRow:Int = -1;

  function refreshRow(index:Int, hovered:Bool):Void
  {
    if (hovered) hoveredRow = index;
    else if (hoveredRow == index) hoveredRow = -1;

    var card:Null<Box> = (index >= 0 && index < rowCards.length) ? rowCards[index] : null;
    if (card == null) return;

    var selected:Bool = (index == selectedIndex);
    var fill:Int = selected ? FlatUI.ACCENT_SOFT : (hovered || hoveredRow == index ? FlatUI.ROW_HOVER : FlatUI.ROW);

    // 悬停事件在行内的 `Label` 之间移动时会连发，底色没变就不要重新生成位图。
    if (rowFills[index] != fill)
    {
      rowFills[index] = fill;
      card.customStyle.backgroundColor = fill;
      FlatUI.repaint(card);
    }

    var title:Null<Label> = rowTitles[index];
    if (title != null)
    {
      var titleColor:Int = selected ? FlatUI.TEXT : FlatUI.TEXT_BODY;
      if (title.color != titleColor)
      {
        title.color = titleColor;
        FlatUI.repaint(title);
      }
    }
  }

  //************************************************************************************************
  // 选中与详情
  //************************************************************************************************

  function selectMod(index:Int):Void
  {
    if (index < 0 || index >= mods.length) return;

    var previous:Int = selectedIndex;
    selectedIndex = index;

    if (previous != index && previous >= 0) refreshRow(previous, false);
    refreshRow(index, hoveredRow == index);

    var mod:GameBananaMod = mods[index];

    nameLabel.text = fitText(mod.name, detailWidthGuess(), 21);

    var meta:String = 'by ' + mod.author;
    if (mod.category != '') meta += ' · ' + mod.category;
    if (mod.version != '') meta += ' · v' + mod.version;
    metaLabel.text = fitText(meta, detailWidthGuess(), 13);

    fileLabel.text = '♥ ' + GameBanana.formatCount(mod.likeCount) + ' · 更新于 ' + GameBanana.formatDate(mod.updatedAt);

    previewCursor = 0;
    loadPreview(mod);

    updateButtons();
    reloadFiles(mod);
  }

  /**
   * 清空详情区（列表为空时用）。
   */
  function clearDetail():Void
  {
    selectedIndex = -1;
    files = [];
    nameLabel.text = '';
    metaLabel.text = '';
    fileLabel.text = '';
    updateButtons();
    updateProgress(0, false);
    hidePreview();
  }

  function detailWidthGuess():Float
  {
    return FlxG.width * ((100 - LIST_WIDTH) / 100) - 60;
  }

  function selectedMod():Null<GameBananaMod>
  {
    if (selectedIndex < 0 || selectedIndex >= mods.length) return null;
    return mods[selectedIndex];
  }

  function selectedFile():Null<GameBananaFile>
  {
    if (fileIndex < 0 || fileIndex >= files.length) return null;
    return files[fileIndex];
  }

  function updateFileLabel():Void
  {
    var file:Null<GameBananaFile> = selectedFile();
    if (file == null)
    {
      fileLabel.text = '♥ 数据来自 GameBanana';
      return;
    }

    var text:String = GameBanana.formatSize(file.sizeBytes);
    if (file.version != '') text = 'v' + file.version + ' · ' + text;
    if (file.downloadCount > 0) text += ' · 下载 ' + GameBanana.formatCount(file.downloadCount) + ' 次';
    if (files.length > 1) text += ' · 共 ${files.length} 个文件';

    fileLabel.text = fitText(text, detailWidthGuess(), 13);
  }

  //************************************************************************************************
  // 预览图
  //************************************************************************************************

  function loadPreview(mod:GameBananaMod):Void
  {
    if (mod.previews.length == 0)
    {
      hidePreview('这个 mod 没有上传预览图');
      return;
    }

    previewCursor = 0;
    requestPreview(mod.previews[0]);
  }

  function cyclePreview():Void
  {
    var mod:Null<GameBananaMod> = selectedMod();
    if (mod == null || mod.previews.length <= 1) return;

    previewCursor = (previewCursor + 1) % mod.previews.length;
    requestPreview(mod.previews[previewCursor]);
  }

  function requestPreview(url:String):Void
  {
    if (url == '') return;

    previewToken++;
    var token:Int = previewToken;

    previewHint.text = '正在加载预览…';
    previewHint.visible = true;

    GameBananaRequest.fetchBytes(url, null, function(bytes:Bytes)
    {
      if (token != previewToken) return;
      applyPreview(bytes);
    }, function(_:String)
    {
      if (token != previewToken) return;
      previewHint.text = '预览图加载失败';
    });
  }

  function applyPreview(bytes:Bytes):Void
  {
    var bitmapData:Null<BitmapData> = null;
    try
    {
      bitmapData = BitmapData.fromBytes(bytes);
    }
    catch (_:Dynamic)
    {
      bitmapData = null;
    }

    if (bitmapData == null)
    {
      previewHint.text = '预览图解码失败';
      return;
    }

    // 先接上新图再销毁旧图：反过来的话，`loadGraphic` 之前的那一瞬间 sprite 还指着
    // 已经 destroy 掉的 FlxGraphic。
    var previousGraphic:Null<FlxGraphic> = previewGraphic;
    previewGraphic = FlxGraphic.fromBitmapData(bitmapData, true);
    previewSprite.loadGraphic(previewGraphic);
    previewSprite.visible = true;
    if (previousGraphic != null) previousGraphic.destroy();

    previewHint.visible = false;
    layoutPreview();

    var mod:Null<GameBananaMod> = selectedMod();
    if (mod != null && mod.previews.length > 1)
    {
      previewHint.text = '${previewCursor + 1}/${mod.previews.length} · 点击切换';
      previewHint.visible = true;
    }
  }

  /**
   * 把预览图按「contain」缩放进 `previewBox`。每帧调一次，窗口缩放/布局变化都能跟上。
   */
  function layoutPreview():Void
  {
    if (previewSprite == null || previewBox == null) return;
    if (!previewSprite.visible || previewSprite.graphic == null) return;

    var boxWidth:Float = previewBox.width;
    var boxHeight:Float = previewBox.height;
    if (!(boxWidth > 1) || !(boxHeight > 1)) return;

    var sourceWidth:Float = previewSprite.graphic.width;
    var sourceHeight:Float = previewSprite.graphic.height;
    if (!(sourceWidth > 0) || !(sourceHeight > 0)) return;

    // 缩放只在"框的尺寸或这张图变了"时重算：`setGraphicSize` + `updateHitbox` 每帧做
    // 虽然不重建位图，但会反复写 scale/hitbox，没必要。
    if (boxWidth != previewFitWidth || boxHeight != previewFitHeight || previewSprite.graphic != previewFitGraphic)
    {
      var scale:Float = Math.min(boxWidth / sourceWidth, boxHeight / sourceHeight);
      previewSprite.setGraphicSize(Std.int(sourceWidth * scale), Std.int(sourceHeight * scale));
      previewSprite.updateHitbox();

      previewFitWidth = boxWidth;
      previewFitHeight = boxHeight;
      previewFitGraphic = previewSprite.graphic;
    }

    var left:Float = previewBox.screenLeft;
    var top:Float = previewBox.screenTop;
    previewSprite.setPosition(left + (boxWidth - previewSprite.width) / 2, top + (boxHeight - previewSprite.height) / 2);
  }

  function hidePreview(message:String = '选择左侧的 mod 查看预览'):Void
  {
    if (previewSprite != null) previewSprite.visible = false;
    if (previewHint != null)
    {
      previewHint.text = message;
      previewHint.visible = true;
    }
  }

  function disposePreviewGraphic():Void
  {
    if (previewGraphic != null)
    {
      previewGraphic.destroy();
      previewGraphic = null;
    }
  }

  //************************************************************************************************
  // 下载
  //************************************************************************************************

  function startDownload():Void
  {
    if (downloading || installing) return;

    var mod:Null<GameBananaMod> = selectedMod();
    if (mod == null) return;

    if (installed.exists(mod.id))
    {
      setStatus('这个 mod 已经装过了（mods/' + (installed.get(mod.id) ?? '') + '）', 0xFBBF24);
      return;
    }

    var file:Null<GameBananaFile> = selectedFile();
    if (file == null)
    {
      setStatus(loadingFiles ? '还在获取下载信息，稍等一下' : '这个 mod 没有可下载的文件', 0xFBBF24);
      return;
    }

    if (file.url == '')
    {
      setStatus('文件地址为空，可能已被作者删除', 0xF87171);
      return;
    }

    #if !sys
    setStatus('当前平台不支持自动安装', 0xF87171);
    return;
    #end

    downloading = true;
    progressIndeterminate = false;
    updateButtons();
    updateProgress(0, true);

    var sizeText:String = GameBanana.formatSize(file.sizeBytes);
    var plan:String = activeConnections > 1 ? '$activeConnections 连接并行' : '单连接';
    // 大于 200MB 的包在内存里会明显更吃紧（整包收完再交给解包），提前说一声。
    if (file.sizeBytes > 200 * 1024 * 1024) sizeText += '，大文件，下载期间内存占用较高';
    setStatus('正在下载 ' + file.fileName + '（' + sizeText + '，' + plan + '）…', FlatUI.TEXT_BODY);

    var modId:Int = mod.id;
    // 分段下载：8MB 一段、最多 6 连接（见 `GameBananaRequest.fetchBytesParallel`）。
    // 小文件会自动退回单连接，不用在这里判断。
    activeConnections = GameBananaRequest.suggestConnections(file.sizeBytes);
    lastStatusTime = -999;

    GameBananaRequest.fetchBytesParallel(file.url, file.sizeBytes, function(ratio:Float)
    {
      if (selectedMod() == null || selectedMod().id != modId) return;
      downloading = true;
      reportProgress(ratio, file);
    }, function(bytes:Bytes)
    {
      if (selectedMod() == null || selectedMod().id != modId) return;
      onDownloaded(bytes, mod, file);
    }, function(error:String)
    {
      if (selectedMod() == null || selectedMod().id != modId) return;
      downloading = false;
      updateButtons();
      updateProgress(0, false);
      setStatus('下载失败：' + error, 0xF87171);
    });
  }

  function reportProgress(ratio:Float, file:GameBananaFile):Void
  {
    var clamped:Float = Math.max(0, Math.min(1, ratio));
    var percent:Int = Std.int(clamped * 100);

    // 进度条每帧都能更新（只是改个宽度），**文字不行**：`setStatus` 会走 `Label.text`
    // → 重排 + 重绘位图。下载时进度事件由 lime 的 8ms 轮询驱动、每秒可能上百次，
    // 全量刷会把主线程吃掉。这里把文字限到 8Hz。
    updateProgress(clamped, true);

    var now:Float = haxe.Timer.stamp();
    if (now - lastStatusTime < STATUS_INTERVAL && percent < 100) return;
    lastStatusTime = now;

    var loaded:Float = file.sizeBytes * clamped;
    var text:String = '下载中 $percent% · ' + GameBanana.formatSize(loaded) + ' / ' + GameBanana.formatSize(file.sizeBytes);
    if (activeConnections > 1) text += ' · ' + activeConnections + ' 连接';

    setStatus(text, FlatUI.TEXT_BODY);
  }

  function onDownloaded(bytes:Bytes, mod:GameBananaMod, file:GameBananaFile):Void
  {
    downloading = false;
    installing = true;
    updateButtons();
    updateProgress(1, true);

    var sizeText:String = GameBanana.formatSize(bytes.length);
    setStatus('下载完成（' + sizeText + '），正在解包…', FlatUI.TEXT_BODY);

    // 解包是同步阻塞的（几千个文件写盘要好几秒），先让上面这行文字画出来再干活。
    new FlxTimer().start(0.15, function(_:FlxTimer)
    {
      install(bytes, mod, file);
    });
  }

  function install(bytes:Bytes, mod:GameBananaMod, file:GameBananaFile):Void
  {
    var meta:String = haxe.Json.stringify({
      modId: mod.id,
      modName: mod.name,
      author: mod.author,
      fileId: file.id,
      fileName: file.fileName,
      version: file.version,
      source: mod.profileUrl,
      installedAt: Math.round(Date.now().getTime() / 1000)
    });

    var result:InstallResult = ModInstaller.install(bytes, mod.name, meta);

    installing = false;
    updateProgress(0, false);
    updateButtons();

    if (!result.ok)
    {
      setStatus('解包失败：' + result.message, 0xF87171);
      return;
    }

    installed = ModInstaller.scanInstalled();

    // 行角标要立刻变成"已安装"。
    var rowIndex:Int = -1;
    for (i in 0...mods.length)
    {
      if (mods[i].id == mod.id) rowIndex = i;
    }
    if (rowIndex >= 0 && rowIndex < rowTags.length)
    {
      rowTags[rowIndex].text = '已安装';
      FlatUI.repaint(rowTags[rowIndex]);
    }

    updateButtons();
    setStatus('已安装到 mods/' + result.folder + '（' + result.fileCount + ' 个文件），重启游戏后生效', 0x4ADE80);
  }

  function updateButtons():Void
  {
    if (downloadButton == null) return;

    var mod:Null<GameBananaMod> = selectedMod();
    var isInstalled:Bool = mod != null && installed.exists(mod.id);

    if (downloading)
    {
      downloadButton.text = '下载中…';
    }
    else if (installing)
    {
      downloadButton.text = '安装中…';
    }
    else if (isInstalled)
    {
      downloadButton.text = '已安装';
    }
    else
    {
      downloadButton.text = '下载并安装';
    }

    var busy:Bool = downloading || installing || loadingFiles;
    downloadButton.customStyle.backgroundColor = busy ? 0x2A3A4E : FlatUI.ACCENT;
    downloadButton.customStyle.backgroundColorEnd = busy ? 0x2A3A4E : FlatUI.ACCENT;
    FlatUI.repaint(downloadButton);
  }

  function updateProgress(ratio:Float, visible:Bool):Void
  {
    if (progressGroup == null) return;

    progressRatio = visible ? Math.max(0, Math.min(1, ratio)) : 0;
    progressGroup.visible = visible;
    if (!visible) progressIndeterminate = false;
    applyProgressWidth();
  }

  /**
   * 按当前轨道宽度写填充宽度。每帧调一次：显示进度条的那一帧可能还没布局完，
   * `progressTrack.width` 会是 0，等布局完成后再补上。
   */
  function applyProgressWidth():Void
  {
    if (progressGroup == null || !progressGroup.visible) return;

    // 轨道宽度直接跟着容器走：`Absolute` 的子组件不一定会解析 percentWidth，
    // 显式写像素宽度最稳（容器本身在 VBox 里，宽度是算好的）。
    var full:Float = progressGroup.width;
    if (!(full > 1)) return;

    if (Math.abs(progressTrack.width - full) > 0.5) progressTrack.width = full;

    var target:Float = progressRatio * full;
    if (Math.abs(progressFill.width - target) > 0.5) progressFill.width = target;
  }

  function updateFooter():Void
  {
    if (pageLabel == null) return;

    var text:String = '第 ' + currentPage + ' 页';
    if (loadingList) text = '第 ' + currentPage + ' 页 · 加载中…';
    if (searchKeyword != '') text += ' · 搜索「' + searchKeyword + '」';
    pageLabel.text = text;
  }

  function setStatus(text:String, color:Int):Void
  {
    if (statusLabel == null) return;
    statusLabel.text = text;
    statusLabel.color = color;
    FlatUI.repaint(statusLabel);
  }

  function refreshSortButtons():Void
  {
    for (i in 0...sortButtons.length)
    {
      var button:Button = sortButtons[i];
      var active:Bool = GameBanana.SORTS[i].id == sortId;
      var fill:Int = active ? FlatUI.ACCENT : FlatUI.RAISED;

      button.customStyle.backgroundColor = fill;
      button.customStyle.backgroundColorEnd = fill;
      button.color = active ? 0xFFFFFF : FlatUI.TEXT_BODY;
      FlatUI.repaint(button);
    }
  }

  //************************************************************************************************
  // 输入
  //************************************************************************************************

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    layoutPreview();
    layoutSearchInput();
    layoutUrlInput();
    applyProgressWidth();

    // 直链下载体积未知时的假进度：填充块在轨道上来回摆，表示"活着但不知道多少"。
    if (downloading && progressIndeterminate && progressGroup != null && progressGroup.visible && progressTrack.width > 1)
    {
      final phase:Float = 0.5 + 0.5 * Math.sin(haxe.Timer.stamp() * 4.0);
      progressFill.width = progressTrack.width * (0.12 + 0.3 * phase);
    }

    updateCursor();
    handleKeys();
  }

  /**
   * 搜索输入框跟着 HaxeUI 的占位矩形走（窗口缩放、布局变化都能跟上）。
   */
  function layoutSearchInput():Void
  {
    if (searchInput == null || searchBox == null) return;

    var left:Float = searchBox.screenLeft + 12;
    var top:Float = searchBox.screenTop + (searchBox.height - searchInput.textField.textHeight) / 2 - 2;

    if (searchInput.x != left || searchInput.y != top) searchInput.setPosition(left, top);

    var fieldWidth:Float = Math.max(40, searchBox.width - 24);
    if (Math.abs(searchInput.fieldWidth - fieldWidth) > 0.5) searchInput.fieldWidth = fieldWidth;
  }

  /**
   * 直链输入框跟着它的 HaxeUI 占位矩形走（与 `layoutSearchInput` 同一套）。
   */
  function layoutUrlInput():Void
  {
    if (urlInput == null || urlBox == null || !urlVisible) return;

    var left:Float = urlBox.screenLeft + 12;
    var top:Float = urlBox.screenTop + (urlBox.height - urlInput.textField.textHeight) / 2 - 2;

    if (urlInput.x != left || urlInput.y != top) urlInput.setPosition(left, top);

    var fieldWidth:Float = Math.max(40, urlBox.width - 24);
    if (Math.abs(urlInput.fieldWidth - fieldWidth) > 0.5) urlInput.fieldWidth = fieldWidth;
  }

  function handleKeys():Void
  {
    var typing:Bool = (searchInput != null && searchInput.hasFocus) || (urlInput != null && urlInput.hasFocus);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      if (urlInput != null && urlInput.hasFocus)
      {
        urlInput.endFocus();
        toggleUrlBar(false);
        return;
      }
      if (typing)
      {
        searchInput.endFocus();
        return;
      }
      if (urlVisible)
      {
        toggleUrlBar(false);
        return;
      }
      exitToMenu();
      return;
    }

    // 输入框有焦点时，方向键/回车都交给它，避免"打字打到一半跳走"。
    if (typing) return;

    if (FlxG.keys.justPressed.UP)
    {
      moveSelection(-1);
    }
    else if (FlxG.keys.justPressed.DOWN)
    {
      moveSelection(1);
    }
    else if (FlxG.keys.justPressed.ENTER)
    {
      // 直链输入行展开时，回车先落到输入框上；想下载 GameBanana 条目先按 ESC 收起它。
      if (urlVisible && urlInput != null) urlInput.startFocus();
      else startDownload();
    }
    else if (FlxG.keys.justPressed.RIGHT)
    {
      if (hasMorePages) reload(currentPage + 1);
    }
    else if (FlxG.keys.justPressed.LEFT)
    {
      reload(currentPage - 1);
    }
  }

  function moveSelection(delta:Int):Void
  {
    if (mods.length == 0) return;

    var next:Int = selectedIndex + delta;
    if (next < 0) next = 0;
    if (next > mods.length - 1) next = mods.length - 1;

    if (next != selectedIndex) selectMod(next);

    // 让选中行保持在视口内。
    var visibleRows:Int = Std.int(listScroll.height / listScroll.slotHeight);
    if (visibleRows < 1) visibleRows = 1;
    if (next < listScroll.scrollOffset) listScroll.scrollTo(next);
    else if (next >= listScroll.scrollOffset + visibleRows) listScroll.scrollTo(next - visibleRows + 1);
  }

  /**
   * 光标形态：压在可点的东西上换成手型，否则回到普通箭头。
   *
   * 为什么不用 haxeui 的 `onMouseOver`：行/按钮里还嵌着 `Label`，指针在子组件之间移动时
   * 会反复 out/in（滚动列表里更明显），光标会狂闪。这里每帧拿屏幕矩形自己判断，稳定且便宜
   * （一页最多十几个行 + 十来个按钮）。
   */
  function updateCursor():Void
  {
    var mouseX:Float = FlxG.mouse.x;
    var mouseY:Float = FlxG.mouse.y;

    var pointer:Bool = false;

    for (comp in clickables)
    {
      if (hoveringComponent(comp, mouseX, mouseY))
      {
        pointer = true;
        break;
      }
    }

    if (!pointer)
    {
      for (card in rowCards)
      {
        if (hoveringComponent(card, mouseX, mouseY))
        {
          pointer = true;
          break;
        }
      }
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

  function exitToMenu():Void
  {
    GameBananaRequest.cancelAll();
    Cursor.hide();
    // 取消下载 / 关弹窗这些同步收尾要放在**盖住之前**做完：
    // `coverState()` 要跑 0.2 秒帘幕动画，收尾放在回调里会让玩家多等那 0.2 秒才看到反应。
    FlatWipe.leaveTo(() -> new MainMenuState(true));
  }

  //************************************************************************************************
  // 小工具
  //************************************************************************************************

  /**
   * 按像素宽度截断文本并补省略号。
   *
   * HaxeUI 的 `Label` 没有省略号，超出就直接画到框外面 —— 后面又没有裁剪，边上会糊一片。
   * 这里按「CJK 全宽、其余约 0.56 宽」估算，够用且不用去摸后端文本框的测量接口。
   */
  static function fitText(text:String, maxWidth:Float, fontSize:Float):String
  {
    if (text == null) return '';
    if (!(maxWidth > 0)) return text;

    var width:Float = 0;
    var index:Int = 0;
    var limit:Int = text.length;

    while (index < limit)
    {
      var code:Int = text.charCodeAt(index);
      var advance:Float = code < 0x2E80 ? fontSize * 0.56 : fontSize;

      if (width + advance > maxWidth) break;
      width += advance;
      index++;
    }

    if (index >= limit) return text;
    if (index <= 1) return text.substr(0, 1) + '…';
    return text.substr(0, index - 1) + '…';
  }
}
