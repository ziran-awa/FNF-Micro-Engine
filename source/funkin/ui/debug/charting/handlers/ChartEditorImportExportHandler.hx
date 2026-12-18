package funkin.ui.debug.charting.handlers;

#if FEATURE_CHART_EDITOR
import funkin.data.song.SongNoteDataUtils;
import funkin.ui.debug.charting.components.ChartEditorNoteSprite;
import funkin.util.VersionUtil;
import funkin.util.DateUtil;
import haxe.io.Path;
import funkin.util.SortUtil;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import haxe.io.Bytes;
import funkin.play.song.Song;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongRegistry;
import funkin.data.song.importer.ChartManifestData;
import funkin.data.song.importer.PsychChartIO;
import funkin.data.song.importer.PsychChartIO.PsychImportResult;
import funkin.Paths;
import funkin.modding.PsychModHandler;
import funkin.modding.PsychModHandler.PsychSong;
import funkin.ui.debug.charting.handlers.ChartEditorAudioHandler;
import funkin.util.Constants;
import thx.semver.Version as SemverVersion;

/**
 * Contains functions for importing, loading, saving, and exporting charts.
 */
@:nullSafety
@:access(funkin.ui.debug.charting.ChartEditorState)
class ChartEditorImportExportHandler
{
  public static final BACKUPS_PATH:String = './backups/charts/';

  /**
   * 从已安装的 Psych 模组里直接打开一首歌（全部难度一起读进来）。
   *
   * 和 `loadSongAsTemplate` 的区别：
   * - 数据来自 mod 目录里的 Psych 谱面，不经过 `SongRegistry`（那边只认 V-Slice 的歌）；
   * - 记住来源（`ChartEditorState.psychChartSource`），之后「保存」会写回原文件的每个难度，
   *   而不是导出一个新的 .fnfc。
   */
  public static function loadPsychSong(state:ChartEditorState, song:PsychSong, allowEmpty:Bool = false):Void
  {
    trace('===============START (psych)');

    final result:Null<PsychImportResult> = PsychChartIO.importSong(song);
    if (result == null)
    {
      state.error('打开失败', '读不到《${song.name}》的任何难度谱面。');
      return;
    }

    // 读到了文件但一个音符都没有时，明确说出来。
    //
    // 以前这种情况会照常打开编辑器 —— 空白网格，没有任何提示，看起来就是「音符丢失」。
    // 真正的原因可能是谱面解析失败、难度名对不上、或者文件本身是空的，这几种在界面上的
    // 表现完全一样，所以必须把判定结果摆出来，用户才知道下一步该看哪里。
    var totalNotes:Int = 0;
    for (key => notes in result.chartData.notes)
      totalNotes += notes.length;

    if (totalNotes == 0 && !allowEmpty)
    {
      state.error('打开失败', '《${song.name}》的谱面文件读到了，但**没有解析出任何音符**。\n'
        + '文件：${song.charts.length > 0 ? song.charts[0].path : "(未知)"}\n'
        + '这通常意味着谱面的字段结构和引擎预期的不一致（见控制台 [PsychChartIO] 那行诊断）。');
      return;
    }

    loadSong(state, [Constants.DEFAULT_VARIATION => result.metadata], [Constants.DEFAULT_VARIATION => result.chartData]);
    state.sortChartData();

    state.psychChartSource = song;
    // 不是 .fnfc，没有工作文件路径；否则「保存」会试图覆盖一个不存在的压缩包。
    state.currentWorkingFilePath = null;

    // 歌曲级字段（`arrowSkin` / `gameOverChar` / …）：从原文件读进来，元数据面板里可编辑，
    // 保存时写回。以前这些字段完全没有入口，作者只能手改 JSON。
    state.psychExtraFields = result.extraFields;

    // Psych 谱面没有 `.fnfc` 工作路径，必须显式刷新「保存」菜单的可用状态和窗口标题。
    state.refreshPsychSaveState();

    // ★ `currentSongId` 读的是 manifest，而 `loadSong()` 在没传 manifest 时会**用显示名现造一个**
    //   （"Show Time!" → `show-time`）。名字和谱面目录碰巧一致时看不出问题，不一致时：
    //   playtest 里 `Song` 的 id 就是错的 ⇒ 音频按错误的 id 去找 ⇒ 没声音；
    //   Lua 编辑器也按这个 id 列脚本 ⇒ 列不出本曲脚本。
    //   这里直接钉成 Psych 的 song id（= 谱面目录的 slug），三处一起对齐。
    state.songManifestData = new ChartManifestData(song.id);

    // 事件下拉默认停在 V-Slice 的 `FocusCamera` —— Psych 谱面里没有这个 id，作者一进来看到的
    // 是一份对不上的表单。让它跟着谱面里第一条事件走（没有事件就用 Psych 最常见的镜头事件），
    // 这样「选中事件 → 右边面板」和「新画一个事件」用的都是 Psych 的写法。
    final psychEvents:Array<SongEventData> = result.chartData.events;
    state.eventKindToPlace = (psychEvents.length > 0 && psychEvents[0].eventKind != null) ? psychEvents[0].eventKind : 'Camera Follow Pos';

    loadPsychSongAudio(state, song, result.metadata);

    state.switchToCurrentInstrumental();
    state.postLoadInstrumental();
    state.refreshToolbox(ChartEditorState.CHART_EDITOR_TOOLBOX_METADATA_LAYOUT);

    state.success('已打开', '${song.name}（${song.modFolder}，${song.charts.length} 个难度）');

    // Psych 谱面的自定义箭头皮肤：并进编辑器的音符帧集合，让时间轴直接显示模组的箭头。
    //
    // 走的是「**追加**帧 + 独立动画名」的路子，不是 `PsychNoteSkins.applyToNote()` ——
    // 后者会把整个 `frames` 换掉，编辑器的 `tap<方向><样式>` 命名就找不到动画，
    // 音符会冻在 atlas 第一帧（一张受体图）。
    // 读不出来或缺帧时静默退回默认皮肤（`resolveNoteStyleId()` 里判空）。
    final arrowSkin:Null<String> = result.extraFields?.get('arrowSkin');
    ChartEditorNoteSprite.setPsychArrowSkin(arrowSkin);

    final arrowSkinKey:Null<String> = ChartEditorNoteSprite.getPsychArrowSkinKey();
    if (arrowSkinKey != null)
    {
      // 生效了：时间轴上的音符要按新皮肤重建一次。
      state.noteDisplayDirty = true;
      state.notePreviewDirty = true;
    }
    else if (arrowSkin != null && arrowSkin.length > 0)
    {
      // 只提醒「谱面写了但编辑器认不出来」—— 正常生效时不用打扰作者。
      // 具体原因由 `ensurePsychArrowSkin()` 记下来（图集格式 / 缺帧 / 加载异常）。
      final why:String = ChartEditorNoteSprite.getPsychArrowSkinProblem() ?? '原因未知';
      state.warning('箭头皮肤', '谱面的箭头皮肤「$arrowSkin」在编辑器里用不了：$why。\n时间轴继续显示默认箭头，保存不受影响。');
    }

    trace('===============END (psych)');
  }

  /**
   * 把 Psych 歌的伴奏/人声从 mod 目录读进编辑器。
   *
   * Psych 的音频不在 `Assets` 里（`Paths.inst()` 只认 V-Slice 的 `songs/<id>/Inst`），
   * 所以必须走 `Paths.psychSongAudioPath()` 拿到磁盘路径再 `loadInstFromPath`。
   * 少了这一步，编辑器里那首歌长度只有 1 秒、波形是空的，等于没法排谱。
   */
  static function loadPsychSongAudio(state:ChartEditorState, song:PsychSong, metadata:SongMetadata):Void
  {
    ChartEditorAudioHandler.wipeInstrumentalData(state);
    ChartEditorAudioHandler.wipeVocalData(state);

    final instPath:Null<String> = Paths.psychSongAudioPath(song.id, 'Inst');
    if (instPath == null)
    {
      state.warning('缺少伴奏', '在 ${song.modFolder} 里没找到《${song.name}》的 Inst.ogg，时间轴会是空的。');
      return;
    }

    ChartEditorAudioHandler.loadInstFromPath(state, new Path(instPath), '', true);

    final playerId:Null<String> = metadata.playData.characters.player;
    final opponentId:Null<String> = metadata.playData.characters.opponent;

    // 人声文件名**不等于角色 ID**。`source-p` 两条轨固定叫 `Voices-Player.ogg` /
    // `Voices-Opponent.ogg`（`PlayState.hx:1296` 的 `Paths.voices(song, dad.vocalsFile ?? 'Opponent')`），
    // 角色 JSON 可以用 `vocals_file` 改写后缀。而这里的角色 ID 是 `psych:<mod>/<name>` 这种带
    // 斜杠的注册名，拿去拼文件名不仅拼不出来，还会被 `findSongAudioPath` 当成非法文件名直接拒掉
    // —— 表现就是「伴奏有、人声一直没有」。
    //
    // 所以按 Psych 的顺序来：先 `vocals_file`，再 `Player` / `Opponent`，最后共用 `Voices`。
    var found:Bool = false;

    final tracks:Array<{role:String, charId:Null<String>}> = [
      {role: 'Player', charId: playerId},
      {role: 'Opponent', charId: opponentId}
    ];

    for (track in tracks)
    {
      final suffixes:Array<String> = [];
      final custom:Null<String> = track.charId == null ? null : PsychModHandler.readPsychCharacterVocalsFile(track.charId, song.modFolder);
      if (custom != null && custom.length > 0) suffixes.push(custom);
      if (!suffixes.contains(track.role)) suffixes.push(track.role);

      for (suffix in suffixes)
      {
        final voicePath:Null<String> = Paths.psychSongAudioPath(song.id, 'Voices-$suffix');
        if (voicePath == null) continue;

        ChartEditorAudioHandler.loadVocalsFromPath(state, new Path(voicePath), track.charId ?? track.role.toLowerCase(), '');
        found = true;
        break;
      }
    }

    if (!found)
    {
      final single:Null<String> = Paths.psychSongAudioPath(song.id, 'Voices');
      if (single != null) ChartEditorAudioHandler.loadVocalsFromPath(state, new Path(single), playerId ?? 'bf', '');
    }
  }

  /**
   * Fetch's a song's existing chart and audio and loads it, replacing the current song.
   */
  public static function loadSongAsTemplate(state:ChartEditorState, songId:String, targetSongDifficulty:String = null, targetSongVariation:String = null):Void
  {
    trace('===============START');

    var song:Null<Song> = SongRegistry.instance.fetchEntry(songId, {variation: targetSongVariation});

    if (song == null) return;

    // Load the song metadata.
    var rawSongMetadata:Array<SongMetadata> = song.getRawMetadata();
    var songMetadata:Map<String, SongMetadata> = [];
    var songChartData:Map<String, SongChartData> = [];

    for (metadata in rawSongMetadata)
    {
      if (metadata == null) continue;
      var variation = (metadata.variation == null || metadata.variation == '') ? Constants.DEFAULT_VARIATION : metadata.variation;

      // Clone to prevent modifying the original.
      var metadataClone:SongMetadata = metadata.clone();
      metadataClone.variation = variation;
      if (metadataClone != null) songMetadata.set(variation, metadataClone);

      var chartData:Null<SongChartData> = SongRegistry.instance.parseEntryChartData(songId, metadata.variation);
      if (chartData != null) songChartData.set(variation, chartData);
    }

    loadSong(state, songMetadata, songChartData, new ChartManifestData(songId));

    state.sortChartData();

    ChartEditorAudioHandler.wipeInstrumentalData(state);
    ChartEditorAudioHandler.wipeVocalData(state);

    for (variation in state.availableVariations)
    {
      if (variation == Constants.DEFAULT_VARIATION)
      {
        state.loadInstFromAsset(Paths.inst(songId));
      }
      else
      {
        state.loadInstFromAsset(Paths.inst(songId, '-$variation'), variation);
      }

      for (difficultyId in song.listDifficulties(variation, true, true))
      {
        var diff:Null<SongDifficulty> = song.getDifficulty(difficultyId, variation);
        if (diff == null) continue;

        var instId:String = diff.variation == Constants.DEFAULT_VARIATION ? '' : diff.variation;

        var playerVoiceList:Array<String> = diff.buildPlayerVoiceList(); // SongDifficulty accounts for variation already.
        for (voice in playerVoiceList)
        {
          state.loadVocalsFromAsset(voice, diff.characters.player, instId);
        }

        var opponentVoiceList:Array<String> = diff.buildOpponentVoiceList();
        for (voice in opponentVoiceList)
        {
          state.loadVocalsFromAsset(voice, diff.characters.opponent, instId);
        }

        if (playerVoiceList.length == 0 && opponentVoiceList.length == 0) // Legacy support...
        {
          var suffix:String = (instId != null && instId != '' && instId != 'default') ? '-$instId' : '';
          var voiceFile = Paths.voices(diff.song.id, suffix);
          if (Assets.exists(voiceFile))
          {
            state.loadVocalsFromAsset(voiceFile, diff.characters.player, instId);
            state.audioVocalTrackGroup.legacyVoiceSystem = true;
            state.audioVocalTrackGroup.legacyVoiceUsesPlayer = true;
          }
        }

        // Set the difficulty of the song if one was passed in the params, and it isn't the default
        if (targetSongDifficulty != null
          && targetSongDifficulty != state.selectedDifficulty
          && targetSongDifficulty == diff.difficulty) state.selectedDifficulty = targetSongDifficulty;
        // Set the variation of the song if one was passed in the params, and it isn't the default
        if (targetSongVariation != null
          && targetSongVariation != state.selectedVariation
          && targetSongVariation == diff.variation) state.selectedVariation = targetSongVariation;
      }
    }

    state.isHaxeUIDialogOpen = false;
    state.currentWorkingFilePath = null; // New file, so no path.
    state.switchToCurrentInstrumental();

    state.postLoadInstrumental();

    state.refreshToolbox(ChartEditorState.CHART_EDITOR_TOOLBOX_METADATA_LAYOUT);

    // Actually state the correct variation loaded
    for (metadata in rawSongMetadata)
    {
      if (metadata.variation == state.selectedVariation) state.success('完成', '加载歌曲 (${metadata.songName})');
    }

    trace('===============END');
  }

  /**
   * Loads a chart from parsed song metadata and chart data into the editor.
   * @param newSongMetadata The song metadata to load.
   * @param newSongChartData The song chart data to load.
   */
  public static function loadSong(state:ChartEditorState, newSongMetadata:Map<String, SongMetadata>, newSongChartData:Map<String, SongChartData>,
      ?newSongManifestData:ChartManifestData):Void
  {
    // 普通（非 Psych）铺面加载时清掉上一首的来源，避免「保存」继续写回上一首 Psych 歌。
    // `loadPsychSong()` 会在调用本函数之后重新设置这两个字段。
    state.psychChartSource = null;
    state.psychExtraFields = new Map<String, String>();

    state.songMetadata = newSongMetadata;
    state.songChartData = newSongChartData;
    if (newSongManifestData != null)
    {
      state.songManifestData = newSongManifestData;
    }

    if (!state.songMetadata.exists(state.selectedVariation))
    {
      state.selectedVariation = Constants.DEFAULT_VARIATION;
    }
    // Use the first available difficulty as a fallback if the currently selected one cannot be found.
    if (state.availableDifficulties.indexOf(state.selectedDifficulty) < 0) state.selectedDifficulty = state.availableDifficulties[0];

    var delay:Float = 0.5;
    for (variation => chart in state.songChartData)
    {
      var metadata:SongMetadata = state.songMetadata[variation] ?? continue;
      var stackedNotesCount:Int = 0;
      var affectedDiffs:Array<String> = [];

      for (diff => notes in chart.notes)
      {
        if (!metadata.playData.difficulties.contains(diff)) continue;

        var count:Int = SongNoteDataUtils.listStackedNotes(notes, 0, false).length;

        if (count > 0)
        {
          affectedDiffs.push(diff.toTitleCase());
          stackedNotesCount += count;
        }
      }

      if (stackedNotesCount > 0)
      {
        // Difficulty names might be out of order due to how maps work
        affectedDiffs.sort(SortUtil.defaultsThenAlphabetically.bind(['Easy', 'Normal', 'Hard', 'Erect', 'Nightmare']));

        // Delay it so it doesn't overlap other notifications
        flixel.util.FlxTimer.wait(delay, () ->
        {
          state.warning('Stacked Notes Detected',
            'Found $stackedNotesCount stacked note(s) in \'${variation.toTitleCase()}\' variation, ' +
            'on ${affectedDiffs.joinPlural()} difficult${affectedDiffs.length > 1 ? 'ies' : 'y'}.');
        });
        delay *= 1.5;
      }
    }

    Conductor.instance.forceBPM(null); // Disable the forced BPM.
    Conductor.instance.instrumentalOffset = state.currentInstrumentalOffset; // Loads from the metadata.
    Conductor.instance.mapTimeChanges(state.currentSongMetadata.timeChanges);
    state.updateTimeSignature();

    state.notePreviewDirty = true;
    state.notePreviewViewportBoundsDirty = true;
    state.difficultySelectDirty = true;
    state.opponentPreviewDirty = true;
    state.playerPreviewDirty = true;

    // Remove instrumental and vocal tracks, they will be loaded next.
    if (state.audioInstTrack != null)
    {
      state.audioInstTrack.stop();
      state.audioInstTrack = null;
    }
    state.audioVocalTrackGroup.stop();
    state.audioVocalTrackGroup.clear();

    // Clear the undo and redo history
    state.undoHistory = [];
    state.redoHistory = [];
    state.commandHistoryDirty = true;
  }

  /**
   * Load a chart's metadata, chart data, and audio from an FNFC file path.
   * @param state
   * @param path
   * @return `null` on failure, `[]` on success, `[warnings]` on success with warnings.
   */
  public static function loadFromFNFCPath(state:ChartEditorState, path:String):Null<Array<String>>
  {
    var bytes:Null<Bytes> = FileUtil.readBytesFromPath(path);
    if (bytes == null) return null;

    trace('Loaded ${bytes.length} bytes from $path');

    var result:Null<Array<String>> = loadFromFNFC(state, bytes);
    if (result != null)
    {
      state.currentWorkingFilePath = path;
      state.saveDataDirty = false; // Just loaded file!
    }

    return result;
  }

  /**
   * Load a chart's metadata, chart data, and audio from an FNFC archive.
   * @param state
   * @param bytes
   * @param instId
   * @return `null` on failure, `[]` on success, `[warnings]` on success with warnings.
   */
  public static function loadFromFNFC(state:ChartEditorState, bytes:Bytes):Null<Array<String>>
  {
    var output:Array<String> = [];

    // TODO: Combine with code in FNFCUtil.hx

    // Read the ZIP/.FNFC file, and create a map of entries.
    var fileEntries:Array<haxe.zip.Entry> = FileUtil.readZIPFromBytes(bytes);
    var mappedFileEntries:Map<String, haxe.zip.Entry> = FileUtil.mapZIPEntriesByName(fileEntries);
    var manifestString:String = mappedFileEntries.get('manifest.json')?.data?.toString() ?? throw 'Could not locate manifest.';
    var manifest:ChartManifestData = ChartManifestData.deserialize(manifestString) ?? throw 'Could not read manifest.';

    var baseMetadataPath:String = manifest.getMetadataFileName();
    var baseMetadataString:String = mappedFileEntries.get(baseMetadataPath)?.data?.toString() ?? throw 'Could not locate metadata (default).';
    var baseMetadataVersion:SemverVersion = VersionUtil.getVersionFromJSON(baseMetadataString) ?? throw 'Could not read metadata version (default).';
    var baseMetadata:SongMetadata = SongRegistry.instance.parseEntryMetadataRawWithMigration(baseMetadataString, baseMetadataPath,
      baseMetadataVersion) ?? throw 'Could not read metadata (default).';

    var songMetadatas:Map<String, SongMetadata> = [];
    songMetadatas.set(Constants.DEFAULT_VARIATION, baseMetadata);

    var baseChartDataPath:String = manifest.getChartDataFileName();
    var baseChartDataString:String = mappedFileEntries.get(baseChartDataPath)?.data?.toString() ?? throw 'Could not locate chart data (default).';
    var baseChartDataVersion:SemverVersion = VersionUtil.getVersionFromJSON(baseChartDataString) ?? throw 'Could not read chart data version (default).';
    var baseChartData:SongChartData = SongRegistry.instance.parseEntryChartDataRawWithMigration(baseChartDataString, baseChartDataPath,
      baseChartDataVersion) ?? throw 'Could not read chart data (default).';

    var songChartDatas:Map<String, SongChartData> = [];
    songChartDatas.set(Constants.DEFAULT_VARIATION, baseChartData);

    var variationList:Array<String> = baseMetadata.playData.songVariations;

    for (variation in variationList)
    {
      var variMetadataPath:String = manifest.getMetadataFileName(variation);
      var variMetadataString:String = mappedFileEntries.get(variMetadataPath)?.data?.toString() ?? throw 'Could not locate metadata ($variation).';
      var variMetadataVersion:SemverVersion = VersionUtil.getVersionFromJSON(variMetadataString) ?? throw 'Could not read metadata ($variation) version.';
      var variMetadata:SongMetadata = SongRegistry.instance.parseEntryMetadataRawWithMigration(variMetadataString, variMetadataPath, variMetadataVersion,
        variation) ?? throw 'Could not read metadata ($variation).';

      songMetadatas.set(variation, variMetadata);

      var variChartDataPath:String = manifest.getChartDataFileName(variation);
      var variChartDataString:String = mappedFileEntries.get(variChartDataPath)?.data?.toString() ?? throw 'Could not locate chart data ($variation).';
      var variChartDataVersion:SemverVersion = VersionUtil.getVersionFromJSON(variChartDataString) ?? throw 'Could not read chart data version ($variation).';
      var variChartData:SongChartData = SongRegistry.instance.parseEntryChartDataRawWithMigration(variChartDataString, variChartDataPath,
        variChartDataVersion, variation) ?? throw 'Could not read chart data ($variation).';
      songChartDatas.set(variation, variChartData);
    }
    loadSong(state, songMetadatas, songChartDatas, manifest);

    state.sortChartData();

    ChartEditorAudioHandler.wipeInstrumentalData(state);
    ChartEditorAudioHandler.wipeVocalData(state);

    // Load instrumentals
    for (variation in state.availableVariations)
    {
      var variMetadata:Null<SongMetadata> = songMetadatas.get(variation);
      if (variMetadata == null) continue;

      var instId:String = variMetadata?.playData?.characters?.instrumental ?? '';

      var instFileName:String = manifest.getInstFileName(instId);
      var instFileBytes:Bytes = mappedFileEntries.get(instFileName)?.data ?? throw 'Could not locate instrumental ($instFileName).';
      if (!ChartEditorAudioHandler.loadInstFromBytes(state, instFileBytes, instId)) throw 'Could not load instrumental ($instFileName).';

      var playerCharId:String = variMetadata?.playData?.characters?.player ?? Constants.DEFAULT_CHARACTER;
      var playerVoiceList:Array<String> = variMetadata?.playData.characters?.playerVocals ?? [playerCharId];
      for (voice in playerVoiceList)
      {
        var playerVocalsFileName:String = manifest.getVocalsFileName(voice, variation);
        var playerVocalsFileBytes:Null<Bytes> = mappedFileEntries.get(playerVocalsFileName)?.data;
        if (playerVocalsFileBytes == null)
        {
          output.push('Could not find vocals ($playerVocalsFileName).');
          // throw 'Could not find vocals ($playerVocalsFileName).';
        }
        else if (!ChartEditorAudioHandler.loadVocalsFromBytes(state, playerVocalsFileBytes, voice, instId))
        {
          output.push('Could not parse vocals ($playerCharId).');
          // throw 'Could not parse vocals ($playerCharId).';
        }
      }

      var opponentCharId:Null<String> = variMetadata?.playData?.characters?.opponent ?? "dad";
      var opponentVoiceList:Array<String> = variMetadata?.playData.characters?.opponentVocals ?? [opponentCharId];
      for (voice in opponentVoiceList)
      {
        var opponentVocalsFileName:String = manifest.getVocalsFileName(voice, variation);
        var opponentVocalsFileBytes:Null<Bytes> = mappedFileEntries.get(opponentVocalsFileName)?.data;
        if (opponentVocalsFileBytes == null)
        {
          output.push('Could not find vocals ($opponentVocalsFileName).');
        }
        else if (!ChartEditorAudioHandler.loadVocalsFromBytes(state, opponentVocalsFileBytes, voice, instId))
        {
          output.push('Could not parse vocals ($opponentCharId).');
        }
      }
    }

    // Apply chart data.
    trace(songMetadatas);
    trace(songChartDatas);

    state.switchToCurrentInstrumental();
    state.postLoadInstrumental();
    state.refreshToolbox(ChartEditorState.CHART_EDITOR_TOOLBOX_METADATA_LAYOUT);

    return output;
  }

  /**
   * Evaluates the list of backups,
   * @return The file path to the latest chart backup, or null if no backups exist.
   */
  public static function getLatestBackupPath():Null<String>
  {
    #if sys
    FileUtil.createDirIfNotExists(BACKUPS_PATH);

    var files:Array<String> = sys.FileSystem.readDirectory(BACKUPS_PATH);
    // Filter to only the backups for the chart editor
    files = files.filter((file:String) ->
    {
      return file.endsWith(Constants.EXT_CHART);
    });
    if (files.length == 0) return null; // No backups.
    if (files.length == 1) return haxe.io.Path.join([BACKUPS_PATH, files[0]]);

    // Get the stats for each file so we can compare timestamps.
    // Sort the list of files by their timestamp (newest first)
    files.sort((a:String, b:String) ->
    {
      var aStat:sys.FileStat = sys.FileSystem.stat(haxe.io.Path.join([BACKUPS_PATH, a]));
      var bStat:sys.FileStat = sys.FileSystem.stat(haxe.io.Path.join([BACKUPS_PATH, b]));
      return aStat.mtime.getTime() < bStat.mtime.getTime() ? 1 : -1;
    });

    trace('Sorted backup files: ${files}');

    // The first file in the list is the latest backup.
    var latestBackupPath:String = files[0];

    return haxe.io.Path.join([BACKUPS_PATH, latestBackupPath]);
    #else
    return null;
    #end
  }

  /**
   * Retrieve the latest chart backup file, then return a string containing identifying info like the full filename and timestamp.
   * @return The formatted info.
   */
  public static function getLatestBackupInfo():Null<String>
  {
    #if sys
    var latestBackupPath:Null<String> = getLatestBackupPath();
    if (latestBackupPath == null) return null;

    var latestBackupName:String = haxe.io.Path.withoutDirectory(latestBackupPath);
    latestBackupName = haxe.io.Path.withoutExtension(latestBackupName);

    var stat = sys.FileSystem.stat(latestBackupPath);
    var sizeInMB = (stat.size / 1000000).round(3);

    return "Full Name: " + latestBackupName + "\nLast Modified: " + stat.mtime.toString() + "\nSize: " + sizeInMB + " MB";
    #else
    return null;
    #end
  }

  /**
   * @param force Whether to export without prompting. `false` will prompt the user for a location.
   * @param targetPath where to export if `force` is `true`. If `null`, will export to the `backups` folder.
   * @param onSaveCb Callback for when the file is saved.
   * @param onCancelCb Callback for when saving is cancelled.
   */
  public static function exportAllSongData(state:ChartEditorState, force:Bool = false, targetPath:Null<String>, ?onSaveCb:String->Void,
      ?onCancelCb:Void->Void):Void
  {
    var zipEntries:Array<haxe.zip.Entry> = [];

    var variations = state.availableVariations;

    if (state.currentSongMetadata.playData.difficulties.pushUnique(state.selectedDifficulty))
    {
      // Just in case the user deleted all or didn't add a difficulty
      state.difficultySelectDirty = true;
    }

    for (variation in variations)
    {
      var variationId:String = variation;
      if (variation == '' || variation == 'default' || variation == 'normal')
      {
        variationId = '';
      }

      if (variationId == '')
      {
        var variationMetadata:Null<SongMetadata> = state.songMetadata.get(variation);
        if (variationMetadata != null)
        {
          variationMetadata.version = funkin.data.song.SongRegistry.SONG_METADATA_VERSION;
          variationMetadata.generatedBy = funkin.data.song.SongRegistry.DEFAULT_GENERATEDBY;
          zipEntries.push(FileUtil.makeZIPEntry('${state.currentSongId}-metadata.json', variationMetadata.serialize()));
        }
        var variationChart:Null<SongChartData> = state.songChartData.get(variation);
        if (variationChart != null)
        {
          variationChart.version = funkin.data.song.SongRegistry.SONG_CHART_DATA_VERSION;
          variationChart.generatedBy = funkin.data.song.SongRegistry.DEFAULT_GENERATEDBY;
          zipEntries.push(FileUtil.makeZIPEntry('${state.currentSongId}-chart.json', variationChart.serialize()));
        }
      }
      else
      {
        var variationMetadata:Null<SongMetadata> = state.songMetadata.get(variation);
        if (variationMetadata != null)
        {
          zipEntries.push(FileUtil.makeZIPEntry('${state.currentSongId}-metadata-$variationId.json', variationMetadata.serialize()));
        }
        var variationChart:Null<SongChartData> = state.songChartData.get(variation);
        if (variationChart != null)
        {
          variationChart.version = funkin.data.song.SongRegistry.SONG_CHART_DATA_VERSION;
          variationChart.generatedBy = funkin.data.song.SongRegistry.DEFAULT_GENERATEDBY;
          zipEntries.push(FileUtil.makeZIPEntry('${state.currentSongId}-chart-$variationId.json', variationChart.serialize()));
        }
      }
    }

    if (state.audioInstTrackData != null) zipEntries = zipEntries.concat(state.makeZIPEntriesFromInstrumentals());
    if (state.audioVocalTrackData != null) zipEntries = zipEntries.concat(state.makeZIPEntriesFromVocals());

    zipEntries.push(FileUtil.makeZIPEntry('manifest.json', state.songManifestData.serialize()));

    trace('Exporting ${zipEntries.length} files to ZIP...');

    if (force)
    {
      var targetMode:FileWriteMode = Force;
      if (targetPath == null)
      {
        // Force writing to a generic path (autosave or crash recovery)
        targetMode = Skip;
        if (state.currentSongId == '') state.currentSongName = 'New Chart'; // Hopefully no one notices this silliness
        targetPath = Path.join([BACKUPS_PATH, 'chart-editor-${state.currentSongId}-${DateUtil.generateTimestamp()}.${Constants.EXT_CHART}']);
        // We have to force write because the program will die before the save dialog is closed.
        trace('Force exporting to $targetPath...');
        try
        {
          FileUtil.saveFilesAsZIPToPath(zipEntries, targetPath, targetMode);
          // On success.
          if (onSaveCb != null) onSaveCb(targetPath);
        }
        catch (e)
        {
          // On failure.
          if (onCancelCb != null) onCancelCb();
        }
      }
      else
      {
        // Force write since we know what file the user wants to overwrite.
        trace('Force exporting to $targetPath...');
        try
        {
          // On success.
          FileUtil.saveFilesAsZIPToPath(zipEntries, targetPath, targetMode);
          state.saveDataDirty = false;
          if (onSaveCb != null) onSaveCb(targetPath);
        }
        catch (e)
        {
          // On failure.
          if (onCancelCb != null) onCancelCb();
        }
      }
    }
    else
    {
      // Prompt and save.
      var onSave:Array<String>->Void = function(paths:Array<String>)
      {
        if (paths.length != 1)
        {
          trace(' WARNING '.warning() + ' Could not get save path.');
          state.applyWindowTitle();
        }
        else
        {
          trace('Saved to "${paths[0]}"');
          state.currentWorkingFilePath = paths[0];
          state.applyWindowTitle();
          if (onSaveCb != null) onSaveCb(paths[0]);
        }
      };

      var onCancel:Void->Void = function()
      {
        trace('Export cancelled.');
        if (onCancelCb != null) onCancelCb();
      };

      trace('Exporting to user-defined location...');
      try
      {
        FileUtil.saveChartAsFNFC(zipEntries, onSave, onCancel, '${state.currentSongId}.${Constants.EXT_CHART}');
        state.saveDataDirty = false;
      }
      catch (e)
      {
      }
    }
  }
}
#end
