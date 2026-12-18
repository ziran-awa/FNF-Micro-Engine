package modformat;

/**
 * Chart format detection and conversion, with **no engine dependencies**.
 *
 * Everything here works on already-parsed JSON (`Dynamic`) and returns plain structures, so it can
 * be exercised outside the game (`tools/verify_formats.hx` runs it through `haxe --interp`). The
 * file IO, the mod scanning and the flixel types all live one level up, in
 * `funkin.modding.CodenameModHandler`.
 *
 * The rules are Codename Engine's own (`Chart.detectChartFormat` in
 * `source-codename/codename/funkin/backend/chart/Chart.hx`), because that engine is the only one of
 * the three that already reads all four formats:
 *
 * | format | how it is recognised | who writes it |
 * |---|---|---|
 * | `Codename` | `codenameChart: true`, or `strumLines` at the root | Codename's chart editor |
 * | `VSlice` | `version` **and** `scrollSpeed`, no `song` wrapper | V-Slice, and Codename's V-Slice import |
 * | `PsychV1` | `song.format` starts with `psych_v1` | Psych 0.7+ |
 * | `Legacy` | everything else | vanilla FNF, old Psych |
 *
 * `Legacy` needs no conversion: `FNFLegacyImporter` reads it directly, and round-tripping it would
 * only risk losing fields that nobody remembered to copy.
 */
class ChartFormats
{
  /** Steps per beat is fixed in the legacy format; it is what every converter assumes. */
  public static inline final STEPS_PER_BEAT:Int = 4;

  static inline final DEFAULT_BPM:Float = 100.0;
  static inline final DEFAULT_SPEED:Float = 2.0;
  static inline final DEFAULT_BEATS_PER_MEASURE:Int = 4;

  /**
   * Detect a chart's format.
   *
   * @param raw The parsed chart JSON.
   */
  public static function detect(raw:Dynamic):Format
  {
    if (raw == null) return Format.Legacy;

    var flag:Dynamic = Reflect.field(raw, 'codenameChart');
    if (flag == true || flag == 'true') return Format.Codename;

    if (Reflect.hasField(raw, 'version') && Reflect.hasField(raw, 'scrollSpeed') && !Reflect.hasField(raw, 'song'))
    {
      return Format.VSlice;
    }

    var inner:Dynamic = unwrapSong(raw);
    var format:Dynamic = Reflect.field(inner, 'format');
    if (format != null && Std.isOfType(format, String) && StringTools.startsWith(Std.string(format), 'psych_v1'))
    {
      return Format.PsychV1;
    }

    if (Reflect.hasField(raw, 'strumLines')) return Format.Codename;

    return Format.Legacy;
  }

  /**
   * Whether the chart has to be converted before `FNFLegacyImporter` can read it.
   */
  public static function needsConversion(raw:Dynamic):Bool
  {
    var format:Format = detect(raw);
    return format != Format.Legacy && format != Format.PsychV1;
  }

  /**
   * The `stage` a chart names, wherever that format keeps it.
   *
   * Legacy and Psych charts put it at `song.stage`; Codename puts it at the root; V-Slice keeps it
   * in the song's metadata (`playData.stage`), which the caller passes in as `meta`.
   *
   * @param raw The parsed chart JSON.
   * @param meta The song's `meta.json`, when the caller has one.
   */
  public static function stageOf(raw:Dynamic, ?meta:Dynamic = null):Null<String>
  {
    var direct:Null<String> = nonEmptyString(Reflect.field(raw, 'stage'));
    if (direct != null) return direct;

    var playData:Dynamic = Reflect.field(meta, 'playData');
    var fromMeta:Null<String> = nonEmptyString(Reflect.field(playData, 'stage'));
    if (fromMeta != null) return fromMeta;

    var inner:Dynamic = unwrapSong(raw);
    var fromSong:Null<String> = nonEmptyString(Reflect.field(inner, 'stage'));
    if (fromSong != null) return fromSong;

    // V-Slice also accepts a stage override inside the chart's own `meta` block.
    var chartMeta:Dynamic = Reflect.field(raw, 'meta');
    return nonEmptyString(Reflect.field(chartMeta, 'stage'));
  }

  /**
   * Convert a Codename or V-Slice chart into the legacy `SwagSong` object.
   *
   * @param raw The parsed chart JSON.
   * @param meta The song's `meta.json` (BPM, characters, stage), when available. V-Slice charts
   *             keep their BPM there instead of in the chart file.
   * @return The legacy song object (`{...}`), ready to be wrapped as `{"song": {...}}`, or `null`
   *         when the chart holds no usable notes.
   */
  public static function toLegacy(raw:Dynamic, ?meta:Dynamic = null):Null<Dynamic>
  {
    if (raw == null) return null;

    var format:Format = detect(raw);
    var doc:Dynamic = (format == Format.Codename || format == Format.VSlice) ? raw : unwrapSong(raw);

    // BPM and display name have three possible homes: Codename keeps them in the chart's own
    // `meta` block, V-Slice keeps them in the song's `meta.json` (passed in), and legacy charts put
    // them at the root. Checked in that order, because the first two are the specific ones.
    var chartMeta:Dynamic = Reflect.field(doc, 'meta');

    var bpm:Float = num(doc, 'bpm', num(chartMeta, 'bpm', num(meta, 'bpm', DEFAULT_BPM)));
    if (bpm <= 0) bpm = DEFAULT_BPM;

    var beatsPerMeasure:Int = Std.int(num(chartMeta, 'beatsPerMeasure',
      num(meta, 'beatsPerMeasure', num(doc, 'beatsPerMeasure', DEFAULT_BEATS_PER_MEASURE))));
    if (beatsPerMeasure <= 0) beatsPerMeasure = DEFAULT_BEATS_PER_MEASURE;

    var speed:Float = num(doc, 'speed', num(doc, 'scrollSpeed', num(meta, 'speed', DEFAULT_SPEED)));
    if (speed <= 0) speed = DEFAULT_SPEED;

    var songName:String = str(meta, 'name', str(chartMeta, 'name', str(doc, 'song', '')));
    if (songName.length == 0) songName = 'Song';

    var notes:Array<NoteEntry> = (format == Format.VSlice) ? collectVSliceNotes(doc) : collectCodenameNotes(doc);
    if (notes.length == 0) return null;

    var characters:Dynamic = Reflect.field(Reflect.field(meta, 'playData'), 'characters');

    // A Codename song keeps its cast in the chart, not in `meta.json`: every strum line carries its
    // own `characters` list, and `meta.json` has no `playData.characters` block at all. Reading only
    // the V-Slice location therefore dropped the mod's cast on the floor - every Codename song was
    // played by the base game's `bf` / `dad` / `gf`, and since the health icons come from those
    // characters, the mod's icons never showed up either.
    var fromChart:Null<ChartCharacters> = (format == Format.Codename) ? chartCharacters(doc) : null;

    var stage:Null<String> = stageOf(doc, meta);

    // 三个角色槽都算成明确字符串，`player3` 也一起写。
    //
    // `FNFLegacyImporter` 用 `player3` 判「这歌有没有 GF」（为空就是没有），而 V-Slice 的
    // `playData.characters.girlfriend` 恰好用空串表达同一件事。`str()` 会把空串兜成默认值，
    // 于是显式留空的女友位会变成 `'gf'`，凭空多出一个默认女友 —— 这里单独处理空串。
    var player:Null<String> = fromChart?.player;
    if (player == null) player = str(characters, 'player', 'bf');

    var opponent:Null<String> = fromChart?.opponent;
    if (opponent == null) opponent = str(characters, 'opponent', 'dad');

    var girlfriend:Null<String> = fromChart?.girlfriend;
    if (girlfriend == null)
    {
      var rawGirlfriend:Dynamic = (characters == null) ? null : Reflect.field(characters, 'girlfriend');
      // 字段缺失 ⇒ 老谱面，按默认 'gf'；字段存在但为空 ⇒ 作者明确不要 GF。
      girlfriend = (rawGirlfriend == null) ? 'gf' : Std.string(rawGirlfriend);
    }

    var legacy:Dynamic = {
      player1: player,
      player2: opponent,
      player3: girlfriend,
      gfVersion: girlfriend,
      speed: speed,
      bpm: bpm,
      song: songName,
      // `stage` is what `readStageFromChart` looks for, `stageDefault` is what
      // `FNFLegacyImporter.migrateMetadata` reads; both are written so either path works.
      stage: stage ?? '',
      stageDefault: stage ?? '',
      needsVoices: true,
      validScore: true,
      notes: buildSections(notes, bpm, beatsPerMeasure)
    };

    var events:Array<Dynamic> = collectEvents(doc);
    if (events.length > 0) Reflect.setField(legacy, 'events', events);

    return legacy;
  }

  /**
   * The cast a Codename chart assigns to each side.
   *
   * Codename has no `player1` / `player2` / `gfVersion` anywhere: its `PlayState` builds one
   * character per entry of `strumLines[i].characters`, taking the first one for the opponent
   * (`members[0]`), the player (`members[1]`) and Girlfriend (`members[2]`).
   *
   * The side is decided by `position` (`dad` / `boyfriend` / `girlfriend`, the stable name), then by
   * `type`, then by index. `type` alone is not enough: Codename reuses `type: 2` (ADDITIONAL) both
   * for the Girlfriend line and for extra all-CPU lines, and only the `position` string tells them
   * apart. A line listing several characters keeps the first, because this engine renders one
   * character per side.
   *
   * @param doc The chart root (after {@link unwrapSong}, which leaves a Codename chart untouched).
   * @return The three slots, each `null` when the chart does not name one.
   */
  public static function chartCharacters(doc:Dynamic):ChartCharacters
  {
    var player:Null<String> = null;
    var opponent:Null<String> = null;
    var girlfriend:Null<String> = null;

    var strumLines:Dynamic = Reflect.field(doc, 'strumLines');
    if (!Std.isOfType(strumLines, Array)) return {player: player, opponent: opponent, girlfriend: girlfriend};

    var index:Int = 0;
    for (line in (cast strumLines : Array<Dynamic>))
    {
      var name:Null<String> = line == null ? null : firstCharacterOf(line);
      if (name == null)
      {
        index++;
        continue;
      }

      var side:String = sideOf(line, index);
      switch (side)
      {
        case 'opponent':
          if (opponent == null) opponent = name;
        case 'player':
          if (player == null) player = name;
        case 'girlfriend':
          if (girlfriend == null) girlfriend = name;
        default:
      }

      index++;
    }

    return {player: player, opponent: opponent, girlfriend: girlfriend};
  }

  /**
   * The first non-empty entry of a strum line's `characters` array.
   */
  static function firstCharacterOf(line:Dynamic):Null<String>
  {
    var list:Dynamic = Reflect.field(line, 'characters');
    if (!Std.isOfType(list, Array)) return null;

    for (entry in (cast list : Array<Dynamic>))
    {
      var name:Null<String> = nonEmptyString(entry);
      if (name != null) return StringTools.trim(name);
    }

    return null;
  }

  /**
   * Which side a strum line plays on: `position` first, then `type`, then its index.
   */
  static function sideOf(line:Dynamic, index:Int):String
  {
    switch (str(line, 'position', '').toLowerCase())
    {
      case 'dad' | 'opponent' | 'player2':
        return 'opponent';
      case 'bf' | 'boyfriend' | 'player' | 'player1':
        return 'player';
      case 'gf' | 'girlfriend' | 'player3':
        return 'girlfriend';
      default:
    }

    switch (Std.int(num(line, 'type', -1)))
    {
      case 0:
        return 'opponent';
      case 1:
        return 'player';
      default:
    }

    return switch (index)
    {
      case 0: 'opponent';
      case 1: 'player';
      case 2: 'girlfriend';
      default: '';
    }
  }

  /**
   * Codename's chart: strum lines, each carrying notes with absolute times and a lane `id`.
   *
   * `ChartStrumLineType` decides the side: 0 = opponent, 1 = player, 2 = additional (always CPU,
   * so it is placed on the opponent's side too).
   */
  static function collectCodenameNotes(doc:Dynamic):Array<NoteEntry>
  {
    var result:Array<NoteEntry> = [];

    var strumLines:Dynamic = Reflect.field(doc, 'strumLines');
    if (!Std.isOfType(strumLines, Array)) return result;

    for (line in (cast strumLines : Array<Dynamic>))
    {
      if (line == null) continue;

      var isPlayer:Bool = Std.int(num(line, 'type', 0)) == 1;

      var notes:Dynamic = Reflect.field(line, 'notes');
      if (!Std.isOfType(notes, Array)) continue;

      for (note in (cast notes : Array<Dynamic>))
      {
        if (note == null) continue;

        var time:Float = num(note, 'time', -1);
        if (time < 0) continue;

        var lane:Int = Std.int(num(note, 'id', 0));
        lane = ((lane % 4) + 4) % 4;

        result.push({
          time: time,
          lane: isPlayer ? lane : lane + 4,
          length: Math.max(0, num(note, 'sLen', 0)),
          kind: ''
        });
      }
    }

    return result;
  }

  /**
   * V-Slice's chart: a flat note list where `d` already encodes the side (0-3 player, 4-7
   * opponent).
   */
  static function collectVSliceNotes(doc:Dynamic):Array<NoteEntry>
  {
    var result:Array<NoteEntry> = [];

    var notes:Dynamic = Reflect.field(doc, 'notes');
    if (!Std.isOfType(notes, Array)) return result;

    for (note in (cast notes : Array<Dynamic>))
    {
      if (note == null) continue;

      var time:Float = num(note, 't', -1);
      if (time < 0) continue;

      var lane:Int = Std.int(num(note, 'd', 0));
      lane = ((lane % 8) + 8) % 8;

      var kind:Dynamic = Reflect.field(note, 'k');

      result.push({
        time: time,
        lane: lane,
        length: Math.max(0, num(note, 'l', 0)),
        kind: Std.isOfType(kind, String) ? Std.string(kind) : ''
      });
    }

    return result;
  }

  /**
   * Chop notes into measures and emit legacy sections.
   *
   * Sections are not just bookkeeping: `PlayState` aims the camera by `mustHitSection`, so the flag
   * is decided per section from which side actually sings there, and the lanes are flipped when the
   * opponent owns the section - a legacy chart with `mustHitSection: false` reads lanes 0-3 as the
   * *opponent's*, so leaving player notes there would swap both charts.
   */
  static function buildSections(notes:Array<NoteEntry>, bpm:Float, beatsPerMeasure:Int):Array<Dynamic>
  {
    var stepMs:Float = 60000.0 / (bpm * STEPS_PER_BEAT);
    var sectionSteps:Int = STEPS_PER_BEAT * beatsPerMeasure;
    var sectionMs:Float = stepMs * sectionSteps;

    var buckets:Map<Int, Array<NoteEntry>> = [];
    var lastSection:Int = 0;

    for (note in notes)
    {
      var index:Int = Std.int(Math.max(0, note.time) / sectionMs);
      if (index < 0) index = 0;

      var bucket:Null<Array<NoteEntry>> = buckets.get(index);
      if (bucket == null)
      {
        bucket = [];
        buckets.set(index, bucket);
      }
      bucket.push(note);

      if (index > lastSection) lastSection = index;
    }

    var sections:Array<Dynamic> = [];

    for (i in 0...lastSection + 1)
    {
      var bucket:Null<Array<NoteEntry>> = buckets.get(i);

      var playerCount:Int = 0;
      var opponentCount:Int = 0;

      if (bucket != null)
      {
        for (note in bucket)
        {
          if (note.lane < 4) playerCount++;
          else opponentCount++;
        }
      }

      // A section with no notes keeps the player active, which is what the chart editors write.
      var mustHit:Bool = (playerCount >= opponentCount);

      var sectionNotes:Array<Dynamic> = [];
      if (bucket != null)
      {
        for (note in bucket)
        {
          var lane:Int = mustHit ? note.lane : (note.lane + 4) % 8;
          sectionNotes.push([note.time, lane, note.length, note.kind.length > 0 ? note.kind : null]);
        }
      }

      sections.push({
        mustHitSection: mustHit,
        sectionNotes: sectionNotes,
        typeOfSection: 0,
        lengthInSteps: sectionSteps,
        bpm: bpm,
        changeBPM: false
      });
    }

    return sections;
  }

  /**
   * Codename events as Psych's `[[time, [[name, value1, value2]]]]`.
   */
  static function collectEvents(doc:Dynamic):Array<Dynamic>
  {
    var result:Array<Dynamic> = [];

    var events:Dynamic = Reflect.field(doc, 'events');
    if (!Std.isOfType(events, Array)) return result;

    for (event in (cast events : Array<Dynamic>))
    {
      if (event == null) continue;

      var name:String = str(event, 'name', '');
      if (name.length == 0) continue;

      var time:Float = num(event, 'time', 0);
      var params:Dynamic = Reflect.field(event, 'params');

      var value1:String = '';
      var value2:String = '';

      if (Std.isOfType(params, Array))
      {
        var list:Array<Dynamic> = cast params;
        if (list.length > 0 && list[0] != null) value1 = Std.string(list[0]);
        if (list.length > 1 && list[1] != null) value2 = Std.string(list[1]);
      }

      result.push([time, [[name, value1, value2]]]);
    }

    return result;
  }

  /* ===================== helpers ===================== */

  /**
   * `{"song": {...}}` -> `{...}`, but only when `song` really is an object.
   *
   * Legacy charts use `song` for the song's *name*, and a string must not be mistaken for a
   * wrapper.
   */
  public static function unwrapSong(raw:Dynamic):Dynamic
  {
    if (raw == null) return null;

    var inner:Dynamic = Reflect.field(raw, 'song');
    if (inner == null) return raw;
    if (Std.isOfType(inner, String) || Std.isOfType(inner, Float) || Std.isOfType(inner, Int) || Std.isOfType(inner, Bool)) return raw;

    return inner;
  }

  static function nonEmptyString(value:Dynamic):Null<String>
  {
    if (value == null || !Std.isOfType(value, String)) return null;

    var text:String = Std.string(value);
    return text.length == 0 ? null : text;
  }

  static function num(source:Dynamic, name:String, fallback:Float):Float
  {
    if (source == null) return fallback;

    var value:Dynamic = Reflect.field(source, name);
    if (value == null) return fallback;

    if (Std.isOfType(value, Float) || Std.isOfType(value, Int)) return cast value;
    if (Std.isOfType(value, String))
    {
      var parsed:Null<Float> = Std.parseFloat(Std.string(value));
      if (parsed != null && !Math.isNaN(parsed)) return parsed;
    }

    return fallback;
  }

  static function str(source:Dynamic, name:String, fallback:String):String
  {
    if (source == null) return fallback;

    var value:Dynamic = Reflect.field(source, name);
    if (value == null) return fallback;

    var text:String = Std.string(value);
    return text.length == 0 ? fallback : text;
  }
}

/**
 * Which of the four chart formats a document uses.
 */
enum abstract Format(String) to String
{
  /** `codenameChart: true` - strum lines with absolute note times. */
  var Codename;

  /** Vanilla FNF / old Psych `SwagSong`, the only format the importer reads natively. */
  var Legacy;

  /** V-Slice `notes`/`events` arrays; the BPM lives in the song's `meta.json`. */
  var VSlice;

  /** `psych_v1*`: legacy shape with the must-hit side folded into the lane index. */
  var PsychV1;
}

/**
 * One note while it is being converted, before it is chopped into sections.
 */
typedef NoteEntry =
{
  /** Absolute time in milliseconds. */
  var time:Float;

  /** Legacy lane: 0-3 player, 4-7 opponent. */
  var lane:Int;

  /** Sustain length in milliseconds. */
  var length:Float;

  /** Note kind, empty for a normal note. */
  var kind:String;
}

/**
 * The three character slots a chart can name, in the legacy `player1` / `player2` / `gfVersion`
 * order. `null` means "the chart does not say", which is not the same as "the default".
 */
typedef ChartCharacters =
{
  var player:Null<String>;
  var opponent:Null<String>;
  var girlfriend:Null<String>;
}
