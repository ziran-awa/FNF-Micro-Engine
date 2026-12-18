package funkin.modding;

import haxe.Json;

/**
 * A JSON reader which tolerates the shorthand that Psych Engine mods rely on.
 *
 * Psych parses its own data files with `tjson.TJSON`, a "tolerant JSON" parser, so mods in the
 * wild freely leave a trailing comma after the last element of a list, comment their files with
 * `//` or `/* *\/`, and occasionally forget a comma between two members entirely. `haxe.Json.parse`
 * rejects every one of those, and because a failed parse is reported as a warning and the file is
 * skipped, the symptom is silent data loss rather than an error: a week disappears from story
 * mode, a stage file is ignored, a song's charts never show up.
 *
 * {@link parse} rewrites the source into strict JSON before handing it to the stock parser, so the
 * tolerant behaviour is confined to this class and nothing else has to care.
 *
 * Two tolerance rules are deliberately *not* implemented:
 *
 * - Single-quoted strings. Psych's parser accepts them, but rewriting quotes requires knowing
 *   whether a `'` opens, closes or sits inside a string, and getting it wrong corrupts the file.
 *   No mod in the wild ships single-quoted JSON, so this is not worth the blast radius.
 * - Unquoted keys. Supportable, but the same risk/benefit argument applies.
 */
class PsychJson
{
  private static final OPEN_BRACE:Int = '{'.code;
  private static final CLOSE_BRACE:Int = '}'.code;
  private static final OPEN_BRACKET:Int = '['.code;
  private static final CLOSE_BRACKET:Int = ']'.code;
  private static final QUOTE:Int = '"'.code;
  private static final COMMA:Int = ','.code;
  private static final COLON:Int = ':'.code;
  private static final SLASH:Int = '/'.code;
  private static final STAR:Int = '*'.code;
  private static final BACKSLASH:Int = '\\'.code;
  private static final NEWLINE:Int = '\n'.code;
  private static final CARRIAGE_RETURN:Int = '\r'.code;
  private static final SPACE:Int = ' '.code;
  private static final TAB:Int = '\t'.code;

  /**
   * Parse JSON the way Psych Engine does, tolerating trailing commas, comments and missing commas.
   *
   * @param contents The raw file contents, or `null`.
   * @return The parsed value, or `null` when the contents are empty or only whitespace.
   * @throws String If the contents cannot be repaired into valid JSON.
   */
  public static function parse(contents:Null<String>):Null<Dynamic>
  {
    // Psych guards with a length check before parsing, so an empty file is "no data" rather than
    // an error. Several mods ship a stray empty `data/achievements.json`, and reporting those as
    // parse failures would be noise.
    if (contents == null) return null;

    // 去掉 UTF-8 BOM。记事本 / PowerShell 等保存的文件开头会带 U+FEFF，
    // `haxe.Json` 会报 `Invalid char 65279 at position 0`，让整份完全合法的 JSON 被判为不可读。
    if (contents.length > 0 && contents.charCodeAt(0) == 0xFEFF) contents = contents.substr(1);

    var cleaned:String = toStrictJson(contents);
    if (cleaned.length == 0) return null;

    return Json.parse(cleaned);
  }

  /**
   * Rewrite tolerant JSON into strict JSON.
   *
   * The source is scanned once. A single flag, {@link atValueEnd}, records whether the last
   * significant character completed a value, which is what makes both comma rules decidable
   * without a second pass:
   *
   * - a comma whose next significant character closes the current container is dropped, and
   * - a value that starts while {@link atValueEnd} is set gets a comma inserted before it.
   *
   * At depth zero the second rule instead *truncates* the output: a handful of Psych files are a
   * list of top-level objects with no enclosing array (`custom_events/Toggle Miku Icon.json` is two
   * objects back to back). Psych's parser keeps the first value and ignores the rest, so joining
   * them with commas would only produce something no parser accepts.
   *
   * @param contents The raw source.
   * @return Strict JSON, or `''` when the source holds no value at all.
   */
  public static function toStrictJson(contents:String):String
  {
    var output:StringBuf = new StringBuf();
    var length:Int = contents.length;
    var index:Int = 0;

    var inString:Bool = false;
    var escaped:Bool = false;
    // Nesting level of `{` / `[`. Used to tell "two members need a comma" apart from
    // "two top-level values, keep only the first".
    var depth:Int = 0;
    // Whether the last significant character completed a value, so a following value needs a comma.
    var atValueEnd:Bool = false;

    while (index < length)
    {
      var code:Int = StringTools.fastCodeAt(contents, index);

      if (inString)
      {
        output.addChar(code);
        if (escaped)
        {
          escaped = false;
        }
        else if (code == BACKSLASH)
        {
          escaped = true;
        }
        else if (code == QUOTE)
        {
          inString = false;
          atValueEnd = true;
        }
        index++;
        continue;
      }

      // Comments are replaced by a single space so that removing one can never splice two
      // tokens together (`1250// note` followed by `580` must not become `1250580`).
      if (code == SLASH && index + 1 < length)
      {
        var next:Int = StringTools.fastCodeAt(contents, index + 1);
        if (next == SLASH)
        {
          index = skipLineComment(contents, index);
          output.add(' ');
          continue;
        }
        if (next == STAR)
        {
          index = skipBlockComment(contents, index);
          output.add(' ');
          continue;
        }
      }

      // A chain rather than a `switch`: Haxe requires switch patterns to be compile-time
      // constants, and these named codes are `static final` values that are not guaranteed to
      // qualify as patterns.
      if (code == OPEN_BRACE || code == OPEN_BRACKET)
      {
        if (atValueEnd)
        {
          // A second top-level value: Psych keeps the first and drops the rest.
          if (depth == 0) return output.toString();
          output.addChar(COMMA);
        }
        output.addChar(code);
        depth++;
        atValueEnd = false;
      }
      else if (code == CLOSE_BRACE || code == CLOSE_BRACKET)
      {
        output.addChar(code);
        if (depth > 0) depth--;
        atValueEnd = true;
      }
      else if (code == COMMA)
      {
        // Drop a comma that only precedes a closing bracket.
        if (nextSignificantIsCloser(contents, index + 1))
        {
          index++;
          continue;
        }
        output.addChar(COMMA);
        atValueEnd = false;
      }
      else if (code == COLON)
      {
        output.addChar(COLON);
        atValueEnd = false;
      }
      else if (code == QUOTE)
      {
        if (atValueEnd)
        {
          if (depth == 0) return output.toString();
          output.addChar(COMMA);
        }
        output.addChar(QUOTE);
        inString = true;
        atValueEnd = false;
      }
      else if (code == NEWLINE || code == CARRIAGE_RETURN || code == SPACE || code == TAB)
      {
        output.addChar(code);
      }
      else
      {
        // A bare token: a number, or one of `true`, `false`, `null`.
        if (atValueEnd)
        {
          if (depth == 0) return output.toString();
          output.addChar(COMMA);
        }

        var consumed:Bool = false;
        while (index < length)
        {
          var tokenCode:Int = StringTools.fastCodeAt(contents, index);
          if (!isBareTokenChar(tokenCode)) break;
          output.addChar(tokenCode);
          index++;
          consumed = true;
        }

        if (!consumed)
        {
          // A character that cannot start a token. Keep it so the stock parser reports it, and
          // advance regardless: returning without moving `index` would loop forever.
          output.addChar(StringTools.fastCodeAt(contents, index));
          index++;
        }

        atValueEnd = true;
        continue;
      }

      index++;
    }

    return output.toString();
  }

  /**
   * Whether the next significant character, skipping whitespace and comments, closes a container.
   */
  private static function nextSignificantIsCloser(contents:String, from:Int):Bool
  {
    var index:Int = from;
    var length:Int = contents.length;

    while (index < length)
    {
      var code:Int = StringTools.fastCodeAt(contents, index);

      if (code == SLASH && index + 1 < length)
      {
        var next:Int = StringTools.fastCodeAt(contents, index + 1);
        if (next == SLASH)
        {
          index = skipLineComment(contents, index);
          continue;
        }
        if (next == STAR)
        {
          index = skipBlockComment(contents, index);
          continue;
        }
      }

      if (code == ' '.code || code == '\t'.code || code == NEWLINE || code == CARRIAGE_RETURN)
      {
        index++;
        continue;
      }

      return code == CLOSE_BRACE || code == CLOSE_BRACKET;
    }

    return false;
  }

  /**
   * The index just past a `// ...` comment, stopping before the newline it runs up to.
   */
  private static function skipLineComment(contents:String, from:Int):Int
  {
    var index:Int = from + 2;
    while (index < contents.length)
    {
      var code:Int = StringTools.fastCodeAt(contents, index);
      if (code == NEWLINE || code == CARRIAGE_RETURN) break;
      index++;
    }
    return index;
  }

  /**
   * The index just past a `/* ... *\/` comment.
   */
  private static function skipBlockComment(contents:String, from:Int):Int
  {
    var index:Int = from + 2;
    while (index + 1 < contents.length)
    {
      if (StringTools.fastCodeAt(contents, index) == STAR && StringTools.fastCodeAt(contents, index + 1) == SLASH)
      {
        return index + 2;
      }
      index++;
    }
    // Unterminated: consume the rest rather than looping forever.
    return contents.length;
  }

  /**
   * Whether a character can appear in a bare JSON token (`-12.5e+3`, `true`, `false`, `null`).
   */
  private static function isBareTokenChar(code:Int):Bool
  {
    var isDigit:Bool = code >= '0'.code && code <= '9'.code;
    var isLower:Bool = code >= 'a'.code && code <= 'z'.code;
    var isUpper:Bool = code >= 'A'.code && code <= 'Z'.code;
    return isDigit || isLower || isUpper || code == '-'.code || code == '+'.code || code == '.'.code;
  }
}
