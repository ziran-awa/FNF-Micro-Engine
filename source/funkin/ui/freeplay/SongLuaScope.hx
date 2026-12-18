package funkin.ui.freeplay;

#if sys
import funkin.modding.PsychModHandler;
import funkin.modding.micromod.MicroModHandler;
import funkin.modding.psych.PsychLuaManager;
import funkin.modding.psych.PsychLuaScriptIndex;
import funkin.modding.psych.PsychMods;
import haxe.io.Path;
import sys.FileSystem;

/**
 * 找出「这一首歌运行时真正会加载的脚本 / 着色器 / 谱面」。
 *
 * 原来这个类只会列 Lua（Psych 的 `data/<song>/**`）。但实际一首歌在执行的东西有三种，
 * 而且**不区分 Psych 和 V-Slice**：
 *
 * | 种类 | 来自哪里 | 谁加载 |
 * | --- | --- | --- |
 * | Lua | `data/<song>/**`、`data/script.lua`、`scripts/**`、MicroMod `lua/` | `PsychLuaManager` |
 * | HScript（`.hx` / `.hxs` / `.hsc` / `.hscript` / `.hxc`） | 同上 + `data/global/**` | `HScriptScriptManager` |
 * | Shader（`.frag` / `.vert`） | `<mod>/shaders/**`、`<mod>/shared/shaders/**` | `PsychShader` |
 * | 谱面 / 事件（`.json`） | `data/<song>/*.json`、`data/songs/<id>/*.json` | `PsychModHandler` / V-Slice 数据集 |
 *
 * 三条设计约定：
 *
 * - 目录名一律走引擎自己的规则（{@link PsychLuaManager.songFolders}、
 *   {@link MicroModHandler.folderNames}），**不许自己拼 `data/$songId`**。
 *   Psych 用 `formatToSongPath`（保留括号），V-Slice 的 id 是 `slugify` 的结果，
 *   同一首歌的目录名可能不同；拼错的表现是「编辑器说没有、游戏里在跑」。
 * - 每个条目的 `group` 是**给人看的分组名**，`kind` 是给程序判断的（决定用哪个语法检查）。
 * - 顺序 = 列表显示顺序，`SongLuaEditorState` 直接照抄。
 */
@:nullSafety
class SongLuaScope
{
  // ---- 种类 ----

  /// Psych / V-Slice 的 Lua 脚本。
  public static final KIND_LUA:String = 'lua';

  /// Codename 风格的 HScript（`.hx` / `.hxs` / …）。
  public static final KIND_HSCRIPT:String = 'hscript';

  /// 运行时 GLSL（`.frag` / `.vert`）。
  public static final KIND_SHADER:String = 'shader';

  /// 谱面与事件 JSON。
  public static final KIND_CHART:String = 'chart';

  // ---- 分组 ----

  /// 「只在这首歌里跑」—— `data/<song>/` 里的脚本与谱面。
  public static final GROUP_SONG:String = '本曲脚本 / 谱面';

  /// 整个 mod 共享的 `data/script.lua` 与 `data/global/`。
  public static final GROUP_SHARED:String = '共享脚本（所有歌曲）';

  /// 全局脚本 `scripts/`（`runsGlobally` 模组 + `mods/` 共享根 + 本曲模组），每首歌都会跑。
  public static final GROUP_MOD:String = '全局脚本 scripts/（每首歌开始都会加载）';

  /// 谱面里用到的自定义事件（`custom_events/*.lua`、`data/events/*.hx`）。
  public static final GROUP_EVENT:String = '自定义事件（所有歌曲）';

  /// MicroMod 的 `lua/` 与 `hxc/`（`project.json` 可改名）。
  public static final GROUP_MICRO:String = 'MicroMod 脚本（全局）';

  /// 所有启用的 mod 的 `shaders/`。
  public static final GROUP_SHADER:String = '模组 Shader（按名字调用）';

  /// 「脚本选择」里给**其它**模组的分组前缀，后面拼 ` · <模组名>`。
  public static final GROUP_OTHER:String = '其它模组';

  /// 各类脚本的扩展名。`hxc` 是本站兼容层自己的写法（Codename 的 `hx` 家族之一）。
  public static final HSCRIPT_EXTENSIONS:Array<String> = ['hx', 'hxs', 'hsc', 'hscript', 'hxc'];

  /**
   * 列出这首歌相关的全部可编辑文件。
   *
   * @param modFolder 这首歌所属的模组目录名（`FreeplaySongData.modFolder`），原版歌传 `null`。
   * @param songId 歌曲 id。
   */
  public static function list(modFolder:Null<String>, songId:String):Array<SongScriptEntry>
  {
    var result:Array<SongScriptEntry> = [];
    var seen:Map<String, Bool> = new Map<String, Bool>();

    // 先收**全局脚本**：`scripts/` 不是「本曲 mod 私有」的目录。
    // `PsychLuaManager.loadGlobalScripts()` 扫的是 `PsychMods.globalScriptDirs()`
    // （`runsGlobally` 模组 → `mods/` 共享根 → 本曲 mod），这些文件**每首歌都会跑**。
    // 漏掉它们（尤其是别的 `runsGlobally` 模组和 `mods/scripts/` 里的）会让界面把它们当成
    // 「可选」，点一下变成「追加」（同一份脚本加载两遍）而不是关掉 —— 就是「识别不了全局 lua」。
    // 与 modFolder 无关：原版歌同样吃全局脚本，所以这一段必须在下面的分支之外。
    for (dir in PsychMods.globalScriptDirs())
    {
      collect(modNameOf(dir), Path.join([dir, 'scripts']), 'scripts', GROUP_MOD, ALL_SCRIPT_EXTENSIONS, seen, result);
    }

    if (modFolder != null && modFolder.length > 0)
    {
      // 收窄成非空局部变量：`SongScriptEntry.modFolder` 是 `String`，
      // 直接塞 `Null<String>` 会被 null safety 拦下来。
      final modName:String = modFolder;

      final root:Null<String> = PsychModHandler.modsRoot();
      if (root != null)
      {
        final modRoot:String = Path.join([root, modName]);
        if (isDirectory(modRoot))
        {
          // 本曲：`data/<folder>/**`。几个候选目录可能指向同一个真实目录（大小写 / 标点差异），
          // 所以按小写绝对路径去重 —— 重复列一行会让人以为有第二份脚本。
          //
          // 这里同时收 Lua、HScript 和 JSON：Psych 的老布局把谱面和本曲脚本放在同一个目录里
          // （`data/silly-billy/healthbar.hxs` 就是这种），分开扫会漏。
          for (folder in PsychLuaManager.songFolders(songId))
          {
            collect(modName, Path.join([modRoot, 'data', folder]), 'data/$folder', GROUP_SONG, ALL_SONG_EXTENSIONS, seen, result);
          }

          // V-Slice 数据集布局：`data/songs/<id>/<difficulty>.json`，脚本也常并排放在这里。
          collect(modName, Path.join([modRoot, 'data', 'songs', songId]), 'data/songs/$songId', GROUP_SONG, ALL_SONG_EXTENSIONS, seen,
            result);

          // 老 Psych 的单文件谱面 `data/<song>.json`。
          for (ext in ['json'])
          {
            final flat:String = Path.join([modRoot, 'data', '$songId.$ext']);
            if (isFile(flat))
            {
              push(seen, result, {
                modFolder: modName,
                group: GROUP_SONG,
                relative: 'data/$songId.$ext',
                path: flat,
                name: '$songId.$ext',
                kind: KIND_CHART
              });
            }
          }

          final sharedScript:String = Path.join([modRoot, 'data', 'script.lua']);
          if (isFile(sharedScript))
          {
            push(seen, result, {
              modFolder: modName,
              group: GROUP_SHARED,
              relative: 'data/script.lua',
              path: sharedScript,
              name: 'script.lua',
              kind: KIND_LUA
            });
          }

          collect(modName, Path.join([modRoot, 'data', 'global']), 'data/global', GROUP_SHARED, ALL_SCRIPT_EXTENSIONS, seen, result);

          // 本曲模组自己的 `scripts/`。上面已经按 `globalScriptDirs()` 扫过一次，但那个列表
          // 依赖 `currentMod()`，而选歌界面里它可能还是空的（只有进歌时才
          // `applyCurrentModForSong`）⇒ 这里按模组目录再补一次；`seen` 会去重，不会多出行。
          collect(modName, Path.join([modRoot, 'scripts']), 'scripts', GROUP_MOD, ALL_SCRIPT_EXTENSIONS, seen, result);

          // 谱面事件：Psych 的 `custom_events/<事件名>.lua`，Codename 的 `data/events/<事件名>.hx`。
          // 「改这首歌的事件」实际改的就是这两个目录 —— 它们按事件名被所有歌共用，
          // 所以单独一组，别让人以为删掉不影响别的歌。
          collect(modName, Path.join([modRoot, 'custom_events']), 'custom_events', GROUP_EVENT, ['lua'], seen, result);
          collect(modName, Path.join([modRoot, 'data', 'events']), 'data/events', GROUP_EVENT, HSCRIPT_EXTENSIONS, seen, result);

          // 本 mod 的着色器。`shared/shaders` 是「把 mod 重新打包时把目录挪进 shared」的写法，
          // `PsychShader.resolve` 也认（它走 `PsychMods.readText('shaders/…')`）。
          collect(modName, Path.join([modRoot, 'shaders']), 'shaders', GROUP_SHADER, SHADER_EXTENSIONS, seen, result);
          collect(modName, Path.join([modRoot, 'shared', 'shaders']), 'shared/shaders', GROUP_SHADER, SHADER_EXTENSIONS, seen, result);
        }
      }
    }

    // MicroMod 的 `lua/` 没有「本曲」概念，但它的脚本确实在这首歌里跑。不收进来会出现
    // 「编辑器里一个脚本都没有，游戏里却在执行」的错觉。
    for (entry in PsychLuaScriptIndex.list())
    {
      if (entry.group != 'Lua') continue;

      push(seen, result, {
        modFolder: entry.modFolder,
        group: GROUP_MICRO,
        relative: entry.relative,
        path: entry.path,
        name: entry.name,
        kind: KIND_LUA
      });
    }

    // MicroMod 的 Haxe 目录没有索引（`HScriptScriptManager` 是直接扫目录的），这里照它的规则扫。
    for (root in MicroModHandler.enabledRootDirs())
    {
      for (folder in MicroModHandler.folderNames('hxcName', 'hxc'))
      {
        collect(Path.withoutDirectory(root), Path.join([root, folder]), folder, GROUP_MICRO, HSCRIPT_EXTENSIONS, seen, result);
      }

      for (folder in MicroModHandler.folderNames('shaderName', 'shaders'))
      {
        collect(Path.withoutDirectory(root), Path.join([root, folder]), folder, GROUP_SHADER, SHADER_EXTENSIONS, seen, result);
      }
    }

    // 其它启用 mod 的 `shaders/`：`PsychShader` 是按名字在所有搜索目录里找的，
    // 所以一首歌完全可以调用另一个 mod 的着色器。
    for (root in PsychMods.searchDirs(true))
    {
      if (modFolder != null && root.toLowerCase().endsWith('/' + modFolder.toLowerCase())) continue;

      collect(Path.withoutDirectory(root), Path.join([root, 'shaders']), 'shaders', GROUP_SHADER, SHADER_EXTENSIONS, seen, result);
      collect(Path.withoutDirectory(root), Path.join([root, 'shared', 'shaders']), 'shared/shaders', GROUP_SHADER, SHADER_EXTENSIONS, seen,
        result);
    }

    return result;
  }

  /**
   * 所有启用模组里**可执行**的文件（Lua / HScript / Shader），给「脚本选择」界面当候选。
   *
   * 和 {@link list} 的区别：`list` 回答「这首歌**本来**会碰到什么」，只扫本曲 mod；
   * 这里回答「还有哪些脚本能被借过来用」，扫全部启用的模组。混用就靠它 ——
   * 玩家可以把 A 模组的 `scripts/` 脚本挂到 B 模组的歌上。
   *
   * 谱面 JSON 不在里面：它不是「运行」的东西，加进来只会让列表变成文件管理器。
   *
   * @param songId 当前歌曲 id（用来把 `songs/<id>/scripts` 这类按曲分目录的也算进「本曲」分组）。
   * @param songMod 当前歌曲所属模组目录名，决定分组顺序（本曲 mod 排最前）。
   */
  public static function listAll(songId:String, songMod:Null<String>):Array<SongScriptEntry>
  {
    var result:Array<SongScriptEntry> = [];
    var seen:Map<String, Bool> = new Map<String, Bool>();

    final current:String = songMod == null ? '' : songMod.toLowerCase();

    // `searchDirs(true)` = 当前 mod + 共享 mods 根 + 所有启用 mod + MicroMod 根。
    // 它返回的是**缓存数组**，只能读不能改。
    final dirs:Array<String> = PsychMods.searchDirs(true);

    for (root in dirs)
    {
      final modName:String = modNameOf(root);
      final isSongMod:Bool = current.length > 0 && modName.toLowerCase() == current;
      final group:String = isSongMod ? GROUP_SONG : '$GROUP_OTHER · ${modName.length == 0 ? '共享 mods 根' : modName}';

      // `scripts/` 归到「全局脚本」组：这些文件每首歌都会跑（见 `PsychMods.globalScriptDirs()`），
      // 和「借用别家的本曲脚本」不是一回事，混在一起会让人以为只在当前这首歌里生效。
      final scriptsGroup:String = isGlobalScriptRoot(root) ? GROUP_MOD : group;

      // 通用目录：脚本、全局脚本、事件、着色器，以及 V-Slice 的 shared 布局。
      collect(modName, Path.join([root, 'scripts']), 'scripts', scriptsGroup, ALL_SCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'data', 'global']), 'data/global', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'data', 'events']), 'data/events', group, HSCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'custom_events']), 'custom_events', group, ['lua'], seen, result);
      collect(modName, Path.join([root, 'custom_notetypes']), 'custom_notetypes', group, ['lua'], seen, result);
      // 舞台 / 角色脚本：运行时按**名字**加载（`stages/<stageId>.lua`、`characters/<id>.lua`），
      // 不属于「本曲目录」，但同样是「这首歌会碰到的东西」。不收进来就会出现
      // 「日志里明明 LOADED 了 stages/xxx.lua，界面里找不到」。
      collect(modName, Path.join([root, 'stages']), 'stages', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'characters']), 'characters', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      // Codename 风格的舞台 / 音符类型脚本写在 `data/` 下（`HScriptScriptManager` 的
      // `loadByName('data/stages'|'data/notes', id)`），不扫就是「日志里有、列表里没有」。
      collect(modName, Path.join([root, 'data', 'stages']), 'data/stages', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'data', 'notes']), 'data/notes', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'shaders']), 'shaders', group, SHADER_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'shared', 'scripts']), 'shared/scripts', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      collect(modName, Path.join([root, 'shared', 'shaders']), 'shared/shaders', group, SHADER_EXTENSIONS, seen, result);

      // 本曲目录：Psych 的 `data/<song>/` 与 V-Slice 的 `songs/<song>/scripts`。
      // 别的模组里同名的曲目目录也照扫 —— 那正是「借另一个版本的同一首歌的脚本」的用法。
      for (folder in PsychLuaManager.songFolders(songId))
      {
        collect(modName, Path.join([root, 'data', folder]), 'data/$folder', group, ALL_SONG_EXTENSIONS, seen, result);
        collect(modName, Path.join([root, 'songs', folder, 'scripts']), 'songs/$folder/scripts', group, ALL_SCRIPT_EXTENSIONS, seen, result);
      }

      // MicroMod 的目录名可以被 `project.json` 改名，不能只试默认名。
      for (folder in MicroModHandler.folderNames('luaName', 'lua'))
        collect(modName, Path.join([root, folder]), folder, group, ALL_SCRIPT_EXTENSIONS, seen, result);

      for (folder in MicroModHandler.folderNames('hxcName', 'hxc'))
        collect(modName, Path.join([root, folder]), folder, group, ALL_SCRIPT_EXTENSIONS, seen, result);
    }

    // 谱面 JSON 从候选里剔掉（`ALL_SONG_EXTENSIONS` 带 json，扫描本曲目录时会顺手收进来）。
    var filtered:Array<SongScriptEntry> = [];
    for (entry in result)
    {
      if (entry.kind == KIND_CHART) continue;
      filtered.push(entry);
    }

    return filtered;
  }

  /**
   * 这首歌的谱面目录（`<mod>/data/<song>`）绝对路径；一个都不存在时返回 `null`。
   *
   * 新建脚本就写在这里 —— 只有这个目录里的脚本是"只对本曲生效"的。
   */
  public static function songFolder(modFolder:Null<String>, songId:String):Null<String>
  {
    if (modFolder == null || modFolder.length == 0) return null;

    final root:Null<String> = PsychModHandler.modsRoot();
    if (root == null) return null;

    final modRoot:String = Path.join([root, modFolder]);

    for (folder in PsychLuaManager.songFolders(songId))
    {
      final dir:String = Path.join([modRoot, 'data', folder]);
      if (isDirectory(dir)) return dir;
    }

    return null;
  }

  /**
   * 给「新建脚本」挑一个还没被占用的文件名。
   *
   * 不弹输入框（文本区是 flixel 对象，盖在 HaxeUI 之上，弹窗会被它挡掉），直接建一个
   * 名字无歧义的空脚本，玩家打开就能写。返回 `null` 表示本曲没有可写的目录。
   *
   * @param kind {@link KIND_LUA} 建 `song.lua`，{@link KIND_HSCRIPT} 建 `song.hxs`。
   */
  public static function newScriptPath(modFolder:Null<String>, songId:String, ?kind:Null<String>):Null<String>
  {
    final dir:Null<String> = songFolder(modFolder, songId);
    if (dir == null) return null;

    final extension:String = kind == KIND_HSCRIPT ? '.hxs' : '.lua';

    for (i in 0...200)
    {
      final name:String = i == 0 ? 'song$extension' : 'song${i + 1}$extension';
      final path:String = Path.join([dir, name]);
      if (!isFile(path)) return path;
    }

    return null;
  }

  // ---- 内部 ----

  static final ALL_SONG_EXTENSIONS:Array<String> = ['lua', 'json'].concat(HSCRIPT_EXTENSIONS);
  static final ALL_SCRIPT_EXTENSIONS:Array<String> = ['lua'].concat(HSCRIPT_EXTENSIONS);
  static final SHADER_EXTENSIONS:Array<String> = ['frag', 'vert'];

  static function collect(modFolder:String, dir:String, relativeBase:String, group:String, extensions:Array<String>, seen:Map<String, Bool>,
      out:Array<SongScriptEntry>):Void
  {
    if (!isDirectory(dir)) return;

    var names:Array<String>;
    try
    {
      names = FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic)
    {
      // 权限问题、目录在扫描途中被删掉：跳过这一层，不要连累整张列表。
      return;
    }

    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (name in names)
    {
      if (name.length == 0 || name.charAt(0) == '.') continue;

      final full:String = Path.join([dir, name]);
      final relative:String = '$relativeBase/$name';

      if (isDirectory(full))
      {
        collect(modFolder, full, relative, group, extensions, seen, out);
        continue;
      }

      final extension:String = Path.extension(name).toLowerCase();
      if (extensions.indexOf(extension) < 0) continue;
      // 备份文件（`song.lua.bak`）不算脚本，留着会让人以为有两份。
      if (name.toLowerCase().endsWith('.bak')) continue;

      push(seen, out, {
        modFolder: modFolder,
        group: group,
        relative: relative,
        path: full,
        name: name,
        kind: kindOf(extension)
      });
    }
  }

  /** 扩展名 → {@link KIND_LUA} / {@link KIND_HSCRIPT} / {@link KIND_SHADER} / {@link KIND_CHART}。 */
  static function kindOf(extension:String):String
  {
    if (extension == 'lua') return KIND_LUA;
    if (extension == 'json') return KIND_CHART;
    if (extension == 'frag' || extension == 'vert') return KIND_SHADER;
    return KIND_HSCRIPT;
  }

  static function push(seen:Map<String, Bool>, out:Array<SongScriptEntry>, entry:SongScriptEntry):Void
  {
    final key:String = entry.path.toLowerCase();
    if (seen.exists(key)) return;
    seen.set(key, true);
    out.push(entry);
  }

  /**
   * 这个相对路径是不是「运行时**按名字**加载」的那一类。
   *
   * `stages/<stageId>.lua`、`characters/<id>.lua`、`custom_events/<事件名>.lua` 这些不是
   * 「本曲目录」里的东西，但引擎会在进歌时按名字去拿 —— 属于「开就是默认、关就是本曲不加载」，
   * 和「从别的模组借一个脚本过来额外跑」是两种语义。界面据此决定点击走静音还是走追加。
   */
  public static function isNameLoaded(relative:Null<String>):Bool
  {
    if (relative == null || relative.length == 0) return false;

    final path:String = relative.replace('\\', '/').toLowerCase();
    for (prefix in ['scripts/', 'shared/scripts/', 'stages/', 'characters/', 'custom_events/', 'custom_notetypes/', 'data/global/',
      'data/events/', 'data/stages/', 'data/notes/', 'songs/', 'lua/', 'hxc/'])
    {
      if (path.startsWith(prefix)) return true;
    }
    return false;
  }

  /**
   * 一个搜索根对应的「模组目录名」。
   *
   * `mods/` 共享根本身不是模组：它下面的 `scripts/`、`data/` 直接属于共享层。
   * 这里返回空串，`SongScriptPlan.keyFor('', 'scripts/x.lua')` 才会和运行时
   * `keyOfPath('…/mods/scripts/x.lua')` 算出来的键对得上 —— 否则界面写的是
   * `mods|scripts/x.lua`、运行时查的是 `scripts|x.lua`，静音永远不生效。
   */
  static function modNameOf(root:String):String
  {
    if (root == null || root.length == 0) return '';

    final modsRoot:Null<String> = PsychMods.modsRoot();
    if (modsRoot == null) return Path.withoutDirectory(root);

    if (normalisePath(root) == normalisePath(modsRoot)) return '';
    return Path.withoutDirectory(root);
  }

  /// 去掉结尾斜杠并统一小写，只用来比较两个目录是不是同一个。
  static function normalisePath(path:String):String
  {
    var out:String = path.replace('\\', '/').toLowerCase();
    while (out.length > 0 && out.charAt(out.length - 1) == '/')
      out = out.substr(0, out.length - 1);
    return out;
  }

  /**
   * 这个目录是不是 `loadGlobalScripts()` 会扫的那个根
   * （`runsGlobally` 模组、`mods/` 共享根、本曲模组）。
   */
  static function isGlobalScriptRoot(root:String):Bool
  {
    if (root == null || root.length == 0) return false;

    final target:String = normalisePath(root);
    for (dir in PsychMods.globalScriptDirs())
    {
      if (normalisePath(dir) == target) return true;
    }
    return false;
  }

  static function isDirectory(path:String):Bool
  {
    if (path == null || path.length == 0) return false;
    try
    {
      return FileSystem.exists(path) && FileSystem.isDirectory(path);
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  static function isFile(path:String):Bool
  {
    if (path == null || path.length == 0) return false;
    try
    {
      return FileSystem.exists(path) && !FileSystem.isDirectory(path);
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }
}

/**
 * 编辑器列表里的一行。
 *
 * 不复用 `PsychLuaScriptEntry`：那个 typedef 的 `modFolder` 是非空 `String`，而且没有 `kind`，
 * 是全局 Lua 编辑器的数据形状。这里要额外区分 Lua / HScript / Shader / JSON。
 */
typedef SongScriptEntry =
{
  /// 所属模组目录名（用于状态行显示）。
  var modFolder:String;
  /// 分组标题，见 `SongLuaScope.GROUP_*`。
  var group:String;
  /// 相对 mod 根的路径，用于显示与备份命名。
  var relative:String;
  /// 绝对路径，读写都走它。
  var path:String;
  /// 文件名。
  var name:String;
  /// 种类，见 `SongLuaScope.KIND_*`。
  var kind:String;
}
#end
