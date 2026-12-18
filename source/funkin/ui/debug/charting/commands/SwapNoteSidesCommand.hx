package funkin.ui.debug.charting.commands;

#if FEATURE_CHART_EDITOR
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongDataUtils;

/**
 * 把一组音符整体换到另一个声部（`swap`），或者给它们补上另一侧的双押（`duplicate`）。
 *
 * 对应 `source-p` 谱面编辑器 Edit 菜单里的 "Swap Section Notes" / "Double Section Notes"：
 * 玩家侧的音符移到对手侧、对手侧的移到玩家侧，时间/延音/种类都不变。
 *
 * 两种情况都走同一条命令，撤销才有正确的历史：
 * - `duplicate = false`：删掉原音符，加上换边后的副本；
 * - `duplicate = true`：保留原音符，只加上换边后的副本（另一侧同一时间点已有音符时跳过）。
 */
@:nullSafety
@:access(funkin.ui.debug.charting.ChartEditorState)
class SwapNoteSidesCommand implements ChartEditorCommand
{
  /** 操作前就存在的音符（撤销时要还回去）。 */
  var originalNotes:Array<SongNoteData> = [];

  /** 操作后新增的音符（撤销时要删掉）。 */
  var addedNotes:Array<SongNoteData> = [];

  /** `true` = 双押（保留原音符），`false` = 换声部（移走原音符）。 */
  var duplicate:Bool = false;

  public function new(notes:Array<SongNoteData>, duplicate:Bool = false)
  {
    this.duplicate = duplicate;

    originalNotes = notes;
    addedNotes = buildOppositeSideNotes(notes, duplicate);
  }

  /**
   * 生成「另一侧」的音符。
   *
   * @param notes 源音符。
   * @param skipExisting 是否跳过目标位置上已经存在的音符（双押时用，避免叠出重复音符）。
   */
  static function buildOppositeSideNotes(notes:Array<SongNoteData>, skipExisting:Bool):Array<SongNoteData>
  {
    final result:Array<SongNoteData> = [];
    final strumlines:Int = ChartEditorState.STRUMLINE_SIZE;

    for (note in notes)
    {
      if (note == null) continue;

      final swapped:SongNoteData = note.clone();
      // `clone()` 只做浅拷贝，`params` 还是会和原音符共用同一个数组 —— 改一个会连着改另一个。
      if (note.params != null) swapped.params = ChartEditorState.cloneNoteParams(note.params);
      swapped.data = (note.data + strumlines) % (strumlines * 2);

      if (skipExisting)
      {
        var exists:Bool = false;
        for (other in notes)
        {
          if (other != null && other != note && other.data == swapped.data && Math.abs(other.time - swapped.time) < 0.5)
          {
            exists = true;
            break;
          }
        }
        if (exists) continue;
      }

      result.push(swapped);
    }

    return result;
  }

  public function execute(state:ChartEditorState):Void
  {
    if (!duplicate) state.currentSongChartNoteData = SongDataUtils.subtractNotes(state.currentSongChartNoteData, originalNotes);

    state.currentSongChartNoteData = state.currentSongChartNoteData.concat(addedNotes);

    state.currentNoteSelection = addedNotes;
    state.currentEventSelection = [];

    state.saveDataDirty = true;
    state.noteDisplayDirty = true;
    state.notePreviewDirty = true;
    state.editButtonsDirty = true;

    state.sortChartData();
  }

  public function undo(state:ChartEditorState):Void
  {
    state.currentSongChartNoteData = SongDataUtils.subtractNotes(state.currentSongChartNoteData, addedNotes);
    if (!duplicate) state.currentSongChartNoteData = state.currentSongChartNoteData.concat(originalNotes);

    state.currentNoteSelection = originalNotes;
    state.currentEventSelection = [];

    state.saveDataDirty = true;
    state.noteDisplayDirty = true;
    state.notePreviewDirty = true;
    state.editButtonsDirty = true;

    state.sortChartData();
  }

  public function shouldAddToHistory(state:ChartEditorState):Bool
  {
    return addedNotes.length > 0;
  }

  public function toString():String
  {
    final label:String = duplicate ? 'Double' : 'Swap';
    return '$label ${(originalNotes.length > 1) ? '${originalNotes.length} Notes' : 'Note'}';
  }
}
#end
