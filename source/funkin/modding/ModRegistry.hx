package funkin.modding;

import haxe.Json;
import haxe.io.Path;
import funkin.modding.PolymodHandler;
import funkin.save.Save;
import funkin.util.FileUtil;

/**
 * The single place where the contents of the `mods/` folder are read.
 *
 * Two mod systems share that folder and they must not read each other's mods:
 *
 * | | V-Slice | Psych Engine |
 * |---|---|---|
 * | metadata | `_polymod_meta.json` | `pack.json` |
 * | loader | Polymod | `PsychModHandler` / `PsychMods` |
 * | levels | `data/levels/*.json` | `weeks/*.json` |
 * | charts | `data/songs/<id>/<id>-chart.json` | `data/<song>/<song>-<difficulty>.json` |
 * | assets | `shared/images/...` | `images/...` (no `shared/` segment) |
 *
 * Before this class, every consumer scanned the folder itself: `PolymodHandler` through
 * `Polymod.scan()`, `PsychModHandler.scan()` through the raw filesystem, and the mods menu merged
 * both results afterwards. That meant three different opinions on which folders exist, three
 * copies of the enable/disable rules, and a Psych mod could be labelled a V-Slice mod depending on
 * which scan ran first (a Psych mod is given a generated `_polymod_meta.json` so Polymod loads its
 * assets at all).
 *
 * Now the folder is read once, each folder is classified by its *own* metadata file, and the two
 * systems ask for their own slice:
 *
 * - {@link psychDirs} for the Psych handler and `PsychMods` - only `pack.json` folders;
 * - {@link loadableDirs} for Polymod (V-Slice mods, plus Psych mods whose metadata was generated);
 * - {@link isEnabled} for the one and only enable/disable decision, mirrored from the save file.
 *
 * The enable/disable *record* is kept in both places: the save file, which the mods menu writes,
 * and `mods/modsList.txt`, which is Psych Engine's own format ({@link syncFromModsList},
 * {@link writeModsList}). The file is what makes a mods folder interchangeable between the two
 * engines in both directions, and what lets a mod dropped in after the last launch count as
 * "newly installed, enabled by default" instead of silently staying off.
 *
 * @see PsychModHandler
 * @see source-p/backend/Mods.hx
 */
class ModRegistry
{
  /**
   * Name of the metadata file which marks a mod as a Psych Engine mod.
   */
  public static final PSYCH_METADATA:String = 'pack.json';

  /**
   * Name of the metadata file Polymod requires before it will load a mod at all.
   */
  public static final VSLICE_METADATA:String = '_polymod_meta.json';

  /**
   * 本引擎自有资源扩展包（AssetsMod）的清单文件名。
   *
   * 与 `pack.json` / `_polymod_meta.json` 都不同，所以「有它就是资源包」是一条无歧义的判据，
   * 反过来也保证了资源包不会被误认成 Psych / V-Slice / Codename。
   *
   * @see AssetsModHandler
   */
  public static final ASSETS_MOD_METADATA:String = 'assetsmod.json';

  /**
   * 本引擎自有**基础内容包**（BaseGame）的清单文件名。
   *
   * 和 `assetsmod.json` 一样是与三种第三方格式都不冲突的独立判据。整包只能有一个：
   * 它装的是整个游戏的内容层（周 / 曲目 / 角色 / 舞台 / 贴图 / 视频），不是「多装几个更好」。
   *
   * @see BaseGameHandler
   */
  public static final BASE_GAME_METADATA:String = 'basegame.json';

  /**
   * Field written into a generated `_polymod_meta.json` so it can be recognised later.
   *
   * A Psych mod ships no V-Slice metadata, so the engine writes one to make Polymod load the
   * mod's assets. Marking it keeps that file from ever being mistaken for the mod author's own
   * metadata (which would relabel a Psych mod as V-Slice if `pack.json` were removed).
   */
  public static final GENERATED_MARK:String = 'funkin_generated';

  /**
   * Field of the generated metadata file which records the format it was generated for.
   *
   * Written by {@link ensureVSliceMetadataFor} and read back by {@link readMod}, so the second
   * launch does not have to re-derive a Psych or Codename mod's format from its folder contents.
   */
  public static final GENERATED_FORMAT_FIELD:String = 'funkin_generated_for';

  /**
   * API version written into a generated metadata file.
   *
   * Must satisfy `PolymodHandler.API_VERSION_RULE` (`>=0.8.0 <0.9.0`), otherwise Polymod rejects
   * the mod instead of loading it.
   */
  static final API_VERSION_FALLBACK:String = '0.8.0';

  /**
   * Every installed mod, sorted by directory name. `null` until the first scan.
   */
  static var _entries:Null<Array<ModInfo>> = null;

  static var _byDir:Null<Map<String, ModInfo>> = null;

  /** Cached raw folder listing, so repeated lookups do not hit the disk. */
  static var _installed:Null<Array<String>> = null;

  /**
   * Cached absolute path of the `mods/` folder.
   *
   * `modsRoot()` is the single most-called function in this file's neighbourhood: every path
   * helper in `PsychModHandler`, `CodenameModHandler`, `PsychMods` and `ModContent` starts by
   * asking for it, and each call used to redo `PolymodHandler.getModFolder()` +
   * `FileUtil.gameDirectory` + a `Path.join` string build. During a single song that is hundreds of
   * redundant string operations, and on Android `FileUtil.gameDirectory` walks the lime filesystem
   * description as well.
   *
   * The trade-off is staleness: the mods folder does not move while the game runs, and
   * {@link refresh} clears this along with everything else.
   */
  static var _root:Null<String> = null;

  /** Whether {@link _root} holds an answer (which may legitimately be `null`). */
  static var _rootResolved:Bool = false;

  /** Lazily read menu artwork, keyed by directory name. See {@link iconBytesOf}. */
  static var _iconCache:Map<String, Null<haxe.io.Bytes>> = [];

  /**
   * The save's enabled-mod list as a set, plus the array it was built from.
   *
   * {@link isEnabled} is called once per installed mod by `ModContent`, `PsychMods` and every
   * folder listing, and it used to do `Array.contains` on the save's list — linear, so a player
   * with 200 enabled mods paid 200 string comparisons per question, tens of thousands per launch.
   * The array reference is kept so the set is rebuilt the moment the save is replaced
   * (`setEnabledModDirs` stores a copy, so the reference changes).
   */
  static var _enabledIndex:Null<Map<String, Bool>> = null;

  static var _enabledSource:Null<Array<String>> = null;

  /**
   * Mods whose `_polymod_meta.json` this run has already confirmed (or written).
   *
   * `ensureVSliceMetadataFor()` is called for every Psych / Codename mod on every scan and does a
   * `FileSystem.exists` each time. Remembering the answer turns that into one `Map` lookup per mod
   * per launch; `refresh()` drops it so a re-installed mod is checked again.
   */
  static var _metadataReady:Map<String, Bool> = [];

  /**
   * `readMod()` 的结果，按目录名缓存。
   *
   * 分类一个 mod 要读 `pack.json` / `_polymod_meta.json`（JSON 解析），没有元数据时还要探测
   * `weeks/`、`characters/`、`scripts/` 等目录（最多四次大小写不敏感遍历）。装着几百个 mod 时
   * 这些开销全在启动路径上，而且**每次 `refresh()` 都要重来一遍** —— 打开一次 Mod 菜单、
   * 装一个 mod、改一个设置都会触发 refresh。
   *
   * 这里按「目录 mtime」做失效：目录没动过就直接复用上次的结论，动过才重读。
   * {@link refresh} 故意**不清**这两张表，靠 mtime 判断新鲜度。
   */
  static var _infoCache:Map<String, ModInfo> = [];

  /** 目录名 → 上次读取时的目录 mtime。与 {@link _infoCache} 配套。 */
  static var _dirStamps:Map<String, Float> = [];

  /** 上一次 {@link pollFolderChanged} 看到的目录指纹。 */
  static var _folderSignature:Null<String> = null;

  /**
   * 目录的修改时间（毫秒）。拿不到时返回 -1（意味着"无法判断"，调用方会当作已变化重读）。
   */
  static function dirStamp(dirName:String):Float
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return -1;

    try
    {
      return sys.FileSystem.stat(Path.join([root, dirName])).mtime.getTime();
    }
    catch (e:Dynamic)
    {
      return -1;
    }
    #else
    return -1;
    #end
  }

  /**
   * `mods/` 目录的指纹：装了什么、各自多久没动过。
   *
   * 只做一次 `readDirectory` + 每个目录一次 `stat`，比走完整 `all()`（读 JSON、探测目录）
   * 便宜一个数量级，可以放在菜单的 `update` 里定期调用。
   */
  public static function folderSignature():String
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return '';

    var names:Array<String> = [];
    try
    {
      names = sys.FileSystem.readDirectory(root);
    }
    catch (e:Dynamic)
    {
      return '';
    }

    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    var parts:Array<String> = [];
    for (name in names)
    {
      if (name == null || name.length == 0 || name.startsWith('.')) continue;
      parts.push('$name@${Std.int(dirStamp(name))}');
    }

    return parts.join('|');
    #else
    return '';
    #end
  }

  /**
   * 检查 `mods/` 是否被外部改动过（拖进一个新模组、删掉一个、改了里面的文件）。
   *
   * 第一次调用只记录基线、返回 `false`；之后每次比对指纹。
   *
   * @return 与上次相比是否发生了变化
   */
  public static function pollFolderChanged():Bool
  {
    var signature:String = folderSignature();

    if (_folderSignature == null)
    {
      _folderSignature = signature;
      return false;
    }

    if (_folderSignature == signature) return false;

    _folderSignature = signature;
    return true;
  }

  /**
   * Forget the cached scan, so mods installed while the game runs are picked up.
   *
   * `PsychMods.refresh()` calls this as well; this method only clears the caches derived from the
   * folder listing (it clears `PsychMods`' `runsGlobally` cache, and does not call
   * `PsychMods.refresh()`), so the two refreshes cannot clear each other forever.
   *
   * The per-handler caches (Psych's character/stage key lists and chart paths, Codename's key lists,
   * the content inventory) are cleared through their own `clearCaches()` / `refresh()` calls, so
   * there is exactly one "forget everything" entry point instead of one per consumer.
   */
  public static function refresh():Void
  {
    _entries = null;
    _byDir = null;
    _installed = null;
    _root = null;
    _rootResolved = false;
    _iconCache = [];
    _enabledIndex = null;
    _enabledSource = null;
    _metadataReady = [];
    funkin.modding.psych.PsychMods.clearDerivedCache();
    PsychModHandler.clearCaches();
    // MicroMod 的目录扫描 / `hxcName` 之类的目录名覆盖都带缓存（它们被文件查找、着色器、
    // API 收集反复调用）。必须赶在下面 `PsychLuaCustomApi.reload()` 之前清：那次重载会重建
    // `PsychMods.searchDirs()` 的缓存，而它会把 MicroMod 根目录一起记进去。
    funkin.modding.micromod.MicroModHandler.clearCache();
    AssetsModHandler.clearCache();
    // 内容包的「装了没 / 有几首歌」也会随装/卸变化，缓存必须跟 `refresh()` 同生共死。
    BaseGameHandler.clearCache();
    ModContent.refresh();
    // 「个性化」设置页的候选清单也是按目录扫出来的，模组一变就得跟着重扫。
    PersonalizationAssets.clearCache();
    // Freeplay / 故事模式的「来源分页」（原版 / Psych / V-Slice）是按「周 → 曲目」推出来的，
    // 装的模组一变，曲目的归属也可能变。
    ContentSourceUtil.refresh();
    // Lua 编辑器的脚本清单也是按目录扫出来的，装/卸模组后必须重扫。
    funkin.modding.psych.PsychLuaScriptIndex.refresh();
    // 模组 `api/*.hx` 导出的 Lua API 是按目录解析的，装了/关了模组就不能再沿用旧函数表。
    funkin.modding.psych.PsychLuaCustomApi.reload();
  }

  /**
   * The absolute path of the folder which holds every installed mod.
   */
  public static function modsRoot():Null<String>
  {
    if (_rootResolved) return _root;

    _rootResolved = true;
    _root = createModsRoot();
    return _root;
  }

  static function createModsRoot():Null<String>
  {
    #if sys
    var folder:String = PolymodHandler.getModFolder();

    // Android hands back an absolute path (see `PolymodHandler.getModFolder`); joining it onto
    // the game directory a second time would point at a folder that cannot exist.
    if (PolymodHandler.isModFolderAbsolute()) return folder;

    var gameDir:Null<String> = FileUtil.gameDirectory;
    if (gameDir == null) return null;
    return Path.join([gameDir, folder]);
    #else
    return null;
    #end
  }

  /* ===================== paths ===================== */

  /**
   * Rewrite a real filesystem path into a short, human-readable one that says which mod it came
   * from.
   *
   * Ported from `Mods.toDisplayPath()` in Psych Engine (`general/backend/Mods.hx`), because the
   * problem it solves is the same here: Polymod and Psych both put raw paths into their messages,
   * so a mod error reads `Could not load asset /storage/emulated/0/Android/data/.../mods/my-mod/
   * shared/images/foo.png` instead of something the player can act on.
   *
   * | input | output |
   * |---|---|
   * | `mods/my-mod/shared/images/foo.png` | `(Mod:'my-mod')shared/images/foo.png` |
   * | `mods/images/foo.png` (shared content) | `(Mod:[*Global])images/foo.png` |
   * | `assets/shared/images/foo.png` | `(Assets)shared/images/foo.png` |
   *
   * Used by `PolymodErrorHandler` before a message is stored for the notification summary.
   *
   * @param path   The path to shorten.
   * @param ignores Folder names that should be treated as shared content. Defaults to
   *                {@link funkin.modding.psych.PsychMods.isContentFolder}.
   * @return The display path, or `path` unchanged when it does not point into `mods/` or `assets/`.
   */
  public static function toDisplayPath(path:Null<String>, ?ignores:Array<String>):String
  {
    if (path == null || path.length == 0) return path == null ? '' : path;

    var normalized:String = StringTools.replace(path, '\\', '/');

    var rest:Null<String> = null;
    var modsMarker:Int = normalized.indexOf('/mods/');
    if (modsMarker >= 0)
    {
      rest = normalized.substr(modsMarker + '/mods/'.length);
    }
    else if (StringTools.startsWith(normalized, 'mods/'))
    {
      rest = normalized.substr('mods/'.length);
    }

    if (rest != null && rest.length > 0)
    {
      var slash:Int = rest.indexOf('/');
      if (slash <= 0) return '(Mod)${rest}';

      var folder:String = rest.substr(0, slash);
      var remainder:String = rest.substr(slash + 1);

      var shared:Bool = ignores != null && ignores.contains(folder);
      if (!shared) shared = funkin.modding.psych.PsychMods.isContentFolder(folder);

      return shared ? '(Mod:[*Global])${rest}' : "(Mod:'${folder}')${remainder}";
    }

    var assetsMarker:Int = normalized.indexOf('/assets/');
    if (assetsMarker >= 0)
    {
      return '(Assets)' + normalized.substr(assetsMarker + '/assets/'.length);
    }

    return normalized;
  }

  /* ===================== scanning ===================== */

  /**
   * Every installed mod, in directory-name order.
   *
   * Content folders (Psych's `images/`, `songs/`, ... at the root of `mods/`) and dot-folders are
   * skipped, exactly like `Mods.getModDirectories()` in Psych.
   */
  public static function all():Array<ModInfo>
  {
    var cached:Null<Array<ModInfo>> = _entries;
    if (cached != null) return cached;

    var started:Float = haxe.Timer.stamp();
    var result:Array<ModInfo> = [];

    #if sys
    var reused:Int = 0;

    for (dirName in installedDirs())
    {
      // 目录没动过 → 上次的分类结论依然成立，跳过读 JSON / 探测目录。
      // 这是「装了 200 个 mod 时打开 Mod 菜单会卡一下」的主要开销来源。
      var stamp:Float = dirStamp(dirName);
      var cached:Null<ModInfo> = _infoCache.get(dirName);

      if (cached != null && stamp >= 0 && _dirStamps.get(dirName) == stamp)
      {
        result.push(cached);
        reused++;
        continue;
      }

      var info:Null<ModInfo> = null;
      try
      {
        info = readMod(dirName);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[ModRegistry] Could not read mod "$dirName": $e');
      }

      if (info != null)
      {
        result.push(info);
        _infoCache.set(dirName, info);
        _dirStamps.set(dirName, stamp);
      }
      else
      {
        _infoCache.remove(dirName);
        _dirStamps.remove(dirName);
      }
    }
    #end

    result.sort(function(a:ModInfo, b:ModInfo):Int return a.dirName < b.dirName ? -1 : (a.dirName > b.dirName ? 1 : 0));

    _entries = result;

    var map:Map<String, ModInfo> = [];
    for (info in result)
    {
      map.set(info.dirName, info);
    }
    _byDir = map;

    // 只在真的扫了东西时打日志，免得每次缓存命中都刷屏。
    if (result.length > 0)
    {
      trace('[ModRegistry] Scanned ${result.length} mod(s) in ${Std.int((haxe.Timer.stamp() - started) * 1000)}ms'
        + (reused > 0 ? ' ($reused cached)' : '') + '.');

      // 一行汇总"每种格式各几个"：这是玩家/维护者判断"我的模组被认成了什么"最快的入口，
      // 也把每个 `Unknown` 挨个点开 mod 菜单的必要性去掉了。
      var counts:{psych:Int, vslice:Int, codename:Int, micro:Int, unknown:Int} = countByFormat();
      var parts:Array<String> = [];
      if (counts.psych > 0) parts.push('Psych ${counts.psych}');
      if (counts.vslice > 0) parts.push('V-Slice ${counts.vslice}');
      if (counts.codename > 0) parts.push('Codename ${counts.codename}');
      if (counts.micro > 0) parts.push('MicroMod ${counts.micro}');
      if (counts.unknown > 0) parts.push('未知 ${counts.unknown}');
      trace('[ModRegistry] Formats: ${parts.join(", ")}');

      for (info in result)
      {
        if (info.format != ModFormat.Unknown) continue;
        trace(' WARNING '.warning()
          + '[ModRegistry] Folder "${info.dirName}" is not a mod this build can read '
          + '(no pack.json, no _polymod_meta.json, and nothing that looks like Codename content). It is ignored.');
      }
    }

    return result;
  }

  /**
   * One mod by its directory name, or `null` when it is not installed.
   */
  public static function get(dirName:Null<String>):Null<ModInfo>
  {
    if (dirName == null || dirName.length == 0) return null;

    all();
    var map:Null<Map<String, ModInfo>> = _byDir;
    return map == null ? null : map.get(dirName);
  }

  /**
   * Directory names of every folder in `mods/`, whatever its format.
   *
   * Reads the filesystem directly: Polymod silently skips folders without a metadata file, which
   * is exactly what a freshly installed Psych mod is, so Polymod's own listing cannot be used to
   * answer "what did the player put in the folder".
   */
  public static function installedDirs():Array<String>
  {
    var cached:Null<Array<String>> = _installed;
    if (cached != null) return cached;

    var result:Array<String> = [];

    #if sys
    var root:Null<String> = modsRoot();
    if (root == null || !sys.FileSystem.exists(root) || !sys.FileSystem.isDirectory(root))
    {
      _installed = result;
      return result;
    }

    var names:Array<String> = [];
    try
    {
      names = sys.FileSystem.readDirectory(root);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[ModRegistry] Could not list the mods folder: $e');
      _installed = result;
      return result;
    }

    // 用一个 Map 去重：`readDirectory` 理论上可能给出重复项，而 `Array.contains` 在几百个
    // mod 上是 O(n²)，安卓上每次启动都跑一遍并不便宜。
    var seen:Map<String, Bool> = [];

    for (name in names)
    {
      if (name == null || name.length == 0) continue;
      if (name.startsWith('.')) continue;
      if (seen.exists(name)) continue;
      if (funkin.modding.psych.PsychMods.isContentFolder(name)) continue;
      if (!sys.FileSystem.isDirectory(Path.join([root, name]))) continue;

      seen.set(name, true);
      result.push(name);
    }
    #end

    result.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    _installed = result;
    return result;
  }

  /**
   * Root-level folders which only a Psych mod can have, with the file ending that makes one count.
   *
   * Used by {@link looksLikePsych} for folders which ship no metadata. V-Slice keeps all of these
   * under `data/`, so seeing `characters/` or `weeks/` directly in the mod root is enough to tell
   * the two layouts apart without reading a single file's contents.
   */
  static final PSYCH_ROOT_PROBES:Array<{folder:String, suffix:String}> = [
    {folder: 'weeks', suffix: '.json'},
    {folder: 'characters', suffix: '.json'},
    {folder: 'stages', suffix: '.json'},
    {folder: 'custom_events', suffix: '.lua'},
    {folder: 'custom_notetypes', suffix: '.lua'},
    {folder: 'scripts', suffix: '.lua'},
    {folder: 'shaders', suffix: '.frag'}
  ];

  /**
   * Read one folder and classify it by its own metadata file.
   *
   * `pack.json` wins over `_polymod_meta.json` on purpose: a Psych mod carries a generated V-Slice
   * metadata file so Polymod loads its assets, and classification must not depend on which file
   * happens to be there.
   */
  static function readMod(dirName:String):Null<ModInfo>
  {
    #if sys
    // MicroMod 是独立格式，**必须最先判**：带 `project.json` 的目录归 `MicroModHandler` 管。
    // 以前这里直接 `return null`（"本注册表不认领它"），但那样它就不是一个正式的 mod 格式：
    // 不会进启用列表、不会生成 `_polymod_meta.json`、`images/` 永远加载不出来，
    // 模组菜单里也只会显示成「未安装」。现在它和另外三种格式一样，由 `readMicroMod()` 描述。
    var microPath:Null<String> = fileIn(dirName, funkin.modding.micromod.MicroModHandler.PROJECT_FILE);
    if (microPath != null)
    {
      return readMicroMod(dirName);
    }

    // 本引擎自己的**基础内容包**。同样**必须第一个判**（理由见下一条）。
    var baseGamePath:Null<String> = fileIn(dirName, BASE_GAME_METADATA);
    if (baseGamePath != null)
    {
      return readBaseGame(dirName, baseGamePath);
    }

    // 本引擎自己的资源扩展包。**必须第二个判**：包里同时会有引擎生成的
    // `_polymod_meta.json`，排在后面就会在第二次启动时被读成 V-Slice。
    var assetsModPath:Null<String> = fileIn(dirName, ASSETS_MOD_METADATA);
    if (assetsModPath != null)
    {
      return readAssetsMod(dirName, assetsModPath);
    }

    var packPath:Null<String> = fileIn(dirName, PSYCH_METADATA);
    if (packPath != null)
    {
      return readPsychMod(dirName, packPath);
    }

    var metaPath:Null<String> = fileIn(dirName, VSLICE_METADATA);
    if (metaPath != null)
    {
      var meta:Null<Dynamic> = readJson(metaPath);
      if (meta != null && readBool(meta, GENERATED_MARK, false))
      {
        // A metadata file this engine generated for a Psych *or* Codename mod, so it says nothing
        // about which content is inside - except that it does: `funkin_generated_for` records the
        // verdict of the scan which wrote it. Trusting that field is what keeps a mods folder with
        // a few hundred entries from re-probing every Codename folder's content on every launch
        // (each probe is up to four case-insensitive directory walks).
        //
        // The field is only *ours*: it is written by `ensureVSliceMetadataFor()` and never by a mod
        // author, so a hand-edited file is not a threat model worth paying for on every startup.
        // A file generated by an older build has no such field and falls back to probing.
        var recorded:String = readString(meta, GENERATED_FORMAT_FIELD, '');
        if (recorded == Std.string(ModFormat.Psych)) return readPsychMod(dirName, null);
        if (recorded == Std.string(ModFormat.Codename)) return readCodenameMod(dirName);
        // 清单被删、生成物还在：仍按原格式认，别退回去按 Psych 猜内容。
        if (recorded == Std.string(ModFormat.BaseGame)) return readBaseGame(dirName, null);
        if (recorded == Std.string(ModFormat.AssetsMod)) return readAssetsMod(dirName, null);
        if (recorded == Std.string(ModFormat.MicroMod)) return readMicroMod(dirName);

        if (CodenameModHandler.looksLikeCodename(dirName)) return readCodenameMod(dirName);
        return readPsychMod(dirName, null);
      }

      // 有的 Psych 资源包会自带一份手写的 `_polymod_meta.json`（不是本引擎生成的），
      // 但根目录仍是 Psych 的 `characters/` / `stages/` / `weeks/` 布局。
      // 这时按内容判成 Psych，否则它会被当成 V-Slice 模组，Psych 的 JSON 永远不会被读取。
      if (looksLikePsych(dirName)) return readPsychMod(dirName, null);

      return readVSliceMod(dirName, meta);
    }

    // Codename Engine ships no metadata file at all: every folder in `mods/` *is* a mod. The
    // verdict comes from the content, and has to be decided here - not inside the Codename
    // handler - so that all engines are still classified in one pass.
    if (CodenameModHandler.looksLikeCodename(dirName)) return readCodenameMod(dirName);

    // Psych Engine 的 `Mods.getModDirectories()` 会把 `mods/` 下**所有**非内容文件夹都列成
    // 模组，既不要求 `pack.json`，也不要求里面有 `weeks/` / `characters/` / `songs/` 之类的
    // 特定子目录。一个刚建好、还是空文件夹的模组照样能启用，只是暂时没有内容。
    //
    // 这里以前在没有元数据、且根目录探测不到 Psych 特征时返回 `Unknown`，导致「缺少文件夹」
    // （或者只放了 `data/`、`songs/` 的）模组在模组菜单里不可用。现在对齐 Psych：默认就是
    // Psych 资源包，内容由 Psych 的资源查找逻辑按需读取。
    return readPsychMod(dirName, null);
    #else
    return null;
    #end
  }

  /**
   * Describe a Codename Engine mod.
   *
   * There is no metadata to read - Codename's `mods/` folder holds bare content folders, and
   * `ModsFolder.getModsList()` simply lists every directory - so the folder name is the title,
   * exactly as Codename's own mod switcher shows it.
   *
   * @see CodenameModHandler
   */
  static function readCodenameMod(dirName:String):ModInfo
  {
    return {
      dirName: dirName,
      format: ModFormat.Codename,
      title: dirName,
      author: '',
      description: 'Codename Engine 模组（无元数据文件，按 data/weeks/weeks、songs/<曲目>/charts、XML 角色/场景与 HScript 布局识别）。',
      version: '',
      apiVersion: '',
      license: '',
      dependencies: '',
      iconBytes: null,
      psychRunsGlobally: false
    };
  }

  /**
   * 描述一个本引擎自有的资源扩展包（`assetsmod.json`）。
   *
   * 它没有「引擎」可言 —— 格式是本引擎定义的，所以标题、作者、角色清单全从清单里读。
   * 内容清单（`角色 N`）由 `ModContent` 另外统计，这里只在描述里补一句「按周扩展」的定位，
   * 让玩家一眼看出它不是可以直接开歌的剧情模组。
   */
  static function readAssetsMod(dirName:String, manifestPath:Null<String>):ModInfo
  {
    var raw:Null<Dynamic> = manifestPath == null ? null : readJson(manifestPath, true);

    var title:String = readString(raw, 'name', dirName);
    if (title.length == 0) title = dirName;

    var characters:Array<String> = readStringList(raw, 'characters');
    var week:String = readString(raw, 'week', '');
    var essential:Bool = readBool(raw, 'essential', false);

    var description:String = readString(raw, 'description', '');
    if (description.length == 0)
    {
      var scope:String = week.length > 0 ? '第 $week 周' : '按周拆分';
      description = '资源扩展包（$scope）';
      if (characters.length > 0) description += ' · 角色：' + characters.join('、');
    }
    if (essential)
    {
      // 内置资源不算包，也不允许包自称必需：那会让「关掉包就没法玩」变成合法状态。
      description += '（清单声明了 essential，已按可选包处理）';
    }

    return {
      dirName: dirName,
      format: ModFormat.AssetsMod,
      title: title,
      author: readString(raw, 'author', ''),
      description: trimDescription(description),
      version: readString(raw, 'version', ''),
      apiVersion: '',
      license: '',
      dependencies: '',
      iconBytes: null,
      psychRunsGlobally: false
    };
  }

  /**
   * 描述本引擎自有的**基础内容包**（`basegame.json`）。
   *
   * 它不是「模组」，而是这个游戏的**内容层**：所有周、曲目、角色、舞台、贴图、过场视频。
   * 引擎（可执行文件 + UI + 字体 + 原版图标 + 主菜单骨架）内置，内容层可以整个不在 ——
   * 那种情况下游戏照常启动，只是没有歌可玩，由 `BaseGameHandler.reportMissing()` 给一条提示。
   */
  static function readBaseGame(dirName:String, manifestPath:Null<String>):ModInfo
  {
    var raw:Null<Dynamic> = manifestPath == null ? null : readJson(manifestPath, true);

    var title:String = readString(raw, 'name', dirName);
    if (title.length == 0) title = dirName;

    var description:String = readString(raw, 'contentDescription', '');
    if (description.length == 0)
    {
      description = '基础内容包（所有周 / 曲目 / 角色 / 舞台 / 视频）。引擎与 UI 内置，缺这个包时游戏照样启动，只是没有歌可玩。';
    }

    return {
      dirName: dirName,
      format: ModFormat.BaseGame,
      title: title,
      author: readString(raw, 'author', ''),
      description: trimDescription(description),
      version: readString(raw, 'version', ''),
      apiVersion: '',
      license: '',
      dependencies: '',
      iconBytes: null,
      psychRunsGlobally: false
    };
  }

  /**
   * 描述一个 MicroMod（`project.json`）。
   *
   * 与 Psych / V-Slice 不同，MicroMod 的清单**不是**别人家的格式：`project.json` 是本引擎
   * 自己定的（字段见 `MICROMOD_GUIDE.md`），所以标题/作者/版本/`runsGlobally` 全从清单读，
   * 读不到就退回目录名，绝不按内容猜。
   *
   * `runsGlobally` 复用 {@link ModInfo.psychRunsGlobally}：两者语义相同（"这个模组的脚本在
   * 所有歌曲里都跑"），而且启用列表、`ModContent` 这些下游只认这一个字段。
   */
  static function readMicroMod(dirName:String):ModInfo
  {
    var project:Null<funkin.modding.micromod.MicroModHandler.MicroMod> = null;
    try
    {
      project = funkin.modding.micromod.MicroModHandler.readProject(dirName);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[ModRegistry] MicroMod "$dirName" 的 project.json 读取失败: $e');
    }

    var title:String = (project != null && project.name != null && project.name.length > 0) ? project.name : dirName;

    var description:String = project == null ? '' : project.description;
    if (description == null || description.length == 0)
    {
      description = 'MicroMod（lua/ hxc/ shaders/ api/）';
    }

    return {
      dirName: dirName,
      format: ModFormat.MicroMod,
      title: title,
      author: project == null ? '' : project.author,
      description: trimDescription(description),
      version: project == null ? '' : project.version,
      apiVersion: '',
      license: '',
      dependencies: '',
      iconBytes: null,
      psychRunsGlobally: project != null && project.runsGlobally
    };
  }

  static function readPsychMod(dirName:String, packPath:Null<String>):ModInfo  {
    var raw:Null<Dynamic> = packPath == null ? null : readJson(packPath, true);

    var title:String = readString(raw, 'name', dirName);
    if (title.length == 0) title = dirName;

    return {
      dirName: dirName,
      format: ModFormat.Psych,
      title: title,
      author: readString(raw, 'author', ''),
      description: trimDescription(readString(raw, 'description', '')),
      version: readString(raw, 'version', ''),
      apiVersion: '',
      license: '',
      dependencies: '',
      // 图标按需读取，见 iconBytesOf()。
      iconBytes: null,
      psychRunsGlobally: readBool(raw, 'runsGlobally', false)
    };
  }

  static function readVSliceMod(dirName:String, meta:Null<Dynamic>):ModInfo
  {
    var title:String = readString(meta, 'title', dirName);
    if (title.length == 0) title = dirName;

    return {
      dirName: dirName,
      format: ModFormat.VSlice,
      title: title,
      author: readContributors(meta),
      description: trimDescription(readString(meta, 'description', '')),
      version: readString(meta, 'mod_version', ''),
      apiVersion: readString(meta, 'api_version', ''),
      license: readString(meta, 'license', ''),
      dependencies: readDependencies(meta),
      iconBytes: null,
      psychRunsGlobally: false
    };
  }

  /* ===================== format views ===================== */

  /**
   * Whether the mod is a Psych Engine mod (`pack.json`).
   */
  public static function isPsych(dirName:Null<String>):Bool
  {
    var info:Null<ModInfo> = get(dirName);
    return info != null && info.format == ModFormat.Psych;
  }

  /**
   * Whether the mod is a V-Slice mod (`_polymod_meta.json`, no `pack.json`).
   */
  public static function isVSlice(dirName:Null<String>):Bool
  {
    var info:Null<ModInfo> = get(dirName);
    return info != null && info.format == ModFormat.VSlice;
  }

  /**
   * Whether the mod is a Codename Engine mod (no metadata, recognised by its content).
   */
  public static function isCodename(dirName:Null<String>):Bool
  {
    var info:Null<ModInfo> = get(dirName);
    return info != null && info.format == ModFormat.Codename;
  }

  /**
   * Whether the mod is a MicroMod (`project.json`).
   */
  public static function isMicroMod(dirName:Null<String>):Bool
  {
    var info:Null<ModInfo> = get(dirName);
    return info != null && info.format == ModFormat.MicroMod;
  }

  /**
   * Directory names of the mods of one format.
   *
   * @param format The format to list, or `null` for every installed mod.
   */
  public static function dirsOfFormat(?format:Null<ModFormat>):Array<String>
  {
    var result:Array<String> = [];

    for (info in all())
    {
      if (format != null && info.format != format) continue;
      result.push(info.dirName);
    }

    return result;
  }

  /**
   * Psych Engine mods, in directory-name order.
   *
   * This is the *only* list the Psych handler and `PsychMods` are allowed to read content from, so
   * a V-Slice mod's `scripts/` or `data/` can never be mistaken for Psych content.
   */
  public static function psychDirs():Array<String>
  {
    return dirsOfFormat(ModFormat.Psych);
  }

  /**
   * V-Slice mods, in directory-name order.
   */
  public static function vsliceDirs():Array<String>
  {
    return dirsOfFormat(ModFormat.VSlice);
  }

  /**
   * Codename Engine mods, in directory-name order.
   *
   * Read by `CodenameModHandler.scan()`, which turns their XML weeks and `songs/` folders into the
   * same structures the Psych handler produces.
   */
  public static function codenameDirs():Array<String>
  {
    return dirsOfFormat(ModFormat.Codename);
  }

  /**
   * 本引擎自有的资源扩展包（`assetsmod.json`），目录名顺序。
   *
   * 只有 `AssetsModHandler` 与模组菜单应该读它：内容解析不需要按格式分派 ——
   * 包里的文件已经通过 Polymod 合并进资源池了。
   */
  public static function assetsModDirs():Array<String>
  {
    return dirsOfFormat(ModFormat.AssetsMod);
  }

  /**
   * MicroMod（`project.json`）目录，按目录名顺序。
   *
   * 与 `psychDirs()` 分开的理由同 Psych：MicroMod 的 `lua/` `hxc/` `shaders/` `api/`
   * 只有它自己的加载器该读，Psych 的 `scripts/` 扫描绝不能顺手把别人的目录也扫进来。
   */
  public static function microModDirs():Array<String>
  {
    return dirsOfFormat(ModFormat.MicroMod);
  }

  /**
   * The mods Polymod is able to load: everything with a metadata file Polymod can parse.
   *
   * A Psych or Codename mod qualifies because `ensureVSliceMetadata()` gives it one; an `Unknown`
   * folder does not, and asking Polymod for it only produces a `MOD_MISSING_METADATA` error.
   */
  public static function loadableDirs():Array<String>
  {
    var result:Array<String> = [];

    for (info in all())
    {
      if (info.format == ModFormat.Unknown) continue;
      result.push(info.dirName);
    }

    return result;
  }

  /* ===================== enable / disable ===================== */

  /**
   * Whether the mod is enabled right now.
   *
   * Shared by both systems so a Psych song and a V-Slice song can never disagree about whether a
   * mod is on. Mirrors the save semantics of `PolymodHandler.loadEnabledMods()`: an empty list
   * means "the player never configured the list" and enables everything, and the
   * `DISABLED_MODS_ALL` sentinel disables everything.
   */
  public static function isEnabled(dirName:Null<String>):Bool
  {
    if (dirName == null || dirName.length == 0) return true;

    var saved:Null<Array<String>> = Save.instance.enabledModDirs.value;
    if (saved == null || saved.length == 0) return true;

    var index:Map<String, Bool> = enabledIndex();
    if (index.exists(Save.DISABLED_MODS_ALL)) return false;

    return index.exists(dirName);
  }

  /**
   * The save's enabled-mod list as a set, rebuilt only when the save replaces the list.
   *
   * See {@link _enabledIndex} for why this exists.
   */
  static function enabledIndex():Map<String, Bool>
  {
    var saved:Null<Array<String>> = Save.instance.enabledModDirs.value;
    var cached:Null<Map<String, Bool>> = _enabledIndex;
    if (cached != null && _enabledSource == saved) return cached;

    var map:Map<String, Bool> = [];
    if (saved != null)
    {
      for (dir in saved)
      {
        if (dir == null || dir.length == 0) continue;
        map.set(dir, true);
      }
    }

    _enabledSource = saved;
    _enabledIndex = map;
    return map;
  }

  /**
   * Enabled mods in load order, optionally limited to one format.
   *
   * The order is the player's order from the mods menu when they configured one, and
   * directory-name order otherwise (a never-configured save enables everything).
   *
   * @param format The format to list, or `null` for both.
   */
  public static function enabledDirs(?format:Null<ModFormat>):Array<String>
  {
    var result:Array<String> = [];
    var saved:Null<Array<String>> = Save.instance.enabledModDirs.value;

    if (saved == null || saved.length == 0)
    {
      for (dir in dirsOfFormat(format))
      {
        result.push(dir);
      }
      return result;
    }

    if (saved.contains(Save.DISABLED_MODS_ALL)) return result;

    // 用 Map 去重：启用列表和已装 mod 数量都可能上百，`Array.contains` 的平方开销在手机上很实在。
    var taken:Map<String, Bool> = [];

    for (dir in saved)
    {
      if (dir == null || dir.length == 0) continue;
      if (taken.exists(dir)) continue;

      // `get()` 走的是 `all()` 的缓存，这里不会重新扫盘。
      var info:Null<ModInfo> = get(dir);
      // An enabled mod which was deleted since: the save is stale, so it is not loaded.
      if (info == null) continue;
      if (format != null && info.format != format) continue;

      taken.set(dir, true);
      result.push(dir);
    }

    return result;
  }

  /**
   * Enabled Psych mods, in load order.
   */
  public static function enabledPsychDirs():Array<String>
  {
    return enabledDirs(ModFormat.Psych);
  }

  /**
   * Enabled Codename mods, in load order.
   *
   * HScript 运行时（`data/global.<ext>`、`songs/<曲目>/scripts` 等）需要把启用的 Codename 模组
   * 加入查找范围；否则只有「当前歌曲所属模组」能被找到，别的 Codename 模组的全局脚本不会运行。
   */
  public static function enabledCodenameDirs():Array<String>
  {
    return enabledDirs(ModFormat.Codename);
  }

  /**
   * Enabled mods Polymod should load, in load order.
   */
  public static function enabledLoadableDirs():Array<String>
  {
    var result:Array<String> = [];

    for (dir in enabledDirs(null))
    {
      var info:Null<ModInfo> = get(dir);
      if (info == null || info.format == ModFormat.Unknown) continue;
      result.push(dir);
    }

    return result;
  }

  /**
   * How many installed mods of each format, for the mods menu summary.
   *
   * @return `psych`, `vslice`, `codename`, `micro` and `unknown` counts.
   */
  public static function countByFormat():{psych:Int, vslice:Int, codename:Int, micro:Int, unknown:Int}
  {
    var psych:Int = 0;
    var vslice:Int = 0;
    var codename:Int = 0;
    var micro:Int = 0;
    var unknown:Int = 0;

    for (info in all())
    {
      switch (info.format)
      {
        case ModFormat.Psych:
          psych++;
        case ModFormat.VSlice:
          vslice++;
        case ModFormat.Codename:
          codename++;
        case ModFormat.MicroMod:
          micro++;
        default:
          unknown++;
      }
    }

    return {psych: psych, vslice: vslice, codename: codename, micro: micro, unknown: unknown};
  }

  /* ===================== modsList.txt ===================== */

  /**
   * Name of the file Psych Engine keeps its mod list in.
   *
   * Written next to the mods (`mods/modsList.txt`) rather than in the game directory: that folder
   * is the one the player copies around, and on Android it is the only one the game can write.
   * (Psych writes it to the game directory; keep this one file as the single source of truth and
   * a stale copy next to the executable can never win.)
   * The format is Psych's, one mod per line:
   *
   * ```text
   * my-mod|1
   * other-mod|0
   * ```
   *
   * Line order is load order, `1` means enabled. Keeping it in this format is what makes a mods
   * folder interchangeable with Psych Engine in both directions.
   */
  public static final MODS_LIST_FILE:String = 'modsList.txt';

  /**
   * Absolute path of `mods/modsList.txt`.
   */
  public static function modsListPath():Null<String>
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return null;
    return Path.join([root, MODS_LIST_FILE]);
    #else
    return null;
    #end
  }

  /**
   * Parse `modsList.txt`, in file order.
   *
   * Tolerant on purpose: a line without `|` is read as enabled, so a hand-written file listing
   * bare folder names still works. Duplicate and blank lines are skipped.
   *
   * @return One entry per mod, in the order they appear in the file.
   */
  public static function readModsList():Array<ModListEntry>
  {
    var result:Array<ModListEntry> = [];

    #if sys
    var path:Null<String> = modsListPath();
    if (path == null || !sys.FileSystem.exists(path)) return result;

    var text:Null<String> = null;
    try
    {
      text = sys.io.File.getContent(path);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[ModRegistry] Could not read $MODS_LIST_FILE: $e');
      return result;
    }

    if (text == null) return result;
    if (text.length > 0 && StringTools.fastCodeAt(text, 0) == 0xFEFF) text = text.substr(1);

    var seen:Array<String> = [];
    for (line in text.split('\n'))
    {
      var trimmed:String = StringTools.trim(line);
      if (trimmed.length == 0) continue;

      var bar:Int = trimmed.lastIndexOf('|');
      var dirName:String = bar < 0 ? trimmed : StringTools.trim(trimmed.substr(0, bar));
      var enabled:Bool = bar < 0 || StringTools.trim(trimmed.substr(bar + 1)) != '0';
      if (dirName.length == 0) continue;
      if (seen.contains(dirName)) continue;

      seen.push(dirName);
      result.push({dirName: dirName, enabled: enabled});
    }
    #end

    return result;
  }

  /**
   * Bring the save and `modsList.txt` into agreement, the way Psych's `Mods.updateModList()` does.
   *
   * Three cases, in order:
   *
   * 1. The save has never been configured but the file exists: the file wins, so a mods folder
   *    imported from Psych Engine keeps its enable flags and its load order.
   * 2. The save is configured and the file lists fewer mods than are installed: the extra folders
   *    are newly installed and are enabled (Psych's "new mods start enabled"), then appended.
   * 3. Nothing to do.
   *
   * The file is (re)written whenever it was missing or out of date, so the next launch has a
   * baseline to compare against.
   *
   * @return `true` when the save was changed.
   */
  public static function syncFromModsList():Bool
  {
    #if sys
    var list:Array<ModListEntry> = readModsList();
    var installed:Array<String> = installedDirs();
    var path:Null<String> = modsListPath();

    var fileExists:Bool = path != null && sys.FileSystem.exists(path);
    var changed:Bool = false;

    if (!Save.instance.isModListConfigured())
    {
      if (list.length > 0)
      {
        // Import: the file is the only record of what the player wanted.
        var known:Array<String> = [for (item in list) item.dirName];
        var enabled:Array<String> = [];

        for (item in list)
        {
          if (!item.enabled) continue;
          if (!installed.contains(item.dirName)) continue;
          if (enabled.contains(item.dirName)) continue;
          enabled.push(item.dirName);
        }

        // 文件里没有的文件夹是文件写完之后才装进来的；未配置过的存档默认全开，所以它们也算启用。
        for (dirName in installed)
        {
          if (known.contains(dirName)) continue;
          if (enabled.contains(dirName)) continue;
          enabled.push(dirName);
        }

        Save.instance.setEnabledModDirs(enabled);
        Save.instance.flush();
        changed = true;

        trace('[ModRegistry] Imported $MODS_LIST_FILE: ${list.length} entries, ${enabled.length} enabled.');
      }
    }
    else if (list.length > 0)
    {
      // Everything the file does not mention was installed after it was written.
      var known:Array<String> = [for (item in list) item.dirName];
      var added:Array<String> = [];
      for (dirName in installed)
      {
        if (!known.contains(dirName)) added.push(dirName);
      }

      if (added.length > 0)
      {
        var enabled:Array<String> = enabledDirs(null);
        for (dirName in added)
        {
          if (!enabled.contains(dirName)) enabled.push(dirName);
        }

        Save.instance.setEnabledModDirs(enabled);
        Save.instance.flush();
        changed = true;

        trace('[ModRegistry] ${added.length} new mod(s) enabled: $added');
      }
    }

    // Keep the file as the baseline. Written when it is missing, and whenever the folders on disk
    // no longer match it (a mod was deleted, renamed or added). A game with no mods at all does
    // not get an empty file dropped into its folder.
    if (changed || (!fileExists && installed.length > 0)) writeModsList();

    return changed;
    #else
    return false;
    #end
  }

  /**
   * Write the current state back to `mods/modsList.txt`.
   *
   * Enabled mods come first, in load order, so the file also records which mod wins when two of
   * them ship the same file. Mods which are installed but disabled follow as `|0`, which keeps the
   * file complete: the next sync can then tell "disabled" apart from "installed later".
   *
   * @return `true` when the file was written.
   */
  public static function writeModsList():Bool
  {
    #if sys
    var path:Null<String> = modsListPath();
    if (path == null) return false;

    // 不再在这里 `refresh()`：调用方（启动路径 / mod 菜单）都已经刷新过缓存，
    // 再刷一次会把刚扫好的结果丢掉，等于把整个 mods 文件夹解析两遍。
    var installed:Array<String> = installedDirs();
    var saved:Null<Array<String>> = Save.instance.enabledModDirs.value;

    var enabled:Array<String> = [];

    if (!Save.instance.isModListConfigured())
    {
      // A save which was never configured loads everything, so the file must say `|1` for all of
      // them; `enabledDirs()` would give the same answer.
      enabled = installed.copy();
    }
    else if (saved != null && !saved.contains(Save.DISABLED_MODS_ALL))
    {
      // A sentinel-only list means "everything disabled", not "everything enabled".
      for (dirName in saved)
      {
        if (dirName == null || dirName.length == 0) continue;
        if (!installed.contains(dirName)) continue;
        if (enabled.contains(dirName)) continue;
        enabled.push(dirName);
      }
    }

    var lines:Array<String> = [];
    for (dirName in enabled)
    {
      lines.push('$dirName|1');
    }
    for (dirName in installed)
    {
      if (enabled.contains(dirName)) continue;
      lines.push('$dirName|0');
    }

    try
    {
      sys.io.File.saveContent(path, lines.join('\n'));
      trace('[ModRegistry] Wrote $MODS_LIST_FILE (${enabled.length} of ${installed.length} mods enabled).');
      return true;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[ModRegistry] Could not write $MODS_LIST_FILE: $e');
      return false;
    }
    #else
    return false;
    #end
  }

  /* ===================== Polymod bridge ===================== */

  /**
   * Give every enabled Psych / Codename mod the V-Slice metadata file Polymod requires.
   *
   * Polymod is what puts a mod's files into the game's asset lookup, and it refuses to load any
   * folder without `_polymod_meta.json`. Psych mods ship `pack.json` instead, and Codename mods
   * ship no metadata at all, so without this their sounds, images and stages never resolve.
   *
   * Called *before* `PolymodHandler.loadEnabledMods()` so a newly installed mod works on its first
   * launch instead of only after a restart. Idempotent: an existing metadata file is never
   * touched, whether the author shipped it or a previous run generated it.
   */
  public static function ensureVSliceMetadata(?dirs:Array<String>):Void
  {
    // 只给真正会被 Polymod 加载的 mod 生成元数据：启动路径上传入启用列表，
    // 少一次「读一遍目录 + 判存在」的往返。
    var targets:Array<String> = dirs;

    if (targets == null)
    {
      targets = [];
      for (info in all())
      {
        // MicroMod 也要：它的 `images/`、`characters/`、`songs/` 同样只有进了 Polymod
        // 资源池才看得见 —— 这正是「MicroMod 的图不显示」的根因，见 `ModFormat.MicroMod`。
        if (info.format == ModFormat.Psych
          || info.format == ModFormat.Codename
          || info.format == ModFormat.AssetsMod
          || info.format == ModFormat.MicroMod) targets.push(info.dirName);
      }
    }

    for (dirName in targets)
    {
      ensureVSliceMetadataFor(dirName);
    }
  }

  /**
   * Same as {@link ensureVSliceMetadata}, for one mod.
   *
   * @param dirName The directory name inside `mods/`.
   */
  public static function ensureVSliceMetadataFor(dirName:String):Void
  {
    #if sys
    // 这个函数对每个 Psych / Codename mod 每轮扫描都要问一次，而答案在一次运行里不会变
    // （除非玩家重装 mod，那时 `refresh()` 会清掉这张表）。
    if (_metadataReady.exists(dirName)) return;

    var info:Null<ModInfo> = get(dirName);
    if (info == null) return;
    // AssetsMod / BaseGame 也要：两者同样靠 Polymod 把 `data/`、`shared/images/`、`songs/`
    // 合并进资源池 —— 没有 `_polymod_meta.json`，Polymod 根本不会扫这个目录。
    // MicroMod 更依赖这一条：它的资源目录叫 `images/` 而不是 `shared/images/`，
    // 没进资源池时 `Paths.image('bg/x')` 直接返回 null，表现就是「图不显示」。
    if (info.format != ModFormat.Psych
      && info.format != ModFormat.Codename
      && info.format != ModFormat.AssetsMod
      && info.format != ModFormat.BaseGame
      && info.format != ModFormat.MicroMod) return;

    // 目标路径要自己拼，不能用 `fileIn()`：那个函数在文件**不存在**时返回 null，正好把
    // "还没生成" 当成了 "没地方可写"，于是元数据从来没有被写出来过 —— Psych 模组的图片/字体
    // 只能靠上一次旧版本留下的文件，或者作者自己塞的 `_polymod_meta.json`。
    var root:Null<String> = modsRoot();
    if (root == null) return;

    var metaPath:String = Path.join([root, dirName, VSLICE_METADATA]);
    if (sys.FileSystem.exists(metaPath))
    {
      _metadataReady.set(dirName, true);
      return;
    }

    var metadata:Dynamic = {
      id: dirName,
      title: (info.title != null && info.title.length > 0) ? info.title : dirName,
      description: info.description,
      author: info.author,
      // Polymod parses these into version values; an empty string would be rejected.
      mod_version: (info.version != null && info.version.length > 0) ? info.version : '1.0.0',
      api_version: API_VERSION_FALLBACK,
      // Marks the file as engine-generated; see GENERATED_MARK.
      funkin_generated: true,
      // Which content the folder actually holds. `readMod()` reads this back on the next launch
      // instead of re-probing the folder, which is what keeps startup cheap with a large `mods/`.
      // It is written from `info.format`, i.e. from the one classification decision in this file.
      funkin_generated_for: Std.string(info.format)

    };

    try
    {
      sys.io.File.saveContent(metaPath, Json.stringify(metadata, '  '));
      _metadataReady.set(dirName, true);
      trace('[ModRegistry] Generated $VSLICE_METADATA for ${info.format} mod "$dirName" so Polymod loads its assets.');
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[ModRegistry] Could not write $VSLICE_METADATA for mod "$dirName": $e');
    }
    #end
  }

  /**
   * Whether a folder with no metadata at all still holds Psych Engine content.
   *
   * Psych Engine loads every folder in `mods/` that is not one of its content folders, using the
   * folder name as the mod name - `pack.json` is optional there, it only supplies the display name,
   * the icon and `runsGlobally`. So a resource-only pack (`images/` overrides, a few
   * `characters/*.json`, `songs/<id>/Inst.ogg`) is a working mod under Psych and was being ignored
   * here, because classification only knew about metadata files and Codename's XML layout.
   *
   * The probe is deliberately cheap and one-sided: it only looks at folders Psych keeps at the mod
   * *root* (`characters/`, `weeks/`, `custom_events/`, ...) plus Psych's `data/<song>/<song>-<diff>.json`
   * chart naming. A V-Slice mod keeps all of those under `data/`, and its charts are always
   * `<id>-chart.json`, so a V-Slice mod missing its `_polymod_meta.json` is not misread as Psych.
   *
   * @param dirName The directory name inside `mods/`.
   * @return `true` when the folder looks like a Psych mod.
   */
  static function looksLikePsych(dirName:String):Bool
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return false;

    var modDir:String = Path.join([root, dirName]);

    for (probe in PSYCH_ROOT_PROBES)
    {
      var dir:Null<String> = childDirectory(modDir, probe.folder);
      if (dir == null) continue;
      if (hasFileEndingWith(dir, probe.suffix)) return true;
    }

    var dataDir:Null<String> = childDirectory(modDir, 'data');
    if (dataDir == null) return false;

    for (entry in listDirectory(dataDir))
    {
      var songDir:Null<String> = childDirectory(dataDir, entry);
      if (songDir == null) continue;

      for (name in listDirectory(songDir))
      {
        var lowered:String = name.toLowerCase();
        if (!lowered.endsWith('.json')) continue;
        // V-Slice's own chart name, and the side files a Psych song folder may also hold.
        if (lowered.endsWith('-chart.json')) continue;
        if (lowered == 'events.json' || lowered == 'dialogue.json') continue;
        if (lowered == 'meta.json' || lowered == 'credits.json') continue;
        return true;
      }
    }
    #end

    return false;
  }

  /* ===================== filesystem helpers ===================== */

  /**
   * Absolute path of a file directly inside one mod folder, or `null` when it is missing.
   */
  public static function fileIn(dirName:String, relative:String):Null<String>
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null || dirName == null || dirName.length == 0 || relative == null || relative.length == 0) return null;

    var candidate:String = Path.join([root, dirName, relative]);
    return (sys.FileSystem.exists(candidate) && !sys.FileSystem.isDirectory(candidate)) ? candidate : null;
    #else
    return null;
    #end
  }

  /**
   * Resolve one child folder of `parent`, matching the name case-insensitively.
   *
   * Mods are authored on Windows and played on Android, where the filesystem is case sensitive, so
   * `Characters/` has to be found when Psych wrote `characters/`.
   *
   * @return The absolute path, or `null` when there is no such folder.
   */
  static function childDirectory(parent:String, name:String):Null<String>
  {
    #if sys
    var lowered:String = name.toLowerCase();

    for (entry in listDirectory(parent))
    {
      if (entry.toLowerCase() != lowered) continue;

      var candidate:String = Path.join([parent, entry]);
      if (!sys.FileSystem.isDirectory(candidate)) continue;

      return candidate;
    }
    #end

    return null;
  }

  /**
   * A folder listing which never throws, so a permission error cannot escape into a scan.
   */
  static function listDirectory(dir:String):Array<String>
  {
    #if sys
    try
    {
      return sys.FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic)
    {
      return [];
    }
    #else
    return [];
    #end
  }

  /**
   * Whether a folder holds at least one file with the given lower-case ending.
   */
  static function hasFileEndingWith(dir:String, suffix:String):Bool
  {
    for (name in listDirectory(dir))
    {
      if (name.toLowerCase().endsWith(suffix)) return true;
    }

    return false;
  }

  static function readFirstBytes(dirName:String, fileNames:Array<String>):Null<haxe.io.Bytes>  {
    #if sys
    for (fileName in fileNames)
    {
      var path:Null<String> = fileIn(dirName, fileName);
      if (path == null) continue;

      try
      {
        return sys.io.File.getBytes(path);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[ModRegistry] Could not read $fileName for mod "$dirName": $e');
      }
    }
    #end

    return null;
  }

  /**
   * 读取（并缓存）一个 mod 的菜单图标原始字节。
   *
   * 以前这一步在启动扫描里对每个 mod 都做一遍：五十个 mod 就是五十张 `pack.png` 从闪存里读出来，
   * 安卓上几十上百 MB 的读取全压在进入标题页之前。现在启动只解析元数据 JSON，图标等 mod 菜单
   * 真正要显示时才读，读完按目录名缓存。
   *
   * @param dirName The directory name inside `mods/`.
   * @return The PNG bytes, or `null` when the mod ships no icon.
   */
  public static function iconBytesOf(dirName:Null<String>):Null<haxe.io.Bytes>
  {
    #if sys
    if (dirName == null || dirName.length == 0) return null;
    if (_iconCache.exists(dirName)) return _iconCache.get(dirName);

    var info:Null<ModInfo> = get(dirName);
    var result:Null<haxe.io.Bytes> = null;

    if (info != null)
    {
      result = info.format == ModFormat.Psych ? readFirstBytes(dirName, ['pack.png', 'pack-pixel.png']) : readFirstBytes(dirName, ['_polymod_icon.png']);
    }

    _iconCache.set(dirName, result);
    return result;
    #else
    return null;
    #end
  }

  /**
   * Read a JSON file, optionally with Psych's tolerance for comments and trailing commas.
   *
   * `pack.json` is parsed leniently because Psych itself parses it with `tjson.TJSON`; a strict
   * parser would reject files that work in Psych and silently fall back to the folder name.
   * `_polymod_meta.json` is strict JSON written by V-Slice tooling, so it is read strictly.
   *
   * @param path Absolute path of the file.
   * @param tolerant Whether to accept Psych's JSON shorthand.
   */
  static function readJson(path:String, tolerant:Bool = false):Null<Dynamic>
  {
    #if sys
    try
    {
      var text:String = sys.io.File.getContent(path);
      if (text == null) return null;

      // A UTF-8 BOM makes every strict parser fail on the first character.
      if (text.length > 0 && StringTools.fastCodeAt(text, 0) == 0xFEFF) text = text.substr(1);
      if (StringTools.trim(text).length == 0) return null;

      return tolerant ? PsychJson.parse(text) : Json.parse(text);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[ModRegistry] Could not parse "$path": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /* ===================== metadata field readers ===================== */

  static function readString(raw:Null<Dynamic>, field:String, fallback:String):String
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;

    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;

    var text:String = Std.string(value);
    return text.length > 0 ? text : fallback;
  }

  static function readStringList(raw:Null<Dynamic>, field:String):Array<String>
  {
    var result:Array<String> = [];
    if (raw == null) return result;

    var value:Dynamic = Reflect.field(raw, field);
    if (value == null || !Std.isOfType(value, Array)) return result;

    for (item in (value:Array<Dynamic>))
    {
      if (item == null) continue;
      var text:String = Std.string(item);
      if (text != null && text.length > 0 && text != 'null') result.push(text);
    }
    return result;
  }

  static function readBool(raw:Null<Dynamic>, field:String, fallback:Bool):Bool
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;
    return Reflect.field(raw, field) == true;
  }

  /**
   * V-Slice metadata stores authors in `contributors`, and older files in `author`.
   */
  static function readContributors(meta:Null<Dynamic>):String
  {
    if (meta == null) return '';

    if (Reflect.hasField(meta, 'contributors'))
    {
      var contributors:Dynamic = Reflect.field(meta, 'contributors');
      if (contributors != null && Std.isOfType(contributors, Array))
      {
        var names:Array<String> = [];
        for (contributor in (cast contributors : Array<Dynamic>))
        {
          if (contributor == null) continue;
          var name:Null<Dynamic> = Reflect.field(contributor, 'name');
          if (name == null) continue;
          var text:String = Std.string(name);
          if (text.length > 0) names.push(text);
        }

        if (names.length > 0) return names.join('，');
      }
    }

    return readString(meta, 'author', '');
  }

  static function readDependencies(meta:Null<Dynamic>):String
  {
    if (meta == null) return '';

    var parts:Array<String> = [];

    var required:Array<String> = formatDependencyMap(Reflect.field(meta, 'dependencies'));
    if (required.length > 0) parts.push('依赖：' + required.join('，'));

    var optional:Array<String> = formatDependencyMap(Reflect.field(meta, 'optional_dependencies'));
    if (optional.length > 0) parts.push('可选依赖：' + optional.join('，'));

    return parts.join('\n');
  }

  static function formatDependencyMap(raw:Null<Dynamic>):Array<String>
  {
    var result:Array<String> = [];
    if (raw == null) return result;

    // Metadata writes dependencies as `{ "mod-id": "version-rule" }`.
    var names:Array<String> = Reflect.fields(raw);
    for (name in names)
    {
      var rule:Null<Dynamic> = Reflect.field(raw, name);
      var text:String = rule == null ? '' : Std.string(rule);
      result.push(text.length > 0 ? '$name $text' : name);
    }

    return result;
  }

  /**
   * Mods ship descriptions long enough to run underneath the details panel, so trim them.
   */
  static function trimDescription(description:Null<String>):String
  {
    if (description == null || description.length == 0) return '该 MOD 没有提供描述。';

    final MAX_LENGTH:Int = 320;
    if (description.length > MAX_LENGTH) description = description.substr(0, MAX_LENGTH).trim() + '…';

    return description;
  }
}

/**
 * One line of `modsList.txt`.
 *
 * Declared after the class so the class doc comment above stays attached to `ModRegistry`.
 */
typedef ModListEntry =
{
  /** Directory name inside `mods/`. */
  var dirName:String;

  /** `|1` (or no marker at all) is enabled, `|0` is disabled. */
  var enabled:Bool;
}
