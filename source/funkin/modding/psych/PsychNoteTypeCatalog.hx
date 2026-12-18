package funkin.modding.psych;

/**
 * Psych Engine 的**音符类型目录**，给谱面编辑器用。
 *
 * 和 {@link PsychEventCatalog} 是同一个问题的两面：Psych 的自定义音符类型是
 * `custom_notetypes/<名字>.lua`（外加同名的 `<名字>.txt` 文档），运行时由
 * `PsychLuaManager` 挂在谱面加载时执行 —— `NoteKindManager` 的注册表里**没有**它们。
 *
 * 于是编辑器里有两个症状：
 *
 * 1. 下拉里列不出来（作者想给自己的音符类型加几个音符，只能靠「Custom」文本框手打名字）；
 * 2. 谱面里**已经有**这种音符时，`ChartEditorDropdowns.lookupNoteKind()` 会回显成
 *    「Custom」，作者一动下拉就把原名覆盖成哨兵值 `~CUSTOM~`，谱面直接坏掉。
 *
 * 这个类只负责「列出名字 + 给说明」，**不往 `NoteKindManager` 里注册** ——
 * 注册了会让运行时把它当引擎内置类型处理，反而跳过 mod 自己的 Lua。
 */
@:nullSafety
class PsychNoteTypeCatalog
{
  /**
   * `source-p/objects/Note.hx` 的 `defaultNoteTypes`：Psych 硬编码认的音符类型名。
   *
   * 注意 `Hurt Note` / `GF Sing` / `Hey!` 不在 `NoteKindManager` 里（那边只补了
   * `No Animation` / `Alt Animation`），所以它们同样需要在这里列出来。
   */
  public static final BUILTIN_NOTE_TYPES:Array<String> = [
    'Alt Animation',
    'Hey!',
    'Hurt Note',
    'GF Sing',
    'No Animation'
  ];

  /**
   * 内置类型的简述。键和 {@link BUILTIN_NOTE_TYPES} 一致（大小写敏感，查的时候会兜底）。
   *
   * 静态表里不能调 `L10n.t()`（类初始化时语言还没定），所以这里直接写中文常量。
   */
  static final BUILTIN_DESCRIPTIONS:Map<String, String> = [
    'Alt Animation' => '用 -alt 版本的唱歌动画',
    'Hey!' => '命中时播放 Bopeebo 的 hey 动画（对手侧的欢呼）',
    'Hurt Note' => '受伤音符：不打会掉血，打了也会掉一点（Psych 内置）',
    'GF Sing' => '打这个音符时由女友来唱',
    'No Animation' => '命中时不播唱歌动画'
  ];

  /**
   * 自定义音符类型名缓存（`custom_notetypes/*.lua` 的文件名）。
   *
   * 扫一次盘要遍历所有已启用模组；编辑器开着的时候模组不会变，
   * 改完文件夹用 {@link refresh} 清掉即可。
   */
  static var cachedCustom:Null<Array<String>> = null;

  /**
   * 模组自定义音符类型名：`custom_notetypes/<名字>.lua` 的 `<名字>`。
   *
   * 复用 `PsychLuaScriptIndex` 的清单（它已经把每个已启用模组的 `custom_notetypes/`
   * 扫过一遍），只按目录前缀筛，不自己拼路径。
   */
  public static function customNoteTypes(refresh:Bool = false):Array<String>
  {
    if (refresh) cachedCustom = null;

    final cached:Null<Array<String>> = cachedCustom;
    if (cached != null) return cached;

    final result:Array<String> = [];
    final seen:Map<String, Bool> = [];

    #if sys
    for (entry in PsychLuaScriptIndex.list())
    {
      if (entry == null || entry.relative == null) continue;
      if (!StringTools.startsWith(entry.relative, 'custom_notetypes/')) continue;

      final fileName:String = entry.name == null ? '' : entry.name;
      if (!StringTools.endsWith(fileName.toLowerCase(), '.lua')) continue;

      final name:String = StringTools.trim(fileName.substr(0, fileName.length - 4));
      if (name.length == 0) continue;

      final key:String = name.toLowerCase();
      if (seen.exists(key)) continue;

      seen.set(key, true);
      result.push(name);
    }
    #end

    result.sort(function(a:String, b:String):Int
    {
      final la:String = a.toLowerCase();
      final lb:String = b.toLowerCase();
      if (la == lb) return 0;
      return la < lb ? -1 : 1;
    });

    cachedCustom = result;
    return result;
  }

  /** 丢掉自定义类型缓存（改完模组文件夹后调用）。 */
  public static function refresh():Void
  {
    cachedCustom = null;
  }

  /**
   * 编辑器下拉里应该出现的**全部**类型名。
   *
   * 顺序：`NoteKindManager` 已注册的（内置 + 脚本类）、Psych 内置的几个、模组自定义的。
   * 去重是大小写不敏感的 —— 模组里同时存在 `Hurt Note.lua` 和 `hurt note.lua` 时会撞名。
   *
   * @param registered `NoteKindManager.listNoteKinds()` 的结果，由调用方传进来
   *                   （这样这个类不需要知道注册表什么时候初始化过）。
   */
  public static function allNames(registered:Array<String>):Array<String>
  {
    final result:Array<String> = [];
    final seen:Map<String, Bool> = [];

    function push(name:Null<String>):Void
    {
      if (name == null) return;
      final trimmed:String = StringTools.trim(name);
      if (trimmed.length == 0) return;

      final key:String = trimmed.toLowerCase();
      if (seen.exists(key)) return;

      seen.set(key, true);
      result.push(trimmed);
    }

    for (name in registered) push(name);
    for (name in BUILTIN_NOTE_TYPES) push(name);
    for (name in customNoteTypes()) push(name);

    return result;
  }

  /**
   * 音符类型的说明文字，给编辑器下拉当标签用。
   *
   * 顺序和 `PsychEventCatalog.describe()` 一致：先看模组自己的
   * `custom_notetypes/<名字>.txt`，再回落内置简述，都没有就返回 `null`
   * （调用方用类型名本身当标签）。
   */
  public static function describe(name:Null<String>):Null<String>
  {
    if (name == null) return null;

    final trimmed:String = StringTools.trim(name);
    if (trimmed.length == 0) return null;

    #if sys
    final fromMod:Null<String> = readModDescription(trimmed);
    if (fromMod != null && fromMod.length > 0) return fromMod;
    #end

    final exact:Null<String> = BUILTIN_DESCRIPTIONS.get(trimmed);
    if (exact != null) return exact;

    final wanted:String = trimmed.toLowerCase();
    for (key => text in BUILTIN_DESCRIPTIONS)
    {
      if (key.toLowerCase() == wanted) return text;
    }

    return null;
  }

  #if sys
  static function readModDescription(name:String):Null<String>
  {
    final wanted:String = name.toLowerCase();

    for (entry in PsychLuaScriptIndex.list())
    {
      if (entry == null || entry.relative == null || entry.path == null) continue;
      if (!StringTools.startsWith(entry.relative, 'custom_notetypes/')) continue;

      final fileName:String = entry.name == null ? '' : entry.name;
      if (!StringTools.endsWith(fileName.toLowerCase(), '.lua')) continue;

      final base:String = StringTools.trim(fileName.substr(0, fileName.length - 4));
      if (base.toLowerCase() != wanted) continue;

      final txtPath:String = haxe.io.Path.join([haxe.io.Path.directory(entry.path), '$base.txt']);
      if (!sys.FileSystem.exists(txtPath)) continue;

      try
      {
        final text:Null<String> = sys.io.File.getContent(txtPath);
        if (text == null) continue;

        final cleaned:String = text.split('\r').join('').split('\t').join('  ').trim();
        if (cleaned.length == 0) continue;
        return cleaned;
      }
      catch (e:Dynamic)
      {
        // 读不了就当没有说明，不该因为它让下拉整个失效。
      }
    }

    return null;
  }
  #end
}
