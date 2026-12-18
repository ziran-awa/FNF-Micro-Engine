package funkin.data;

import funkin.data.song.importer.FNFLegacyData.LegacyNote;
import funkin.data.song.importer.FNFLegacyData.LegacyNoteData;
import funkin.data.song.importer.FNFLegacyData.LegacyNoteSection;
import funkin.data.song.importer.FNFLegacyData.LegacyScrollSpeeds;
import funkin.data.song.importer.FNFLegacyData.PsychChartEvent;
import haxe.ds.Either;
import hxjsonast.Json;
import hxjsonast.Json.JObjectField;
import hxjsonast.Tools;
import thx.semver.Version;
import thx.semver.VersionRule;

/**
 * `json2object` has an annotation `@:jcustomparse` which allows for mutation of parsed values.
 *
 * It also allows for validation, since throwing an error in this function will cause the issue to be properly caught.
 * Parsing will fail and `parser.errors` will contain the thrown exception.
 *
 * Functions must be of the signature `(hxjsonast.Json, String) -> T`, where the String is the property name and `T` is the type of the property.
 */
@:nullSafety
class DataParse
{
  /**
   * `@:jcustomparse(funkin.data.DataParse.stringNotEmpty)`
   * @param json Contains the `pos` and `value` of the property.
   * @param name The name of the property.
   * @throws Error If the property is not a string or is empty.
   * @return The string value.
   */
  public static function stringNotEmpty(json:Json, name:String):String
  {
    switch (json.value)
    {
      case JString(s):
        if (s == "") throw 'Expected property $name to be non-empty.';
        return s;
      default:
        throw 'Expected property $name to be a string, but it was ${json.value}.';
    }
  }

  /**
   * `@:jcustomparse(funkin.data.DataParse.semverVersion)`
   * @param json Contains the `pos` and `value` of the property.
   * @param name The name of the property.
   * @return The value of the property as a `thx.semver.Version`.
   */
  public static function semverVersion(json:Json, name:String):Version
  {
    switch (json.value)
    {
      case JString(s):
        if (s == "") throw 'Expected version property $name to be non-empty.';
        return s;
      default:
        throw 'Expected version property $name to be a string, but it was ${json.value}.';
    }
  }

  /**
   * `@:jcustomparse(funkin.data.DataParse.semverVersionRule)`
   * @param json Contains the `pos` and `value` of the property.
   * @param name The name of the property.
   * @return The value of the property as a `thx.semver.VersionRule`.
   */
  public static function semverVersionRule(json:Json, name:String):VersionRule
  {
    switch (json.value)
    {
      case JString(s):
        if (s == "") throw 'Expected version rule property $name to be non-empty.';
        return s;
      default:
        throw 'Expected version rule property $name to be a string, but it was ${json.value}.';
    }
  }

  /**
   * Parser which outputs a Dynamic value, either a object or something else.
   * @param json
   * @param name
   * @return The value of the property.
   */
  public static function dynamicValue(json:Json, name:String):Dynamic
  {
    return Tools.getValue(json);
  }

  /**
   * Parser which outputs a `Either<Array<LegacyNoteSection>, LegacyNoteData>`.
   * Used by the FNF legacy JSON importer.
   */
  public static function eitherLegacyNoteData(json:Json, name:String):Either<Array<LegacyNoteSection>, LegacyNoteData>
  {
    switch (json.value)
    {
      case JArray(values):
        return Either.Left(legacyNoteSectionArray(json, name));
      case JObject(fields):
        return Either.Right(legacyNoteData(json, name));
      default:
        throw 'Expected property $name to be note data, but it was ${json.value}.';
    }
  }

  /**
   * Parser which outputs a `Either<Float, Array<Float>>`.
   */
  public static function eitherFloatOrFloats(json:Json, name:String):Null<Either<Float, Array<Float>>>
  {
    switch (json.value)
    {
      case JNumber(f):
        return Either.Left(Std.parseFloat(f));
      case JArray(fields):
        return Either.Right(fields.map((field) -> cast Tools.getValue(field)));
      default:
        throw 'Expected property $name to be one or multiple floats, but it was ${json.value}.';
    }
  }

  public static function backdropData(json:Json, name:String):funkin.data.dialogue.ConversationData.BackdropData
  {
    switch (json.value)
    {
      case JObject(fields):
        var result:Dynamic = {};
        var backdropType:String = '';

        for (field in fields)
        {
          switch (field.name)
          {
            case 'type':
              backdropType = Tools.getValue(field.value);
          }
          Reflect.setField(result, field.name, Tools.getValue(field.value));
        }

        switch (backdropType)
        {
          case 'solid':
            return SOLID(result);
          default:
            throw 'Expected Backdrop property $name to be specify a valid "type", but it was "${backdropType}".';
        }

      default:
        throw 'Expected property $name to be an object, but it was ${json.value}.';
    }
  }

  public static function outroData(json:Json, name:String):Null<funkin.data.dialogue.ConversationData.OutroData>
  {
    switch (json.value)
    {
      case JObject(fields):
        var result:Dynamic = {};
        var outroType:String = '';

        for (field in fields)
        {
          switch (field.name)
          {
            case 'type':
              outroType = Tools.getValue(field.value);
          }
          Reflect.setField(result, field.name, Tools.getValue(field.value));
        }

        switch (outroType)
        {
          case 'none':
            return NONE(result);
          case 'fade':
            return FADE(result);
          default:
            throw 'Expected Outro property $name to be specify a valid "type", but it was "${outroType}".';
        }
        return null;
      default:
        throw 'Expected property $name to be an object, but it was ${json.value}.';
    }
  }

  /**
   * Parser which outputs a `Either<Float, LegacyScrollSpeeds>`.
   * Used by the FNF legacy JSON importer.
   */
  public static function eitherLegacyScrollSpeeds(json:Json, name:String):Either<Float, LegacyScrollSpeeds>
  {
    switch (json.value)
    {
      case JNumber(f):
        return Either.Left(Std.parseFloat(f));
      case JObject(fields):
        return Either.Right(cast Tools.getValue(json));
      default:
        throw 'Expected property $name to be scroll speeds, but it was ${json.value}.';
    }
  }

  /**
   * Array of JSON fields `[{key, value}, {key, value}]` to a Dynamic object `{key:value, key:value}`.
   * @param fields
   * @return Dynamic
   */
  static function jsonFieldsToDynamicObject(fields:Array<JObjectField>):Dynamic
  {
    var result:Dynamic = {};
    for (field in fields)
    {
      Reflect.setField(result, field.name, Tools.getValue(field.value));
    }
    return result;
  }

  /**
   * Array of JSON elements `[Json, Json, Json]` to a Dynamic array `[String, Object, Int, Array]`
   * @param jsons
   * @return Array<Dynamic>
   */
  static function jsonArrayToDynamicArray(jsons:Array<Json>):Array<Null<Dynamic>>
  {
    return [for (json in jsons) Tools.getValue(json)];
  }

  static function legacyNoteSectionArray(json:Json, name:String):Array<LegacyNoteSection>
  {
    switch (json.value)
    {
      case JArray(values):
        return [for (value in values) legacyNoteSection(value, name)];
      default:
        throw 'Expected property to be an array, but it was ${json.value}.';
    }
  }

  static function legacyNoteSection(json:Json, name:String):LegacyNoteSection
  {
    switch (json.value)
    {
      case JObject(fields):
        var result:LegacyNoteSection = {
          mustHitSection: false,
          sectionNotes: [],
        };
        for (field in fields)
        {
          switch (field.name)
          {
            case 'sectionNotes':
              result.sectionNotes = legacyNotes(field.value, field.name);

            case 'mustHitSection':
              result.mustHitSection = Tools.getValue(field.value);
            case 'typeOfSection':
              result.typeOfSection = Tools.getValue(field.value);
            case 'lengthInSteps':
              result.lengthInSteps = Tools.getValue(field.value);
            case 'changeBPM':
              result.changeBPM = Tools.getValue(field.value);
            case 'bpm':
              result.bpm = Tools.getValue(field.value);
          }
        }
        return result;
      default:
        throw 'Expected property $name to be an object, but it was ${json.value}.';
    }
  }

  public static function legacyNoteData(json:Json, name:String):LegacyNoteData
  {
    switch (json.value)
    {
      case JObject(fields):
        var result = {};
        for (field in fields)
        {
          Reflect.setField(result, field.name, legacyNoteSectionArray(field.value, field.name));
        }
        return result;
      default:
        throw 'Expected property $name to be an object, but it was ${json.value}.';
    }
  }

  public static function legacyNotes(json:Json, name:String):Array<LegacyNote>
  {
    switch (json.value)
    {
      case JArray(values):
        return [for (value in values) legacyNote(value, name)];
      default:
        throw 'Expected property $name to be an array of notes, but it was ${json.value}.';
    }
  }

  public static function legacyNote(json:Json, name:String):LegacyNote
  {
    switch (json.value)
    {
      case JArray(values):
        var time:Null<Float> = values[0] == null ? null : Tools.getValue(values[0]);
        var data:Null<Int> = values[1] == null ? null : Tools.getValue(values[1]);
        var length:Null<Float> = values[2] == null ? null : Tools.getValue(values[2]);

        // The fourth element is a boolean in old charts (`true` = the "alt" animation), but a
        // note type name in Psych Engine ones. Reading it as a Bool unconditionally made the
        // custom parser throw on those charts, which aborted the whole parse.
        var alt:Null<Bool> = null;
        var kind:String = '';

        if (values[3] != null)
        {
          switch (values[3].value)
          {
            case JString(text):
              kind = text;
            case JBool(_):
              alt = Tools.getValue(values[3]);
            default:
              alt = Tools.getValue(values[3]);
          }
        }

        if (time == null || data == null) throw 'Property $name note is missing time and/or data values.';
        return new LegacyNote(time, data, length, alt, kind);
      // return null;
      default:
        throw 'Expected property $name to be a note, but it was ${json.value}.';
    }
  }

  /**
   * Psych Engine's chart events: `[[strumTime, [[name, value1, value2], ...]], ...]`.
   *
   * A single timestamp carries a *list* of events in Psych (the chart editor groups them), so the
   * entries are flattened into one `PsychChartEvent` per event; older charts which store a single
   * `[name, value1, value2]` there are accepted too.
   *
   * Nothing here throws. `events` is optional data in every chart format V-Slice imports, and a
   * chart with one odd entry should still load: the notes are the part that must survive, and the
   * alternative is losing the whole song because of an event nobody uses.
   *
   * @param json The parsed `events` array.
   * @param name The property name, used for nothing but symmetry with the other parsers.
   * @return The events, in file order.
   */
  public static function psychEvents(json:Json, name:String):Array<PsychChartEvent>
  {
    var result:Array<PsychChartEvent> = [];

    switch (json.value)
    {
      case JArray(entries):
        for (entry in entries)
        {
          readPsychEventEntry(entry, result);
        }
      default:
    }

    return result;
  }

  /**
   * Read one `[strumTime, [[name, value1, value2], ...]]` entry, appending every event it holds.
   */
  static function readPsychEventEntry(entry:Json, result:Array<PsychChartEvent>):Void
  {
    switch (entry.value)
    {
      case JArray(parts):
        if (parts.length < 2) return;

        var time:Null<Float> = eventNumber(parts[0]);
        if (time == null) return;

        switch (parts[1].value)
        {
          case JArray(subEvents):
            for (sub in subEvents)
            {
              readPsychSubEvent(sub, time, result);
            }
          default:
            readPsychSubEvent(parts[1], time, result);
        }
      default:
    }
  }

  /**
   * Read one `[name, value1, value2]` triple.
   */
  static function readPsychSubEvent(sub:Json, time:Float, result:Array<PsychChartEvent>):Void
  {
    switch (sub.value)
    {
      case JArray(fields):
        if (fields.length < 1) return;

        var eventName:String = eventString(fields[0]);
        if (eventName == null || eventName.length == 0) return;

        result.push({
          time: time,
          name: eventName,
          value1: fields.length > 1 ? eventString(fields[1]) : '',
          value2: fields.length > 2 ? eventString(fields[2]) : ''
        });
      default:
    }
  }

  /**
   * Read an event timestamp, which is always a number but is occasionally written as a string.
   */
  static function eventNumber(json:Null<Json>):Null<Float>
  {
    if (json == null) return null;

    var value:Null<Dynamic> = Tools.getValue(json);
    if (value == null) return null;

    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return (parsed == null || Math.isNaN(parsed)) ? null : parsed;
  }

  /**
   * Read an event name or value as the string Psych hands to Lua.
   *
   * Numbers and booleans appear in charts written by hand or exported from other tools, so they
   * are stringified rather than dropped.
   */
  static function eventString(json:Null<Json>):String
  {
    if (json == null) return '';

    var value:Null<Dynamic> = Tools.getValue(json);
    if (value == null) return '';

    if (Std.isOfType(value, Bool)) return value ? 'true' : 'false';

    return Std.string(value);
  }
}
