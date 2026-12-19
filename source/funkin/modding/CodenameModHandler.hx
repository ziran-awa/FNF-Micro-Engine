package funkin.modding;

import haxe.Json;
import haxe.io.Path;
import haxe.ds.Either;
import funkin.data.animation.AnimationData;
import funkin.data.character.CharacterData;
import funkin.data.stage.StageData;
import funkin.data.stage.StageData.StageDataCharacter;
import funkin.data.stage.StageData.StageDataProp;
import funkin.modding.PsychModHandler.PsychWeek;
import funkin.modding.PsychModHandler.PsychWeekSong;
import modformat.ChartFormats;
import modformat.CodenameCharacterXml;
import modformat.CodenameStageXml;

/**
 * Support for Codename Engine mods.
 *
 * Codename's folder layout is close enough to Psych's that the rest of the engine does not need to
 * know it exists: this class reads a Codename mod's files and hands back the *same* intermediate
 * structures `PsychModHandler` produces (a {@link PsychWeek}, a legacy chart, a `CharacterData`), so
 * the story menu, freeplay and `PlayState` keep working on those structures only.
 *
 * What actually differs, measured against `source-codename`:
 *
 * | | Psych | Codename |
 * |---|---|---|
 * | metadata | `pack.json` | **none** - every folder in `mods/` is a mod |
 * | weeks | `weeks/*.json` | `data/weeks/weeks/*.xml` |
 * | charts | `data/<song>/<song>-<diff>.json` | `songs/<song>/charts/<diff>.json` |
 * | chart format | legacy `SwagSong` | legacy **or** `codenameChart` **or** V-Slice |
 * | audio | `songs/<song>/Inst.ogg` | `songs/<song>/song/Inst.ogg` |
 * | characters | `characters/*.json` | `data/characters/*.xml` |
 * | stages | `stages/*.json` | `data/stages/*.xml` |
 *
 * This class only does the parts that need the filesystem. The pieces worth testing on their own -
 * chart format detection/conversion, the character XML translation and the stage XML translation -
 * live in `modformat.ChartFormats`, `modformat.CodenameCharacterXml` and
 * `modformat.CodenameStageXml`, which have no engine dependencies and are exercised by
 * `tools/VerifyFormats.hx`.
 *
 * Nothing here rejects a mod it does not understand. A Codename mod whose charts are unreadable
 * still gets its assets loaded (`ModRegistry.ensureVSliceMetadataFor`), so a broken chart costs one
 * song, not the whole folder.
 *
 * @see ModRegistry for the format verdict this class trusts.
 * @see docs/MOD_ENGINE_UNIFICATION_PLAN.md
 */
class CodenameModHandler
{
  /** Weeks live here, as one XML file per week. */
  public static final WEEKS_FOLDER:String = 'data/weeks/weeks';

  /** Story-menu character sprites (`<character>` XML). Not read yet; kept for layout clarity. */
  public static final WEEK_CHARACTERS_FOLDER:String = 'data/weeks/characters';

  /** One folder per song. */
  public static final SONGS_FOLDER:String = 'songs';

  /**
   * Per-song metadata file, next to the `charts/` folder.
   *
   * This is where Codename keeps everything the chart itself does not: the display name, the
   * artist, the difficulty list, the variant list and the audio suffixes. A variant has its own
   * `meta-<variant>.json` next to it, and the variant's charts live in `charts/<variant>/`.
   */
  public static final META_FILE:String = 'meta.json';

  /** Charts inside a song folder, one JSON per difficulty. */
  public static final CHARTS_FOLDER:String = 'charts';

  /** Codename puts the audio one level deeper than Psych does: `songs/<id>/song/Inst.ogg`. */
  public static final AUDIO_FOLDER:String = 'song';

  /** Playable characters. Codename stores XML here, not the Psych `characters/` JSON. */
  public static final CHARACTERS_FOLDER:String = 'data/characters';

  /** Stages. Codename keeps XML here; Psych keeps JSON one level up, in `stages/`. */
  public static final STAGES_FOLDER:String = 'data/stages';

  /**
   * Codename HScript 可能出现的目录（相对 mod 根）。
   *
   * Codename 自带脚本的东西不止 `songs/<曲目>/scripts`：全局脚本是每个模组一个
   * `data/global.<ext>`（引擎内以 `data/global/LIB_<mod>` 的形式寻址），舞台 / 角色 /
   * 自定义事件 / 自定义音符分别放在 `data/stages`、`data/characters`、`data/events`、
   * `data/notes`，另外还有 `data/scripts` 与根目录 `scripts/` 的写法。只带这些脚本、
   * 没有周目或 XML 角色的模组也应当被识别成 Codename 模组。
   */
  static final SCRIPT_DIR_PROBES:Array<String> = [
    'data/global',
    'data/scripts',
    'data/events',
    'data/notes',
    'data/characters',
    'data/stages',
    'scripts'
  ];

  /**
   * Codename 的全局脚本文件名前缀（`data/global.hx` / `data/global.hscript` ...）。
   *
   * 引擎的 `GlobalScript` 通过 `data/global/LIB_<modName>` 找它，资源库会把 `LIB_<modName>`
   * 重写成同目录下的 `global.<ext>`，所以磁盘上的真实位置是 `data/global.<ext>`。
   */
  static final GLOBAL_SCRIPT_BASE:String = 'global';

  /**
   * Id suffix of the synthetic week collecting songs no XML week declares.
   *
   * Codename's freeplay lists every folder in `songs/`, whether or not a week mentions it, so those
   * songs need *some* week to hang off. The synthetic one is hidden from story mode.
   */
  public static final FREEPLAY_WEEK:String = '__freeplay__';

  /**
   * Difficulties assumed when a week file declares none.
   *
   * Codename's `Week.loadWeek` defaults to these three, and only the ones that actually have a
   * chart file end up selectable, so listing all three is safe.
   */
  public static final DEFAULT_DIFFICULTIES:Array<String> = ['easy', 'normal', 'hard'];

  /** Parsed weeks, `null` until the first {@link scan}. */
  static var _weeks:Null<Array<PsychWeek>> = null;

  /** `mod folder -> song folder names`, cached because the scan runs on every menu entry. */
  static var _songFolders:Map<String, Array<String>> = [];

  /**
   * Cache for {@link listCharacterKeys} and {@link listStageKeys}, keyed by folder constant.
   *
   * Both are asked for on every character / stage lookup (`CharacterData.fetchCharacterData`,
   * `StageRegistry.fetchStageData`, `Stage`), and each call listed the `data/characters` or
   * `data/stages` folder of every enabled Codename mod. The lists only change when a mod is
   * installed or toggled, which is what {@link scan} is for.
   */
  static var _keyCache:Map<String, Array<String>> = [];

  /**
   * Cache for {@link findCharacterKey}, keyed by the lowercased name a caller asked for.
   *
   * An empty string means "looked, and no single mod ships it" - `Map.get` cannot tell a stored
   * `null` from an absent key, and the menus ask for the same missing names over and over.
   */
  static var _characterKeyCache:Map<String, String> = [];

  /**
   * Parsed `meta.json` / `meta-<variant>.json`, keyed by lowercase absolute path.
   *
   * A miss is cached too (as `{data: null}`) because `listDifficulties()` / `listVariants()` /
   * `buildSong()` all ask for the same handful of songs on every menu rebuild, and most Codename
   * songs ship no metadata file at all.
   */
  static var _metaCache:Map<String, {data:Null<Dynamic>}> = [];

  /**
   * Whether a folder looks like a Codename mod.
   *
   * Codename has no metadata file, so the verdict is content based. Any one of these is enough: a
   * `data/weeks/weeks` folder holding XML, a `songs/<id>/charts` folder, a `data/characters`
   * folder holding XML, a `data/stages` folder holding XML, or any Codename HScript layout
   * (`data/global*`, `data/scripts`, `scripts`, `data/events`, `data/notes`,
   * `songs/<id>/scripts/**`, `.pack` included). All of them are probed on disk (never through
   * `Assets.exists`), so a mod that merely *mentions* those paths is not misread.
   *
   * A mod which only ships HScripts (no weeks / charts / XML) is still a Codename mod, and it must
   * be classified as one or its scripts never run: `ModRegistry` would otherwise fall back to
   * Psych, whose script scan only looks for `.lua`.
   *
   * @param dirName The directory name inside `mods/`.
   * @return `true` when the folder is Codename content.
   */
  public static function looksLikeCodename(dirName:String):Bool
  {
    #if sys
    if (dirName == null || dirName.length == 0) return false;

    var weeksDir:Null<String> = dirIn(dirName, WEEKS_FOLDER);
    if (weeksDir != null && containsExtension(weeksDir, '.xml')) return true;

    var charactersDir:Null<String> = dirIn(dirName, CHARACTERS_FOLDER);
    if (charactersDir != null && containsExtension(charactersDir, '.xml')) return true;

    // `data/stages/*.xml` is Codename-only: V-Slice and Psych both write JSON in that tree.
    var stagesDir:Null<String> = dirIn(dirName, STAGES_FOLDER);
    if (stagesDir != null && containsExtension(stagesDir, '.xml')) return true;

    var songsDir:Null<String> = dirIn(dirName, SONGS_FOLDER);
    if (songsDir != null && hasChartFolder(songsDir)) return true;

    // HScripts：只靠脚本构成的 Codename 模组（以及混装模组里的 HScript）也必须识别出来。
    if (hasCodenameScripts(dirName)) return true;
    #end

    return false;
  }

  /**
   * Whether a mod folder carries Codename HScripts in any of the layouts the script manager reads.
   *
   * Checks the dedicated script folders, the per-mod `data/global.<ext>` file and every
   * `songs/<song>/scripts/**` tree (difficulty subfolders included). `.lua` is deliberately not
   * treated as a Codename script: `scripts/*.lua` is Psych, and matching it here would swallow
   * every Psych mod.
   */
  static function hasCodenameScripts(dirName:String):Bool
  {
    #if sys
    for (relative in SCRIPT_DIR_PROBES)
    {
      var dir:Null<String> = dirIn(dirName, relative);
      if (dir != null && dirHasScript(dir)) return true;
    }

    var dataDir:Null<String> = dirIn(dirName, 'data');
    if (dataDir != null)
    {
      for (entry in safeList(dataDir))
      {
        var full:String = Path.join([dataDir, entry]);
        if (sys.FileSystem.isDirectory(full)) continue;
        if (isScriptExtension(entry) && Path.withoutExtension(entry).toLowerCase() == GLOBAL_SCRIPT_BASE) return true;
      }
    }

    var songsDir:Null<String> = dirIn(dirName, SONGS_FOLDER);
    if (songsDir != null)
    {
      for (entry in safeList(songsDir))
      {
        var songDir:String = Path.join([songsDir, entry]);
        if (!sys.FileSystem.isDirectory(songDir)) continue;

        // `songs/<song>/scripts/<difficulty>/` 也属于歌曲脚本。
        var scriptsDir:Null<String> = resolveChildDir(songDir, 'scripts');
        if (scriptsDir != null && hasScriptUnder(scriptsDir, 2)) return true;
      }
    }
    #end

    return false;
  }

  /** Whether one directory directly holds an HScript / `.pack` file. */
  static function dirHasScript(dir:String):Bool
  {
    #if sys
    for (entry in safeList(dir))
    {
      if (isScriptExtension(entry)) return true;
    }
    #end

    return false;
  }

  /** Whether a directory tree (up to `depth` levels) holds an HScript / `.pack` file. */
  static function hasScriptUnder(dir:String, depth:Int):Bool
  {
    if (dirHasScript(dir)) return true;
    if (depth <= 0) return false;

    #if sys
    for (entry in safeList(dir))
    {
      var full:String = Path.join([dir, entry]);
      if (!sys.FileSystem.isDirectory(full)) continue;
      if (hasScriptUnder(full, depth - 1)) return true;
    }
    #end

    return false;
  }

  /** Whether a file name ends with an extension the HScript runtime understands. */
  static function isScriptExtension(fileName:String):Bool
  {
    if (fileName == null || fileName.length == 0) return false;

    var extension:String = Path.extension(fileName).toLowerCase();
    if (extension.length == 0) return false;

    return funkin.modding.script.HScriptScriptManager.EXTENSIONS.indexOf(extension) >= 0;
  }

  /**
   * Read every enabled Codename mod and rebuild the week list.
   *
   * Called from `PsychModHandler.scan()`, so the two engines are scanned in the same pass and the
   * menus never see a half-built list.
   */
  public static function scan():Void
  {
    var found:Array<PsychWeek> = [];

    _songFolders = [];
    _keyCache = [];
    _characterKeyCache = [];

    #if sys
    for (dirName in ModRegistry.codenameDirs())
    {
      if (!ModRegistry.isEnabled(dirName)) continue;

      // Codename mods ship no `_polymod_meta.json`, so Polymod would not load their images, fonts
      // or sounds at all. Generating one is what makes `Paths.image('characters/...')` resolve
      // against this mod instead of the base game.
      ModRegistry.ensureVSliceMetadataFor(dirName);

      var weeks:Array<PsychWeek> = readWeeks(dirName);

      // What each declared song resolves to on disk, so the "loose songs" pass below does not list
      // it a second time. Comparing slugs alone is not enough any more: a song called `Blissful`
      // lives in `songs/blissful-chart/`, so neither slug nor folder name matches the other.
      var declared:Array<String> = [];
      var declaredFolders:Array<String> = [];

      for (week in weeks)
      {
        for (song in week.songs)
        {
          declared.push(PsychModHandler.slugify(song.name));

          var folder:Null<String> = songFolder(dirName, song.name);
          if (folder != null) declaredFolders.push(folder.toLowerCase());
        }
        found.push(week);
      }

      // Songs which no week declares: Codename's freeplay lists the `songs/` folder itself.
      var loose:Array<PsychWeekSong> = [];
      for (folder in songFolders(dirName))
      {
        var slug:String = PsychModHandler.slugify(folder);
        if (slug.length == 0) continue;
        if (declared.contains(slug) || declaredFolders.contains(folder.toLowerCase())) continue;
        if (declared.contains(slug.length > 6 && slug.endsWith('-chart') ? slug.substr(0, slug.length - 6) : slug)) continue;

        // Codename's editor names the folder `<slug>-chart`; `meta.json` carries the title the
        // author actually wants shown, so prefer it over the folder name.
        var display:Null<String> = metaString(readSongMeta(dirName, folder), 'displayName');
        loose.push({name: (display != null && display.length > 0) ? display : folder, icon: '', color: 0xFF000000});
      }

      if (loose.length > 0)
      {
        found.push(freeplayWeek(dirName, loose));
        trace('[CodenameModHandler] Mod "$dirName" ships ${loose.length} song(s) no week declares; they are freeplay-only.');
      }

      if (weeks.length > 0 || loose.length > 0)
      {
        trace('[CodenameModHandler] Read ${weeks.length} week(s) and ${loose.length} loose song(s) from Codename mod "$dirName".');
      }
    }
    #end

    _weeks = found;
  }

  /**
   * Drop every cached listing, so a mod installed or toggled while the game runs is re-read.
   *
   * Called from `PsychModHandler.clearCaches()`, which `ModRegistry.refresh()` drives - the same
   * single invalidation point the Psych side uses.
   */
  public static function clearCaches():Void
  {
    _weeks = null;
    _songFolders = [];
    _keyCache = [];
    _characterKeyCache = [];
    _metaCache = [];
  }

  /**
   * Every week declared by the enabled Codename mods.
   */
  public static function weeks():Array<PsychWeek>
  {
    var cached:Null<Array<PsychWeek>> = _weeks;
    if (cached == null)
    {
      scan();
      cached = _weeks;
    }
    return cached ?? [];
  }

  /**
   * Names of the song folders inside one Codename mod.
   *
   * @param modFolder The directory name inside `mods/`.
   */
  public static function songFolders(modFolder:String):Array<String>
  {
    #if sys
    var cached:Null<Array<String>> = _songFolders.get(modFolder);
    if (cached != null) return cached;

    var result:Array<String> = [];
    var songsDir:Null<String> = dirIn(modFolder, SONGS_FOLDER);
    if (songsDir == null) return result;

    var names:Array<String> = safeList(songsDir);
    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (name in names)
    {
      var full:String = Path.join([songsDir, name]);
      if (!sys.FileSystem.isDirectory(full)) continue;
      // Only folders which actually hold a chart (or at least a metadata file) are songs.
      if (chartDirOf(full) == null && !containsExtension(full, '.json')) continue;
      result.push(name);
    }

    _songFolders.set(modFolder, result);
    return result;
    #else
    return [];
    #end
  }

  /**
   * Find one difficulty's chart for a Codename song.
   *
   * Codename stores `songs/<song>/charts/<difficulty>.json`, and a variant under
   * `songs/<song>/charts/<variant>/<difficulty>.json`.
   *
   * @param modFolder The mod the song comes from.
   * @param songName The song's display name or folder name.
   * @param difficulty The difficulty, for example `hard`.
   * @param variant The variant (`pico`, `erect`, ...), or `null` for the song's default charts.
   * @return The absolute chart path, or `null`.
   */
  public static function findChartPath(modFolder:String, songName:String, difficulty:String, ?variant:Null<String> = null):Null<String>
  {
    #if sys
    var folder:Null<String> = songFolder(modFolder, songName);
    if (folder == null) return null;

    var songsDir:Null<String> = dirIn(modFolder, SONGS_FOLDER);
    if (songsDir == null) return null;

    return chartInSongFolder(Path.join([songsDir, folder]), difficulty, variant);
    #else
    return null;
    #end
  }

  /**
   * The real name of a song's folder inside `songs/`, spelled the way it is on disk.
   *
   * Codename (unlike Psych) does not slugify the folder name, and the chart folder of a song made
   * with its editor is `<slug>-chart`. Matching by slug is what keeps `Blissful` inside
   * `songs/blissful-chart/`.
   *
   * @param modFolder The mod the song comes from.
   * @param songName The display name or folder name, in any spelling.
   */
  public static function songFolder(modFolder:String, songName:String):Null<String>
  {
    #if sys
    var songsDir:Null<String> = dirIn(modFolder, SONGS_FOLDER);
    if (songsDir == null) return null;
    return resolveSongFolder(songsDir, songName);
    #else
    return null;
    #end
  }

  /**
   * Read a song's `meta.json` (or `meta-<variant>.json`).
   *
   * Codename keeps everything the chart does not carry here: display name, artist (inside
   * `customValues`), icon, BPM, difficulty list, variant list and the audio suffixes. Without it
   * the menus only ever saw the folder name and the default difficulty trio.
   *
   * @param variant When given, `meta-<variant>.json` wins over `meta.json` - that is how Codename
   *                scopes a variant's display name, artist and audio suffixes.
   * @return The parsed object, or `null` when the song ships no metadata.
   */
  public static function readSongMeta(modFolder:String, songName:String, ?variant:Null<String> = null):Null<Dynamic>
  {
    #if sys
    var folder:Null<String> = songFolder(modFolder, songName);
    if (folder == null) return null;

    var songsDir:Null<String> = dirIn(modFolder, SONGS_FOLDER);
    if (songsDir == null) return null;

    var songDir:String = Path.join([songsDir, folder]);

    var names:Array<String> = [];
    if (variant != null && variant.length > 0) names.push('meta-$variant.json');
    names.push(META_FILE);

    for (name in names)
    {
      var path:Null<String> = resolveChildFile(songDir, name);
      if (path == null) continue;

      var cacheKey:String = path.toLowerCase();
      var cached:Null<{data:Null<Dynamic>}> = _metaCache.get(cacheKey);
      if (cached != null) 
      {
        if (cached.data != null) return cached.data;
        continue;
      }

      var parsed:Null<Dynamic> = null;
      try
      {
        parsed = PsychJson.parse(sys.io.File.getContent(path));
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[CodenameModHandler] Could not read "$path": $e');
      }

      _metaCache.set(cacheKey, {data: parsed});
      if (parsed != null) return parsed;
    }
    #end

    return null;
  }

  /**
   * Every difficulty a Codename song actually ships a chart for.
   *
   * The week file is *not* authoritative here: Codename's own freeplay lists the chart files, so a
   * song folder can carry `erect`, `nightmare` or anything else the week never mentions. Reading
   * the folder first also means a week that only declares `hard` no longer hides the rest.
   *
   * @param variant Which chart folder to look in (`charts/<variant>/`), or `null` for `charts/`.
   * @return Lowercased difficulty names, in directory order; the metadata's declared list is
   *         appended for songs whose charts live somewhere unusual.
   */
  public static function listDifficulties(modFolder:String, songName:String, ?variant:Null<String> = null):Array<String>
  {
    var result:Array<String> = [];

    #if sys
    for (name in listChartFileNames(modFolder, songName, variant))
    {
      if (!result.contains(name)) result.push(name);
    }
    #end

    // Metadata can name difficulties whose chart file is spelled differently, and a few mods keep
    // the charts outside `charts/` entirely. `findChartPath` decides what really exists, so adding
    // them here only widens the candidate list - it never invents a playable difficulty.
    var meta:Null<Dynamic> = readSongMeta(modFolder, songName, variant);
    for (entry in arrayField(meta, 'difficulties'))
    {
      var name:String = Std.string(entry).toLowerCase();
      if (name.length > 0 && !result.contains(name)) result.push(name);
    }

    return result;
  }

  /**
   * Every variant a Codename song ships charts for.
   *
   * The folder name *is* the variant id: Codename writes `charts/pico/` next to `charts/hard.json`
   * and names the instrumental `Inst-pico.ogg`, so using the directory name keeps the audio
   * suffix, the metadata file (`meta-pico.json`) and the chart folder in sync.
   *
   * @return Variant names in directory order (real spelling preserved), empty when the song has
   *         none.
   */
  public static function listVariants(modFolder:String, songName:String):Array<String>
  {
    var result:Array<String> = [];

    #if sys
    var folder:Null<String> = songFolder(modFolder, songName);
    if (folder == null) return result;

    var songsDir:Null<String> = dirIn(modFolder, SONGS_FOLDER);
    if (songsDir == null) return result;

    var chartsDir:Null<String> = chartDirOf(Path.join([songsDir, folder]));
    if (chartsDir == null) return result;

    var names:Array<String> = safeList(chartsDir);
    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (entry in names)
    {
      var full:String = Path.join([chartsDir, entry]);
      if (!sys.FileSystem.isDirectory(full)) continue;
      if (countChartFiles(full) == 0) continue;
      result.push(entry);
    }
    #end

    return result;
  }

  /* ===================== charts ===================== */

  /**
   * Whether a parsed chart is in a format `FNFLegacyImporter` cannot read as-is.
   *
   * @see ChartFormats.needsConversion
   */
  public static function needsConversion(raw:Dynamic):Bool
  {
    return ChartFormats.needsConversion(raw);
  }

  /**
   * The `stage` a chart declares, for the formats that carry one.
   *
   * `PsychModHandler.readStageFromChart` reads the raw file, while the conversion to a legacy chart
   * only happens in memory, so the field has to be lifted out of the original document.
   *
   * @param raw The parsed chart JSON.
   * @return The stage name, or `null` when the chart does not name one.
   */
  public static function stageOf(raw:Dynamic):Null<String>
  {
    return ChartFormats.stageOf(raw);
  }

  /**
   * Convert a Codename or V-Slice chart into the legacy `SwagSong` the importer reads.
   *
   * @param raw The parsed chart JSON.
   * @param chartPath Absolute path of the chart, used to find the sibling `meta.json` (V-Slice
   *                  charts keep their BPM and characters there, not in the chart itself).
   * @param variant The chart's variant, used to prefer `meta-<variant>.json`.
   * @return The chart as `{"song": {...}}` text, or `null` when it holds no usable notes.
   */
  public static function toLegacyJson(raw:Dynamic, ?chartPath:Null<String> = null, ?variant:Null<String> = null):Null<String>
  {
    var meta:Null<Dynamic> = readSiblingMeta(chartPath, variant);

    var legacy:Null<Dynamic> = ChartFormats.toLegacy(raw, meta);
    if (legacy == null)
    {
      trace(' WARNING '.warning() + '[CodenameModHandler] Chart has no notes after conversion; skipping it.');
      return null;
    }

    return Json.stringify({song: legacy});
  }

  /* ===================== weeks ===================== */

  /**
   * Parse every week XML file of one mod.
   */
  public static function readWeeks(dirName:String):Array<PsychWeek>
  {
    var result:Array<PsychWeek> = [];

    #if sys
    var weeksDir:Null<String> = dirIn(dirName, WEEKS_FOLDER);
    if (weeksDir == null) return result;

    var names:Array<String> = safeList(weeksDir);
    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (name in names)
    {
      if (!name.toLowerCase().endsWith('.xml')) continue;

      var week:Null<PsychWeek> = readWeek(dirName, Path.join([weeksDir, name]), name);
      if (week != null) result.push(week);
    }
    #end

    return result;
  }

  /**
   * Parse one `<week>` XML document.
   *
   * Codename's own parser is `Week.loadWeek` (`source-codename/.../week/Week.hx`); this mirrors its
   * attribute names (`name`, `sprite`, `bgColor`, `chars`) and its child nodes (`<song>`,
   * `<difficulty name="..."/>`).
   */
  static function readWeek(dirName:String, weekPath:String, fileName:String):Null<PsychWeek>
  {
    #if sys
    try
    {
      var root:Null<Xml> = parseDocument(sys.io.File.getContent(weekPath));
      if (root == null) return null;

      var baseName:String = Path.withoutExtension(fileName).toLowerCase();
      var weekName:String = attr(root, 'name', baseName);
      if (weekName.length == 0) weekName = baseName;

      var songs:Array<PsychWeekSong> = [];
      var difficulties:Array<String> = [];

      for (child in root.elements())
      {
        var tag:String = child.nodeName.toLowerCase();

        if (tag == 'song')
        {
          var name:String = nodeText(child);
          if (name.length == 0) continue;

          // `<song hide="true">` means "not in freeplay" in Codename (`Week.loadWeek` reads it the
          // same way), so the song is dropped rather than listed with no way to hide it later -
          // our week model has no per-song hide flag, and a hidden song showing up in freeplay is a
          // much worse outcome than it simply not being listed.
          if (attr(child, 'hide', 'false').toLowerCase() == 'true') continue;

          // `<song displayName="...">` overrides what the menus show without changing which chart
          // folder is read, which is exactly what Psych's week files do with `name`.
          var display:String = attr(child, 'displayName', '');
          songs.push({
            name: display.length > 0 ? display : name,
            icon: '',
            color: 0xFF000000
          });
        }
        else if (tag == 'difficulty')
        {
          var name:String = attr(child, 'name', '');
          if (name.length > 0 && !difficulties.contains(name.toLowerCase())) difficulties.push(name.toLowerCase());
        }
      }

      if (songs.length == 0) return null;

      var rawDifficulties:String = difficulties.length > 0 ? difficulties.join(',') : DEFAULT_DIFFICULTIES.join(',');

      var characters:Array<String> = [];
      for (part in attr(root, 'chars', '').split(','))
      {
        var trimmed:String = StringTools.trim(part);
        if (trimmed.length == 0 || trimmed == 'none' || trimmed == 'null') continue;
        characters.push(trimmed);
      }

      return {
        modFolder: dirName,
        id: '$dirName:$baseName',
        fileName: fileName,
        baseName: baseName,
        weekName: weekName,
        storyName: weekName,
        difficulties: rawDifficulties,
        weekBackground: attr(root, 'sprite', baseName),
        weekBefore: '',
        weekCharacters: characters,
        hideFreeplay: false,
        hideStoryMode: false,
        startUnlocked: true,
        songs: songs,
        color: parseColor(attr(root, 'bgColor', ''))
      };
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[CodenameModHandler] Could not read week "$fileName" in mod "$dirName": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * Build the hidden week which carries songs no XML week declares.
   *
   * `hideStoryMode` is what keeps it out of story mode - `PsychModHandler.toLevelData` turns it into
   * `visible: false` - so freeplay gets the songs without a bogus week card appearing.
   */
  static function freeplayWeek(dirName:String, songs:Array<PsychWeekSong>):PsychWeek
  {
    return {
      modFolder: dirName,
      id: '$dirName:$FREEPLAY_WEEK',
      fileName: '$FREEPLAY_WEEK.xml',
      baseName: FREEPLAY_WEEK,
      weekName: dirName,
      storyName: '',
      difficulties: DEFAULT_DIFFICULTIES.join(','),
      weekBackground: '',
      weekBefore: '',
      weekCharacters: [],
      hideFreeplay: false,
      hideStoryMode: true,
      startUnlocked: true,
      songs: songs,
      color: 0xFF000000
    };
  }

  /* ===================== characters ===================== */

  /**
   * Every character a Codename mod ships, as `<mod folder>/<file base name>` keys.
   *
   * Codename stores playable characters as XML (`data/characters/<name>.xml`), while Psych and
   * V-Slice both use JSON. The key format is the same one `listPsychCharacterKeys()` uses, so the
   * character registry can treat both lists identically.
   */
  public static function listCharacterKeys():Array<String>
  {
    return listKeysIn(CHARACTERS_FOLDER);
  }

  /**
   * The registered key of one Codename character, spelled the way the file on disk is.
   *
   * Charts address a character by name (`"characters": ["QT"]`), but the file is `qt.xml`, and the
   * whole cache is keyed on the *file* spelling. Handing the chart's spelling back made the lookup
   * miss on every platform whose filesystem keeps case (Linux, Android): the character was loaded
   * at startup under `psych:<mod>/qt` and then requested as `psych:<mod>/QT`, so the song played
   * with the base game's characters even though the mod's own were sitting in the cache.
   *
   * @param modFolder The directory name inside `mods/`.
   * @param characterName The name a chart or week file uses, in any case.
   * @return `<mod folder>/<file base name>`, or `null` when the mod has no such character.
   */
  public static function characterKey(modFolder:String, characterName:String):Null<String>
  {
    #if sys
    if (modFolder == null || characterName == null || characterName.length == 0) return null;

    var folder:Null<String> = dirIn(modFolder, CHARACTERS_FOLDER);
    if (folder == null) return null;

    // 用目录里的真实文件名回拼 key，而不是复用查询使用的拼写：缓存是以文件名为键的。
    var wanted:String = '$characterName.xml'.toLowerCase();
    for (entry in safeList(folder))
    {
      if (entry.toLowerCase() != wanted) continue;
      return '$modFolder/${Path.withoutExtension(entry)}';
    }

    return null;
    #else
    return null;
    #end
  }

  /**
   * The registered key of one Codename character, looked up across every enabled Codename mod.
   *
   * Needed because the engine often has no mod identity to work with: the Freeplay menus ask for a
   * character by bare name (`QT`) to draw their icon, and `PsychMods.currentMod()` is only set
   * while a song is playing. Without this, a Codename character resolved only inside `PlayState`
   * and the menus showed the base game's icon - or none at all.
   *
   * Ambiguity is refused on purpose: when two enabled mods ship the same file name there is no way
   * to tell which one a bare name meant, and guessing is exactly what makes one mod borrow another
   * mod's sprites.
   *
   * @param characterName The name, in any case.
   * @return `<mod folder>/<file base name>` when exactly one enabled mod ships it, else `null`.
   */
  public static function findCharacterKey(characterName:String):Null<String>
  {
    #if sys
    if (characterName == null || characterName.length == 0) return null;

    var cacheKey:String = characterName.toLowerCase();
    var cached:Null<String> = _characterKeyCache.get(cacheKey);
    if (cached != null) return cached.length == 0 ? null : cached;

    var found:String = '';
    var matches:Int = 0;

    for (dirName in ModRegistry.codenameDirs())
    {
      if (!ModRegistry.isEnabled(dirName)) continue;

      var key:Null<String> = characterKey(dirName, characterName);
      if (key == null) continue;

      found = key;
      matches++;
    }

    var result:String = (matches == 1) ? found : '';
    _characterKeyCache.set(cacheKey, result);
    return result.length == 0 ? null : result;
    #else
    return null;
    #end
  }

  /**
   * Read one Codename character and translate it into the engine's `CharacterData`.
   *
   * The XML becomes the Psych JSON shape first (`CodenameCharacterXml.toPsychJson`) and is then
   * handed to the shared translator (`PsychModHandler.buildPsychCharacterData`), so a Codename
   * character ends up with exactly the same `CharacterData` a Psych one would - same atlas loading,
   * same icon handling, same dancing cadence rules.
   *
   * @param key A key from {@link listCharacterKeys}.
   * @return The translated data, or `null` when the XML cannot be read.
   */
  public static function readCharacter(key:String):Null<CharacterData>
  {
    #if sys
    if (key == null) return null;

    var slash:Int = key.lastIndexOf('/');
    if (slash <= 0) return null;

    var modFolder:String = key.substr(0, slash);
    var characterName:String = key.substr(slash + 1);

    var folder:Null<String> = dirIn(modFolder, CHARACTERS_FOLDER);
    if (folder == null) return null;

    var path:Null<String> = resolveChildFile(folder, '$characterName.xml');
    if (path == null) return null;

    try
    {
      var root:Null<Xml> = parseDocument(sys.io.File.getContent(path));
      if (root == null) return null;

      var raw:Dynamic = CodenameCharacterXml.toPsychJson(root, characterName);
      if (raw == null)
      {
        trace(' WARNING '.warning() + '[CodenameModHandler] Character "$key" declares no animations.');
        return null;
      }

      return PsychModHandler.buildPsychCharacterData(raw, modFolder, characterName);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[CodenameModHandler] Could not read character "$key": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /* ===================== stages ===================== */

  /**
   * The camera offset Codename adds for the player (`Character.getCameraPosition`, `isPlayer`).
   *
   * Unlike Psych, Codename adds it with its own sign - there is no `-` on the x for the boyfriend -
   * so `Stage` must not run its Psych camera quirk on a Codename stage. See `isCodenameStage`.
   */
  static final CAMERA_OFFSET_BF:Array<Float> = [-100, -100];

  /** The camera offset Codename adds for the opponent (same method, the `else` branch). */
  static final CAMERA_OFFSET_DAD:Array<Float> = [150, -100];

  /** Codename gives Girlfriend no camera offset of her own. */
  static final CAMERA_OFFSET_GF:Array<Float> = [0, 0];

  /**
   * Every stage XML a Codename mod ships, as `<mod folder>/<file base name>`.
   *
   * Same key shape as `PsychModHandler.listPsychStageKeys()`, so `Stage` can search both lists with
   * one code path.
   */
  public static function listStageKeys():Array<String>
  {
    return listKeysIn(STAGES_FOLDER);
  }

  /**
   * Every `<mod folder>/<file base name>` key for the XML files in one per-mod folder, cached.
   *
   * Both key lists have the same shape, so they share one implementation and one cache - which is
   * also what keeps them from drifting apart (`findStageKey` matched stage ids by file name exactly
   * the same way `listCharacterKeys` matched character names).
   *
   * The returned array is shared; callers must not modify it.
   *
   * @param folder The folder constant inside a mod, for example {@link CHARACTERS_FOLDER}.
   */
  static function listKeysIn(folder:String):Array<String>
  {
    var cached:Null<Array<String>> = _keyCache.get(folder);
    if (cached != null) return cached;

    var result:Array<String> = [];

    #if sys
    for (dirName in ModRegistry.codenameDirs())
    {
      if (!ModRegistry.isEnabled(dirName)) continue;

      var resolved:Null<String> = dirIn(dirName, folder);
      if (resolved == null) continue;

      for (entry in safeList(resolved))
      {
        if (!entry.toLowerCase().endsWith('.xml')) continue;
        result.push('$dirName/${Path.withoutExtension(entry)}');
      }
    }
    #end

    result.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    _keyCache.set(folder, result);
    return result;
  }

  /**
   * Find the Codename stage whose file name matches the requested id.
   *
   * Charts address a stage by its name only (`"stage": "school"`), never by which mod ships it.
   *
   * @param stageId The stage id, as written in a chart.
   * @return The `<mod folder>/<name>` key, or `null` when no Codename mod ships it.
   */
  public static function findStageKey(stageId:String):Null<String>
  {
    if (stageId == null || stageId.length == 0) return null;

    var wanted:String = stageId.toLowerCase();
    for (key in listStageKeys())
    {
      var slash:Int = key.lastIndexOf('/');
      if (slash < 0) continue;
      if (key.substr(slash + 1).toLowerCase() == wanted) return key;
    }

    return null;
  }

  /**
   * Whether a `<mod folder>/<name>` key names a Codename stage.
   *
   * `Stage` calls this on whatever {@link PsychModHandler.findPsychStageKey} picked, so it stays a
   * cheap single-file probe rather than a directory listing.
   */
  public static function isStageKey(key:String):Bool
  {
    #if sys
    if (key == null) return false;

    var slash:Int = key.lastIndexOf('/');
    if (slash <= 0) return false;

    var folder:Null<String> = dirIn(key.substr(0, slash), STAGES_FOLDER);
    if (folder == null) return false;

    return resolveChildFile(folder, '${key.substr(slash + 1)}.xml') != null;
    #else
    return false;
    #end
  }

  /**
   * Read one Codename stage and translate it into the engine's `StageData`.
   *
   * The XML becomes the `StageData` JSON shape first (`CodenameStageXml.toStageJson`) and is then
   * built into the real `StageData` here, because that type lives under `funkin.*` and therefore
   * drags flixel in - which would stop the XML side from being testable on its own.
   *
   * @param key A key from {@link listStageKeys}.
   * @return The translated stage, or `null` when the XML cannot be read.
   */
  public static function readStage(key:String):Null<StageData>
  {
    #if sys
    if (key == null) return null;

    var slash:Int = key.lastIndexOf('/');
    if (slash <= 0) return null;

    var modFolder:String = key.substr(0, slash);
    var stageName:String = key.substr(slash + 1);

    var folder:Null<String> = dirIn(modFolder, STAGES_FOLDER);
    if (folder == null) return null;

    var path:Null<String> = resolveChildFile(folder, '$stageName.xml');
    if (path == null) return null;

    try
    {
      var root:Null<Xml> = parseDocument(sys.io.File.getContent(path));
      if (root == null) return null;

      return buildStageData(CodenameStageXml.toStageJson(root, stageName), stageName);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[CodenameModHandler] Could not read stage "$key": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * Build a `StageData` out of the JSON shape {@link CodenameStageXml.toStageJson} produces.
   *
   * Characters get the camera base Codename keeps in the engine but never writes to its XML, added
   * to whatever `camxoffset`/`camyoffset` the stage declared.
   */
  static function buildStageData(json:Dynamic, stageName:String):Null<StageData>
  {
    if (json == null) return null;

    var data:StageData = new StageData();
    data.name = stringField(json, 'name', stageName);
    data.cameraZoom = floatField(json, 'cameraZoom', CodenameStageXml.DEFAULT_ZOOM);

    // `directory` only matters for texture-atlas props; an empty one means "the shared folder",
    // which is what V-Slice writes for a stage without artwork of its own.
    var directory:String = stringField(json, 'directory', '');
    data.directory = directory.length > 0 ? directory : 'shared';

    var props:Array<Dynamic> = arrayField(json, 'props');
    data.props = [];
    for (raw in props)
    {
      var prop:Null<StageDataProp> = buildStageProp(raw);
      if (prop != null) data.props.push(prop);
    }

    var characters:Dynamic = Reflect.field(json, 'characters');

    data.characters = {
      bf: buildStageCharacter(Reflect.field(characters, 'bf'), CAMERA_OFFSET_BF),
      dad: buildStageCharacter(Reflect.field(characters, 'dad'), CAMERA_OFFSET_DAD),
      gf: buildStageCharacter(Reflect.field(characters, 'gf'), CAMERA_OFFSET_GF)
    };

    return data;
  }

  /**
   * One `props[]` entry, as a `StageDataProp`.
   *
   * `scale` arrives either as a float or as a `[w, h]` pair - V-Slice keeps those in an
   * `Either`, and a solid colour rectangle is sized by the pair.
   */
  static function buildStageProp(raw:Dynamic):Null<StageDataProp>
  {
    if (raw == null) return null;

    var assetPath:String = stringField(raw, 'assetPath', '');
    // A prop with neither an image nor a colour would only ever log "could not build texture".
    if (assetPath.length == 0) return null;

    var animations:Array<AnimationData> = [];
    for (entry in arrayField(raw, 'animations'))
    {
      if (entry == null) continue;

      animations.push({
        name: stringField(entry, 'name', ''),
        prefix: stringField(entry, 'prefix', ''),
        offsets: floatArrayField(entry, 'offsets', [0, 0]),
        frameRate: Std.int(floatField(entry, 'frameRate', 24)),
        frameIndices: intArrayField(entry, 'frameIndices'),
        looped: boolField(entry, 'looped', false)
      });
    }

    var scaleValue:Dynamic = Reflect.field(raw, 'scale');
    var scale:Either<Float, Array<Float>> = Left(floatField(raw, 'scale', 1));
    if (Std.isOfType(scaleValue, Array))
    {
      var pair:Array<Float> = floatArrayField(raw, 'scale', [1, 1]);
      scale = Right(pair);
    }

    return {
      name: stringField(raw, 'name', ''),
      assetPath: assetPath,
      position: floatArrayField(raw, 'position', [0, 0]),
      zIndex: Std.int(floatField(raw, 'zIndex', 0)),
      isPixel: boolField(raw, 'isPixel', false),
      flipX: boolField(raw, 'flipX', false),
      flipY: boolField(raw, 'flipY', false),
      scale: scale,
      alpha: floatField(raw, 'alpha', 1),
      danceEvery: floatField(raw, 'danceEvery', 0),
      scroll: floatArrayField(raw, 'scroll', [1, 1]),
      animations: animations,
      startingAnimation: startingAnimationOf(raw),
      animType: 'sparrow',
      angle: floatField(raw, 'angle', 0),
      blend: stringField(raw, 'blend', ''),
      color: stringField(raw, 'color', '#FFFFFF')
    };
  }

  /** `startingAnimation`, which the XML side only sets for a `<anim type="loop">`. */
  static function startingAnimationOf(raw:Dynamic):Null<String>
  {
    if (raw == null || !Reflect.hasField(raw, 'startingAnimation')) return null;

    var value:Dynamic = Reflect.field(raw, 'startingAnimation');
    if (value == null) return null;

    var name:String = Std.string(value);
    return name.length == 0 ? null : name;
  }

  /**
   * One character slot, with the engine-side camera base added back on.
   *
   * @param raw The slot from the JSON shape.
   * @param base The offset Codename hardcodes for this slot.
   */
  static function buildStageCharacter(raw:Dynamic, base:Array<Float>):StageDataCharacter
  {
    var cameraOffsets:Array<Float> = floatArrayField(raw, 'cameraOffsets', [0, 0]);

    return {
      position: floatArrayField(raw, 'position', [0, 0]),
      scale: floatField(raw, 'scale', 1),
      zIndex: Std.int(floatField(raw, 'zIndex', 0)),
      cameraOffsets: [base[0] + cameraOffsets[0], base[1] + cameraOffsets[1]],
      scroll: floatArrayField(raw, 'scroll', [1, 1]),
      alpha: floatField(raw, 'alpha', 1),
      angle: floatField(raw, 'angle', 0)
    };
  }

  /**
   * Read one string field out of a `meta.json`.
   *
   * Codename puts the display name at the root but the artist inside `customValues`
   * (`customValues.artist`), so both locations are checked. Whitespace-only values are treated as
   * missing, because templates leave them blank.
   *
   * @param meta The parsed metadata object (may be `null`).
   * @param field `displayName`, `artist`, `icon`, ...
   * @return The trimmed value, or `null` when the song does not declare it.
   */
  public static function metaString(meta:Null<Dynamic>, field:String):Null<String>
  {
    if (meta == null || field == null || field.length == 0) return null;

    var value:Dynamic = Reflect.field(meta, field);
    if (value == null)
    {
      var custom:Dynamic = Reflect.field(meta, 'customValues');
      value = Reflect.field(custom, field);
    }

    if (value == null) return null;

    var text:String = StringTools.trim(Std.string(value));
    return text.length == 0 ? null : text;
  }

  static function stringField(raw:Dynamic, field:String, fallback:String):String
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;

    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;

    var text:String = Std.string(value);
    return text.length == 0 ? fallback : text;
  }

  static function floatField(raw:Dynamic, field:String, fallback:Float):Float
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;

    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;

    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return (parsed == null || Math.isNaN(parsed)) ? fallback : parsed;
  }

  static function boolField(raw:Dynamic, field:String, fallback:Bool):Bool
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;

    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    if (Std.isOfType(value, Bool)) return cast value;

    return Std.string(value).toLowerCase() == 'true';
  }

  static function arrayField(raw:Dynamic, field:String):Array<Dynamic>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return [];

    var value:Dynamic = Reflect.field(raw, field);
    if (!Std.isOfType(value, Array)) return [];

    return cast value;
  }

  static function floatArrayField(raw:Dynamic, field:String, fallback:Array<Float>):Array<Float>
  {
    var values:Array<Dynamic> = arrayField(raw, field);
    if (values.length == 0) return fallback;

    var result:Array<Float> = [];
    for (value in values)
    {
      var parsed:Null<Float> = Std.parseFloat(Std.string(value));
      result.push(parsed == null || Math.isNaN(parsed) ? 0 : parsed);
    }

    return result;
  }

  static function intArrayField(raw:Dynamic, field:String):Array<Int>
  {
    var values:Array<Dynamic> = arrayField(raw, field);

    var result:Array<Int> = [];
    for (value in values)
    {
      // `Std.string(3.0)` is not guaranteed to be `"3"` on every target, so go through a float.
      var parsed:Null<Float> = Std.parseFloat(Std.string(value));
      if (parsed == null || Math.isNaN(parsed)) continue;

      result.push(Std.int(parsed));
    }

    return result;
  }

  /* ===================== filesystem helpers ===================== */

  /**
   * Absolute path of a nested folder inside one mod, with case-insensitive matching at every level.
   *
   * Mods are built on Windows and run on Android, where the filesystem *is* case sensitive, so
   * `data/Weeks/Weeks` would otherwise never be found.
   */
  static function dirIn(dirName:String, relative:String):Null<String>
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return null;

    var current:Null<String> = resolveChildDir(root, dirName);
    if (current == null) return null;

    for (segment in relative.split('/'))
    {
      if (segment.length == 0) continue;

      var next:Null<String> = resolveChildDir(current, segment);
      if (next == null) return null;
      current = next;
    }

    return current;
    #else
    return null;
    #end
  }

  static function modsRoot():Null<String>
  {
    return ModRegistry.modsRoot();
  }

  static function resolveChildDir(parent:String, name:String):Null<String>
  {
    #if sys
    if (parent == null || name == null || name.length == 0) return null;

    var direct:String = Path.join([parent, name]);
    if (sys.FileSystem.exists(direct) && sys.FileSystem.isDirectory(direct)) return direct;

    var lowered:String = name.toLowerCase();
    for (entry in safeList(parent))
    {
      if (entry.toLowerCase() != lowered) continue;

      var full:String = Path.join([parent, entry]);
      if (sys.FileSystem.isDirectory(full)) return full;
    }
    #end

    return null;
  }

  static function resolveChildFile(parent:String, name:String):Null<String>
  {
    #if sys
    if (parent == null || name == null || name.length == 0) return null;

    var direct:String = Path.join([parent, name]);
    if (sys.FileSystem.exists(direct) && !sys.FileSystem.isDirectory(direct)) return direct;

    var lowered:String = name.toLowerCase();
    for (entry in safeList(parent))
    {
      if (entry.toLowerCase() != lowered) continue;

      var full:String = Path.join([parent, entry]);
      if (!sys.FileSystem.isDirectory(full)) return full;
    }
    #end

    return null;
  }

  static function safeList(dir:String):Array<String>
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

  static function containsExtension(dir:String, extension:String):Bool
  {
    for (entry in safeList(dir))
    {
      if (entry.toLowerCase().endsWith(extension)) return true;
    }
    return false;
  }

  static function hasChartFolder(songsDir:String):Bool
  {
    #if sys
    for (song in safeList(songsDir))
    {
      var folder:String = Path.join([songsDir, song]);
      if (!sys.FileSystem.isDirectory(folder)) continue;
      if (chartDirOf(folder) != null) return true;
    }
    #end

    return false;
  }

  /** The `charts/` folder of a song folder, or `null` when it has none. */
  static function chartDirOf(songFolder:String):Null<String>
  {
    #if sys
    var direct:String = Path.join([songFolder, CHARTS_FOLDER]);
    if (sys.FileSystem.exists(direct) && sys.FileSystem.isDirectory(direct)) return direct;
    #end

    return resolveChildDir(songFolder, CHARTS_FOLDER);
  }

  /**
   * Match a song name against the folders that actually exist.
   *
   * The chart folder keeps the song's own spelling in Codename (unlike Psych, which slugifies it),
   * so the name is tried verbatim, kebab-cased, slugified, and finally compared slugged against
   * every real folder - which catches punctuation mismatches like `Show Time!` living in
   * `show-time/`.
   *
   * Codename's own song editor appends `-chart` to the folder name (`Blissful` ->
   * `songs/blissful-chart/`), so a folder whose slug is `<song slug>-chart` counts as a match too.
   * That suffix is stripped from the folder's slug **before** comparing, never from the song name:
   * a song literally called `Chart` must still resolve.
   */
  static function resolveSongFolder(songsDir:String, songName:String):Null<String>
  {
    #if sys
    if (songName == null || songName.length == 0) return null;

    var slug:String = PsychModHandler.slugify(songName);
    var kebab:String = StringTools.trim(songName).toLowerCase().split(' ').join('-');

    var candidates:Array<String> = [songName];
    if (kebab != songName) candidates.push(kebab);
    if (slug.length > 0 && !candidates.contains(slug)) candidates.push(slug);
    if (slug.length > 0 && !candidates.contains('$slug-chart')) candidates.push('$slug-chart');

    for (candidate in candidates)
    {
      var folder:Null<String> = resolveChildDir(songsDir, candidate);
      if (folder != null) return Path.withoutDirectory(folder);
    }

    for (entry in safeList(songsDir))
    {
      var folder:String = Path.join([songsDir, entry]);
      if (!sys.FileSystem.isDirectory(folder)) continue;
      if (slug.length == 0) continue;

      var entrySlug:String = PsychModHandler.slugify(entry);
      if (entrySlug == slug || entrySlug == '$slug-chart') return entry;
    }
    #end

    return null;
  }

  /**
   * The chart inside one song folder for a difficulty.
   *
   * Tries `charts/<difficulty>.json` first, then a flat `<difficulty>.json` - ports of Psych mods
   * often keep Codename's folders but drop the `charts/` level.
   *
   * With a `variant`, only `charts/<variant>/<difficulty>.json` is accepted. The old code scanned
   * *every* sub-folder of `charts/` and returned the first `hard.json` it met, which silently
   * handed the default difficulty the variant's chart (a Pico Mix's notes played by BF).
   */
  static function chartInSongFolder(songFolder:String, difficulty:String, ?variant:Null<String> = null):Null<String>
  {
    if (difficulty == null || difficulty.length == 0) return null;

    var chartsDir:Null<String> = chartDirOf(songFolder);

    if (chartsDir != null)
    {
      if (variant != null && variant.length > 0)
      {
        var variantDir:Null<String> = resolveChildDir(chartsDir, variant);
        if (variantDir != null)
        {
          var nested:Null<String> = resolveChildFile(variantDir, '$difficulty.json');
          if (nested != null) return nested;
        }

        // Ported layouts sometimes keep the variant's charts at the song folder's root.
        return resolveChildFile(songFolder, '$difficulty.json');
      }

      var direct:Null<String> = resolveChildFile(chartsDir, '$difficulty.json');
      if (direct != null) return direct;

      // A `charts/` folder that only holds variant sub-folders (no flat chart at all): when there
      // is exactly one, it is the song's default set under a needlessly nested name.
      var subFolders:Array<String> = [];
      #if sys
      for (entry in safeList(chartsDir))
      {
        var sub:String = Path.join([chartsDir, entry]);
        if (sys.FileSystem.isDirectory(sub) && countChartFiles(sub) > 0) subFolders.push(sub);
      }
      #end
      if (subFolders.length == 1)
      {
        var only:Null<String> = resolveChildFile(subFolders[0], '$difficulty.json');
        if (only != null) return only;
      }
    }

    return resolveChildFile(songFolder, '$difficulty.json');
  }

  /**
   * Names of the chart files inside a song's `charts/` (or `charts/<variant>/`) folder.
   *
   * @return Lowercased names without extension, `meta*` / `events*` excluded, in directory order.
   */
  static function listChartFileNames(modFolder:String, songName:String, ?variant:Null<String> = null):Array<String>
  {
    var result:Array<String> = [];

    #if sys
    var folder:Null<String> = songFolder(modFolder, songName);
    if (folder == null) return result;

    var songsDir:Null<String> = dirIn(modFolder, SONGS_FOLDER);
    if (songsDir == null) return result;

    var chartsDir:Null<String> = chartDirOf(Path.join([songsDir, folder]));
    if (chartsDir == null) return result;

    if (variant != null && variant.length > 0)
    {
      var variantDir:Null<String> = resolveChildDir(chartsDir, variant);
      if (variantDir == null) return result;
      chartsDir = variantDir;
    }

    var names:Array<String> = safeList(chartsDir);
    names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (entry in names)
    {
      if (!entry.toLowerCase().endsWith('.json')) continue;

      var base:String = Path.withoutExtension(entry).toLowerCase();
      if (isSongDataFileName(base)) continue;
      if (!result.contains(base)) result.push(base);
    }
    #end

    return result;
  }

  /** Whether a file base name is song metadata rather than a chart. */
  static function isSongDataFileName(baseName:String):Bool
  {
    if (baseName.length == 0) return true;
    if (baseName == 'meta' || baseName == 'events') return true;
    if (baseName.startsWith('meta-') || baseName.startsWith('meta_')) return true;
    if (baseName.startsWith('events-') || baseName.startsWith('events_')) return true;
    return false;
  }

  /** How many chart JSON files a folder holds (variant detection uses it). */
  static function countChartFiles(dir:String):Int
  {
    #if sys
    var count:Int = 0;
    for (entry in safeList(dir))
    {
      if (!entry.toLowerCase().endsWith('.json')) continue;
      if (isSongDataFileName(Path.withoutExtension(entry).toLowerCase())) continue;
      count++;
    }
    return count;
    #else
    return 0;
    #end
  }

  /**
   * A song folder's `meta.json`, which is where a Codename/V-Slice song keeps its BPM, characters
   * and display name. `null` when the chart does not sit in the usual `songs/<id>/charts/` layout.
   *
   * The search walks up from the chart: a default chart sits one level below the song folder
   * (`charts/hard.json`), a variant chart two (`charts/pico/hard.json`), and a ported song may keep
   * the chart flat in the folder itself. Codename's per-variant metadata (`meta-<variant>.json`)
   * wins over the shared one, because that is where a variant keeps its own display name, artist
   * and audio suffixes.
   *
   * @param chartPath Absolute path of the chart.
   * @param variant The variant the chart belongs to, when known.
   */
  static function readSiblingMeta(chartPath:Null<String>, ?variant:Null<String> = null):Null<Dynamic>
  {
    #if sys
    if (chartPath == null) return null;

    var names:Array<String> = [];
    if (variant != null && variant.length > 0) names.push('meta-$variant.json');
    names.push(META_FILE);

    var dir:String = Path.directory(chartPath);
    for (level in 0...3)
    {
      if (dir == null || dir.length == 0) break;

      for (name in names)
      {
        var candidate:Null<String> = resolveChildFile(dir, name);
        if (candidate == null) continue;

        try
        {
          var parsed:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(candidate));
          if (parsed != null) return parsed;
        }
        catch (e:Dynamic)
        {
          trace(' WARNING '.warning() + '[CodenameModHandler] Could not read "$candidate": $e');
        }
      }

      var parent:String = Path.directory(dir);
      if (parent == dir) break;
      dir = parent;
    }
    #end

    return null;
  }

  static function parseDocument(contents:String):Null<Xml>
  {
    try
    {
      var document:Xml = Xml.parse(contents);
      return document.firstElement();
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[CodenameModHandler] Malformed XML: $e');
      return null;
    }
  }

  static function attr(node:Xml, name:String, fallback:String):String
  {
    if (node == null) return fallback;

    var value:Null<String> = node.get(name);
    if (value == null || value.length == 0) return fallback;
    return StringTools.trim(value);
  }

  static function nodeText(node:Xml):String
  {
    var child:Null<Xml> = node.firstChild();
    if (child == null) return '';
    return StringTools.trim(child.nodeValue);
  }

  /**
   * `#RRGGBB` or `0xAARRGGBB` into the `0xAARRGGBB` the menus use.
   */
  static function parseColor(value:String):Int
  {
    if (value == null || value.length == 0) return 0xFF000000;

    var text:String = StringTools.trim(value);
    if (text.startsWith('#')) text = text.substr(1);
    if (text.startsWith('0x') || text.startsWith('0X')) text = text.substr(2);

    if (text.length == 6) text = 'FF' + text;
    if (text.length != 8) return 0xFF000000;

    var parsed:Null<Int> = Std.parseInt('0x' + text);
    return parsed == null ? 0xFF000000 : parsed;
  }
}
