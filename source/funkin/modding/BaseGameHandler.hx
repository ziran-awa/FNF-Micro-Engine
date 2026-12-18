package funkin.modding;

import funkin.modding.ModFormat;
import funkin.modding.ModRegistry;
import funkin.modding.PsychJson;
import funkin.ui.notifications.NotificationCenter;
import funkin.ui.notifications.NotificationKind;

#if sys
import sys.FileSystem;
#end

/**
 * 本引擎自有的**基础内容包**（BaseGame）。
 *
 * 它和 `AssetsModHandler` 是同一层的东西（都是本引擎定义、靠 `basegame.json` / `assetsmod.json`
 * 识别、独立于 Psych / V-Slice / Codename），但职责相反：
 *
 * - **AssetsMod**：可选的角色扩展，缺了只是对应周少几个角色。
 * - **BaseGame**：整个游戏的**内容层** —— 所有周、所有曲目（谱面 + 音频）、角色、舞台、贴图、
 *   过场视频，收在**一个**包里。缺了它游戏照样启动、照样进主菜单 / 设置 / 模组菜单，
 *   只是 Freeplay 是空的，并且启动时给一条提示。
 *
 * ## 为什么是「一个包」而不是一堆
 *
 * 内容之间耦合得很实在：谱面引用角色、角色引用舞台、周引用曲目、曲目引用音频与视频。
 * 拆成多个包就要维护一套依赖图，而玩家一旦只装一半，报错位置会离原因很远。整包一起装、
 * 一起卸，「要么完整要么没有」，代价是下载体积，换来的是一句能看懂的缺失提示。
 *
 * ## 目录约定
 *
 * **包内相对路径 = 资源 id 去掉 `assets/` 前缀**：
 *
 * ```
 * mods/basegame/
 *   basegame.json          ← 判据（format: "basegame"）
 *   _polymod_meta.json     ← 引擎生成，Polymod 的加载门槛
 *   data/songs/**          → assets/data/songs/**    （谱面 / 周 / 角色 / 舞台数据）
 *   data/levels/*.json     → assets/data/levels/*.json
 *   data/characters/**     → assets/data/characters/**
 *   shared/images/**       → assets/shared/images/** （角色与舞台图集）
 *   songs/<id>/Inst.ogg    → 音频（走磁盘扫描，见 `PsychModHandler.findSongAudioPath`）
 *   videos/*.mp4           → 过场视频（`Paths.videos` 有包内兜底）
 *   week7/**               → `week7:` 这种整周独立库的兜底（`Paths.getLibraryPath`）
 * ```
 *
 * 这样 Polymod 把文件合并进资源池之后，谱面与角色 JSON 里的 `assetPath` 一个字都不用改。
 *
 * ## 必备资源永远内置
 *
 * UI / 字体 / 原版图标（`vanillaicons`）/ 音符皮肤 / 主菜单骨架 / HaxeUI 皮肤 / 引擎 shader
 * 都不许进包 —— 见 {@link validate} 的白名单，以及 `docs/BASE_GAME_PACK.md`。
 *
 * @see ModFormat.BaseGame
 * @see ModRegistry.readBaseGame
 */
class BaseGameHandler
{
  /** 内容包的清单文件名。故意与 `pack.json` / `_polymod_meta.json` / `assetsmod.json` 都不同。 */
  public static inline final MANIFEST_FILE:String = 'basegame.json';

  /** 清单里 `format` 字段的合法值。 */
  public static inline final FORMAT_ID:String = 'basegame';

  /** 推荐目录名。判据是文件而不是目录名，但工具与文档都用这个。 */
  public static inline final DEFAULT_DIR:String = 'basegame';

  static var packCache:Null<BaseGamePack> = null;
  static var packResolved:Bool = false;

  /**
   * 清空缓存。唯一入口是 `ModRegistry.refresh()`，与 `AssetsModHandler.clearCache()` 同一时机。
   */
  public static function clearCache():Void
  {
    packCache = null;
    packResolved = false;
  }

  /* ===================== 包本体 ===================== */

  /**
   * 当前生效的内容包，或 `null`。
   *
   * 「生效」= 已安装且没在模组菜单里被关掉。装了多个时取第一个启用的（内容包只应该有一个，
   * 多出来的会在 `ModsMenu` 里照常显示，但不会参与内容加载）。
   */
  public static function pack():Null<BaseGamePack>
  {
    if (packResolved) return packCache;
    packResolved = true;

    var candidates:Array<String> = ModRegistry.dirsOfFormat(ModFormat.BaseGame);
    if (candidates.length == 0)
    {
      packCache = null;
      return null;
    }

    var chosen:String = candidates[0];
    var enabled:Bool = false;
    for (dir in candidates)
    {
      if (ModRegistry.isEnabled(dir))
      {
        chosen = dir;
        enabled = true;
        break;
      }
    }

    if (candidates.length > 1)
    {
      trace(' WARNING '.warning() + '[BaseGame] 装了 ${candidates.length} 个内容包（${candidates.join(', ')}），只会用 "$chosen"。');
    }

    packCache = describe(chosen, enabled);
    return packCache;
  }

  /** 是否装了内容包（不管开没开）。 */
  public static function isInstalled():Bool
  {
    return pack() != null;
  }

  /** 内容包是否生效（装了、且没被关掉）。 */
  public static function isActive():Bool
  {
    var current:Null<BaseGamePack> = pack();
    return current != null && current.enabled;
  }

  /** 内容包根目录的绝对路径（`mods/basegame`），没装时为 `null`。 */
  public static function root():Null<String>
  {
    var current:Null<BaseGamePack> = pack();
    return current == null ? null : current.path;
  }

  /** 内容包里是否真的有歌可玩。空包（只有清单）不算「有内容」。 */
  public static function hasSongs():Bool
  {
    return isActive() && countEntries('data/songs', '-metadata.json') > 0;
  }

  /**
   * 内容包里某一类数据的数量：`songs` / `levels` / `characters` / `videos` / `stages`。
   *
   * 用于模组菜单显示「这个包装了什么」，以及 `verify` 时的人工核对。
   */
  public static function counts():Map<String, Int>
  {
    var result:Map<String, Int> = [];
    result.set('songs', countEntries('data/songs', '-metadata.json'));
    result.set('levels', countEntries('data/levels', '.json'));
    result.set('characters', countEntries('data/characters', '.json'));
    result.set('stages', countEntries('data/stages', '.json'));
    result.set('videos', countFiles('videos', '.mp4') + countFiles('videos', '.webm'));
    return result;
  }

  /* ===================== 枚举 ===================== */

  /**
   * 内容包里 `data/` 下的文件，按 `DataAssets.listDataFilesInPath()` 的口径返回**资源 id**。
   *
   * `openfl.utils.Assets.list(TEXT)` 只能看到编进可执行文件的资源，包里的文件不在它的
   * 索引里 —— 所以 `DataAssets` 必须额外问这里一次，否则「周 / 曲目 / 角色 / 舞台」全都
   * 枚举不到，表现就是「装了内容包但 Freeplay 还是空的」。
   *
   * @param relative 相对 `data/` 的目录，带结尾斜杠，例如 `songs/`。
   * @param suffix   只保留这个结尾的文件（`-metadata.json`、`.json`）。
   * @return 形如 `assets/data/songs/bopeebo/bopeebo-metadata.json` 的 id 列表（未去后缀）。
   */
  public static function listDataIds(relative:String, suffix:String = '.json'):Array<String>
  {
    var result:Array<String> = [];
    var base:Null<String> = root();
    if (base == null || !isActive()) return result;

    #if sys
    var dir:String = haxe.io.Path.join([base, 'data', relative]);
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return result;

    for (path in walk(dir))
    {
      var normalized:String = StringTools.replace(path, '\\', '/');
      if (!normalized.endsWith(suffix)) continue;
      var at:Int = normalized.indexOf('/data/');
      if (at < 0) continue;
      result.push('assets' + normalized.substring(at));
    }
    #end

    return result;
  }

  /** 包里某个目录下、某个后缀的文件数（递归）。 */
  public static function countFiles(relative:String, suffix:String):Int
  {
    return countEntries(relative, suffix);
  }

  /* ===================== 诊断 ===================== */

  /**
   * 「为什么没有歌」的那句人话，给 Freeplay 的空状态与日志用。
   */
  public static function explainMissing():String
  {
    var current:Null<BaseGamePack> = pack();
    if (current == null)
    {
      return '没有安装基础内容包（mods/$DEFAULT_DIR/），所有周与曲目都不可用。安装后重启游戏即可。';
    }
    if (!current.enabled)
    {
      return '基础内容包 "${current.name}" 被关掉了，请在「模组」里启用 ${current.dirName}。';
    }
    return '基础内容包 "${current.name}" 装在 ${current.dirName}，但里面没有找到曲目数据（data/songs/*/*-metadata.json）。';
  }

  /**
   * 启动时检查一次内容包状态。
   *
   * 只在**真的没有歌**时提示，且只发一条 toast —— 正常安装了内容包一句提示都没有。
   * 调用点在 `FunkinPreloader` 的「解析角色与模块…」之后（那时 `ModRegistry` 已经扫完）。
   */
  public static function reportMissing():Void
  {
    if (hasSongs()) return;

    // 还没迁移完的构建里歌仍在 `assets/` 里，这时不该报「缺包」。
    if (builtinSongCount() > 0) return;

    trace(' WARNING '.warning() + '[BaseGame] ' + explainMissing());

    // 只装了第三方模组时，提示要换个说法：不是「没得玩」，而是「原版内容没了」。
    if (hasModdedSongs())
    {
      NotificationCenter.show('未安装基础内容包', explainMissing() + '\n\n已安装模组自带的曲目仍可在「自由模式」里玩。',
        NotificationKind.INFO, 10.0);
      return;
    }

    NotificationCenter.show('没有可玩的曲目', explainMissing(), NotificationKind.WARNING, 10.0);
  }

  /**
   * 除了内容包自带的内容，还有没有「别的来源」的歌可玩。
   *
   * 判据是 `SongRegistry` 的非法定条目（Psych / V-Slice / Codename 模组注册进来的曲目）。
   * 这些歌不依赖内容包 —— 谱面、音频、角色、舞台都由模组自己提供，所以内容包没装时
   * 它们仍然应该能玩。
   */
  public static function hasModdedSongs():Bool
  {
    try
    {
      return funkin.data.song.SongRegistry.instance.listModdedEntryIds().length > 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  /**
   * 现在到底有没有「能玩的歌」—— 内容包、内置资源、模组，三者任一即可。
   *
   * `Freeplay` 的入口守卫用它，而 `StoryMenu` 的守卫要更严（周目数据只存在于内容包里，
   * 见 `MainMenuState`）。
   */
  public static function hasAnyPlayableContent():Bool
  {
    if (hasSongs()) return true;
    // 还没迁移完的构建里歌仍在 `assets/` 里。
    if (builtinSongCount() > 0) return true;
    return hasModdedSongs();
  }

  /**
   * 检查一个内容包有没有装「引擎侧」的东西。
   *
   * 内容包可以很大，但**不能**包含：字体、UI 图集、原版图标、音符皮肤、shader、HaxeUI 皮肤。
   * 那些东西一旦跟着包走，「卸载内容包 = 游戏打不开」就成了合法状态，而我们的约定正好相反。
   *
   * @return 违规的相对路径列表，空数组表示没问题。
   */
  public static function validate(dirName:String):Array<String>
  {
    var result:Array<String> = [];
    #if sys
    var rootDir:Null<String> = ModRegistry.modsRoot();
    if (rootDir == null) return result;

    var modDir:String = haxe.io.Path.join([rootDir, dirName]);
    if (!FileSystem.exists(modDir) || !FileSystem.isDirectory(modDir)) return result;

    var allowed:Array<String> = [
      MANIFEST_FILE,
      '_polymod_meta.json',
      '_polymod_icon.png',
      'README.md',
      'data',
      'shared',
      'songs',
      'videos',
      'music',
      'sounds',
      'images',
    ];

    for (name in FileSystem.readDirectory(modDir))
    {
      if (allowed.contains(name)) continue;
      // `week1` / `weekend1` / `sserafim` 这类整周独立库的兜底目录。
      if (isWeekLibraryDir(name)) continue;
      result.push(name);
    }

    // `data/` 下不许出现 `ui`（HaxeUI 与编辑器界面属于引擎侧）。
    for (name in children(modDir, 'data'))
    {
      if (name == 'ui') result.push('data/ui');
    }

    // 引擎侧的目录一旦出现就是明确的违规，单独点名，方便做包的人看懂。
    for (name in ['fonts', 'shaders', 'scripts', 'vanillaicons', 'menuExtendHide', 'exclude', 'art'])
    {
      if (FileSystem.exists(haxe.io.Path.join([modDir, name]))) result.push('$name/（引擎侧资源，不许进内容包）');
    }
    #end

    return result;
  }

  /**
   * 对每一个已安装的内容包跑一遍 {@link validate}，只写日志。
   *
   * 不拦加载：内容包混进 UI/字体是「做包的人要修」，不是「玩家不能玩」，拦下来只会让排查变难。
   */
  public static function validateInstalled():Void
  {
    for (dir in ModRegistry.dirsOfFormat(ModFormat.BaseGame))
    {
      var problems:Array<String> = validate(dir);
      if (problems.length == 0) continue;

      trace(' WARNING '.warning() + '[BaseGame] $dir 里混进了引擎侧资源，卸载内容包后游戏可能缺少 UI / 字体 / 图标：');
      for (item in problems)
      {
        trace('   - $item');
      }
    }
  }

  /* ===================== 内部 ===================== */

  static function describe(dirName:String, enabled:Bool):BaseGamePack
  {
    var manifest:Null<Dynamic> = readManifest(dirName);
    // 计数直接在这里算好：`pack()` 只会真的解析一次（结果缓存），所以这点磁盘扫描是
    // 一次性的，而模组菜单 / Freeplay 空状态都等着这几个数字。
    var base:Null<String> = modDirectory(dirName);
    return {
      dirName: dirName,
      id: mergedString(manifest, 'id', dirName),
      name: mergedString(manifest, 'name', dirName),
      author: mergedString(manifest, 'author', ''),
      version: mergedString(manifest, 'version', ''),
      contentVersion: mergedString(manifest, 'contentVersion', ''),
      path: base,
      enabled: enabled,
      songs: base == null ? 0 : countIn(base, 'data/songs', '-metadata.json'),
      levels: base == null ? 0 : countIn(base, 'data/levels', '.json'),
      characters: base == null ? 0 : countIn(base, 'data/characters', '.json')
    };
  }

  static function modDirectory(dirName:String):Null<String>
  {
    #if sys
    var rootDir:Null<String> = ModRegistry.modsRoot();
    if (rootDir == null) return null;
    var dir:String = haxe.io.Path.join([rootDir, dirName]);
    return FileSystem.exists(dir) ? dir : null;
    #else
    return null;
    #end
  }

  static function readManifest(dirName:String):Null<Dynamic>
  {
    var path:Null<String> = ModRegistry.fileIn(dirName, MANIFEST_FILE);
    if (path == null) return null;
    try
    {
      var raw:String = sys.io.File.getContent(path);
      var parsed:Null<Dynamic> = PsychJson.parse(raw);
      if (parsed == null) return null;
      var format:String = mergedString(parsed, 'format', '');
      if (format.length > 0 && format.toLowerCase() != FORMAT_ID) return null;
      return parsed;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[BaseGame] 无法解析 ${dirName}/${MANIFEST_FILE}：$e');
      return null;
    }
  }

  static function countEntries(relative:String, suffix:String):Int
  {
    var base:Null<String> = root();
    if (base == null) return 0;
    return countIn(base, relative, suffix);
  }

  static function countIn(base:String, relative:String, suffix:String):Int
  {
    #if sys
    var dir:String = haxe.io.Path.join([base, relative]);
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return 0;

    var count:Int = 0;
    for (path in walk(dir))
    {
      if (StringTools.replace(path, '\\', '/').endsWith(suffix)) count++;
    }
    return count;
    #else
    return 0;
    #end
  }

  static function builtinSongCount():Int
  {
    var count:Int = 0;
    for (path in openfl.utils.Assets.list(openfl.utils.AssetType.TEXT))
    {
      if (path.startsWith('assets/data/songs/') && path.endsWith('-metadata.json')) count++;
    }
    return count;
  }

  #if sys
  static function walk(dir:String):Array<String>
  {
    var result:Array<String> = [];
    var stack:Array<String> = [dir];
    while (stack.length > 0)
    {
      var current:String = stack.pop();
      var names:Array<String> = [];
      try
      {
        names = FileSystem.readDirectory(current);
      }
      catch (e:Dynamic)
      {
        continue;
      }
      for (name in names)
      {
        var path:String = haxe.io.Path.join([current, name]);
        if (FileSystem.isDirectory(path))
        {
          stack.push(path);
        }
        else
        {
          result.push(path);
        }
      }
    }
    return result;
  }

  static function children(dir:String, relative:String):Array<String>
  {
    var target:String = haxe.io.Path.join([dir, relative]);
    if (!FileSystem.exists(target) || !FileSystem.isDirectory(target)) return [];
    try
    {
      return FileSystem.readDirectory(target);
    }
    catch (e:Dynamic)
    {
      return [];
    }
  }
  #end

  static function isWeekLibraryDir(name:String):Bool
  {
    if (name == null || name.length == 0) return false;
    if (name == 'tutorial' || name == 'weekend1' || name == 'sserafim') return true;
    if (!name.startsWith('week')) return false;
    var rest:String = name.substr(4);
    if (rest.length == 0) return false;
    for (i in 0...rest.length)
    {
      var code:Int = rest.charCodeAt(i);
      if (code < 48 || code > 57) return false;
    }
    return true;
  }

  static function mergedString(raw:Null<Dynamic>, field:String, fallback:String):String
  {
    if (raw == null) return fallback;
    var value:Null<Dynamic> = Reflect.field(raw, field);
    if (value == null) return fallback;
    var text:String = Std.string(value);
    return text.length == 0 ? fallback : text;
  }
}

/**
 * `mods/` 里那份内容包。
 *
 * `path` 是绝对路径，`songs` / `levels` / `characters` 是**打开时懒算**的计数
 * （{@link BaseGameHandler.counts} 才真的去扫盘，这里只留字段给 UI 显示）。
 */
typedef BaseGamePack = {
  var dirName:String;
  var id:String;
  var name:String;
  var author:String;
  var version:String;
  var contentVersion:String;
  var path:Null<String>;
  var enabled:Bool;
  var songs:Int;
  var levels:Int;
  var characters:Int;
}
