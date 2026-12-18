package funkin.ui.debug.lua;

#if sys
import flixel.FlxG;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.events.MouseEvent;
import funkin.modding.psych.PsychLuaScriptEntry;
import funkin.modding.psych.PsychLuaScriptIndex;
import funkin.modding.psych.PsychLuaSyntax;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;

/**
 * Psych 模组的 Lua 脚本编辑器。
 *
 * 左边按「模组 → 位置」列出所有能编辑的 `.lua`（扫描规则见 {@link PsychLuaScriptIndex}），
 * 右边是一个能真的打字的文本区（{@link LuaCodeEditor}），顶上三个按钮：
 * 保存、检查语法、重新扫描。
 *
 * ### 为什么不用 HaxeUI 的编辑框
 *
 * flixel 后端的 HaxeUI 收不到键盘输入，`TextArea` 只能看不能改。文本区因此是纯 flixel
 * 实现，坐标靠 `editorSpacer.screenLeft/screenTop` 从 HaxeUI 布局里**读出来**再对齐 ——
 * 手算 padding 会在不同 DPI 下错位。
 *
 * ### 保存是「就地覆盖 + 备份」
 *
 * 写回原文件之前先在旁边留一份 `.bak`：Psych 不会加载 `.bak`（不是 `.lua` 后缀），
 * 所以多出来的文件不会被当成脚本，但改坏了有东西可退。刻意**不做**「新建/删除」——
 * 这两个操作在别人的模组目录里风险太高，用文件管理器更合适。
 *
 * ### 没有弹窗
 *
 * 未保存时按 Esc 或者点另一个脚本，不会弹确认框，而是先拒绝一次并把提示写到状态行
 * （再操作一次才真正丢弃）。原因是文本区是 flixel 对象、画在 HaxeUI 之上，
 * 弹窗会被它挡掉。
 */
class PsychLuaEditorState extends FlatUIState
{
  /// 左侧列表宽度。与 `flatScaffold()` 的 sidebarWidth 必须一致。
  static final SIDEBAR_WIDTH:Float = 320;

  /// 一行的槽高。比默认 56 紧凑，一屏能多看几行。
  static final ROW_SLOT:Float = 44;

  var entries:Array<PsychLuaScriptEntry> = [];
  var current:Null<PsychLuaScriptEntry> = null;

  var editor:Null<LuaCodeEditor> = null;
  var scriptScroll:Null<FlatScroll> = null;

  /// 文本区要盖住的那块 HaxeUI 占位，用它反推坐标。
  var editorSpacer:Null<Box> = null;

  var titleLabel:Null<Label> = null;
  var statusLabel:Null<Label> = null;

  /// 有未保存的修改。
  var dirty:Bool = false;

  /// 上一次为了「未保存」拒绝掉的脚本 / 退出动作；第二次执行才真正丢弃。
  var pendingEntry:Null<PsychLuaScriptEntry> = null;
  var pendingExit:Bool = false;

  /// 上一次应用到编辑器的几何，避免每帧写一遍。
  var appliedBounds:Array<Float> = [];

  var statusText:String = '';
  var statusColor:Int = -1;

  /** 已经走过 `destroy()`。外部编辑器的回调比本界面活得久，靠它判断「还能不能碰我的字段」。 */
  var destroyed:Bool = false;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    // 扫描目录时任何一层出问题（权限、路径被删、符号链接成环）都不该让整个编辑器打不开，
    // 大不了列表是空的 —— 状态行会说明。
    try
    {
      entries = PsychLuaScriptIndex.list();
    }
    catch (e:Dynamic)
    {
      entries = [];
      trace(' WARNING '.warning() + 'Lua 编辑器扫描脚本失败：$e');
    }

    var body:HBox = flatScaffold('Lua 脚本编辑器', '返回 (ESC)', leave, SIDEBAR_WIDTH);

    buildSidebar();
    buildEditorPanel(body);

    if (entries.length > 0) loadEntry(entries[0]);
    else setStatus('没有找到任何 Lua 脚本。确认模组已启用后点「重新扫描」。', 0xFFF59E0B);
  }

  override function destroy():Void
  {
    destroyed = true;

    if (editor != null)
    {
      editor.releaseFocus();
      editor.destroy();
      editor = null;
    }
    super.destroy();
  }

  // ---- 界面搭建 ----

  function buildSidebar():Void
  {
    var sidebar:Null<VBox> = flatSidebar;
    if (sidebar == null) return;

    var rescan = FlatUI.button('重新扫描 (F5)');
    rescan.onClick = function(_:MouseEvent) rescanScripts();
    sidebar.addComponent(rescan);

    var holder:Box = new Box();
    holder.percentWidth = 100;
    holder.percentHeight = 100;
    sidebar.addComponent(holder);

    scriptScroll = flatCreateScrollList(holder);
    if (scriptScroll != null) scriptScroll.slotHeight = ROW_SLOT;

    rebuildList();
  }

  function buildEditorPanel(body:HBox):Void
  {
    var right:VBox = new VBox();
    right.percentWidth = 100;
    right.percentHeight = 100;
    right.verticalSpacing = 8;
    flatApplyFont(right);
    body.addComponent(right);

    var toolbar:HBox = new HBox();
    toolbar.percentWidth = 100;
    toolbar.height = 34;
    toolbar.horizontalSpacing = 8;
    flatApplyFont(toolbar);
    right.addComponent(toolbar);

    var save:Button = FlatUI.button('保存 (Ctrl+S)', true);
    save.onClick = function(_:MouseEvent) saveCurrent();
    toolbar.addComponent(save);

    var check:Button = FlatUI.button('检查语法');
    check.onClick = function(_:MouseEvent) checkCurrent();
    toolbar.addComponent(check);

    var external:Button = FlatUI.button('外部编辑器 (F9)');
    external.onClick = function(_:MouseEvent) openInExternalEditor();
    toolbar.addComponent(external);

    // exe 还没编过时说清楚点一次会发生什么 —— 之前这里写「未编译」，
    // 玩家看到的却是「点了没反应」，其实是在等几十秒的 csc。
    if (ExternalLuaEditor.locate() == null && ExternalLuaEditor.locateBuild() != null)
    {
      external.text = '外部编辑器（首次会编译）';
    }
    else if (ExternalLuaEditor.locate() == null)
    {
      external.text = '外部编辑器（缺 build.bat）';
    }

    toolbar.addComponent(FlatUI.stretch());

    titleLabel = FlatUI.caption('未打开脚本', 15, FlatUI.TEXT_DIM);
    titleLabel.verticalAlign = 'center';
    toolbar.addComponent(titleLabel);

    // 文本区是 flixel 对象，只能盖在 HaxeUI 上面，所以这里只留一块透明的占位来定位。
    var spacer:Box = new Box();
    spacer.percentWidth = 100;
    spacer.percentHeight = 100;
    right.addComponent(spacer);
    editorSpacer = spacer;

    statusLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    right.addComponent(statusLabel);
  }

  /**
   * 重建左侧列表。分组标题占一整行，脚本一行一个。
   */
  function rebuildList():Void
  {
    if (scriptScroll == null) return;

    scriptScroll.clearRows();

    if (entries.length == 0)
    {
      scriptScroll.addRow(FlatUI.note('没有找到 .lua 脚本。'));
      return;
    }

    var lastMod:String = '';
    var lastGroup:String = '';

    for (entry in entries)
    {
      if (entry.modFolder != lastMod)
      {
        lastMod = entry.modFolder;
        lastGroup = '';
        scriptScroll.addRow(FlatUI.sectionTitle(entry.modFolder));
      }

      if (entry.group != lastGroup)
      {
        lastGroup = entry.group;
        var groupLabel:Label = FlatUI.caption('  ${entry.group}', 12, FlatUI.TEXT_DIM);
        groupLabel.verticalAlign = 'center';
        scriptScroll.addRow(groupLabel);
      }

      scriptScroll.addRow(makeScriptRow(entry));
    }

    scriptScroll.scrollToTop();
  }

  function makeScriptRow(entry:PsychLuaScriptEntry):Box
  {
    var row:Box = FlatUI.row();
    row.paddingLeft = 12;
    row.paddingRight = 8;

    var selected:Bool = current != null && current.path == entry.path;
    if (selected) row.customStyle.backgroundColor = FlatUI.ACCENT_SOFT;

    var label:Label = new Label();
    label.text = entry.name;
    label.fontSize = 15;
    label.verticalAlign = 'center';
    FlatUI.applyFont(label);
    label.color = selected ? FlatUI.TEXT : FlatUI.TEXT_BODY;
    row.addComponent(label);

    row.onClick = function(_:MouseEvent) requestOpen(entry);
    return row;
  }

  // ---- 打开 / 保存 ----

  function requestOpen(entry:PsychLuaScriptEntry):Void
  {
    if (dirty && current != null && !pendingExit && pendingEntry == null)
    {
      pendingEntry = entry;
      setStatus('当前脚本有未保存的修改。再点一次就会丢弃这些修改并打开新文件。', 0xFFF59E0B);
      return;
    }

    pendingEntry = null;
    pendingExit = false;
    loadEntry(entry);
  }

  function loadEntry(entry:PsychLuaScriptEntry):Void
  {
    var content:Null<String> = FileUtil.readStringFromPath(entry.path);
    if (content == null)
    {
      setStatus('读取失败：${entry.path}', 0xFFEF4444);
      return;
    }

    current = entry;
    dirty = false;
    pendingEntry = null;
    pendingExit = false;

    ensureEditor();
    if (editor != null)
    {
      editor.setText(content);
      editor.grabFocus();
    }

    if (titleLabel != null) titleLabel.text = '${entry.modFolder} / ${entry.relative}';

    rebuildList();
    setStatus('已打开 ${entry.relative}（${PsychLuaSyntax.countLines(content)} 行）', FlatUI.TEXT_DIM);
  }

  function saveCurrent():Void
  {
    if (current == null || editor == null)
    {
      setStatus('还没有打开任何脚本。', 0xFFF59E0B);
      return;
    }

    var content:String = editor.text;
    backup(current.path);

    try
    {
      FileUtil.writeStringToPath(current.path, content, FileWriteMode.Force);
    }
    catch (e:Dynamic)
    {
      setStatus('写入失败：$e', 0xFFEF4444);
      return;
    }

    dirty = false;
    pendingEntry = null;
    pendingExit = false;
    setStatus('已保存 ${current.relative}（${PsychLuaSyntax.countLines(content)} 行）', 0xFF34D399);
  }

  /**
   * 写回前留一份 `.bak`。只保留一层，不叠加时间戳 —— 这里是「改坏了能退一步」，
   * 不是版本管理，塞一堆备份文件只会让模组目录更难读。
   */
  function backup(path:String):Void
  {
    try
    {
      if (!FileUtil.fileExists(path)) return;
      var previous:Null<String> = FileUtil.readStringFromPath(path);
      if (previous == null) return;
      FileUtil.writeStringToPath(path + '.bak', previous, FileWriteMode.Force);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + 'Lua 编辑器备份失败：$e');
    }
  }

  /**
   * 把当前脚本交给外部编辑器（`tools/luaeditor/LuaEditor.exe`，见 {@link ExternalLuaEditor}）。
   *
   * 有未保存的修改先落盘 —— 否则外部编辑器打开的是旧内容，用户在外面改完再保存，
   * 游戏里那半天的改动就被覆盖掉且找不回来。
   */
  function openInExternalEditor():Void
  {
    if (current == null)
    {
      setStatus('还没有打开任何脚本。', 0xFFF59E0B);
      return;
    }

    if (dirty) saveCurrent();

    var problem:String = ExternalLuaEditor.open(current.path, onExternalEditorClosed, onExternalEditorProblem);
    if (problem.length > 0)
    {
      setStatus(problem, 0xFFEF4444);
      return;
    }

    if (ExternalLuaEditor.isPreparing())
    {
      // exe 还不存在，正在跑 build.bat。这几十秒里界面不能看起来像「点了没反应」。
      setStatus('第一次使用：正在编译外部编辑器，编完会自动打开 ${current.relative}（约几秒）。', FlatUI.TEXT_DIM);
      return;
    }

    setStatus('外部编辑器已打开。在外面保存后关掉它，这里会自动重新载入。', FlatUI.TEXT_DIM);
  }

  /**
   * 编译 / 启动失败。
   *
   * 状态栏只有一行，把 csc 的多行输出塞进去会直接被截掉，所以只显示第一句，
   * 完整日志留在 `tools/luaeditor/build.log`（`build.bat` 每次都重写它）。
   */
  function onExternalEditorProblem(message:String):Void
  {
    if (destroyed) return;

    var firstLine:String = message;
    var newline:Int = message.indexOf('\n');
    if (newline > 0) firstLine = message.substr(0, newline);

    setStatus('$firstLine（完整输出见 tools/luaeditor/build.log）', 0xFFEF4444);
  }

  /**
   * 外部编辑器关掉了：重新读盘。
   *
   * 回调可能发生在**这个界面已经被销毁之后**（用户开着外部编辑器按 ESC 回了主菜单），
   * 所以先确认还活着，再碰 `editor` / `current`。
   */
  function onExternalEditorClosed():Void
  {
    if (destroyed || current == null) return;

    var content:Null<String> = FileUtil.readStringFromPath(current.path);
    if (content == null)
    {
      setStatus('外部编辑器已关闭，但重新读取失败：${current.path}', 0xFFEF4444);
      return;
    }

    if (editor != null) editor.setText(content);

    dirty = false;
    pendingEntry = null;
    pendingExit = false;
    setStatus('已从外部编辑器重新载入 ${current.relative}（${PsychLuaSyntax.countLines(content)} 行）', 0xFF34D399);
  }

  function checkCurrent():Void
  {
    if (current == null || editor == null)
    {
      setStatus('还没有打开任何脚本。', 0xFFF59E0B);
      return;
    }

    var problem:Null<String> = PsychLuaSyntax.check(editor.text, current.relative);
    if (problem == null)
    {
      setStatus('语法检查通过。', 0xFF34D399);
    }
    else
    {
      // Lua 的报错带 `name:line:` 前缀，行号原样透出，方便直接按行找。
      setStatus('语法错误：${problem}', 0xFFEF4444);
    }
  }

  function rescanScripts():Void
  {
    PsychLuaScriptIndex.refresh();
    entries = PsychLuaScriptIndex.list();

    // 当前文件可能已经被删掉/改名，列表里找不到就清空编辑区，免得对着一个不存在的路径保存。
    if (current != null)
    {
      var stillThere:Bool = false;
      for (entry in entries)
      {
        if (entry.path == current.path)
        {
          stillThere = true;
          break;
        }
      }
      if (!stillThere) current = null;
    }

    rebuildList();
    setStatus('已重新扫描：${entries.length} 个脚本。', FlatUI.TEXT_DIM);
  }

  // ---- 每帧 ----

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (editor == null && editorSpacer != null) ensureEditor();
    layoutEditor();

    // 文本区要用 PageUp/PageDown 翻页，焦点在它身上时把列表的翻页键让出去。
    flatScrollKeysEnabled = editor == null || !editor.focused;

    if (editor != null) updateStatusLine();

    if (FlxG.keys.justPressed.ESCAPE)
    {
      leave();
      return;
    }

    if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.S)
    {
      saveCurrent();
    }

    if (FlxG.keys.justPressed.F5)
    {
      rescanScripts();
    }

    // F9 把当前脚本交给外部编辑器（和工具栏上那个按钮等价）。
    if (FlxG.keys.justPressed.F9)
    {
      openInExternalEditor();
    }
  }

  /**
   * 把文本区铺到 HaxeUI 的占位框上。
   *
   * 位置每帧读一次 `screenLeft/screenTop`：HaxeUI 的布局是延迟算的，进 State 第一帧
   * 拿到的还是 0，只有等它排完才有意义。
   */
  function layoutEditor():Void
  {
    if (editor == null || editorSpacer == null) return;

    var x:Float = editorSpacer.screenLeft;
    var y:Float = editorSpacer.screenTop;
    var w:Float = editorSpacer.width;
    var h:Float = editorSpacer.height;

    if (w < 40 || h < 40) return;

    if (appliedBounds.length == 4 && appliedBounds[0] == x && appliedBounds[1] == y && appliedBounds[2] == w && appliedBounds[3] == h) return;

    appliedBounds = [x, y, w, h];
    editor.setBounds(x, y, w, h);
  }

  function ensureEditor():Void
  {
    if (editor != null) return;

    editor = new LuaCodeEditor(0, 0, 200, 200);
    editor.onChange = function() {
      dirty = true;
      pendingEntry = null;
      pendingExit = false;
    };
    // 最后加：这样文本区画在 HaxeUI 面板之上（面板是 root 的子对象，先加）。
    add(editor);
  }

  function updateStatusLine():Void
  {
    if (editor == null || statusLabel == null) return;

    var caretInfo:String = '  行 ${editor.caretLine}，列 ${editor.caretColumn}';
    var dirtyInfo:String = dirty ? '  ● 未保存' : '';
    var full:String = statusText + caretInfo + dirtyInfo;

    if (statusLabel.text != full) statusLabel.text = full;
    statusLabel.color = dirty ? 0xFFF59E0B : statusColor;
  }

  function setStatus(message:String, color:Int):Void
  {
    statusText = message;
    statusColor = color;
    if (statusLabel != null)
    {
      statusLabel.text = message;
      statusLabel.color = color;
    }
  }

  // ---- 退出 ----

  function leave():Void
  {
    if (dirty && current != null && !pendingExit)
    {
      pendingExit = true;
      setStatus('有未保存的修改。再按一次 Esc 会丢弃它们并退出。', 0xFFF59E0B);
      return;
    }

    if (editor != null) editor.releaseFocus();
    FlatWipe.leaveTo(() -> new MainMenuState());
  }

}
#end
