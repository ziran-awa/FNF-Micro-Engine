package funkin.data.song.importer;

import haxe.ds.Either;

/**
 * A data structure representing a song in the old chart format.
 * This only works for charts compatible with Week 7, so you'll need a custom program
 * to handle importing charts from mods or other engines.
 */
class FNFLegacyData
{
  public var song:LegacySongData;
}

class LegacySongData
{
  public var player1:String; // Boyfriend
  public var player2:String; // Opponent
  @:optional
  public var player3:Null<String>;
  @:optional
  public var gfVersion:Null<String>;
  @:optional
  public var arrowSkin:Null<String>;

  @:jcustomparse(funkin.data.DataParse.eitherLegacyScrollSpeeds)
  public var speed:Either<Float, LegacyScrollSpeeds>;
  @:optional
  public var stageDefault:Null<String>;
  public var bpm:Float;

  /**
   * 歌曲作者。
   *
   * 官方谱面和大多数 Psych 谱面都没有这个字段（Psych 自己不显示曲师），但不少模组会把作者
   * 塞在 `song.artist` 里；有就直接当曲师用，没有就退回导入器的默认值。
   */
  @:optional
  public var artist:Null<String>;

  /**
   * {@link artist} 的别名，有些模组写成 `songArtist`。
   */
  @:optional
  public var songArtist:Null<String>;

  @:jcustomparse(funkin.data.DataParse.eitherLegacyNoteData)
  public var notes:Either<Array<LegacyNoteSection>, LegacyNoteData>;
  public var song:String; // Song name

  /**
   * The chart's events, as Psych Engine stores them.
   *
   * Psych packs one *or more* events into every timestamp, so the file holds
   * `[[strumTime, [[name, value1, value2], ...]], ...]` and `DataParse.psychEvents` flattens that
   * into one entry per event. Charts written by other tools simply omit the field.
   *
   * These events are what Psych mods drive their modcharts with (`Camera Follow Pos`, `Zoom
   * Camera`, and the `custom_events/<name>.lua` scripts a mod ships), and V-Slice's importer used
   * to drop the whole list.
   */
  @:optional
  @:jcustomparse(funkin.data.DataParse.psychEvents)
  public var events:Array<PsychChartEvent>;

  /**
   * The chart format stamp Psych 0.7+ writes (`psych_v1`, `psych_v1_convert`, ...). Vanilla and
   * older Psych charts have no field.
   *
   * Psych 1.0 folds the must-hit side into the note lane itself - 0-3 are ALWAYS the player's and
   * 4-7 always the opponent's (`Song.convert` normalizes older charts into that shape, and both
   * `PlayState` and `ChartingState` read `note[1] < 4` as "must press" with no `mustHitSection`
   * involved). The importer must not re-flip lanes by `mustHitSection` for these, or every
   * section with `mustHitSection: false` swaps the player's and opponent's charts.
   */
  @:optional
  public var format:Null<String>;

  public function new()
  {
  }

  /**
   * `"player3"` 这个键在谱面 JSON 里出现过吗（哪怕是 `null`）。
   *
   * JSON 反序列化把「写了 `"player3": null`」和「根本没有 player3 这个键」读成同一个 `null`,
   * 但两者含义相反：
   *
   * - 写了 null：作者明确不要 GF（Psych Chart Editor 导出时很常见）；
   * - 没有这个键：老谱面（原版 FNF 0.2.x 那一批），Psych 会兜成默认 `'gf'`。
   *
   * 这个标记由 {@link FNFLegacyImporter.parseLegacyDataRaw} 回原始 JSON 里查一次填上，
   * 不参与序列化（`@:jignored`，否则 Chart Editor 存回去会在谱面里多一个没人认的键）。
   */
  @:jignored
  @:optional
  public var hasPlayer3Field:Null<Bool>;

  public function toString():String
  {
    var notesStr:String = switch (notes)
    {
      case Left(sections): 'single difficulty w/ ${sections.length} sections';
      case Right(data):
        var difficultyCount:Int = 0;
        if (data.easy != null) difficultyCount++;
        if (data.normal != null) difficultyCount++;
        if (data.hard != null) difficultyCount++;
        '${difficultyCount} difficulties';
    };
    return 'LegacySongData($player1, $player2, $notesStr)';
  }
}

typedef LegacyScrollSpeeds =
{
  public var ?easy:Float;
  public var ?normal:Float;
  public var ?hard:Float;
};

/**
 * One custom event from a Psych Engine chart, already flattened out of the
 * `[strumTime, [[name, value1, value2], ...]]` nesting.
 *
 * `value1` / `value2` are strings because that is what Psych's Lua side receives: the chart editor
 * writes them as strings, and scripts compare or `tonumber()` them.
 */
typedef PsychChartEvent =
{
  /**
   * When the event fires, in milliseconds.
   */
  public var time:Float;

  /**
   * The event name, which is also the file name of its script in `custom_events/`.
   */
  public var name:String;

  public var value1:String;

  public var value2:String;
};

typedef LegacyNoteData =
{
  /**
   * The easy difficulty.
   */
  public var ?easy:Array<LegacyNoteSection>;

  /**
   * The normal difficulty.
   */
  public var ?normal:Array<LegacyNoteSection>;

  /**
   * The hard difficulty.
   */
  public var ?hard:Array<LegacyNoteSection>;
};

typedef LegacyNoteSection =
{
  /**
   * Whether the section is a must-hit section.
   * If true, 0-3 are boyfriends notes, 4-7 are opponents notes.
   * If false, 0-3 are opponents notes, 4-7 are boyfriends notes.
   */
  public var mustHitSection:Bool;

  /**
   * Array of note data:
   * - Direction
   * - Time (ms)
   * - Sustain Duration (ms)
   * - Note kind (true = "alt", or string)
   */
  public var sectionNotes:Array<LegacyNote>;

  /**
   * Whether the section belongs to Girlfriend.
   *
   * Psych aims the camera at her for the section (`PlayState.moveCameraSection`) and has her sing
   * the player's notes instead of Boyfriend (`swagNote.gfNote`). A stage that hides her
   * (`hide_girlfriend`) leaves Psych's `gf` null, and the section then behaves like any other.
   */
  public var ?gfSection:Bool;

  public var ?typeOfSection:Int;

  public var ?lengthInSteps:Int;

  // BPM changes
  public var ?changeBPM:Bool;
  public var ?bpm:Float;
}

/**
 * Notes in the old format are stored as an Array<Dynamic>
 * We use a custom parser to manage this.
 */
@:jcustomparse(funkin.data.DataParse.legacyNote)
class LegacyNote
{
  public var time:Float;
  public var data:Int;
  public var length:Float;
  public var alt:Bool;

  /**
   * The note's type, as a string.
   *
   * Old charts only had a boolean here (`true` meaning "alt"), but Psych Engine lets a note name
   * a custom type instead, and converted charts store that name in this position. It is kept
   * separately from `alt` so both spellings survive.
   */
  public var kind:String = '';

  public function new(time:Float, data:Int, ?length:Float, ?alt:Bool, ?kind:String)
  {
    this.time = time;
    this.data = data;

    this.length = length ?? 0.0;
    this.alt = alt ?? false;
    this.kind = kind ?? '';
  }

  public inline function getKind():String
  {
    if (this.kind != null && this.kind.length > 0) return this.kind;
    return this.alt ? 'alt' : '';
  }

  public function toString():String
  {
    return 'LegacyNote(${this.time}, ${this.data}, ${this.length}, ${this.alt}, ${this.kind})';
  }
}
