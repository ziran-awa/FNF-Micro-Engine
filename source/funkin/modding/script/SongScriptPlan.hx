package funkin.modding.script;

import funkin.modding.psych.PsychMods;
import haxe.Json;
import haxe.io.Path;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/**
 * 「这一首歌里到底跑哪些脚本」的玩家自选清单。
 *
 * 引擎默认的加载规则是**固定**的：本曲 mod 的 `data/<song>/**`、`data/script.lua`、
 * 舞台 / 角色 / 事件脚本、`runsGlobally` 模组的 `scripts/**`、MicroMod 的 `lua/` `hxc/`……
 * 玩家能做的只有「换掉整个 mod」。这个类给出一条**逐文件**的旁路：
 *
 * | 操作 | 效果 |
 * | --- | --- |
 * | 关闭（mute） | 解析到该文件的加载直接跳过（Lua 与 HScript 都吃这一条） |
 * | 追加（extra） | 这首歌额外加载某个文件，**可以来自任何启用的模组**（混用） |
 * | Shader 指定 | 把某个 shader 名字（`healthbar`）指向指定的 `.frag` / `.vert`，可以是别的模组的版本 |
 * | Shader 绑定 | 把那个文件**贴到游戏画面上**（`camGame` 的 `ShaderFilter`），进歌就看得见 |
 *
 * ### 键的写法
 *
 * 一律是 `模组目录名|mod 内相对路径`，例如 `YOURSELF|data/silly-billy/healthbar.hxs`。
 * 相对路径用正斜杠，比较时整体转小写（Windows 路径大小写不敏感，两份同样的脚本不该被认成两个）。
 * 用「mod 名 + 相对路径」而不是绝对路径，是为了让清单能跟着 `mods/` 目录整体搬走还能用。
 *
 * ### 何时生效
 *
 * 脚本在 `PlayState` 创建时一次性加载，所以清单**不是热重载**：`SongScriptPlan.begin()`
 * 在 `PsychLuaManager.beginForSong()` 开头调用，`end()` 在歌曲结束时撤销。
 * 没有 `begin()` 时所有查询都返回「没限制」——启动阶段加载的全局脚本不会被上一首歌的清单污染。
 *
 * ### 落盘
 *
 * `mods/_song_scripts.json`。放在 mods 根目录而不是存档里，理由和 Lua 编辑器的 `.bak` 一样：
 * 玩家要能直接看、直接改、直接删；坏了也就是一行删除的事，不会连带存档。
 */
@:nullSafety
class SongScriptPlan
{
  public static final VERSION:Int = 1;

  /// 清单文件名，写在 `mods/` 根目录下。前置下划线，一眼知道不是模组。
  public static final FILE_NAME:String = '_song_scripts.json';

  // ---- 种类（与 `SongLuaScope.KIND_*` 同值，避免两处各写一套字符串）----
  public static final KIND_LUA:String = 'lua';
  public static final KIND_HSCRIPT:String = 'hscript';
  public static final KIND_SHADER:String = 'shader';

  /** 当前生效的歌曲键；`null` 表示没有歌在跑（不做任何限制）。 */
  static var active:Null<String> = null;

  /** 被关掉的键（小写）。 */
  static var muted:Map<String, Bool> = new Map<String, Bool>();

  /** 额外加载的键（小写，保持加入顺序）。 */
  static var extras:Array<String> = [];

  /** shader 名字 → 键。同一个名字只能指向一个文件。 */
  static var shaderTargets:Map<String, String> = new Map<String, String>();

  /**
   * 贴到画面上的 shader 文件键（小写，保持加入顺序）。
   *
   * 与 {@link shaderTargets} 的区别是「谁负责用」：指定只是准备好文件，等脚本
   * `initLuaShader(名字)` 来要；绑定则由引擎自己在进歌时把它挂成 `camGame` 的全屏
   * `ShaderFilter` —— 玩家选了就一定能看见，不需要任何脚本配合。
   */
  static var boundShaders:Array<String> = [];

  /** 全部歌曲的清单，按歌曲键索引。 */
  static var book:Map<String, StoredPlan> = new Map<String, StoredPlan>();

  static var bookLoaded:Bool = false;
  static var dirty:Bool = false;

  // ---- 生命周期 ----

  /**
   * 进入一首歌：装载它的清单。
   *
   * 必须在加载任何脚本**之前**调用（`PsychLuaManager.beginForSong()` 的第一件事），
   * 否则第一批脚本按旧规则加载完了才发现有清单。
   *
   * @param songId 歌曲 id。
   * @param modFolder 歌曲所属模组目录名；原版歌传 `null`。
   */
  public static function begin(songId:Null<String>, modFolder:Null<String>):Void
  {
    end();

    if (songId == null || songId.length == 0) return;

    active = songKey(songId, modFolder);
    loadBook();

    final plan:Null<StoredPlan> = book.get(active);
    if (plan == null) return;

    for (key in plan.mute)
      muted.set(key, true);

    for (key in plan.extra)
    {
      final normalised:String = key.toLowerCase();
      if (!extras.contains(normalised)) extras.push(normalised);
    }

    for (name => target in plan.shaders)
      shaderTargets.set(name.toLowerCase(), target);

    for (key in plan.bound)
    {
      final normalised:String = key.toLowerCase();
      if (!boundShaders.contains(normalised)) boundShaders.push(normalised);
    }
  }

  /** 离开歌曲：丢掉当前清单，回到「不限制」。 */
  public static function end():Void
  {
    active = null;
    muted = new Map<String, Bool>();
    extras = [];
    shaderTargets = new Map<String, String>();
    boundShaders = [];
  }

  /** 当前是不是有一首歌的清单在生效。界面据此提示「改完要重进歌」。 */
  public static function isActive():Bool
  {
    return active != null;
  }

  public static function activeKey():Null<String>
  {
    return active;
  }

  // ---- 查询（运行时用）----

  /** 这个绝对路径的脚本是否被本曲关掉了。没有清单 / 路径不属于任何 mod 时恒 `false`。 */
  public static function isMuted(absolutePath:String):Bool
  {
    if (active == null || !muted.keys().hasNext()) return false;

    final key:Null<String> = keyOfPath(absolutePath);
    if (key == null) return false;

    return muted.exists(key.toLowerCase());
  }

  /** 额外要加载的文件（绝对路径，已过滤掉不存在的与被关掉的）。 */
  public static function extraPaths(kind:String):Array<String>
  {
    var result:Array<String> = [];
    if (active == null) return result;

    for (key in extras)
    {
      if (muted.exists(key)) continue;

      final path:Null<String> = resolveKey(key);
      if (path == null) continue;
      if (kindOfPath(path) != kind) continue;

      if (!result.contains(path)) result.push(path);
    }

    return result;
  }

  /** 某个 shader 名字被指定的文件（绝对路径）；没指定返回 `null`。 */
  public static function shaderOverridePath(name:String):Null<String>
  {
    if (active == null || name == null) return null;

    // 查的时候统一小写：GLSL 文件名 `3D.frag` 与 Lua 里的 `initLuaShader('3d')` 指的是同一个
    // shader，区分大小写会让「界面上明明指定了、进歌还是老样子」。
    final target:Null<String> = shaderTargets.get(name.toLowerCase());
    if (target == null) return null;

    return resolveKey(target);
  }

  // ---- 编辑（界面用）----

  /**
   * 打开 / 关闭一个文件。
   *
   * 关闭是「先加上 mute」，打开是「从 mute 里删掉」；两者都只影响本曲清单。
   */
  public static function setMuted(key:String, on:Bool):Void
  {
    if (active == null || key == null || key.length == 0) return;

    final normalised:String = key.toLowerCase();
    if (on) muted.set(normalised, true);
    else muted.remove(normalised);

    remember();
  }

  public static function isMutedKey(key:String):Bool
  {
    if (key == null) return false;
    return muted.exists(key.toLowerCase());
  }

  /** 把「别的模组的一个脚本」加进这首歌。已经在列表里时什么都不做。 */
  public static function addExtra(key:String):Void
  {
    if (active == null || key == null || key.length == 0) return;

    final normalised:String = key.toLowerCase();
    if (!extras.contains(normalised)) extras.push(normalised);
    // 之前关掉过同一个文件：再加就是「重新要它」，所以顺手解除静音，否则加了也不生效。
    muted.remove(normalised);

    remember();
  }

  public static function removeExtra(key:String):Void
  {
    if (active == null || key == null) return;

    final normalised:String = key.toLowerCase();
    extras.remove(normalised);

    remember();
  }

  public static function isExtra(key:String):Bool
  {
    if (key == null) return false;
    return extras.contains(key.toLowerCase());
  }

  /**
   * 让某个 shader 名字改用指定文件；`target` 传 `null` 表示恢复默认（按名字全局找）。
   */
  public static function setShaderTarget(name:String, target:Null<String>):Void
  {
    if (active == null || name == null || name.length == 0) return;

    final key:String = name.toLowerCase();
    if (target == null) shaderTargets.remove(key);
    else shaderTargets.set(key, target.toLowerCase());

    remember();
  }

  /** `name` 现在指向的是不是 `key`。 */
  public static function isShaderTarget(name:String, key:String):Bool
  {
    if (name == null || key == null) return false;

    final target:Null<String> = shaderTargets.get(name.toLowerCase());
    return target != null && target == key.toLowerCase();
  }

  /** 本曲指定过的全部 shader 名字（小写）。歌曲开始时用来预读 / 写报告。 */
  public static function selectedShaderNames():Array<String>
  {
    var names:Array<String> = [];
    for (name in shaderTargets.keys())
      names.push(name);
    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    return names;
  }

  /** `名字 -> 文件` 的可读摘要，报告行用。 */
  public static function describeShaders():String
  {
    var parts:Array<String> = [];
    for (name in selectedShaderNames())
    {
      final target:Null<String> = shaderTargets.get(name);
      parts.push('$name -> ${target == null ? '?' : describeKey(target)}');
    }
    return parts.join(', ');
  }

  public static function hasShaderTarget(name:String):Bool
  {
    if (name == null) return false;
    return shaderTargets.exists(name.toLowerCase());
  }

  // ---- Shader 绑定（贴到画面）----

  /**
   * 把这个 shader 文件绑定到画面上 / 取消绑定。
   *
   * 和 `setShaderTarget` 是两个不同的动作，界面上一次点击会**同时**做：
   * 绑定负责「进歌就能看见」，指定负责「脚本按名字要的时候拿到的是这份」。
   */
  public static function setShaderBound(key:String, on:Bool):Void
  {
    if (active == null || key == null || key.length == 0) return;

    final normalised:String = key.toLowerCase();
    if (on)
    {
      if (!boundShaders.contains(normalised)) boundShaders.push(normalised);
    }
    else
    {
      boundShaders.remove(normalised);
    }

    remember();
  }

  public static function isShaderBound(key:String):Bool
  {
    if (key == null) return false;
    return boundShaders.contains(key.toLowerCase());
  }

  /** 本曲要贴到画面上的 shader 文件键（副本，调用方随便改）。 */
  public static function boundShaderKeys():Array<String>
  {
    return boundShaders.copy();
  }

  /** 有没有任何 shader 被绑到画面上。`PlayState` 用它决定要不要挂 `ShaderFilter`。 */
  public static function hasBoundShaders():Bool
  {
    return active != null && boundShaders.length > 0;
  }

  /** 本曲有没有任何自定义（用于「恢复默认」按钮的可点状态与提示行）。 */
  public static function hasCustomization():Bool
  {
    return muted.keys().hasNext() || extras.length > 0 || shaderTargets.keys().hasNext() || boundShaders.length > 0;
  }

  /** 清掉本曲的全部自定义：回到引擎默认的加载规则。 */
  public static function clearCurrent():Void
  {
    if (active == null) return;

    muted = new Map<String, Bool>();
    extras = [];
    shaderTargets = new Map<String, String>();
    boundShaders = [];

    book.remove(active);
    dirty = true;
    flush();
  }

  /** 生效 / 关闭 / 追加 / shader 指定 / shader 绑定 的数量，给界面写摘要行。 */
  public static function stats():{muted:Int, extra:Int, shaders:Int, bound:Int}
  {
    var muteCount:Int = 0;
    for (_ in muted.keys())
      muteCount++;

    var shaderCount:Int = 0;
    for (_ in shaderTargets.keys())
      shaderCount++;

    return {muted: muteCount, extra: extras.length, shaders: shaderCount, bound: boundShaders.length};
  }

  // ---- 键 ----

  /**
   * 歌曲键：**只有歌曲 id**（全小写）。
   *
   * 刻意不让模组参与：选歌界面拿到的是 `FreeplaySongData.modFolder`（模组目录名），
   * 而进歌时 `PsychMods.currentMod()` 对这种歌可能返回空串（V-Slice 模组的歌不是 Psych 歌）。
   * 两边算出来不一样，玩家就会看到「改完没生效」。
   *
   * 两个模组带同一个 songId 时共用一份清单——这没关系：清单里存的是文件键，
   * 键里已经带了模组名，另一边的文件解析不到，自动失效。
   *
   * @param modFolder 仅为调用方便保留，不参与键。
   */
  public static function songKey(songId:String, modFolder:Null<String>):String
  {
    return songId.toLowerCase();
  }

  /** 由「模组目录名 + mod 内相对路径」拼键。 */
  public static function keyFor(modFolder:Null<String>, relative:Null<String>):String
  {
    final mod:String = modFolder == null ? '' : modFolder;
    var rel:String = relative == null ? '' : relative.replace('\\', '/');
    while (rel.length > 0 && rel.charAt(0) == '/')
      rel = rel.substr(1);

    return '$mod|$rel';
  }

  /**
   * 绝对路径 → 键。路径不在 `mods/` 下（内置资源、MicroMod 的独立根目录）时返回 `null`，
   * 也就是「这个文件不参与清单」。
   */
  public static function keyOfPath(absolutePath:String):Null<String>
  {
    if (absolutePath == null || absolutePath.length == 0) return null;

    final root:Null<String> = PsychMods.modsRoot();
    if (root == null) return null;

    final normal:String = absolutePath.replace('\\', '/');
    final base:String = root.replace('\\', '/');

    if (normal.length <= base.length + 1) return null;
    if (normal.substr(0, base.length).toLowerCase() != base.toLowerCase()) return null;

    var rest:String = normal.substr(base.length);
    while (rest.length > 0 && rest.charAt(0) == '/')
      rest = rest.substr(1);

    final slash:Int = rest.indexOf('/');
    if (slash <= 0) return null;

    // `mods/scripts/x.lua`：第一段是 Psych 的内容目录而不是模组名，
    // 说明这个文件直接放在共享 `mods/` 根下。模组名记成空串，
    // 键写成 `|scripts/x.lua` —— 这才是 `loadGlobalScripts()` 在共享根下能找到的那份文件。
    // （原来是 `mods|scripts/x.lua`，`resolveKey` 拼出 `mods/mods/scripts/…`，静音永远不生效。）
    final first:String = rest.substring(0, slash);
    // 例外：真的有模组就叫 `scripts` / `data` 这种名字时，第一段仍是模组名。
    if (PsychMods.isContentFolder(first) && !PsychMods.installedDirs().contains(first)) return '|$rest';

    final mod:String = rest.substring(0, slash);
    final relative:String = rest.substr(slash + 1);
    if (relative.length == 0) return null;

    return '$mod|$relative';
  }

  /** 键 → 绝对路径。找不到（文件被删 / 模组被停用）返回 `null`。 */
  public static function resolveKey(key:String):Null<String>
  {
    if (key == null || key.length == 0) return null;

    final bar:Int = key.indexOf('|');
    // `bar == 0` 是共享 `mods/` 根的键（`|scripts/x.lua`），模组名为空串。
    if (bar < 0) return null;

    final root:Null<String> = PsychMods.modsRoot();
    if (root == null) return null;

    final mod:String = bar == 0 ? '' : key.substring(0, bar);
    final relative:String = key.substr(bar + 1);
    if (relative.length == 0) return null;

    #if sys
    final direct:String = mod.length == 0 ? Path.join([root, relative]) : Path.join([root, mod, relative]);
    try
    {
      if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct)) return direct;
    }
    catch (e:Dynamic)
    {}
    #end

    // 大小写对不上时退回引擎自己的搜索（`mods/` 可能是从另一台机器拷过来的）。
    // 但搜索顺序会跑到**别的模组**里，所以结果必须仍然落在同一个模组目录：否则「A 模组的脚本」
    // 会静默换成 B 模组里同名的那份，玩家看到的是「我选的明明是这个」。
    final found:Null<String> = PsychMods.findFile(relative, true);
    if (found == null) return null;

    final foundKey:Null<String> = keyOfPath(found);
    if (foundKey == null) return null;
    if (foundKey.toLowerCase() != key.toLowerCase()) return null;

    return found;
  }

  /** 键的可读形式，状态行与日志用。 */
  public static function describeKey(key:String):String
  {
    if (key == null || key.length == 0) return '（未知）';

    final bar:Int = key.indexOf('|');
    if (bar < 0) return key;

    final mod:String = bar == 0 ? '' : key.substring(0, bar);
    final relative:String = key.substr(bar + 1);
    return mod.length == 0 ? relative : '$mod/$relative';
  }

  /** 扩展名 → 种类。清单只关心「能不能执行 / 能不能指定」。 */
  public static function kindOfPath(path:String):String
  {
    final extension:String = Path.extension(path).toLowerCase();

    if (extension == 'lua') return KIND_LUA;
    if (extension == 'frag' || extension == 'vert') return KIND_SHADER;
    return KIND_HSCRIPT;
  }

  // ---- 落盘 ----

  static function remember():Void
  {
    if (active == null) return;

    var muteList:Array<String> = [];
    for (key in muted.keys())
      muteList.push(key);

    book.set(active, {
      mute: muteList,
      extra: extras.copy(),
      shaders: shaderTargets.copy(),
      bound: boundShaders.copy()
    });

    dirty = true;
    flush();
  }

  /** 清单文件路径；没有可写的 `mods/` 时返回 `null`（清单只存在内存里）。 */
  public static function filePath():Null<String>
  {
    final root:Null<String> = PsychMods.modsRoot();
    if (root == null) return null;
    return Path.join([root, FILE_NAME]);
  }

  static function loadBook():Void
  {
    if (bookLoaded) return;
    bookLoaded = true;

    final path:Null<String> = filePath();
    if (path == null) return;

    #if sys
    try
    {
      if (!FileSystem.exists(path)) return;

      final raw:Dynamic = Json.parse(File.getContent(path));
      final songs:Dynamic = Reflect.field(raw, 'songs');
      if (songs == null) return;

      final fields:Array<String> = Reflect.fields(songs);
      for (songKeyValue in fields)
      {
        final entry:Dynamic = Reflect.field(songs, songKeyValue);
        if (entry == null) continue;

        final muteList:Array<String> = [];
        final rawMute:Dynamic = Reflect.field(entry, 'mute');
        if (rawMute != null)
        {
          for (item in (rawMute : Array<Dynamic>))
          {
            if (item == null) continue;
            muteList.push(Std.string(item).toLowerCase());
          }
        }

        final extraList:Array<String> = [];
        final rawExtra:Dynamic = Reflect.field(entry, 'extra');
        if (rawExtra != null)
        {
          for (item in (rawExtra : Array<Dynamic>))
          {
            if (item == null) continue;
            extraList.push(Std.string(item).toLowerCase());
          }
        }

        final shaders:Map<String, String> = new Map<String, String>();
        final rawShaders:Dynamic = Reflect.field(entry, 'shaders');
        if (rawShaders != null)
        {
          for (name in Reflect.fields(rawShaders))
          {
            final target:Dynamic = Reflect.field(rawShaders, name);
            if (target == null) continue;
            shaders.set(name.toLowerCase(), Std.string(target).toLowerCase());
          }
        }

        final bound:Array<String> = [];
        final rawBound:Dynamic = Reflect.field(entry, 'bound');
        if (rawBound != null)
        {
          for (item in (rawBound : Array<Dynamic>))
          {
            if (item == null) continue;
            bound.push(Std.string(item).toLowerCase());
          }
        }

        book.set(songKeyValue.toLowerCase(), {mute: muteList, extra: extraList, shaders: shaders, bound: bound});
      }
    }
    catch (e:Dynamic)
    {
      // 清单坏了就当没有：一份用户自选的配置文件不值得让整首歌进不去。
      trace(' WARNING '.warning() + '[SongScriptPlan] 读取 $FILE_NAME 失败，按默认规则加载: $e');
    }
    #end
  }

  /** 把清单写回 `mods/_song_scripts.json`。写失败只记一行日志。 */
  public static function flush():Void
  {
    if (!dirty) return;

    final path:Null<String> = filePath();
    if (path == null) return;

    #if sys
    try
    {
      final songs:Dynamic = {};

      for (songKeyValue in book.keys())
      {
        final plan:Null<StoredPlan> = book.get(songKeyValue);
        if (plan == null) continue;
        if (plan.mute.length == 0 && plan.extra.length == 0 && !plan.shaders.keys().hasNext() && plan.bound.length == 0) continue;

        // `Map` 不能直接 `Json.stringify`（会被序列化成 `{}`），转成普通对象再写。
        final shaders:Dynamic = {};
        for (name => target in plan.shaders)
          Reflect.setField(shaders, name, target);

        Reflect.setField(songs, songKeyValue, {
          mute: plan.mute,
          extra: plan.extra,
          shaders: shaders,
          bound: plan.bound
        });
      }

      File.saveContent(path, Json.stringify({
        version: VERSION,
        songs: songs
      }, '  '));
      dirty = false;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[SongScriptPlan] 写入 $FILE_NAME 失败: $e');
    }
    #end
  }

  /** 供界面「重新读盘」用（另一个窗口改了文件的时候）。 */
  public static function reload():Void
  {
    bookLoaded = false;
    book = new Map<String, StoredPlan>();
    dirty = false;

    final current:Null<String> = active;
    if (current == null) return;

    loadBook();
    end();
    beginFromKey(current);
  }

  static function beginFromKey(key:String):Void
  {
    active = key;

    final plan:Null<StoredPlan> = book.get(key);
    if (plan == null) return;

    for (item in plan.mute)
      muted.set(item, true);
    for (item in plan.extra)
      extras.push(item);
    for (name => target in plan.shaders)
      shaderTargets.set(name.toLowerCase(), target);
    for (item in plan.bound)
      boundShaders.push(item);
  }
}

/** 一首歌的清单（内存形态）。 */
typedef StoredPlan =
{
  var mute:Array<String>;
  var extra:Array<String>;
  var shaders:Map<String, String>;
  /** 贴到画面上的 shader 文件键。老版本清单里没有这个字段，读出来就是空数组。 */
  var bound:Array<String>;
}
