package funkin.data.song.importer; // import is a reserved word dumbass

import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongCharacterData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongData.SongTimeChange;
import funkin.data.song.ChartEngine;
import funkin.data.song.importer.FNFLegacyData;
import funkin.data.song.importer.FNFLegacyData.LegacyNoteSection;
import funkin.data.song.importer.FNFLegacyData.PsychChartEvent;

@:nullSafety
class FNFLegacyImporter
{
  public static function parseLegacyDataRaw(input:String, fileName:String = 'raw'):Null<FNFLegacyData>
  {
    var parser = new json2object.JsonParser<FNFLegacyData>();
    parser.ignoreUnknownVariables = true; // Set to true to ignore extra variables that might be included in the JSON.
    parser.fromJson(input, fileName);

    if (parser.errors.length > 0)
    {
      trace('[FNFLegacyImporter] Error parsing JSON data from ' + fileName + ':');
      for (error in parser.errors)
        DataError.printError(error);
      return null;
    }

    var value:Null<FNFLegacyData> = parser.value;

    // 反序列化丢掉了「键在不在」这条信息（`"player3": null` 和没有 player3 都读成 null），
    // 而 GF 要不要隐藏正好取决于它。回去问一次原始 JSON。
    if (value != null && value.song != null)
    {
      value.song.hasPlayer3Field = hasSongField(input, 'player3');
    }

    return value;
  }

  /**
   * 原始谱面 JSON 的 `song` 对象里有没有某个键（值是不是 null 不影响结果）。
   *
   * 只在进入一首歌时跑一次，所以宁可再 `Json.parse` 一遍也不去猜字符串 —— 谱面里出现
   * `"player3"` 的地方可能是在注释、事件名或别的对象里，模糊匹配会误判。
   */
  static function hasSongField(input:String, field:String):Bool
  {
    try
    {
      var raw:Dynamic = haxe.Json.parse(input);
      var song:Dynamic = (raw == null) ? null : Reflect.field(raw, 'song');
      return song != null && Reflect.hasField(song, field);
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  /**
   * @param data The raw parsed JSON data to migrate, as a Dynamic.
   * @param difficulty
   * @return SongMetadata
   */
  public static function migrateMetadata(songData:FNFLegacyData, difficulty:String = 'normal'):SongMetadata
  {
    trace('Migrating song metadata from FNF Legacy.');

    var songMetadata:SongMetadata = new SongMetadata('Import', Constants.DEFAULT_ARTIST, Constants.DEFAULT_CHARTER, Constants.DEFAULT_VARIATION);

    // Set generatedBy string for debugging.
    songMetadata.generatedBy = 'Chart Editor Import (FNF Legacy)';

    songMetadata.playData.stage = songData.song?.stageDefault ?? 'mainStage';
    songMetadata.songName = songData.song?.song ?? 'Import';
    songMetadata.playData.difficulties = [];

    if (songData.song?.notes != null)
    {
      switch (songData.song.notes)
      {
        case Left(notes):
          // One difficulty of notes.
          songMetadata.playData.difficulties.push(difficulty);
        case Right(difficulties):
          if (difficulties.easy != null) songMetadata.playData.difficulties.push('easy');
          if (difficulties.normal != null) songMetadata.playData.difficulties.push('normal');
          if (difficulties.hard != null) songMetadata.playData.difficulties.push('hard');
      }
    }

    songMetadata.playData.songVariations = [];

    songMetadata.timeChanges = rebuildTimeChanges(songData);

    // ---- 女友位 ----
    //
    // 三条判据，命中任意一条就不创建 GF（`gfVersion` 留空，`PlayState` 看到空 id 直接跳过）：
    //
    // 1. 谱面写了 `"player3": null`（或空串）—— 作者明确不要 GF；
    // 2. 谱面写了 `"gfVersion": "nogf"` —— 社区惯用的「无 GF」占位名。它不是真实角色 id，
    //    交给 `Character` 去找只会失败，再按 Psych 的兜底退回默认 `'gf'`，玩家看到的就是一个
    //    凭空出现的女友。必须在这里拦，运行时兜不住。
    // 3. 舞台说不要 GF（`hide_girlfriend: true`，或 Psych 舞台 JSON 没写 `girlfriend`）——
    //    这条在 `PsychModHandler.readPsychStage` / `Stage.isGirlfriendHidden` 里判，不在这里。
    //
    // 1 与 2 是**或**关系：同时写 `player3: null` + `gfVersion: "nogf"` 也只取一次结果，谁也
    // 不覆盖谁；写了 `player3: "gf"` 却把 `gfVersion` 设成 `"nogf"` 时 nogf 更明确，同样隐藏。
    //
    // 反过来的情况必须保住：谱面**根本没有** `player3` 这个键（原版 FNF 0.2.x 那批老谱面），
    // 那是缺省而不是「不要 GF」，Psych 会兜成 `'gf'` —— 这里照做，别把老谱面的女友一起藏了。
    // 这就是 `hasPlayer3Field` 存在的理由（反序列化本身分不出「null」和「没有这个键」）。
    final chartGf:Null<String> = songData.song?.gfVersion;
    final player3:Null<String> = songData.song?.player3;
    final player3Declared:Bool = songData.song?.hasPlayer3Field == true;
    // 写成空串、写成 null、写成占位名 `nogf`，含义都是「这歌不要 GF」。
    final player3Empty:Bool = player3Declared && (player3 == null || player3.length == 0 || isNoGirlfriendId(player3));

    var gfVersion:String;
    if (player3Empty || isNoGirlfriendId(chartGf))
    {
      gfVersion = '';
    }
    else if (chartGf != null && chartGf.length > 0)
    {
      // Psych 的优先级：`gfVersion` 有值就用它，`player3` 只是它的后备。
      gfVersion = chartGf;
    }
    else if (player3 != null && player3.length > 0)
    {
      gfVersion = player3;
    }
    else
    {
      // 两个字段都没有：原版老谱面，Psych 的缺省女友（`source-p/states/PlayState.hx:403`
      // 里那行 `SONG.gfVersion = 'gf'`）。
      gfVersion = 'gf';
    }

    // 空 id 让 PlayState 不创建她（fetchCharacterOrFallback('') 返回 null），
    // 同时把舞台的 gf 槽位标记为空（见 `Stage.markGirlfriendAbsent`）。
    songMetadata.playData.characters = new SongCharacterData(songData.song?.player1 ?? 'bf', gfVersion, songData.song?.player2 ?? 'dad');

    return songMetadata;
  }

  /**
   * 这个角色 id 是不是「不要 GF」的占位。
   *
   * Psych 自己没有 `nogf` 这个常量（`source-p/states/PlayState.hx:402` 只在
   * `gfVersion == null || length < 1` 时兜成 `'gf'`），但模组社区一直用它表达「这歌没有女友」，
   * V-Slice 迁移出来的 `characters.girlfriend` 也会原样带着它。大小写和首尾空格都容忍 ——
   * 手写谱面里 `"NoGF"` / `" nogf "` 都出现过。
   */
  public static function isNoGirlfriendId(id:Null<String>):Bool
  {
    if (id == null) return false;
    return StringTools.trim(id).toLowerCase() == 'nogf';
  }

  /**
   * @param externalEvents When the mod ships a sibling `events.json` (Psych's authoritative event
   *        file, shared by every difficulty), pass its parsed events here - Psych uses them
   *        *instead of* the per-difficulty chart's own `events` array, which is frequently empty.
   */
  public static function migrateChartData(songData:FNFLegacyData, difficulty:String = 'normal',
    ?externalEvents:Array<PsychChartEvent>):SongChartData
  {
    trace('Migrating song chart data from FNF Legacy.');

    var songChartData:SongChartData = new SongChartData([difficulty => 1.0], [], [difficulty => []]);

    // 记录谱面格式与当前解释引擎（仿 NovaFlare：Pause 菜单显示，并可通过「切换引擎」覆盖）。
    final detectedFormat:String = ChartEngine.detectFormat(songData.song?.format);
    songChartData.detectedFormat = detectedFormat;
    songChartData.engineVersion = ChartEngine.resolveEngineVersion(detectedFormat);

    // Psych 1.0+ charts ship the must-hit side folded into the note lane; vanilla does not.
    var lanesFolded:Bool = lanesFoldedByPsych(songData);

    if (songData.song?.notes != null)
    {
      switch (songData.song.notes)
      {
        case Left(notes):
          // One difficulty of notes.
          songChartData.notes.set(difficulty, migrateNoteSections(notes, lanesFolded));
        case Right(difficulties):
          if (difficulties.easy != null) songChartData.notes.set('easy', migrateNoteSections(difficulties.easy, lanesFolded));
          if (difficulties.normal != null) songChartData.notes.set('normal', migrateNoteSections(difficulties.normal, lanesFolded));
          if (difficulties.hard != null) songChartData.notes.set('hard', migrateNoteSections(difficulties.hard, lanesFolded));
      }
    }

    // Import event data.
    songChartData.events = rebuildEventData(songData, externalEvents);

    switch (songData.song.speed)
    {
      case Left(speed):
        // Sets the scroll speed for the difficulty.
        songChartData.scrollSpeed.set(difficulty, speed);
      case Right(speeds):
        if (speeds.easy != null) songChartData.scrollSpeed.set('easy', speeds.easy);
        if (speeds.normal != null) songChartData.scrollSpeed.set('normal', speeds.normal);
        if (speeds.hard != null) songChartData.scrollSpeed.set('hard', speeds.hard);
    }

    return songChartData;
  }

  /**
   * FNF Legacy doesn't have song events, but without them the song won't look right,
   * so we insert camera events when the character changes.
   *
   * Psych Engine charts do carry events, and they are the whole point of a Psych modchart: the
   * camera moves, the zooms and the `custom_events/<name>.lua` scripts a mod ships are driven by
   * them. They are kept under their original names, because the name is also the script's file
   * name; `PsychEventBridge` recognises the ones built into Psych and translates them to V-Slice's
   * own events while the song plays, and `PsychLuaManager` forwards the rest to Lua's `onEvent`.
   */
  static function rebuildEventData(songData:FNFLegacyData, ?externalEvents:Array<PsychChartEvent>):Array<SongEventData>
  {
    var result:Array<SongEventData> = [];

    var noteSections = [];
    switch (songData.song.notes)
    {
      case Left(notes):
        // All difficulties will use the one scroll speed.
        noteSections = notes;
      case Right(difficulties):
        if (difficulties.normal != null) noteSections = difficulties.normal;
        if (difficulties.hard != null) noteSections = difficulties.hard;
        if (difficulties.easy != null) noteSections = difficulties.easy;
    }

    // Add camera events.
    if (noteSections != null && noteSections.length > 0)
    {
      // Psych 的镜头是**按分节**走的：`curStep` 每跨过 16 步（一个 section）就调一次
      // `moveCameraSection()`，时间点就是这一节的**起点**。我们以前把事件时间写成「这一节第一颗
      // 音符的时间」，于是：
      //   * 首音符比节首晚半拍时，镜头要到音符出现才切过去（歌手已经开口、镜头还在上一个角色身上）；
      //   * 空 section 直接 `continue` 掉，Psych 却照样重瞄 —— 整段空小节镜头就锁死在上一节的人身上。
      // 这里按 BPM 段累加出每个 section 的起点（与 Psych 的 `Conductor.mapBPMChanges` /
      // `totalSteps` 同口径），空 section 也发事件。
      var bpm:Float = songData.song.bpm;
      var sectionTime:Float = 0.0;
      var stepCrochet:Float = bpm > 0 ? (60000.0 / bpm) / 4.0 : 0.0;

      for (section in noteSections)
      {
        // Psych re-aims the camera on *every* section boundary (`sectionHit` ->
        // `moveCameraSection`), and a Girlfriend section (`gfSection`) wins over the must-hit side.
        //
        // Re-aiming even when the target character has not changed is what keeps the camera on the
        // cast: the target is read from the character's current midpoint, so a character a stage
        // script has moved (a walk-in, a `setProperty('bf.x', ...)`, a `Change Character`) gets
        // re-framed at the next section instead of staying off-centre for the rest of the song.
        var focusChar:Int = (section.gfSection == true) ? 2 : (section.mustHitSection ? 0 : 1);

        // BPM 缺失（极老的谱面）时退化回「首音符时间」，总比钉在 0 上强。
        var eventTime:Float = stepCrochet > 0 ? sectionTime : 0.0;
        if (section.sectionNotes.length > 0)
        {
          var firstNote:LegacyNote = section.sectionNotes[0];
          // 谱面音符时间与 BPM 累加不一致时（手调过的谱面），绝不能晚于首音符 —— 那会让镜头
          // 在「已经该唱的人」之后才切过去。
          if (stepCrochet <= 0 || eventTime > firstNote.time) eventTime = firstNote.time;
        }

        // `side` records which side the section belongs to. Psych keeps reading it while the camera
        // is on Girlfriend (`mustHitSection` stays whatever the chart says), and it is what a
        // Girlfriend section falls back to on a stage without one - Psych leaves `gf` null for
        // `hide_girlfriend` stages, so `moveCameraSection` skips its Girlfriend branch there.
        result.push(new SongEventData(eventTime, 'FocusCamera', {char: focusChar, side: section.mustHitSection ? 0 : 1}));

        // 推进到下一节起点，用**这一节**的 BPM（Psych 的 `changeBPM` 语义）。
        if (section.changeBPM == true && section.bpm != null && section.bpm > 0) bpm = section.bpm;
        if (bpm > 0) stepCrochet = (60000.0 / bpm) / 4.0;
        var lengthInSteps:Int = section.lengthInSteps != null && section.lengthInSteps > 0 ? section.lengthInSteps : 16;
        sectionTime += stepCrochet * lengthInSteps;
      }
    }

    // Add the chart's own (Psych) events **and** the sibling `events.json`, which is what
    // `source-p` actually does: `PlayState.create()` runs the `events.json` loop
    // (`Song.getChart('events', songName)`) *and* the per-difficulty `songData.events` loop, so a
    // mod that ships both gets both.
    //
    // 旧实现是「有 events.json 就整个替换掉谱面里的 events」，那会让谱面自带的镜头/演出事件
    // 直接消失 —— 模组作者在谱面里放了几个事件、又用了共享文件时最容易被这个坑到。
    //
    // 唯一和 Psych 不同的地方：同一份内容在两边都写一遍时这里只留一条。Psych 会原样触发两次
    // （同一个镜头事件在同一毫秒跑两遍），那几乎总是手误，而不是想要的效果。
    final seenEvents:Map<String, Bool> = [];

    function pushPsychEvents(list:Null<Array<PsychChartEvent>>):Void
    {
      if (list == null) return;

      for (event in list)
      {
        if (event == null || event.name == null || event.name.length == 0) continue;

        final key:String = '${event.time}|${event.name}|${event.value1}|${event.value2}';
        if (seenEvents.exists(key)) continue;
        seenEvents.set(key, true);

        result.push(new SongEventData(event.time, event.name, {value1: event.value1, value2: event.value2}));
      }
    }

    // 谱面自己的在前、共享文件的在后，两者最终按时间排序，顺序对结果没有影响。
    pushPsychEvents(songData.song.events);
    pushPsychEvents(externalEvents);

    // `SongEventRegistry.queryEvents()` walks the list once and stops at the first event which is
    // still in the future, so the events have to be in time order.
    result.sort(function(a:SongEventData, b:SongEventData):Int
    {
      if (a.time == b.time) return 0;
      return a.time < b.time ? -1 : 1;
    });

    return result;
  }

  /**
   * 把 `events.json` 里读出来的 Psych 事件转成编辑器的 `SongEventData`。
   *
   * 给事件 JSON 对话框用：写回文件后必须让时间轴立刻跟上，而重新走一遍
   * `importSong()` 会把难度、元数据、滚动速度全部重置 —— 作者只是在文本框里
   * 改了个 value2，不该丢掉其它没保存的编辑状态。
   *
   * 转换规则和 `rebuildEventData()` 里那条 `pushPsychEvents()` **完全一致**
   * （同一套去重 key、同一个 `{value1, value2}` 形状），否则「打开时读到的事件」
   * 和「手改 json 后刷新出来的事件」会有细微差别。
   */
  public static function convertPsychEvents(?events:Null<Array<PsychChartEvent>>):Array<SongEventData>
  {
    final result:Array<SongEventData> = [];
    final seen:Map<String, Bool> = [];

    if (events != null)
    {
      for (event in events)
      {
        if (event == null || event.name == null || event.name.length == 0) continue;

        final key:String = '${event.time}|${event.name}|${event.value1}|${event.value2}';
        if (seen.exists(key)) continue;
        seen.set(key, true);

        result.push(new SongEventData(event.time, event.name, {value1: event.value1, value2: event.value2}));
      }
    }

    result.sort(function(a:SongEventData, b:SongEventData):Int
    {
      if (a.time == b.time) return 0;
      return a.time < b.time ? -1 : 1;
    });

    return result;
  }

  /**
   * Port over time changes from FNF Legacy.
   * If a section contains a BPM change, it will be applied at the timestamp of the first note in that section.
   */
  static function rebuildTimeChanges(songData:FNFLegacyData):Array<SongTimeChange>
  {
    var result:Array<SongTimeChange> = [];

    result.push(new SongTimeChange(0, songData.song?.bpm ?? Constants.DEFAULT_BPM));

    var noteSections = [];
    switch (songData.song.notes)
    {
      case Left(notes):
        // All difficulties will use the one scroll speed.
        noteSections = notes;
      case Right(difficulties):
        if (difficulties.normal != null) noteSections = difficulties.normal;
        if (difficulties.hard != null) noteSections = difficulties.hard;
        if (difficulties.easy != null) noteSections = difficulties.easy;
    }

    if (noteSections == null || noteSections.length == 0) return result;

    for (noteSection in noteSections)
    {
      if (noteSection.changeBPM ?? false)
      {
        var firstNote:LegacyNote = noteSection.sectionNotes[0];
        if (firstNote != null) result.push(new SongTimeChange(firstNote.time, noteSection.bpm ?? Constants.DEFAULT_BPM));
      }
    }

    return result;
  }

  static final STRUMLINE_SIZE = 4;

  /**
   * Whether these sections already carry the must-hit side in the note lane (Psych 1.0+ format
   * stamp). Psych's `Song.convert` normalizes every older chart into that shape before play, so
   * `psych_v1` is the only spelling where lanes 0-3 are the player's unconditionally.
   */
  static function lanesFoldedByPsych(songData:FNFLegacyData):Bool
  {
    var format:Null<String> = songData.song?.format;
    return ChartEngine.resolveLanesFolded(format != null && format.startsWith('psych_v1'));
  }

  static function migrateNoteSections(input:Array<LegacyNoteSection>, lanesFolded:Bool):Array<SongNoteData>
  {
    var result:Array<SongNoteData> = [];

    for (section in input)
    {
      var mustHitSection = section.mustHitSection ?? false;
      for (note in section.sectionNotes)
      {
        // Handle the dumb logic for mustHitSection.
        var noteData = note.data;
        if (noteData < 0) continue; // Exclude Psych event notes.
        if (noteData > (STRUMLINE_SIZE * 2)) noteData = noteData % (2 * STRUMLINE_SIZE); // Handle other engine event notes.

        // Flip notes if mustHitSection is FALSE (not true lol) - vanilla semantics, where lanes
        // 0-3 belong to whichever side `mustHitSection` points at. Psych 1.0+ charts ship the
        // side folded into the lane already (0-3 = player, 4-7 = opponent), so flipping those
        // would swap every player and opponent note in sections with `mustHitSection: false`.
        if (!lanesFolded && !mustHitSection)
        {
          if (noteData >= STRUMLINE_SIZE)
          {
            noteData -= STRUMLINE_SIZE;
          }
          else
          {
            noteData += STRUMLINE_SIZE;
          }
        }

        // Psych's built-in type names do not match V-Slice's kind ids. Map the ones which have a
        // direct equivalent so the engine's own behavior (skipping sing animations) applies;
        // `Hurt Note` keeps its name and is handled in `PlayState.goodNoteHit`.
        var noteKind:String = note.getKind();
        if (noteKind == 'No Animation') noteKind = 'noanim';

        result.push(new SongNoteData(note.time, noteData, note.length, noteKind));
      }
    }

    return result;
  }
}
