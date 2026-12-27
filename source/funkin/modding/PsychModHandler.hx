package funkin.modding;

import haxe.Json;
import haxe.io.Path;
import flixel.FlxG;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import funkin.data.animation.AnimationData;
import funkin.data.character.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.character.CharacterData.CharacterRenderType;
import funkin.data.song.ChartEngine;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongData.SongTimeChange;
import funkin.data.song.importer.FNFLegacyData;
import funkin.data.song.importer.FNFLegacyData.PsychChartEvent;
import funkin.data.song.importer.FNFLegacyImporter;
import funkin.data.stage.StageData;
import funkin.data.stage.StageData.StageDataCharacter;
import funkin.data.stage.StageData.StageDataProp;
import funkin.data.story.level.LevelData;
import funkin.data.story.level.LevelRegistry;
import funkin.play.song.Song;
import funkin.util.Constants;
import funkin.util.FileUtil;

/**
 * Reads mods which were built for **Psych Engine** and exposes their content to V-Slice.
 *
 * Both formats live in the same `mods/` folder and are told apart by their metadata file:
 *
 * | | V-Slice | Psych Engine |
 * |---|---|---|
 * | metadata | `_polymod_meta.json` | `pack.json` |
 * | levels | `data/levels/*.json` | `weeks/*.json` |
 * | charts | `data/songs/<id>/<id>-chart.json` | `data/<song>/<song>-<difficulty>.json` |
 * | assets | `shared/images/...` | `images/...` (no `shared/` segment) |
 *
 * The chart format is Psych's `SwagSong`, which `FNFLegacyData` / `FNFLegacyImporter` already
 * parse (they were written for the chart editor's Psych import), so this class only has to
 * find the files and translate the week metadata.
 *
 * @see source-p/backend/WeekData.hx for the Psych side of the week format.
 */
@:nullSafety
class PsychModHandler
{
  /**
   * Name of the metadata file which marks a mod as a Psych Engine mod.
   */
  public static final PACK_FILE:String = 'pack.json';

  /**
   * Name of the metadata file Polymod requires before it will load a mod at all.
   */
  public static final VS_METADATA_FILE:String = '_polymod_meta.json';

  /**
   * API version written into a generated metadata file.
   *
   * Must satisfy `PolymodHandler.API_VERSION_RULE` (`>=0.8.0 <0.9.0`), otherwise Polymod rejects
   * the mod instead of loading it.
   */
  static final API_VERSION_FALLBACK:String = '0.8.0';

  /**
   * Folder inside a Psych mod which stores week files.
   */
  public static final WEEKS_FOLDER:String = 'weeks';

  /**
   * Folder inside a Psych mod which stores song charts, one folder per song.
   */
  public static final SONGS_FOLDER:String = 'data';

  /**
   * Folder inside a Psych mod which stores character JSON files.
   */
  public static final CHARACTERS_FOLDER:String = 'characters';

  /**
   * 角色 JSON 可能落在的目录，按顺序试。
   *
   * Psych 0.x 是 `characters/`；1.0 起有相当一部分模组把内容统一挪到 `data/`（歌曲都已经是
   * `data/songs/` 了，角色也跟着进 `data/characters/`）。只认前者的话，这类模组的
   * `healthbar_colors` / `healthicon` 会静默读不到，血条永远退回默认红绿 —— 表现就是
   * 「作者明明写了颜色，游戏里没变」。
   */
  static final CHARACTERS_FOLDERS:Array<String> = [CHARACTERS_FOLDER, 'data/characters'];

  /**
   * Folder inside a Psych mod which stores stage JSON files.
   */
  public static final STAGES_FOLDER:String = 'stages';

  /**
   * One week from a Psych mod, already reduced to what the menus need.
   */
  public static var weeks(get, never):Array<PsychWeek>;

  static var _weeks:Null<Array<PsychWeek>> = null;

  static function get_weeks():Array<PsychWeek>
  {
    if (_weeks == null) scan();
    return _weeks ?? [];
  }

  /**
   * Every Psych mod folder which was detected, in load order.
   */
  public static var modFolders(get, never):Array<String>;

  static var _modFolders:Null<Array<String>> = null;
  static final psychCharacterAtlasCache:Map<String, FlxAtlasFrames> = new Map<String, FlxAtlasFrames>();
  /** Base-game character atlases read straight from disk (see `loadBaseCharacterAtlas`). */
  static final baseCharacterAtlasCache:Map<String, FlxAtlasFrames> = new Map<String, FlxAtlasFrames>();
  /** XML-based health icons, decoded once per `<mod>:<icon>` pair. */
  static final psychIconAtlasCache:Map<String, FlxAtlasFrames> = new Map<String, FlxAtlasFrames>();

  /**
   * Cached results of {@link listJsonKeys}, keyed by folder name (`characters`, `stages`).
   *
   * Without this, every `CharacterData.fetchCharacterData` and every `StageRegistry` lookup walked
   * all enabled Psych mods and called `readDirectory` on each `characters/` / `stages/` folder. A
   * song with six characters and a custom stage did that a few dozen times before its first frame,
   * and the mods menu did it again per selection. The lists only change when a mod is installed or
   * toggled, which is exactly what {@link clearCaches} is for.
   */
  static final jsonKeyCache:Map<String, Array<String>> = [];

  /**
   * Cached chart paths, keyed by `<mod>\0<slug>\0<difficulty>`; an empty string means "not found".
   *
   * `findChartPath` is called once per (song, difficulty) when the song index is built and again by
   * the chart loader, and each miss lists every folder of the mod's `data/`. Caching the miss is the
   * part that matters: for a mod with one song and four difficulties, three of the four lookups are
   * misses and each one re-listed the whole tree.
   */
  static final chartPathCache:Map<String, String> = [];

  /**
   * `readDirectory` results, keyed by absolute path.
   *
   * `resolveModFileCase` is the funnel every mod file lookup goes through (charts, characters,
   * icons, scripts, shaders), and it used to `readDirectory` once per path segment plus two
   * `FileSystem` calls per segment for the directory guard. The chart index alone resolves a few
   * hundred paths at startup, so a single song start re-listed the same handful of folders
   * thousands of times - and on Android every `readDirectory` is a JNI round trip.
   *
   * A listing cannot change while the game runs except by installing or removing a mod, which goes
   * through `ModRegistry.refresh()` -> {@link clearCaches}. The per-session staleness that remains
   * (a mod writing files while it runs) is the same staleness the chart and JSON-key caches already
   * accept.
   */
  static final dirListingCache:Map<String, Array<String>> = [];

  /**
   * 只有 `stages/<id>.lua`、没有 `stages/<id>.json` 的舞台，形如 `<mod folder>/<id>`。
   *
   * Psych 的舞台类是按舞台 id 硬编码的，脚本舞台只要一个 `.lua` 就能成立：`StageData` 找不到
   * JSON 时用 `dummy()` 兜底，风景全由脚本 `makeLuaSprite` 建。所以这类舞台在 Psych 里是完全
   * 可用的，本引擎也得认得，否则 `StageRegistry` 拿不到舞台数据，玩家看到的是「舞台加载失败」。
   */
  static var _stageScriptKeys:Null<Array<String>> = null;

  static function get_modFolders():Array<String>
  {
    if (_modFolders == null) scan();
    return _modFolders ?? [];
  }

  /**
   * Whether the given mod directory is a Psych Engine mod.
   *
   * The verdict comes from `ModRegistry`, which reads every folder in `mods/` exactly once and
   * classifies it by its *own* metadata file (`pack.json` wins over the `_polymod_meta.json` this
   * engine generates for Psych mods). Keeping the decision there is what stops a Psych mod from
   * being read as V-Slice content, or the other way around.
   *
   * @param dirName The directory name inside `mods/`.
   * @return `true` if the mod ships a `pack.json`.
   */
  public static function isPsychMod(dirName:String):Bool
  {
    // MicroMod 是独立格式：带 `project.json` 的目录不属于 Psych，哪怕它的 `lua/` 里也有脚本。
    // 不排掉的话 `ModRegistry` 会把它当 Psych 模组并自动生成 `_polymod_meta.json`，
    // 两种格式就会同时认领同一个目录。
    if (funkin.modding.micromod.MicroModHandler.isMicroMod(dirName)) return false;

    return ModRegistry.isPsych(dirName);
  }

  /**
   * 资源是否放在 mod 根目录（`images/` `characters/` `stages/` `songs/`），而不是 `data/` 下。
   *
   * Psych 与 MicroMod 都是这种布局（V-Slice / AssetsMod 则把内容收在 `data/` + `shared/`）。
   * 判断「这个 mod 的资产要不要按根目录直读」时用这个，而不是 {@link isPsychMod} ——
   * 后者回答的是「元数据文件是 pack.json」，用来决定资产布局会把 MicroMod 漏掉。
   */
  public static function hasRootAssetLayout(dirName:Null<String>):Bool
  {
    if (dirName == null || dirName.length == 0) return false;
    return isPsychMod(dirName) || ModRegistry.isMicroMod(dirName);
  }

  /**
   * Drop every cached folder listing and resolved path.
   *
   * Called by `ModRegistry.refresh()`, i.e. whenever the game decides that what is in `mods/` may
   * have changed - a mod installed, removed, or enabled/disabled in the mods menu. Nothing else is
   * allowed to clear these, so there is one invalidation point instead of one per caller.
   *
   * The atlas caches are deliberately **not** cleared here: they hold decoded GPU-side textures, and
   * `FunkinMemory` already drops them on a state switch. Re-decoding a sparrow atlas because the
   * player toggled an unrelated mod would be a frame hitch for no benefit.
   */
  public static function clearCaches():Void
  {
    jsonKeyCache.clear();
    chartPathCache.clear();
    dirListingCache.clear();
    _characterOwners = null;
    _psychSongs = null;
    _weeks = null;
    _modFolders = null;
    _stageScriptKeys = null;

    // 下面这些是「按磁盘内容算出来」的结果，key 里**不含**模组启用集合：
    // 装了 / 停了一个 mod，同一个 `dad` 可能就指向另一份 JSON、同一首歌可能就落在另一个
    // 目录。不跟着失效的话，玩家在游戏里切开关后，血条颜色 / 图标 / 人声 / 音频路径要重启
    // 才更新（原来这四个 Map 一条都没清）。
    audioPathCache.clear();
    vocalsFileCache.clear();
    healthColorCache.clear();
    healthIconCache.clear();

    CodenameModHandler.clearCaches();
  }

  /**
   * Read a Psych mod's `pack.json`.
   *
   * @param dirName The directory name inside `mods/`.
   * @return The parsed pack data, or `null` when the mod has no readable `pack.json`.
   */
  public static function readPack(dirName:String):Null<PsychPack>
  {
    var packPath:Null<String> = modFilePath(dirName, PACK_FILE);
    if (packPath == null || !sys.FileSystem.exists(packPath)) return null;

    try
    {
      var raw:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(packPath));
      if (raw == null) return null;

      var pack:PsychPack = {
        folder: dirName,
        name: Reflect.hasField(raw, 'name') ? Std.string(Reflect.field(raw, 'name')) : dirName,
        description: Reflect.hasField(raw, 'description') ? Std.string(Reflect.field(raw, 'description')) : '',
        author: Reflect.hasField(raw, 'author') ? Std.string(Reflect.field(raw, 'author')) : '',
        version: Reflect.hasField(raw, 'version') ? Std.string(Reflect.field(raw, 'version')) : '',
        runsGlobally: Reflect.hasField(raw, 'runsGlobally') ? (Reflect.field(raw, 'runsGlobally') == true) : false,
        restart: Reflect.hasField(raw, 'restart') ? (Reflect.field(raw, 'restart') == true) : false,
        color: readColor(raw)
      };

      return pack;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read $PACK_FILE for mod "$dirName": $e');
      return null;
    }
  }

  /**
   * Read a Psych mod's menu icon.
   *
   * Psych names the icon `pack.png` at the root of the mod folder (or `pack-pixel.png` for a
   * crisp/pixel art variant), and the sheet may be animated: it is a strip of 150x150 frames
   * cycled at the pack's `iconFramerate`. The mods menu only shows a static preview, so the raw
   * bytes are enough - the first frame is what it displays.
   *
   * Served by `ModRegistry`, which already reads the same file while classifying the folder, so
   * there is only one implementation of "where is a mod's menu artwork".
   *
   * @param dirName The directory name inside `mods/`.
   * @return The PNG bytes, or `null` when the mod ships no pack icon.
   */
  public static function readPackIcon(dirName:String):Null<haxe.io.Bytes>
  {
    // 图标改成懒加载：启动扫描不再读 pack.png，第一次要显示时才读并缓存。
    return ModRegistry.iconBytesOf(dirName);
  }

  /**
   * Rescan every installed mod for Psych content.
   *
   * Called lazily by `weeks` / `modFolders`, and can be called by hand (for example from the
   * mods menu) to pick up mods which were added while the game was running.
   *
   * The folder listing and the format verdict both come from `ModRegistry`, so this pass only ever
   * looks at `pack.json` mods; a V-Slice mod's `weeks/` or `data/` folders belong to Polymod.
   *
   * ## This does NOT invalidate anything first
   *
   * It used to start with `PsychMods.refresh()`, which drops the registry's folder listing *and*
   * calls back into `clearCaches()` -- including the `_weeks` / `_modFolders` this function is
   * about to fill. That made `scan()` impossible to memoise from the outside: every caller which
   * wanted "make sure the scan happened" had to pay for a complete re-read of `mods/`, and
   * `LevelRegistry.fetchEntry()` asked for exactly that once per level lookup, so opening the
   * story menu re-read every mod 112 times (measured).
   *
   * Invalidation has exactly one entry point, `ModRegistry.refresh()`, which already clears
   * `_weeks` / `_modFolders` through {@link clearCaches}. Callers which genuinely want a re-read
   * (a mod installed while the game is running) must call `ModRegistry.refresh()` themselves --
   * `ModsMenu.reload()` does. Everything else should read {@link weeks}, which scans once.
   */
  public static function scan():Void
  {
    var folders:Array<String> = [];
    var found:Array<PsychWeek> = [];

    // MicroMod 的 `weeks/` 与 Psych 同格式（见 `MICROMOD_GUIDE.md`），所以它和 Psych 模组一起
    // 走同一套读取逻辑，产出同样的 `PsychWeek`。不并进来的话 `weeks/*.json` 就只是「被计数」，
    // 故事模式 / Freeplay / PlayState 全都看不到这些歌。
    var dirs:Array<String> = ModRegistry.psychDirs().copy();
    for (microDir in ModRegistry.microModDirs())
    {
      // `content: false` 的 MicroMod 只提供脚本/资源，不提供可玩内容（周目、歌曲）。
      if (!funkin.modding.micromod.MicroModHandler.hasContent(microDir)) continue;
      if (!dirs.contains(microDir)) dirs.push(microDir);
    }

    for (dirName in dirs)
    {
      // 与 Polymod 的启用列表保持一致：玩家在「Mod 管理」里取消勾选的 Psych 模组既不该
      // 出现在歌曲列表里，也不该继续提供资源/脚本。`isEnabled` 的语义与
      // `PolymodHandler.loadEnabledMods()` 相同（未配置=全启用、"全部禁用"哨兵=一个都不启用）。
      if (!ModRegistry.isEnabled(dirName))
      {
        trace('[PsychModHandler] Skipping disabled Psych mod: $dirName');
        continue;
      }

      folders.push(dirName);

      // One broken mod must never stop the scan: everything below touches the filesystem, and a
      // permission error / half-copied pack used to abort the loop and leave the menus with only
      // the mods that happened to be listed before it.
      try
      {
        ModRegistry.ensureVSliceMetadataFor(dirName);

        for (week in readWeeks(dirName))
        {
          found.push(week);
        }
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PsychModHandler] Could not read mod "$dirName": $e');
      }
    }

    _modFolders = folders;
    _weeks = found;
    // The song index is derived from the weeks, so it has to be rebuilt as well.
    _psychSongs = null;
    // Owner index depends on which mods are enabled, so it has to be rebuilt too.
    _characterOwners = null;

    if (folders.length > 0)
    {
      trace('[PsychModHandler] Detected ${folders.length} Psych Engine mod(s): ${folders.join(", ")}');
      trace('[PsychModHandler] Read ${found.length} week(s) from them.');

      reportAmbiguousCharacters();
    }

    // Codename Engine mods go through their own reader, but they produce the *same* `PsychWeek`
    // structure, so every consumer downstream - the story menu, freeplay, `PlayState` - keeps
    // working without knowing which engine a song came from.
    CodenameModHandler.scan();
    var codenameWeeks:Array<PsychWeek> = CodenameModHandler.weeks();

    if (codenameWeeks.length > 0)
    {
      found = found.concat(codenameWeeks);
      _weeks = found;
      // New weeks mean new songs; the index built above only knows the Psych ones.
      _psychSongs = null;
      trace('[PsychModHandler] Added ${codenameWeeks.length} week(s) from Codename Engine mod(s).');
    }
  }

  /**
   * Warn about characters that several enabled mods ship under the same name.
   *
   * Those are the ones which cannot be isolated: the asset registry merges every mod into a single
   * pool, so exactly one copy ever loads and the other mod's songs get the wrong sprites and icon.
   * Base-game characters are skipped on purpose - every mod shipping its own `bf` is normal, and a
   * mod replacing the base game's character is a supported override.
   */
  public static function reportAmbiguousCharacters():Void
  {
    #if sys
    var owners:Map<String, Array<String>> = characterOwners();

    for (name in owners.keys())
    {
      var list:Null<Array<String>> = owners.get(name);
      if (list == null || list.length < 2) continue;
      if (hasBaseCharacterJson(name)) continue;

      trace(' WARNING '.warning()
        + '[PsychModHandler] Character "$name" is shipped by ${list.length} mods (${list.join(", ")}); the merged asset pool can only load one of them, so the others will show the wrong sprites/icon.');
    }
    #end
  }

  // 为 Psych mod 生成 `_polymod_meta.json` 的逻辑已统一到 `ModRegistry.ensureVSliceMetadataFor()`。
  // 放在注册表里，是因为「这个文件夹是哪种格式」的判定只有一处，生成逻辑必须跟着同一份判定走；
  // 否则本类与注册表可能对同一个文件夹得出不同结论（这正是之前 Psych mod 被当成 V-Slice mod 的原因）。

  /**
   * Read every `weeks/*.json` file in a Psych mod.
   *
   * @param dirName The directory name inside `mods/`.
   * @return The parsed weeks, in file-name order so the result is deterministic.
   */
  public static function readWeeks(dirName:String):Array<PsychWeek>
  {
    var result:Array<PsychWeek> = [];

    #if sys
    var weeksDir:Null<String> = modFilePath(dirName, WEEKS_FOLDER);
    if (weeksDir == null || !sys.FileSystem.exists(weeksDir) || !sys.FileSystem.isDirectory(weeksDir)) return result;

    var fileNames:Array<String> = [];
    try
    {
      fileNames = sys.FileSystem.readDirectory(weeksDir);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not list "$weeksDir": $e');
      return result;
    }

    fileNames.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (fileName in fileNames)
    {
      if (!fileName.toLowerCase().endsWith('.json')) continue;

      // One unreadable week file must not take the whole mod's week list with it - mods that ship
      // a half-written JSON used to make every *other* week of the pack disappear.
      var week:Null<PsychWeek> = readWeek(dirName, Path.join([weeksDir, fileName]), fileName);
      if (week != null) result.push(week);
    }
    #end

    return result;
  }

  /**
   * Parse one Psych week file.
   *
   * @param dirName The mod folder the week belongs to.
   * @param weekPath The absolute path of the week JSON.
   * @param fileName The week JSON's file name, used to build a stable level id.
   * @return The parsed week, or `null` if it could not be read.
   */
  public static function readWeek(dirName:String, weekPath:String, fileName:String):Null<PsychWeek>
  {
    try
    {
      var raw:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(weekPath));
      if (raw == null) return null;

      var songs:Array<PsychWeekSong> = [];
      var rawSongs:Dynamic = Reflect.field(raw, 'songs');
      if (Std.isOfType(rawSongs, Array))
      {
        for (entry in (cast rawSongs : Array<Dynamic>))
        {
          var parsed:Null<PsychWeekSong> = readWeekSong(entry);
          if (parsed != null) songs.push(parsed);
        }
      }

      // Psych week files are named numerically ("1Hasshaku.json"), so the file base name is
      // used as the level id; the mod folder keeps ids unique between mods.
      var id:String = Path.withoutExtension(fileName).toLowerCase();

      var week:PsychWeek = {
        modFolder: dirName,
        id: '$dirName:$id',
        fileName: fileName,
        baseName: id,
        weekName: readString(raw, 'weekName', Path.withoutExtension(fileName)),
        storyName: readString(raw, 'storyName', ''),
        difficulties: readString(raw, 'difficulties', ''),
        weekBackground: readString(raw, 'weekBackground', 'stage'),
        weekBefore: readString(raw, 'weekBefore', ''),
        weekCharacters: readStringArray(raw, 'weekCharacters'),
        hideFreeplay: readBool(raw, 'hideFreeplay', false),
        hideStoryMode: readBool(raw, 'hideStoryMode', false),
        startUnlocked: readBool(raw, 'startUnlocked', true),
        songs: songs,
        color: readColor(raw)
      };

      return week;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read week "$fileName" in mod "$dirName": $e');
      return null;
    }
  }

  /**
   * Every song a Psych week declares, regardless of which menu it shows up in.
   */
  public static function getAllWeekSongs():Array<PsychWeekSong>
  {
    var result:Array<PsychWeekSong> = [];
    for (week in weeks)
    {
      for (song in week.songs)
        result.push(song);
    }
    return result;
  }

  /**
   * Find the chart file for a Psych song.
   *
   * Psych stores charts as `data/<song folder>/<song folder>-<difficulty>.json`, where the
   * folder name is the song's display name with spaces replaced by dashes and lowercased
   * (see `source-p/backend/Song.hx`). Chart files also often carry a difficulty suffix, so
   * the suffix is stripped to find the folder.
   *
   * @param modFolder The mod the song came from.
   * @param songName The song's display name, as written in the week file.
   * @param difficulty The requested difficulty (for example `hard`).
   * @return The absolute chart path, or `null` when no chart could be found.
   */
  public static function findChartPath(modFolder:String, songName:String, difficulty:String):Null<String>
  {
    if (modFolder == null || songName == null || difficulty == null) return null;

    var cacheKey:String = modFolder + '\u0000' + slugify(songName) + '\u0000' + difficulty.toLowerCase();

    var cached:Null<String> = chartPathCache.get(cacheKey);
    if (cached != null) return cached.length == 0 ? null : cached;

    var resolved:Null<String> = findChartPathUncached(modFolder, songName, difficulty);
    // Cache the miss as an empty string: `Map.get` cannot tell "absent" from "stored null".
    chartPathCache.set(cacheKey, resolved == null ? '' : resolved);
    return resolved;
  }

  /**
   * Uncached chart lookup; see {@link findChartPath}.
   */
  static function findChartPathUncached(modFolder:String, songName:String, difficulty:String):Null<String>
  {
    // Codename Engine keeps charts in `songs/<song>/charts/<difficulty>.json`, a whole different
    // tree from Psych's `data/<song>/<song>-<difficulty>.json`. The Codename handler owns that
    // layout; asking it here keeps the "where do charts live" knowledge in exactly one place.
    if (ModRegistry.isCodename(modFolder))
    {
      return CodenameModHandler.findChartPath(modFolder, songName, difficulty);
    }

    // 谱面可能在两个位置：Psych 的 `data/<song>/`，或 MicroMod 的 `songs/<song>/`
    // （`MICROMOD_GUIDE.md` 把 `songs/` 定为音频目录，实际谱面也放同一层，见 `findChartInFolder`
    // 对「文件名就是难度」的兼容）。两个根都试，够便宜：`exists` 一次。
    var roots:Array<String> = [];
    for (folder in [SONGS_FOLDER, 'songs'])
    {
      final candidate:Null<String> = modFilePath(modFolder, folder);
      if (candidate == null) continue;
      if (!sys.FileSystem.exists(candidate) || !sys.FileSystem.isDirectory(candidate)) continue;
      if (!roots.contains(candidate)) roots.push(candidate);
    }

    if (roots.length == 0) return null;

    // The chart folder is named after the song, but the display name can carry punctuation the
    // folder does not: `Show Time!` lives in `data/show-time/`, and using the raw display name
    // looked for `data/show-time!/`, so the song silently never got a chart and never showed up
    // in the menus. Try the slugified name first (Psych's own convention) and keep the raw
    // spellings as fallbacks for mods which do keep punctuation in their folder names.
    var folderNames:Array<String> = [];
    for (candidate in [formatToSongPath(songName), slugify(songName), songName.toLowerCase().replace(' ', '-'), songName.toLowerCase()])
    {
      if (candidate == null || candidate.length == 0) continue;
      if (!folderNames.contains(candidate)) folderNames.push(candidate);
    }

    if (folderNames.length == 0) return null;

    for (songsRoot in roots)
    {
      for (folderName in folderNames)
      {
        var dir:String = Path.join([songsRoot, folderName]);
        if (!sys.FileSystem.exists(dir) || !sys.FileSystem.isDirectory(dir)) continue;

        var chartPath:Null<String> = findChartInFolder(dir, folderName, difficulty);
        if (chartPath != null) return chartPath;
      }

      // Fall back to scanning: Psych mods sometimes name the folder after the chart file instead of
      // the song (for example `REDROOM-hard.json` inside `REDROOM/`), so also accept folders whose
      // name matches once a trailing difficulty suffix is stripped.
      var subFolders:Array<String> = [];
      try
      {
        subFolders = sys.FileSystem.readDirectory(songsRoot);
      }
      catch (e:Dynamic)
      {
        subFolders = [];
      }

      for (sub in subFolders)
      {
        var full:String = Path.join([songsRoot, sub]);
        if (!sys.FileSystem.isDirectory(full)) continue;

        var subLower:String = sub.toLowerCase();
        var normalized:String = stripDifficultySuffix(subLower);

        var matches:Bool = false;
        for (folderName in folderNames)
        {
          if (folderName == subLower || folderName == normalized || folderName == slugify(subLower))
          {
            matches = true;
          }
        }
        if (!matches) continue;

        var chartPath:Null<String> = findChartInFolder(full, normalized, difficulty);
        if (chartPath != null) return chartPath;
      }
    }

    // Hybrid mods exist: a Psych-compatible `pack.json` on top of Codename's `songs/<id>/charts`
    // tree. Try that layout before giving up, so the mod's songs still play.
    return CodenameModHandler.findChartPath(modFolder, songName, difficulty);
  }

  /**
   * 在硬盘上找一首歌的伴奏 / 人声文件。
   *
   * 分两种来源，顺序不能反：
   *
   * 1. **Psych 歌**（`psychSongs` 里有条目）：按已解析的 mod 目录 + 谱面所在子目录找。
   * 2. **V-Slice 歌**（没有 psych 条目）：扫**所有**已安装 mod 的 `songs/<songId>/`。
   *
   * 第 2 条是关键。原实现遇到非 Psych 歌直接 `return null`，于是这类歌只能走
   * `songs:assets/songs/<歌>/Inst.ogg` 这个 asset 符号；一旦 Polymod 的符号解析没命中
   * （实测 `Sunday V-Slice Port` 的 `valentine` 就是这种情况），lime 会去
   * `AudioBuffer.loadFromFile(null)`，然后崩在 `HTTPRequest` 的空错误值上。
   * 文件明明就在 `mods/<mod>/songs/valentine/` 里，没必要因为"没走 Psych 注册表"就找不到。
   *
   * 大小写不敏感匹配：mod 作者写的文件名经常和谱面里声明的不一致。
   */
  public static function findSongAudioPath(songId:String, fileName:String):Null<String>
  {
    if (songId == null || songId.length == 0) return null;
    if (fileName == null || fileName.length == 0) return null;

    // 结果缓存：`songAudioExists` / `cacheSongAudio` / `loadSongAudio` 会反复问同一对
    // (歌, 文件)，而每次未命中都要把 17 个 mod 目录各 readDirectory 两趟。
    // mod 在运行期不会变，所以按 (歌, 文件名小写) 缓存"找到了哪条路径"或空串即可。
    var cacheKey:String = songId.toLowerCase() + '/' + fileName.toLowerCase();
    if (audioPathCache.exists(cacheKey))
    {
      var cached:Null<String> = audioPathCache.get(cacheKey);
      return (cached == null || cached == '') ? null : cached;
    }
    var resolved:Null<String> = findSongAudioPathUncached(songId, fileName);
    audioPathCache.set(cacheKey, resolved == null ? '' : resolved);

    // 未命中只在这里说一句（负结果会被缓存，所以一个 (歌, 文件) 只说一次）。
    // 「某首歌没声音」的反馈如果没有这条，只能靠猜；有了它，日志直接给出试过的候选名，
    // 下次照文件名加一条别名或修一条路径就行。
    if (resolved == null)
    {
      final lowered:String = fileName.toLowerCase();
      if (lowered.indexOf('inst') == 0 || lowered.indexOf('voice') == 0)
      {
        trace('[PsychModHandler] 音轨未找到：歌=$songId 文件=$fileName 候选=${audioFileNameCandidates(fileName).join("/")}');
      }
    }

    return resolved;
  }

  /**
   * 未走缓存的查找（见 `findSongAudioPath`）。
   */
  static function findSongAudioPathUncached(songId:String, fileName:String):Null<String>
  {
    #if sys
    if (songId == null || songId.length == 0) return null;
    if (fileName == null || fileName.length == 0 || fileName.indexOf('/') >= 0 || fileName.indexOf('\\') >= 0) return null;

    // `'Inst'` / `'Inst.ogg'` 都接受：调用方（铺面编辑器、`Song`、`LoadingState`）两种写法都有人用，
    // 而磁盘上的文件一定带扩展名。`source-p` 的 `Paths.returnSound()` 只拼 `SOUND_EXT` 一种，
    // 名字不带扩展名时它就永远拼不出 `Inst.ogg` —— 这正是「有谱面没声音」的来源。
    final fileNames:Array<String> = audioFileNameCandidates(fileName);

    var entry:Null<PsychSong> = psychSongs.get(songId);

    if (entry != null)
    {
      var songsRoot:Null<String> = modFilePath(entry.modFolder, 'songs');

      // ★ 这以前是 `if (songsRoot == null || !exists) return null;`：一个模组没有 `songs/`
      //   目录就**直接放弃**，连下面「扫所有模组」的兜底都不跑。改成条件块，找不到继续往下走。
      if (songsRoot != null && sys.FileSystem.exists(songsRoot) && sys.FileSystem.isDirectory(songsRoot))
      {
        var folderNames:Array<String> = [];

        // 真实目录名优先：Codename 的歌曲文件夹常叫 `blissful-chart`（作者用它的编辑器建的），
        // 而歌名只有 `Blissful`。光靠 slug 永远匹配不上，歌就"有谱面没音频"。
        if (ModRegistry.isCodename(entry.modFolder))
        {
          var realFolder:Null<String> = CodenameModHandler.songFolder(entry.modFolder, entry.name);
          if (realFolder != null && realFolder.length > 0) folderNames.push(realFolder);
        }

        if (entry.charts.length > 0 && entry.charts[0].path != null)
        {
          var chartDir:String = StringTools.replace(Path.directory(entry.charts[0].path), '\\', '/');
          var chartFolder:String = chartDir.split('/').pop() ?? '';
          // `charts` 只是谱面容器，不是歌曲目录；把它当候选只会白扫一趟。
          if (chartFolder.length > 0 && chartFolder.toLowerCase() != CodenameModHandler.CHARTS_FOLDER && !folderNames.contains(chartFolder))
          {
            folderNames.push(chartFolder);
          }
        }

        for (candidate in [slugify(entry.name), songId])
        {
          if (candidate != null && candidate.length > 0 && !folderNames.contains(candidate)) folderNames.push(candidate);
        }

        var found:Null<String> = findAudioInSongsRoot(songsRoot, folderNames, fileNames);
        if (found != null) return found;

        // 再兜一次「文件夹名 = <歌名 slug>-chart」：Codename 编辑器的默认命名。
        var charted:Array<String> = [];
        for (candidate in folderNames)
        {
          if (candidate == null || candidate.length == 0) continue;
          if (!charted.contains('$candidate-chart')) charted.push('$candidate-chart');
        }

        found = findAudioInSongsRoot(songsRoot, charted, fileNames);
        if (found != null) return found;
      }

      // 谱面同目录兜底：有些模组把 `Inst.ogg` 放在 `data/<song>/` 里（和谱面同级）。
      // Psych 自己不认这种布局，但文件确实在那儿，不查就等于「有谱面没声音」。
      if (entry.charts.length > 0 && entry.charts[0].path != null)
      {
        var beside:Null<String> = findAudioInDir(Path.directory(entry.charts[0].path), fileNames);
        if (beside != null) return beside;
      }
    }

    // 不是 Psych 歌（或者是上面都没命中）：按 songId 在各类 mod 的 songs/ 目录里碰运气。
    var root:Null<String> = modsRoot();
    if (root == null) return null;

    var folderNames:Array<String> = [songId];
    var slug:String = slugify(songId);
    if (slug != null && slug.length > 0 && slug != songId) folderNames.push(slug);

    // 同一个 songId 可能被多个模组提供（实测这台机器上有 25 个 id 是重复的：
    // `bopeebo` 在 basegame / FIRE / SKYREBORN 里各有一份）。这一支不知道歌属于哪个模组，
    // 但**元数据与音频必须来自同一个模组** —— 否则观众听到的是 A 模组的伴奏配 B 模组的人声。
    //
    // 谁赢由 Polymod 决定：`Polymod.init({dirs})` 是「后面的覆盖前面的」，所以音频也按
    // `dirs` 的**倒序**找，先命中后加载（覆盖）的那个模组。剩下的模组接在后面兜底。
    final orderedDirs:Array<String> = [];

    final loadOrder:Array<String> = ModRegistry.enabledLoadableDirs();
    var orderIndex:Int = loadOrder.length - 1;
    while (orderIndex >= 0)
    {
      final dir:String = loadOrder[orderIndex];
      if (!orderedDirs.contains(dir)) orderedDirs.push(dir);
      orderIndex--;
    }

    for (modDir in listInstalledModDirs())
    {
      if (!orderedDirs.contains(modDir)) orderedDirs.push(modDir);
    }

    for (modDir in orderedDirs)
    {
      var songsRoot:String = Path.join([root, modDir, 'songs']);
      if (!sys.FileSystem.exists(songsRoot) || !sys.FileSystem.isDirectory(songsRoot)) continue;

      var found:Null<String> = findAudioInSongsRoot(songsRoot, folderNames, fileNames);
      if (found != null) return found;
    }
    #end

    return null;
  }

  /**
   * 音轨文件名 → 一组候选文件名。
   *
   * `'Inst'` → `Inst.ogg` / `Inst.mp3` / `Inst.wav` / `Inst.flac`；
   * `'Inst.ogg'` → 原名优先，再试其它容器（有的模组只带了 mp3）。
   */
  static function audioFileNameCandidates(fileName:String):Array<String>
  {
    var base:String = fileName;
    var hasExtension:Bool = false;

    final dot:Int = base.lastIndexOf('.');
    if (dot > 0)
    {
      final ext:String = base.substr(dot).toLowerCase();
      if (AUDIO_EXTENSIONS.indexOf(ext) >= 0)
      {
        hasExtension = true;
        base = base.substr(0, dot);
      }
    }

    final bases:Array<String> = [base];
    for (alias in audioBaseAliases(base))
    {
      if (!bases.contains(alias)) bases.push(alias);
    }

    final result:Array<String> = [];
    if (hasExtension) result.push(fileName);

    for (name in bases)
    {
      for (ext in AUDIO_EXTENSIONS)
      {
        final candidate:String = name + ext;
        if (!result.contains(candidate)) result.push(candidate);
      }
    }

    return result;
  }

  /**
   * 同一条音轨在模组里可能的几种叫法。
   *
   * Psych 自己写的是复数 `Voices.ogg`（`source-p` 的 `Paths.voices()` 拼的就是这个），
   * 但相当一部分模组只放了单数的 `Voice.ogg`（甚至 `Vocals.ogg`）—— 名字差一个 `s`，
   * 文件名比对就永远命中不了，表现就是「只有伴奏、没有人声」。
   *
   * 只有**名字里带 voices / voice / vocals** 的文件才展开别名，`Inst` 这类不受影响。
   */
  static function audioBaseAliases(base:String):Array<String>
  {
    final result:Array<String> = [];
    final lower:String = base.toLowerCase();

    // 前缀部分（`voices-Player` 的 `-Player`）原样保留，只换前面的词。
    var suffixPart:String = '';
    final dash:Int = lower.indexOf('-');
    if (dash > 0) suffixPart = base.substr(dash);

    if (lower == 'voices' || lower.startsWith('voices-'))
    {
      result.push('Voice' + suffixPart);
    }
    else if (lower == 'voice' || lower.startsWith('voice-'))
    {
      result.push('Voices' + suffixPart);
    }
    else if (lower == 'vocals' || lower.startsWith('vocals-'))
    {
      result.push('Voice' + suffixPart);
      result.push('Voices' + suffixPart);
    }

    return result;
  }

  /** 音轨可能用到的容器。顺序就是查找顺序：桌面/网页两种 Psych 默认值都排在最前。 */
  static final AUDIO_EXTENSIONS:Array<String> = ['.ogg', '.mp3', '.wav', '.flac'];

  /// `findSongAudioPath` 的缓存：`'<歌>/<文件小写>' -> 路径（'' 表示找不到）`。
  static var audioPathCache:Map<String, String> = [];

  /**
   * 在某个 `songs/` 根下按候选目录名 + 文件名找音频（都是大小写不敏感）。
   */
  static function findAudioInSongsRoot(songsRoot:String, folderNames:Array<String>, fileNames:Array<String>):Null<String>
  {
    #if sys
    if (songsRoot == null || !sys.FileSystem.exists(songsRoot) || !sys.FileSystem.isDirectory(songsRoot)) return null;
    if (fileNames == null || fileNames.length == 0) return null;

    var available:Array<String> = [];
    try
    {
      available = sys.FileSystem.readDirectory(songsRoot);
    }
    catch (e:Dynamic)
    {
      return null;
    }

    for (folderName in folderNames)
    {
      if (folderName == null || folderName.length == 0) continue;

      // 先在真实目录名里做大小写不敏感匹配 —— Windows 上无所谓，但换到 Linux 就必需。
      var realFolder:Null<String> = null;
      for (candidate in available)
      {
        if (candidate.toLowerCase() == folderName.toLowerCase())
        {
          realFolder = candidate;
          break;
        }
      }
      if (realFolder == null) continue;

      var songDir:String = Path.join([songsRoot, realFolder]);

      var found:Null<String> = findAudioInDir(songDir, fileNames);
      if (found != null) return found;

      // Codename Engine keeps the audio one level deeper than Psych does:
      // `songs/<song>/song/Inst.ogg` instead of `songs/<song>/Inst.ogg`. Probing this here
      // covers Codename mods and any Psych mod that copied that layout, without making the
      // caller care which engine the song came from.
      found = findAudioInDir(Path.join([songDir, CodenameModHandler.AUDIO_FOLDER]), fileNames);
      if (found != null) return found;
    }
    #end

    return null;
  }

  /**
   * 在一个目录里按候选文件名找音频（大小写不敏感）。
   *
   * 先直接拼路径（Windows 上快且大小写无关），再 `readDirectory` 逐项小写比对 ——
   * 后者是 Linux/Android 上必须的那一步。
   */
  static function findAudioInDir(dir:String, fileNames:Array<String>):Null<String>
  {
    #if sys
    if (dir == null || dir.length == 0) return null;
    if (!sys.FileSystem.exists(dir) || !sys.FileSystem.isDirectory(dir)) return null;
    if (fileNames == null || fileNames.length == 0) return null;

    for (name in fileNames)
    {
      final direct:String = Path.join([dir, name]);
      if (sys.FileSystem.exists(direct)) return direct;
    }

    var listing:Array<String> = [];
    try
    {
      listing = sys.FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic)
    {
      return null;
    }

    for (name in fileNames)
    {
      final lowered:String = name.toLowerCase();
      for (candidate in listing)
      {
        if (candidate.toLowerCase() == lowered) return Path.join([dir, candidate]);
      }
    }
    #end

    return null;
  }


  /**
   * 读 Psych 角色 JSON 的 `vocals_file`（`source-p/objects/Character.hx:194`）。
   *
   * Psych 用它改写默认的人声后缀：玩家轨默认 `Voices-Player.ogg`、对手轨默认
   * `Voices-Opponent.ogg`，写了 `vocals_file` 就用 `Voices-<该值>.ogg`。
   * V-Slice 的谱面元数据不带这个字段，所以只能回到角色 JSON 读。
   *
   * 结果带缓存（含"没写这个字段"的负缓存）：`buildVoiceList` 在预加载和实际播放时
   * 会被反复调用，不能每轮都去读盘。
   *
   * @return 后缀名（不含前导 `-`）；角色不是 Psych 的或没写该字段时返回 null。
   */
  public static function readPsychCharacterVocalsFile(characterId:String, ?modFolder:Null<String> = null):Null<String>
  {
    #if sys
    if (characterId == null || characterId.length == 0) return null;

    final cacheKey:String = (modFolder == null ? '' : modFolder.toLowerCase() + '@/') + characterId;
    if (vocalsFileCache.exists(cacheKey))
    {
      final cached:Null<String> = vocalsFileCache.get(cacheKey);
      return (cached == null || cached.length == 0) ? null : cached;
    }

    var value:String = '';

    final key:Null<String> = psychCharacterKeyFromId(characterId);
    if (key != null)
    {
      final parts:Null<Array<String>> = splitKey(key);
      if (parts != null) value = readVocalsFileFromPath(modFilePath(parts[0], '$CHARACTERS_FOLDER/${parts[1]}.json'));
    }
    else
    {
      // 裸角色名：先读当前 mod 的同名角色，再猜唯一提供它的 mod。
      if (modFolder != null && modFolder.length > 0)
      {
        value = readVocalsFileFromPath(modFilePath(modFolder, '$CHARACTERS_FOLDER/$characterId.json'));
      }
      if (value.length == 0)
      {
        final owner:Null<String> = ownerModForCharacter(characterId);
        if (owner != null) value = readVocalsFileFromPath(modFilePath(owner, '$CHARACTERS_FOLDER/$characterId.json'));
      }
    }

    vocalsFileCache.set(cacheKey, value);
    return value.length == 0 ? null : value;
    #else
    return null;
    #end
  }

  /// `'<mod>@/<角色 ID> -> vocals_file'`（空串 = 没有该字段）。
  static var vocalsFileCache:Map<String, String> = [];

  static function readVocalsFileFromPath(path:Null<String>):String
  {
    #if sys
    if (path == null || !sys.FileSystem.exists(path)) return '';
    try
    {
      final raw:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(path));
      final declared:Null<String> = readOptionalString(raw, 'vocals_file');
      if (declared == null) return '';

      final trimmed:String = StringTools.trim(declared);
      // 有的 mod 写成 `-Player`，有的写 `Player`；统一成不带前导连字符的后缀。
      return trimmed.startsWith('-') ? trimmed.substr(1) : trimmed;
    }
    catch (e:Dynamic) {}
    #end
    return '';
  }

  /**
   * Parse a Psych chart into the legacy data structure, ready to be migrated.
   *
   * @param chartPath Absolute path of the Psych chart JSON.
   * @param variant The chart's variation (`default` for the song's own charts), used to pick the
   *                right metadata file when the chart has to be converted.
   * @return The parsed chart, or `null` if it could not be read.
   */
  public static function readChart(chartPath:String, ?variant:Null<String> = null):Null<FNFLegacyData>
  {
    if (chartPath == null || !sys.FileSystem.exists(chartPath)) return null;

    try
    {
      var contents:Null<String> = PsychJson.readText(chartPath);
      if (contents == null) return null;

      // Older Psych charts wrap the song in a `song` object, but some ship the fields at the top
      // level with `song` holding the song's *name*. `FNFLegacyData` only understands the wrapped
      // form, so unwrapped charts are wrapped here before parsing.
      var normalized:Null<String> = normalizeChartJson(contents, chartPath, variant);
      if (normalized == null) return null;

      return FNFLegacyImporter.parseLegacyDataRaw(normalized, chartPath);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read Psych chart "$chartPath": $e');
      return null;
    }
  }

  /**
   * 收集构建一首 Psych/Codename 歌需要读的 json 文件路径（只做存在性探测，不读内容）。
   *
   * 供 Freeplay 的异步加载使用：主线程先算出路径清单，后台线程 `File.getContent`
   * 把内容读成字符串，再切回主线程构建 `Song`（见 `buildSongWithPreloaded`）。
   */
  public static function collectSongFilePaths(id:String):Array<String>
  {
    var paths:Array<String> = [];
    #if sys
    var entry:Null<PsychSong> = psychSongs.get(id);
    if (entry == null) return paths;

    final seen:Map<String, Bool> = [];
    function add(path:String):Void
    {
      if (path == null || seen.exists(path)) return;
      if (!sys.FileSystem.exists(path) || sys.FileSystem.isDirectory(path)) return;
      seen.set(path, true);
      paths.push(path);
    }

    for (chart in entry.charts)
    {
      if (chart == null || chart.path == null) continue;
      add(chart.path);

      final variant:Null<String> = chart.variant;
      final dirs:Array<String> = [];
      var dir:String = haxe.io.Path.directory(chart.path);
      for (_ in 0...3)
      {
        if (dir == null || dir.length == 0 || dirs.contains(dir)) break;
        dirs.push(dir);
        final parent:String = haxe.io.Path.directory(dir);
        if (parent == dir) break;
        dir = parent;
      }

      for (folder in dirs)
      {
        if (variant != null && variant.length > 0) add(haxe.io.Path.join([folder, 'events-$variant.json']));
        add(haxe.io.Path.join([folder, 'events.json']));
        if (variant != null && variant.length > 0) add(haxe.io.Path.join([folder, 'meta-$variant.json']));
        add(haxe.io.Path.join([folder, 'meta.json']));
      }
    }

    // 曲师元数据（`data/<song>/<song>-metadata.json` / `metadata.json`）走大小写不敏感解析，
    // 在派发后台线程前先在主线程上解析成真实路径。
    for (fileName in ['${entry.name}-metadata.json', 'metadata.json'])
    {
      final path:Null<String> = modFilePath(entry.modFolder, 'data/${entry.name}/$fileName');
      if (path != null) add(path);
    }
    #end
    return paths;
  }

  /** 后台线程：把清单里的文件读成字符串（键用 `PsychJson.normalizePath`）。 */
  public static function readSongFileTexts(paths:Array<String>):Map<String, String>
  {
    final files:Map<String, String> = new Map<String, String>();
    #if sys
    for (path in paths)
    {
      try
      {
        files.set(PsychJson.normalizePath(path), sys.io.File.getContent(path));
      }
      catch (e:Dynamic) {}
    }
    #end
    return files;
  }

  /**
   * 用后台线程预读好的文件内容构建一首 Psych/Codename 歌。
   *
   * 真正的解析/构建仍在主线程执行（与 source-nf 的 BackendThread 读盘 + MainLoop.runInMainThread
   * 解析一致），读盘这一步被挪到了后台。
   */
  public static function buildSongWithPreloaded(id:String, files:Map<String, String>):Null<Song>
  {
    try
    {
      return PsychJson.withPreloadedFiles(files, () -> buildSong(id));
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not build Psych song "$id": $e');
      return null;
    }
  }

  /**
   * Read a song's sibling events file - the engine's authoritative event file, shared by every
   * difficulty - as `[[time, [[name, value1, value2]]], ...]`.
   *
   * Two layouts are read, because the three engines disagree:
   *
   * - **Psych**: `events.json` next to the chart, `{"song": {"events": [[time, [[name, v1, v2]]]]}}`
   *   (or the same array at the root). Many Psych charts ship an *empty* `events` array and keep
   *   every modchart event here instead; without this read those events - and with them the
   *   `custom_events/*.lua` scripts they drive - never fire.
   * - **Codename**: `events.json` / `events-<variant>.json` at the song folder,
   *   `{"events": [{"name": "Camera Zoom", "time": 0.95, "params": [...]}]}`. Its `params` map onto
   *   `value1` / `value2`, and the whole row is handed to `PsychEventBridge`, so a Codename event
   *   whose name also exists in Psych (`Camera Zoom` -> `Zoom Camera`) still takes effect while the
   *   rest at least reaches the mod's own `data/events/<name>.hx` script.
   *
   * @param chartPath Absolute path of the chart the events belong to.
   * @param variant The chart's variant, to prefer `events-<variant>.json`.
   * @return The events, or `null` when there is no events file or it holds nothing usable.
   */
  public static function readExternalEvents(chartPath:String, ?variant:Null<String> = null):Null<Array<PsychChartEvent>>
  {
    #if sys
    var fileNames:Array<String> = [];
    if (variant != null && variant.length > 0) fileNames.push('events-$variant.json');
    fileNames.push('events.json');

    // The chart may sit in `charts/` or `charts/<variant>/`, while the events file always lives at
    // the song folder's root; walk up a couple of levels so both layouts are covered.
    var dir:String = haxe.io.Path.directory(chartPath);
    var dirs:Array<String> = [];
    for (level in 0...3)
    {
      if (dir == null || dir.length == 0 || dirs.contains(dir)) break;
      dirs.push(dir);
      var parent:String = haxe.io.Path.directory(dir);
      if (parent == dir) break;
      dir = parent;
    }

    for (folder in dirs)
    {
      for (fileName in fileNames)
      {
        var eventsPath:String = haxe.io.Path.join([folder, fileName]);
        if (!sys.FileSystem.exists(eventsPath)) continue;

        var parsed:Null<Array<PsychChartEvent>> = parseEventsFile(eventsPath);
        if (parsed != null && parsed.length > 0) return parsed;
      }
    }
    #end

    return null;
  }

  /**
   * Parse one events file in either engine's shape.
   *
   * @param eventsPath Absolute path of the `events*.json` file.
   */
  static function parseEventsFile(eventsPath:String):Null<Array<PsychChartEvent>>
  {
    #if sys
    try
    {
      var raw:Dynamic = PsychJson.parse(PsychJson.readText(eventsPath));
      if (raw == null) return null;

      var songField:Dynamic = Reflect.field(raw, 'song');
      var list:Dynamic = songField != null ? Reflect.field(songField, 'events') : Reflect.field(raw, 'events');
      if (list == null || !Std.isOfType(list, Array)) return null;

      final result:Array<PsychChartEvent> = PsychModHandler.parseEventArray(cast list);

      if (result.length > 0)
      {
        trace(' INFO '.info() + '[PsychModHandler] Loaded ${result.length} events from "$eventsPath".');
        return result;
      }
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read "$eventsPath": $e');
    }
    #end

    return null;
  }

  /**
   * 解析 `events.json` 里的事件数组（Psych / V-Slice / Codename 三种形状）。
   *
   * 从 `parseEventsFile()` 里抽出来，因为编辑器的「事件 JSON 对话框」手上是一段
   * **还没落盘的编辑文本**：它必须先解析校验、确认没问题才写盘，不能反过来
   * （先写盘再解析 → 解析失败时坏 JSON 已经进文件）。
   *
   * @param list 已经从 JSON 取出的 `events` 数组。
   * @return 解析出的事件；形状完全对不上时返回空数组（不是 null，调用方少判一层）。
   */
  public static function parseEventArray(list:Array<Dynamic>):Array<PsychChartEvent>
  {
    var result:Array<PsychChartEvent> = [];

    for (entry in (list:Array<Dynamic>))
    {
      if (entry == null) continue;

      // ---- Psych: `[time, [[name, value1, value2], ...]]` ----
      if (Std.isOfType(entry, Array))
      {
      var arr:Array<Dynamic> = cast entry;
      if (arr.length < 2) continue;

      var time:Float = Std.parseFloat(arr[0]);
      if (Math.isNaN(time)) continue;

      var group:Dynamic = arr[1];
      if (group == null || !Std.isOfType(group, Array)) continue;

      var groupArr:Array<Dynamic> = cast group;

      // 少包一层：`[time, [name, value1, value2]]`。
      //
      // Psych 自己的写入器总是打两层（一个时间点可以挂多个事件），但手改过的文件、
      // 以及某些第三方工具导出的 `events.json` 只有一层。旧代码把它当成"事件列表"
      // 遍历，里面每一项是字符串 ⇒ 全被跳过 ⇒ 整份文件被判成「没有事件」，
      // 表现就是「这个 mod 的事件编辑器里读不到」。
      if (groupArr.length > 0 && !Std.isOfType(groupArr[0], Array) && !Reflect.isObject(groupArr[0]))
      {
        pushPsychEvent(result, time, groupArr);
        continue;
      }

      for (ev in groupArr)
      {
        if (ev == null || !Std.isOfType(ev, Array)) continue;
        pushPsychEvent(result, time, cast ev);
      }

      continue;
      }

      // ---- V-Slice: `{"t": 1234, "e": "ZoomCamera", "v": {...}}` ----
      //
      // 有些 mod 的 `events.json` 是直接从 V-Slice 谱面导出来的。名字不在 Psych 的
      // 名字表里，但至少要把事件本身读进来（改名留给人自己判断），否则编辑器里
      // 这条时间线是空的，保存一次就把作者写的事件全抹掉了。
      var vsliceKind:Dynamic = Reflect.field(entry, 'e');
      if (vsliceKind != null && !Std.isOfType(entry, Array))
      {
      var vsliceName:String = Std.string(vsliceKind);
      if (vsliceName.length == 0) continue;

      var tRaw:Dynamic = Reflect.field(entry, 't');
      var tVal:Float = tRaw == null ? 0 : Std.parseFloat(Std.string(tRaw));
      if (Math.isNaN(tVal)) tVal = 0;

      var v1:String = '';
      var v2:String = '';
      var vField:Dynamic = Reflect.field(entry, 'v');
      if (Reflect.isObject(vField))
      {
        // 取前两个标量字段当 value1 / value2：Psych 只有两个槽，多的信息本来也存不下。
        for (key in Reflect.fields(vField))
        {
          var raw:Dynamic = Reflect.field(vField, key);
          if (raw == null || Reflect.isObject(raw) || Std.isOfType(raw, Array)) continue;
          if (v1.length == 0) v1 = Std.string(raw) else if (v2.length == 0) v2 = Std.string(raw);
          if (v2.length > 0) break;
        }
      }

      result.push({time: tVal, name: vsliceName, value1: v1, value2: v2});
      continue;
      }

      // ---- Codename: `{"name": "...", "time": 6956.5, "params": [...]}` ----
      var rawName:Dynamic = Reflect.field(entry, 'name');
      if (rawName == null) continue;

      var name:String = Std.string(rawName);
      if (name.length == 0) continue;

      var rawTime:Dynamic = Reflect.field(entry, 'time');
      var time:Float = rawTime == null ? 0 : Std.parseFloat(Std.string(rawTime));
      if (Math.isNaN(time)) time = 0;

      var value1:String = '';
      var value2:String = '';
      var params:Dynamic = Reflect.field(entry, 'params');
      if (Std.isOfType(params, Array))
      {
      var list2:Array<Dynamic> = cast params;
      if (list2.length > 0 && list2[0] != null) value1 = Std.string(list2[0]);
      if (list2.length > 1 && list2[1] != null) value2 = Std.string(list2[1]);
      }

      // Codename's `Camera Zoom` is `[relative?, zoom, camera, ...]`, while Psych's `Zoom Camera`
      // reads the zoom out of `value1`. Same intent, different slot - rewrite it so the built-in
      // zoom path actually applies instead of the event landing on a name nobody handles.
      if (name == 'Camera Zoom')
      {
      var zoom:String = value2;
      name = 'Zoom Camera';
      value1 = zoom;
      value2 = '';
      }

      result.push({time: time, name: name, value1: value1, value2: value2});
    }
    return result;
  }

  /**
   * 把一条 Psych 事件（`[name, value1, value2]`）追加进结果。
   *
   * `events.json` 里同一条时间点下的事件可以只有一个（少包一层），也可以是一串，
   * 两种形状最终都走这一个入口，省得两边各写一遍下标判断。
   */
  static function pushPsychEvent(result:Array<PsychChartEvent>, time:Float, fields:Array<Dynamic>):Void
  {
    if (result == null || fields == null || fields.length == 0) return;

    var name:String = fields[0] != null ? Std.string(fields[0]) : '';
    if (name.length == 0) return;

    var value1:String = fields.length > 1 && fields[1] != null ? Std.string(fields[1]) : '';
    var value2:String = fields.length > 2 && fields[2] != null ? Std.string(fields[2]) : '';

    result.push({time: time, name: name, value1: value1, value2: value2});
  }

  /**
   * Wrap an unwrapped Psych chart so `FNFLegacyData` can parse it.
   *
   * Charts written in a *foreign* format (Codename's `strumLines`, V-Slice's `notes`/`events`) are
   * converted to the legacy shape here as well. Detection and conversion live in
   * `CodenameModHandler`, because Codename Engine already reads four chart formats and its
   * detection rules (`Chart.detectChartFormat`) are the reference for what to probe first.
   *
   * @param contents The raw chart JSON.
   * @param chartPath Absolute path of the chart, used to find the sibling `meta.json` for
   *                  formats that keep their BPM outside the chart. Optional.
   * @param variant The chart's variation, so a variant's own `meta-<variant>.json` is used.
   * @return The chart as `{"song": {...}}`, or `null` when the JSON is unusable.
   */
  static function normalizeChartJson(contents:String, ?chartPath:Null<String> = null, ?variant:Null<String> = null):Null<String>
  {
    var raw:Null<Dynamic> = null;
    try
    {
      raw = PsychJson.parse(contents);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Chart is not valid JSON: $e');
      return null;
    }

    if (raw != null && CodenameModHandler.needsConversion(raw))
    {
      var converted:Null<String> = CodenameModHandler.toLegacyJson(raw, chartPath, variant);
      if (converted != null) return converted;

      trace(' WARNING '.warning() + '[PsychModHandler] Could not convert "$chartPath" to the legacy chart format.');
    }

    if (raw == null) return null;

    // Already wrapped: the file is `{"song": {...}}`.
    var songField:Dynamic = Reflect.hasField(raw, 'song') ? Reflect.field(raw, 'song') : null;
    var songIsObject:Bool = (songField != null) && !Std.isOfType(songField, String) && !Std.isOfType(songField, Float) && !Std.isOfType(songField, Bool);

    if (songIsObject) return contents;

    // Unwrapped: the root *is* the song.
    if (!Reflect.hasField(raw, 'notes')) return null;

    // Where the root's `song` held the display name, keep it as the inner `song` field. Psych
    // charts converted from the old format (`"format": "psych_v1_convert"`) leave that field out
    // entirely, but `LegacySongData.song` is required, so a parse would fail without it. The name
    // shown in the menus comes from the week file anyway.
    var songName:String = '';
    if (songField != null && Std.isOfType(songField, String)) songName = Std.string(songField);

    Reflect.deleteField(raw, 'song');
    Reflect.setField(raw, 'song', songName);

    var wrapped:Dynamic = {};
    Reflect.setField(wrapped, 'song', raw);

    return Json.stringify(wrapped);
  }

  /**
   * Rewrite a V-Slice asset path into the layout a Psych mod uses.
   *
   * V-Slice addresses shared assets as `shared/images/characters/bf.png`, while Psych mods drop
   * the `shared/` segment (`images/characters/bf.png`). `Polymod` looks up the V-Slice path
   * verbatim, so without this a Psych mod's images, stages and characters never resolve.
   *
   * @param path A path relative to the mod's asset root, using forward slashes.
   * @return The equivalent Psych path, or `null` when there is no equivalent.
   */
  public static function toPsychPath(path:String):Null<String>
  {
    if (path == null) return null;

    var normalized:String = path.replace('\\', '/');
    while (normalized.startsWith('/'))
      normalized = normalized.substr(1);

    if (normalized.startsWith('shared/')) return normalized.substr('shared/'.length);

    return null;
  }

  /**
   * The asset path of a Psych week's story-menu *title* artwork, if the mod ships one.
   *
   * Psych names the week icon after the week file itself: `weeks/week-november-4.json` is drawn
   * with `images/storymenu/week-november-4.png`. The week JSON carries no field for it, so the file
   * name is the only way to find it - which is why an icon that plainly exists in the mod never
   * showed up while `titleAsset` was hardcoded to `''`.
   *
   * @param week The week.
   * @return The asset path, or `null` when the mod ships no icon for this week.
   */
  public static function weekTitleAsset(week:PsychWeek):Null<String>
  {
    #if sys
    if (week == null) return null;

    // The file name is the icon name; `weekName` is the fallback for mods that renamed one or the
    // other. Both are compared case-insensitively against the folder contents by `modFilePath`'s
    // caller, so the usual capitalisation drift does not hide a perfectly good icon.
    var candidates:Array<String> = [];
    if (week.baseName != null && week.baseName.length > 0) candidates.push(week.baseName);
    if (week.weekName != null && StringTools.trim(week.weekName).length > 0) candidates.push(StringTools.trim(week.weekName));

    for (name in candidates)
    {
      var full:Null<String> = modFilePath(week.modFolder, 'images/storymenu/$name.png');
      if (full != null && sys.FileSystem.exists(full)) return 'storymenu/$name';
    }
    #end

    return null;
  }

  /**
   * The asset path of a Psych week's story-menu background, if the mod ships one.
   *
   * Psych points a week at `menubackgrounds/menu_<weekBackground>` (see
   * `source-p/states/StoryMenuState.hx`), which is the image drawn behind the week. V-Slice draws
   * an image only when the level's `background` is not a colour, so this is what makes a Psych
   * week show its own backdrop instead of a flat fill.
   *
   * @param week The week.
   * @return The asset path, or `null` when the week has no background or the art is missing.
   */
  public static function weekBackgroundAsset(week:PsychWeek):Null<String>
  {
    #if sys
    if (week == null) return null;

    var name:String = week.weekBackground;
    if (name == null || name.length == 0) return null;

    // The paths the mod could have used, most likely first. Psych reads the first one; the
    // others cover mods that named the art after the week file instead.
    var candidates:Array<String> = ['menubackgrounds/menu_$name', 'menubackgrounds/$name', 'storymenu/${week.baseName}', 'storymenu/$name'];

    for (candidate in candidates)
    {
      var full:Null<String> = modFilePath(week.modFolder, 'images/$candidate.png');
      if (full != null && sys.FileSystem.exists(full)) return candidate;
    }
    #end

    return null;
  }

  /**
   * Find a Psych week by its generated id (`<mod folder>:<week file>`).
   *
   * @param id The week id to look for.
   * @return The week, or `null` when no Psych mod declares it.
   */
  public static function findWeek(id:String):Null<PsychWeek>
  {
    if (id == null || id.length == 0) return null;

    for (week in weeks)
    {
      if (week.id == id) return week;
    }

    return null;
  }

  /**
   * Whether an id refers to a week declared by a Psych mod rather than a V-Slice level file.
   *
   * @param id The candidate id.
   * @return `true` when a Psych mod declares it.
   */
  public static function isPsychWeekId(id:String):Bool
  {
    return findWeek(id) != null;
  }

  /**
   * Translate a Psych week into the V-Slice level data structure, so the story and freeplay menus
   * can display it without any further special casing.
   *
   * Psych weeks name songs by their display name ("Eight Feet Tall"), while V-Slice addresses them
   * by id ("eight-feet-tall"), so names are slugified here.
   *
   * @param week The Psych week to translate.
   * @return The equivalent V-Slice level data.
   */
  public static function toLevelData(week:PsychWeek):LevelData
  {
    // Psych shows `storyName` in story mode and `weekName` on capsules, so prefer the former.
    var name:String = (week.storyName != null && week.storyName.length > 0) ? week.storyName : week.weekName;
    if (name == null || name.length == 0) name = week.fileName;

    var songs:Array<String> = [];
    for (song in week.songs)
    {
      songs.push(slugify(song.name));
    }

    return {
      version: LevelRegistry.LEVEL_DATA_VERSION,
      name: name,
      capsule: null,
      // Psych names a week's story-menu icon after its JSON file (`week-november-4.json` ->
      // `images/storymenu/week-november-4.png`). Without this the menu fell back to rendering the
      // week's name as text even though the artwork was sitting right there in the mod.
      titleAsset: weekTitleAsset(week) ?? '',
      props: weekCharacterProps(week),
      // A Psych week with `hideStoryMode` belongs in freeplay only.
      visible: !week.hideStoryMode,
      songs: songs,
      // The week's own backdrop when the mod ships one; otherwise a flat fill from its colour.
      //
      // Psych stores the menu colour as [r, g, b]; V-Slice expects either a hex string or an
      // asset path, and the artwork is what a Psych player expects to see behind the week.
      background: weekBackgroundAsset(week) ?? '#${StringTools.hex(week.color & 0xFFFFFF, 6)}'
    };
  }

  /**
   * Build the story menu's props from a Psych week's `weekCharacters`.
   *
   * Psych dresses its story menu with the week's three characters, and V-Slice does the same
   * through a level's `props`, so each character is translated one to one: `LevelProp` loads the
   * character's atlas and plays its animations, which is exactly what a sprite prop needs.
   *
   * A slot that cannot be resolved is skipped rather than faked. Psych mods very often ship
   * `"weekCharacters": ["", "", ""]` and let the charts name the characters instead, and a prop
   * whose atlas is missing renders as a broken sprite over the menu.
   *
   * @param week The week whose characters to translate.
   * @return One prop per resolvable character, in the week's order.
   */
  static function weekCharacterProps(week:PsychWeek):Array<LevelPropData>
  {
    var props:Array<LevelPropData> = [];
    if (week.weekCharacters == null) return props;

    for (characterName in week.weekCharacters)
    {
      if (characterName == null) continue;

      var trimmed:String = StringTools.trim(characterName);
      if (trimmed.length == 0) continue;

      var data:Null<CharacterData> = resolveWeekCharacter(week.modFolder, trimmed);
      if (data == null) continue;

      props.push({
        assetPath: data.assetPath,
        scale: data.scale ?? 1.0,
        alpha: 1.0,
        isPixel: data.isPixel ?? false,
        danceEvery: data.danceEvery ?? 1.0,
        offsets: data.offsets ?? [0.0, 0.0],
        animations: data.animations,
        startingAnimation: pickStartingAnimation(data),
        flipX: data.flipX
      });
    }

    return props;
  }

  /**
   * Resolve one `weekCharacters` entry to the data a prop can be built from.
   *
   * Psych looks characters up through `Paths`, which searches the mods and then the base game, and
   * mods routinely name base-game characters in their weeks (`"weekCharacters": ["dad", "bf",
   * "gf"]`). The mod's own `characters/<name>.json` is therefore tried first and the game's
   * character cache second.
   *
   * Only `Sparrow` characters are accepted. A prop is drawn from a sparrow atlas and plays the
   * animations declared next to it, so a character stored in one of the newer atlas formats would
   * yield a prop that cannot load a single frame.
   *
   * @param modFolder The mod the week belongs to.
   * @param characterName The name from the week.
   * @return The character data, or `null` when the entry cannot be used as a prop.
   */
  static function resolveWeekCharacter(modFolder:String, characterName:String):Null<CharacterData>
  {
    var key:String = '$modFolder/$characterName';

    // Psych ships `characters/<name>.json`, Codename `data/characters/<name>.xml`; a week XML can
    // name either, so both readers are tried before falling back to the base game.
    var fromMod:Null<CharacterData> = readPsychCharacter(key);
    if (fromMod == null) fromMod = CodenameModHandler.readCharacter(key);
    if (fromMod != null) return fromMod;

    var fromGame:Null<CharacterData> = null;
    try
    {
      fromGame = CharacterDataParser.fetchCharacterData(characterName);
    }
    catch (e:Dynamic)
    {
      return null;
    }

    // The cache is filled during preload; a lookup that runs before that simply finds nothing.
    if (fromGame == null || fromGame.renderType != CharacterRenderType.Sparrow) return null;

    return fromGame;
  }

  /**
   * The animation a character prop should start on.
   *
   * Psych characters normally name their idle animation `idle`, but that is a convention rather
   * than a rule, and asking a prop for an animation the atlas does not contain leaves it stuck on
   * an arbitrary frame. Falling back to the character's first animation keeps the prop moving.
   *
   * @param data The character to inspect.
   * @return The animation name to start on.
   */
  static function pickStartingAnimation(data:CharacterData):String
  {
    var animations:Array<AnimationData> = data.animations;
    if (animations == null || animations.length == 0) return 'idle';

    for (animation in animations)
    {
      if (animation.name == 'idle') return 'idle';
    }

    return animations[0].name;
  }

  /**
   * Psych's own `Paths.formatToSongPath`, used for the `data/<folder>/` name of a song.
   *
   * It is *not* the same as {@link slugify}: Psych keeps punctuation it does not explicitly
   * strip (`(`, `)`, `_`, `+`, ...) and turns each whitespace character into its own dash, so
   * `Too Slow (Noimix)` becomes `too-slow-(noimix)` rather than `too-slow-noimix`.
   * Scripts live in `data/<that name>/`, so a slug of the id is not always the right folder.
   */
  public static function formatToSongPath(name:String):String
  {
    if (name == null) return '';
    return StringTools.trim(SONG_PATH_HIDDEN.replace(SONG_PATH_INVALID.replace(name, '-'), '')).toLowerCase();
  }

  static final SONG_PATH_INVALID:EReg = ~/[~&;:<>#\s]/g;
  static final SONG_PATH_HIDDEN:EReg = ~/[.,'"%?!]/g;

  /**
   * Turn a display name into the id V-Slice would use, for example
   * `Eight Feet Tall` into `eight-feet-tall`.
   */
  public static function slugify(name:String):String
  {    if (name == null) return '';

    var lowered:String = name.toLowerCase();
    var buffer:StringBuf = new StringBuf();
    var lastWasDash:Bool = false;

    for (i in 0...lowered.length)
    {
      var code:Int = StringTools.fastCodeAt(lowered, i);
      var isDigit:Bool = (code >= '0'.code && code <= '9'.code);
      var isLower:Bool = (code >= 'a'.code && code <= 'z'.code);

      if (isDigit || isLower)
      {
        buffer.addChar(code);
        lastWasDash = false;
      }
      else if (!lastWasDash && buffer.length > 0)
      {
        buffer.add('-');
        lastWasDash = true;
      }
    }

    var result:String = buffer.toString();
    while (result.endsWith('-'))
      result = result.substr(0, result.length - 1);
    return result;
  }

  /**
   * Every Psych song, keyed by the id V-Slice addresses it with (a slug of its display name).
   */
  public static var psychSongs(get, never):Map<String, PsychSong>;

  static var _psychSongs:Null<Map<String, PsychSong>> = null;

  static function get_psychSongs():Map<String, PsychSong>
  {
    if (_psychSongs == null) buildSongIndex();
    return _psychSongs ?? [];
  }

  /**
   * Whether an id refers to a song declared by a Psych mod.
   *
   * @param id The candidate song id.
   * @return `true` when a Psych week declares it.
   */
  public static function isPsychSong(id:String):Bool
  {
    if (id == null || id.length == 0) return false;
    return psychSongs.exists(id);
  }

  /**
   * Build the id -> song index from every week of every Psych mod.
   *
   * Chart paths are resolved once here, while the charts themselves are parsed lazily by
   * `buildSong()` because a Psych chart can be a few hundred kilobytes.
   */
  static function buildSongIndex():Void
  {
    var index:Map<String, PsychSong> = [];

    for (week in weeks)
    {
      // A Psych week may declare its own difficulty list; the mod's `pack.json` is authoritative
      // when it does not.
      var difficulties:Array<String> = parseDifficulties(week.difficulties);

      for (song in week.songs)
      {
        var id:String = slugify(song.name);
        if (id.length == 0) continue;
        if (index.exists(id)) continue;

        // One unreadable song must not cost the rest of the index: a single mod with a broken
        // folder used to abort the loop and leave every later song out of the menus.
        try
        {
          index.set(id, indexSong(week, song, difficulties));
        }
        catch (e:Dynamic)
        {
          trace(' WARNING '.warning() + '[PsychModHandler] Could not index song "${song.name}" of "${week.modFolder}": $e');
        }
      }
    }

    _psychSongs = index;

    trace('[PsychModHandler] Indexed ${Lambda.count(index)} Psych song(s).');
  }

  /**
   * Resolve every playable chart of one song (all difficulties, all variants).
   *
   * @param week The week which declared the song.
   * @param song The song entry.
   * @param difficulties The week's declared difficulties.
   */
  static function indexSong(week:PsychWeek, song:PsychWeekSong, difficulties:Array<String>):PsychSong
  {
    var id:String = slugify(song.name);

    // Codename lists the *chart files*, not the week: a song folder routinely carries a
    // difficulty (or a whole variant) the week XML never mentions, and a week without
    // `<difficulty>` nodes falls back to easy/normal/hard - which would hide a `nightmare`-only
    // song completely. Widening the candidate list here is free: `findChartPath` still has to
    // find a real file for each name before it is exposed.
    var candidates:Array<String> = difficulties.copy();
    var isCodename:Bool = ModRegistry.isCodename(week.modFolder);

    if (isCodename)
    {
      for (extra in CodenameModHandler.listDifficulties(week.modFolder, song.name))
      {
        if (extra.length > 0 && !candidates.contains(extra)) candidates.push(extra);
      }
    }

    // Psych charts are per difficulty, so index every declared difficulty that has one;
    // the mod's own difficulty names (for example `hard`) stay selectable in the menus.
    var charts:Array<PsychSongChart> = [];
    var chartPath:Null<String> = null;
    var difficulty:String = Constants.DEFAULT_DIFFICULTY;

    for (candidate in candidates)
    {
      var found:Null<String> = findChartPath(week.modFolder, song.name, candidate);
      if (found == null) continue;

      final path:String = found;
      charts.push({name: candidate, path: path, variant: null});

      // The first chart found doubles as the primary one, used for metadata and the stage.
      if (chartPath == null)
      {
        chartPath = path;
        difficulty = candidate;
      }
    }

    // Codename variants: each `charts/<variant>/` folder is the same song with a different cast
    // and its own audio suffix, which is exactly what a V-Slice variation models - so they are
    // registered as variations and the engine's existing variation picker finds them by
    // character without any extra UI.
    if (isCodename)
    {
      for (variant in CodenameModHandler.listVariants(week.modFolder, song.name))
      {
        for (candidate in candidates)
        {
          var found:Null<String> = CodenameModHandler.findChartPath(week.modFolder, song.name, candidate, variant);
          if (found == null) continue;

          final path:String = found;
          charts.push({name: candidate, path: path, variant: variant});
        }
      }
    }

    return {
      id: id,
      name: song.name,
      modFolder: week.modFolder,
      difficulty: difficulty,
      chartPath: chartPath,
      charts: charts,
      color: song.color,
      icon: song.icon
    };
  }

  /**
   * Turn a Psych week's `difficulties` field into a list.
   *
   * Psych stores it as a comma separated string, for example `hard` or `easy,normal,hard`, and
   * leaves it empty to mean "use the defaults".
   *
   * @param value The raw field value.
   * @return The difficulty names, lowercased and deduplicated.
   */
  static function parseDifficulties(value:String):Array<String>
  {
    var result:Array<String> = [];

    if (value != null && value.length > 0)
    {
      for (part in value.split(','))
      {
        var name:String = StringTools.trim(part).toLowerCase();
        if (name.length > 0 && !result.contains(name)) result.push(name);
      }
    }

    if (result.length == 0)
    {
      for (name in ['normal', 'hard', 'easy'])
        result.push(name);
    }

    return result;
  }

  /**
   * Read the `stage` field from a Psych chart.
   *
   * Psych puts it at the top level of the wrapped song object (`{"song": {"stage": "red-room"}}`).
   *
   * @param chartPath Absolute path of the Psych chart JSON.
   * @return The stage id, or an empty string when the chart does not name one.
   */
  static function readStageFromChart(chartPath:String):String
  {
    #if sys
    if (chartPath == null || !sys.FileSystem.exists(chartPath)) return '';

    try
    {
      var raw:Null<Dynamic> = PsychJson.parse(PsychJson.readText(chartPath));
      if (raw == null) return '';

      // Charts are either `{"song": {...}}` or carry the fields at the top level.
      var song:Dynamic = raw;
      if (Reflect.hasField(raw, 'song'))
      {
        var inner:Dynamic = Reflect.field(raw, 'song');
        if (inner != null && !Std.isOfType(inner, String)) song = inner;
      }

      var stage:Null<String> = readOptionalString(song, 'stage');
      // Codename charts carry their stage either at the root or inside `meta.playData`; the
      // conversion to a legacy chart happens in memory, so the raw document is the only place
      // this field can be read from.
      if (stage == null) stage = CodenameModHandler.stageOf(raw);
      if (stage == null) return '';
      return normalizePsychStageId(stage);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read the stage from "$chartPath": $e');
      return '';
    }
    #else
    return '';
    #end
  }

  /**
   * 构建一首 Psych/Codename 歌的轻量外壳：只读周目/`meta.json`，**不解析谱面 JSON**。
   *
   * Freeplay 的歌曲列表、筛选、难度/变体下拉只需要这些信息。真正的谱面在选中这首歌时
   * 由 Freeplay 异步加载（`FreeplayState.schedulePsychSongLoad`），加载完成后替换注册表里的
   * 外壳并刷新详情面板 —— 与 source-nf 的 Freeplay 延迟读取谱面一致。
   *
   * 外壳里谱面相关字段（角色、舞台、bpm、charter 等）暂用默认值，等异步加载完成补齐。
   */
  public static function buildSongShell(id:String):Null<Song>
  {
    var entry:Null<PsychSong> = psychSongs.get(id);
    if (entry == null || entry.charts.length == 0) return null;

    final isCodename:Bool = ModRegistry.isCodename(entry.modFolder);
    final songMeta:Null<Dynamic> = isCodename ? CodenameModHandler.readSongMeta(entry.modFolder, entry.name) : null;
    final psychArtist:Null<String> = isCodename ? null : readPsychSongArtist(entry.modFolder, entry.name, null);

    // 与 buildSong() 相同的分组顺序：默认变体排第一，其余按谱面里出现的顺序。
    final variationOrder:Array<String> = [Constants.DEFAULT_VARIATION];
    final grouped:Map<String, Array<PsychSongChart>> = [];
    grouped.set(Constants.DEFAULT_VARIATION, []);

    for (chart in entry.charts)
    {
      final variation:String = (chart.variant == null || chart.variant.length == 0) ? Constants.DEFAULT_VARIATION : chart.variant;
      if (!grouped.exists(variation))
      {
        grouped.set(variation, []);
        variationOrder.push(variation);
      }
      final list:Null<Array<PsychSongChart>> = grouped.get(variation);
      if (list != null) list.push(chart);
    }

    final metadatas:Array<SongMetadata> = [];
    for (variation in variationOrder)
    {
      final series:Null<Array<PsychSongChart>> = grouped.get(variation);
      if (series == null || series.length == 0) continue;

      final variationMeta:Null<Dynamic> = (isCodename && variation != Constants.DEFAULT_VARIATION)
        ? CodenameModHandler.readSongMeta(entry.modFolder, entry.name, variation) : songMeta;
      final displayName:Null<String> = CodenameModHandler.metaString(variationMeta, 'displayName');
      final codenameArtist:Null<String> = CodenameModHandler.metaString(variationMeta, 'artist');
      final artist:String = (codenameArtist != null && codenameArtist.length > 0)
        ? codenameArtist : ((psychArtist != null && psychArtist.length > 0) ? psychArtist : Song.DEFAULT_ARTIST);

      final metadata:SongMetadata = new SongMetadata((displayName != null && displayName.length > 0) ? displayName : entry.name,
        artist, null, variation);
      metadata.generatedBy = (isCodename ? 'Codename Engine mod (' : 'Psych Engine mod (') + '${entry.modFolder})';

      final difficulties:Array<String> = [];
      for (chart in series)
      {
        if (chart.name != null && chart.name.length > 0 && !difficulties.contains(chart.name)) difficulties.push(chart.name);
      }
      metadata.playData.difficulties = difficulties;

      // Codename 的 meta.json 带 bpm；Psych 的谱面 bpm 只能等谱面 JSON 解析出来后再补。
      final bpm:Float = readFloat(variationMeta, 'bpm', 100);
      if (bpm > 0) metadata.timeChanges = [new SongTimeChange(0, bpm)];

      metadatas.push(metadata);
    }

    if (metadatas.length == 0) return null;

    final built:Song = Song.buildRaw(id, metadatas, Constants.DEFAULT_VARIATION, new Map<String, SongChartData>(), false, false);
    return built;
  }

  /**
   * Build a playable V-Slice `Song` from a mod chart.
   *
   * The chart itself is parsed with `FNFLegacyImporter`, which already understands Psych's
   * `SwagSong` format (including its event notes), and the result is handed to `Song.buildRaw()`.
   *
   * A song can carry several **variations**: Codename's `charts/<variant>/` folders are the same
   * song with a different cast and its own audio suffix, and V-Slice models exactly that as a
   * variation. Each variation gets its own metadata (so its display name and artist come from its
   * own `meta-<variant>.json`) and its own charts, which is what makes picking Pico in the character
   * select actually load the Pico mix.
   *
   * @param id The mod song id.
   * @return The song, or `null` when its chart could not be read.
   */
  public static function buildSong(id:String):Null<Song>
  {
    var entry:Null<PsychSong> = psychSongs.get(id);
    if (entry == null) return null;

    if (entry.charts.length == 0)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] No chart found for Psych song "$id" (looked in mod "${entry.modFolder}").');
      return null;
    }

    final isCodename:Bool = ModRegistry.isCodename(entry.modFolder);
    final songMeta:Null<Dynamic> = isCodename ? CodenameModHandler.readSongMeta(entry.modFolder, entry.name) : null;

    // Group the charts by variation, default first so `charts[0]` stays the song's own chart.
    final variationOrder:Array<String> = [Constants.DEFAULT_VARIATION];
    final grouped:Map<String, Array<PsychSongChart>> = [];
    grouped.set(Constants.DEFAULT_VARIATION, []);

    for (chart in entry.charts)
    {
      final variation:String = (chart.variant == null || chart.variant.length == 0) ? Constants.DEFAULT_VARIATION : chart.variant;
      if (!grouped.exists(variation))
      {
        grouped.set(variation, []);
        variationOrder.push(variation);
      }

      final list:Null<Array<PsychSongChart>> = grouped.get(variation);
      if (list != null) list.push(chart);
    }

    final metadatas:Array<SongMetadata> = [];
    final chartDatas:Map<String, SongChartData> = [];
    final arrowSkins:Map<String, Map<String, String>> = [];

    for (variation in variationOrder)
    {
      final series:Null<Array<PsychSongChart>> = grouped.get(variation);
      if (series == null || series.length == 0) continue;

      final built:Null<VariationBuild> = buildVariationCharts(entry, series, variation, arrowSkins);
      if (built == null || built.chartData == null || built.primaryLegacy == null) continue;

      final metadata:Null<SongMetadata> = buildVariationMetadata(entry, built, variation, isCodename, songMeta);
      if (metadata == null) continue;

      metadatas.push(metadata);
      chartDatas.set(variation, built.chartData);
    }

    if (metadatas.length == 0 || chartDatas.size() == 0) return null;

    final built:Song = Song.buildRaw(id, metadatas, Constants.DEFAULT_VARIATION, chartDatas, false, false);

    for (variation in arrowSkins.keys())
    {
      final skins:Null<Map<String, String>> = arrowSkins.get(variation);
      if (skins == null) continue;

      for (difficulty in skins.keys())
      {
        final skin:Null<String> = skins.get(difficulty);
        if (skin == null || skin.length == 0) continue;

        final songDifficulty:Null<SongDifficulty> = built.getDifficulty(difficulty, variation);
        if (songDifficulty != null) songDifficulty.arrowSkin = skin;
      }
    }

    trace('[PsychModHandler] Built mod song "$id" with variations [${metadatas.map(m -> m.variation).join(", ")}] from ${entry.charts[0].path}');

    return built;
  }

  /**
   * Migrate every difficulty of one variation into a single `SongChartData`.
   *
   * @param entry The indexed song.
   * @param series The charts of this variation, in declaration order.
   * @param variation The variation id (`default` for the song's own charts).
   * @param arrowSkins Out-parameter: `variation -> difficulty -> arrow skin`.
   * @return The merged chart data plus the primary chart it came from, or `null` when no chart
   *         could be read.
   */
  static function buildVariationCharts(entry:PsychSong, series:Array<PsychSongChart>, variation:String,
      arrowSkins:Map<String, Map<String, String>>):Null<VariationBuild>
  {
    var chartData:Null<SongChartData> = null;
    var primaryLegacy:Null<FNFLegacyData> = null;
    var primaryDifficulty:String = entry.difficulty;
    var primaryChartPath:String = '';
    final exposed:Array<String> = [];
    final isDefault:Bool = variation == Constants.DEFAULT_VARIATION;
    final skins:Map<String, String> = [];

    for (chart in series)
    {
      // Only the default variation's charts get a `null` variant: `readChart` uses it to pick the
      // right `meta-<variant>.json` while converting a Codename/V-Slice chart.
      final legacy:Null<FNFLegacyData> = readChart(chart.path, isDefault ? null : variation);
      if (legacy == null) continue;

      final arrowSkin:Null<String> = legacy.song?.arrowSkin;
      if (arrowSkin != null && StringTools.trim(arrowSkin).length > 0) skins.set(chart.name, arrowSkin);

      final migrated:SongChartData = FNFLegacyImporter.migrateChartData(legacy, chart.name, readExternalEvents(chart.path, isDefault ? null : variation));

      // Codename 模组识别：谱面引擎直接标成 Codename 源，而不是按转换后的 Psych 格式归类。
      if (ModRegistry.isCodename(entry.modFolder))
      {
        migrated.detectedFormat = ChartEngine.FORMAT_CODENAME;
        migrated.engineVersion = ChartEngine.resolveEngineVersion(ChartEngine.FORMAT_CODENAME);
      }

      if (chartData == null)
      {
        chartData = migrated;
        primaryLegacy = legacy;
        primaryDifficulty = chart.name;
        primaryChartPath = chart.path;
      }
      else
      {
        chartData.notes.set(chart.name, migrated.notes.get(chart.name) ?? []);
        chartData.scrollSpeed.set(chart.name, migrated.getScrollSpeed(chart.name));
      }

      exposed.push(chart.name);
    }

    if (chartData == null) return null;

    arrowSkins.set(variation, skins);
    return {
      chartData: chartData,
      primaryLegacy: primaryLegacy,
      primaryDifficulty: primaryDifficulty,
      primaryChartPath: primaryChartPath,
      exposed: exposed
    };
  }

  /**
   * Build one variation's `SongMetadata` from its primary chart.
   *
   * @param entry The indexed song.
   * @param built The variation's charts (its primary chart supplies the stage and cast).
   * @param variation The variation id.
   * @param isCodename Whether the song comes from a Codename mod.
   * @param songMeta The song's shared `meta.json`, when there is one.
   */
  static function buildVariationMetadata(entry:PsychSong, built:VariationBuild, variation:String, isCodename:Bool,
      songMeta:Null<Dynamic>):Null<SongMetadata>
  {
    final primaryLegacy:Null<FNFLegacyData> = built.primaryLegacy;
    if (primaryLegacy == null) return null;

    final metadata:SongMetadata = FNFLegacyImporter.migrateMetadata(primaryLegacy, built.primaryDifficulty);
    metadata.variation = variation;

    // The chart carries the display name, but the week file is the friendlier source; Codename's
    // `meta.json` is friendlier still (it is where the author's own title lives).
    final variationMeta:Null<Dynamic> = (isCodename && variation != Constants.DEFAULT_VARIATION)
      ? CodenameModHandler.readSongMeta(entry.modFolder, entry.name, variation) : songMeta;
    final displayName:Null<String> = CodenameModHandler.metaString(variationMeta, 'displayName');
    metadata.songName = (displayName != null && displayName.length > 0) ? displayName : entry.name;

    // 曲师：Psych 谱面里一般不存，模组通常写在 `data/<song>/<song>-metadata.json`，
    // 少数模组直接塞进 `song.artist`（已经由 `FNFLegacyData` 解析）。Codename 写在
    // `meta.json` 的 `customValues.artist`。都没有就保留默认值。
    final legacyArtist:Null<String> = (primaryLegacy.song.artist != null && primaryLegacy.song.artist.length > 0)
      ? primaryLegacy.song.artist : primaryLegacy.song.songArtist;
    final codenameArtist:Null<String> = CodenameModHandler.metaString(variationMeta, 'artist');
    final modArtist:Null<String> = (codenameArtist != null && codenameArtist.length > 0)
      ? codenameArtist : readPsychSongArtist(entry.modFolder, entry.name, legacyArtist);
    if (modArtist != null) metadata.artist = modArtist;

    metadata.generatedBy = (isCodename ? 'Codename Engine mod (' : 'Psych Engine mod (') + '${entry.modFolder})';
    metadata.playData.difficulties = built.exposed;

    final songCharacters = metadata.playData.characters;
    songCharacters.player = resolvePsychCharacterId(entry.modFolder, songCharacters.player);
    songCharacters.girlfriend = resolvePsychCharacterId(entry.modFolder, songCharacters.girlfriend);
    songCharacters.opponent = resolvePsychCharacterId(entry.modFolder, songCharacters.opponent);
    if (songCharacters.playerVocals != null)
    {
      songCharacters.playerVocals = [
        for (voice in songCharacters.playerVocals) resolvePsychCharacterId(entry.modFolder, voice)
      ];
    }
    if (songCharacters.opponentVocals != null)
    {
      songCharacters.opponentVocals = [
        for (voice in songCharacters.opponentVocals) resolvePsychCharacterId(entry.modFolder, voice)
      ];
    }

    // `FNFLegacyImporter` reads the stage from `stageDefault`, but Psych charts store it in
    // `stage`. Without this every Psych song would fall back to the default stage, so the mod's
    // own stage JSON - its backgrounds and its character/camera positions - would never load.
    final stage:String = readStageFromChart(built.primaryChartPath);
    if (stage.length > 0) metadata.playData.stage = stage;

    return metadata;
  }

  /* ===================== Psych characters and stages ===================== */
  /**
   * List every character JSON a Psych mod ships, as `<mod folder>/<file base name>` keys.
   *
   * @return The keys, for example `Akage Reimagined/miku`.
   */
  public static function listPsychCharacterKeys():Array<String>
  {
    return listJsonKeys(CHARACTERS_FOLDER);
  }

  /**
   * Resolve a Psych character file to an ID that always includes its owning mod.
   *
   * Even unique Psych character names need owner-qualified IDs so their data and atlases always
   * load from the owning mod rather than a same-named asset in another content source.
   */
  public static function characterIdForPsychKey(key:String):String
  {
    var parts:Null<Array<String>> = splitKey(key);
    if (parts == null) return key;
    return 'psych:$key';
  }

  /**
   * Rewrite a `psych:` character id into the spelling the character is registered under.
   *
   * Charts and week files pick their own casing (`"characters": ["QT"]`) while the character cache
   * is keyed on the file name (`qt.xml`). Without normalising, the same character would end up
   * cached twice under two ids - once as `psych:<mod>/qt` from the startup scan, once as
   * `psych:<mod>/QT` from the chart - and Freeplay's character filter would list it as two.
   *
   * Only Codename characters are rewritten: a Psych JSON is addressed by the same key the mod
   * scan builds, so there is nothing to normalise. An id that names no Codename file is returned
   * unchanged.
   */
  public static function canonicalCharacterId(characterId:String):String
  {
    var key:Null<String> = psychCharacterKeyFromId(characterId);
    if (key == null) return characterId;

    var parts:Null<Array<String>> = splitKey(key);
    if (parts == null) return characterId;

    var codenameKey:Null<String> = CodenameModHandler.characterKey(parts[0], parts[1]);
    if (codenameKey == null) return characterId;

    return characterIdForPsychKey(codenameKey);
  }

  /**
   * Resolve a character name using the owning Psych mod before falling back to the shared ID.
   */
  public static function resolvePsychCharacterId(modFolder:String, characterName:String):String
  {
    if (modFolder == null || modFolder.length == 0 || characterName == null || characterName.length == 0) return characterName;

    for (key in listPsychCharacterKeys())
    {
      var parts:Null<Array<String>> = splitKey(key);
      if (parts == null) continue;
      if (parts[0].toLowerCase() == modFolder.toLowerCase() && parts[1].toLowerCase() == characterName.toLowerCase())
      {
        // The mod ships the character JSON, so the character belongs to the mod: its animations,
        // offsets, scale and health icon must all come from there. Falling back to the bare name
        // used to hand the character to whatever `characters/<name>` the merged mod libraries
        // resolved first - that is how one mod ended up with another mod's (or the base game's)
        // spritesheet and icon. A missing spritesheet is handled at render time instead
        // (`SparrowCharacter.loadSpritesheet`), which is what Psych does.
        if (!hasPsychCharacterAtlasForKey(key))
        {
          trace(' WARNING '.warning() + '[PsychModHandler] "$key" has no spritesheet in its own mod; keeping its data and borrowing the engine image.');
        }

        return characterIdForPsychKey(key);
      }
    }

    // Psych mods commonly replace only GF's spritesheet, relying on Psych's built-in GF
    // character definition rather than shipping characters/gf.json.
    if (characterName.toLowerCase() == 'gf')
    {
      var gfKey:String = '$modFolder/gf';
      if (hasPsychCharacterAtlas(gfKey, 'characters/GF_assets')) return 'psych:$gfKey';
    }

    // Codename mods keep their characters as XML in `data/characters/`, one level deeper than
    // Psych. They are registered under the same `psych:<mod>/<name>` id, so returning that id
    // here is all that is needed for the song to find them - but it has to be spelled like the
    // file, because the character cache is keyed on the file name and a chart asking for `QT`
    // would otherwise miss the `qt` entry that was loaded at startup.
    var codenameKey:Null<String> = CodenameModHandler.characterKey(modFolder, characterName);
    if (codenameKey != null) return characterIdForPsychKey(codenameKey);

    return characterName;
  }

  /**
   * The one enabled mod that ships a given character, or `null` when the answer is ambiguous.
   *
   * V-Slice characters carry no owning-mod information: the asset registry is a single merged pool,
   * so `data/characters/sky.json` has exactly one resolution no matter which mod provided it. When
   * only one enabled mod ships that character we can still point the health icon at that mod and
   * read its files directly; when several do, there is no safe answer and we return `null` so the
   * caller keeps the old merged-pool behaviour.
   */
  public static function ownerModForCharacter(characterName:String):Null<String>
  {
    #if sys
    if (characterName == null || characterName.length == 0) return null;

    // Never second-guess a base-game character: mods are allowed to replace `bf`, and the merged
    // pool already resolves that override consistently. Only characters the base game does not
    // have at all are guaranteed to come from a mod.
    if (hasBaseCharacterJson(characterName)) return null;

    var owners:Null<Array<String>> = characterOwners().get(characterName.toLowerCase());
    if (owners == null || owners.length != 1) return null;

    return owners[0];
    #else
    return null;
    #end
  }

  static function hasBaseCharacterJson(characterName:String):Bool
  {
    #if sys
    var gameDir:Null<String> = FileUtil.gameDirectory;
    if (gameDir != null)
    {
      for (folder in ['assets/data/characters', 'assets/shared/data/characters', 'assets/preload/data/characters'])
      {
        if (sys.FileSystem.exists(Path.join([gameDir, '$folder/$characterName.json']))) return true;
      }
    }
    #end

    // 安卓上 `assets/` 在包里、磁盘读不到，只看文件系统会把原版角色误判成「只有某个 mod 有」，
    // 于是 `ownerModForCharacter` 把它判给那个 mod，图标就串了。这里补一次包内查找：
    // 名字存在（哪怕是 mod 提供的同名 json）就当作「原版角色」，宁可用原版图标。
    #if sys
    return openfl.Assets.exists(funkin.Paths.file('data/characters/$characterName.json'))
      || openfl.Assets.exists(funkin.Paths.file('data/characters/$characterName.json', openfl.utils.AssetType.TEXT, 'shared'));
    #else
    return false;
    #end
  }

  static var _characterOwners:Null<Map<String, Array<String>>> = null;

  /**
   * Map of lowercased character name to the enabled mods which ship it.
   * Covers both layouts: V-Slice's `data/characters` and Psych's `characters`.
   */
  static function characterOwners():Map<String, Array<String>>
  {
    #if sys
    var cached:Null<Map<String, Array<String>>> = _characterOwners;
    if (cached != null) return cached;

    var result:Map<String, Array<String>> = new Map<String, Array<String>>();
    var root:Null<String> = modsRoot();
    if (root == null) return result;

    for (modFolder in funkin.modding.psych.PsychMods.enabledDirs())
    {
      scanCharacterFolder(result, Path.join([root, modFolder, 'data', 'characters']), modFolder);
      scanCharacterFolder(result, Path.join([root, modFolder, 'characters']), modFolder);
    }

    _characterOwners = result;
    return result;
    #else
    return new Map<String, Array<String>>();
    #end
  }

  static function scanCharacterFolder(result:Map<String, Array<String>>, folder:String, modFolder:String):Void
  {
    #if sys
    if (!sys.FileSystem.exists(folder) || !sys.FileSystem.isDirectory(folder)) return;

    try
    {
      for (entry in sys.FileSystem.readDirectory(folder))
      {
        if (!entry.toLowerCase().endsWith('.json')) continue;

        var name:String = entry.substr(0, entry.length - 5).toLowerCase();
        var owners:Null<Array<String>> = result.get(name);
        if (owners == null)
        {
          owners = [];
          result.set(name, owners);
        }
        if (!owners.contains(modFolder)) owners.push(modFolder);
      }
    }
    catch (e:Dynamic) {}
    #end
  }

  static function hasPsychCharacterAtlasForKey(key:String):Bool
  {
    #if sys
    var parts:Null<Array<String>> = splitKey(key);
    if (parts == null) return false;

    var jsonPath:Null<String> = resolveModFileCase(parts[0], '$CHARACTERS_FOLDER/${parts[1]}.json');
    if (jsonPath == null) return false;

    try
    {
      var raw:Dynamic = PsychJson.parse(sys.io.File.getContent(jsonPath));
      var image:Null<String> = readOptionalString(raw, 'image');
      if (image == null || image.length == 0) image = '$CHARACTERS_FOLDER/${parts[1]}';
      return hasPsychCharacterAtlas(key, image);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not verify the spritesheet for "$key": $e');
      return false;
    }
    #else
    return false;
    #end
  }

  /**
   * The original Psych file key encoded in an owner-qualified character ID.
   */
  public static function psychCharacterKeyFromId(characterId:String):Null<String>
  {
    return characterId != null && characterId.startsWith('psych:') ? characterId.substr('psych:'.length) : null;
  }

  /**
   * The Psych filename represented by a game character ID.
   */
  public static function psychCharacterNameFromId(characterId:String):String
  {
    var key:Null<String> = psychCharacterKeyFromId(characterId);
    if (key == null) return characterId;

    var slash:Int = key.lastIndexOf('/');
    return slash < 0 ? key : key.substr(slash + 1);
  }

  /**
   * Whether an ID represents a Psych Girlfriend character, including owner-qualified IDs.
   */
  public static function isPsychGirlfriendCharacterId(characterId:String):Bool
  {
    var name:String = psychCharacterNameFromId(characterId).toLowerCase();
    return name == 'gf' || name.startsWith('gf-');
  }

  /** {@link readPsychHealthColor} 的结果缓存：`-1` 表示「读过，确实没有」。 */
  static var healthColorCache:Map<String, Int> = [];

  /**
   * 角色 JSON 里的血量条颜色，即 Psych 的 `healthbar_colors: [r, g, b]`。
   *
   * Psych 的配色就存在这个字段里 —— 血条的两种颜色各来自玩家/对手自己的角色 JSON，
   * 所以它就是「作者给这个角色定的主色」。Freeplay 拿它给整个界面换色，比从图标像素里
   * 猜主色准得多（图标里还混着描边、高光、道具）。
   *
   * @param characterId 角色 id，`psych:<mod>/<name>` 形式（`resolvePsychCharacterId` 的产物）。
   *                    裸角色名也接受，但只有当「唯一一个 mod 提供这个角色」时才去那个 mod 找
   *                    （V-Slice 角色不带归属信息，多 mod 同名时无法判断，宁可返回 null）。
   * @return `0xFFRRGGBB`；不是 Psych 角色、或该角色没写这个字段时返回 `null`。
   */
  public static function readPsychHealthColor(?characterId:Null<String>, ?modFolder:Null<String> = null):Null<Int>
  {
    #if sys
    if (characterId == null || characterId.length == 0) return null;

    // 缓存要按「哪个 mod 的哪个角色」分：不同模组里的同名 `bf` 颜色可以完全不同。
    final cacheKey:String = (modFolder == null ? '' : modFolder.toLowerCase() + '@/') + characterId;

    final cached:Null<Int> = healthColorCache.get(cacheKey);
    if (cached != null) return cached < 0 ? null : cached;

    var color:Int = -1;

    final key:Null<String> = psychCharacterKeyFromId(characterId);
    if (key != null)
    {
      final parts:Null<Array<String>> = splitKey(key);
      if (parts != null) color = readHealthColorInMod(parts[0], characterId, parts[1]);
    }
    else
    {
      // 裸角色名：优先读「正在播放的 mod」里的同名角色（模组自己的定义）。
      if (modFolder != null && modFolder.length > 0)
      {
        color = readHealthColorInMod(modFolder, characterId, characterId);
      }

      // 那个 mod 里没有这个角色时，才去猜「唯一提供这个名字的 mod」（原版角色走这里返回 null，
      // 调用方接着用图标主色 / 默认红绿兜底）。
      if (color < 0)
      {
        final owner:Null<String> = ownerModForCharacter(characterId);
        if (owner != null) color = readHealthColorInMod(owner, characterId, characterId);
      }
    }

    healthColorCache.set(cacheKey, color);
    return color < 0 ? null : color;
    #else
    return null;
    #end
  }

  /**
   * 在某个 mod 里按 {@link CHARACTERS_FOLDERS} 的顺序找角色 JSON 并读颜色。
   *
   * 命中第一份能读出 `healthbar_colors` 的文件就返回；都没有返回 `-1`。
   */
  static function readHealthColorInMod(modFolder:Null<String>, characterId:String, characterName:String):Int
  {
    #if sys
    if (modFolder == null || modFolder.length == 0) return -1;

    for (folder in CHARACTERS_FOLDERS)
    {
      // 大小写不敏感地解析真实路径：Linux / Android 上 `Dad.json` 与 `dad.json` 是两个文件。
      final path:Null<String> = resolveModFileCase(modFolder, '$folder/$characterName.json');
      if (path == null) continue;

      final color:Int = readHealthColorFile(path, characterId);
      if (color >= 0) return color;
    }
    #end

    return -1;
  }

  /**
   * 读一个角色 JSON 里的 `healthbar_colors`，读不到返回 `-1`。
   *
   * 值的写法在社区里并不统一，都按「RGB」处理：
   * - `[r, g, b]`：Psych 自己的写法，0-255 整数（少数导出器给 0-1 浮点，见 `colorFromParts`）；
   * - `"#RRGGBB"` / `"0xRRGGBB"`：手写模组常见；
   * - `0xRRGGBB`：整数。
   *
   * @param characterId 只用于日志。
   */
  static function readHealthColorFile(path:Null<String>, characterId:String):Int
  {
    #if sys
    if (path == null || !sys.FileSystem.exists(path)) return -1;

    try
    {
      final raw:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(path));
      if (raw == null || !Reflect.hasField(raw, 'healthbar_colors')) return -1;

      final value:Dynamic = Reflect.field(raw, 'healthbar_colors');
      if (value == null) return -1;

      if (Std.isOfType(value, Array))
      {
        final parts:Array<Dynamic> = cast value;
        if (parts.length < 3) return -1;
        return colorFromParts(parts);
      }

      if (Std.isOfType(value, String)) return colorFromHexString(Std.string(value));

      if (Std.isOfType(value, Int) || Std.isOfType(value, Float))
      {
        final packed:Float = Std.parseFloat(Std.string(value));
        if (Math.isNaN(packed)) return -1;
        return colorFromRgbInt(Std.int(packed));
      }

      return -1;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read healthbar_colors for "$characterId": $e');
      return -1;
    }
    #else
    return -1;
    #end
  }

  /** `"#RRGGBB"` / `"RRGGBB"` / `"0xRRGGBB"` / `"#AARRGGBB"` → `0xAARRGGBB`；认不出返回 `-1`。 */
  static function colorFromHexString(raw:String):Int
  {
    var text:String = StringTools.trim(raw);
    if (text.startsWith('#')) text = text.substr(1);
    else if (text.startsWith('0x') || text.startsWith('0X')) text = text.substr(2);

    if (text.length != 6 && text.length != 8) return -1;

    final parsed:Null<Int> = Std.parseInt('0x' + text);
    if (parsed == null) return -1;

    return text.length == 8 ? parsed : (0xFF000000 | parsed);
  }

  /**
   * 整数写法：`16711680`（= 0xFF0000）当成 RGB，补上不透明 alpha；已经带 alpha 的（负数 /
   * 大于 0xFFFFFF）原样返回。
   */
  static function colorFromRgbInt(value:Int):Int
  {
    if (value < 0) return value;
    if (value <= 0xFFFFFF) return 0xFF000000 | value;
    return value;
  }

  /** {@link readPsychHealthIcon} 的结果缓存（空串 = 读过，角色没写 / 与角色名相同）。 */
  static var healthIconCache:Map<String, String> = [];

  /**
   * 角色 JSON 里的健康图标名，即 Psych 的 `healthicon`。
   *
   * Freeplay 的歌曲行、详情面板要显示「这个角色长什么样」，但谱面 / 周 JSON 里记下来的往往
   * 只是**角色名**（`guardian`），而作者给这个角色画的图标可能叫别的名字
   * （`guardian-pixel`）。Psych 的做法是读角色的 JSON 拿 `healthicon` —— 这里照抄，
   * 于是模组里 `characters/<角色>.json` 就是图标的唯一权威来源。
   *
   * `healthicon` 缺省时 Psych 用角色名本身，所以「没写」也返回角色名，
   * 上层拿它直接去找 `images/icons/icon-<名字>.png` 即可。
   *
   * @param characterId 角色 id（`psych:<mod>/<name>` 或裸名字）。
   * @param modFolder 裸角色名要读哪个 mod 的 `characters/`；`psych:` 形式自带归属，忽略它。
   * @return 图标名；角色 JSON 不存在时返回 `null`。
   */
  public static function readPsychHealthIcon(characterId:String, ?modFolder:Null<String> = null):Null<String>
  {
    #if sys
    if (characterId == null || characterId.length == 0) return null;

    final cacheKey:String = (modFolder == null ? '' : modFolder.toLowerCase() + '@/') + characterId;
    if (healthIconCache.exists(cacheKey))
    {
      final cached:Null<String> = healthIconCache.get(cacheKey);
      return (cached == null || cached.length == 0) ? null : cached;
    }

    var value:String = '';

    final key:Null<String> = psychCharacterKeyFromId(characterId);
    if (key != null)
    {
      final parts:Null<Array<String>> = splitKey(key);
      if (parts != null) value = readHealthIconFile(modFilePath(parts[0], '$CHARACTERS_FOLDER/${parts[1]}.json'), parts[1]);
    }
    else
    {
      // 裸角色名：先读「这首歌所属 mod」里的同名角色，再猜唯一提供这个名字的 mod。
      if (modFolder != null && modFolder.length > 0)
      {
        value = readHealthIconFile(modFilePath(modFolder, '$CHARACTERS_FOLDER/$characterId.json'), characterId);
      }
      if (value.length == 0)
      {
        final owner:Null<String> = ownerModForCharacter(characterId);
        if (owner != null) value = readHealthIconFile(modFilePath(owner, '$CHARACTERS_FOLDER/$characterId.json'), characterId);
      }
    }

    healthIconCache.set(cacheKey, value);
    return value.length == 0 ? null : value;
    #else
    return null;
    #end
  }

  static function readHealthIconFile(path:Null<String>, characterName:String):String
  {
    #if sys
    if (path == null || !sys.FileSystem.exists(path)) return '';

    try
    {
      final raw:Null<Dynamic> = PsychJson.parse(sys.io.File.getContent(path));
      if (raw == null) return '';

      final declared:Null<String> = readOptionalString(raw, 'healthicon');
      if (declared != null && StringTools.trim(declared).length > 0) return StringTools.trim(declared);

      // Psych 的缺省就是角色名本身（`Character.hx` 里 `healthIcon = json.healthicon ?? curCharacter`）。
      return characterName;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read healthicon for "$characterName": $e');
      return '';
    }
    #else
    return '';
    #end
  }

  /**
   * Psych 模组的歌曲作者。
   *
   * Psych 的谱面本身不存曲师，模组把作者写在哪完全看作者习惯，这里按常见顺序找：
   * 1. `data/<song>/<song>-metadata.json`（Psych 图表编辑器保存的歌曲信息）的 `artist`；
   * 2. 谱面 JSON 自己的 `song.artist` / `song.songArtist`（`FNFLegacyData` 已经解析）。
   *
   * @return 去掉首尾空白的作者名；都没有时返回 `null`，调用方保留导入器的默认值。
   */
  public static function readPsychSongArtist(modFolder:String, songName:String, chartArtist:Null<String>):Null<String>
  {
    #if sys
    if (chartArtist != null && StringTools.trim(chartArtist).length > 0) return StringTools.trim(chartArtist);

    var artist:Null<String> = null;

    for (fileName in ['$songName-metadata.json', 'metadata.json'])
    {
      final path:Null<String> = modFilePath(modFolder, 'data/$songName/$fileName');
      if (path == null || !sys.FileSystem.exists(path)) continue;

      try
      {
        final raw:Null<Dynamic> = PsychJson.parse(PsychJson.readText(path));
        if (raw == null) continue;

        for (field in ['artist', 'songArtist', 'songAuthor', 'author'])
        {
          if (!Reflect.hasField(raw, field)) continue;
          final value:Null<String> = readOptionalString(raw, field);
          if (value != null && StringTools.trim(value).length > 0)
          {
            artist = StringTools.trim(value);
            break;
          }
        }
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PsychModHandler] Could not read song metadata "$fileName": $e');
      }

      if (artist != null) break;
    }

    return artist;
    #else
    return null;
    #end
  }

  /**
   * List every stage JSON a Psych mod ships.
   *
   * @return The keys, for example `Akage Reimagined/blanco`.
   */
  public static function listPsychStageKeys():Array<String>
  {
    return listJsonKeys(STAGES_FOLDER);
  }

  /**
   * Find the mod stage whose file name matches the requested id.
   *
   * Psych addresses stages by the file name inside `stages/`, so the mod folder is not part of
   * the id a chart refers to. Codename uses the same addressing for `data/stages/*.xml`, so both
   * lists are searched here and the rest of the engine only ever sees one stage id.
   *
   * @param stageId The stage id.
   * @return The `<mod folder>/<name>` key, or `null` when no mod ships it.
   */
  public static function findPsychStageKey(stageId:String):Null<String>
  {
    if (stageId == null || stageId.length == 0) return null;

    for (key in listPsychStageKeys())
    {
      var slash:Int = key.lastIndexOf('/');
      if (slash < 0) continue;
      if (key.substr(slash + 1).toLowerCase() == stageId.toLowerCase()) return key;
    }

    return CodenameModHandler.findStageKey(stageId);
  }

  /**
   * 只由 Lua 脚本定义、没有舞台 JSON 的 Psych 舞台。
   *
   * Psych 的舞台类是按舞台 id 硬编码的一张 `switch`，而脚本舞台（`stages/<id>.lua`）不需要任何
   * 声明文件：`StageData.getStageFile()` 找不到 JSON 就用 `dummy()` 的站位，风景全靠脚本建。
   * 这类舞台在 Psych 里能用，所以这里也要认出来。
   *
   * 刻意和 {@link findPsychStageKey} 分开：那张表是「模组提供了同名的舞台 JSON」，会被
   * {@link normalizePsychStageId} 当成「不要映射到内置舞台」的依据；而脚本舞台不能挡住内置舞台
   * —— Psych 里 `"stage": "school"` 是「内置学校 + 学校的 Lua」，两张都要。
   *
   * @param stageId 舞台 id（舞台文件名，不含 `.lua`）。
   * @return `<mod folder>/<name>`，没有脚本舞台时返回 `null`。
   */
  public static function findStageScriptKey(stageId:String):Null<String>
  {
    #if sys
    if (stageId == null || stageId.length == 0) return null;

    for (key in listStageScriptKeys())
    {
      var slash:Int = key.lastIndexOf('/');
      if (slash < 0) continue;
      if (key.substr(slash + 1).toLowerCase() == stageId.toLowerCase()) return key;
    }
    #end

    return null;
  }

  /**
   * 已启用 Psych 模组里 `stages/*.lua` 的键，形如 `<mod folder>/<name>`。
   */
  static function listStageScriptKeys():Array<String>
  {
    if (_stageScriptKeys != null) return _stageScriptKeys;

    var result:Array<String> = [];

    #if sys
    for (dirName in listInstalledModDirs())
    {
      if (!isPsychMod(dirName)) continue;

      var dir:Null<String> = modFilePath(dirName, STAGES_FOLDER);
      if (dir == null) continue;

      for (name in listDirCached(dir))
      {
        if (!name.toLowerCase().endsWith('.lua')) continue;
        result.push('$dirName/${Path.withoutExtension(name)}');
      }
    }
    #end

    result.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    _stageScriptKeys = result;
    return result;
  }

  /**
   * Map a Psych chart's stage id onto this engine's built-in stage ids.
   *
   * Psych names its vanilla Week 1 stage `stage` (see `source-p/states/PlayState.hx`:
   * `case 'stage': new StageWeek1()`), but V-Slice's built-in id is `mainStage` (see
   * `Constants.DEFAULT_STAGE`). A Psych chart that says `"stage": "stage"` therefore named no
   * stage this engine can load: `StageRegistry.fetchEntry('stage')` returned null, so the song
   * built with no stage at all, and the Lua loader looked for a non-existent `stages/stage.lua`.
   *
   * The same applies to Psych's other vanilla stage names, which all differ from V-Slice's:
   * `spooky`/`philly`/`limo`/`mall`/`tank` vs `spookyMansion`/`phillyStreets`/`limoRide`/
   * `mallXmas`/`tankmanBattlefield`.
   *
   * IMPORTANT: only remap when no mod actually ships a stage with that exact id. If a mod provides
   * `stages/stage.json`, then `stage` is a real mod stage and must be kept as-is - `findPsychStageKey`
   * already gives built-in ids priority, and remapping here would silently hide that stage.
   */
  public static function normalizePsychStageId(stageId:String):String
  {
    if (stageId == null || stageId.length == 0) return stageId;

    #if sys
    // A mod (or Codename) providing this exact stage wins; keep the id untouched.
    if (findPsychStageKey(stageId) != null) return stageId;
    #end

    return switch (stageId.toLowerCase())
    {
      case 'stage': 'mainStage';
      case 'spooky': 'spookyMansion';
      case 'philly': 'phillyStreets';
      case 'limo': 'limoRide';
      case 'mall': 'mallXmas';
      case 'tank': 'tankmanBattlefield';
      case _: stageId;
    };
  }

  /**
   * Read a Psych mod's character JSON and translate it into V-Slice's `CharacterData`.
   *
   * Psych stores characters as `characters/<id>.json` with an `image` path relative to the mod
   * (for example `characters/miku`) and animations whose `name` is the spritesheet frame prefix,
   * while V-Slice expects an `assetPath` and an explicit `prefix`. Everything else - position,
   * scale, flip and the health icon - maps across directly.
   *
   * @param key A key from `listPsychCharacterKeys()`.
   * @return The translated character data, or `null` when it could not be read.
   */
  public static function readPsychCharacter(key:String):Null<CharacterData>
  {
    #if sys
    var parts:Null<Array<String>> = splitKey(key);
    if (parts == null) return null;

    var path:Null<String> = modFilePath(parts[0], '$CHARACTERS_FOLDER/${parts[1]}.json');
    if (path == null || !sys.FileSystem.exists(path)) return readPsychDefaultCharacter(parts);

    var raw:Null<Dynamic> = null;
    try
    {
      raw = PsychJson.parse(sys.io.File.getContent(path));
    }

    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not parse Psych character "$key": $e');
      return null;
    }

    if (raw == null) return null;

    return buildPsychCharacterData(raw, parts[0], parts[1]);
    #else
    return null;
    #end
  }

  /**
   * Translate an already-parsed Psych character JSON into V-Slice's `CharacterData`.
   *
   * Split out from {@link readPsychCharacter} so that other engines can reuse the translation by
   * building the same JSON shape: a Codename character is an XML file, but what it describes -
   * an atlas, a few animations with offsets, an icon - is exactly what this expects.
   *
   * @param raw The Psych character JSON, already parsed.
   * @param modFolder The mod the character belongs to, used for the icon's owner.
   * @param characterName The character's file name without extension.
   * @return The translated data, or `null` when the JSON declares no usable animations.
   */
  public static function buildPsychCharacterData(raw:Dynamic, modFolder:String, characterName:String):Null<CharacterData>
  {
    #if sys
    if (raw == null) return null;

    var animations:Array<AnimationData> = readPsychCharacterAnimations(raw);
    if (!hasDirectionalSingAnimations(animations))
    {
      var singAnimationsPath:Null<String> = modFilePath(modFolder, '$CHARACTERS_FOLDER/${characterName}-(with sing animations).json');
      if (singAnimationsPath != null && sys.FileSystem.exists(singAnimationsPath))
      {
        try
        {
          var singRaw:Dynamic = PsychJson.parse(sys.io.File.getContent(singAnimationsPath));
          // 基础 JSON 是权威：它已有的动作一个不补；变体里多出来的（sing 四方向，以及作者
          // 放进变体里的其它自定义动作）全部补进来。之前只补 sing 四方向，变体里自定义
          // 动作（hey、特殊 idle 等）会整个丢失，playAnim 时找不到动作。
          var existingNames:Map<String, Bool> = [
            for (animation in animations) animation.name.toLowerCase() => true
          ];
          for (animation in readPsychCharacterAnimations(singRaw))
          {
            if (!existingNames.exists(animation.name.toLowerCase()))
            {
              animations.push(animation);
              existingNames.set(animation.name.toLowerCase(), true);
            }
          }
        }
        catch (e:Dynamic)
        {
          trace(' WARNING '.warning() + '[PsychModHandler] Could not read optional sing animations for "$modFolder/$characterName": $e');
        }
      }
    }

    if (animations.length == 0)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Psych character "$modFolder/$characterName" declares no animations.');
      return null;
    }

    var image:Null<String> = readOptionalString(raw, 'image');
    if (image == null || image.length == 0) image = '$CHARACTERS_FOLDER/${characterName}';

    // Psych 按磁盘上实际有什么来选图集类型（`source-p073/objects/Character.hx`）：有
    // `<image>.xml` 就按 Sparrow 读，没有但有 `<image>.txt` 就按 packer 读。只认 Sparrow 的话，
    // 用 packer 图集的老模组会读到一张没有任何帧的角色 —— 舞台上什么都看不到，看起来像
    // 「角色加载失败」，而文件其实全都在。
    var renderType:CharacterRenderType = inferPsychCharacterRenderType(modFolder, image);

    // A plain path, exactly like V-Slice's own `characters/bf`: the loader resolves it through
    // `Paths`, and `getSparrowAtlas` appends the library prefix itself. Qualifying it here would
    // make the prefix appear twice (`preload:assets/images/preload:characters/x`), and the atlas
    // would silently fail to load, leaving an invisible character.
    var assetPath:String = image;

    var healthIconId:Null<String> = readOptionalString(raw, 'healthicon');
    if (healthIconId == null || healthIconId.length == 0) healthIconId = characterName;

    var iconScale:Float = readFloat(raw, 'healthicon_scale', 1.0);
    if (iconScale <= 0) iconScale = 1.0;

    // Psych derives the dance cadence from the animation list (`source-p` Character
    // .recalculateDanceIdle): characters alternating `danceLeft`/`danceRight` bop every beat,
    // characters with a plain `idle` bop every two. Psych's JSON has no field for it, and
    // defaulting to V-Slice's "every beat" made every converted idle-dancer bop twice as fast.
    var hasDanceLeft:Bool = false;
    var hasDanceRight:Bool = false;
    for (animation in animations)
    {
      switch (animation.name.toLowerCase())
      {
        case 'danceleft':
          hasDanceLeft = true;
        case 'danceright':
          hasDanceRight = true;
        default:
      }
    }
    var defaultDanceEvery:Float = (hasDanceLeft && hasDanceRight) ? 1.0 : 2.0;

    var result:CharacterData = {
      version: CharacterDataParser.CHARACTER_DATA_VERSION,
      name: readOptionalString(raw, 'name') ?? characterName,
      renderType: renderType,
      assetPath: assetPath,
      // Psych stores the character's position in `position`; V-Slice calls it `offsets`.
      offsets: readFloatArray(raw, 'position') ?? [0, 0],
      cameraOffsets: readFloatArray(raw, 'camera_position') ?? [0, 0],
      // Psych 语义的相机偏移（boyfriend 的 x 是减法），Stage 靠这个标记决定是否翻转符号，
      // 即使该角色被用在 V-Slice 原生舞台上也能得到正确焦点。
      psychSemantics: true,
      scale: readFloat(raw, 'scale', 1.0),
      // `no_antialiasing` is the inverse of V-Slice's `isPixel`.
      isPixel: readBool(raw, 'no_antialiasing', false),
      flipX: readBool(raw, 'flip_x', false),
      singTime: readFloat(raw, 'sing_duration', 4.0),
      danceEvery: readFloat(raw, 'dance_every', defaultDanceEvery),
      healthIcon: {
        id: healthIconId,
        modFolder: modFolder,
        scale: iconScale,
        flipX: false,
        isPixel: readBool(raw, 'no_antialiasing', false),
        offsets: [0, 25]
      },
      death: null,
      startingAnimation: 'idle',
      animations: animations,
      applyStageMatrix: false,
      atlasSettings: null
    };

    return result;
    #else
    return null;
    #end
  }

  /**
   * Psych 角色用哪种图集格式。
   *
   * Psych 自己在 `Character.hx` 里按文件类型逐个试：`.xml` 是 Sparrow，`.txt` 是 packer，
   * `.json` 是 Aseprite。这里只区分本引擎支持的前两种 —— 角色 JSON 里没有「图集类型」这个字段，
   * 靠磁盘上的扩展名推断是唯一和 Psych 一致的做法。
   *
   * @param modFolder 角色所属模组。
   * @param image 角色 JSON 的 `image` 字段（例如 `characters/man`）。
   */
  static function inferPsychCharacterRenderType(modFolder:String, image:String):CharacterRenderType
  {
    #if sys
    var relative:String = StringTools.replace(image, '\\', '/');
    while (relative.startsWith('/'))
      relative = relative.substr(1);
    if (relative.startsWith('images/')) relative = relative.substr('images/'.length);

    // 作者有时会把 `.png` 一起写进 `image`，扩展名只用来判断类型。
    final dot:Int = relative.lastIndexOf('.');
    if (dot > relative.lastIndexOf('/')) relative = relative.substr(0, dot);

    if (resolveModFileCase(modFolder, 'images/$relative.xml') != null) return CharacterRenderType.Sparrow;
    if (resolveModFileCase(modFolder, 'images/$relative.txt') != null) return CharacterRenderType.Packer;
    #end

    return CharacterRenderType.Sparrow;
  }

  static function readPsychDefaultCharacter(parts:Array<String>):Null<CharacterData>
  {
    if (parts[1].toLowerCase() != 'gf' || !hasPsychCharacterAtlas('${parts[0]}/${parts[1]}', 'characters/GF_assets')) return null;

    var makeAnimation:String->String->Null<Array<Int>>->AnimationData = function(name, prefix, indices)
    {
      return {
        name: name,
        prefix: prefix,
        offsets: [0, 0],
        frameRate: 24,
        frameIndices: indices,
        looped: false
      };
    };

    return {
      version: CharacterDataParser.CHARACTER_DATA_VERSION,
      name: 'Girlfriend',
      renderType: CharacterRenderType.Sparrow,
      assetPath: 'characters/GF_assets',
      offsets: [0, 0],
      cameraOffsets: [0, 0],
      psychSemantics: true,
      scale: 1,
      isPixel: false,
      flipX: false,
      singTime: 4,
      danceEvery: 1,
      healthIcon: {
        id: 'gf',
        modFolder: parts[0],
        scale: 1,
        flipX: false,
        isPixel: false,
        offsets: [0, 25]
      },
      death: null,
      startingAnimation: 'danceRight',
      animations: [
        makeAnimation('cheer', 'GF Cheer', null),
        makeAnimation('sad', 'gf sad', null),
        makeAnimation('danceLeft', 'GF Dancing Beat', [30].concat([for (i in 0...15) i])),
        makeAnimation('danceRight', 'GF Dancing Beat', [for (i in 15...30) i]),
        makeAnimation('singLEFT', 'GF left note', null),
        makeAnimation('singDOWN', 'GF Down Note', null),
        makeAnimation('singUP', 'GF Up Note', null),
        makeAnimation('singRIGHT', 'GF Right Note', null),
        makeAnimation('hairBlow', 'GF Dancing Beat Hair blowing', [for (i in 0...16) i]),
        makeAnimation('scared', 'GF FEAR ', null)
      ],
      applyStageMatrix: false,
      atlasSettings: null
    };
  }

  static function hasPsychCharacterAtlas(key:String, imagePath:String):Bool
  {
    #if sys
    var keyParts:Null<Array<String>> = splitKey(key);
    if (keyParts == null || imagePath == null || imagePath.length == 0) return false;

    var relative:String = StringTools.replace(imagePath, '\\', '/');
    while (relative.startsWith('/')) relative = relative.substr(1);
    if (relative.startsWith('images/')) relative = relative.substr('images/'.length);

    var extension:Int = relative.lastIndexOf('.');
    if (extension > relative.lastIndexOf('/')) relative = relative.substr(0, extension);

    return resolveModFileCase(keyParts[0], 'images/$relative.png') != null
      && resolveModFileCase(keyParts[0], 'images/$relative.xml') != null;
    #else
    return false;
    #end
  }

  /**
   * 读一个图集 xml 的原文，并剥掉 UTF-8 BOM。
   *
   * `Xml.parse` 见到 BOM 会直接抛 `Xml parse error`，而 Psych 的 xml 大量是在 Windows 上
   * 用记事本 / 某些导出工具生成的（`EF BB BF` 开头）。桌面端和安卓端都会中招，
   * 但表现都一样：图集"文件明明在"却解析失败。
   */
  static function readAtlasXml(path:String):String
  {
    var text:String = sys.io.File.getContent(path);
    if (text != null && text.length > 0 && text.charCodeAt(0) == 0xFEFF) text = text.substr(1);
    return text;
  }

  public static function loadPsychIconAtlas(modFolder:String, iconId:String):Null<FlxAtlasFrames>
  {
    #if sys
    var cacheKey:String = '${modFolder.toLowerCase()}:${iconId.toLowerCase()}';
    var cached:Null<FlxAtlasFrames> = psychIconAtlasCache.get(cacheKey);
    if (cached != null) return cached;

    var imageFile:Null<String> = resolveModIconFile(modFolder, iconId, '.png');
    if (imageFile == null) return null;

    // Pair the XML with the PNG we actually found, so a loosely-matched name cannot borrow
    // another icon's frame data.
    var xmlFile:String = imageFile.substr(0, imageFile.length - 4) + '.xml';
    if (!sys.FileSystem.exists(xmlFile)) return null;

    try
    {
      // 走 `readBitmapFromPath`（先 `fromBytes`）而不是 `BitmapData.fromFile`：
      // 后者在安卓上退化成纯 Haxe 的 PNG 解码器，会静默失败 —— 表现就是模组角色在手机上整块空白。
      var bitmap:Null<BitmapData> = FileUtil.readBitmapFromPath(imageFile);
      if (bitmap == null) return null;

      var atlas:Null<FlxAtlasFrames> = FlxAtlasFrames.fromSparrow(bitmap, readAtlasXml(xmlFile));
      // The freeplay list asks for the same icon once per visible entry and again on every scroll,
      // so decoding the PNG + parsing the XML each time is pure waste.
      if (atlas != null) psychIconAtlasCache.set(cacheKey, atlas);
      return atlas;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not load health icon atlas for "$modFolder/$iconId": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  public static function loadPsychIconGraphic(modFolder:String, iconId:String):Null<FlxGraphic>
  {
    #if sys
    var imageFile:Null<String> = resolveModIconFile(modFolder, iconId, '.png');
    if (imageFile == null) return null;

    var cacheKey:String = 'psych:icon:${modFolder.toLowerCase()}:$iconId';
    var cached:Null<FlxGraphic> = FlxG.bitmap.get(cacheKey);
    if (cached != null) return cached;

    try
    {
      // 走 `readBitmapFromPath`（先 `fromBytes`）而不是 `BitmapData.fromFile`：
      // 后者在安卓上退化成纯 Haxe 的 PNG 解码器，会静默失败 —— 表现就是模组角色在手机上整块空白。
      var bitmap:Null<BitmapData> = FileUtil.readBitmapFromPath(imageFile);
      if (bitmap == null) return null;
      return FlxG.bitmap.add(bitmap, false, cacheKey);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not load health icon for "$modFolder/$iconId": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * Locate an icon file inside a mod, tolerating the naming drift Psych itself trips over.
   *
   * The strict lookup is `images/icons/icon-<healthicon>.png`, but plenty of mods ship
   * `Icon Miku.png` (space instead of dash, capitalised prefix) while the character JSON asks for
   * `Miku`. Psych misses those and silently falls back to the base game; matching after dropping
   * separators and case recovers the intended file without ever matching a *different* name.
   */
  static function resolveModIconFile(modFolder:String, iconId:String, ext:String):Null<String>
  {
    #if sys
    if (iconId == null || iconId.length == 0) return null;

    var exact:Null<String> = resolveModFileCase(modFolder, 'images/icons/icon-$iconId$ext');
    if (exact != null) return exact;

    // Older Psych mods drop the icon straight into `images/` (`images/icon-bf.png`).
    // Only an exact name match here: that folder is full of character textures, and the fuzzy
    // fallback below would happily accept `images/miku.png` (a sprite sheet) as an icon.
    var loose:Null<String> = resolveModFileCase(modFolder, 'images/icon-$iconId$ext');
    if (loose != null) return loose;

    var root:Null<String> = modsRoot();
    if (root == null) return null;

    var folder:String = Path.join([root, modFolder, 'images', 'icons']);

    final wanted:String = normalizeIconName(iconId);
    if (wanted.length == 0) return null;

    final suffix:String = ext.toLowerCase();

    for (entry in listDirCached(folder))
    {
      if (!entry.toLowerCase().endsWith(suffix)) continue;
      var stem:String = entry.substr(0, entry.length - suffix.length);
      if (normalizeIconName(stem) == wanted) return Path.join([folder, entry]);
    }
    #end

    return null;
  }

  /**
   * Strip everything that modders vary freely: case, spaces, dashes, underscores and the
   * `icon-` / `Icon ` prefix. `Icon Miku.png`, `icon-miku.png` and `Miku` all become `miku`.
   */
  static function normalizeIconName(name:String):String
  {
    var result:String = '';

    for (i in 0...name.length)
    {
      var code:Int = name.charCodeAt(i) ?? 0;
      if (code >= 65 && code <= 90) result += String.fromCharCode(code + 32); // A-Z
      else if (code >= 97 && code <= 122) result += String.fromCharCode(code); // a-z
      else if (code >= 48 && code <= 57) result += String.fromCharCode(code); // 0-9
    }

    if (result.length > 4 && result.substr(0, 4) == 'icon') result = result.substr(4);

    return result;
  }

  /**
   * Resolve a base-game health icon on disk, deliberately ignoring the merged mod asset pool.
   *
   * Polymod packs every enabled mod into the same virtual library, so `Assets.exists('icons/icon-bf')`
   * resolves to whichever mod happens to win the priority order. Psych never behaves that way: it
   * searches the current mod, then globally-running mods, then the base game - never an unrelated
   * mod. Falling back through the merged pool is exactly what makes same-named icons bleed between
   * mods, so when a Psych character has no icon of its own we read the base game's own file.
   */
  public static function loadBaseIconAtlas(iconId:String):Null<FlxAtlasFrames>
  {
    #if sys
    var imagePath:Null<String> = resolveBaseIconPath(iconId);
    if (imagePath != null)
    {
      var xmlPath:String = imagePath.substr(0, imagePath.length - 4) + '.xml';
      if (sys.FileSystem.exists(xmlPath))
      {
        try
        {
          var bitmap:Null<BitmapData> = FileUtil.readBitmapFromPath(imagePath);
          if (bitmap != null) return FlxAtlasFrames.fromSparrow(bitmap, readAtlasXml(xmlPath));
        }
        catch (e:Dynamic)
        {
          trace(' WARNING '.warning() + '[PsychModHandler] Could not load base health icon atlas "$iconId": $e');
        }
      }
    }
    #end

    // 磁盘上没有（安卓把 assets 打进包里）时，从 `vanillaicons` 这个**独立库**读。
    // 不能退到 `Paths.image(key)` 的默认解析：那是 Polymod 的合并池，任何 mod 的同名
    // `icon-<id>.png` 都会赢 —— 这正是「模组调用原版 bf，却显示别的模组的 bf」的来源。
    return loadBaseIconAtlasFromAssets(iconId);
  }

  /**
   * 原版图标的图集（包内通道）。
   *
   * 只认 `Paths.resolveBaseCharacterIcon` 给出的「游戏包自带」路径（优先 `vanillaicons` 库），
   * 与 {@link loadBaseIconAtlas} 的磁盘通道并列，互不依赖。
   */
  static function loadBaseIconAtlasFromAssets(iconId:String):Null<FlxAtlasFrames>
  {
    if (iconId == null || iconId.length == 0) return null;

    final assetPath:Null<String> = funkin.Paths.resolveBaseCharacterIcon(iconId);
    if (assetPath == null) return null;

    final library:String = funkin.Paths.getLibrary(assetPath);
    final key:String = funkin.Paths.stripLibrary(assetPath);

    try
    {
      final xmlPath:String = funkin.Paths.file('images/$key.xml', openfl.utils.AssetType.TEXT, library);
      if (!openfl.Assets.exists(xmlPath)) return null;

      return funkin.Paths.getSparrowAtlas(key, library);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read the packaged base icon atlas "$iconId": $e');
      return null;
    }
  }

  /**
   * Same as `loadBaseIconAtlas`, for the legacy two-frame icon format.
   */
  public static function loadBaseIconGraphic(iconId:String):Null<FlxGraphic>
  {
    #if sys
    var imagePath:Null<String> = resolveBaseIconPath(iconId);
    if (imagePath != null)
    {
      var cacheKey:String = 'psych:baseicon:${iconId.toLowerCase()}';
      var cached:Null<FlxGraphic> = FlxG.bitmap.get(cacheKey);
      if (cached != null) return cached;

      try
      {
        var bitmap:Null<BitmapData> = FileUtil.readBitmapFromPath(imagePath);
        if (bitmap != null) return FlxG.bitmap.add(bitmap, false, cacheKey);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PsychModHandler] Could not load base health icon "$iconId": $e');
      }
    }
    #end

    return loadBaseIconGraphicFromAssets(iconId);
  }

  /**
   * 原版图标的单张图（包内通道，只认 `vanillaicons` / `shared` 这类独立库）。
   *
   * 不能用不带库的 `Paths.image(key)`：那是 Polymod 的合并池，mod 的同名 `icon-<id>.png`
   * 会覆盖掉原版的。
   */
  static function loadBaseIconGraphicFromAssets(iconId:String):Null<FlxGraphic>
  {
    if (iconId == null || iconId.length == 0) return null;

    final assetPath:Null<String> = funkin.Paths.resolveBaseCharacterIcon(iconId);
    if (assetPath == null) return null;

    final library:String = funkin.Paths.getLibrary(assetPath);
    final key:String = funkin.Paths.stripLibrary(assetPath);

    final cacheKey:String = 'psych:baseicon:$library:${iconId.toLowerCase()}';
    final cached:Null<FlxGraphic> = FlxG.bitmap.get(cacheKey);
    if (cached != null && !cached.isDestroyed) return cached;

    try
    {
      final imagePath:String = funkin.Paths.image(key, library);
      if (!openfl.Assets.exists(imagePath)) return null;

      final graphic:Null<FlxGraphic> = FlxG.bitmap.add(imagePath, false, cacheKey);
      if (graphic != null) graphic.persist = true;

      return graphic;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read the packaged base icon "$iconId": $e');
      return null;
    }
  }

  /**
   * Idle frame of a base-game icon, read straight from disk.
   *
   * Used by the freeplay character list: a Psych character with no icon of its own must fall back
   * to the base game, and going through `Paths` there would let an unrelated mod's identical icon
   * win the merged pool instead.
   */
  public static function loadBaseIconFrame(iconId:String):Null<flixel.graphics.frames.FlxFrame>
  {
    #if sys
    var atlas:Null<FlxAtlasFrames> = loadBaseIconAtlas(iconId);
    if (atlas != null)
    {
      var idleFrame:Null<flixel.graphics.frames.FlxFrame> = atlas.frames.find(function(frame:flixel.graphics.frames.FlxFrame):Bool
      {
        return frame.name.startsWith('idle');
      });
      if (idleFrame != null) return flixel.graphics.frames.FlxImageFrame.fromImage(FlxGraphic.fromFrame(idleFrame)).frame;
    }

    var graphic:Null<FlxGraphic> = loadBaseIconGraphic(iconId);
    if (graphic != null) return flixel.graphics.frames.FlxImageFrame.fromImage(graphic).frame;

    // 安卓（以及任何把 `assets/` 打进包里的平台）磁盘上根本没有这些文件。
    // `loadBaseIconGraphic` 已经带上了包内兜底，这里再走一次 frame 版的通道（图集形式）。
    return loadBaseIconFrameFromAssets(iconId);
    #else
    return loadBaseIconFrameFromAssets(iconId);
    #end
  }

  /**
   * 原版图标的「包内」兜底（走 `Assets`，但只查游戏包自己的库）。
   *
   * 与 {@link loadBaseIconFrame} 的区别只在取图通道：桌面能直接读磁盘文件时用那个，
   * 读不到（安卓 assets.zip）时用这个。两条路都**不经过 mods**。
   */
  static function loadBaseIconFrameFromAssets(iconId:String):Null<flixel.graphics.frames.FlxFrame>
  {
    if (iconId == null || iconId.length == 0) return null;

    final assetPath:Null<String> = funkin.Paths.resolveBaseCharacterIcon(iconId);
    if (assetPath == null) return null;

    final library:String = funkin.Paths.getLibrary(assetPath);
    final key:String = funkin.Paths.stripLibrary(assetPath);

    try
    {
      final xmlPath:String = funkin.Paths.file('images/$key.xml', openfl.utils.AssetType.TEXT, library);
      if (openfl.Assets.exists(xmlPath))
      {
        final atlas:Null<FlxAtlasFrames> = funkin.Paths.getSparrowAtlas(key, library);
        final idleFrame:Null<flixel.graphics.frames.FlxFrame> = atlas?.frames.find(function(frame:flixel.graphics.frames.FlxFrame):Bool
        {
          return frame.name.startsWith('idle');
        });
        if (idleFrame != null) return flixel.graphics.frames.FlxImageFrame.fromImage(FlxGraphic.fromFrame(idleFrame)).frame;
      }

      final imagePath:String = funkin.Paths.image(key, library);
      if (!openfl.Assets.exists(imagePath)) return null;

      final graphic:Null<FlxGraphic> = FlxG.bitmap.add(imagePath);
      if (graphic == null) return null;

      return flixel.graphics.frames.FlxImageFrame.fromImage(graphic).frame;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read the packaged base icon "$iconId": $e');
      return null;
    }
  }

  /**
   * Idle frame of an icon owned by a single mod, for V-Slice characters which do not record
   * which mod they came from. Returns `null` when the ownership is ambiguous (several mods ship
   * the same character), in which case the caller keeps the merged-pool behaviour.
   */
  public static function loadOwnedIconFrame(characterName:String, iconId:String):Null<flixel.graphics.frames.FlxFrame>
  {
    #if sys
    var modFolder:Null<String> = ownerModForCharacter(characterName);
    if (modFolder == null) return null;

    var atlas:Null<FlxAtlasFrames> = loadPsychIconAtlas(modFolder, iconId);
    if (atlas != null)
    {
      var idleFrame:Null<flixel.graphics.frames.FlxFrame> = atlas.frames.find(function(frame:flixel.graphics.frames.FlxFrame):Bool
      {
        return frame.name.startsWith('idle');
      });
      if (idleFrame != null) return flixel.graphics.frames.FlxImageFrame.fromImage(FlxGraphic.fromFrame(idleFrame)).frame;
    }

    var graphic:Null<FlxGraphic> = loadPsychIconGraphic(modFolder, iconId);
    if (graphic != null) return flixel.graphics.frames.FlxImageFrame.fromImage(graphic).frame;
    #end

    return null;
  }

  /**
   * Idle frame of an icon that lives inside one **specific** mod.
   *
   * Psych resolves an icon in the folder of the mod that is currently playing, then in the base
   * game - never in an unrelated mod. {@link loadOwnedIconFrame} can only imitate that when a
   * character belongs to exactly one mod; when the song itself tells us which mod is playing we can
   * be exact: read that mod's own `icon-<id>` first, fall back to {@link loadBaseIconFrame} after.
   *
   * @param modFolder 模组目录名（`PsychSong.modFolder`）。
   * @param iconId    图标名（角色的 `healthIcon.id`，或角色名本身）。
   */
  public static function loadModIconFrame(modFolder:String, iconId:String):Null<flixel.graphics.frames.FlxFrame>
  {
    #if sys
    if (modFolder == null || modFolder.length == 0) return null;
    if (iconId == null || iconId.length == 0) return null;

    var atlas:Null<FlxAtlasFrames> = loadPsychIconAtlas(modFolder, iconId);
    if (atlas != null)
    {
      var idleFrame:Null<flixel.graphics.frames.FlxFrame> = atlas.frames.find(function(frame:flixel.graphics.frames.FlxFrame):Bool
      {
        return frame.name.startsWith('idle');
      });
      if (idleFrame != null) return idleFrame;
    }

    var graphic:Null<FlxGraphic> = loadPsychIconGraphic(modFolder, iconId);
    if (graphic != null) return flixel.graphics.frames.FlxImageFrame.fromImage(graphic).frame;
    #end

    return null;
  }

  /**
   * The mod a Psych song came from, or `null` for anything else.
   *
   * Freeplay uses it as the "which mod is playing" context when picking character icons: a song
   * from mod A must show mod A's `icon-bf`, not mod B's identically-named one.
   */
  public static function psychSongModFolder(songId:Null<String>):Null<String>
  {
    if (songId == null || songId.length == 0) return null;

    var entry:Null<PsychSong> = psychSongs.get(songId);
    var folder:Null<String> = entry?.modFolder;

    return (folder == null || folder.length == 0) ? null : folder;
  }

  /**
   * 正在游玩的那首歌属于哪个 mod（不是 Psych 歌、或没有 PlayState 时返回 `null`）。
   *
   * 游戏内 HUD 的头像必须按这个来选文件：同一首 mod 歌里 `bf` 可以是作者替换过的版本，
   * 而「唯一归属」的推断对原版角色名（bf/dad/gf…）是故意放弃的 —— 原版角色人人都有，
   * 谁也不"唯一"拥有它。Freeplay 早就按歌曲取 mod 了，这里补上游戏内同一条上下文。
   */
  public static function currentSongModFolder():Null<String>
  {
    final playState:Null<funkin.play.PlayState> = funkin.play.PlayState.instance;
    if (playState == null) return null;

    final song:Null<funkin.play.song.Song> = playState.currentSong;
    if (song == null) return null;

    return psychSongModFolder(song.id);
  }

  /**
   * 这个 mod 是否自带 `characters/<name>.json` 或 `icon-<iconId>.png`。
   *
   * 用来判断「这首歌的 mod 认不认这个角色/图标」：认，就按 Psych 的查找顺序只用它自己的文件；
   * 不认，就说明该角色/图标来自别处，继续走后面的兜底。
   */
  public static function modShipsCharacterIcon(modFolder:String, characterName:Null<String>, iconId:Null<String>):Bool
  {
    #if sys
    if (modFolder == null || modFolder.length == 0) return false;

    if (characterName != null && characterName.length > 0
      && resolveModFileCase(modFolder, '$CHARACTERS_FOLDER/$characterName.json') != null) return true;

    if (iconId != null && iconId.length > 0 && resolveModIconFile(modFolder, iconId, '.png') != null) return true;
    #end

    return false;
  }

  /**
   * 决定「这个角色的头像该从哪个 mod 的文件夹里找」。
   *
   * 查找顺序与 Psych 一致：
   * 1. `psych:<mod>/<name>` —— 归属已经写在 id 里，直接用；
   * 2. 正在播放的歌曲所属 mod，前提是它自带这个角色或这个图标（同名的原版角色也能正确取到作者
   *    替换过的头像，而不会落到合并资源池里被别的 mod 抢走）；
   * 3. 唯一提供该角色名的 mod（V-Slice 角色没有归属信息时只能这样猜）；
   * 4. 都没有 → `null`，调用方退回合并资源池（= 原版行为）。
   *
   * @param characterId   角色 id（`psych:<mod>/<name>` 或裸名字）。
   * @param iconId        图标名（`healthIcon.id`，缺省时传角色名）。
   * @param songModFolder 当前歌曲所属 mod（`currentSongModFolder()`）。
   */
  public static function iconOwnerMod(characterId:Null<String>, iconId:Null<String>, ?songModFolder:Null<String>):Null<String>
  {
    final key:Null<String> = characterId == null ? null : psychCharacterKeyFromId(characterId);
    if (key != null)
    {
      final parts:Null<Array<String>> = splitKey(key);
      return parts == null ? null : parts[0];
    }

    // 游戏包自带这张脸（`icons/icon-bf` / `freeplay/icons/bfpixel` …）→ 判定成原版角色，归属就是
    // 「原版」，不许下面两条推断把它改判给某个 mod。
    //
    // 少了这一步，`bf` / `gf` / `dad` 这类原版角色在模组歌里会被 `modShipsCharacterIcon()` 判成
    // 「这首歌的 mod 自带 bf 的图标」，于是原版角色顶着某个 mod 改过的脸出场 —— 也就是
    // 「连原版的同名角色也变成 mod 里面的了」。模组自己的角色（`psych:<mod>/<name>` 或游戏包
    // 没有的新名字）不受影响，仍然走下面两条。
    if (characterId != null && characterId.length > 0 && funkin.Paths.hasBaseCharacterIcon(iconId ?? characterId)) return null;

    if (songModFolder != null && songModFolder.length > 0 && modShipsCharacterIcon(songModFolder, characterId, iconId)) return songModFolder;

    return characterId == null ? null : ownerModForCharacter(characterId);
  }

  static function resolveBaseIconPath(iconId:String):Null<String>
  {
    #if sys
    if (iconId == null || iconId.length == 0) return null;

    var gameDir:Null<String> = FileUtil.gameDirectory;
    if (gameDir == null) return null;

    for (relative in baseIconCandidates(iconId))
    {
      var full:String = Path.join([gameDir, relative]);
      if (sys.FileSystem.exists(full)) return full;
    }
    #end

    return null;
  }

  /**
   * Base-game icon paths to try, in the same order as `Paths.resolveBaseCharacterIcon`.
   */
  static function baseIconCandidates(iconId:String):Array<String>
  {
    var result:Array<String> = [];

    for (folder in ['assets/images/icons', 'assets/preload/images/icons', 'assets/shared/images/icons'])
    {
      result.push('$folder/icon-$iconId.png');
    }

    // V-Slice ships pixel icons as `freeplay/icons/<name>pixel.png`.
    final parts:Array<String> = iconId.split('-');
    var accumulated:String = '';
    for (i in 0...parts.length)
    {
      accumulated += parts[i];
      for (folder in ['assets/images/freeplay/icons', 'assets/preload/images/freeplay/icons', 'assets/shared/images/freeplay/icons'])
      {
        result.push('$folder/${accumulated}pixel.png');
      }
      if (i < parts.length - 1) accumulated += '-';
    }

    return result;
  }

  /**
   * Load a Psych character atlas directly from its owning mod.
   *
   * Character IDs are owner-qualified when they collide with base-game IDs. Looking up their
   * generic `images/characters/<id>` asset key can still resolve the base game's same-named
   * texture first, so these atlases must be loaded from the mod's filesystem path.
   */
  public static function loadPsychCharacterAtlas(key:String, imagePath:String):Null<FlxAtlasFrames>
  {
    #if sys
    var keyParts:Null<Array<String>> = splitKey(key);
    if (keyParts == null || imagePath == null || imagePath.length == 0) return null;

    var relative:String = StringTools.replace(imagePath, '\\', '/');
    while (relative.startsWith('/')) relative = relative.substr(1);
    if (relative.startsWith('images/')) relative = relative.substr('images/'.length);

    var extension:Int = relative.lastIndexOf('.');
    if (extension > relative.lastIndexOf('/')) relative = relative.substr(0, extension);

    var cacheKey:String = '${keyParts[0]}:$relative';
    var cached:Null<FlxAtlasFrames> = psychCharacterAtlasCache.get(cacheKey);
    if (cached != null) return cached;

    var imageFile:Null<String> = resolveModFileCase(keyParts[0], 'images/$relative.png');
    var xmlFile:Null<String> = resolveModFileCase(keyParts[0], 'images/$relative.xml');
    if (imageFile == null || xmlFile == null)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Missing Psych character atlas for "$key": $relative');
      return null;
    }

    try
    {
      // 走 `readBitmapFromPath`（先 `fromBytes`）而不是 `BitmapData.fromFile`：
      // 后者在安卓上退化成纯 Haxe 的 PNG 解码器，会静默失败 —— 表现就是模组角色在手机上整块空白。
      var bitmap:Null<BitmapData> = FileUtil.readBitmapFromPath(imageFile);
      if (bitmap == null)
      {
        trace(' WARNING '.warning() + '[PsychModHandler] Could not decode Psych character image "$imageFile".');
        return null;
      }

      var atlas:Null<FlxAtlasFrames> = FlxAtlasFrames.fromSparrow(bitmap, readAtlasXml(xmlFile));
      if (atlas == null)
      {
        trace(' WARNING '.warning() + '[PsychModHandler] Could not parse Psych character atlas "$xmlFile".');
        return null;
      }

      psychCharacterAtlasCache.set(cacheKey, atlas);
      return atlas;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not load Psych character atlas "$key": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * Load a base-game character atlas from disk, bypassing the merged mod asset pool.
   *
   * `Paths.getSparrowAtlas` searches Polymod's merged library, where every enabled mod is stacked
   * on top of the base game. A Psych character whose own atlas is missing would therefore borrow
   * the spritesheet of an unrelated mod that happens to ship the same `characters/<name>`. Psych's
   * search order stops at the base game, so do the same by reading the base game's own files.
   */
  public static function loadBaseCharacterAtlas(imagePath:String):Null<FlxAtlasFrames>
  {
    #if sys
    if (imagePath == null || imagePath.length == 0) return null;

    var relative:String = StringTools.replace(imagePath, '\\', '/');
    while (relative.startsWith('/')) relative = relative.substr(1);
    if (relative.startsWith('images/')) relative = relative.substr('images/'.length);

    var extension:Int = relative.lastIndexOf('.');
    if (extension > relative.lastIndexOf('/')) relative = relative.substr(0, extension);

    var cached:Null<FlxAtlasFrames> = baseCharacterAtlasCache.get(relative);
    if (cached != null) return cached;

    var gameDir:Null<String> = FileUtil.gameDirectory;
    if (gameDir == null) return null;

    for (folder in ['assets/shared/images', 'assets/images'])
    {
      var imageFile:String = Path.join([gameDir, '$folder/$relative.png']);
      var xmlFile:String = Path.join([gameDir, '$folder/$relative.xml']);
      if (!sys.FileSystem.exists(imageFile) || !sys.FileSystem.exists(xmlFile)) continue;

      try
      {
        // 走 `readBitmapFromPath`（先 `fromBytes`）而不是 `BitmapData.fromFile`：
        // 后者在安卓上退化成纯 Haxe 的 PNG 解码器，会静默失败 —— 表现就是模组角色在手机上整块空白。
        var bitmap:Null<BitmapData> = FileUtil.readBitmapFromPath(imageFile);
        if (bitmap == null) continue;

        var atlas:Null<FlxAtlasFrames> = FlxAtlasFrames.fromSparrow(bitmap, readAtlasXml(xmlFile));
        if (atlas == null) continue;

        baseCharacterAtlasCache.set(relative, atlas);
        return atlas;
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PsychModHandler] Could not load base character atlas "$relative": $e');
        return null;
      }
    }
    #end

    // 磁盘通道失败时的**唯一**兜底：包内资源。
    //
    // 安卓把 `assets/` 打进 APK，`FileSystem.exists(<程序目录>/assets/...png)` 永远为假；
    // 调试构建（`REDIRECT_ASSETS_FOLDER`）的资源在仓库根，也不在 `gameDirectory` 下。
    // 两种情况原来都是「静默返回 null」，于是借用原版图集的 Psych 角色在手机上整块空白。
    return loadBaseCharacterAtlasFromAssets(relative);
  }

  /**
   * 原版角色图集的**包内**通道，与 {@link loadBaseCharacterAtlas} 的磁盘通道并列。
   *
   * 只用来兜「磁盘读不到但包里确实有」的场合（安卓 / 调试构建）。取图走
   * `Assets.getBitmapData()`：它内部是 bytes → `lime_image_load_bytes`（CFFI 在所有原生平台都开），
   * 而 `BitmapData.fromFile()` 在安卓上整条分支都被 lime 关掉了。
   */
  static function loadBaseCharacterAtlasFromAssets(relative:String):Null<FlxAtlasFrames>
  {
    if (relative == null || relative.length == 0) return null;

    // 顺序与磁盘通道一致：`shared/images` 先，再 `images`。
    for (rawLibrary in ['shared', ''])
    {
      final library:Null<String> = rawLibrary.length == 0 ? null : rawLibrary;

      try
      {
        final pngKey:String = funkin.Paths.image(relative, library);
        final xmlKey:String = funkin.Paths.file('images/$relative.xml', openfl.utils.AssetType.TEXT, library);

        if (!openfl.Assets.exists(pngKey, openfl.utils.AssetType.IMAGE)) continue;
        if (!openfl.Assets.exists(xmlKey, openfl.utils.AssetType.TEXT)) continue;

        final bitmap:Null<BitmapData> = openfl.Assets.getBitmapData(pngKey);
        if (bitmap == null) continue;

        var xml:String = openfl.Assets.getText(xmlKey);
        if (xml != null && xml.length > 0 && xml.charCodeAt(0) == 0xFEFF) xml = xml.substr(1);

        final atlas:Null<FlxAtlasFrames> = FlxAtlasFrames.fromSparrow(bitmap, xml);
        if (atlas == null || atlas.frames == null || atlas.frames.length == 0) continue;

        trace(' WARNING '.warning()
          + '[PsychModHandler] 磁盘上找不到原版图集 "$relative"，改用包内资源（可能是别的模组的同名图）。');
        baseCharacterAtlasCache.set(relative, atlas);
        return atlas;
      }
      catch (e:Dynamic) {}
    }

    return null;
  }

  /**
   * Read a mod stage and translate it into V-Slice's `StageData`.
   *
   * Psych 0.7's stage file only carries the zoom and where the three characters stand; the scenery
   * is either a hardcoded stage class chosen by the stage id (`switch (curStage)` in PlayState) or
   * built by `stages/<id>.lua`. Both are covered here: a vanilla stage id inherits the built-in
   * stage's props, a custom one is left to its Lua script.
   *
   * Psych 1.0's Stage Editor writes the scenery into the stage file itself as `objects`, which is
   * translated into props directly.
   *
   * Codename's stage file is XML and *does* carry its scenery, so it is forwarded to
   * `CodenameModHandler`, which turns the props and slots into the same `StageData`.
   *
   * @param key A key from `listPsychStageKeys()`.
   * @return The translated stage data, or `null` when it could not be read.
   */
  public static function readPsychStage(key:String):Null<StageData>
  {
    #if sys
    if (CodenameModHandler.isStageKey(key)) return CodenameModHandler.readStage(key);

    var parts:Null<Array<String>> = splitKey(key);
    if (parts == null) return null;

    var path:Null<String> = modFilePath(parts[0], '$STAGES_FOLDER/${parts[1]}.json');
    if (path == null || !sys.FileSystem.exists(path))
    {
      // 只写了 `stages/<id>.lua`、没写舞台 JSON 的模组：Psych 用 `StageData.dummy()` 的站位兜底
      // （`boyfriend [770,100]` / `opponent [100,100]` / `girlfriend [400,130]`），风景由脚本建。
      // 不认这种情况的话 `fetchEntry()` 会返回 null，玩家看到的是「舞台加载失败」的弹窗，
      // 而这张舞台在 Psych 里是完全正常的。
      return hasPsychStageScript(parts[0], parts[1]) ? makeDummyPsychStage(parts[1]) : null;
    }

    var raw:Null<Dynamic> = null;
    try
    {
      raw = PsychJson.parse(sys.io.File.getContent(path));
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not parse Psych stage "$key": $e');
      return null;
    }

    if (raw == null) return null;

    var result:StageData = new StageData();
    result.name = parts[1];
    result.cameraZoom = readFloat(raw, 'defaultZoom', 1.0);
    // Psych keeps this as `cameraSpeed` and multiplies the follow rate by it every frame. Dropping
    // it pinned every Psych stage to the engine's default rate, so a stage that asked for a
    // slower or snappier camera lagged behind the cast (or overshot it) instead.
    result.cameraSpeed = readFloat(raw, 'camera_speed', 1.0);

    // Psych writes an empty `directory` when the stage has no image folder of its own.
    var directory:Null<String> = readOptionalString(raw, 'directory');
    result.directory = (directory != null && directory.length > 0) ? directory : 'shared';

    // 舞台可以整段不写 `girlfriend`：那表示这张舞台根本没给 GF 留位置。
    //
    // 以前这里把它兜成 `[0, 0]`，GF 就站在画面左上角 —— 那不是「默认站位」，而是一个谁都没
    // 写过的坐标，会直接压在固定位置的道具上，看起来像角色凭空冒出来挡镜头。缺字段与
    // `hide_girlfriend: true` 走同一条路：槽位 alpha 记 0，`Stage.isGirlfriendHidden()` 读它，
    // 相机与 `FocusCamera` 事件都不会再往那个空位看。
    //
    // 和谱面的 `player3: null` 是两件事：那个是「这首歌不要 GF」（`Stage.markGirlfriendAbsent`），
    // 这个是「这张舞台没有 GF 位」。两者任一成立，GF 都不该出现在舞台上。
    final girlfriendSlot:Null<Array<Float>> = readFloatArray(raw, 'girlfriend');
    var hideGirlfriend:Bool = readBool(raw, 'hide_girlfriend', false) || girlfriendSlot == null;

    // Psych names the corner of each character's sprite here and V-Slice names its feet, so `Stage`
    // has to read these slots differently (`isPsychStage`).
    //
    // The camera arrays are optional and only ever *add* to the offsets the engine itself keeps
    // hardcoded in `PlayState.moveCamera`: opponent `+150,-100`, boyfriend `-100,-100`, girlfriend
    // none. V-Slice's own stage files write those same numbers out explicitly (see
    // `data/stages/mainStage.json`), so a Psych stage - which never does - has to have them put
    // back, or the camera sits 150px off and drags the whole cast with it.
    result.characters = {
      bf: makeStageCharacter(readFloatArray(raw, 'boyfriend'), CHARACTER_Z_INDEX_BF, false,
        psychCameraOffsets([-100, -100], readFloatArray(raw, 'camera_boyfriend'))),
      dad: makeStageCharacter(readFloatArray(raw, 'opponent'), CHARACTER_Z_INDEX_DAD, false,
        psychCameraOffsets([150, -100], readFloatArray(raw, 'camera_opponent'))),
      gf: makeStageCharacter(girlfriendSlot, CHARACTER_Z_INDEX_GF, hideGirlfriend,
        psychCameraOffsets([0, 0], readFloatArray(raw, 'camera_girlfriend')))
    };

    // Psych hangs Girlfriend off a group with a slight parallax of her own - vanilla FNF's
    // `gfGroup.scrollFactor.set(0.95, 0.95)` - and V-Slice dropped it. Put it back, because with the
    // camera a couple of thousand pixels out (`hungry` parks it at x 2000) she is drawn about a
    // hundred pixels away from where the mod lines her up.
    result.characters.gf.scroll = [0.95, 0.95];

    // 舞台风景从哪来，两代 Psych 完全不同：
    //
    // - 1.0 的 Stage Editor 把每个精灵写进舞台文件的 `objects` 数组，本身就是「画什么、画在哪」的
    //   数据描述，可以直接翻成 V-Slice 的 props；
    // - 0.7 的舞台文件**只**有角色站位，风景在硬编码的 `states/stages/<舞台 id>.hx` 里
    //   （或由 `stages/<id>.lua` 现搭）。所以要先按舞台 id 认领内置风景，认不出来才交给 Lua。
    applyPsychStageObjects(raw, result);
    if (result.props.length == 0) inheritVanillaStage(result, parts[1]);

    return result;
    #else
    return null;
    #end
  }

  /**
   * 把 Psych 1.0 舞台文件里的 `objects` 数组翻译成 V-Slice 的 `props`。
   *
   * `objects` 的每一项就是「一个精灵」：`type` 决定它是静态图、图集动画还是纯色方块，`image`
   * 是 `images/` 下的图片路径，`x/y/scale/scroll/alpha/angle/flipX/flipY/antialiasing/color`
   * 与 V-Slice 的 `StageDataProp` 一一对应。所以这里只做字段搬运，不需要理解 Psych 的渲染流程。
   *
   * 角色项（`gf`/`dad`/`boyfriend`）跳过：它们的位置已经在同一份文件的 `girlfriend`/`opponent`/
   * `boyfriend` 数组里读过了。但它们在数组中的位置仍然有用 —— Psych 按数组顺序往组里加精灵，
   * 所以排在最后一个角色项之后的物件是**前景**（要盖在角色身上），之前的都在角色背后。
   *
   * @param raw 舞台 JSON，已解析。
   * @param result 正在构建的舞台数据，props 会追加进去。
   */
  static function applyPsychStageObjects(raw:Dynamic, result:StageData):Void
  {
    if (raw == null) return;

    var objects:Dynamic = Reflect.field(raw, 'objects');
    if (!Std.isOfType(objects, Array)) return;

    var list:Array<Dynamic> = cast objects;

    for (index in 0...list.length)
    {
      var entry:Dynamic = list[index];
      if (entry == null) continue;

      var type:String = readString(entry, 'type', '').toLowerCase();
      if (isCharacterObjectType(type))
      {
        // Psych 把角色组和精灵**按数组顺序**依次加进状态（`StageData.addObjectsToState`），
        // 所以下标就是绘制顺序。角色不跟着自己的下标走的话，排在角色之后的物件永远盖不住角色
        // —— `backrooms` 那张雾图片段就应该压在对手身上。
        applyPsychObjectCharacterZIndex(result, type, index);
        continue;
      }

      var assetPath:String = readString(entry, 'image', '');
      var animations:Array<AnimationData> = [];
      var startingAnimation:Null<String> = null;

      switch (type)
      {
        case 'animatedsprite':
          animations = readPsychCharacterAnimations(entry);
          startingAnimation = readOptionalString(entry, 'firstAnimation');
          if (startingAnimation == null && animations.length > 0) startingAnimation = animations[0].name;

        case 'sprite':
          // 静态图片，没有动画。

        case 'square':
          // Psych 给方块建一张 1x1 白图再用 `scale` 拉伸；V-Slice 的颜色矩形是同一件事。
          assetPath = '#FFFFFF';

        default:
          // 未知类型（Psych 自己也是打条日志就跳过）。
          continue;
      }

      if (assetPath.length == 0) continue;

      var prop:StageDataProp = {
        assetPath: assetPath,
        position: [readFloat(entry, 'x', 0), readFloat(entry, 'y', 0)],
        // Psych 按数组顺序绘制，下标就是这一层；角色也是用同样的下标（见上面
        // `applyPsychObjectCharacterZIndex`），所以前后关系自动一致。
        zIndex: index,
        isPixel: !readBool(entry, 'antialiasing', true),
        flipX: readBool(entry, 'flipX', false),
        flipY: readBool(entry, 'flipY', false),
        scale: Right(readFloatArray(entry, 'scale') ?? [1, 1]),
        alpha: readFloat(entry, 'alpha', 1),
        danceEvery: 0,
        scroll: readFloatArray(entry, 'scroll') ?? [1, 1],
        animations: animations,
        startingAnimation: startingAnimation,
        animType: 'sparrow',
        angle: readFloat(entry, 'angle', 0),
        blend: readString(entry, 'blend', ''),
        color: normalizePsychPropColor(readOptionalString(entry, 'color'))
      };

      // 名字是脚本定位物件的唯一手段（`getObjectOrder('bg')` / `setProperty('bg.x', …)`），
      // 有就填，没有就留空让 `Stage` 不登记。
      prop.name = readOptionalString(entry, 'name');

      result.props.push(prop);
    }
  }

  /**
   * `type` 是不是一个角色槽位（而不是舞台自己的精灵）。
   */
  static function isCharacterObjectType(type:String):Bool
  {
    return switch (type.toLowerCase())
    {
      case 'gf' | 'gfgroup' | 'dad' | 'dadgroup' | 'boyfriend' | 'boyfriendgroup': true;
      default: false;
    }
  }

  /**
   * 1.0 舞台的 `objects` 里，角色条目决定角色的绘制层。
   *
   * Psych 的 `StageData.addObjectsToState` 是「按数组顺序把角色组和精灵依次 `add` 进状态」，
   * 所以 `objects` 的下标就是绘制顺序：排在角色后面的物件画在角色之前（前景）。V-Slice 用
   * `zIndex` 表达同一件事，于是这里把角色的 `zIndex` 也改成它自己的下标，前后关系才和原版一致。
   *
   * @param result 正在构建的舞台数据。
   * @param type 条目类型（已转小写）。
   * @param index 条目在 `objects` 里的下标。
   */
  static function applyPsychObjectCharacterZIndex(result:StageData, type:String, index:Int):Void
  {
    switch (type)
    {
      case 'gf' | 'gfgroup':
        result.characters.gf.zIndex = index;
      case 'dad' | 'dadgroup':
        result.characters.dad.zIndex = index;
      case 'boyfriend' | 'boyfriendgroup':
        result.characters.bf.zIndex = index;
      default:
    }
  }

  /**
   * 把 Psych 的颜色写法转成 `FlxColor.fromString` 认识的字符串。
   *
   * Psych 的 `CoolUtil.colorFromString`（`source-p/backend/CoolUtil.hx`）什么都吃：`0xFF00FF`、
   * `#FF00FF`、**不带前缀的 `FF00FF`**、以及 `red` 这类颜色名。它最后兜底成白色。
   *
   * `FlxColor.fromString` 只认 `0x`/`#` 开头的十六进制和颜色名，其余返回 `null`。而 Stage 用
   * `propSprite.color = FlxColor.fromString(...)` 直接把结果赋给精灵 —— `null` 落到 `Int` 上就是
   * `0x00000000`，**整张图 alpha 为 0，等于没加载**。Psych 的 Stage Editor 保存的正是不带 `#`
   * 的 `"FFFFFF"`，所以这条路径必须自己补齐前缀，否则 1.0 舞台的物件全部隐形。
   */
  static function normalizePsychPropColor(color:Null<String>):String
  {
    if (color == null) return '#FFFFFF';

    // Psych 会先去掉制表符和换行（Stage Editor 的输入框能带进来）。
    var value:String = StringTools.trim(color.split('\n').join('').split('\r').join('').split('\t').join(''));
    if (value.length == 0) return '#FFFFFF';

    // `0xAARRGGBB`：Psych 只取最后 6 位，丢弃 alpha。
    if (value.startsWith('0x') || value.startsWith('0X')) value = value.substr(value.length > 6 ? value.length - 6 : 0);

    if (value.startsWith('#')) return value;
    if (PSYCH_HEX_COLOR.match(value)) return '#$value';

    // 颜色名（`red`、`blue`…）交给 `FlxColor.fromString`；其它写法按 Psych 的兜底走白色，
    // 免得解析失败后退回那份「透明」的结果。
    if (PSYCH_COLOR_NAME.match(value)) return value;
    return '#FFFFFF';
  }

  /** 不带前缀的十六进制颜色：`FFF` / `FFFFFF` / `FFFFFFFF`。 */
  static final PSYCH_HEX_COLOR:EReg = ~/^([0-9a-fA-F]{2}){3,4}$/;

  /** 只由字母组成的颜色名（`red`、`skyblue`…）。 */
  static final PSYCH_COLOR_NAME:EReg = ~/^[a-zA-Z]+$/;

  /**
   * Psych 内置角色的 `position`（stage 槽位之上的位移）。
   *
   * Psych 舞台的站位是「舞台槽位 + 角色 JSON 的 `position`」。模组角色由
   * {@link buildPsychCharacterData} 把 `position` 翻进 `globalOffsets`；但内置角色（`bf`/`gf`/
   * `dad` 等）在 V-Slice 里只有另一套坐标系的 `offsets` —— `bf` 是 `[17, 14]`，Psych 是
   * `[0, 350]`。同一个槽位按两套数算，角色就会整体偏掉（backrooms 里 BF 偏左上几十像素）。
   *
   * 数值取自 Psych 自带的 `characters/*.json`，只作为「模组没提供同名角色」时的兜底。
   *
   * @param characterId 角色 id 的最后一段（例如 `bf`、`pico-playable`）。
   * @return `[x, y]`，没收录时返回 `null`。
   */
  public static function psychBaseCharacterPosition(characterId:Null<String>):Null<Array<Float>>
  {
    if (characterId == null || characterId.length == 0) return null;
    return PSYCH_BASE_CHARACTER_POSITIONS.get(characterId.toLowerCase());
  }

  /** Psych 自带角色的 `position`，键为小写角色名。 */
  static final PSYCH_BASE_CHARACTER_POSITIONS:Map<String, Array<Float>> = [
    'bf' => [0, 350],
    'bf-car' => [0, 350],
    'bf-christmas' => [0, 350],
    'bf-dead' => [0, 350],
    'bf-holding-gf' => [0, 350],
    'bf-holding-gf-dead' => [0, 350],
    'bf-pixel' => [0, 350],
    'bf-pixel-dead' => [0, 350],
    'bf-pixel-opponent' => [80, 480],
    'dad' => [0, 0],
    'darnell' => [0, 200],
    'darnell-blazin' => [400, 650],
    'gf' => [0, 0],
    'gf-car' => [0, 0],
    'gf-christmas' => [0, 0],
    'gf-pixel' => [0, 0],
    'gf-tankmen' => [0, 0],
    'mom' => [0, 0],
    'mom-car' => [0, 0],
    'monster' => [0, 100],
    'monster-christmas' => [0, 130],
    'nene' => [70, 230],
    'parents-christmas' => [-500, 0],
    'pico' => [0, 300],
    'pico-blazin' => [-290, 680],
    'pico-dead' => [15, 335],
    'pico-explosion-dead' => [575, 620],
    'pico-playable' => [0, 300],
    'pico-player' => [0, 300],
    'pico-speaker' => [120, -125],
    'senpai' => [150, 360],
    'senpai-angry' => [150, 360],
    'spirit' => [-150, 100],
    'spooky' => [0, 200],
    'tankman' => [0, 240],
    'tankman-playable' => [0, 240],
    'tankman-player' => [0, 240]
  ];

  /**
   * Psych 0.7 的舞台文件只声明角色站位，风景放在硬编码的舞台类里，由**舞台 id** 选。
   *
   * `source-p073/states/PlayState.hx` 是一张 `switch (curStage)`：谱面里的 `stage`（也就是舞台
   * 文件名）是 `spooky` 就 `new Spooky()`，是 `tank` 就 `new Tank()`，其余一律什么都不建、只跑
   * `stages/<id>.lua`。所以模组只改几个站位、沿用原版风景时（`stages/spooky.json` 里只有坐标），
   * 不把内置舞台的 props 继承过来，玩家看到的就是一个只有角色悬在纯色前的空舞台。
   *
   * 认不出来就什么都不补 —— 那是自定义舞台，风景由 Lua 脚本自己 `makeLuaSprite` 建，
   * 补了反而是两套风景叠在一起。
   *
   * 只认内置舞台：`findPsychStageKey()` 返回非空说明某个模组自己提供了同名舞台，那个 id 会走
   * `readPsychStage` 重新进来 —— 那是递归，必须挡住。
   *
   * @param result 正在构建的舞台数据。
   * @param stageId 舞台文件名（不含 `.json`）。
   */
  static function inheritVanillaStage(result:StageData, stageId:Null<String>):Void
  {
    #if sys
    if (stageId == null || stageId.length == 0) return;

    var builtinId:Null<String> = PSYCH_VANILLA_STAGES.get(stageId.toLowerCase());
    if (builtinId == null) return;
    if (findPsychStageKey(builtinId) != null) return;

    var builtin:Null<StageData> = null;
    try
    {
      builtin = funkin.data.stage.StageRegistry.instance.parseEntryData(builtinId);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychModHandler] Could not read built-in stage "$builtinId" for Psych stage "$stageId": $e');
      return;
    }

    if (builtin == null || builtin.props == null) return;

    result.props = builtin.props;

    // `atlasSettings` 的动画图集按 `directory` 找贴图子目录，继承来的 props 得配继承来的目录，
    // 否则动画舞台（`mainStage` 之类）的图集会整个加载不到。
    if (builtin.directory != null && builtin.directory.length > 0) result.directory = builtin.directory;
    #end
  }

  /**
   * Psych 0.7 的内置舞台 id（`switch (curStage)` 的分支）到本引擎内置舞台 id 的对照表。
   *
   * 键是小写形式。Psych 的一张类覆盖了整周（`Philly` 同时管 week 3 和 week 4 的火车），
   * 这里取最接近的那一个。
   */
  static final PSYCH_VANILLA_STAGES:Map<String, String> = [
    'stage' => 'mainStage',
    'spooky' => 'spookyMansion',
    'philly' => 'phillyStreets',
    'limo' => 'limoRide',
    'mall' => 'mallXmas',
    'mallevel' => 'mallEvil',
    'school' => 'school',
    'schoolevel' => 'schoolEvil',
    'tank' => 'tankmanBattlefield'
  ];

  /**
   * 这个模组有没有 `stages/<name>.lua`。
   *
   * @param modFolder 模组目录名。
   * @param stageName 舞台文件名（不含扩展名）。
   */
  static function hasPsychStageScript(modFolder:String, stageName:String):Bool
  {
    #if sys
    var path:Null<String> = modFilePath(modFolder, '$STAGES_FOLDER/$stageName.lua');
    return path != null && sys.FileSystem.exists(path);
    #else
    return false;
    #end
  }

  /**
   * 没有舞台 JSON 时 Psych 用的默认舞台：站位取自 `StageData.dummy()`，风景由 Lua 脚本建。
   *
   * 数值必须和 Psych 一致（`source-p073/backend/StageData.hx`），否则同一张脚本舞台在本引擎里
   * 角色位置会整体偏移，脚本摆的背景与角色对不上。
   *
   * @param name 舞台 id。
   */
  static function makeDummyPsychStage(name:String):StageData
  {
    var result:StageData = new StageData();
    result.name = name;
    result.cameraZoom = 0.9;
    result.directory = 'shared';
    result.characters = {
      bf: makeStageCharacter([770, 100], CHARACTER_Z_INDEX_BF, false, psychCameraOffsets([-100, -100], null)),
      dad: makeStageCharacter([100, 100], CHARACTER_Z_INDEX_DAD, false, psychCameraOffsets([150, -100], null)),
      gf: makeStageCharacter([400, 130], CHARACTER_Z_INDEX_GF, false, psychCameraOffsets([0, 0], null))
    };
    // 和读取真实舞台文件时保持一致：Psych 把 GF 挂在一个 0.95 视差的组上。
    result.characters.gf.scroll = [0.95, 0.95];
    return result;
  }

  /**
   * The layer a Psych stage draws Girlfriend on.
   *
   * Psych keeps the characters out of the stage's own group, so they always draw over the scenery.
   * V-Slice keeps them inside the group and expresses the same thing with z-indexes, and every
   * stage the game ships places them on these three layers, so a Psych stage does the same.
   *
   * This is not cosmetic: mods layer their own sprites against the characters
   * (`setObjectOrder('bg', 1)`, `setObjectOrder('blackOverlay', getObjectOrder('gf') + 2)`), and
   * those numbers only end up *behind* the characters if the characters sit above them. With the
   * characters on layer 0 those sprites tied with them, and the sort handed the tie to whichever
   * order it felt like, which is how a mod's background ends up covering the whole cast.
   */
  static final CHARACTER_Z_INDEX_GF:Int = 100;

  /**
   * The layer a Psych stage draws Dad on.
   */
  static final CHARACTER_Z_INDEX_DAD:Int = 200;

  /**
   * The layer a Psych stage draws Boyfriend on.
   */
  static final CHARACTER_Z_INDEX_BF:Int = 300;

  /**
   * Add a stage's optional `camera_*` array to the offsets Psych keeps in the engine.
   *
   * @param base The offset `PlayState.moveCamera` applies before it looks at the stage.
   * @param extra The stage's own `camera_bf`/`camera_opponent`/`camera_girlfriend` array, if any.
   * @return The total offset, in V-Slice's `cameraOffsets` form.
   */
  static function psychCameraOffsets(base:Array<Float>, extra:Null<Array<Float>>):Array<Float>
  {
    if (extra == null || extra.length < 2) return base;
    return [base[0] + extra[0], base[1] + extra[1]];
  }

  /**
   * Build a character slot for a Psych stage.
   *
   * `position` stays in Psych's units - the corner of the sprite - because that is what the mod
   * author wrote and what its stage images line up with; V-Slice's own stage files name the feet
   * instead, which is why `Stage` has to read these slots differently (`isPsychStage`).
   */
  static function makeStageCharacter(position:Null<Array<Float>>, zIndex:Int, hidden:Bool, cameraOffsets:Null<Array<Float>>):StageDataCharacter
  {
    return {
      position: position ?? [0, 0],
      scale: 1,
      zIndex: zIndex,
      cameraOffsets: cameraOffsets ?? [0, 0],
      scroll: [1, 1],
      alpha: hidden ? 0 : 1,
      angle: 0
    };
  }

  /**
   * Keys of every `<folder>/*.json` a Psych mod ships, as `<mod folder>/<file base name>`.
   */
  static function listJsonKeys(folder:String):Array<String>
  {
    var cached:Null<Array<String>> = jsonKeyCache.get(folder);
    if (cached != null) return cached;

    var result:Array<String> = [];

    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return result;

    for (dirName in listInstalledModDirs())
    {
      // Psych 模组和 MicroMod 都用根目录下的 `characters/` `stages/`（同格式，见
      // `MICROMOD_GUIDE.md`）；V-Slice / AssetsMod 把这些放在 `data/` 下，不能算进来。
      if (!isPsychMod(dirName) && !ModRegistry.isMicroMod(dirName)) continue;
      // `content: false` 的 MicroMod 是纯脚本模组（只加 HUD / 特效），它的 `characters/`
      // `stages/` 不该出现在注册表里。
      if (ModRegistry.isMicroMod(dirName) && !funkin.modding.micromod.MicroModHandler.hasContent(dirName)) continue;

      var dir:Null<String> = modFilePath(dirName, folder);
      if (dir == null) continue;

      var names:Array<String> = listDirCached(dir);
      if (names.length == 0) continue;

      for (name in names)
      {
        if (!name.toLowerCase().endsWith('.json')) continue;
        result.push('$dirName/${Path.withoutExtension(name)}');
      }
    }
    #end

    result.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    jsonKeyCache.set(folder, result);
    return result;
  }

  /**
   * Read the optional directional sing animations supplied alongside a Psych character.
   *
   * Some mods ship an `id-(with sing animations).json` variant but select the base `id` in
   * their chart. When the base definition has no sing directions, use only the missing animation
   * entries from that variant; the base character's image, offsets, and other authored animations
   * remain authoritative.
   */
  static function readPsychCharacterAnimations(raw:Dynamic):Array<AnimationData>
  {
    var animations:Array<AnimationData> = [];
    var rawAnimations:Dynamic = Reflect.field(raw, 'animations');
    if (!Std.isOfType(rawAnimations, Array)) return animations;

    for (entry in (cast rawAnimations : Array<Dynamic>))
    {
      var name:Null<String> = readOptionalString(entry, 'anim');
      if (name == null || name.length == 0) continue;
      var animationName:String = name;

      // Psych's `name` is the frame prefix inside the spritesheet; V-Slice calls it `prefix`.
      var prefix:Null<String> = readOptionalString(entry, 'name');
      var animation:AnimationData = {
        name: animationName,
        prefix: (prefix != null && prefix.length > 0) ? prefix : animationName,
        offsets: readFloatArray(entry, 'offsets'),
        frameRate: readInt(entry, 'fps', 24),
        frameIndices: readIntArray(entry, 'indices'),
        looped: readBool(entry, 'loop', false)
      };
      animations.push(animation);
    }

    return animations;
  }

  static function hasDirectionalSingAnimations(animations:Array<AnimationData>):Bool
  {
    for (animation in animations)
    {
      if (isDirectionalSingAnimation(animation.name)) return true;
    }

    return false;
  }

  static function isDirectionalSingAnimation(name:String):Bool
  {
    if (name == null) return false;
    var normalized:String = name.toLowerCase();
    return normalized == 'singleft' || normalized == 'singdown' || normalized == 'singup' || normalized == 'singright';
  }

  /**
   * Split a `<mod folder>/<name>` key. The mod folder may contain slashes or dashes, so the
   * split happens on the last slash.
   */
  static function splitKey(key:String):Null<Array<String>>
  {
    if (key == null) return null;

    var index:Int = key.lastIndexOf('/');
    if (index <= 0 || index >= key.length - 1) return null;

    return [key.substring(0, index), key.substring(index + 1)];
  }

  static function readOptionalString(raw:Dynamic, field:String):Null<String>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return null;
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return null;
    return Std.string(value);
  }

  static function readFloat(raw:Dynamic, field:String, fallback:Float):Float
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return (parsed == null || Math.isNaN(parsed)) ? fallback : parsed;
  }

  static function readInt(raw:Dynamic, field:String, fallback:Int):Int
  {
    return Std.int(readFloat(raw, field, fallback));
  }

  static function readBool(raw:Dynamic, field:String, fallback:Bool):Bool
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;
    return Reflect.field(raw, field) == true;
  }

  static function readFloatArray(raw:Dynamic, field:String):Null<Array<Float>>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return null;
    var value:Dynamic = Reflect.field(raw, field);
    if (!Std.isOfType(value, Array)) return null;

    var result:Array<Float> = [];
    for (entry in (cast value : Array<Dynamic>))
    {
      var parsed:Null<Float> = Std.parseFloat(Std.string(entry));
      result.push((parsed == null || Math.isNaN(parsed)) ? 0.0 : parsed);
    }
    return result;
  }

  static function readIntArray(raw:Dynamic, field:String):Array<Int>
  {
    var floats:Null<Array<Float>> = readFloatArray(raw, field);
    if (floats == null) return [];
    return [for (value in floats) Std.int(value)];
  }

  /**
   * Read a JSON array of strings, for example a week's `weekCharacters`.
   *
   * Blank entries are preserved rather than dropped: the array is positional
   * (`[opponent, boyfriend, girlfriend]`), and mods routinely leave some slots as `""`.
   *
   * @param raw The parsed JSON object.
   * @param field The field to read.
   * @return The entries as strings, or an empty array when the field is absent.
   */
  static function readStringArray(raw:Dynamic, field:String):Array<String>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return [];
    var value:Dynamic = Reflect.field(raw, field);
    if (!Std.isOfType(value, Array)) return [];

    var result:Array<String> = [];
    for (entry in (cast value : Array<Dynamic>))
    {
      if (entry == null) continue;
      result.push(Std.string(entry));
    }
    return result;
  }

  /* ===================== internals ===================== */
  /**
   * Absolute path of a file inside a mod folder, or `null` when the mods root is unavailable.
   */
  static function modFilePath(dirName:String, relative:String):Null<String>
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return null;
    return Path.join([root, dirName, relative]);
    #else
    return null;
    #end
  }

  static function resolveModFileCase(dirName:String, relative:String):Null<String>
  {
    #if sys
    var root:Null<String> = modsRoot();
    if (root == null) return null;

    var current:String = Path.join([root, dirName]);
    for (segment in StringTools.replace(relative, '\\', '/').split('/'))
    {
      if (segment.length == 0 || segment == '.') continue;
      if (segment == '..') return null;

      // A failed `readDirectory` (missing folder, permission error) yields an empty listing, which
      // `match` then rejects - so this replaces the two `FileSystem` guard calls as well.
      var names:Array<String> = listDirCached(current);
      if (names.length == 0) return null;

      var lowered:String = segment.toLowerCase();
      var match:Null<String> = null;
      for (name in names)
      {
        if (name.toLowerCase() != lowered) continue;
        match = name;
        break;
      }

      if (match == null) return null;
      current = Path.join([current, match]);
    }

    return sys.FileSystem.exists(current) && !sys.FileSystem.isDirectory(current) ? current : null;
    #else
    return null;
    #end
  }

  /**
   * `readDirectory` with a per-session cache. See {@link dirListingCache}.
   *
   * Returns an empty array for a missing or unreadable folder, which is what every caller wants:
   * `readDirectory` itself throws there.
   */
  static function listDirCached(dir:String):Array<String>
  {
    #if sys
    if (dir == null || dir.length == 0) return [];

    var cached:Null<Array<String>> = dirListingCache.get(dir);
    if (cached != null) return cached;

    var names:Array<String> = [];
    try
    {
      names = sys.FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic)
    {
      names = [];
    }

    dirListingCache.set(dir, names);
    return names;
    #else
    return [];
    #end
  }

  /**
   * Absolute path of the folder which holds every installed mod.
   */
  public static function modsRoot():Null<String>
  {
    return ModRegistry.modsRoot();
  }

  /**
   * Directory names of every installed mod, whatever its format.
   *
   * Still reads *all* mods on purpose: `findSongAudioPath()` looks for a song's audio in every
   * installed mod (a V-Slice mod ships `songs/<id>/`, a Psych mod the same), so it must not be
   * limited to Psych folders. Everything else uses `ModRegistry.psychDirs()`.
   */
  static function listInstalledModDirs():Array<String>
  {
    return ModRegistry.installedDirs();
  }

  static function findChartInFolder(folder:String, folderName:String, difficulty:String):Null<String>
  {
    var files:Array<String> = listDirCached(folder);
    if (files.length == 0) return null;

    // Psych 的 `data/<song>/` 目录里除了谱面还会放 `-metadata.json`、`-events.json`、
    // `credits.json` 这些辅助文件。老实现把它们和谱面一视同仁，最后的「兜底取第一个 JSON」
    // 很容易挑到 metadata，于是 `readChart()` 解出一份没有 notes 的假谱面 —— 表现成
    // 「歌在菜单里，但一进就报 Couldn't retrieve chart data / 空谱面」。
    var jsonFiles:Array<String> = files.filter(function(f:String):Bool
    {
      return f.toLowerCase().endsWith('.json') && !isNonChartJson(f);
    });
    jsonFiles.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    // Prefer "<folder>-<difficulty>.json", then any file mentioning the difficulty, then a file
    // named after the folder itself, and only then any JSON at all. The folder may still hold the
    // song's punctuation (`Show Time!/` with `Show Time!-hard.json`), so the slug is accepted too.
    var wantedNames:Array<String> = ['$folderName-$difficulty.json', '${slugify(folderName)}-$difficulty.json'];
    for (wanted in wantedNames)
    {
      for (f in jsonFiles)
      {
        if (f.toLowerCase() == wanted) return Path.join([folder, f]);
      }
    }
    for (f in jsonFiles)
    {
      if (f.toLowerCase().endsWith('-$difficulty.json')) return Path.join([folder, f]);
    }

    // Psych 的默认难度（Normal）谱面**没有难度后缀**：`Difficulty.getFilePath()` 对 Normal 返回
    // 空后缀（`source-p073/backend/Difficulty.hx`），`ChartingState.saveLevel()` 也只写
    // `Paths.formatToSongPath(song) + '.json'`。所以 `data/<song>/<song>.json` 就是 Normal。
    //
    // 这一条必须排在下面「目录里没有这个难度」的拦截**之前**：`data/test2/` 里只有
    // `test2.json` + `test2-hard.json` 时，请求 `normal` 会先看到 `-hard` 的文件，被判定成
    // 「这个目录没有 normal 难度」而返回 null —— 于是整首歌的默认谱面永远找不到。
    if (difficulty == null || difficulty.length == 0 || difficulty.toLowerCase() == 'normal')
    {
      for (name in [folderName, slugify(folderName)])
      {
        for (f in jsonFiles)
        {
          if (Path.withoutExtension(f).toLowerCase() == name) return Path.join([folder, f]);
        }
      }
    }

    // MicroMod 的 `songs/<id>/` 经常把谱面直接命名成难度（`hard.json`、`easy.json`），
    // 既没有歌名前缀也没有 `charts/` 子目录。放在「任意 JSON 兜底」之前，否则多难度的歌
    // 会被随便挑一份谱面（玩家看到的是「切了难度没变」）。
    for (f in jsonFiles)
    {
      if (Path.withoutExtension(f).toLowerCase() == difficulty.toLowerCase()) return Path.join([folder, f]);
    }

    // ★ 到这里说明**没有这个难度**的谱面。如果目录里存在别的难度的文件，就返回 `null`，
    // 而不是把别的难度当成本次请求的难度交出去。
    //
    // 下面的兜底（`base.startsWith(folderName + '-')` / 「任意 JSON」）本来是为了照顾
    // 「整首歌只有一份谱面、文件名不做难度区分」的模组。但它们在多难度目录里也会命中 ——
    // 例如 `data/yjxzsjs/` 只有 `yjxzsjs-easy.json` 和 `yjxzsjs-hard.json`，请求 `normal`
    // 时会一路兜底到 `yjxzsjs-easy.json`，于是谱面被登记成 `normal`。
    // 后果就是「切难度谱面没变」和「铺面内容对不上」。
    final knownDifficulties:Array<String> = ['easy', 'normal', 'hard', 'erect', 'nightmare'];
    for (f in jsonFiles)
    {
      final base:String = Path.withoutExtension(f).toLowerCase();
      for (known in knownDifficulties)
      {
        if (base == known || StringTools.endsWith(base, '-$known') || StringTools.endsWith(base, '_$known')) return null;
      }
    }
    for (name in [folderName, slugify(folderName)])
    {
      for (f in jsonFiles)
      {
        if (Path.withoutExtension(f).toLowerCase() == name) return Path.join([folder, f]);
      }
    }
    // 谱面名和目录名不严格相等但同源（`first-song-v2.json`、`REDROOM_old.json`）：优先它。
    for (name in [folderName, slugify(folderName)])
    {
      for (f in jsonFiles)
      {
        final base:String = Path.withoutExtension(f).toLowerCase();
        if (base.startsWith(name + '-') || base.startsWith(name + '_')) return Path.join([folder, f]);
      }
    }
    if (jsonFiles.length > 0) return Path.join([folder, jsonFiles[0]]);

    return null;
  }

  /**
   * `data/<song>/` 里那些**不是**谱面的 JSON。
   *
   * Psych 会把 `-metadata.json`（曲师/谱师信息）、`-events.json`、`credits.json`
   * 放在同一层。它们没有 `notes`，被当成谱面读进来只会得到一份空曲子。
   */
  static function isNonChartJson(fileName:String):Bool
  {
    final lower:String = fileName.toLowerCase();
    if (lower.indexOf('metadata') >= 0) return true;
    if (lower.indexOf('events') >= 0) return true;
    if (lower.indexOf('credits') >= 0) return true;
    if (lower.indexOf('readme') >= 0) return true;
    return false;
  }

  /**
   * Psych names song folders after the song, sometimes with a difficulty suffix glued on
   * (for example `eight-feet-tall` from the folder and `REDROOM-hard.json` for the chart).
   */
  static function stripDifficultySuffix(name:String):String
  {
    for (suffix in ['-easy', '-normal', '-hard', '-erect', '-nightmare'])
    {
      if (name.endsWith(suffix)) return name.substr(0, name.length - suffix.length);
    }
    return name;
  }

  /**
   * Read a `songs[]` entry, which Psych stores as `[displayName, iconName, [r, g, b]]`.
   */
  static function readWeekSong(entry:Dynamic):Null<PsychWeekSong>
  {
    if (!Std.isOfType(entry, Array)) return null;

    var parts:Array<Dynamic> = cast entry;
    if (parts.length < 1) return null;

    var name:String = Std.string(parts[0]);
    if (name == null || name.length == 0) return null;

    var icon:String = parts.length > 1 ? Std.string(parts[1]) : name.toLowerCase().replace(' ', '-');

    var color:Int = 0xFF665AFF;
    if (parts.length > 2 && Std.isOfType(parts[2], Array))
    {
      color = readColor(parts[2]);
    }

    return {
      name: name,
      icon: icon,
      color: color
    };
  }

  static function readString(raw:Dynamic, field:String, fallback:String):String
  {
    if (!Reflect.hasField(raw, field)) return fallback;
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    var text:String = Std.string(value);
    return (text == null || text.length == 0) ? fallback : text;
  }

  /**
   * Read an `[r, g, b]` colour.
   *
   * Accepts either the array itself (a week's `songs[]` entry stores its colour inline as
   * `[name, icon, [r, g, b]]`) or an object carrying it in `freeplayColor` / `color` (which is how
   * a whole week file stores it).
   */
  static function readColor(raw:Dynamic):Int
  {
    // The array form: the caller already handed us `[r, g, b]`.
    if (Std.isOfType(raw, Array)) return colorFromParts(cast raw);

    for (field in ['freeplayColor', 'color'])
    {
      if (!Reflect.hasField(raw, field)) continue;
      var value:Dynamic = Reflect.field(raw, field);
      if (Std.isOfType(value, Array)) return colorFromParts(cast value);
    }

    return 0xFF665AFF;
  }

  /**
   * Pack `[r, g, b]` into an `0xAARRGGBB` colour, falling back when the array is too short.
   */
  static function colorFromParts(parts:Array<Dynamic>):Int
  {
    if (parts.length < 3) return -1;

    var r:Float = Std.parseFloat(Std.string(parts[0]));
    var g:Float = Std.parseFloat(Std.string(parts[1]));
    var b:Float = Std.parseFloat(Std.string(parts[2]));

    if (Math.isNaN(r) || Math.isNaN(g) || Math.isNaN(b)) return -1;

    // 三个分量都 ≤ 1 且至少有一个不是整数 ⇒ 按 0~1 的浮点写法放大回 0-255。
    // 全是 1 的时候不放大：`[1, 1, 1]` 在 Psych 里就是「白色」。
    if (r <= 1.0 && g <= 1.0 && b <= 1.0 && (r < 1.0 || g < 1.0 || b < 1.0))
    {
      r *= 255;
      g *= 255;
      b *= 255;
    }

    final ri:Int = clampByte(Std.int(Math.round(r)));
    final gi:Int = clampByte(Std.int(Math.round(g)));
    final bi:Int = clampByte(Std.int(Math.round(b)));

    return 0xFF000000 | (ri << 16) | (gi << 8) | bi;
  }

  static inline function clampByte(value:Int):Int
  {
    if (value < 0) return 0;
    if (value > 255) return 255;
    return value;
  }
}

/**
 * The contents of a Psych mod's `pack.json`.
 *
 * @see source-p/backend/Mods.hx for the fields Psych itself reads.
 */
typedef PsychPack =
{
  /**
   * The mod's folder name inside `mods/`.
   */
  var folder:String;

  /**
   * Display name.
   */
  var name:String;

  var description:String;

  var author:String;

  var version:String;

  /**
   * Whether the mod's `scripts/` folder runs everywhere rather than per-song.
   */
  var runsGlobally:Bool;

  /**
   * Whether toggling the mod requires a restart.
   */
  var restart:Bool;

  /**
   * The mod's theme colour, as `0xAARRGGBB`.
   */
  var color:Int;
}

/**
 * One week declared by a Psych mod.
 */
typedef PsychWeek =
{
  /**
   * The mod folder this week came from.
   */
  var modFolder:String;

  /**
   * A unique id, of the form `<mod folder>:<week file>`.
   */
  var id:String;

  /**
   * The week JSON's file name.
   */
  var fileName:String;

  /**
   * The week JSON's file name without its extension or any capitalisation.
   *
   * Psych names a week's story-menu artwork after this, so it is needed to find the background.
   */
  var baseName:String;

  /**
   * The week's name, as shown in the menus.
   */
  var weekName:String;

  /**
   * The name shown in story mode. Empty for freeplay-only weeks.
   */
  var storyName:String;

  /**
   * Comma separated difficulty list, for example `hard`.
   */
  var difficulties:String;

  /**
   * Background asset for the story menu.
   */
  var weekBackground:String;

  /**
   * The week which must be completed first.
   */
  var weekBefore:String;

  /**
   * The three characters shown on the week's story-mode card, in Psych's order:
   * `[opponent, boyfriend, girlfriend]`.
   *
   * Psych reads this in `StoryMenuState` to dress the menu, and mods frequently leave the slots
   * empty (V-Slice's own story menu is character-less), so blank entries are expected and skipped.
   */
  var weekCharacters:Array<String>;

  /**
   * Whether to keep this week out of freeplay.
   */
  var hideFreeplay:Bool;

  /**
   * Whether to keep this week out of story mode.
   */
  var hideStoryMode:Bool;

  /**
   * Whether the week is available from the start.
   */
  var startUnlocked:Bool;

  /**
   * The songs in this week.
   */
  var songs:Array<PsychWeekSong>;

  /**
   * Theme colour, as `0xAARRGGBB`.
   */
  var color:Int;
}

/**
 * One song declared by a Psych mod.
 */
typedef PsychSong =
{
  /**
   * The id V-Slice addresses this song with (a slug of its display name).
   */
  var id:String;

  /**
   * The song's display name, as written in the week file.
   */
  var name:String;

  /**
   * The mod folder the song came from.
   */
  var modFolder:String;

  /**
   * The primary difficulty: the first declared one whose chart was found.
   */
  var difficulty:String;

  /**
   * Absolute path of the primary difficulty's chart, or `null` when none could be located.
   */
  var chartPath:Null<String>;

  /**
   * Every difficulty the mod ships a chart for, in the order the week declares them.
   */
  var charts:Array<PsychSongChart>;

  /**
   * The song's colour in the menus, as `0xAARRGGBB`.
   */
  var color:Int;

  /**
   * The name of the freeplay icon.
   */
  var icon:String;

  /**
   * 铺面编辑器打开这首歌时读到的难度（`PsychChartIO.importSong` 写入）。
   *
   * 保存时用它区分「用户删除了难度」和「某个难度文件临时读不出来」，
   * 只有前者才会把文件改成 `.removed`。
   */
  @:optional
  var editorDifficulties:Null<Array<String>>;
}

/**
 * One variation's freshly migrated charts, before they are turned into a `Song`.
 *
 * @see PsychModHandler.buildVariationCharts
 */
typedef VariationBuild =
{
  /** The variation's merged chart data. */
  var chartData:SongChartData;

  /** The legacy chart the metadata is taken from (the variation's first readable chart). */
  var primaryLegacy:Null<FNFLegacyData>;

  /** The difficulty of that primary chart. */
  var primaryDifficulty:String;

  /** Absolute path of that primary chart (the stage is read from it). */
  var primaryChartPath:String;

  /** The difficulties that really produced notes, in declaration order. */
  var exposed:Array<String>;
}

/**
 * One playable difficulty of a Psych song.
 */
typedef PsychSongChart =
{
  /**
   * The difficulty name as the week declares it (for example `hard`).
   */
  var name:String;

  /**
   * Absolute path of this difficulty's chart JSON.
   */
  var path:String;

  /**
   * The variation this chart belongs to, or `null` for the song's default charts.
   *
   * Psych has no notion of variations, but Codename does: its `charts/<variant>/` folders are the
   * same song played by a different cast (a `pico` mix), with its own audio suffix. Mapping that
   * folder onto a variation is what lets the player pick Pico and actually get the Pico chart.
   */
  @:optional var variant:Null<String>;
}

/**
 * One song entry inside a Psych week file.
 */
typedef PsychWeekSong =
{
  /**
   * The song's display name, which is also how its chart folder is named.
   */
  var name:String;

  /**
   * The name of the freeplay icon.
   */
  var icon:String;

  /**
   * The song's colour in the menus, as `0xAARRGGBB`.
   */
  var color:Int;
}
