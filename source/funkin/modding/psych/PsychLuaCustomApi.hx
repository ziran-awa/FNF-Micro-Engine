package funkin.modding.psych;

import haxe.io.Path;
import funkin.modding.ModRegistry;
import funkin.modding.micromod.MicroModHandler;

/**
 * 模组自定义 Lua API：把 `api/*.hx` 里定义的函数注册成 Lua 全局函数。
 *
 * ```
 * mods/<mod>/api/camera.hx      // 也支持 .hscript / .hsc / .hxs / .hxc
 * ```
 *
 * ```haxe
 * function lockCamToBF(?offsetX:Float = 0) {
 *   var ps = funkin.play.PlayState.instance;   // 全限定名会被自动换成短名 + 隐式 import
 *   if (ps == null) return false;
 *   var bf = ps.currentStage.getBoyfriend();
 *   if (bf == null) return false;
 *   ps.cameraFollowPoint.setPosition(bf.getMidpoint().x + offsetX, bf.getMidpoint().y);
 *   return true;
 * }
 * ```
 *
 * 任何模组的 Lua 脚本（Psych 的 `scripts/`、MicroMod 的 `lua/`、歌曲脚本）里直接调用：
 *
 * ```lua
 * lockCamToBF(80)
 * ```
 *
 * ## 几条硬规则
 *
 * 1. **内置优先**。导出的函数与内置 API 同名时拒绝注册并告警 —— 否则一个 mod 就能劫持
 *    `setProperty`，把别的 mod 一起搞坏。
 * 2. **每个文件一个解释器**。hscript 的函数闭包绑定在创建它的 `Interp` 上，共用解释器会让
 *    两个 mod 的顶层 `var` 互相覆盖；按文件隔离后，模块级状态（计数器、缓存）才是各自私有的。
 * 3. **注册时机是每个 Lua 脚本创建时**。`llua` 的 C 闭包是 per-state 的（`add_callback_function`
 *    要传 state），所以不能「注册一次全局生效」；`PsychLuaApi` 在 `registerAll()` 里按需补注册。
 * 4. **顶层只放定义**。脚本在启动阶段（还没有 `PlayState`）就会被解析执行，顶层读 `game` 会失败；
 *    函数体里读则没问题 —— `invoke()` 每次调用前都会把最新的 `game` 写回解释器。
 *
 * ## 导出哪些函数
 *
 * 两种写法都认：
 *
 * ```haxe
 * // A. 显式导出表（推荐，辅助函数不会漏到 Lua 里）
 * function api() {
 *   return {
 *     lockCamToBF: function(x) { return lock(x); },
 *     shake: function(power) { ... }
 *   };
 * }
 * function lock(x) { ... }     // 内部辅助，不导出
 * ```
 *
 * ```haxe
 * // B. 顶层函数，全部导出（以下划线开头的除外）
 * function lockCamToBF(?offsetX:Float = 0) { ... }
 * function _helper() { ... }   // 不导出
 * ```
 */
@:nullSafety
class PsychLuaCustomApi
{
  /**
   * 视为 HScript 源码的扩展名。
   *
   * 与 `HScriptScriptManager.EXTENSIONS` 保持一致：mod 作者从 `hxc/` 挪一个文件到 `api/`，
   * 不该因为扩展名不同就整段失效。
   */
  public static final EXTENSIONS:Array<String> = ['.hx', '.hscript', '.hsc', '.hxs', '.hxc'];

  /**
   * 永不导出成 Lua 全局的名字。
   *
   * `api` 是导出表本身；`this` 早被替换成 `__script__`；其余是 hscript 的关键字/内建，
   * 注册了也只会遮蔽 Lua 自己的东西。
   */
  public static final RESERVED:Array<String> = [
    'api', 'this', 'function', 'var', 'if', 'else', 'return', 'null', 'true', 'false'
  ];

  /** 解析过的文件，按加载顺序。`null` 表示还没扫过。 */
  static var _files:Null<Array<ApiFile>> = null;

  /** 名字 → 文件，`invoke` 用。第一次构建 {@link files} 时填好。 */
  static var _byName:Map<String, ApiFile> = new Map();

  /** 已经告警过的重名，避免每个脚本都刷一遍同样的日志。 */
  static var _warned:Map<String, Bool> = new Map();

  /**
   * 丢掉解析结果，下次用到时重新读盘。
   *
   * 由 `ModRegistry.refresh()`（装/卸/开关 mod）与 `PsychMods.refresh()` 触发；改完 `api/*.hx`
   * 重开一首歌也能生效，因为脚本集合是每首歌重建的。
   */
  public static function reload():Void
  {
    _files = null;
    _byName = new Map();
    _warned = new Map();
  }

  /**
   * 所有导出函数名，按文件顺序。
   */
  public static function names():Array<String>
  {
    var result:Array<String> = [];
    for (file in files())
    {
      for (name in file.functions.keys())
      {
        if (!result.contains(name)) result.push(name);
      }
    }
    return result;
  }

  /** Whether a name is exported by some `api/` file. */
  public static function has(name:Null<String>):Bool
  {
    if (name == null || name.length == 0) return false;
    files();
    return _byName.exists(name);
  }

  /**
   * 调用一个导出函数。
   *
   * @param name The Lua-facing name.
   * @param args Arguments converted from Lua (tables arrive as anonymous objects / arrays).
   * @param host The gameplay host of the *calling* script, used to refresh `game`.
   * @return Whatever the HScript function returned, or `null` when it does not exist / threw.
   */
  public static function invoke(name:String, args:Array<Dynamic>, host:Null<PsychLuaHost>):Dynamic
  {
    if (name == null) return null;
    files();

    final file:Null<ApiFile> = _byName.get(name);
    if (file == null) return null;

    return file.invoke(name, args == null ? [] : args, host);
  }

  /**
   * Warn once when a mod exports a name the engine already owns.
   *
   * @return `true` when the name collides (and must therefore be skipped).
   */
  public static function isBuiltinName(name:String, builtinNames:haxe.Constraints.IMap<String, Dynamic>):Bool
  {
    if (builtinNames == null || name == null) return false;
    if (!builtinNames.exists(name)) return false;

    final key:String = 'builtin:' + name;
    if (!_warned.exists(key))
    {
      _warned.set(key, true);
      PsychLuaManager.fileLog('[lua-api] "$name" 与内置 API 同名，自定义定义被忽略（内置优先）');
    }
    return true;
  }

  /**
   * 一行人话，给加载报告用：`api: 3 个函数（2 文件）`。
   */
  public static function describe():String
  {
    final loaded:Array<ApiFile> = files();
    if (loaded.length == 0) return 'api: 无';

    var count:Int = 0;
    for (file in loaded) count += file.functions.size();
    return 'api: $count 个函数（${loaded.length} 文件）';
  }

  /* ===================== loading ===================== */

  /**
   * 扫描并解析所有 `api/` 目录（缓存）。
   */
  public static function files():Array<ApiFile>
  {
    final cached:Null<Array<ApiFile>> = _files;
    if (cached != null) return cached;

    final result:Array<ApiFile> = [];
    _byName = new Map();

    for (entry in collectFiles())
    {
      final file:Null<ApiFile> = ApiFile.load(entry.path, entry.mod);
      if (file == null) continue;

      result.push(file);

      for (name in file.functions.keys())
      {
        // 先加载的赢：`searchDirs()` 已经是优先级顺序（当前 mod → 全局 → 共享 → MicroMod）。
        if (_byName.exists(name)) continue;
        _byName.set(name, file);
      }
    }

    // 先把结果写进缓存再打日志：`describe()` 自己也读 `_files`，若此处还是 null 就会回头再进
    // `files()`，变成无限递归。
    _files = result;

    if (result.length > 0)
    {
      trace('[lua-api] ${describe()}');
    }

    return result;
  }

  /**
   * 每个搜索目录下的 `api/` 文件夹里的脚本文件。
   *
   * 用 `PsychMods.searchDirs()` 而不是 `listFiles('api')`：后者只返回文件名，两个 mod 各有一个
   * `camera.hx` 时会被去重成一条，其中一个 mod 的 API 就永远不生效。这里保留目录，
   * 顺便知道每个函数属于哪个 mod（日志和冲突提示都要）。
   */
  static function collectFiles():Array<{path:String, mod:String}>
  {
    var result:Array<{path:String, mod:String}> = [];

    #if sys
    final root:Null<String> = PsychMods.modsRoot();

    for (dir in PsychMods.searchDirs())
    {
      if (dir == null || dir.length == 0) continue;

      final mod:String = (root != null && dir == root) ? '' : lastSegment(dir);

      // MicroMod 的启用状态是它自己的（不带 pack.json），未启用的不导出 —— 否则玩家在模组
      // 菜单里关掉一个 MicroMod，它的 API 仍然出现在每个 Lua 脚本里。
      if (mod.length > 0 && MicroModHandler.isMicroMod(mod) && !ModRegistry.isEnabled(mod)) continue;

      final folder:String = Path.join([dir, 'api']);
      var names:Array<String> = [];
      try
      {
        if (!sys.FileSystem.exists(folder) || !sys.FileSystem.isDirectory(folder)) continue;
        names = sys.FileSystem.readDirectory(folder);
      }
      catch (e:Dynamic)
      {
        continue;
      }

      names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

      for (name in names)
      {
        if (name == null || name.length == 0) continue;
        if (!isApiFile(name)) continue;

        final path:String = Path.join([folder, name]);
        var duplicate:Bool = false;
        for (existing in result)
        {
          if (existing.path == path)
          {
            duplicate = true;
            break;
          }
        }
        if (!duplicate) result.push({path: path, mod: mod});
      }
    }
    #end

    return result;
  }

  static function isApiFile(name:String):Bool
  {
    final lowered:String = name.toLowerCase();
    for (extension in EXTENSIONS)
    {
      if (lowered.endsWith(extension)) return true;
    }
    return false;
  }

  static function lastSegment(path:String):String
  {
    var trimmed:String = path;
    while (trimmed.length > 0 && (trimmed.endsWith('/') || trimmed.endsWith('\\')))
      trimmed = trimmed.substr(0, trimmed.length - 1);

    final slash:Int = trimmed.lastIndexOf('/') > trimmed.lastIndexOf('\\') ? trimmed.lastIndexOf('/') : trimmed.lastIndexOf('\\');
    return slash < 0 ? trimmed : trimmed.substr(slash + 1);
  }
}

/**
 * 一个 `api/*.hx` 文件。
 *
 * 解释器是**持久**的：文件里 `var counter = 0` 这类模块级状态在多次调用之间保留，和 Psych 的
 * HScript 单实例语义一致。每次调用前只把 `game` / `__script__` 刷成当前值。
 */
@:nullSafety
class ApiFile
{
  public final path:String;
  public final fileName:String;
  public final mod:String;

  /** 这个文件导出的函数，名字 → hscript 闭包。 */
  public final functions:Map<String, Dynamic> = new Map();

  final interp:hscript.Interp;

  function new(path:String, mod:String, interp:hscript.Interp)
  {
    this.path = path;
    this.fileName = haxe.io.Path.withoutDirectory(path);
    this.mod = mod;
    this.interp = interp;
  }

  /**
   * 读文件、跑顶层、收集导出的函数。
   *
   * @return 解析成功的文件，`null` 表示读/解析失败（已记日志）。
   */
  public static function load(path:String, mod:String):Null<ApiFile>
  {
    #if sys
    var source:Null<String> = null;
    try
    {
      source = sys.io.File.getContent(path);
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog('[lua-api] $path 读取失败: $e');
      return null;
    }

    if (source == null || source.length == 0) return null;

    final label:String = 'api/$mod/' + haxe.io.Path.withoutDirectory(path);
    final prepared = PsychHScript.prepare(source, label);
    if (prepared.ast == null) return null;

    final interp = new PsychHScript.PsychInterp(null);
    // 启动阶段没有 PlayState，`game` 先在 seed 里是 null；provider 让每次 `get()` 现取，
    // 避免 `game.notes` / `game.boyfriend` 这些专门修的字段在进歌后仍走 `super.get`。
    interp.gameProvider = function():Null<funkin.play.PlayState> {
      return cast interp.variables.get('game');
    };

    final seed:Map<String, Dynamic> = PsychHScript.buildSeed(mod, null, null, prepared.imports);
    for (name in seed.keys())
    {
      interp.variables.set(name, seed.get(name));
    }

    try
    {
      interp.execute(prepared.ast);
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog('[lua-api] $label 顶层执行失败: $e');
      return null;
    }

    final file = new ApiFile(path, mod, interp);
    file.collect(prepared.cleaned);

    if (file.functions.size() == 0)
    {
      PsychLuaManager.fileLog('[lua-api] $label 没有导出任何函数（写 `function api() { return {...}; }` 或顶层 function）');
      return null;
    }

    PsychLuaManager.fileLog('[lua-api] $label → ' + [for (name in file.functions.keys()) name].join(', '));
    return file;
    #else
    return null;
    #end
  }

  /**
   * 收集导出函数：优先 `api` 表，其次源码里的顶层 `function name()`。
   */
  function collect(cleaned:String):Void
  {
    final table:Null<Dynamic> = readApiTable();
    if (table != null)
    {
      registerTable(table);
      if (functions.size() > 0) return;
    }

    // 没有 `api` 表 → 把顶层函数全导出。正则抓定义名，再从解释器取真正的闭包，
    // 这样注释掉的、嵌套在别的函数里的同名定义都不会被误注册。
    final regex:EReg = new EReg("(?m)^[ \\t]*function[ \\t]+([A-Za-z_][A-Za-z0-9_]*)[ \\t]*\\(", "g");
    var source:String = cleaned;
    while (regex.match(source))
    {
      final name:String = regex.matched(1);
      source = regex.matchedRight();
      add(name, interp.variables.get(name));
    }
  }

  /**
   * `function api() { return { ... }; }` 的返回值，或 `var api = { ... };` 本身。
   */
  function readApiTable():Null<Dynamic>
  {
    var value:Null<Dynamic> = interp.variables.get('api');
    if (value == null) return null;

    if (Reflect.isFunction(value))
    {
      try
      {
        value = Reflect.callMethod(null, value, []);
      }
      catch (e:Dynamic)
      {
        PsychLuaManager.fileLog('[lua-api] $fileName: api() 调用失败: $e');
        return null;
      }
    }

    return value;
  }

  function registerTable(table:Dynamic):Void
  {
    if (table == null) return;

    // Lua 表在 Haxe 侧可能是匿名对象（hx::Anon）或 Map，两种都要认。
    if (Std.isOfType(table, haxe.Constraints.IMap))
    {
      final map:haxe.Constraints.IMap<Dynamic, Dynamic> = cast table;
      for (key in map.keys())
      {
        add(Std.string(key), map.get(key));
      }
      return;
    }

    for (field in Reflect.fields(table))
    {
      add(field, Reflect.field(table, field));
    }
  }

  function add(name:Null<String>, value:Null<Dynamic>):Void
  {
    if (name == null || name.length == 0) return;
    if (name.charAt(0) == '_') return;
    if (PsychLuaCustomApi.RESERVED.indexOf(name) >= 0) return;
    if (value == null || !Reflect.isFunction(value)) return;
    if (functions.exists(name)) return;

    functions.set(name, value);
  }

  /**
   * 调用本文件导出的一个函数。
   *
   * hscript 的函数对象是**单参数**闭包（`function(args:Array<Dynamic>)`，见 `Interp` 的
   * `EFunction`），所以这里必须把整个参数数组当成**一个**实参传进去；用
   * `Reflect.callMethod(null, fn, args)` 展开会在 hxcpp 上直接 "Null Object Reference"。
   */
  public function invoke(name:String, args:Array<Dynamic>, host:Null<PsychLuaHost>):Dynamic
  {
    final fn:Null<Dynamic> = functions.get(name);
    if (fn == null) return null;

    applyContext(host);

    try
    {
      return Reflect.callMethod(null, fn, [args]);
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog('[lua-api] $fileName.$name() 抛错: $e');
      return null;
    }
  }

  /**
   * 把调用方的运行时上下文写回解释器。
   *
   * `game` 必须是**当前**的 PlayState：解释器在启动时就建好了，那时 `game` 是 `null`。
   */
  function applyContext(host:Null<PsychLuaHost>):Void
  {
    final state:Null<funkin.play.PlayState> = host != null ? host.playState() : null;
    interp.variables.set('game', state);
    interp.variables.set('__script__', {modFolder: mod});
  }
}
