package funkin.ui.freeplay;

#if sys
import flixel.FlxG;
import flixel.FlxState;
import flixel.util.FlxTimer;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.events.MouseEvent;
import funkin.modding.psych.PsychLuaScriptIndex;
import funkin.modding.psych.PsychLuaSyntax;
import funkin.modding.script.HScriptSyntax;
import funkin.ui.freeplay.SongLuaScope.SongScriptEntry;
import funkin.ui.debug.lua.ExternalLuaEditor;
import funkin.ui.debug.lua.LuaCodeEditor;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import funkin.ui.transition.FlatWipe;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;

/**
 * 歌曲脚本编辑器：改「这首歌运行时真正会加载的 Lua / HScript / Shader / 谱面」。
 *
 * 和设置里的全局编辑器（`PsychLuaEditorState`）是同一套编辑控件，区别有两点：
 *
 * - **范围**：只列 {@link SongLuaScope} 找到的东西（本曲 `data/<song>/`、`data/script.lua`、
 *   该 mod 的 `scripts/`、MicroMod 的 `lua/` 与 `hxc/`、所有 mod 的 `shaders/`），
 *   并可以在本曲目录里新建脚本。
 * - **种类**：不区分 Psych 和 V-Slice。一首 Psych 歌会同时列 Lua、`.hxs`、`.frag` 和谱面
 *   JSON；V-Slice 歌列的是 `data/songs/<id>/` 里的东西。检查语法时按种类换检查器
 *   （Lua 走 `luaL_loadbuffer`、HScript 走 hscript 解析、JSON 走 `Json.parse`、
 *   Shader 只做括号配平）。
 *
 * ### 保存不是热重载
 *
 * 写回文件不会影响已经进过的歌曲：脚本在 `PlayState` 创建时一次性加载并注册回调，
 * 没有文件监视。所以保存后的状态行会写明「重新进入歌曲生效」，避免玩家以为按了保存没反应。
 *
 * ### 未保存保护
 *
 * 和全局编辑器同策略：不弹确认框（文本区是 flixel 对象，画在 HaxeUI 之上，弹窗会被它挡掉），
 * 而是先拒绝一次并把提示写到状态行，第二次操作才真正丢弃。
 */
@:nullSafety
class SongLuaEditorState extends FlatUIState
{
  /// 左侧列表宽度。与 `flatScaffold()` 的 sidebarWidth 必须一致。
  static final SIDEBAR_WIDTH:Float = 340;

  /// 一行的槽高。
  static final ROW_SLOT:Float = 44;

  /// 种类过滤按钮。`kind` 为空串是「全部」。
  static final FILTERS:Array<{kind:String, label:String}> = [
    {kind: '', label: '全部'},
    {kind: SongLuaScope.KIND_LUA, label: 'Lua'},
    {kind: SongLuaScope.KIND_HSCRIPT, label: 'HScript'},
    {kind: SongLuaScope.KIND_SHADER, label: 'Shader'},
    {kind: SongLuaScope.KIND_CHART, label: '谱面'},
  ];

  /// 进这个界面要知道"是哪首歌"。
  final context:SongLuaContext;

  /// 退出时回哪里；不传就回选歌界面。
  final returnTo:Null<Void->FlxState>;

  var entries:Array<SongScriptEntry> = [];

  /// 当前种类过滤；空串表示「全部」。
  var filter:String = '';

  /// 过滤按钮，靠改 `customStyle` 表示选中（重建整行会丢焦点）。
  final filterButtons:Map<String, Button> = new Map<String, Button>();

  var current:Null<SongScriptEntry> = null;

  var editor:Null<LuaCodeEditor> = null;
  var scriptScroll:Null<FlatScroll> = null;

  /// 文本区要盖住的那块 HaxeUI 占位，用它反推坐标。
  var editorSpacer:Null<Box> = null;

  var titleLabel:Null<Label> = null;
  var statusLabel:Null<Label> = null;
  var folderLabel:Null<Label> = null;

  var dirty:Bool = false;

  var pendingEntry:Null<SongScriptEntry> = null;
  var pendingExit:Bool = false;

  var appliedBounds:Array<Float> = [];
  var statusText:String = '';
  var statusColor:Int = -1;

  /** 已经走过 `destroy()`：外部编辑器的回调比本界面活得久。 */
  var destroyed:Bool = false;

  public function new(context:SongLuaContext, ?returnTo:Void->FlxState)
  {
    super();
    this.context = context;
    this.returnTo = returnTo;
  }

  override function create():Void
  {
    super.create();

    entries = SongLuaScope.list(context.modFolder, context.songId);

    final body:HBox = flatScaffold('歌曲脚本 · ${shortTitle()}', '返回 (ESC)', leave, SIDEBAR_WIDTH);

    buildSidebar();
    buildEditorPanel(body);

    if (entries.length > 0) loadEntry(entries[0]);
    else setStatus('这首歌没有可编辑的文件。点「新建」会在它的 data 目录里建一个空脚本。', 0xFFF59E0B);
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

  // ---- 界面 ----

  function buildSidebar():Void
  {
    final sidebar:Null<VBox> = flatSidebar;
    if (sidebar == null) return;

    // 归属说明：'这首歌来自哪个 mod / 哪些目录会被扫'。
    folderLabel = FlatUI.note(describeScope(), 12, FlatUI.TEXT_DIM);
    sidebar.addComponent(folderLabel);

    // 种类过滤。一首 Psych 歌里可能同时有 Lua、`.hxs`、`.frag` 和谱面 JSON，混在一列里
    // 找不动；五个按钮够用，不做下拉。
    final filterRow:HBox = new HBox();
    filterRow.percentWidth = 100;
    filterRow.horizontalSpacing = 6;
    filterRow.verticalAlign = 'center';
    flatApplyFont(filterRow);
    sidebar.addComponent(filterRow);

    for (spec in FILTERS)
    {
      final selected:Bool = spec.kind == filter;
      final button:Button = FlatUI.button(spec.label, selected);
      button.fontSize = 13;
      button.paddingLeft = 9;
      button.paddingRight = 9;
      button.paddingTop = 5;
      button.paddingBottom = 5;
      button.onClick = function(_:MouseEvent) setFilter(spec.kind);
      filterButtons.set(spec.kind, button);
      filterRow.addComponent(button);
    }

    final actions:HBox = new HBox();
    actions.percentWidth = 100;
    actions.horizontalSpacing = 8;
    flatApplyFont(actions);
    sidebar.addComponent(actions);

    final create:Button = FlatUI.button('新建', true);
    create.onClick = function(_:MouseEvent) createScript();
    actions.addComponent(create);

    final rescan:Button = FlatUI.button('重新扫描 (F5)');
    rescan.onClick = function(_:MouseEvent) rescanScripts();
    actions.addComponent(rescan);

    final holder:Box = new Box();
    holder.percentWidth = 100;
    holder.percentHeight = 100;
    sidebar.addComponent(holder);

    scriptScroll = flatCreateScrollList(holder);
    if (scriptScroll != null) scriptScroll.slotHeight = ROW_SLOT;

    rebuildList();
  }

  function buildEditorPanel(body:HBox):Void
  {
    final right:VBox = new VBox();
    right.percentWidth = 100;
    right.percentHeight = 100;
    right.verticalSpacing = 8;
    flatApplyFont(right);
    body.addComponent(right);

    final toolbar:HBox = new HBox();
    toolbar.percentWidth = 100;
    toolbar.height = 34;
    toolbar.horizontalSpacing = 8;
    flatApplyFont(toolbar);
    right.addComponent(toolbar);

    final save:Button = FlatUI.button('保存 (Ctrl+S)', true);
    save.onClick = function(_:MouseEvent) saveCurrent();
    toolbar.addComponent(save);

    final check:Button = FlatUI.button('检查语法');
    check.onClick = function(_:MouseEvent) checkCurrent();
    toolbar.addComponent(check);

    final external:Button = FlatUI.button('外部编辑器 (F9)');
    external.onClick = function(_:MouseEvent) openInExternalEditor();
    if (ExternalLuaEditor.locate() == null && ExternalLuaEditor.locateBuild() != null)
    {
      external.text = '外部编辑器（首次会编译）';
    }
    else if (ExternalLuaEditor.locate() == null)
    {
      external.text = '外部编辑器（缺 build.bat）';
    }
    toolbar.addComponent(external);

    toolbar.addComponent(FlatUI.stretch());

    titleLabel = FlatUI.caption('未打开脚本', 15, FlatUI.TEXT_DIM);
    titleLabel.verticalAlign = 'center';
    toolbar.addComponent(titleLabel);

    // 文本区是 flixel 对象，只能盖在 HaxeUI 上面，所以这里只留一块透明占位来定位。
    final spacer:Box = new Box();
    spacer.percentWidth = 100;
    spacer.percentHeight = 100;
    right.addComponent(spacer);
    editorSpacer = spacer;

    statusLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    right.addComponent(statusLabel);
  }

  /** 重建左侧列表：分组标题占一行，文件一行一个。 */
  function rebuildList():Void
  {
    if (scriptScroll == null) return;

    scriptScroll.clearRows();

    final visible:Array<SongScriptEntry> = visibleEntries();

    if (visible.length == 0)
    {
      scriptScroll.addRow(FlatUI.note(entries.length == 0
        ? (context.modFolder == null ? '原版歌曲没有自己的脚本目录。' : '这首歌的目录里没有可编辑的文件。')
        : '这个种类下没有文件，切回「全部」看看。'));
      return;
    }

    var lastGroup:String = '';

    for (entry in visible)
    {
      if (entry.group != lastGroup)
      {
        lastGroup = entry.group;
        scriptScroll.addRow(FlatUI.sectionTitle(entry.group));
      }

      scriptScroll.addRow(makeScriptRow(entry));
    }

    scriptScroll.scrollToTop();
  }

  /** 按当前过滤挑出要显示的行；「全部」时原样返回。 */
  function visibleEntries():Array<SongScriptEntry>
  {
    if (filter.length == 0) return entries;

    final result:Array<SongScriptEntry> = [];
    for (entry in entries)
    {
      if (entry.kind == filter) result.push(entry);
    }
    return result;
  }

  /**
   * 切种类过滤。
   *
   * 只改 `customStyle` + `FlatUI.repaint()`，不重建那一排按钮：重建会丢焦点，
   * 键盘操作（Tab 切按钮）当场断掉。
   */
  function setFilter(kind:String):Void
  {
    filter = kind;

    for (spec in FILTERS)
    {
      final button:Null<Button> = filterButtons.get(spec.kind);
      if (button == null) continue;

      final selected:Bool = spec.kind == filter;
      final fill:Int = selected ? FlatUI.ACCENT : FlatUI.RAISED;
      button.customStyle.backgroundColor = fill;
      button.customStyle.backgroundColorEnd = fill;
      button.color = selected ? 0xFFFFFF : FlatUI.TEXT_BODY;
      FlatUI.repaint(button);
    }

    rebuildList();
  }

  function makeScriptRow(entry:SongScriptEntry):Box
  {
    final row:Box = FlatUI.row();
    row.paddingLeft = 12;
    row.paddingRight = 8;

    final selected:Bool = current != null && current.path == entry.path;
    if (selected) row.customStyle.backgroundColor = FlatUI.ACCENT_SOFT;

    // `FlatUI.row()` 是**垂直**堆叠的 Box：一行多列必须自己套 HBox，
    // 否则文件名和右侧路径会上下排（行高只有 44，直接被裁掉一半）。
    final line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.horizontalSpacing = 8;
    line.verticalAlign = 'center';
    flatApplyFont(line);
    row.addComponent(line);

    // 种类标记。名字很像的文件（`song.lua` / `song.hxs`）光看后缀容易混，一颗有色图标
    // 比读扩展名快。和「脚本选择」界面用同一套图（`ScriptKindIcons`），两处的语言才对得上。
    // 素材缺失时 `badge()` 自动退回同色单字母。
    line.addComponent(ScriptKindIcons.badge(entry.kind, 18));

    final label:Label = new Label();
    label.text = entry.name;
    label.fontSize = 15;
    label.verticalAlign = 'center';
    FlatUI.applyFont(label);
    label.color = selected ? FlatUI.TEXT : FlatUI.TEXT_BODY;
    line.addComponent(label);

    // 子目录里的文件光看文件名会分不清，补一段相对路径。
    final tail:String = entry.relative.substring(entry.relative.lastIndexOf('/') + 1);
    if (tail != entry.relative)
    {
      line.addComponent(FlatUI.stretch());
      final pathLabel:Label = FlatUI.caption(entry.relative, 11, FlatUI.TEXT_DIM);
      line.addComponent(pathLabel);
    }

    row.onClick = function(_:MouseEvent) requestOpen(entry);
    return row;
  }

  // ---- 打开 / 保存 ----

  function requestOpen(entry:SongScriptEntry):Void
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

  function loadEntry(entry:SongScriptEntry):Void
  {
    final content:Null<String> = FileUtil.readStringFromPath(entry.path);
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

    if (titleLabel != null) titleLabel.text = entry.relative;

    rebuildList();
    setStatus('已打开 ${entry.relative} · ${kindName(entry.kind)} · ${PsychLuaSyntax.countLines(content)} 行', FlatUI.TEXT_DIM);
  }

  function saveCurrent():Void
  {
    if (current == null || editor == null)
    {
      setStatus('还没有打开任何脚本。', 0xFFF59E0B);
      return;
    }

    final content:String = editor.text;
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

    // 全局编辑器也缓存了脚本列表：不清掉的话新建的文件在那边看不到。
    PsychLuaScriptIndex.refresh();

    setStatus('已保存 ${current.relative}（${PsychLuaSyntax.countLines(content)} 行）。重新进入歌曲后生效。', 0xFF34D399);
  }

  /**
   * 写回前留一份 `.bak`。Psych 不会加载 `.bak`（不是 `.lua` 后缀），所以多出来的文件
   * 不会被当成脚本，但改坏了有东西可退。
   */
  function backup(path:String):Void
  {
    try
    {
      if (!FileUtil.fileExists(path)) return;
      final previous:Null<String> = FileUtil.readStringFromPath(path);
      if (previous == null) return;
      FileUtil.writeStringToPath(path + '.bak', previous, FileWriteMode.Force);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '歌曲 Lua 编辑器备份失败：$e');
    }
  }

  /**
   * 在本曲目录里新建一个空脚本并打开。
   *
   * 文件名由 {@link SongLuaScope.newScriptPath} 挑（`song.lua` / `song2.lua`…），不弹输入框：
   * 文本区会挡住弹窗，且"先建后改名"用外部编辑器更顺手。
   */
  function createScript():Void
  {
    // 「新建」跟着过滤走：停在 HScript 页签上建 `.hxs`，其余情况建 `.lua`。
    // 谱面 / Shader 没有"空模板"的意义（谱面要合法 JSON、Shader 要整套管线），
    // 一律退回 Lua —— 建出一个必然报错的文件比什么都不建更糟。
    final kind:String = filter == SongLuaScope.KIND_HSCRIPT ? SongLuaScope.KIND_HSCRIPT : SongLuaScope.KIND_LUA;

    final path:Null<String> = SongLuaScope.newScriptPath(context.modFolder, context.songId, kind);
    if (path == null)
    {
      setStatus(context.modFolder == null
        ? '原版歌曲没有可写的 data 目录，没法新建本曲脚本。'
        : '找不到这首歌的 data 目录（模组可能没有谱面文件夹）。', 0xFFF59E0B);
      return;
    }

    try
    {
      FileUtil.writeStringToPath(path, scriptTemplate(kind), FileWriteMode.Force);
    }
    catch (e:Dynamic)
    {
      setStatus('新建失败：$e', 0xFFEF4444);
      return;
    }

    PsychLuaScriptIndex.refresh();
    entries = SongLuaScope.list(context.modFolder, context.songId);

    var created:Null<SongScriptEntry> = null;
    for (entry in entries)
    {
      if (entry.path == path)
      {
        created = entry;
        break;
      }
    }

    if (created == null)
    {
      rebuildList();
      setStatus('已创建 ${path}，但重新扫描没找到它。按 F5 再试。', 0xFFF59E0B);
      return;
    }

    loadEntry(created);
    setStatus('已新建 ${created.relative}。写完记得保存。', 0xFF34D399);
  }

  /** 新脚本的初始内容：只有注释，不预置回调（空回调会白白注册）。 */
  function scriptTemplate(kind:String):String
  {
    final name:String = context.songTitle;

    if (kind == SongLuaScope.KIND_HSCRIPT)
    {
      // Codename 风格的 `.hxs`：顶层 `function` 声明，引擎按名字找回调，没有 class。
      return '// $name 的本曲 HScript\n'
        + '// 只在这首歌里运行；保存后重新进入歌曲生效。\n'
        + '// 可用回调：onCreate / onCreatePost / onUpdate(elapsed) / onStepHit / onBeatHit / onEvent(name, v1, v2)\n\n';
    }

    return '-- $name 的本曲脚本\n-- 只在这首歌里运行；保存后重新进入歌曲生效。\n\n';
  }

  function checkCurrent():Void
  {
    if (current == null || editor == null)
    {
      setStatus('还没有打开任何文件。', 0xFFF59E0B);
      return;
    }

    final problem:Null<String> = checkByKind(current.kind, editor.text, current.relative);

    if (problem == null)
    {
      setStatus('检查通过（${kindName(current.kind)}）。', 0xFF34D399);
      return;
    }

    setStatus('检查未通过：$problem', 0xFFEF4444);
  }

  /**
   * 按文件种类挑检查器。
   *
   * 四种文件对应四种完全不同的验证手段，共用一个入口是为了让「检查」按钮永远是对的 ——
   * 之前它固定走 Lua 检查器，对 `.hxs` 一律报一堆假错误。
   */
  static function checkByKind(kind:String, text:String, name:String):Null<String>
  {
    if (kind == SongLuaScope.KIND_LUA) return PsychLuaSyntax.check(text, name);
    if (kind == SongLuaScope.KIND_HSCRIPT) return HScriptSyntax.check(text, name);
    if (kind == SongLuaScope.KIND_CHART) return checkJson(text);
    return checkBraceBalance(text);
  }

  /** 谱面 / 事件 JSON：`Json.parse` 是唯一的判据，Psych 与 V-Slice 都吃标准 JSON。 */
  static function checkJson(text:String):Null<String>
  {
    try
    {
      haxe.Json.parse(text);
    }
    catch (e:Dynamic)
    {
      return Std.string(e);
    }

    return null;
  }

  /**
   * GLSL 没有可用的本地编译器：真正编译要建 GL 上下文，代价远大于收益。
   *
   * 只做括号配平 —— 手改兼容层着色器时最常见的失误就是少写或多写一个 `}`，
   * 而这个错误在游戏里的表现是「整个屏幕黑掉」，从日志基本看不出来。
   */
  static function checkBraceBalance(text:String):Null<String>
  {
    var braces:Int = 0;
    var parens:Int = 0;
    var line:Int = 1;

    for (i in 0...text.length)
    {
      final c:String = text.charAt(i);

      if (c == '\n')
      {
        line++;
      }
      else if (c == '{')
      {
        braces++;
      }
      else if (c == '}')
      {
        braces--;
        if (braces < 0) return '第 $line 行：多了一个 “}”。';
      }
      else if (c == '(')
      {
        parens++;
      }
      else if (c == ')')
      {
        parens--;
        if (parens < 0) return '第 $line 行：多了一个 “)”。';
      }
    }

    if (braces > 0) return '少了 $braces 个 “}”。';
    if (parens > 0) return '少了 $parens 个 “)”。';
    return null;
  }

  function rescanScripts():Void
  {
    PsychLuaScriptIndex.refresh();
    entries = SongLuaScope.list(context.modFolder, context.songId);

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
    if (folderLabel != null) folderLabel.text = describeScope();
    setStatus('已重新扫描：${entries.length} 个脚本。', FlatUI.TEXT_DIM);
  }

  /**
   * 交给外部编辑器（`tools/luaeditor/LuaEditor.exe`）。有未保存的修改先落盘 ——
   * 否则外部打开的是旧内容，在外面改完再保存就会覆盖掉这里的改动。
   */
  function openInExternalEditor():Void
  {
    if (current == null)
    {
      setStatus('还没有打开任何脚本。', 0xFFF59E0B);
      return;
    }

    if (dirty) saveCurrent();

    final problem:String = ExternalLuaEditor.open(current.path, onExternalEditorClosed, onExternalEditorProblem);
    if (problem.length > 0)
    {
      setStatus(problem, 0xFFEF4444);
      return;
    }

    if (ExternalLuaEditor.isPreparing())
    {
      setStatus('第一次使用：正在编译外部编辑器，编完会自动打开 ${current.relative}。', FlatUI.TEXT_DIM);
      return;
    }

    setStatus('外部编辑器已打开。在外面保存后关掉它，这里会自动重新载入。', FlatUI.TEXT_DIM);
  }

  function onExternalEditorProblem(message:String):Void
  {
    if (destroyed) return;

    var firstLine:String = message;
    final newline:Int = message.indexOf('\n');
    if (newline > 0) firstLine = message.substr(0, newline);

    setStatus('$firstLine（完整输出见 tools/luaeditor/build.log）', 0xFFEF4444);
  }

  function onExternalEditorClosed():Void
  {
    if (destroyed || current == null) return;

    final content:Null<String> = FileUtil.readStringFromPath(current.path);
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

  // ---- 每帧 ----

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (editor == null && editorSpacer != null) ensureEditor();
    layoutEditor();

    // 文本区要吃掉 PageUp/PageDown 翻自己的页，焦点在它身上时把列表的翻页键让出去。
    flatScrollKeysEnabled = editor == null || !editor.focused;

    if (editor != null) updateStatusLine();

    if (FlxG.keys.justPressed.ESCAPE)
    {
      leave();
      return;
    }

    if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.S) saveCurrent();
    if (FlxG.keys.justPressed.F5) rescanScripts();
    if (FlxG.keys.justPressed.F9) openInExternalEditor();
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

    final x:Float = editorSpacer.screenLeft;
    final y:Float = editorSpacer.screenTop;
    final w:Float = editorSpacer.width;
    final h:Float = editorSpacer.height;

    if (w < 40 || h < 40) return;

    if (appliedBounds.length == 4 && appliedBounds[0] == x && appliedBounds[1] == y && appliedBounds[2] == w && appliedBounds[3] == h) return;

    appliedBounds = [x, y, w, h];
    editor.setBounds(x, y, w, h);
  }

  function ensureEditor():Void
  {
    if (editor != null) return;

    editor = new LuaCodeEditor(0, 0, 200, 200);
    editor.onChange = function()
    {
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

    final caretInfo:String = '  行 ${editor.caretLine}，列 ${editor.caretColumn}';
    final dirtyInfo:String = dirty ? '  ● 未保存' : '';
    final full:String = statusText + caretInfo + dirtyInfo;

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

    final next:Null<Void->FlxState> = returnTo;
    FlatWipe.leaveTo(next != null ? next : () -> new FreeplayState());
  }

  // ---- 文案 ----

  // ---- 种类文案 ----

  /** 完整名字，状态行用。 */
  static function kindName(kind:String):String
  {
    if (kind == SongLuaScope.KIND_HSCRIPT) return 'HScript';
    if (kind == SongLuaScope.KIND_SHADER) return 'Shader';
    if (kind == SongLuaScope.KIND_CHART) return '谱面 JSON';
    return 'Lua';
  }

  function shortTitle():String
  {
    final name:String = context.songTitle ?? context.songId;
    return name.length > 22 ? name.substr(0, 21) + '…' : name;
  }

  /**
   * 侧栏顶部那行说明：这首歌属于哪个 mod、会扫哪些目录。
   *
   * 玩家改脚本时最常问的就是"我改的这个文件到底会不会跑"，把范围直接写出来比藏进文档有用。
   */
  function describeScope():String
  {
    if (context.modFolder == null)
    {
      return '原版歌曲没有自己的 Psych 脚本目录；下面只列出模组全局脚本（MicroMod）。';
    }

    final dir:Null<String> = SongLuaScope.songFolder(context.modFolder, context.songId);
    if (dir == null)
    {
      return '模组 ${context.modFolder}：没找到本曲的 data 目录，只能编辑全局脚本。';
    }

    // HaxeUI 的 Label 不认 `\n`，多段信息用 ` · ` 串成一行（宽度不够时 wordWrap 会折行）。
    return '模组 ${context.modFolder} · 本曲目录 $dir · ${entries.length} 个文件';
  }
}

/**
 * 进编辑器需要的歌曲上下文。字段全部快照，`FlxState` 切走之后原对象就没了。
 */
typedef SongLuaContext =
{
  /// `Song.id`（Psych 用它反查谱面目录）。
  var songId:String;
  /// 显示名，标题栏和新建脚本的注释里用。
  var songTitle:String;
  /// 所属模组目录名；原版歌为 `null`。
  var modFolder:Null<String>;
}
#end
