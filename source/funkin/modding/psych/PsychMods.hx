package funkin.modding.psych;

import haxe.io.Path;
import funkin.modding.ModRegistry;
import funkin.modding.PolymodHandler;
import funkin.modding.PsychModHandler;

/**
 * Reads files out of the `mods/` folder the way Psych Engine does.
 *
 * Psych and V-Slice put a mod's content in the same places (`scripts/`, `data/`, `images/`,
 * `sounds/`, `stages/`, ...) but *look them up* differently, and the differences are the reason a
 * Psych mod can ship a script or a shader that this engine would otherwise never find:
 *
 * 1. **Content may sit directly in the `mods/` folder.** Psych reads `mods/scripts/*.lua`,
 *    `mods/shaders/`, `mods/data/`, ... as a "shared" mod which every song uses. Those folder
 *    names are exactly the ones Psych keeps in `Mods.ignoreModFolders`, because they are content
 *    rather than mods.
 * 2. **A mod's own folder comes first, then the global mods.** A mod whose `pack.json` sets
 *    `runsGlobally` is loaded for every song, and Psych looks in it before falling back to the
 *    shared folder. That is `Paths.modFolders()` in `source-p/backend/Paths.hx`.
 * 3. **Some lookups return every folder which has the file**, not just the first one, so several
 *    mods can contribute to one mergeable file (`Mods.directoriesWithFile()`).
 * 4. **Disabled mods are not searched at all.** Psych's `modsList.txt` decides that; here the mods
 *    menu writes the same decision into the save file, so a disabled mod's scripts must not run.
 *
 * @see source-p/backend/Mods.hx
 * @see source-p/backend/Paths.hx
 */
@:nullSafety
class PsychMods
{
  /**
   * Folder names which are content rather than mods when they sit in the `mods/` folder.
   *
   * Taken from Psych's `Mods.ignoreModFolders`.
   */
  public static final IGNORE_FOLDERS:Array<String> = [
    'characters', 'custom_events', 'custom_notetypes', 'data', 'songs', 'music', 'sounds', 'shaders', 'videos', 'images', 'stages', 'weeks', 'fonts',
    'scripts', 'stageScripts', 'achievements'
  ];

  /**
   * {@link IGNORE_FOLDERS} as a set.
   *
   * `isContentFolder` is called once per entry of the `mods/` listing (and once per path in
   * `ModRegistry.toDisplayPath`), and the array lookup it used to do was a linear scan with a
   * `StringTools.trim` allocation per call. With a few hundred folders that is tens of thousands of
   * comparisons before the first frame.
   */
  static final CONTENT_FOLDERS:Map<String, Bool> = {
    var map:Map<String, Bool> = [];
    for (name in IGNORE_FOLDERS) map.set(name, true);
    map;
  };

  /**
   * The mod being played, searched before every other one.
   *
   * Psych keeps the same value in `Mods.currentModDirectory`.
   */
  static var _currentMod:String = '';

  static var _globalMods:Null<Array<String>> = null;

  /**
   * Cached results of {@link searchDirs}, keyed by `<current mod>\0<includeOtherMods>`.
   *
   * `searchDirs()` used to rebuild its array - with a `modsRoot()` lookup, a `Path.join` and an
   * `Array.contains` de-duplication per entry - on **every** file lookup. `findFile`, `listFiles`,
   * `correctCase` and `filesNamed` all start there, and the script managers call them once per
   * candidate path per song, so a single song start did thousands of redundant string builds.
   *
   * The cache is keyed by the current mod because that is the only input besides `includeOtherMods`
   * which changes during a session; it is dropped by {@link clearDerivedCache} (i.e. on refresh)
   * and by {@link setCurrentMod} when the value actually changes.
   */
  static var _searchDirs:Map<String, Array<String>> = [];

  /**
   * Drop the cached folder listings, so mods added while the game runs are picked up.
   */
  public static function refresh():Void
  {
    clearDerivedCache();
    ModRegistry.refresh();
  }

  /**
   * Drop only the listings derived from the registry (the `runsGlobally` set).
   *
   * Called by `ModRegistry.refresh()` as well, so a rescan from either side cannot leave this
   * cache pointing at folders that were just re-read. It deliberately does not call back into the
   * registry, or the two refreshes would recurse forever.
   */
  public static function clearDerivedCache():Void
  {
    _globalMods = null;
    _searchDirs = [];
  }

  /**
   * The absolute path of the folder which holds every installed mod.
   */
  public static function modsRoot():Null<String>
  {
    return ModRegistry.modsRoot();
  }

  /**
   * The absolute path of `mods/<key>`, or of the mods folder itself when `key` is empty.
   */
  public static function mods(key:String = ''):Null<String>
  {
    var root:Null<String> = modsRoot();
    if (root == null) return null;

    var trimmed:String = key == null ? '' : StringTools.trim(key);
    if (trimmed.length == 0) return root;

    return Path.join([root, trimmed]);
  }

  /**
   * Whether the name is one of the content folders Psych keeps at the `mods/` root.
   */
  public static function isContentFolder(name:Null<String>):Bool
  {
    if (name == null) return true;
    return CONTENT_FOLDERS.exists(StringTools.trim(name).toLowerCase());
  }

  /**
   * The directory names of every mod installed, in name order.
   *
   * Content folders and dot-folders are skipped; both mod formats are included, because a Psych
   * mod's assets are loaded by Polymod exactly like a V-Slice mod's. Which format each one uses is
   * decided once, by `ModRegistry`.
   */
  public static function installedDirs():Array<String>
  {
    return ModRegistry.installedDirs();
  }

  /**
   * The **Psych** mods the player has enabled, in load order.
   *
   * Only `pack.json` folders are returned: a V-Slice mod's `scripts/`, `data/` or `weeks/` folders
   * belong to Polymod and must never be read as Psych content. The enable/disable decision itself
   * comes from `ModRegistry.isEnabled()`, so both systems always agree about it.
   *
   * @see ModRegistry#enabledPsychDirs
   */
  public static function enabledDirs():Array<String>
  {
    return ModRegistry.enabledPsychDirs();
  }

  /**
   * Whether the mod is enabled right now.
   */
  public static function isEnabled(dir:Null<String>):Bool
  {
    return ModRegistry.isEnabled(dir);
  }

  /**
   * The mod the game is currently playing from, which Psych searches first.
   */
  public static function currentMod():String
  {
    return _currentMod;
  }

  /**
   * Set the mod which is being played.
   *
   * @param dir The directory name inside `mods/`, or `null`/`''` when the song is not from a mod.
   */
  public static function setCurrentMod(dir:Null<String>):Void
  {
    var next:String = dir == null ? '' : StringTools.trim(dir);
    if (next == _currentMod) return;

    _currentMod = next;
    // `searchDirs()` puts the current mod first, so its cached answer is stale now.
    _searchDirs = [];
  }

  /**
   * Work out which mod a song belongs to and make it the current one.
   *
   * Psych songs know their mod; V-Slice songs do not. A base V-Slice song must RESET the current
   * mod to '' - keeping the previous value made every base song inherit the last played Psych
   * mod's identity, so that mod's global `scripts/*.lua` (visualizers, HUD restyles, ...) ran
   * inside songs they were never written for. Psych resets the same way: its `FreeplayState`
   * sets `currentModDirectory` from the song's folder, which is `''` for base songs.
   *
   * @param songId The song being played.
   * @return The mod the song came from, or `''`.
   */
  public static function applyCurrentModForSong(songId:Null<String>):String
  {
    if (songId == null || songId.length == 0)
    {
      setCurrentMod('');
      return '';
    }

    var song:Null<PsychModHandler.PsychSong> = PsychModHandler.psychSongs.get(songId);
    if (song != null && song.modFolder != null && song.modFolder.length > 0)
    {
      setCurrentMod(song.modFolder);
    }
    else
    {
      // Not a Psych mod song (base week / V-Slice mod song): no mod owns it.
      setCurrentMod('');
    }

    return currentMod();
  }

  /* ===================== globals ===================== */
  /**
   * Every enabled mod whose `pack.json` sets `runsGlobally`.
   *
   * Psych runs those mods' `scripts/` for every song, so their content is searched before the
   * shared `mods/` folder.
   */
  public static function globalDirs():Array<String>
  {
    var cached:Null<Array<String>> = _globalMods;
    if (cached != null) return cached;

    var result:Array<String> = [];

    for (dir in enabledDirs())
    {
      var pack:Null<PsychModHandler.PsychPack> = PsychModHandler.readPack(dir);
      if (pack != null && pack.runsGlobally) result.push(dir);
    }

    _globalMods = result;
    return result;
  }

  /**
   * The directories Psych scans for global `scripts/` files, in its load order.
   *
   * This mirrors `Mods.directoriesWithFile(shared, 'scripts/')` in
   * `source-p/backend/Mods.hx`: the `runsGlobally` mods first, then the shared `mods/` folder,
   * and the mod being played last. Other enabled mods are absent on purpose - their global
   * scripts must not run inside another mod's song.
   */
  public static function globalScriptDirs():Array<String>
  {
    var result:Array<String> = [];

    var root:Null<String> = modsRoot();
    if (root == null) return result;

    for (dir in globalDirs())
    {
      var candidate:String = Path.join([root, dir]);
      if (!result.contains(candidate)) result.push(candidate);
    }

    result.push(root);

    // The mod being played must also be scanned for global `scripts/`, even when it is not in the
    // enabled-mod whitelist. Psych always runs the current mod's global scripts, and the same
    // `isEnabled` gate on `searchDirs()` would otherwise silently drop them too. Only `runsGlobally`
    // mods and the current mod are ever added here, so no other mod's scripts can pollute the song.
    var current:String = currentMod();
    if (current.length > 0)
    {
      var candidate:String = Path.join([root, current]);
      if (!result.contains(candidate)) result.push(candidate);
    }

    return result;
  }

  /* ===================== lookup ===================== */
  /**
   * The folders to search for a mod-relative path, in priority order.
   *
   * This is `Paths.modFolders()`: the current mod, then the global mods, then the shared `mods/`
   * folder. Every entry is a directory, whether or not the file exists.
   *
   * **Format isolation**: only Psych mods are searched. `enabledDirs()` comes from
   * `ModRegistry.enabledPsychDirs()`, so a V-Slice mod's `scripts/`, `weeks/` and `data/` folders
   * are never read as Psych content - that is Polymod's half of the folder. The one exception is
   * the current mod, which may be a V-Slice mod: a Psych song's audio and its own assets still
   * live inside it, and `applyCurrentModForSong()` only sets it to the mod which owns the song.
   *
   * Other *enabled* mods are deliberately NOT searched either: Psych never looks inside them
   * (`source-p/backend/Paths.hx` `modFolders` only knows the current mod, `runsGlobally` mods and
   * the shared folder), and searching them made mod A's `stages/` and `scripts/` show up while
   * mod B's song was playing - one mod's Lua "polluting" another song. `includeOtherMods` stays
   * for callers which explicitly enumerate every enabled Psych mod.
   *
   * @param includeOtherMods Whether to append the remaining enabled mods as a last resort.
   * @return The candidate directories, in search order. **The array is cached and shared** - copy
   *         it before modifying, or the next caller sees the modification.
   */
  public static function searchDirs(includeOtherMods:Bool = false):Array<String>
  {
    var cacheKey:String = _currentMod + (includeOtherMods ? '\u0000all' : '\u0000default');

    var cached:Null<Array<String>> = _searchDirs.get(cacheKey);
    if (cached != null) return cached;

    var result:Array<String> = [];

    var root:Null<String> = modsRoot();
    if (root == null) return result;

    // The mod the current song was loaded from must always be searchable, even when it is not
    // in the enabled-mod whitelist. Psych's `Paths.modFolders()` always prepends
    // `currentModDirectory`, so a song's own scripts (for example `data/<song>/*.lua`, which only
    // exist inside that mod's folder) would otherwise never resolve: the chart still loads because
    // `findChartPath` reads the file directly, but every Lua in `data/<song>/` is silently skipped.
    // `applyCurrentModForSong()` sets this value for the song being played, so it is always the
    // right mod to search first.
    var current:String = currentMod();
    if (current.length > 0) result.push(Path.join([root, current]));

    for (dir in globalDirs())
    {
      var candidate:String = Path.join([root, dir]);
      if (!result.contains(candidate)) result.push(candidate);
    }

    result.push(root);

    // Codename 模组的 HScript 布局：即使它不是当前歌曲所属模组，也要能被
    // `HScriptScriptManager` 的 `listFiles` / `filesNamed` 找到（例如每模组一份的
    // `data/global.hx`，以及 `songs/<曲目>/scripts` 的候选目录）。放在共享根之后、
    // Psych 其它模组之前，Codename 自己的资源仍然优先于共享层。
    for (dir in ModRegistry.enabledCodenameDirs())
    {
      var candidate:String = Path.join([root, dir]);
      if (!result.contains(candidate)) result.push(candidate);
    }

    if (includeOtherMods)
    {
      for (dir in enabledDirs())
      {
        var candidate:String = Path.join([root, dir]);
        if (!result.contains(candidate)) result.push(candidate);
      }
    }

    // MicroMod 的目录也参与文件查找：它和 Psych 的**识别**互相独立，但它的
    // `lua/` `images/` `characters/` `stages/` `shaders/` 必须能被通用加载器看到，
    // 否则那些目录形同不存在（`findFile` / `correctCase` / `filesNamed` 全都走这里）。
    //
    // 放在最后：MicroMod 是「一个模组只做一件事」的轻量格式，同名资源仍然应该让 Psych
    // 模组与 `mods/` 共享目录优先，MicroMod 只负责补齐别人没有的文件。
    for (microDir in funkin.modding.micromod.MicroModHandler.rootDirs())
    {
      if (!result.contains(microDir)) result.push(microDir);
    }

    _searchDirs.set(cacheKey, result);
    return result;
  }

  /**
   * Find one file among the mods, using Psych's search order.
   *
   * @param relative The path inside a mod, with forward slashes.
   * @param alsoSharedLayout Also accept V-Slice's `shared/<relative>` layout, which is where a
   *        mod keeps its Polymod assets.
   * @return The absolute path, or `null` when no folder has the file.
   */
  public static function findFile(relative:String, alsoSharedLayout:Bool = false):Null<String>
  {
    if (relative == null || relative.length == 0) return null;

    #if sys
    var prefixes:Array<String> = alsoSharedLayout ? ['', 'shared/'] : [''];

    for (dir in searchDirs())
    {
      for (prefix in prefixes)
      {
        var candidate:String = Path.join([dir, prefix + relative]);
        if (sys.FileSystem.exists(candidate) && !sys.FileSystem.isDirectory(candidate)) return candidate;
      }
    }
    #end

    return null;
  }

  /** Cache for {@link correctCase}, keyed by the lowercased relative path. */
  static final caseFixCache:Map<String, Null<String>> = new Map<String, Null<String>>();

  /**
   * Rewrite `relative` so every segment matches the case that actually exists on disk under the
   * mods, or `null` when no file matches even case-insensitively.
   *
   * Psych resolves images through `FileSystem.exists`, which is case-insensitive on Windows, so
   * mods routinely reference `Sus/cargo/...` while shipping `sus/cargo/...`. Our asset lookup is
   * exact-case and would report those files as missing ("贴图没正常加载").
   */
  public static function correctCase(relative:String):Null<String>
  {
    if (relative == null) return null;
    var key:String = relative.toLowerCase();
    if (key.length == 0) return null;
    if (caseFixCache.exists(key)) return caseFixCache.get(key);

    var result:Null<String> = null;
    #if sys
    var segments:Array<String> = relative.split('\\').join('/').split('/');
    for (dir in searchDirs())
    {
      var current:String = dir;
      var parts:Array<String> = [];
      var matched:Bool = true;
      for (seg in segments)
      {
        if (seg.length == 0) continue;
        var hit:Null<String> = null;
        try
        {
          if (sys.FileSystem.exists(current) && sys.FileSystem.isDirectory(current))
          {
            for (name in sys.FileSystem.readDirectory(current))
            {
              if (name.toLowerCase() == seg.toLowerCase())
              {
                hit = name;
                break;
              }
            }
          }
        }
        catch (e:Dynamic) {}
        if (hit == null)
        {
          matched = false;
          break;
        }
        parts.push(hit);
        current = Path.join([current, hit]);
      }
      if (matched && parts.length > 0)
      {
        result = parts.join('/');
        break;
      }
    }
    #end

    caseFixCache.set(key, result);
    return result;
  }

  /**
   * The real name of a mod-relative *folder*, as it is spelled on disk.
   *
   * Song script folders are named after Psych's `formatToSongPath` (`data/too-slow-(noimix)/`),
   * while the id V-Slice uses for the same song goes through `slugify` and drops the punctuation.
   * Rather than guessing the spelling, look the folder up case-insensitively and hand back the
   * name that actually exists, so `data/<name>` can be read afterwards.
   *
   * @param relative The folder path inside a mod, for example `data/too-slow`.
   * @return The folder name to use (`too-slow`), or `null` when no mod has such a folder.
   */
  public static function findDirectoryName(relative:String):Null<String>
  {
    if (relative == null || relative.length == 0) return null;

    var segments:Array<String> = relative.split('\\').join('/').split('/').filter(function(seg:String):Bool return seg.length > 0);

    #if sys
    for (dir in searchDirs())
    {
      var current:String = dir;
      var leaf:Null<String> = null;
      var matched:Bool = true;

      for (seg in segments)
      {
        leaf = null;
        try
        {
          if (!sys.FileSystem.exists(current) || !sys.FileSystem.isDirectory(current))
          {
            matched = false;
            break;
          }

          for (name in sys.FileSystem.readDirectory(current))
          {
            if (name.toLowerCase() != seg.toLowerCase()) continue;
            var candidate:String = Path.join([current, name]);
            if (!sys.FileSystem.isDirectory(candidate)) continue;
            leaf = name;
            break;
          }
        }
        catch (e:Dynamic)
        {
          matched = false;
          break;
        }

        if (leaf == null)
        {
          matched = false;
          break;
        }
        current = Path.join([current, leaf]);
      }

      if (matched && leaf != null) return leaf;
    }
    #end

    return null;
  }

  /**
   * Every mod folder which holds the given file.
   *
   * Psych uses this when several mods may each contribute to one file
   * (`Mods.directoriesWithFile`), for example a song folder full of scripts.
   *
   * @param relative The path inside a mod.
   * @return The absolute paths which exist, in search order and without duplicates.
   */
  public static function filesNamed(relative:String):Array<String>
  {
    var result:Array<String> = [];
    if (relative == null || relative.length == 0) return result;

    #if sys
    for (dir in searchDirs())
    {
      var candidate:String = Path.join([dir, relative]);
      if (!sys.FileSystem.exists(candidate) || sys.FileSystem.isDirectory(candidate)) continue;
      if (result.contains(candidate)) continue;

      result.push(candidate);
    }
    #end

    return result;
  }

  /**
   * The names of the files inside a mod-relative folder, from every folder which has it.
   *
   * @param relative The folder, for example `custom_events`.
   * @param extension Only names ending with this extension are returned (case-insensitive).
   * @param alsoSharedLayout Also accept V-Slice's `shared/<relative>` layout.
   * @param dirs Folders to scan instead of {@link searchDirs}, used when Psych itself scans a
   *        different folder set (the global `scripts/` scan is one).
   */
  public static function listFiles(relative:String, extension:String = '', alsoSharedLayout:Bool = false, ?dirs:Null<Array<String>>):Array<String>
  {
    var result:Array<String> = [];
    if (relative == null || relative.length == 0) return result;

    #if sys
    var prefixes:Array<String> = alsoSharedLayout ? ['', 'shared/'] : [''];

    // MicroMod 的目录已在 {@link searchDirs} 里追加，这里不再单独 push：
    // `searchDirs()` 返回的是**缓存数组**，往里 push 会把 MicroMod 永久写进搜索顺序，
    // 之后即使 mods 刷新也清不掉（每次 refresh 前都会重复累积）。
    var searchList:Array<String> = (dirs != null) ? dirs : searchDirs();

    for (dir in searchList)
    {
      for (prefix in prefixes)
      {
        var folder:String = Path.join([dir, prefix + relative]);
        if (!sys.FileSystem.exists(folder) || !sys.FileSystem.isDirectory(folder)) continue;

        var names:Array<String> = [];
        try
        {
          names = sys.FileSystem.readDirectory(folder);
        }
        catch (e:Dynamic)
        {
          continue;
        }

        for (name in names)
        {
          if (name == null || name.length == 0) continue;
          if (extension.length > 0 && !name.toLowerCase().endsWith(extension.toLowerCase())) continue;
          if (result.contains(name)) continue;

          result.push(name);
        }
      }
    }
    #end

    return result;
  }

  /**
   * Read a mod file as text, from a mod-relative path.
   *
   * @param relative The path inside a mod.
   * @param alsoSharedLayout Also accept V-Slice's `shared/<relative>` layout, which is where a
   *        mod keeps its Polymod assets.
   * @return The contents, or `null` when no mod has the file or it cannot be read.
   */
  public static function readText(relative:String, alsoSharedLayout:Bool = false):Null<String>
  {
    var path:Null<String> = findFile(relative, alsoSharedLayout);
    if (path == null) return null;

    #if sys
    try
    {
      var text:String = sys.io.File.getContent(path);
      // 文本资源的统一入口：BOM 在这里剥一次，往下的 Lua / GLSL / JSON 读者都不用各自防。
      // GLSL 尤其敏感 —— `#pragma header` 前面藏一个 U+FEFF，OpenFL 的着色器预处理会当场失败。
      if (text.length > 0 && text.charCodeAt(0) == 0xFEFF) text = text.substr(1);
      return text;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychMods] Could not read "$relative": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * The number of files with the given extension in a mod-relative folder.
   *
   * Used by the mods menu to show what a mod actually contributes.
   */
  public static function countFiles(relative:String, extension:String = ''):Int
  {
    return listFiles(relative, extension).length;
  }

  /* ===================== one mod at a time ===================== */
  /**
   * The absolute path of a file inside one specific mod, whatever layout it uses.
   *
   * @param dirName The directory name inside `mods/`.
   * @param relative The path inside the mod.
   * @return The path when it exists, or `null`.
   */
  public static function fileInMod(dirName:String, relative:String):Null<String>
  {
    if (dirName == null || dirName.length == 0 || relative == null || relative.length == 0) return null;

    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return null;

    var folder:String = Path.join([root, dirName]);
    for (prefix in ['', 'shared/'])
    {
      var candidate:String = Path.join([folder, prefix + relative]);
      if (sys.FileSystem.exists(candidate) && !sys.FileSystem.isDirectory(candidate)) return candidate;
    }
    #end

    return null;
  }

  /**
   * Read a file out of one specific mod.
   *
   * @param dirName The directory name inside `mods/`.
   * @param relative The path inside the mod.
   * @return The contents, or `null` when the file is missing or unreadable.
   */
  public static function readBytesInMod(dirName:String, relative:String):Null<haxe.io.Bytes>
  {
    var path:Null<String> = fileInMod(dirName, relative);
    if (path == null) return null;

    #if sys
    try
    {
      return sys.io.File.getBytes(path);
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
   * The names of the files in one folder of one specific mod, in both layouts.
   *
   * A Psych mod keeps its content at the mod's root (`scripts/`, `shaders/`) while a repacked one
   * may keep it under `shared/`, so both are accepted, and a name appearing in both is reported
   * once.
   *
   * @param dirName The directory name inside `mods/`.
   * @param relative The folder inside the mod, for example `custom_events`.
   * @param extension Only names ending with this extension are returned (case-insensitive).
   */
  public static function listInMod(dirName:String, relative:String, extension:String = ''):Array<String>
  {
    var result:Array<String> = [];

    #if sys
    if (dirName == null || dirName.length == 0 || relative == null || relative.length == 0) return result;

    var root:Null<String> = modsRoot();
    if (root == null) return result;

    for (prefix in ['', 'shared/'])
    {
      var folder:String = Path.join([root, dirName, prefix + relative]);
      if (!sys.FileSystem.exists(folder) || !sys.FileSystem.isDirectory(folder)) continue;

      var names:Array<String> = [];
      try
      {
        names = sys.FileSystem.readDirectory(folder);
      }
      catch (e:Dynamic)
      {
        continue;
      }

      for (name in names)
      {
        if (name == null || name.length == 0) continue;
        if (extension.length > 0 && !name.toLowerCase().endsWith(extension.toLowerCase())) continue;
        if (result.contains(name)) continue;

        result.push(name);
      }
    }
    #end

    return result;
  }

  /**
   * Count the files of one kind inside one specific mod, for the mods menu.
   *
   * @param dirName The directory name inside `mods/`.
   * @param relative The folder inside the mod, for example `custom_events`.
   * @param extension The extension to count, including the dot.
   */
  public static function countInMod(dirName:String, relative:String, extension:String = ''):Int
  {
    return listInMod(dirName, relative, extension).length;
  }
}
