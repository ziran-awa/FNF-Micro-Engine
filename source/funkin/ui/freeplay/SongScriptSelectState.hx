package funkin.ui.freeplay;

#if sys
import flixel.FlxG;
import flixel.FlxState;
import haxe.io.Path;
import haxe.ui.components.Button;
import haxe.ui.components.Image;
import haxe.ui.components.Label;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.events.MouseEvent;
import funkin.modding.psych.PsychMods;
import funkin.modding.psych.PsychShader;
import funkin.modding.script.SongScriptPlan;
import funkin.modding.script.SongShaderBinding;
import funkin.ui.freeplay.SongLuaEditorState.SongLuaContext;
import funkin.ui.freeplay.SongLuaScope.SongScriptEntry;
import funkin.ui.flat.FlatScroll;
import funkin.ui.flat.FlatUI;
import funkin.ui.flat.FlatUIState;
import funkin.ui.transition.FlatWipe;

/**
 * 「这首歌到底跑哪些脚本」的选择界面。
 *
 * 引擎默认的加载规则是固定的：本曲 mod 的 `data/<song>/**`、`data/script.lua`、舞台 / 角色 /
 * 事件脚本、`runsGlobally` 模组的 `scripts/**`、MicroMod 的 `lua/` `hxc/`……玩家能做的只有
 * 「换掉整个模组」。这个界面把那条规则拆成**逐文件的开关**，并且允许**混用不同模组**：
 *
 * | 行状态 | 点一下 | 结果 |
 * | --- | --- | --- |
 * | 默认（本曲 mod 本来就会加载） | 关 | 写进静音表，这首歌不加载它 |
 * | 可选（其它模组的脚本） | 加 | 写进追加表，这首歌额外加载它（不走搜索顺序，直接按路径读） |
 * | Shader | 绑定 / 解除 | 把这份 GLSL **贴到游戏画面上**（`camGame` 全屏 `ShaderFilter`），进歌就看得见；
 * 同时让同名 `initLuaShader(名字)` 拿到的是这个文件 |
 *
 * ### 两个必须让玩家知道的事实
 *
 * - **不是热重载**：脚本在 `PlayState` 创建时一次性加载，改完要重进这首歌。这里没有弹窗
 *   （HaxeUI 的弹窗会被 flixel 绘制的文本区盖住），所以摘要行直接写着这句。
 * - **素材仍按本曲模组找**：混进来的脚本能调用引擎 API，但它 `Paths.image('x')` 之类的调用
 *   解析的是**这首歌所属模组**的资源。跨模组借用主要是逻辑 / 数值 / HUD 补丁，不是整套资源搬家。
 *
 * ### 落盘
 *
 * `mods/_song_scripts.json`（见 {@link SongScriptPlan}）。一份文件存全部歌曲的清单，
 * 玩家能直接看、直接改、直接删。
 *
 * ### 图标
 *
 * 每一行左边有一颗**有色**种类图标（`microui/freeplay/` 下的 `lua_colored` /
 * `hscript_colored` / `shader_colored`），顶部过滤条上的分片用同一张图 —— 一眼就能分出
 * 哪几行是 shader。素材缺失时自动退回原来的单字母（`L` / `H` / `S`）。
 */
@:nullSafety
class SongScriptSelectState extends FlatUIState
{
  /// 一行的槽高。行本身比槽矮 6px，缝就是行间距。
  static final ROW_SLOT:Float = 50;

  /// 种类过滤。谱面 JSON 不在里面：它不是「运行」的东西。
  static final FILTERS:Array<{kind:String, label:String}> = [
    {kind: '', label: '全部'},
    {kind: SongLuaScope.KIND_LUA, label: 'Lua'},
    {kind: SongLuaScope.KIND_HSCRIPT, label: 'HScript'},
    {kind: SongLuaScope.KIND_SHADER, label: 'Shader'},
  ];

  /**
   * 「全部开启」时最多自动绑定几个全屏 shader。
   *
   * 每绑一个就是每帧一次整屏 filter pass：叠三四个之后帧数掉得厉害，
   * 其中任何一个写得不安全还可能把驱动拖到超时（连界面都回不去）。
   * 所以批量开启只自动绑一个，剩下的让玩家自己单选 —— 那时他至少知道开了哪个。
   */
  static final MAX_AUTO_BOUND_SHADERS:Int = 1;

  /// 进这个界面要知道"是哪首歌"。
  final context:SongLuaContext;

  /// 退出时回哪里；不传就回选歌界面。
  final returnTo:Null<Void->FlxState>;

  /// 所有模组的候选（`SongLuaScope.listAll`）。
  var entries:Array<SongScriptEntry> = [];

  /// 本曲 mod 的「默认会加载」集合（小写绝对路径），用来区分「默认」与「可选」。
  final defaults:Map<String, Bool> = new Map<String, Bool>();

  /// `entries` 已经收过的绝对路径（小写），并入 `list()` 的条目时去重。
  final seenPaths:Map<String, Bool> = new Map<String, Bool>();

  /// 运行时**搜得到**的模组目录名（小写，含 `''` 表示共享 `mods/` 根）。列表重建时算一次，
  /// 每行都去遍历 `searchDirs()` 会变成几百行 × 几十个目录的字符串比较。
  final runtimeMods:Map<String, Bool> = new Map<String, Bool>();

  /// 当前种类过滤；空串表示「全部」。
  var filter:String = '';

  /// Shader 文件的静态审查结果（绝对路径 → 拒绝理由；空串表示「审过、没问题」）。
  ///
  /// 整屏 shader 是最容易把驱动拖死的挂法，所以在**列表里**就标出来，不用点一下才知道。
  /// 缓存是因为 `rebuild()` 每次点击都会重跑 `makeRow`，每行都去读盘会明显卡。
  final shaderProblems:Map<String, String> = new Map<String, String>();

  /// 过滤按钮，靠改 `customStyle` 表示选中（重建整行会丢焦点）。
  final filterButtons:Map<String, FilterChip> = new Map<String, FilterChip>();

  var list:Null<FlatScroll> = null;
  var summaryLabel:Null<Label> = null;
  var statusLabel:Null<Label> = null;

  public function new(context:SongLuaContext, ?returnTo:Void->FlxState)
  {
    super();

    this.context = context;
    this.returnTo = returnTo;
  }

  override function create():Void
  {
    super.create();

    // 先装载清单：`listAll()` 之后所有判断都读这份状态（静音 / 追加 / shader 指定）。
    SongScriptPlan.begin(context.songId, context.modFolder);

    collectEntries();

    final body:HBox = flatScaffold('本曲脚本 · ${shortTitle()}', '返回 (ESC)', leave, 0);

    // `flatScaffold(sidebarWidth = 0)` 不给侧栏，这里自己搭一列。
    final column:VBox = new VBox();
    column.percentWidth = 100;
    column.percentHeight = 100;
    column.verticalSpacing = 10;
    flatApplyFont(column);
    body.addComponent(column);

    column.addComponent(FlatUI.note('关掉的行不会加载；从别的模组加上来的行会一起跑。'
      + '「全局脚本 scripts/」是每首歌都会跑的，关掉只影响这一首。'
      + 'Shader 行点「绑定」= 把这份 GLSL 贴到游戏画面上（全屏，进歌即见），同名 initLuaShader 也会用它。'
      + '素材（图 / 音）仍按这首歌所属模组查找。改完要重进这首歌才生效。', 13, FlatUI.TEXT_DIM));

    buildToolbar(column);

    summaryLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    summaryLabel.percentWidth = 100;
    column.addComponent(summaryLabel);

    // 状态行放在列表**上面**：`FlatScroll` 自己声明了 `percentHeight = 100`，
    // 放在它下面的控件会被顶出屏幕（一旦列表占满高度就再也看不到了）。
    statusLabel = FlatUI.caption('', 13, FlatUI.TEXT_DIM);
    statusLabel.percentWidth = 100;
    column.addComponent(statusLabel);

    final holder:Box = new Box();
    holder.percentWidth = 100;
    holder.percentHeight = 100;
    column.addComponent(holder);

    list = flatCreateScrollList(holder);
    if (list != null) list.slotHeight = ROW_SLOT;

    rebuild();
    setStatus('共 ${entries.length} 个可执行文件，来自 ${modCount()} 个模组。', FlatUI.TEXT_DIM);
  }

  override function destroy():Void
  {
    // 清单已经随手写盘（`SongScriptPlan.remember()`），这里只把内存里的选择撤掉：
    // 留着的话，回到选歌界面后加载的全局脚本会被这首歌的静音规则过滤。
    SongScriptPlan.end();
    super.destroy();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      leave();
      return;
    }

    if (FlxG.keys.justPressed.F5) rescan();
  }

  // ---- 界面 ----

  function buildToolbar(parent:VBox):Void
  {
    final toolbar:HBox = new HBox();
    toolbar.percentWidth = 100;
    toolbar.horizontalSpacing = 8;
    toolbar.verticalAlign = 'center';
    flatApplyFont(toolbar);
    parent.addComponent(toolbar);

    for (spec in FILTERS)
    {
      final chip:FilterChip = makeFilterChip(spec.kind, spec.label);
      filterButtons.set(spec.kind, chip);
      toolbar.addComponent(chip.box);
    }

    toolbar.addComponent(FlatUI.stretch());

    final edit:Button = FlatUI.button('改文件');
    edit.onClick = function(_:MouseEvent) openEditor();
    toolbar.addComponent(edit);

    final rescanButton:Button = FlatUI.button('重新扫描 (F5)');
    rescanButton.onClick = function(_:MouseEvent) rescan();
    toolbar.addComponent(rescanButton);

    // 批量开关：作用于**当前可见的行**（尊重上面的种类过滤）。
    // 只过滤到 Lua 时按「全关」就只关 Lua，不会把 shader 一起解绑 —— 手滑的代价小得多。
    final allOn:Button = FlatUI.button('全开');
    allOn.onClick = function(_:MouseEvent) setAllEntries(true);
    toolbar.addComponent(allOn);

    final allOff:Button = FlatUI.button('全关');
    allOff.onClick = function(_:MouseEvent) setAllEntries(false);
    toolbar.addComponent(allOff);

    final reset:Button = FlatUI.button('恢复默认');
    reset.onClick = function(_:MouseEvent) resetPlan();
    toolbar.addComponent(reset);
  }

  /**
   * 把**当前可见的**每一行设成开 / 关，语义与逐行点击完全一致：
   *
   * - 本曲默认脚本：开=取消静音，关=静音；
   * - 其它模组的脚本：开=追加，关=移除；
   * - Shader：关=解除绑定+取消指定；开=绑定（但最多 {@link MAX_AUTO_BOUND_SHADERS} 个）。
   */
  function setAllEntries(on:Bool):Void
  {
    final list:Array<SongScriptEntry> = visibleEntries();

    var scripts:Int = 0;
    var shadersChanged:Int = 0;
    var shadersSkipped:Int = 0;

    // 开着的时候先清守卫：上一局崩过的那组会被守卫挡回去，
    // 玩家按了「全开」却半个都没动，看起来就是按钮坏了。
    if (on) SongShaderBinding.clearGuard();

    for (entry in list)
    {
      final key:String = SongScriptPlan.keyFor(entry.modFolder, entry.relative);

      if (entry.kind == SongLuaScope.KIND_SHADER)
      {
        final shaderName:String = Path.withoutExtension(entry.name);

        if (!on)
        {
          if (SongScriptPlan.isShaderBound(key))
          {
            SongScriptPlan.setShaderBound(key, false);
            SongScriptPlan.setShaderTarget(shaderName, null);
            shadersChanged++;
          }
          continue;
        }

        // 开启：不可用的（审查不过）与超出上限的一律跳过并计数。
        if (shaderProblem(entry) != null || shadersChanged >= MAX_AUTO_BOUND_SHADERS)
        {
          if (!SongScriptPlan.isShaderBound(key)) shadersSkipped++;
          continue;
        }

        if (!SongScriptPlan.isShaderBound(key))
        {
          SongScriptPlan.setShaderBound(key, true);
          SongScriptPlan.setShaderTarget(shaderName, key);
          shadersChanged++;
        }
        continue;
      }

      final isDefault:Bool = defaults.exists(entry.path.toLowerCase()) || loadsByName(entry);
      if (isDefault)
      {
        SongScriptPlan.setMuted(key, !on);
      }
      else if (on)
      {
        SongScriptPlan.addExtra(key);
      }
      else
      {
        SongScriptPlan.removeExtra(key);
      }
      scripts++;
    }

    rebuild();

    if (on)
    {
      final suffix:String = shadersSkipped > 0
        ? '；Shader 只自动绑 ${MAX_AUTO_BOUND_SHADERS} 个，另有 $shadersSkipped 个没开（逐个点可以手动加）'
        : '';
      setStatus('已开启 $scripts 个脚本、$shadersChanged 个 Shader$suffix。', FlatUI.ACCENT);
    }
    else
    {
      setStatus('已关闭 $scripts 个脚本、解除 $shadersChanged 个 Shader。', FlatUI.TEXT_DIM);
    }
  }

  /**
   * 一枚过滤分片：圆角底 +（种类图标）+ 文字。
   *
   * 不用 `FlatUI.button()`（`haxe.ui.components.Button`）：它的文字与图标是**内部**画的，
   * `icon` 只认字符串资源 id，塞不进我们这种「运行时从 `Assets` 里取图」的 `FlxFrame`。
   * 用普通 `Box` 拼，点击照样由 HaxeUI 派发，选中态只改底色 —— 和原来那排按钮等价。
   */
  function makeFilterChip(kind:String, text:String):FilterChip
  {
    final selected:Bool = kind == filter;

    final box:Box = new Box();
    box.paddingLeft = 10;
    box.paddingRight = 12;
    // 上下各 9：和右边那几个 `FlatUI.button()`（padding 9）等高，一排看起来才齐。
    box.paddingTop = 9;
    box.paddingBottom = 9;
    box.customStyle.backgroundColor = selected ? FlatUI.ACCENT : FlatUI.RAISED;
    box.customStyle.borderRadius = 9;
    flatApplyFont(box);
    box.onClick = function(_:MouseEvent) setFilter(kind);

    final line:HBox = new HBox();
    line.horizontalSpacing = 6;
    line.verticalAlign = 'center';
    flatApplyFont(line);
    box.addComponent(line);

    final icon:Null<Image> = ScriptKindIcons.icon(kind, 16);
    if (icon != null) line.addComponent(icon);

    final label:Label = FlatUI.caption(text, 13, selected ? 0xFFFFFF : FlatUI.TEXT_BODY);
    line.addComponent(label);

    return {box: box, label: label};
  }

  /** 重建列表。滚动位置尽量保留：一次点击把列表弹回顶部会让人找不到刚点的那一行。 */
  function rebuild():Void
  {
    if (list == null) return;

    final keep:Int = list.scrollOffset;
    list.clearRows();

    final visible:Array<SongScriptEntry> = visibleEntries();

    if (visible.length == 0)
    {
      list.addRow(FlatUI.note(entries.length == 0
        ? '没有找到任何可执行的脚本。检查 mods 目录里是否有 .lua / .hxs / .frag。'
        : '这个种类下没有文件，切回「全部」看看。', 14, FlatUI.TEXT_DIM));
      updateSummary();
      return;
    }

    // 每组多少条：长列表里「这一组有多大」决定了要不要展开看，光有组名不够。
    final groupCounts:Map<String, Int> = [];
    for (entry in visible)
    {
      if (entry.group == null) continue;
      groupCounts.set(entry.group, (groupCounts.get(entry.group) ?? 0) + 1);
    }

    var lastGroup:String = '';
    for (entry in visible)
    {
      if (entry.group != lastGroup)
      {
        lastGroup = entry.group;
        final count:Int = entry.group == null ? 0 : (groupCounts.get(entry.group) ?? 0);
        list.addRow(FlatUI.sectionTitle(count > 0 ? '${entry.group}   $count' : entry.group));
      }

      list.addRow(makeRow(entry));
    }

    if (keep > 0) list.scrollTo(keep);
    updateSummary();
  }

  /**
   * 按过滤挑行。
   *
   * Shader 额外做一次合并：`.frag` 与 `.vert` 是同一个 shader 的两半，各占一行会让人以为
   * 有两个 shader 可选。同一个 stem 只留 `.frag`（没有 `.frag` 时才留 `.vert`）。
   */
  function visibleEntries():Array<SongScriptEntry>
  {
    var picked:Array<SongScriptEntry> = [];
    for (entry in entries)
    {
      if (filter.length > 0 && entry.kind != filter) continue;
      picked.push(entry);
    }

    var result:Array<SongScriptEntry> = [];
    final shaderIndex:Map<String, Int> = new Map<String, Int>();

    for (entry in picked)
    {
      if (entry.kind != SongLuaScope.KIND_SHADER)
      {
        result.push(entry);
        continue;
      }

      final stemKey:String = '${entry.modFolder}|${Path.withoutExtension(entry.relative)}'.toLowerCase();
      final existing:Null<Int> = shaderIndex.get(stemKey);

      if (existing == null)
      {
        shaderIndex.set(stemKey, result.length);
        result.push(entry);
        continue;
      }

      // 已有 `.vert` 占位，现在来了 `.frag`：换成 `.frag`（片段着色器才是作者主要编辑的那半）。
      final previous:SongScriptEntry = result[existing];
      if (Path.extension(previous.name).toLowerCase() == 'vert' && Path.extension(entry.name).toLowerCase() == 'frag')
      {
        result[existing] = entry;
      }
    }

    return result;
  }

  function makeRow(entry:SongScriptEntry):Box
  {
    final key:String = SongScriptPlan.keyFor(entry.modFolder, entry.relative);
    final isShader:Bool = entry.kind == SongLuaScope.KIND_SHADER;
    final shaderName:String = Path.withoutExtension(entry.name);

    // 「本曲默认」= 运行时真的会加载它：`list()` 给的那份，或者「按名字加载」的类别
    // （`stages/`、`characters/`、`custom_events/`…）且来自运行时搜得到的模组。
    // 后者点一下必须走静音而不是追加：追加只会让同一份脚本再跑一遍。
    final isDefault:Bool = !isShader && (defaults.exists(entry.path.toLowerCase()) || loadsByName(entry));
    final isExtra:Bool = !isShader && !isDefault && SongScriptPlan.isExtra(key);

    // 不能当整屏 filter 的 shader（无界循环 / 依赖引擎注入 / 要额外贴图）在列表里直接标灰：
    // 让玩家在点之前就知道，而不是点完进歌 → 驱动超时 → 连界面都回不去。
    final problem:Null<String> = isShader ? shaderProblem(entry) : null;
    final usable:Bool = problem == null;

    final enabled:Bool = isShader
      ? (usable && SongScriptPlan.isShaderBound(key))
      : (isDefault ? !SongScriptPlan.isMutedKey(key) : isExtra);

    final row:Box = FlatUI.row(enabled ? FlatUI.ACCENT_SOFT : -1);
    row.height = ROW_SLOT - 6;
    row.paddingLeft = 10;
    row.paddingRight = 12;

    // `FlatUI.row()` 是**垂直**堆叠的 Box：一行多列必须自己套 HBox，
    // 否则名字和右侧标记会上下排，被行高裁掉。
    final line:HBox = new HBox();
    line.percentWidth = 100;
    line.percentHeight = 100;
    line.horizontalSpacing = 10;
    line.verticalAlign = 'center';
    flatApplyFont(line);
    row.addComponent(line);

    final toggleLabel:String = isShader
      ? (usable ? (enabled ? '解除' : '绑定') : '不可用')
      : (enabled ? '开' : '关');
    final toggle:Button = FlatUI.button(toggleLabel, enabled);
    // 64 而不是 54：'不可用' 三个字在 13px + 左右内边距下会顶到边框。
    toggle.width = 64;
    toggle.fontSize = 13;
    toggle.paddingLeft = 4;
    toggle.paddingRight = 4;
    toggle.paddingTop = 4;
    toggle.paddingBottom = 4;
    // `cancel()` 阻断冒泡：Button 与行底板都挂了点击，不阻断的话一次点击会走两遍
    // （加进去又立刻删掉），表现成「点了没反应」。
    toggle.onClick = function(event:MouseEvent) {
      event.cancel();
      toggleEntry(entry, key);
    };
    line.addComponent(toggle);

    // 种类徽标：`microui/freeplay/` 下三张**有色**图标（Lua / HScript / Shader）。
    // 放在文件路径左边而不是行尾：一列扫下来能立刻看出哪些是 shader、哪些是 lua，
    // 行尾那三小块是"状态"（本曲默认 / 追加 / 可选），性质不同不该混在一起。
    // 素材缺失时 `badge()` 自动退回同色单字母，行不会因此空掉。
    line.addComponent(ScriptKindIcons.badge(entry.kind, 20));

    // Win11 的信息层级：文件名是主信息（亮、稍大），所在目录降为次要（暗、更小）。
    // 原来把 `stages/foo.lua` 整条路径塞进一个标签，一列扫下来主次不分。
    final dirPart:String = Path.directory(entry.relative);
    final filePart:String = Path.withoutDirectory(entry.relative);

    final name:Label = FlatUI.caption(filePart, 15, enabled ? FlatUI.TEXT : FlatUI.TEXT_DIM);
    line.addComponent(name);

    if (dirPart.length > 0)
    {
      final folder:Label = FlatUI.caption(dirPart, 11, FlatUI.TEXT_DIM);
      line.addComponent(folder);
    }

    line.addComponent(FlatUI.stretch());

    // Shader 行要写清楚「它会贴到画面上、并覆盖哪个名字」——这行本身不是"执行的脚本"。
    if (isShader)
    {
      final hintText:String = usable ? ((enabled ? '全屏 · ' : '') + '→ $shaderName') : '不能当整屏';
      final hint:Label = FlatUI.caption(hintText, 12, enabled ? FlatUI.ACCENT : FlatUI.TEXT_DIM);
      line.addComponent(hint);
    }
    else
    {
      final tag:Label = FlatUI.caption(isDefault ? '本曲默认' : (isExtra ? '追加' : '可选'), 11,
        isDefault ? FlatUI.TEXT_DIM : (isExtra ? FlatUI.ACCENT : FlatUI.TEXT_DIM));
      line.addComponent(tag);
    }

    // 共享 `mods/` 根的条目 `modFolder` 是空串：留空会让人以为这行不属于任何模组。
    final modLabel:Label = FlatUI.caption(entry.modFolder.length == 0 ? '共享 mods 根' : entry.modFolder, 11, FlatUI.TEXT_DIM);
    line.addComponent(modLabel);

    row.onClick = function(_:MouseEvent) toggleEntry(entry, key);
    return row;
  }

  // ---- 动作 ----

  /**
   * 这个文件是不是「引擎按名字去加载」的那一类，且来自运行时**搜得到**的模组。
   *
   * 只认搜得到的模组：别的模组的 `stages/foo.lua` 在这首歌里不会被自动加载，
   * 那种情况仍是「借过来用」，点击应该走追加。
   */
  function loadsByName(entry:SongScriptEntry):Bool
  {
    if (!SongLuaScope.isNameLoaded(entry.relative)) return false;

    final mod:String = entry.modFolder == null ? '' : entry.modFolder.toLowerCase();
    return runtimeMods.exists(mod);
  }

  /**
   * 这个 shader 文件能不能当整屏滤镜，`null` 表示能。
   *
   * 判据在 `PsychShader.audit`（无界循环 / 引擎注入符号 / 额外贴图输入）。
   * 结果按路径缓存：`rebuild()` 每次点击都会重跑 `makeRow`，每行都读盘会明显卡。
   */
  function shaderProblem(entry:SongScriptEntry):Null<String>
  {
    final cached:Null<String> = shaderProblems.get(entry.path);
    if (cached != null) return cached.length == 0 ? null : cached;

    final sources:Null<Array<Null<String>>> = PsychShader.readPair(entry.path);
    final problem:Null<String> = PsychShader.audit(sources == null ? null : sources[0]);
    shaderProblems.set(entry.path, problem == null ? '' : problem);

    return problem;
  }

  /**
   * 点一行。三种语义按行的性质分流：
   * - 本曲默认脚本 → 静音 / 取消静音；
   * - 其它模组的脚本 → 追加 / 取消追加；
   * - Shader → 绑定到画面 / 解除（顺带把同名 `initLuaShader(名字)` 指向这个文件）。
   */
  function toggleEntry(entry:SongScriptEntry, key:String):Void
  {
    if (entry.kind == SongLuaScope.KIND_SHADER)
    {
      final shaderName:String = Path.withoutExtension(entry.name);

      // 玩家手动动过绑定 = 想要一次重试，把上一局的崩溃记录抹掉，
      // 否则「解绑再绑」也会被守卫挡回去，变成怎么点都没反应。
      SongShaderBinding.clearGuard();

      if (SongScriptPlan.isShaderBound(key))
      {
        SongScriptPlan.setShaderBound(key, false);
        SongScriptPlan.setShaderTarget(shaderName, null);
        setStatus('已解除 ${entry.relative} 的画面绑定。', FlatUI.TEXT_DIM);
      }
      else
      {
        // 先把文件读出来审一遍再写清单。整屏滤镜是最容易把驱动拖死的挂法：
        // 让玩家先看到「为什么这个文件不能选」，好过进歌之后掉驱动。
        final problem:Null<String> = shaderProblem(entry);
        if (problem != null)
        {
          setStatus('${entry.relative} 不能当整屏 shader：$problem。', FlatUI.TEXT_DIM);
          return;
        }

        // 两个动作一起做：绑定负责「进歌就看得见」，指定负责「脚本按名字要的时候拿到这份」。
        // 只做指定的话，没有脚本请求这个名字的歌曲里它就永远不会出现 —— 那正是原来
        // 「选了 shader 却没反应」的原因。
        SongScriptPlan.setShaderBound(key, true);
        SongScriptPlan.setShaderTarget(shaderName, key);
        setStatus('已把 ${entry.relative} 贴到游戏画面上（${shaderName}），重进这首歌生效。', FlatUI.ACCENT);
      }

      rebuild();
      return;
    }


    final isDefault:Bool = defaults.exists(entry.path.toLowerCase()) || loadsByName(entry);

    if (isDefault)
    {
      final muted:Bool = SongScriptPlan.isMutedKey(key);
      SongScriptPlan.setMuted(key, !muted);
      setStatus(muted ? '已恢复 ${entry.relative}。' : '已关闭 ${entry.relative}，这首歌不会加载它。', FlatUI.TEXT_DIM);
    }
    else
    {
      final isExtra:Bool = SongScriptPlan.isExtra(key);

      if (isExtra)
      {
        SongScriptPlan.removeExtra(key);
        setStatus('已移除 ${entry.relative}。', FlatUI.TEXT_DIM);
      }
      else
      {
        SongScriptPlan.addExtra(key);
        setStatus('已追加 ${entry.relative}（来自模组 ${entry.modFolder}）。', FlatUI.ACCENT);
      }
    }

    rebuild();
  }

  function setFilter(kind:String):Void
  {
    filter = kind;

    // 只改 `customStyle` + `repaint`，不重建那排按钮：重建会丢焦点（键盘操作当场断掉），
    // 也会让分片里的图标重新走一遍解码。
    for (spec in FILTERS)
    {
      final chip:Null<FilterChip> = filterButtons.get(spec.kind);
      if (chip == null) continue;

      final selected:Bool = spec.kind == filter;
      chip.box.customStyle.backgroundColor = selected ? FlatUI.ACCENT : FlatUI.RAISED;
      chip.label.color = selected ? 0xFFFFFF : FlatUI.TEXT_BODY;
      FlatUI.repaint(chip.box, true);
    }

    rebuild();
  }

  function resetPlan():Void
  {
    SongScriptPlan.clearCurrent();
    rebuild();
    setStatus('已恢复默认：这首歌按引擎原本的规则加载脚本。', FlatUI.TEXT_DIM);
  }

  /**
   * 重新收集「这首歌能碰到哪些文件」。
   *
   * 两个来源并起来用：
   * - `listAll()`：所有启用模组里**能借过来用**的东西（候选池）；
   * - `list()`：运行时**真的会加载**的东西，同时充当「本曲默认」的判据。
   *
   * 只靠 `listAll()` 会出现「游戏里在跑、界面里找不到、关不掉」：它扫的是 `searchDirs()`，
   * 而默认加载还会碰到 `searchDirs()` 看不到的文件（本曲模组未启用时的 `scripts/`、
   * `data/script.lua`、各类事件脚本……）。这类文件必须出现在列表里，否则静音无从点起。
   */
  function collectEntries():Void
  {
    entries = SongLuaScope.listAll(context.songId, context.modFolder);

    runtimeMods.clear();
    runtimeMods.set('', true); // 共享 `mods/` 根
    final songMod:String = context.modFolder == null ? '' : context.modFolder.toLowerCase();
    if (songMod.length > 0) runtimeMods.set(songMod, true);
    for (dir in PsychMods.searchDirs())
      runtimeMods.set(Path.withoutDirectory(dir).toLowerCase(), true);

    seenPaths.clear();
    for (entry in entries)
      seenPaths.set(entry.path.toLowerCase(), true);

    for (entry in SongLuaScope.list(context.modFolder, context.songId))
    {
      // 谱面 JSON 不是「能运行的东西」，不放进候选池（`listAll` 也把它滤掉了）。
      if (entry.kind == SongLuaScope.KIND_CHART) continue;

      defaults.set(entry.path.toLowerCase(), true);

      final key:String = entry.path.toLowerCase();
      if (seenPaths.exists(key)) continue;
      seenPaths.set(key, true);
      entries.push(entry);
    }

    entries.sort(compareEntries);
  }

  function rescan():Void
  {
    collectEntries();
    rebuild();
    setStatus('重新扫描完成：${entries.length} 个文件。', FlatUI.TEXT_DIM);
  }

  function openEditor():Void
  {
    // `leaveTo()` 负责「帘子盖满才切场」；直接 `coverState() + switchState()` 会让新界面在
    // 帘子还没盖上时就被创建，第一帧看见的是两块界面叠在一起。
    final contextCopy:SongLuaContext = context;
    final back:Null<Void->FlxState> = returnTo;
    FlatWipe.leaveTo(() -> new SongLuaEditorState(contextCopy, () -> new SongScriptSelectState(contextCopy, back)));
  }

  function leave():Void
  {
    final next:Null<Void->FlxState> = returnTo;
    FlatWipe.leaveTo(next != null ? next : () -> new FreeplayState());
  }

  // ---- 文案 ----

  function updateSummary():Void
  {
    if (summaryLabel == null) return;

    final stats:{muted:Int, extra:Int, shaders:Int, bound:Int} = SongScriptPlan.stats();
    final count:Int = visibleEntries().length;

    summaryLabel.text = '显示 $count 行 · 关闭 ${stats.muted} · 追加 ${stats.extra} · Shader 绑定 ${stats.bound}';
    summaryLabel.color = SongScriptPlan.hasCustomization() ? FlatUI.ACCENT : FlatUI.TEXT_DIM;
  }

  function setStatus(message:String, color:Int):Void
  {
    if (statusLabel != null)
    {
      statusLabel.text = message;
      statusLabel.color = color;
    }
  }

  function modCount():Int
  {
    var seen:Map<String, Bool> = new Map<String, Bool>();
    for (entry in entries)
      seen.set(entry.modFolder.toLowerCase(), true);

    var n:Int = 0;
    for (key in seen.keys())
      n++;
    return n;
  }

  function shortTitle():String
  {
    final name:String = context.songTitle ?? context.songId;
    return name.length > 22 ? name.substr(0, 21) + '…' : name;
  }

  /** 本曲 mod 排最前，其余按分组名。 */
  /**
   * 分组顺序：本曲 → 全局 `scripts/` → 共享脚本 → 事件 → MicroMod → Shader → 其它模组。
   *
   * 不用 `group` 字符串直接比大小：中文名的码点顺序是随机的（「其它模组」会排在
   * 「全局脚本」前面），而这里的顺序就是「越靠上越可能是你要找的东西」。
   */
  static function compareEntries(a:SongScriptEntry, b:SongScriptEntry):Int
  {
    final aRank:Int = groupRank(a.group);
    final bRank:Int = groupRank(b.group);
    if (aRank != bRank) return aRank - bRank;

    if (a.group != b.group) return a.group < b.group ? -1 : 1;

    return a.relative < b.relative ? -1 : (a.relative > b.relative ? 1 : 0);
  }

  static function groupRank(group:String):Int
  {
    if (group == SongLuaScope.GROUP_SONG) return 0;
    if (group == SongLuaScope.GROUP_MOD) return 1;
    if (group == SongLuaScope.GROUP_SHARED) return 2;
    if (group == SongLuaScope.GROUP_EVENT) return 3;
    if (group == SongLuaScope.GROUP_MICRO) return 4;
    if (group == SongLuaScope.GROUP_SHADER) return 5;
    return 6;
  }
}

/** 过滤条上的一枚分片：外层圆角块 + 里面的文字（改选中态时两个都要动）。 */
typedef FilterChip =
{
  var box:Box;
  var label:Label;
}
#end
