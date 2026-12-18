package funkin.modding.micromod;

import funkin.modding.PsychJson;
import haxe.io.Path;
import sys.FileSystem;

/**
 * MicroMod：与 V-Slice、Psych 并列的**第三种独立模组格式**。
 *
 * 判定完全独立，不参与前两者的扫描：
 *
 * | 格式 | 识别文件 |
 * |---|---|
 * | V-Slice | `_polymod_meta.json` |
 * | Psych Engine | `pack.json` |
 * | **MicroMod** | **`project.json`** |
 *
 * 一个目录只会被归为其中一种。MicroMod 的目录结构：
 *
 * ```
 * mods/<name>/
 * ├── project.json      ← 唯一识别标志
 * ├── lua/              ← Lua 脚本
 * ├── hxc/              ← Haxe 脚本
 * ├── shaders/          ← 着色器
 * ├── api/              ← 导出给其他模组调用的 Lua API
 * ├── characters/       ← 角色 JSON
 * └── images/           ← 图片资源
 * ```
 */
class MicroModHandler
{
  /**
   * 识别标志的文件名。
   */
  public static final PROJECT_FILE:String = 'project.json';

  /**
   * 已识别的 MicroMod，按目录名索引。
   */
  public static final loaded:Map<String, MicroMod> = new Map<String, MicroMod>();

  /**
   * `mods/` 下的 MicroMod 目录名缓存。
   *
   * 识别一次要 `readDirectory` + 每个目录一次 `exists`，而它被调用的地方全是热路径：
   * `PsychMods.searchDirs()`（每次查文件）、`PsychShader.resolve()`（每次初始化着色器）、
   * `PsychLuaCustomApi.collectFiles()`（每次重载 API）。装/卸模组会走
   * `ModRegistry.refresh()` → {@link clearCache}，所以缓存活到下一次刷新为止。
   */
  static var _dirsCache:Null<Array<String>> = null;

  /**
   * {@link folderNames} 的结果缓存，key 是 `字段名|默认名`。
   */
  static var _folderCache:Map<String, Array<String>> = new Map<String, Array<String>>();

  /**
   * 解析过的 `project.json`（目录名 → 内容），`_projectLoaded` 记录「读过了，哪怕是失败」。
   *
   * 同一个 `project.json` 会被 `folderNames` / `hasContent` / `folderNameFor` 各读一次，
   * 而它们都在热路径上；合并成一份缓存，`ModRegistry.refresh()` 时一起清掉。
   */
  static var _projectCache:Map<String, Dynamic> = new Map<String, Dynamic>();
  static var _projectLoaded:Map<String, Bool> = new Map<String, Bool>();

  /**
   * 丢掉目录扫描与目录名缓存。挂进 `ModRegistry.refresh()`：装/卸模组后必须重扫。
   */
  public static function clearCache():Void
  {
    _dirsCache = null;
    _folderCache = new Map<String, Array<String>>();
    _projectCache = new Map<String, Dynamic>();
    _projectLoaded = new Map<String, Bool>();
  }

  /**
   * 列出一个目录里的 MicroMod 目录名。
   *
   * 只做识别，不加载任何内容：`project.json` 存在即为 MicroMod。
   *
   * @param root `mods/` 根目录。
   * @return 目录名列表。
   */
  public static function listDirs(?root:Null<String> = null):Array<String>
  {
    var result:Array<String> = [];
    #if sys
    var base:Null<String> = (root != null) ? root : modsRoot();
    if (base == null) return result;

    // 缓存只在「没指定 root」时生效：调用方给了别的目录就是另一份数据。
    if (root == null && _dirsCache != null) return _dirsCache.copy();

    var entries:Array<String> = [];
    try
    {
      entries = FileSystem.readDirectory(base);
    }
    catch (e:Dynamic)
    {
      return result;
    }

    for (dir in entries)
    {
      if (!isMicroMod(dir, base)) continue;
      result.push(dir);
    }

    if (root == null) _dirsCache = result.copy();
    #end

    return result;
  }

  /**
   * 判断一个目录是不是 MicroMod。
   *
   * @param dir 目录名（相对 `mods/`）。
   * @param root `mods/` 根目录；省略时自动取。
   * @return 是否带 `project.json`。
   */
  public static function isMicroMod(dir:String, ?root:Null<String> = null):Bool
  {
    #if sys
    if (dir == null || dir.length == 0) return false;

    var base:Null<String> = (root != null) ? root : modsRoot();
    if (base == null) return false;

    var projectPath:String = Path.join([base, dir, PROJECT_FILE]);
    return FileSystem.exists(projectPath) && !FileSystem.isDirectory(projectPath);
    #else
    return false;
    #end
  }

  /**
   * 读取一个 MicroMod 的 `project.json`。
   *
   * 用 {@link PsychJson} 解析，容忍尾逗号与注释——模组作者手写 JSON 时常见。
   *
   * @param dir 目录名。
   * @param root `mods/` 根目录；省略时自动取。
   * @return 解析结果，读不到时返回 `null`。
   */
  public static function readProject(dir:String, ?root:Null<String> = null):Null<MicroMod>
  {
    #if sys
    if (!isMicroMod(dir, root)) return null;

    var base:Null<String> = (root != null) ? root : modsRoot();
    if (base == null) return null;

    var projectPath:String = Path.join([base, dir, PROJECT_FILE]);
    var raw:Null<Dynamic> = null;
    try
    {
      raw = PsychJson.parse(sys.io.File.getContent(projectPath));
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[MicroMod] "$dir/$PROJECT_FILE" 解析失败: $e');
      return null;
    }

    if (raw == null) return null;

    return {
      folder: dir,
      name: readString(raw, 'name', dir),
      description: readString(raw, 'description', ''),
      author: readString(raw, 'author', ''),
      version: readString(raw, 'version', '0.0.0'),
      runsGlobally: readBool(raw, 'runsGlobally', false),
      content: readBool(raw, 'content', true),
      luaName: readString(raw, 'luaName', 'lua'),
      luaCount: countFiles(dir, readString(raw, 'luaName', 'lua'), '.lua', base),
      hxcCount: countFiles(dir, readString(raw, 'hxcName', 'hxc'), '.hx', base),
      shaderCount: countFiles(dir, readString(raw, 'shaderName', 'shaders'), '.frag', base)
        + countFiles(dir, readString(raw, 'shaderName', 'shaders'), '.glsl', base),
      apiCount: countFiles(dir, 'api', '.hx', base)
    };
    #else
    return null;
    #end
  }

  /**
   * 扫描所有 MicroMod，写入 {@link loaded} 并输出一行摘要。
   *
   * 与 `PolymodHandler.scanPsychMods()` 并列调用，二者互不干扰。
   */
  public static function scan(?root:Null<String> = null):Void
  {
    #if sys
    loaded.clear();

    var dirs:Array<String> = listDirs(root);
    for (dir in dirs)
    {
      var mod:Null<MicroMod> = readProject(dir, root);
      if (mod == null) continue;
      loaded.set(dir, mod);
    }

    if (loaded.count() == 0)
    {
      trace('[MicroMod] 未发现 MicroMod。');
      return;
    }

    for (mod in loaded)
    {
      trace('[MicroMod] 识别到 "${mod.name}"（目录 ${mod.folder}）：'
        + 'lua=${mod.luaCount} hxc=${mod.hxcCount} shaders=${mod.shaderCount} api=${mod.apiCount}'
        + (mod.runsGlobally ? ' runsGlobally' : ''));
    }
    trace('[MicroMod] 共 ${loaded.count()} 个。');
    #end
  }

  /**
   * 所有 MicroMod 的绝对根目录（`mods/<dir>`）。
   *
   * 供通用加载器（脚本、角色、图片）追加搜索路径用：MicroMod 的识别与 Psych 互相独立，
   * 但它的**文件**仍要能被这些加载器看到，否则 `lua/` `characters/` `images/` 等于不存在。
   *
   * @return 绝对路径数组。
   */
  public static function rootDirs(?root:Null<String> = null):Array<String>
  {
    var result:Array<String> = [];
    #if sys
    var base:Null<String> = (root != null) ? root : modsRoot();
    if (base == null) return result;

    for (dir in listDirs(base))
    {
      result.push(Path.join([base, dir]));
    }
    #end

    return result;
  }

  /**
   * 只保留**启用中**的 MicroMod 根目录。
   *
   * 脚本加载器要用这一份：被玩家在模组菜单里关掉的模组不该继续往游戏里塞代码。
   * 资源查找（`PsychMods.searchDirs`）仍然用 {@link rootDirs}，因为那里的文件最终由 Polymod
   * 按「启用的模组」供货，多一个目录最多是多一次落空的探测。
   *
   * @return 绝对路径数组，跳过未启用的模组。
   */
  public static function enabledRootDirs(?root:Null<String> = null):Array<String>
  {
    var result:Array<String> = [];
    #if sys
    var base:Null<String> = (root != null) ? root : modsRoot();
    if (base == null) return result;

    for (dir in listDirs(root))
    {
      if (!funkin.modding.ModRegistry.isEnabled(dir)) continue;
      result.push(Path.join([base, dir]));
    }
    #end

    return result;
  }

  /**
   * 某个目录（`hxc/`、`shaders/`、`lua/`……）在磁盘上实际叫的名字，去重。
   *
   * `project.json` 允许用 `hxcName` / `shaderName` / `luaName` 改目录名，所以加载器不能硬编码
   * 一个 `hxc` 就完事：那会让「把目录改名」的模组整段内容静默失效。默认名永远在列表里，
   * 这样没写这些字段的模组（绝大多数）照旧能用。
   *
   * @param field `project.json` 里覆盖目录名的字段，例如 `hxcName`。
   * @param fallback 字段缺失时的目录名，例如 `hxc`。
   * @param enabledOnly 只统计启用中的模组（脚本加载器用 `true`，资源查找用 `false`）。
   * @return 目录名列表，默认名在前。
   */
  public static function folderNames(field:String, fallback:String, ?enabledOnly:Bool = false):Array<String>
  {
    var result:Array<String> = [];
    if (fallback != null && fallback.length > 0) result.push(fallback);

    #if sys
    final base:Null<String> = modsRoot();
    if (base == null) return result;

    final key:String = '$field|$fallback|' + (enabledOnly == true);
    final cached:Null<Array<String>> = _folderCache.get(key);
    // 每个 mod 都要读一遍 `project.json` 才拿到目录名，而这里被每次着色器初始化 /
    // 每次脚本加载调用，所以缓存一份（`copy()` 是为了别让调用方 push 到缓存里去）。
    if (cached != null) return cached.copy();

    for (dir in listDirs())
    {
      // 脚本加载器传 `enabledOnly`：被玩家关掉的模组不该继续注入代码（Psych 的
      // `globalScriptDirs()` 也是这样只挑启用的）。
      if (enabledOnly == true && !funkin.modding.ModRegistry.isEnabled(dir)) continue;

      final raw:Null<Dynamic> = projectRaw(dir);
      if (raw == null) continue;

      var name:String = readString(raw, field, fallback);
      if (name == null || name.length == 0) continue;
      if (!result.contains(name)) result.push(name);
    }

    _folderCache.set(key, result.copy());
    #end

    return result;
  }

  /**
   * 某个目录的 `content` 声明：为 false 的 MicroMod 是**纯脚本模组**，不提供歌曲/周目/舞台。
   *
   * 默认 true（读不到 `project.json` 时也按 true 处理，让残缺的模组至少还有机会显示出来）。
   * 判定点只有 `PsychModHandler.scan()` 与 `listJsonKeys()`：脚本（`lua/` `hxc/` `api/`）与
   * 资源（`images/`）不受影响 —— 这正是「只加一个 HUD」的模组要的。
   *
   * @param dir 目录名（相对 `mods/`）。
   */
  public static function hasContent(dir:Null<String>):Bool
  {
    if (dir == null || dir.length == 0) return false;
    final raw:Null<Dynamic> = projectRaw(dir);
    if (raw == null) return true;
    return readBool(raw, 'content', true);
  }

  /**
   * 这个 MicroMod 的脚本是否要在**所有歌曲**里运行（`project.json` 的 `runsGlobally`）。
   *
   * 默认 false：一个 micromod 的 `lua/` 只属于它自己的歌。以前无差别地把所有 micromod 的
   * `lua/` 当全局脚本加载，结果是某个 micromod 的 `hello.lua` 跑进了别的模组的歌里。
   *
   * @param dir 目录名（相对 `mods/`）。
   */
  public static function runsGloballyFor(dir:Null<String>):Bool
  {
    if (dir == null || dir.length == 0) return false;
    final raw:Null<Dynamic> = projectRaw(dir);
    if (raw == null) return false;
    return readBool(raw, 'runsGlobally', false);
  }

  /**
   * 某个模组在 `project.json` 里声明的目录名（例如它的 `luaName`），用于按模组逐个遍历。
   *
   * `folderNames()` 给的是「所有模组用到的名字」的去重列表，适合加载器扫全量；需要知道
   * 「这个模组的脚本在哪」时（Lua 编辑器列文件、单个模组重载）用这个。
   *
   * @param dir 目录名（相对 `mods/`）。
   * @param field `project.json` 字段，例如 `luaName`。
   * @param fallback 字段缺失时的默认目录名。
   */
  public static function folderNameFor(dir:String, field:String, fallback:String):String
  {
    final raw:Null<Dynamic> = projectRaw(dir);
    if (raw == null) return fallback;
    return readString(raw, field, fallback);
  }

  /**
   * 解析过的 `project.json`（带缓存）。读不到返回 `null`，且**会记住**这次失败 ——
   * 缺文件/坏 JSON 的目录不必每次调用都再试一遍。
   */
  static function projectRaw(dir:String):Null<Dynamic>
  {
    #if sys
    if (dir == null || dir.length == 0) return null;
    if (_projectLoaded.exists(dir)) return _projectCache.get(dir);

    _projectLoaded.set(dir, true);

    final base:Null<String> = modsRoot();
    if (base == null) return null;

    try
    {
      final raw:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(Path.join([base, dir, PROJECT_FILE])));
      if (raw != null) _projectCache.set(dir, raw);
      return raw;
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * 一个目录下某种扩展名的文件数。
   */
  static function countFiles(dir:String, sub:String, extension:String, root:String):Int
  {
    #if sys
    var folder:String = Path.join([root, dir, sub]);
    if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) return 0;

    var count:Int = 0;
    try
    {
      for (name in FileSystem.readDirectory(folder))
      {
        if (name.toLowerCase().endsWith(extension)) count++;
      }
    }
    catch (e:Dynamic) {}

    return count;
    #else
    return 0;
    #end
  }

  static function readString(raw:Dynamic, field:String, fallback:String):String
  {
    if (!Reflect.hasField(raw, field)) return fallback;
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    var text:String = Std.string(value);
    return (text == null || text.length == 0) ? fallback : text;
  }

  static function readBool(raw:Dynamic, field:String, fallback:Bool):Bool
  {
    if (!Reflect.hasField(raw, field)) return fallback;
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    return (value == true || Std.string(value).toLowerCase() == 'true');
  }

  /**
   * `mods/` 根目录。
   */
  static function modsRoot():Null<String>
  {
    return funkin.modding.PsychModHandler.modsRoot();
  }
}

/**
 * 一个 MicroMod 的 `project.json` 内容，附带各目录的文件计数。
 */
typedef MicroMod =
{
  /** `mods/` 下的目录名。 */
  var folder:String;
  /** 显示名。 */
  var name:String;
  var description:String;
  var author:String;
  var version:String;
  /** 是否在所有歌曲里运行 `lua/`（对应 Psych 的 `runsGlobally`）。 */
  var runsGlobally:Bool;
  /** 是否参与可玩内容（歌曲/周目/舞台）。 */
  var content:Bool;
  /** `lua/` 目录名，默认 `lua`。 */
  var luaName:String;
  var luaCount:Int;
  var hxcCount:Int;
  var shaderCount:Int;
  var apiCount:Int;
}
