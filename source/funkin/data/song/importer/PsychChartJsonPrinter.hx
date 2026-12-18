package funkin.data.song.importer;

import haxe.format.JsonPrinter;

/**
 * Psych 风格的 JSON 输出器：指定字段的**数组元素压成单行**，其余照常缩进。
 *
 * 移植自 `source-p/states/editors/content/PsychJsonPrinter.hx`（同上游 Apache-2.0 授权）。
 * Psych 谱面编辑器存出来就是这样：
 *
 * ```json
 * "notes": [
 *   {
 *     "lengthInSteps": 16,
 *     "sectionNotes": [[0,4,0], [250,1,0,"No Animation"], [500,2,0]],
 *     "mustHitSection": true
 *   }
 * ```
 *
 * 而不是我们以前用 `Json.stringify(raw, '\t')` 得到的每个音符占五行：
 *
 * ```json
 * "sectionNotes": [
 *   [
 *     0,
 *     4,
 *     0
 *   ],
 * ```
 *
 * 差别不只是"好不好看"：一份 840 音符的谱面从 ~5000 行降到 ~600 行，
 * 文件体积小一半、读盘快一半，作者的 diff 也可读了。
 *
 * 用法和 Psych 一致：`print(songObject, ['sectionNotes', 'events'])`。
 */
@:nullSafety
class PsychChartJsonPrinter extends JsonPrinter
{
  /**
   * @param value     要序列化的对象（通常是 `Json.parse` 出来的 `Dynamic`）。
   * @param singleLineFieldNames 这些字段的值**逐元素压成一行**（Psych 用 `sectionNotes` / `events`）。
   */
  public static function print(value:Dynamic, ?singleLineFieldNames:Array<String>):String
  {
    @:nullSafety(Off)
    final printer = new PsychChartJsonPrinter(null, '\t');
    if (singleLineFieldNames != null) printer.singleLineFields = singleLineFieldNames;
    printer.write('', value);
    return printer.buf.toString();
  }

  var singleLineFields:Array<String> = [];

  /** 当前正在打印的值属于单行字段（它的数组元素之间不换行）。 */
  var singleLineMode:Bool = false;

  override function fieldsString(v:Dynamic, fields:Array<String>):Void
  {
    fieldsStringEx(v, fields);
  }

  function fieldsStringEx(v:Dynamic, fields:Array<String>):Void
  {
    addChar('{'.code);

    final count:Int = fields.length;
    final last:Int = count - 1;

    // 单行模式下如果值里还嵌着对象/数组，就不能真的压成一行 —— 那会挤成一坨没法读。
    // Psych 的原逻辑也是这样：有嵌套就退回多行。
    final hasNested:Bool = singleLineMode && containsNestedValue(v);
    final compact:Bool = singleLineMode && !hasNested;

    var first:Bool = true;

    for (i in 0...count)
    {
      final field:String = fields[i];
      final fieldValue:Dynamic = Reflect.field(v, field);

      if (Reflect.isFunction(fieldValue)) continue;

      if (first)
      {
        nind++;
        first = false;
      }
      else
      {
        addChar(','.code);
        if (compact) addChar(' '.code);
      }

      if (!compact)
      {
        newl();
        ipad();
      }

      quote(field);
      addChar(':'.code);
      if (pretty) addChar(' '.code);

      final isSingleLine:Bool = singleLineFields.contains(field);
      if (isSingleLine) singleLineMode = true;
      write(field, fieldValue);
      if (isSingleLine) singleLineMode = false;

      if (i == last)
      {
        nind--;
        if (!compact)
        {
          newl();
          ipad();
        }
      }
    }

    if (hasNested)
    {
      newl();
      ipad();
    }

    addChar('}'.code);
  }

  /** 对象的字段值里有没有对象/数组（决定单行模式能不能生效）。 */
  static function containsNestedValue(v:Dynamic):Bool
  {
    for (field in Reflect.fields(v))
    {
      final fieldValue:Dynamic = Reflect.field(v, field);
      if (fieldValue == null) continue;

      if (Std.isOfType(fieldValue, Array)) return true;
      if (Reflect.isObject(fieldValue) && !Std.isOfType(fieldValue, String)) return true;
    }

    return false;
  }

  override function write(key:Dynamic, v:Dynamic):Void
  {
    if (replacer != null) v = replacer(key, v);

    switch (Type.typeof(v))
    {
      case TUnknown:
        add('"???"');

      case TObject:
        objString(v);

      case TInt:
        add(v);

      case TFloat:
        add(Math.isFinite(v) ? Std.string(v) : 'null');

      case TFunction:
        add('"<fun>"');

      case TClass(c):
        if (c == String)
        {
          quote(v);
        }
        else if (c == Array)
        {
          writeArray(cast v);
        }
        else if (c == haxe.ds.StringMap)
        {
          // `DynamicAccess` / `StringMap` 在序列化时当作普通对象处理，
          // 否则 Psych 里那些用 Map 存的字段会输出成 `"???"`。
          final map:haxe.ds.StringMap<Dynamic> = cast v;
          final asObject:Dynamic = {};
          for (mapKey in map.keys())
            Reflect.setField(asObject, mapKey, map.get(mapKey));
          fieldsStringEx(asObject, Reflect.fields(asObject));
        }
        else if (c == Date)
        {
          quote(cast(v, Date).toString());
        }
        else
        {
          classString(v);
        }

      case TEnum(_):
        add(Std.string(Type.enumIndex(v)));

      case TBool:
        add(v ? 'true' : 'false');

      case TNull:
        add('null');
    }
  }

  function writeArray(values:Array<Dynamic>):Void
  {
    addChar('['.code);

    final count:Int = values.length;
    final last:Int = count - 1;

    // 单行模式下，元素里再嵌对象/数组就退回多行。
    final hasNested:Bool = singleLineMode && containsNestedArray(values);
    final compact:Bool = singleLineMode && !hasNested;

    for (i in 0...count)
    {
      if (i > 0)
      {
        addChar(','.code);
        if (compact) addChar(' '.code);
      }
      else
      {
        nind++;
      }

      if (!compact)
      {
        newl();
        ipad();
      }

      write(i, values[i]);

      if (i == last)
      {
        nind--;
        if (!compact)
        {
          newl();
          ipad();
        }
      }
    }

    if (hasNested)
    {
      newl();
      ipad();
    }

    addChar(']'.code);
  }

  static function containsNestedArray(values:Array<Dynamic>):Bool
  {
    for (value in values)
    {
      if (value == null) continue;
      if (Std.isOfType(value, Array)) return true;
      if (Reflect.isObject(value) && !Std.isOfType(value, String)) return true;
    }

    return false;
  }
}
