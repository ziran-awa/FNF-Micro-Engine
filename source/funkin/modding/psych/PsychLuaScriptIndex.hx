package funkin.modding.psych;

import haxe.io.Path;
import funkin.modding.ModRegistry;
import funkin.modding.PsychModHandler;

/**
 * 扫描已启用模组里的所有 Lua 脚本，供 `PsychLuaEditorState` 列出。
 *
 * Psych 会在好几个位置找脚本（`scripts/`、`stages/`、`characters/`、`data/<song>/`、
 * `custom_events/`、`custom_notetypes/`），编辑器要能编辑它们，就得把同样的位置扫一遍。
 * 这里只做**枚举**，不解析内容 —— 打开哪个由用户决定。
 *
 * 结果按「模组 → 分组 → 路径」排序，并且缓存起来：`scripts/` 里动辄几百个文件，
 * 每次进编辑器都重扫会让界面卡一下。改完文件用 {@link refresh} 让缓存失效即可。
 */
@:nullSafety
class PsychLuaScriptIndex
{
  /**
   * 分组顺序。值是「相对模组根目录的起始目录」，同时也是界面上显示的分组标题。
   */
  static final GROUPS:Array<{folder:String, label:String, recursive:Bool}> = [
    {folder: 'scripts', label: '脚本', recursive: true},
    {folder: 'stages', label: '舞台', recursive: false},
    {folder: 'characters', label: '角色', recursive: false},
    {folder: 'custom_events', label: '事件', recursive: false},
    {folder: 'custom_notetypes', label: '音符类型', recursive: false},
    {folder: 'data', label: '歌曲', recursive: true}
  ];

  static var _cache:Null<Array<PsychLuaScriptEntry>> = null;

  /**
   * 所有可编辑的 Lua 脚本。第一次调用会扫盘，之后返回缓存。
   */
  public static function list():Array<PsychLuaScriptEntry>
  {
    if (_cache != null) return _cache;

    var result:Array<PsychLuaScriptEntry> = [];

    #if sys
    var root:Null<String> = PsychModHandler.modsRoot();
    if (root == null) return _cache = result;

    for (modFolder in ModRegistry.enabledPsychDirs())
    {
      var modRoot:String = Path.join([root, modFolder]);
      if (!sys.FileSystem.exists(modRoot) || !sys.FileSystem.isDirectory(modRoot)) continue;

      for (group in GROUPS)
      {
        collect(modFolder, modRoot, Path.join([modRoot, group.folder]), group.folder, group.label, group.recursive, result);
      }
    }

    // MicroMod 的脚本目录叫 `lua/`（可用 `project.json` 的 `luaName` 改名），上面那套 Psych
    // 目录名一个都不会命中。不补这一段，MicroMod 的脚本在编辑器里就是"不存在"，而它其实正在跑。
    for (microRoot in funkin.modding.micromod.MicroModHandler.enabledRootDirs())
    {
      var modFolder:String = Path.withoutDirectory(microRoot);
      var folder:String = funkin.modding.micromod.MicroModHandler.folderNameFor(modFolder, 'luaName', 'lua');
      if (folder == null || folder.length == 0) continue;

      collect(modFolder, microRoot, Path.join([microRoot, folder]), folder, 'Lua', true, result);
    }
    #end

    result.sort(compareEntries);
    return _cache = result;
  }

  /**
   * 让下一次 {@link list} 重新扫盘。模组装卸、外部编辑器改文件之后调用。
   */
  public static function refresh():Void
  {
    _cache = null;
  }

  /**
   * 按模组 / 分组过滤，给界面的搜索框用。
   */
  public static function filter(entries:Array<PsychLuaScriptEntry>, query:String):Array<PsychLuaScriptEntry>
  {
    var trimmed:String = query == null ? '' : StringTools.trim(query).toLowerCase();
    if (trimmed.length == 0) return entries;

    return entries.filter(entry ->
    {
      return entry.name.toLowerCase().indexOf(trimmed) >= 0
        || entry.relative.toLowerCase().indexOf(trimmed) >= 0
        || entry.modFolder.toLowerCase().indexOf(trimmed) >= 0;
    });
  }

  static function compareEntries(a:PsychLuaScriptEntry, b:PsychLuaScriptEntry):Int
  {
    if (a.modFolder != b.modFolder) return a.modFolder < b.modFolder ? -1 : 1;
    if (a.group != b.group) return a.group < b.group ? -1 : 1;
    if (a.relative != b.relative) return a.relative < b.relative ? -1 : 1;
    return 0;
  }

  #if sys
  static function collect(modFolder:String, modRoot:String, dir:String, relativeBase:String, groupLabel:String, recursive:Bool,
      out:Array<PsychLuaScriptEntry>):Void
  {
    if (dir.length == 0 || !sys.FileSystem.exists(dir) || !sys.FileSystem.isDirectory(dir)) return;

    var names:Array<String>;
    try
    {
      names = sys.FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic)
    {
      // 权限问题、目录正好被删掉，都不该让整个列表消失。
      return;
    }

    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (name in names)
    {
      if (name.length == 0 || name.charAt(0) == '.') continue;

      var full:String = Path.join([dir, name]);
      var relative:String = '$relativeBase/$name';

      if (sys.FileSystem.isDirectory(full))
      {
        if (recursive) collect(modFolder, modRoot, full, relative, groupLabel, true, out);
        continue;
      }

      if (!name.toLowerCase().endsWith('.lua')) continue;

      out.push({
        modFolder: modFolder,
        group: groupLabel,
        relative: relative,
        path: full,
        name: name
      });
    }
  }
  #end
}
