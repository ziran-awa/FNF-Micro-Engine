package funkin.data.song.importer;

import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.importer.FNFLegacyData.PsychChartEvent;
import funkin.modding.ModRegistry;
import funkin.modding.PsychJson;
import funkin.modding.PsychModHandler;
import funkin.modding.PsychModHandler.PsychSong;
import funkin.modding.PsychModHandler.PsychSongChart;
import funkin.modding.psych.PsychMods;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import funkin.util.Constants;
import haxe.Json;
import haxe.format.JsonPrinter;
import haxe.io.Path;

/**
 * Psych Engine 谱面的读写层，给铺面编辑器（`ChartEditorState`）用。
 *
 * 编辑器内部只认 V-Slice 的 `SongChartData`，而 Psych 模组里一首歌是
 * **每个难度一个文件**（`data/<song>/easy.json`、`hard.json`…），所以在两头各做一次翻译：
 *
 * - {@link importSong}：把一首歌全部难度的文件读成一份 `SongChartData`（notes 按难度分开）；
 * - {@link exportChart}：把编辑器里的 notes 写回**原来那几个文件**。
 *
 * 导出刻意**不重新生成整个 JSON**：先读出原文件，只替换每个 section 的 `sectionNotes`
 * （以及需要时的难度分支），`bpm`、`speed`、`player1/2`、`events`、`customValues`
 * 这些编辑器不关心的字段原样保留 —— 重写整个文件会把模组自定义字段吃干净。
 */
class PsychChartIO
{
  /**
   * 编辑器认的难度 key。Psych 的文件名/周目声明会带 `-erect`、`pico` 之类的后缀，
   * 统一映射到这几个（其余难度编辑器没有对应的编辑通道，导入时跳过）。
   */
  static final DIFFICULTY_ALIASES:Map<String, String> = [
    'easy' => 'easy',
    'normal' => 'normal',
    'hard' => 'hard',
    'erect' => 'erect',
    'nightmare' => 'nightmare'
  ];

  /**
   * 所有已安装 Psych 模组里能读到的歌，按名字排序。
   *
   * 数据来自 `PsychModHandler.psychSongs`（启动扫描时已经建好的索引），这里不读盘。
   */
  public static function listSongs():Array<PsychSong>
  {
    var result:Array<PsychSong> = [];

    for (song in PsychModHandler.psychSongs)
    {
      // 只有真的找到过谱面文件的才列出来，否则点进去只会得到一个空编辑器。
      if (canImport(song)) result.push(song);
    }

    result.sort((a, b) ->
    {
      final nameA:String = a.name.toLowerCase();
      final nameB:String = b.name.toLowerCase();
      if (nameA != nameB) return nameA < nameB ? -1 : 1;
      if (a.modFolder == b.modFolder) return 0;
      return a.modFolder < b.modFolder ? -1 : 1;
    });

    return result;
  }

  /**
   * 这首歌有没有**能被编辑器打开**的谱面。
   *
   * 判据三条同时成立：谱面文件存在、难度是编辑器认识的那几个、能解析出 notes。
   * 前两条在这里判，第三条留到 {@link importSong} —— 解析要读盘，没必要为了列表付这个代价。
   */
  public static function canImport(song:Null<PsychSong>):Bool
  {
    if (song == null || song.charts == null || song.charts.length == 0) return false;

    // Codename 的谱面是另一套 schema（`{"notes": {...}}` 那种），`parseLegacyDataRaw` 读不了；
    // 它们的歌已经由 `PsychModHandler.readChart()` 归一化并注册进 `SongRegistry`，
    // 走 `loadSongAsTemplate()` 反而是对的。这里排除掉，免得点进去只得到一个错误弹窗。
    if (ModRegistry.isCodename(song.modFolder)) return false;

    for (chart in song.charts)
    {
      if (chart == null || chart.path == null || chart.path.length == 0) continue;
      if (!FileUtil.fileExists(chart.path)) continue;
      if (normalizeDifficulty(chart.name) == null) continue;
      return true;
    }

    return false;
  }

  /**
   * 把一首 Psych 歌的全部难度读进编辑器。
   *
   * @return 读不到任何难度时返回 `null`（调用方负责弹错误）。
   */
  public static function importSong(song:PsychSong):Null<PsychImportResult>
  {
    if (song == null) return null;

    var chartData:SongChartData = null;
    var metadata:SongMetadata = null;

    // 歌目录里的 `events.json` 是 Psych 的**权威事件文件**，和播放时读取的是同一份
    // （`PsychModHandler.readExternalEvents`）。不读它，编辑器里就看不到 modchart 的事件，
    // 保存时还会把原来那些事件覆盖成空。
    var externalRead:Bool = false;
    var externalEvents:Null<Array<PsychChartEvent>> = null;

    for (chart in song.charts)
    {
      if (chart == null || chart.path == null || !FileUtil.fileExists(chart.path)) continue;

      final difficulty:Null<String> = normalizeDifficulty(chart.name);
      if (difficulty == null) continue;

      // 必须走 `PsychModHandler.readChart()`，不能自己 `parseLegacyDataRaw(读文件)`。
      //
      // 谱面有两种外壳：`{"song": {…}}`（Psych 0.6+）和「字段摊在顶层、`song` 只是歌名」
      // （0.2.x / 部分工具的导出，例如 `yjxzsjs-easy.json` 就是这种）。`FNFLegacyData` 只认
      // 前一种，后一种一进去就类型不匹配 ⇒ `parseLegacyDataRaw` 返回 null ⇒ 这个难度被
      // `continue` 跳过。表现正是「有些 Psych 事件/难度在编辑器里读不到」：
      // 只有摊平格式的那几个难度整份不见，连带它们自己带的 events 也不会进时间轴。
      // `readChart()` 里补的正是归一化（还有 BOM、Codename 格式转换、大小写）。
      final data:Null<FNFLegacyData> = PsychModHandler.readChart(chart.path, chart.variant);
      if (data == null)
      {
        trace(' WARNING '.warning() + '[PsychChartIO] 读不出谱面（${chart.name}）：${chart.path}');
        continue;
      }

      if (!externalRead)
      {
        externalRead = true;
        externalEvents = PsychModHandler.readExternalEvents(chart.path);
      }

      final one:SongChartData = FNFLegacyImporter.migrateChartData(data, difficulty, externalEvents);

      // 诊断：一个难度读出来到底有多少音符 / 事件。
      //
      // 「编辑器打开后是空铺面」在没有这条之前只能靠猜是解析失败、难度没对上、还是真的空文件。
      // 只在导入时打一次，不影响运行时性能。
      {
        final perDifficulty:Array<String> = [];
        for (key => notes in one.notes)
          perDifficulty.push('$key=${notes.length}');
        trace('[PsychChartIO] ${chart.name}（${chart.path}）→ 音符[${perDifficulty.join(', ')}]，事件 ${one.events.length} 条');
      }

      if (chartData == null)
      {
        chartData = one;
        metadata = FNFLegacyImporter.migrateMetadata(data);
      }
      else
      {
        // 每个文件只带自己那个难度，所以按 key 合并即可。
        for (key => notes in one.notes) chartData.notes.set(key, notes);
        for (key => speed in one.scrollSpeed) chartData.scrollSpeed.set(key, speed);
        // 事件在每个文件里都可能有一份，只保留第一份非空的，避免重复触发。
        if (chartData.events.length == 0 && one.events.length > 0) chartData.events = one.events;
      }
    }

    if (chartData == null || metadata == null) return null;

    // 记下「打开时有哪些难度」：保存时用它判断用户是真的删除了难度，
    // 而不是某个难度文件临时读不出来。
    song.editorDifficulties = [for (key in chartData.notes.keys()) key];

    // 编辑器按 `playData.difficulties` 决定显示哪些难度按钮，这里让它和实际读到的对齐。
    // 顺序按 `Constants.DEFAULT_DIFFICULTY_LIST_FULL`（easy→normal→hard→erect→nightmare），
    // 免得 `Map.keys()` 的顺序让难度下拉变成倒序。
    final order:Array<String> = Constants.DEFAULT_DIFFICULTY_LIST_FULL;
    final loaded:Array<String> = [for (key in chartData.notes.keys()) key];
    loaded.sort((a, b) ->
    {
      final ia:Int = order.indexOf(a);
      final ib:Int = order.indexOf(b);
      if (ia == ib) return 0;
      if (ia < 0) return 1;
      if (ib < 0) return -1;
      return ia - ib;
    });

    metadata.playData.difficulties = loaded;
    for (key in loaded)
    {
      if (!metadata.playData.ratings.exists(key)) metadata.playData.ratings.set(key, 0);
    }

    // ---- 编辑器要单独编辑、但 V-Slice 数据模型没有的 Psych 字段 ----
    //
    // 从**主难度**那个文件里读（这些字段是歌曲级的，各难度文件应当一致；
    // 第一个文件就是 `song.charts[0]`，也就是周目声明的首个有谱面的难度）。
    final extraFields:Map<String, String> = new Map<String, String>();

    for (chart in song.charts)
    {
      if (chart == null || chart.path == null || !FileUtil.fileExists(chart.path)) continue;
      readExtraPsychFields(chart.path, extraFields);
      break;
    }

    return {metadata: metadata, chartData: chartData, extraFields: extraFields};
  }

  /**
   * 读谱面里的 `arrowSkin` / `gameOver*` / `splashSkin` 等字段。
   *
   * 直接读原始 JSON（不走 `FNFLegacyData`，那边只有 `arrowSkin` 一个字段）。
   * 只用 `resolveChartSection()` 认两种外壳，不完整反序列化 —— 这几个字段是纯字符串，
   * 没必要为它们跑一遍 json2object。
   */
  static function readExtraPsychFields(path:String, out:Map<String, String>):Void
  {
    final raw:Dynamic = try
    {
      PsychJson.parse(FileUtil.readStringFromPath(path));
    }
    catch (e:Dynamic)
    {
      null;
    }

    if (raw == null) return;

    final section:Dynamic = resolveChartSection(raw);
    if (section == null) return;

    for (field in EXTRA_EDITABLE_FIELDS)
    {
      final value:Dynamic = Reflect.field(section, field);
      if (value == null) continue;

      final text:String = Std.string(value);
      if (text.length == 0) continue;

      out.set(field, text);
    }
  }

  /**
   * 编辑器里可以编辑的 Psych 歌曲级字段（顺序＝面板里的显示顺序）。
   *
   * 和 `PsychEventCatalog` / `PsychNoteTypeCatalog` 一样：这里只列**名字**，
   * 中文标签和分组在 UI 层给（数据层不该依赖界面文案）。
   */
  public static final EXTRA_EDITABLE_FIELDS:Array<String> = [
    'arrowSkin',
    'splashSkin',
    'gameOverChar',
    'gameOverSound',
    'gameOverLoop',
    'gameOverEnd'
  ];

  /**
   * 新建一首 Psych 歌曲。
   *
   * 会在 `mods/<mod>/data/<slug>/` 下写：
   * - `<slug>-<难度>.json`（每个难度一份空谱面，带一个空 section）；
   * - `events.json`（空事件列表，Doc 里的共享事件文件）。
   *
   * 周目文件是可选的：Psych 的 Freeplay 只列周目里声明过的歌，所以新建完整可玩的歌
   * 通常还要把它加进某个周目。这里提供 `createWeek`，在 `data/weeks/<slug>.json`
   * 不存在时写一份最小周目，之后作者可以在周目编辑器里继续改。
   */
  public static function createSong(modFolder:String, displayName:String, difficulties:Array<String>, createWeek:Bool = true, ?folderOverride:String):PsychSongCreateResult
  {
    if (modFolder == null || modFolder.length == 0) return {song: null, folder: '', error: '没有选择模组。'};

    var name:String = displayName == null ? '' : StringTools.trim(displayName);
    if (name.length == 0) return {song: null, folder: '', error: '歌曲名不能为空。'};

    var folder:String = slugify(folderOverride != null && StringTools.trim(folderOverride).length > 0 ? folderOverride : name);
    if (folder.length == 0) return {song: null, folder: '', error: '歌曲名里没有可用的字母或数字。'};

    var modDir:Null<String> = PsychMods.mods(modFolder);
    if (modDir == null) return {song: null, folder: folder, error: '找不到模组目录：$modFolder'};

    var diffs:Array<String> = [];
    for (diff in difficulties)
    {
      var key:Null<String> = normalizeDifficulty(diff);
      if (key == null) continue;
      if (!diffs.contains(key)) diffs.push(key);
    }
    if (diffs.length == 0) diffs = ['normal'];

    var songDir:String = Path.join([modDir, 'data', folder]);
    FileUtil.createDirIfNotExists(songDir);

    var charts:Array<PsychSongChart> = [];

    // 先检查所有目标文件，避免写到一半才发现某个难度已存在。
    for (diff in diffs)
    {
      var chartPath:String = Path.join([songDir, '$folder-$diff.json']);
      if (FileUtil.fileExists(chartPath))
      {
        return {song: null, folder: folder, error: '谱面已存在：$chartPath'};
      }
    }

    try
    {
      for (diff in diffs)
      {
        var chartPath:String = Path.join([songDir, '$folder-$diff.json']);
        writeNewChartFile(chartPath, name);
        charts.push({name: diff, path: chartPath});
      }

      var eventsPath:String = Path.join([songDir, 'events.json']);
      if (!FileUtil.fileExists(eventsPath))
      {
        var eventsRoot:Dynamic = {song: name, events: []};
        FileUtil.writeStringToPath(eventsPath, PsychChartJsonPrinter.print(eventsRoot, ['events']), Force);
      }

      if (createWeek) writeNewWeek(modDir, folder, name, diffs);
    }
    catch (e:Dynamic)
    {
      return {song: null, folder: folder, error: '创建歌曲失败：$e'};
    }

    PsychModHandler.clearCaches();

    var song:PsychSong = {
      id: folder,
      name: name,
      modFolder: modFolder,
      difficulty: diffs[0],
      chartPath: charts[0].path,
      charts: charts,
      color: 0xFFFFFFFF,
      icon: 'icon-$folder'
    };
    return {song: song, folder: folder, error: null};
  }

  static function writeNewChartFile(path:String, songName:String):Void
  {
    var raw:Dynamic = {
      song: {
        song: songName,
        bpm: 100,
        speed: 1,
        player1: 'bf',
        player2: 'dad',
        gfVersion: 'gf',
        stage: 'stage',
        needsVoices: true,
        arrowSkin: '',
        splashSkin: 'noteSplashes',
        format: 'psych_v1',
        notes: [
          {
            sectionNotes: [],
            lengthInSteps: 16,
            typeOfSection: 0,
            mustHitSection: true,
            bpm: 100,
            changeBPM: false,
            altAnim: false
          }
        ],
        events: []
      }
    };

    FileUtil.writeStringToPath(path, PsychChartJsonPrinter.print(raw, ['sectionNotes', 'events']), Force);
  }

  static function writeNewWeek(modDir:String, folder:String, displayName:String, difficulties:Array<String>):Void
  {
    var weekPath:String = Path.join([modDir, 'data', 'weeks', '$folder.json']);
    if (FileUtil.fileExists(weekPath)) return;

    FileUtil.createDirIfNotExists(Path.directory(weekPath));

    var week:Dynamic = {
      songs: ([[displayName, 'icon-$folder', [255, 255, 255]]] : Array<Dynamic>),
      title: displayName,
      weekBackground: '',
      weekBefore: '',
      storyName: displayName,
      difficulties: difficulties.join(','),
      startUnlocked: true,
      hiddenUntilUnlocked: false,
      hideStoryMode: false,
      hideFreeplay: false
    };

    FileUtil.writeStringToPath(weekPath, JsonPrinter.print(week, '\t'), Force);
  }

  /**
   * 把歌名压成 Psych 的谱面目录名（和 `PsychModHandler` 的 id 规则一致）。
   */
  public static function slugify(value:String):String
  {
    if (value == null) return '';

    var buffer:StringBuf = new StringBuf();
    var lastDash:Bool = false;

    for (i in 0...value.length)
    {
      var c:Int = value.charCodeAt(i);
      var isLower:Bool = c >= 97 && c <= 122;
      var isUpper:Bool = c >= 65 && c <= 90;
      var isDigit:Bool = c >= 48 && c <= 57;

      if (isLower || isUpper || isDigit)
      {
        buffer.addChar(isUpper ? c + 32 : c);
        lastDash = false;
      }
      else if (!lastDash && buffer.length > 0)
      {
        buffer.add('-');
        lastDash = true;
      }
    }

    var result:String = buffer.toString();
    while (result.endsWith('-')) result = result.substr(0, result.length - 1);
    return result;
  }

  /**
   * 把编辑器里的谱面写回 Psych 的原始文件（每个难度一个）。
   *
   * @param extraFields 编辑器里改过的 `arrowSkin` / `gameOver*` 等歌曲级字段（可空）。
   *                    只写**值变了**的那些，值没变就不碰原文件里的同名字段。
   * @return 出错信息；`null` 表示全部写成功。
   */
  public static function exportChart(song:PsychSong, chartData:SongChartData, ?extraFields:Map<String, String>, ?metadata:SongMetadata):Null<String>
  {
    if (song == null || chartData == null) return '没有可写入的谱面。';

    var written:Int = 0;
    var failed:Array<String> = [];

    // 难度管理：编辑器里新增的难度立刻生成文件，删除的难度改名成 `.removed`
    // （保留内容，Psych 就不会再把它当成可玩的难度）。
    final chartsBefore:Int = song.charts.length;
    final addedProblem:Null<String> = addNewDifficulties(song, chartData, extraFields, metadata);
    if (addedProblem != null) failed.push(addedProblem);
    removeDeletedDifficulties(song, chartData);
    final addedCharts:Int = song.charts.length - chartsBefore;

    for (chart in song.charts)
    {
      if (chart == null) continue;

      final difficulty:Null<String> = normalizeDifficulty(chart.name);
      if (difficulty == null) continue;

      final notes:Null<Array<SongNoteData>> = chartData.notes.get(difficulty);
      if (notes == null) continue;

      if (chart.path == null || !FileUtil.fileExists(chart.path))
      {
        failed.push('${chart.name}（找不到文件）');
        continue;
      }

      // ★ 每次都写。
      //
      // 以前这里会先比对磁盘上的音符，完全一致就跳过落盘，用来避免「打开看一眼再保存」
      // 改动文件时间戳。但编辑器的**歌曲级元数据**（歌名、BPM、角色、舞台、滚动速度）
      // 不在音符里，元数据面板改动后音符仍然“没变”，于是整次保存什么也不写 ——
      // 表现就是“编辑了 Psych 歌曲但没有生成/更新 json”。编辑器保存本来就应该落盘，
      // 这里不再做这个不可靠的跳过。
      try
      {
        final speed:Null<Float> = chartData.scrollSpeed.get(difficulty);
        writeChartFile(chart.path, difficulty, notes, extraFields, metadata, speed);
        written++;
      }
      catch (e:Dynamic)
      {
        failed.push('${chart.name}（$e）');
      }
    }

    // 一份都没写：要么没有可用难度（正常），要么全都失败（报错）。
    if (written == 0 && addedCharts == 0)
    {
      if (failed.length == 0) return '没有可写入的难度文件。';
      return '没有写入任何文件。\n' + failed.join('\n');
    }

    // 事件和音符在编辑器里是两条独立的轨道，但都写在同一张谱面上，
    // 所以保存要一起做 —— 只写音符的话，玩家改过的事件会被下一次读盘前的旧内容盖回去。
    final eventsProblem:Null<String> = exportEvents(song, chartData);
    if (eventsProblem != null) failed.push('事件（$eventsProblem）');

    if (failed.length > 0) return '部分内容写入失败：\n' + failed.join('\n');
    return null;
  }

  /**
   * 为编辑器里新加的难度创建谱面文件。
   */
  static function addNewDifficulties(song:PsychSong, chartData:SongChartData, ?extraFields:Map<String, String>,
      ?metadata:SongMetadata):Null<String>
  {
    final existing:Map<String, PsychSongChart> = [];
    var primaryPath:Null<String> = song.chartPath;

    for (chart in song.charts)
    {
      if (chart == null) continue;
      final difficulty:Null<String> = normalizeDifficulty(chart.name);
      if (difficulty != null) existing.set(difficulty, chart);
      if (primaryPath == null && chart.path != null && FileUtil.fileExists(chart.path)) primaryPath = chart.path;
    }

    final failures:Array<String> = [];

    for (difficulty in chartData.notes.keys())
    {
      if (existing.exists(difficulty)) continue;

      if (primaryPath == null)
      {
        failures.push('$difficulty（没有可参照的谱面）');
        continue;
      }

      final newPath:String = Path.join([Path.directory(primaryPath), '${chartBaseName(primaryPath, song.id)}-$difficulty.json']);

      try
      {
        if (!FileUtil.fileExists(newPath)) writeChartFileFromTemplate(primaryPath, newPath, song.name);
        writeChartFile(newPath, difficulty, chartData.notes.get(difficulty), extraFields, metadata, chartData.scrollSpeed.get(difficulty));
        song.charts.push({name: difficulty, path: newPath});
        if (song.chartPath == null) song.chartPath = newPath;
      }
      catch (e:Dynamic)
      {
        failures.push('$difficulty（$e）');
      }
    }

    return failures.length == 0 ? null : '新增难度失败：\n' + failures.join('\n');
  }

  /**
   * 从主难度复制歌曲级字段（bpm / stage / 角色），只清空音符和事件。
   */
  static function writeChartFileFromTemplate(primaryPath:String, targetPath:String, songName:String):Void
  {
    var raw:Dynamic = Json.parse(FileUtil.readStringFromPath(primaryPath));
    if (raw == null) throw '主谱面不是合法 JSON';

    final section:Null<Dynamic> = resolveChartSection(raw);
    if (section == null) throw '主谱面格式无法识别';

    Reflect.setField(section, 'song', songName);
    Reflect.setField(section, 'notes', [
      {
        sectionNotes: [],
        lengthInSteps: 16,
        typeOfSection: 0,
        mustHitSection: true,
        bpm: Reflect.field(section, 'bpm') ?? 100,
        changeBPM: false,
        altAnim: false
      }
    ]);
    Reflect.setField(section, 'events', []);

    FileUtil.writeStringToPath(targetPath, PsychChartJsonPrinter.print(raw, ['sectionNotes', 'events']), Force);
  }

  /**
   * 谱面文件名去掉难度后缀后的「歌名部分」。
   */
  static function chartBaseName(chartPath:String, songId:String):String
  {
    var name:String = Path.withoutExtension(Path.withoutDirectory(chartPath));
    final difficulty:Null<String> = normalizeDifficulty(name);

    if (difficulty != null && name.toLowerCase().endsWith('-$difficulty'))
    {
      name = name.substring(0, name.length - difficulty.length - 1);
    }
    else if (difficulty != null)
    {
      // 老式 `easy.json`：文件名就是难度，拿歌曲 id 当歌名。
      name = songId;
    }

    return name.length > 0 ? name : songId;
  }

  /**
   * 编辑器里删掉的难度：把文件改成 `.removed`，Psych 不再把它当成可玩难度。
   * 只在「打开时确实有、现在没了」时动手，避免把读不出来的文件误删。
   */
  static function removeDeletedDifficulties(song:PsychSong, chartData:SongChartData):Void
  {
    final originally:Null<Array<String>> = song.editorDifficulties;
    if (originally == null) return;

    for (chart in song.charts.copy())
    {
      if (chart == null) continue;
      final difficulty:Null<String> = normalizeDifficulty(chart.name);
      if (difficulty == null) continue;
      if (!originally.contains(difficulty)) continue;
      if (chartData.notes.exists(difficulty)) continue;

      #if sys
      try
      {
        if (chart.path != null && FileUtil.fileExists(chart.path)) sys.FileSystem.rename(chart.path, chart.path + '.removed');
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PsychChartIO] Could not retire ${chart.path}: $e');
      }
      #end

      song.charts.remove(chart);
      if (song.chartPath == chart.path) song.chartPath = song.charts.length > 0 ? song.charts[0].path : null;
    }
  }

  /**
   * 磁盘上那份谱面的音符和编辑器里的**完全一致**吗？
   *
   * 走和 `importSong()` 同一条读取路径（`readChart` 归一化 + `migrateChartData`），
   * 所以「打开再保存」这种情况一定判等 —— 也就不会白写一遍文件、也不会生成 `.bak`。
   *
   * 读不出来（文件坏了 / 格式不认识）时返回 `false`：那种情况宁可写一遍，
   * 让 `writeChartFile` 去报真正的错。
   */
  static function notesUnchangedOnDisk(path:String, difficulty:String, notes:Array<SongNoteData>):Bool
  {
    final data:Null<FNFLegacyData> = PsychModHandler.readChart(path);
    if (data == null) return false;

    final migrated:Null<SongChartData> = FNFLegacyImporter.migrateChartData(data, difficulty, null);
    if (migrated == null) return false;

    final old:Null<Array<SongNoteData>> = migrated.notes.get(difficulty);
    if (old == null) return false;

    return notesEqual(old, notes);
  }

  /** 两条音符数据是否完全一致（时间、轨道、长度、类型）。顺序都按时间升序。 */
  static function notesEqual(a:Array<SongNoteData>, b:Array<SongNoteData>):Bool
  {
    if (a.length != b.length) return false;

    for (i in 0...a.length)
    {
      final left:SongNoteData = a[i];
      final right:SongNoteData = b[i];

      if (left == null || right == null) return false;
      if (Math.abs(left.time - right.time) > 0.01) return false;
      if (left.data != right.data) return false;
      if (Math.abs(left.length - right.length) > 0.01) return false;

      final leftKind:String = left.kind ?? '';
      final rightKind:String = right.kind ?? '';
      if (leftKind != rightKind) return false;
    }

    return true;
  }

  /* ===================== 事件 ===================== */

  /**
   * 编辑器里的 V-Slice 事件 id → Psych 的事件名。
   *
   * 编辑器的下拉里本来就有 V-Slice 的事件（`ZoomCamera`、`FocusCamera`…），作者在一张 Psych
   * 谱面上也可能挑到它们。这些 id 直接写进 Psych 文件不会报错，但 Psych 不认识 ——
   * 它会当成「自定义事件」去找一个不存在的 `custom_events/ZoomCamera.lua`，等于什么都没发生。
   * 所以导出前换成 Psych 那边的写法，让事件在原版引擎里也能跑。
   */
  static final PSYCH_NAME_BY_VSLICE:Map<String, String> = [
    'ZoomCamera' => 'Zoom Camera',
    'FocusCamera' => 'Camera Follow Pos',
    'PlayAnimation' => 'Play Animation',
    'SetCharacter' => 'Change Character',
    'ScrollSpeed' => 'Change Scroll Speed',
    'SetCameraBop' => 'Change Camera Bop'
  ];

  /**
   * 把编辑器的事件写回 Psych 的文件。
   *
   * 两个去处，按 Psych 自己的加载顺序决定：
   *
   * 1. 歌目录里有 `events.json` ⇒ 只改它（它是权威文件，所有难度共用）；
   * 2. 没有 ⇒ 写进每个难度自己的谱面（编辑器只有一条时间轴，四个难度共用一套事件）。
   *
   * @return 出错信息；`null` 表示写成功。
   */
  public static function exportEvents(song:PsychSong, chartData:SongChartData):Null<String>
  {
    if (song == null || chartData == null) return null;
    if (song.charts == null || song.charts.length == 0) return null;

    final events:Array<SongEventData> = chartData.events == null ? [] : chartData.events;

    // 找共享事件文件：谱面可能直接在 `data/<song>/`，也可能在 `data/<song>/charts/`，
    // 而 `events.json` 永远在歌目录根上 —— 和 `PsychModHandler.readExternalEvents()` 一样
    // 往上找三层，否则会漏掉「谱面在 charts/ 里、事件在更上一层」的模组，
    // 于是我们把事件写进谱面、原引擎却继续读那份旧的共享文件。
    final songName:String = song.name == null ? song.id : song.name;
    final sharedPath:Null<String> = song.charts[0] == null ? null : findSharedEventsFile(song.charts[0].path);

    if (sharedPath != null)
    {
      try
      {
        writeEventsToPath(sharedPath, events, songName, false);
        return null;
      }
      catch (e:Dynamic)
      {
        return '$e';
      }
    }

    var wrote:Int = 0;
    final failures:Array<String> = [];

    for (chart in song.charts)
    {
      if (chart == null || chart.path == null || !FileUtil.fileExists(chart.path)) continue;

      try
      {
        writeEventsToPath(chart.path, events, songName, true);
        wrote++;
      }
      catch (e:Dynamic)
      {
        failures.push('${chart.name}（$e）');
      }
    }

    if (wrote == 0) return '没有找到可写入的谱面文件。' + (failures.length > 0 ? '\n' + failures.join('\n') : '');
    if (failures.length > 0) return failures.join('\n');
    return null;
  }

  /**
   * 从谱面路径往上找那份 `events.json`（最多三层），找不到返回 `null`。
   *
   * 公开给编辑器用：事件 JSON 对话框要编辑的正是这个文件。两边各写一份路径规则的话，
   * 改了层数就会变成「对话框改了 A 文件、保存写 B 文件」。
   */
  public static function findSharedEventsFile(chartPath:String):Null<String>
  {
    if (chartPath == null || chartPath.length == 0) return null;

    var dir:String = Path.directory(chartPath);

    for (level in 0...3)
    {
      if (dir == null || dir.length == 0) return null;

      final candidate:String = Path.join([dir, 'events.json']);
      if (FileUtil.fileExists(candidate)) return candidate;

      final parent:String = Path.directory(dir);
      if (parent == dir) return null;
      dir = parent;
    }

    return null;
  }

  /**
   * 覆盖一个文件里的 `events` 段。
   *
   * @param path      目标文件。
   * @param events    编辑器里的事件。
   * @param songName  新建 `events.json` 时写进去的歌名（Psych 的解析器读得到就够）。
   * @param isChart   `true` = 谱面（必须有 `song` 段）；`false` = 共享事件文件，可以两种形状都写。
   */
  static function writeEventsToPath(path:String, events:Array<SongEventData>, songName:String, isChart:Bool):Void
  {
    final exists:Bool = FileUtil.fileExists(path);
    var root:Dynamic = exists ? Json.parse(FileUtil.readStringFromPath(path)) : null;

    if (root == null)
    {
      if (isChart) throw '文件为空或不是合法 JSON';
      root = {};
    }

    // 谱面：两种外壳都认（见 `resolveChartSection`）。共享的 `events.json` 里没有 `notes`，
    // 所以只按「有没有对象形式的 `song`」判断，都没有就写进根对象。
    final chartSection:Null<Dynamic> = resolveChartSection(root);
    final songField:Dynamic = Reflect.field(root, 'song');
    final hasWrapper:Bool = songField != null && !Std.isOfType(songField, String) && Reflect.isObject(songField);

    if (isChart && chartSection == null) throw '不是合法的 Psych 谱面';

    final target:Dynamic = isChart ? chartSection : (hasWrapper ? songField : root);

    Reflect.setField(target, 'events', toPsychEventList(events));

    // 共享文件至少要有歌名：Psych 的 `Song.getChart('events', songName)` 会过一遍
    // `parseJSON`，缺 `song` 字段时它仍能读，但别的地方（模组工具）会认不出来。
    if (Reflect.field(target, 'song') == null) Reflect.setField(target, 'song', songName);

    if (exists && !FileUtil.fileExists(path + '.bak')) FileUtil.writeStringToPath(path + '.bak', FileUtil.readStringFromPath(path), Force);
    // Psych 的排版：`events` 每条一行，其余字段正常缩进（见 `PsychChartJsonPrinter`）。
    FileUtil.writeStringToPath(path, PsychChartJsonPrinter.print(root, ['events', 'sectionNotes']), Force);
  }

  /**
   * 谱面的「字段容器」：`{"song": {…}}` 里拿 `song`，摊平格式里拿根对象本身。
   *
   * Psych 的谱面有两种外壳：
   *
   * - **包裹**：`{"song": {"song": "名字", "notes": …, "bpm": …}}`（Psych 0.6+ 的导出）；
   * - **摊平**：`{"song": "名字", "notes": …, "bpm": …}`，字段全在顶层，`song` 只是歌名
   *   （0.2.x 老谱面、部分第三方工具与手改文件，例如 `yjxzsjs-easy.json`）。
   *
   * 读的一侧由 `PsychModHandler.normalizeChartJson()` 归一化；写的一侧（本类的
   * `writeChartFile` / `writeEventsToPath`）必须自己能认出这两种，否则「能读出来的难度
   * 保存时报 `不是合法的 Psych 谱面`」—— 摊平格式的文件以前正好卡在这里。
   *
   * @return 承载 `notes` / `events` 的对象，认不出来返回 `null`。
   */
  static function resolveChartSection(root:Dynamic):Dynamic
  {
    if (root == null) return null;

    final songField:Dynamic = Reflect.field(root, 'song');
    // 注意不能用 `Reflect.isObject()`：hxcpp 上字符串也是对象，`song` 是歌名时会被误判成包裹。
    if (songField != null && !Std.isOfType(songField, String) && Reflect.isObject(songField)) return songField;

    // 摊平：必须有 `notes`，否则就是认不出来的文件。
    if (Reflect.hasField(root, 'notes')) return root;

    return null;
  }

  /**
   * `SongEventData[]` → Psych 的 `[[time, [[name, value1, value2], ...]], ...]`。
   *
   * 同一毫秒的事件按 Psych 的写法合成一条（`makeEvent` 会把它们拆回来，效果不变），
   * 时间升序 —— Psych 的 `eventNotes` 是队列，乱序会让早到的事件被晚到的事件挡住。
   */
  static function toPsychEventList(events:Array<SongEventData>):Array<Dynamic>
  {
    final times:Array<Float> = [];
    final grouped:Map<String, Array<Dynamic>> = [];

    for (event in events)
    {
      if (event == null) continue;

      final kind:String = toPsychKind(event.eventKind);
      if (kind == null || kind.length == 0) continue;

      final key:String = Std.string(event.time);
      if (!grouped.exists(key))
      {
        grouped.set(key, []);
        times.push(event.time);
      }

      final value1:Dynamic = event.getDynamic('value1');
      final value2:Dynamic = event.getDynamic('value2');
      grouped.get(key).push([kind, value1 == null ? '' : Std.string(value1), value2 == null ? '' : Std.string(value2)]);
    }

    times.sort(function(a:Float, b:Float):Int return a < b ? -1 : (a > b ? 1 : 0));

    final result:Array<Dynamic> = [];
    for (time in times)
      result.push([time, grouped.get(Std.string(time))]);

    return result;
  }

  /** V-Slice 的事件 id 换成 Psych 的名字（认不出来的原样保留，那是模组的自定义事件）。 */
  static function toPsychKind(kind:Null<String>):Null<String>
  {
    if (kind == null) return null;
    final trimmed:String = StringTools.trim(kind);
    if (trimmed.length == 0) return null;

    final mapped:Null<String> = PSYCH_NAME_BY_VSLICE.get(trimmed);
    return mapped == null ? trimmed : mapped;
  }

  /**
   * 覆盖一个 Psych 谱面文件里的某个难度。
   *
   * 先备份成 `<file>.bak`（只备份一次，反复保存不会把备份覆盖成最新版），再按原文件的
   * section 骨架把 notes 分配回去。
   *
   * @param extraFields 编辑器里改过的歌曲级字段（`arrowSkin` / `gameOver*`），只写值变了的。
   */
  static function writeChartFile(path:String, difficulty:String, notes:Array<SongNoteData>, ?extraFields:Map<String, String>, ?metadata:SongMetadata,
      ?scrollSpeed:Null<Float>):Void
  {
    final raw:Dynamic = Json.parse(FileUtil.readStringFromPath(path));
    if (raw == null) throw '谱面不是合法 JSON';

    final songSection:Dynamic = resolveChartSection(raw);
    if (songSection == null) throw '不是合法的 Psych 谱面';

    final sections:Dynamic = Reflect.field(songSection, 'notes');
    if (sections == null) throw '谱面里没有 notes 段';

    // 折叠语义必须跟导入时一致，否则玩家/对手的轨道会左右互换。
    final lanesFolded:Bool = isPsychFolded(songSection);

    if (Std.isOfType(sections, Array))
    {
      rebuildSections(cast sections, notes, lanesFolded);
    }
    else
    {
      // `{easy: [...], normal: [...]}` 这种「一个文件装多难度」的写法。
      final branch:Dynamic = Reflect.field(sections, difficulty);
      if (branch == null) throw '谱面里没有 $difficulty 难度';
      rebuildSections(cast branch, notes, lanesFolded);
    }

    applyExtraFields(songSection, extraFields);
    applySongMetadata(songSection, metadata, difficulty, scrollSpeed);

    if (!FileUtil.fileExists(path + '.bak')) FileUtil.writeStringToPath(path + '.bak', FileUtil.readStringFromPath(path), Force);
    // 和 Psych 编辑器存出来的一致：`sectionNotes` / `events` 每条一行，其余正常缩进。
    FileUtil.writeStringToPath(path, PsychChartJsonPrinter.print(raw, ['sectionNotes', 'events']), Force);
  }

  /**
   * 把编辑器里的歌曲级字段写进 `song` 段（只写值真的变了的）。
   *
   * 写空串 = 删除该字段，而不是写 `""`：Psych 里 `arrowSkin: ""` 和「没有这个键」
   * 走的是同一条默认逻辑，但留着空串会让 `Reflect.hasField()` 之类的判断误判成"有值"。
   */
  static function applyExtraFields(songSection:Dynamic, extraFields:Null<Map<String, String>>):Void
  {
    if (songSection == null || extraFields == null) return;

    for (field in EXTRA_EDITABLE_FIELDS)
    {
      if (!extraFields.exists(field)) continue;

      final wanted:String = StringTools.trim(extraFields.get(field) ?? '');
      final current:Dynamic = Reflect.field(songSection, field);
      final currentText:String = current == null ? '' : StringTools.trim(Std.string(current));

      if (wanted == currentText) continue;

      if (wanted.length == 0) Reflect.deleteField(songSection, field);
      else Reflect.setField(songSection, field, wanted);
    }
  }

  /**
   * 把编辑器里的歌曲元数据写回 Psych 谱面的 `song` 段。
   *
   * 以前只写 `sectionNotes` / `events` 和 `arrowSkin` 等少数字段，元数据面板里改的歌名、
   * BPM、角色、舞台、滚动速度保存后全部丢失；这里逐项对齐 Psych 的字段名。
   */
  static function applySongMetadata(songSection:Dynamic, metadata:Null<SongMetadata>, difficulty:String, scrollSpeed:Null<Float>):Void
  {
    if (songSection == null || metadata == null) return;

    setIfDifferent(songSection, 'song', metadata.songName);

    if (metadata.timeChanges != null && metadata.timeChanges.length > 0)
    {
      final bpm:Float = metadata.timeChanges[0].bpm;
      if (bpm > 0) setIfDifferent(songSection, 'bpm', bpm);
    }

    if (scrollSpeed != null && scrollSpeed > 0) setIfDifferent(songSection, 'speed', scrollSpeed);

    final player:String = plainPsychCharacterId(metadata.playData.characters.player);
    final opponent:String = plainPsychCharacterId(metadata.playData.characters.opponent);
    final girlfriend:String = plainPsychCharacterId(metadata.playData.characters.girlfriend);

    if (player.length > 0) setIfDifferent(songSection, 'player1', player);
    if (opponent.length > 0) setIfDifferent(songSection, 'player2', opponent);

    if (girlfriend.length > 0) setIfDifferent(songSection, 'gfVersion', girlfriend);
    // 编辑器里没有 GF（`girlfriend` 为空）时**什么都不要写**。
    //
    // 以前这里会补 `gfVersion: "nogf"` 和 `player3: null`，把原谱面里的
    // `gfVersion: "gf"` 直接抹掉 —— 打开一个带 GF 的 Psych 歌、原样保存一次，
    // 歌里的 GF 就没了，Psych 那边还可能因为 `player3: null` / 未知角色名报错。
    // 没改就是没改，交给原文件。

    final stage:String = plainPsychCharacterId(metadata.playData.stage);
    // `mainStage` 是 V-Slice 的默认舞台；Psych 谱面没写 `stage` 时导入会落到这里。
    // 这时不能把 `mainStage` 写进 Psych（那会指向一个 Psych 不存在的舞台），保留原样。
    if (stage.length > 0 && stage != 'mainStage') setIfDifferent(songSection, 'stage', stage);
  }

  /**
   * `psych:<mod>/<name>` → `<name>`；普通 id 原样返回。
   *
   * Psych 谱面里的角色/舞台字段是文件名字，不是引擎的注册 id。
   */
  static function plainPsychCharacterId(value:Null<String>):String
  {
    if (value == null) return '';
    if (value.startsWith('psych:'))
    {
      final slash:Int = value.lastIndexOf('/');
      return slash >= 0 ? value.substring(slash + 1) : value.substring(6);
    }
    return value;
  }

  static function setIfDifferent(obj:Dynamic, field:String, value:Dynamic):Void
  {
    final current:Dynamic = Reflect.field(obj, field);
    if (current == value) return;
    if (current != null && Std.string(current) == Std.string(value)) return;
    Reflect.setField(obj, field, value);
  }

  /**
   * 磁盘上的歌曲级字段和编辑器里的不一致吗？
   *
   * 用来决定「只改了箭头皮肤 / 死亡角色」时要不要落盘 —— 音符没变但这两个字段变了，
   * 走 `notesUnchangedOnDisk` 会被判成"没变化"而跳过写入。
   */
  static function extraFieldsDirty(path:String, extraFields:Null<Map<String, String>>):Bool
  {
    if (extraFields == null || extraFields.keys().hasNext() == false) return false;

    final onDisk:Map<String, String> = new Map<String, String>();
    readExtraPsychFields(path, onDisk);

    for (field in EXTRA_EDITABLE_FIELDS)
    {
      if (!extraFields.exists(field)) continue;

      final wanted:String = StringTools.trim(extraFields.get(field) ?? '');
      final current:String = onDisk.get(field) ?? '';

      if (wanted != current) return true;
    }

    return false;
  }

  /**
   * 用编辑器里的 notes 重填一串 section 的 `sectionNotes`。
   *
   * section 的 `bpm` / `lengthInSteps` / `mustHitSection` / `altAnim` 一律保留，
   * 所以 bpm 变化、镜头段、alt 动画都不会被保存过程破坏。
   */
  static function rebuildSections(sections:Array<Dynamic>, notes:Array<SongNoteData>, lanesFolded:Bool):Void
  {
    var bpm:Float = 100.0;
    var cursor:Float = 0.0;

    // 每个 section 的「原始额外项」索引：`时间|轨道|长度` → 第 4 项之后的内容。
    //
    // Psych 的 `sectionNotes` 里第 4 项是音符类型，**第 5 项起是自定义参数**
    // （`noteParams`，例如 `[{"speed": 1.5}]`）。`LegacyNote`（导入用）只解析前 4 项，
    // `SongNoteData` 也没有位置放它们 —— 于是「读出来 → 原样重建」会把它们整段丢掉：
    // 作者打开模组谱面、一个参数都没动、按一下保存，mod 自己的音符参数就全没了。
    //
    // 这里在清空 `sectionNotes` 之前按「时间 + 轨道 + 长度」把那些额外项记下来，
    // 重建时原样续回去。键取整到毫秒：没被改动的音符一定命中；作者真改了位置/长度时
    // 匹配不上（那时参数本来也失去意义了）。
    final ranges:Array<{start:Float, end:Float, data:Dynamic, mustHit:Bool, extras:Map<String, Array<Dynamic>>}> = [];

    for (section in sections)
    {
      if (section == null) continue;

      final changeBPM:Bool = (section.changeBPM ?? false);
      if (changeBPM && section.bpm != null) bpm = section.bpm;

      // Psych 1.0 起，小节长度是**浮点** `sectionBeats`（4 = 4 拍 = 16 步），
      // 老谱面才是整数 `lengthInSteps`。这里对齐 Psych 编辑器（`ChartingState`）的算法：
      // `rowRound = round(4 * sectionBeats)`，别再只认 `lengthInSteps`——
      // 新格式谱面没有这个字段，一律按 16 步算的话，从第一个 `sectionBeats != 4` 的小节起
      // 后面每个 section 的起始时间都偏了，音符被塞进错误的小节、相对时间跑到小节范围外，
      // Psych 打开就会「读不到数据」。
      final beats:Null<Float> = section.sectionBeats;
      final steps:Int = (beats != null && beats > 0) ? Math.round(4 * beats) : (section.lengthInSteps ?? 16);
      // 一步 = 1/4 拍，所以 16 步 = 4 拍。
      final length:Float = steps * (60000.0 / bpm / 4.0);

      // ① 先抄额外项，再清空。
      final sectionExtras:Map<String, Array<Dynamic>> = [];
      final rawNotes:Dynamic = section.sectionNotes;

      if (Std.isOfType(rawNotes, Array))
      {
        for (entry in (rawNotes:Array<Dynamic>))
        {
          if (entry == null || !Std.isOfType(entry, Array)) continue;

          final fields:Array<Dynamic> = cast entry;
          if (fields.length <= 3) continue;

          final tail:Array<Dynamic> = [];

          // 第 4 项：Psych 是类型字符串，老谱面是布尔 `altAnim`。布尔那种也要保住 ——
          // 它不属于「类型」，重建时不会被重新写出来。
          final fourth:Dynamic = fields[3];
          if (fourth != null && Std.isOfType(fourth, Bool)) tail.push(fourth);

          for (i in 4...fields.length) tail.push(fields[i]);
          if (tail.length == 0) continue;

          sectionExtras.set(legacyNoteKey(fields[0], fields[1], fields[2]), tail);
        }
      }

      section.sectionNotes = [];
      ranges.push({start: cursor, end: cursor + length, data: section, mustHit: (section.mustHitSection ?? false), extras: sectionExtras});
      cursor += length;
    }

    if (ranges.length == 0) return;

    final sorted:Array<SongNoteData> = notes.copy();
    sorted.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

    var rangeIndex:Int = 0;
    for (note in sorted)
    {
      if (note == null) continue;

      // 时间上单调递增 ⇒ 指针只需要往前走；越过末尾的余音挂到最后一个 section。
      while (rangeIndex < ranges.length - 1 && note.time >= ranges[rangeIndex].end) rangeIndex++;

      final range = ranges[rangeIndex];
      final lane:Int = toLegacyLane(note.data, range.mustHit, lanesFolded);
      final relativeTime:Float = note.time - range.start;

      final entry:Array<Dynamic> = [relativeTime, lane, note.length];
      final kind:String = toLegacyKind(note.kind);
      if (kind != null) entry.push(kind);

      // ② 没被改动的音符：把原来的自定义参数续回去。
      final tail:Null<Array<Dynamic>> = range.extras.get(legacyNoteKey(relativeTime, lane, note.length));

      if (tail != null)
      {
        for (item in tail)
        {
          // 旧版那个布尔 `altAnim` 只能待在第 4 项；已经写了类型名时就跳过它。
          if (Std.isOfType(item, Bool) && entry.length >= 4) continue;
          entry.push(item);
        }
      }

      range.data.sectionNotes.push(entry);
    }
  }

  /**
   * 音符在 section 里的「身份键」：时间 + 轨道 + 长度，取整到毫秒。
   *
   * 用来把重建出来的 entry 和原文件里的 entry 对上，从而保住第 5 项起的自定义参数。
   */
  static function legacyNoteKey(time:Dynamic, lane:Dynamic, sustain:Dynamic):String
  {
    return '${roundedInt(time)}|${roundedInt(lane)}|${roundedInt(sustain)}';
  }

  static function roundedInt(value:Dynamic):Int
  {
    final asFloat:Float = Std.parseFloat(Std.string(value));
    return Math.isNaN(asFloat) ? 0 : Math.round(asFloat);
  }

  /**
   * V-Slice 的 `noteData`（0-3 = 玩家）→ 旧版谱面里的轨道号。
   *
   * 和导入时的翻转严格互逆：不折叠的谱面里，`mustHitSection` 决定 0-3 属于哪一边。
   */
  static function toLegacyLane(noteData:Int, mustHitSection:Bool, lanesFolded:Bool):Int
  {
    if (lanesFolded || mustHitSection) return noteData;
    return noteData >= 4 ? noteData - 4 : noteData + 4;
  }

  /** V-Slice 的 note kind → Psych 写法（`noanim` 是 V-Slice 的名字，Psych 叫 `No Animation`）。 */
  static function toLegacyKind(kind:Null<String>):Null<String>
  {
    if (kind == null || kind.length == 0) return null;
    if (kind == 'alt') return null; // 旧版用布尔 alt，编辑器不产生这种类型
    if (kind == 'noanim') return 'No Animation';
    return kind;
  }

  /** Psych 0.7+ 的 `psych_v1` 系列已经把「哪一边」折进轨道号，导入/导出都不能再翻转。 */
  static function isPsychFolded(songSection:Dynamic):Bool
  {
    final format:String = songSection.format ?? '';
    return format.toLowerCase().indexOf('psych') == 0;
  }

  public static function normalizeDifficulty(name:Null<String>):Null<String>
  {
    if (name == null) return null;

    final fullKey:String = name.toLowerCase().trim();
    if (fullKey.length == 0) return null;

    // 周目里偶尔写成 `Song-hard` 这种带前缀的形式。
    var key:String = fullKey;
    final dash:Int = key.lastIndexOf('-');
    if (dash >= 0 && dash < key.length - 1) key = key.substr(dash + 1);

    final alias:Null<String> = DIFFICULTY_ALIASES.get(key);
    if (alias != null) return alias;

    // 自定义难度：Psych 的难度名是**自由字符串**（`pico`、`ex`、`hell`、`alternate`…）。
    // 以前这里直接返回 null，而 `canImport()` 拿 null 当「这首歌不可编辑」的判据 ——
    // 于是「只有自定义难度的 Psych 歌」在铺面编辑器里**整首消失**，表现就是
    // 「psych 歌曲识别不到」。这里退回整串名的安全化版本，给编辑器一个稳定 key。
    //
    // 用整串（而不是拆出来的最后一段）：`alt-mix` 拆完只剩 `mix`，两个不同难度会撞名。
    final sanitized:String = sanitizeDifficultyKey(fullKey);
    return sanitized.length == 0 ? null : sanitized;
  }

  /**
   * 把任意难度名压成只含 `[a-z0-9_-]` 的 key，用作 `SongChartData.difficulties` 的键。
   *
   * 只做字符替换，不改变语义：`Pico Mix` → `pico-mix`、`ex2` → `ex2`。
   */
  static function sanitizeDifficultyKey(raw:String):String
  {
    final buffer:StringBuf = new StringBuf();

    for (i in 0...raw.length)
    {
      final code:Int = raw.charCodeAt(i);
      final isLower:Bool = code >= 97 && code <= 122;
      final isDigit:Bool = code >= 48 && code <= 57;

      if (isLower || isDigit || code == 95 || code == 45) buffer.addChar(code);
      else if (code == 32) buffer.addChar(45); // 空格 → 连字符
      // 其余字符（括号、点、中文…）一律丢弃，避免出现无法匹配的下拉项键。
    }

    return buffer.toString();
  }
}

typedef PsychImportResult =
{
  var metadata:SongMetadata;
  var chartData:SongChartData;

  /**
   * 谱面顶部（`song` 段）里那些**编辑器要单独编辑、但 V-Slice 数据模型没有**的 Psych 字段。
   *
   * 目前是这六个（名字与 Psych 的 `SwagSong` 一致）：
   *
   * | 字段 | 作用 |
   * | --- | --- |
   * | `arrowSkin` | 箭头/音符图集（`noteSkins/NOTE_assets` 这类路径） |
   * | `splashSkin` | 打击特效图集 |
   * | `gameOverChar` | 死亡时的角色（`bf-dead`） |
   * | `gameOverSound` | 死亡音效 |
   * | `gameOverLoop` | 死亡循环音效 |
   * | `gameOverEnd` | 重试音效 |
   *
   * 保存时 `writeChartFile` 只重写 `sectionNotes`，其余字段原样保留 —— 所以**不编辑也不会丢**。
   * 这份 map 只是让编辑器能改它们（以前完全没有入口，作者只能手改 JSON）。
   *
   * 只收非空值：空串在 Psych 里等同「用默认」，写一个空串回去会把原本有值的字段清掉。
   */
  var extraFields:Map<String, String>;
}

typedef PsychSongCreateResult =
{
  /** 创建成功时的歌曲信息。 */
  var song:Null<PsychSong>;

  /** 谱面目录名（slug）。 */
  var folder:String;

  /** 出错信息；成功时为 `null`。 */
  var error:Null<String>;
}
