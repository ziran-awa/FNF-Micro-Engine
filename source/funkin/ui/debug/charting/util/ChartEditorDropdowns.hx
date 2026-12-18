package funkin.ui.debug.charting.util;

#if FEATURE_CHART_EDITOR
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.play.notes.notestyle.NoteStyle;
import funkin.data.song.SongData.SongTimeChange;
import funkin.play.event.SongEvent;
import funkin.data.stage.StageRegistry;
import funkin.data.character.CharacterData;
import haxe.ui.components.DropDown;
import funkin.play.stage.Stage;
import funkin.play.notes.notekind.NoteKind;
import funkin.play.notes.notekind.NoteKindManager;
import funkin.modding.psych.PsychNoteTypeCatalog;
import funkin.play.character.BaseCharacter.CharacterType;
import funkin.data.event.SongEventRegistry;
import funkin.data.character.CharacterData.CharacterDataParser;

/**
 * Functions for populating dropdowns based on game data.
 * These get used by both dialogs and toolboxes so they're in their own class to prevent "reaching over."
 */
@:nullSafety
@:access(funkin.ui.debug.charting.ChartEditorState)
class ChartEditorDropdowns
{
  /**
   * Populate a dropdown with a list of characters.
   */
  public static function populateDropdownWithCharacters(dropDown:DropDown, charType:CharacterType, startingCharId:String):DropDownEntry
  {
    dropDown.dataSource.clear();

    // TODO: Filter based on charType.
    var charIds:Array<String> = CharacterDataParser.listCharacterIds();

    var returnValue:DropDownEntry = switch (charType)
    {
      case BF: {id: "bf", text: "Boyfriend"};
      case DAD: {id: "dad", text: "Daddy Dearest"};
      default: {
          dropDown.dataSource.add({id: "none", text: ""});
          {id: "none", text: "None"};
        }
    }

    for (charId in charIds)
    {
      var character:Null<CharacterData> = CharacterDataParser.fetchCharacterData(charId);
      if (character == null) continue;

      var value = {id: charId, text: character.name};
      if (startingCharId == charId) returnValue = value;

      dropDown.dataSource.add(value);
    }

    dropDown.dataSource.sort('text', ASCENDING);

    return returnValue;
  }

  /**
   * Populate a dropdown with a list of stages.
   */
  public static function populateDropdownWithStages(dropDown:DropDown, startingStageId:String):DropDownEntry
  {
    dropDown.dataSource.clear();

    var stageIds:Array<String> = StageRegistry.instance.listEntryIds();

    var returnValue:DropDownEntry = {id: "mainStage", text: "Main Stage"};

    for (stageId in stageIds)
    {
      var stage:Null<Stage> = StageRegistry.instance.fetchEntry(stageId);
      if (stage == null) continue;

      var value = {id: stage.id, text: stage.stageName};
      if (startingStageId == stageId) returnValue = value;

      dropDown.dataSource.add(value);
    }

    dropDown.dataSource.sort('text', ASCENDING);

    return returnValue;
  }

  /**
   * Populate a dropdown with a list of time changes.
   */
  public static function populateDropdownWithTimeChanges(dropDown:DropDown, timeChanges:Array<SongTimeChange>, startingTimeChange:Int = 0):DropDownEntry
  {
    dropDown.dataSource.clear();

    var returnValue:DropDownEntry = {
      id: "0",
      text: '${timeChanges[0].timeStamp} ms : BPM: ${timeChanges[0].bpm} in ${timeChanges[0].timeSignatureNum}/${timeChanges[0].timeSignatureDen}'
    };

    for (index in 0...timeChanges.length)
    {
      var value = {
        id: '$index',
        text: '${timeChanges[index].timeStamp} ms : BPM: ${timeChanges[index].bpm} in ${timeChanges[index].timeSignatureNum}/${timeChanges[index].timeSignatureDen}'
      };
      if (startingTimeChange == index) returnValue = value;

      dropDown.dataSource.add(value);
    }

    dropDown.dataSource.sort('id', ASCENDING);

    return returnValue;
  }

  /**
   * Populate a dropdown with a list of song events.
   *
   * @param extraIds 额外要列出的 kind：Psych 引擎的事件名（它没有 `SongEvent` 类，所以不在
   *                `SongEventRegistry` 里）以及谱面里已经在用的自定义事件。缺了它们，
   *                事件工具箱选中 Psych 事件时会「kind 不在下拉里」直接抛异常。
   */
  public static function populateDropdownWithSongEvents(dropDown:DropDown, startingEventId:String,
      ?extraIds:Array<String>):DropDownEntry
  {
    dropDown.dataSource.clear();

    var returnValue:DropDownEntry = {id: "FocusCamera", text: "Focus Camera"};

    var songEvents:Array<SongEvent> = SongEventRegistry.listEvents();

    for (event in songEvents)
    {
      var value = {id: event.id, text: event.getTitle()};
      if (startingEventId == event.id) returnValue = value;
      dropDown.dataSource.add(value);
    }

    if (extraIds != null)
    {
      final seen:Map<String, Bool> = [];
      for (event in songEvents)
        seen.set(event.id, true);

      for (id in extraIds)
      {
        if (id == null || id.length == 0 || seen.exists(id)) continue;
        seen.set(id, true);

        var value = {id: id, text: id};
        if (startingEventId == id) returnValue = value;
        dropDown.dataSource.add(value);
      }
    }

    dropDown.dataSource.sort('text', ASCENDING);

    return returnValue;
  }

  /**
   * 只把传入的名字填进事件下拉（编辑 Psych 谱面时用）。
   *
   * Psych 的事件是一串字符串（`triggerEvent` 的 switch 认它），和 V-Slice 的
   * `SongEventRegistry` id 完全是两套。编辑 Psych 谱面时如果还列 V-Slice 的事件，
   * 作者选中它写进谱面，Psych 里既没有这个 case 也没有对应的 Lua，等于什么都没发生。
   * 所以这时候下拉**只**放 `PsychEventCatalog.extraNames()` 给的那批名字。
   *
   * @param names 已经排好、去重好的事件名（官方事件 + 模组自定义 + 谱面已有的 kind）。
   * @return 应当选中的那一项；`startingEventId` 不在 `names` 里时退回第一项。
   */
  public static function populateDropdownWithPsychEvents(dropDown:DropDown, startingEventId:Null<String>,
      names:Array<String>):DropDownEntry
  {
    dropDown.dataSource.clear();

    var returnValue:DropDownEntry = {id: '', text: ''};

    for (name in names)
    {
      if (name == null || name.length == 0) continue;

      final value:DropDownEntry = {id: name, text: name};
      dropDown.dataSource.add(value);

      if (returnValue.id == '') returnValue = value;
      if (startingEventId == name) returnValue = value;
    }

    dropDown.dataSource.sort('text', ASCENDING);

    return returnValue;
  }

  /**
   * 把一个 kind 追加进事件下拉（已经存在就返回它）。
   *
   * 给「谱面里有、但目录里没有」的 kind 兜底：模组可能拼错名字、可能从别的谱面粘贴过来一个
   * 本引擎不认识的事件。没有这条兜底，事件工具箱 `refresh()` 会抛异常，整块面板再也刷不出来。
   */
  public static function appendSongEventEntry(dropDown:DropDown, id:String):DropDownEntry
  {
    for (index in 0...dropDown.dataSource.size)
    {
      final entry:DropDownEntry = dropDown.dataSource.get(index);
      if (entry != null && entry.id == id) return entry;
    }

    final value:DropDownEntry = {id: id, text: id};
    dropDown.dataSource.add(value);
    return value;
  }

  /**
   * Given the ID of a dropdown element, find the corresponding entry in the dropdown's dataSource.
   */
  public static function findDropdownElement(id:String, dropDown:DropDown):Null<DropDownEntry>
  {
    // Attempt to find the entry.
    for (entryIndex in 0...dropDown.dataSource.size)
    {
      var entry = dropDown.dataSource.get(entryIndex);
      if (entry.id == id) return entry;
    }

    // Not found.
    return null;
  }

  /**
   * Populate a dropdown with a list of note styles.
   */
  public static function populateDropdownWithNoteStyles(dropDown:DropDown, startingStyleId:String):DropDownEntry
  {
    dropDown.dataSource.clear();

    var noteStyleIds:Array<String> = NoteStyleRegistry.instance.listEntryIds();

    var returnValue:DropDownEntry = {id: "funkin", text: "Funkin'"};

    for (noteStyleId in noteStyleIds)
    {
      var noteStyle:Null<NoteStyle> = NoteStyleRegistry.instance.fetchEntry(noteStyleId);
      if (noteStyle == null) continue;

      // check if the note style has all necessary assets (strums, notes, holdNotes)
      if (noteStyle._data?.assets?.noteStrumline == null
        || noteStyle._data?.assets?.note == null
        || noteStyle._data?.assets?.holdNote == null)
      {
        continue;
      }

      var value = {id: noteStyleId, text: noteStyle.getName()};
      if (startingStyleId == noteStyleId) returnValue = value;

      dropDown.dataSource.add(value);
    }

    dropDown.dataSource.sort('text', ASCENDING);

    return returnValue;
  }

  /**
   * Populate the provided dropdown with the list of available note kinds.
   * @param dropDown The dropdown to populate
   * @param startingKindId The note kind to pre-select.
   * @return The dropdown entry for the pre-selected note kind.
   */
  public static function populateDropdownWithNoteKinds(dropDown:DropDown, startingKindId:String):DropDownEntry
  {
    dropDown.dataSource.clear();

    dropDown.dataSource.add({id: '', text: 'Default'});
    dropDown.dataSource.add({id: '~CUSTOM~', text: 'Custom'});

    // `NoteKindManager` 只认「引擎注册过的类型」：V-Slice 内置 + Haxe 脚本类 +
    // `No Animation` / `Alt Animation`。Psych 模组的 `custom_notetypes/<名字>.lua`
    // 运行时由 Lua 处理，注册表里没有，所以必须由 `PsychNoteTypeCatalog` 补进来，
    // 否则作者在自己的模组歌里根本选不到自己的音符类型。
    final noteKinds:Array<String> = PsychNoteTypeCatalog.allNames(NoteKindManager.listNoteKinds());

    for (noteKindId in noteKinds)
    {
      dropDown.dataSource.add(lookupNoteKind(noteKindId));
    }

    dropDown.dataSource.sort('id', ASCENDING);

    return lookupNoteKind(startingKindId);
  }

  /**
   * Generates the dropdown entry for the provided note kind ID.
   * @param noteKindId The note kind ID
   * @return The dropdown entry
   */
  public static function lookupNoteKind(noteKindId:Null<String>):DropDownEntry
  {
    if (noteKindId == null) return lookupNoteKind('');
    if (noteKindId == '') return {id: '', text: 'Default'};

    var noteKind:Null<NoteKind> = NoteKindManager.getNoteKind(noteKindId);
    if (noteKind != null) return {id: noteKindId ?? 'unknown', text: (noteKind.description ?? noteKindId) ?? 'unknown'};

    // ★ 未注册的类型（Psych 模组的 `custom_notetypes/<名字>.lua`）**原样返回**，
    // 不能退成 `~CUSTOM~`。
    //
    // 旧行为是返回哨兵值 `{id: '~CUSTOM~', text: 'Custom'}`：打开一份用了自定义音符类型的
    // Psych 谱面时下拉会把它回显成「Custom」，作者随后一动下拉，`noteKindToPlace` 就变成
    // 哨兵值，谱面里的类型名被静默覆盖 —— 数据坏掉而没有任何提示。
    // 原样返回后，这一项在下拉里可选、可保持，名字不会丢。
    final label:String = PsychNoteTypeCatalog.describe(noteKindId) ?? noteKindId;
    return {id: noteKindId ?? 'unknown', text: label};
  }

  /**
   * Populate a dropdown with a list of song variations.
   */
  public static function populateDropdownWithVariations(dropDown:DropDown, state:ChartEditorState, includeNone:Bool = true):DropDownEntry
  {
    dropDown.dataSource.clear();

    var variationIds:Array<String> = state.availableVariations;

    if (includeNone)
    {
      dropDown.dataSource.add({id: "none", text: ""});
    }

    var returnValue:DropDownEntry = includeNone ? ({id: "none", text: ""}) : ({id: "default", text: "Default"});

    for (variationId in variationIds)
    {
      dropDown.dataSource.add({id: variationId, text: variationId.toTitleCase()});
    }

    dropDown.dataSource.sort('text', ASCENDING);

    return returnValue;
  }
}

/**
 * An entry in a dropdown.
 */
typedef DropDownEntry =
{
  id:String,
  text:String
};

#end
