package funkin.modding;

import haxe.io.Path;

/**
 * How much of each kind of content one installed mod ships.
 *
 * Every field is a file (or folder) count, never a list: the mods menu only needs "这个 MOD 有什么",
 * and keeping counts means a mod with 400 charts costs four bytes here instead of 400 strings.
 */
typedef ModContentCounts =
{
  /** Week / level folders: Psych `weeks/`, Codename `data/weeks/weeks/`, V-Slice `data/levels/`. */
  var weeks:Int;

  /** Song folders which hold at least one chart. */
  var songs:Int;

  /** Individual chart files across every difficulty. */
  var charts:Int;

  /** Playable characters: Psych `characters/*.json`, Codename `data/characters/*.xml`. */
  var characters:Int;

  /**
   * Codename's story-menu props (`data/weeks/characters/*.xml`).
   *
   * Kept apart from {@link characters} because they are decorations for the week card, not
   * characters a chart can cast - counting them together made a mod look like it had twice as many
   * characters as it does.
   */
  var weekCharacters:Int;

  /** Stages: Psych `stages/*.json`, Codename `data/stages/*.xml`. */
  var stages:Int;

  /** Scripts of either kind (`.lua` for Psych, `.hx`/`.hscript` for Codename). */
  var scripts:Int;

  /** Custom event scripts. */
  var events:Int;

  /** Custom note-type scripts. */
  var noteTypes:Int;

  /** Stage shaders. */
  var shaders:Int;

  /** Song dialogue files (Psych `data/<song>/dialogue.json`). */
  var dialogues:Int;

  /** Cutscene videos. */
  var videos:Int;
}

/**
 * What is actually inside a mod folder, for every supported engine.
 *
 * `ModRegistry` answers *"which engine made this folder"*; this class answers *"and what did it
 * put in there"*. The two questions were previously answered together, badly: the mods menu had a
 * `psychContent()` helper which only knew Psych's folder names, so every Codename mod showed
 * "未发现 scripts/ 或 custom_events/ 等文件夹" no matter what it shipped. Recognising a mod format
 * without recognising its content is only half of "支持这个模组" - the player still cannot tell
 * whether the folder they dropped in was read at all.
 *
 * The three layouts overlap but do not match:
 *
 * | content | Psych | Codename | V-Slice |
 * |---|---|---|---|
 * | weeks | `weeks/*.json` | `data/weeks/weeks/*.xml` | `data/levels/*.json` |
 * | charts | `data/<song>/<song>-<diff>.json` | `songs/<id>/charts/<diff>.json` | `data/songs/<id>/<id>-chart.json` |
 * | characters | `characters/*.json` | `data/characters/*.xml` | `data/characters/*.json` |
 * | stages | `stages/*.json` | `data/stages/*.xml` | `data/stages/*.json` |
 * | scripts | `scripts/*.lua` | `data/global/`, `data/scripts/`, `songs/<id>/scripts/` | `data/scripts/*.hx` |
 *
 * ## Cost
 *
 * Counting is `readDirectory` per folder, never per file: one listing of the mod root, then one per
 * folder that is actually looked at. A mod with 60 songs costs 60 listings the first time its entry
 * is selected in the mods menu, and zero afterwards - {@link of} caches per directory name.
 *
 * Everything is `#if sys`; on a target without a filesystem every count is zero.
 *
 * @see ModRegistry for the format verdict this class branches on.
 */
class ModContent
{
  /** Per-mod counts, keyed by directory name. Cleared by {@link refresh}. */
  static var _cache:Map<String, ModContentCounts> = [];

  /** Script extensions a Codename mod may use, with the leading dot. See {@link scriptExtensions}. */
  static var _scriptExtensions:Null<Array<String>> = null;

  /** Extension of the Lua scripts Psych runs (`scripts/`, `custom_events/`, `custom_notetypes/`). */
  static final PSYCH_SCRIPT_EXTENSION:String = '.lua';

  /**
   * Extensions Codename would run as a script, read from `HScriptScriptManager.EXTENSIONS`.
   *
   * Derived rather than duplicated on purpose: this counter and the script manager must agree about
   * what a script is, or a mod shipping `.hxc` would be listed as "0 脚本" while its scripts run.
   * Resolved lazily because the manager's array is initialized by *its* static initialiser, and a
   * cross-class `static final` reference in our own initialiser has an ordering dependency.
   */
  static function scriptExtensions():Array<String>
  {
    var cached:Null<Array<String>> = _scriptExtensions;
    if (cached != null) return cached;

    cached = [for (extension in funkin.modding.script.HScriptScriptManager.EXTENSIONS) '.' + extension];
    _scriptExtensions = cached;
    return cached;
  }

  /**
   * Counts for one mod, cached.
   *
   * @param dirName The directory name inside `mods/`.
   * @return The counts; all zero when the folder is missing or of an unknown format.
   */
  public static function of(dirName:Null<String>):ModContentCounts
  {
    if (dirName == null || dirName.length == 0) return zero();

    var cached:Null<ModContentCounts> = _cache.get(dirName);
    if (cached != null) return cached;

    var counts:ModContentCounts = count(dirName);
    _cache.set(dirName, counts);
    return counts;
  }

  /**
   * Forget every cached count, so a mod installed while the game runs is inventoried again.
   *
   * Called from `ModRegistry.refresh()`, which is the one place that already documents itself as
   * "forget what we know about `mods/`".
   */
  public static function refresh():Void
  {
    _cache = [];
  }

  /**
   * One human-readable line describing a mod's content, for the mods menu's detail panel.
   *
   * Written for the player, not for a log: it says 周目 / 曲目 / 谱面 rather than `weeks` /
   * `levels`, because the panel is where someone works out why their mod "does nothing".
   *
   * @param dirName The directory name inside `mods/`.
   * @return A comma-separated summary, or a hint when nothing was recognised.
   */
  public static function describe(dirName:Null<String>):String
  {
    var counts:ModContentCounts = of(dirName);

    var parts:Array<String> = [];
    if (counts.weeks > 0) parts.push('周目 ' + counts.weeks);
    if (counts.songs > 0) parts.push('曲目 ' + counts.songs);
    if (counts.charts > 0) parts.push('谱面 ' + counts.charts);
    if (counts.characters > 0) parts.push('角色 ' + counts.characters);
    if (counts.weekCharacters > 0) parts.push('周目立绘 ' + counts.weekCharacters);
    if (counts.stages > 0) parts.push('场景 ' + counts.stages);
    if (counts.scripts > 0) parts.push('脚本 ' + counts.scripts);
    if (counts.events > 0) parts.push('自定义事件 ' + counts.events);
    if (counts.noteTypes > 0) parts.push('自定义音符 ' + counts.noteTypes);
    if (counts.shaders > 0) parts.push('着色器 ' + counts.shaders);
    if (counts.dialogues > 0) parts.push('对话 ' + counts.dialogues);
    if (counts.videos > 0) parts.push('视频 ' + counts.videos);

    if (parts.length == 0)
    {
      return '未发现可识别的内容（周目 / 曲目 / 角色 / 场景 / 脚本都没有）。';
    }

    return parts.join('，');
  }

  /* ===================== dispatch ===================== */

  static function count(dirName:String):ModContentCounts
  {
    var counts:ModContentCounts = zero();

    #if sys
    var info:Null<ModInfo> = ModRegistry.get(dirName);
    if (info == null) return counts;

    var root:Null<String> = ModRegistry.modsRoot();
    if (root == null) return counts;

    var modDir:String = Path.join([root, dirName]);
    if (!isDirectory(modDir)) return counts;

    switch (info.format)
    {
      case ModFormat.Psych:
        countPsych(modDir, counts);
      case ModFormat.Codename:
        countCodename(modDir, counts);
      case ModFormat.VSlice:
        countVSlice(modDir, counts);
      case ModFormat.AssetsMod:
        countAssetsMod(modDir, counts);
      case ModFormat.MicroMod:
        countMicroMod(modDir, counts);
      case ModFormat.BaseGame:
        countBaseGame(modDir, counts);
      default:
        return counts;
    }
    #end

    return counts;
  }

  /* ===================== Psych ===================== */

  /**
   * Psych keeps its content at the mod's root: `weeks/`, `data/`, `characters/`, `stages/`,
   * `scripts/`, `custom_events/`, `custom_notetypes/`, `shaders/`, `videos/`.
   *
   * `data/` is one folder per song and holds that song's charts, its `events.json` and - when it
   * has one - its `dialogue.json`.
   */
  static function countPsych(modDir:String, counts:ModContentCounts):Void
  {
    var rootListing:Array<String> = listDir(modDir);

    counts.weeks = countFiles(childDir(modDir, 'weeks', rootListing), '.json');
    counts.characters = countFiles(childDir(modDir, 'characters', rootListing), '.json');
    counts.stages = countFiles(childDir(modDir, 'stages', rootListing), '.json');
    counts.scripts = countFiles(childDir(modDir, 'scripts', rootListing), PSYCH_SCRIPT_EXTENSION);
    counts.events = countFiles(childDir(modDir, 'custom_events', rootListing), PSYCH_SCRIPT_EXTENSION);
    counts.noteTypes = countFiles(childDir(modDir, 'custom_notetypes', rootListing), PSYCH_SCRIPT_EXTENSION);
    counts.shaders = countFiles(childDir(modDir, 'shaders', rootListing), '');
    counts.videos = countFiles(childDir(modDir, 'videos', rootListing), '');

    var dataDir:Null<String> = childDir(modDir, 'data', rootListing);
    if (dataDir == null) return;

    for (entry in listDir(dataDir))
    {
      var songDir:String = Path.join([dataDir, entry]);
      if (!isDirectory(songDir)) continue;

      var files:Array<String> = listDir(songDir);
      var charts:Int = 0;
      for (name in files)
      {
        var lowered:String = name.toLowerCase();
        if (lowered.endsWith('.json') && lowered != 'events.json' && lowered != 'dialogue.json') charts++;
        if (lowered == 'dialogue.json') counts.dialogues++;
      }

      // A folder of scripts with no chart is still content worth reporting, but it is not a song.
      if (charts > 0) counts.songs++;
      counts.charts += charts;
    }
  }

  /* ===================== Codename ===================== */

  /**
   * Codename spreads a mod over `data/` (weeks, characters, stages, scripts) plus `songs/` (one
   * folder per song, with its charts inside).
   *
   * `data/charts/` is deliberately not counted: Codename itself logs it as deprecated, and it only
   * ever held song scripts, which the script manager already picks up from `songs/<id>/scripts/`.
   */
  static function countCodename(modDir:String, counts:ModContentCounts):Void
  {
    var rootListing:Array<String> = listDir(modDir);

    var weeksDir:Null<String> = childDir(modDir, 'data/weeks/weeks');
    counts.weeks = countFiles(weeksDir, '.xml');

    counts.weekCharacters = countFiles(childDir(modDir, 'data/weeks/characters'), '.xml');
    counts.characters = countFiles(childDir(modDir, 'data/characters'), '.xml');
    counts.stages = countFiles(childDir(modDir, 'data/stages'), '.xml');
    counts.events = countScripts(childDir(modDir, 'data/events'));
    counts.noteTypes = countScripts(childDir(modDir, 'data/notes'));

    counts.scripts = countScripts(childDir(modDir, 'data/global'))
      + countScripts(childDir(modDir, 'data/scripts'))
      + countScripts(childDir(modDir, 'scripts', rootListing))
      + countGlobalScriptFile(childDir(modDir, 'data'));

    var songsDir:Null<String> = childDir(modDir, 'songs', rootListing);
    if (songsDir == null) return;

    for (entry in listDir(songsDir))
    {
      var songDir:String = Path.join([songsDir, entry]);
      if (!isDirectory(songDir)) continue;

      var charts:Int = countFiles(childDir(songDir, 'charts'), '.json');
      // Charts may also sit flat in the song folder (`songs/<id>/hard.json`), which is what ports
      // of Psych mods look like. Only counted when there is no `charts/` folder, so a normal
      // Codename song is not counted twice - `meta.json` is not a chart either way.
      if (charts == 0) charts = countChartsFlat(songDir);

      if (charts > 0) counts.songs++;
      counts.charts += charts;

      // `songs/<曲目>/scripts/` 以及按难度分目录的 `scripts/<难度>/`。
      var scriptDir:Null<String> = childDir(songDir, 'scripts');
      if (scriptDir != null)
      {
        counts.scripts += countScripts(scriptDir);
        for (sub in listDir(scriptDir))
        {
          counts.scripts += countScripts(Path.join([scriptDir, sub]));
        }
      }
    }
  }

  /* ===================== V-Slice ===================== */

  /**
   * V-Slice's own layout, counted for completeness: the mods menu shows one line per mod whatever
   * its format, so it must not fall back to "未知" for the engine's native format.
   */
  static function countVSlice(modDir:String, counts:ModContentCounts):Void
  {
    counts.weeks = countFiles(childDir(modDir, 'data/levels'), '.json');
    counts.characters = countFiles(childDir(modDir, 'data/characters'), '.json');
    counts.stages = countFiles(childDir(modDir, 'data/stages'), '.json');
    counts.scripts = countScripts(childDir(modDir, 'data/scripts'));

    var songsDir:Null<String> = childDir(modDir, 'data/songs');
    if (songsDir == null) return;

    for (entry in listDir(songsDir))
    {
      var songDir:String = Path.join([songsDir, entry]);
      if (!isDirectory(songDir)) continue;

      var charts:Int = 0;
      for (name in listDir(songDir))
      {
        if (name.toLowerCase().endsWith('-chart.json')) charts++;
      }

      if (charts > 0) counts.songs++;
      counts.charts += charts;
    }
  }

  /* ===================== MicroMod ===================== */

  /**
   * MicroMod 的目录是它自己的一套（见 `MICROMOD_GUIDE.md`）：
   *
   * | 内容 | MicroMod |
   * |---|---|
   * | 脚本 | `lua/*.lua` + `hxc/*.{hx,hscript,hsc,hxs,hxc}` |
   * | 着色器 | `shaders/*.frag` `*.glsl` |
   * | 周目 / 角色 / 舞台 | `weeks/` `characters/` `stages/`（与 Psych 同格式） |
   * | 曲目 | `songs/<id>/`（谱面平铺，或 `charts/<diff>.json`） |
   *
   * `api/` 不计入任何一项：它导出的是**函数**，不是可玩内容，出现在「这个模组有什么」
   * 的清单里只会让玩家以为它带了一首歌。
   */
  static function countMicroMod(modDir:String, counts:ModContentCounts):Void
  {
    var rootListing:Array<String> = listDir(modDir);

    counts.weeks = countFiles(childDir(modDir, 'weeks', rootListing), '.json');
    counts.characters = countFiles(childDir(modDir, 'characters', rootListing), '.json');
    counts.stages = countFiles(childDir(modDir, 'stages', rootListing), '.json');

    counts.scripts = countFiles(childDir(modDir, 'lua', rootListing), '.lua')
      + countScripts(childDir(modDir, 'hxc', rootListing));

    var shadersDir:Null<String> = childDir(modDir, 'shaders', rootListing);
    counts.shaders = countFiles(shadersDir, '.frag') + countFiles(shadersDir, '.glsl');

    counts.videos = countFiles(childDir(modDir, 'videos', rootListing), '');

    var songsDir:Null<String> = childDir(modDir, 'songs', rootListing);
    if (songsDir == null) return;

    for (entry in listDir(songsDir))
    {
      var songDir:String = Path.join([songsDir, entry]);
      if (!isDirectory(songDir)) continue;

      var charts:Int = countFiles(childDir(songDir, 'charts'), '.json');
      if (charts == 0) charts = countChartsFlat(songDir);

      if (charts > 0) counts.songs++;
      counts.charts += charts;
    }
  }

  /* ===================== AssetsMod ===================== */

  /**
   * 本引擎的资源扩展包：按约定只装角色（`data/characters` + `shared/images/characters`）。
   *
   * 只统计角色是有意的 —— 包里出现周目/曲目/舞台就说明它把「必需资源」也塞进来了，
   * 那是 `AssetsModHandler.validateInstalledPacks()` 要报的问题，不是应该在菜单里自豪展示的内容。
   */
  static function countAssetsMod(modDir:String, counts:ModContentCounts):Void
  {
    counts.characters = countFiles(childDir(modDir, 'data/characters'), '.json');

    // 有的包会把角色写在 `characters/`（Psych 式根目录）里，兼容一下。
    if (counts.characters == 0) counts.characters = countFiles(childDir(modDir, 'characters'), '.json');
  }

  /**
   * 基础内容包（`basegame.json`）：布局与内置资源一致，只是**一切都相对包根**。
   *
   * 周 = `data/levels/*.json`，曲 = `data/songs/<id>/`（按目录数，不数谱面文件，这样
   * 「一首歌三个难度」显示成 1），角色 / 舞台 / 视频各按自己的目录数。
   */
  static function countBaseGame(modDir:String, counts:ModContentCounts):Void
  {
    counts.weeks = countFiles(childDir(modDir, 'data/levels'), '.json');
    counts.characters = countFiles(childDir(modDir, 'data/characters'), '.json');
    counts.stages = countFiles(childDir(modDir, 'data/stages'), '.json');
    counts.videos = countFiles(childDir(modDir, 'videos'), '');
    counts.songs = countSongFolders(childDir(modDir, 'data/songs'));
  }

  /* ===================== filesystem helpers ===================== */

  /**
   * Number of song folders inside a `songs/` root.
   *
   * 数的是**目录**而不是谱面文件：一首歌三个难度只应算 1 首。
   */
  static function countSongFolders(dir:Null<String>):Int
  {
    #if sys
    if (dir == null) return 0;
    if (!sys.FileSystem.exists(dir) || !sys.FileSystem.isDirectory(dir)) return 0;

    var result:Int = 0;
    for (name in listDir(dir))
    {
      var path:String = haxe.io.Path.join([dir, name]);
      if (sys.FileSystem.isDirectory(path)) result++;
    }
    return result;
    #else
    return 0;
    #end
  }

  /**
   * Count the JSON files directly inside one song folder, ignoring `meta.json` and `events.json`.
   *
   * Used for the Codename layout with no `charts/` sub-folder, where every `<difficulty>.json` sits
   * next to the song's metadata.
   */
  static function countChartsFlat(songDir:String):Int
  {
    var result:Int = 0;

    for (name in listDir(songDir))
    {
      var lowered:String = name.toLowerCase();
      if (!lowered.endsWith('.json')) continue;
      if (lowered == 'meta.json' || lowered == 'events.json' || lowered == 'dialogue.json') continue;
      result++;
    }

    return result;
  }

  /**
   * Count a Codename per-mod global script file (`data/global.<ext>`) in a `data/` folder.
   *
   * `data/global.hx` 不放在子目录里，普通的 `countScripts(dir)` 统计不到它。
   */
  static function countGlobalScriptFile(dataDir:Null<String>):Int
  {
    if (dataDir == null) return 0;

    var result:Int = 0;
    for (name in listDir(dataDir))
    {
      var lowered:String = name.toLowerCase();
      if (!lowered.startsWith('global.')) continue;

      for (extension in scriptExtensions())
      {
        if (!lowered.endsWith(extension)) continue;
        result++;
        break;
      }
    }

    return result;
  }

  /**
   * Count the files inside a folder which Codename would run as a script.
   *
   * The extension list mirrors `HScriptScriptManager.EXTENSIONS`: counting only `.hx` made mods
   * which ship `.hscript` look empty even though the script manager loads them.
   *
   * @param dir The folder, or `null` when it does not exist.
   */
  static function countScripts(dir:Null<String>):Int
  {
    if (dir == null) return 0;

    var result:Int = 0;
    var extensions:Array<String> = scriptExtensions();

    for (name in listDir(dir))
    {
      var lowered:String = name.toLowerCase();
      for (extension in extensions)
      {
        if (!lowered.endsWith(extension)) continue;
        result++;
        break;
      }
    }

    return result;
  }

  /**
   * Count files in a folder which end with the given suffix.
   *
   * @param dir        The folder, or `null` when it does not exist.
   * @param extension  Suffix to accept, lower-case and including the dot. An empty string accepts
   *                   every file, which is what `shaders/` and `videos/` need.
   */
  static function countFiles(dir:Null<String>, extension:String):Int
  {
    if (dir == null) return 0;

    var names:Array<String> = listDir(dir);
    if (names.length == 0) return 0;

    if (extension.length == 0) return names.length;

    var result:Int = 0;
    for (name in names)
    {
      if (name.toLowerCase().endsWith(extension)) result++;
    }

    return result;
  }

  /**
   * Directory listing, case-sensitive on disk but returned as-is.
   *
   * `readDirectory` is the only call here which can throw on a permission error, so every caller
   * gets an empty array instead of an exception escaping into the mods menu.
   */
  static function listDir(dir:Null<String>):Array<String>
  {
    #if sys
    if (dir == null) return [];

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

  static function isDirectory(dir:Null<String>):Bool
  {
    #if sys
    if (dir == null || dir.length == 0) return false;

    return sys.FileSystem.exists(dir) && sys.FileSystem.isDirectory(dir);
    #else
    return false;
    #end
  }

  /**
   * Resolve a nested folder inside a mod, matching every segment case-insensitively.
   *
   * Mods are authored on Windows and played on Android, where the filesystem *is* case sensitive,
   * so `data/Weeks/Weeks` has to be found. `parent` may be given a pre-read listing of the mod root
   * to save the first `readDirectory`.
   */
  static function childDir(parent:Null<String>, relative:String, ?parentListing:Array<String>):Null<String>
  {
    #if sys
    if (parent == null) return null;

    var current:String = parent;
    var listing:Null<Array<String>> = parentListing;

    for (segment in relative.split('/'))
    {
      if (segment.length == 0) continue;

      var names:Array<String> = (listing != null) ? listing : listDir(current);
      listing = null;

      var match:Null<String> = null;
      var lowered:String = segment.toLowerCase();
      for (name in names)
      {
        if (name.toLowerCase() != lowered) continue;

        var candidate:String = Path.join([current, name]);
        if (!sys.FileSystem.isDirectory(candidate)) continue;

        match = name;
        break;
      }

      if (match == null) return null;
      current = Path.join([current, match]);
    }

    return current;
    #else
    return null;
    #end
  }

  static function zero():ModContentCounts
  {
    return {
      weeks: 0,
      songs: 0,
      charts: 0,
      characters: 0,
      weekCharacters: 0,
      stages: 0,
      scripts: 0,
      events: 0,
      noteTypes: 0,
      shaders: 0,
      dialogues: 0,
      videos: 0
    };
  }
}
