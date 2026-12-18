package modformat;

/**
 * Rewrites a `.hx` script into something the stock `hscript.Interp` can actually run.
 *
 * Codename Engine ships its own hscript fork, and that fork is more forgiving than the library on
 * the haxelib. Two differences matter, and both were measured against the copy in
 * `.haxelib/hscript`:
 *
 * | Codename script | stock hscript |
 * |---|---|
 * | `import flixel.FlxG;` | `EUnexpected(flixel)` - the parser has no `import` at all |
 * | `var hp = 100;` at top level | parsed fine, but lands in `locals`, which `execute()` throws away, so every callback sees `hp == null` |
 *
 * So this module does two things, and nothing else:
 *
 * 1. **Strips `import` / `using` / `package`** and hands the class paths back to the caller, which
 *    seeds them under their short names (only classes compiled into this build resolve - a mod
 *    importing something we do not have gets a missing identifier, not a crash).
 * 2. **Hoists top-level `var` declarations** by dropping the `var` keyword: `var hp = 100;` becomes
 *    `hp = 100;`. An assignment with no local binding goes straight to `Interp.variables` (see
 *    `hscript.Interp.assign`), which is the one map that survives across callbacks. That is what
 *    makes script state work at all.
 *
 * Only declarations at brace depth 0 are touched. A `var` inside a function body stays local, which
 * is exactly the semantics the script author wrote.
 *
 * Deliberately free of engine imports so it can be exercised with `haxe --interp` in a second:
 *
 * ```
 * haxe -cp source -cp tools -main VerifyFormats --interp
 * ```
 */
class HScriptPreprocess
{
  /**
   * The result of {@link prepare}.
   */
  public static function prepare(source:String):PreparedScript
  {
    if (source == null) return {code: '', imports: [], globals: []};

    // UTF-8 BOM：hscript 的词法器不认它（`Invalid character: '\ufeff'`），而「另存为 UTF-8
    // with BOM」是 Windows 编辑器的默认选项之一。不剥就是整份脚本一行都不执行，日志里只留
    // 一条看不见字符的 parse error。所有 Codename 式 `.hx` 与 MicroMod 的 `hxc/` 都过这里。
    if (source.length > 0 && source.charCodeAt(0) == 0xFEFF) source = source.substr(1);

    var imports:Array<String> = [];
    var globals:Array<String> = [];

    var stripped:String = stripDirectives(source, imports);
    var defaultsStripped:String = stripParamDefaults(stripped);
    var nullAssign:String = rewriteNullAssign(defaultsStripped);
    var hoisted:String = hoistTopLevelVars(nullAssign, globals);

    return {code: hoisted, imports: imports, globals: globals};
  }

  /* ===================== pass 0: parameter defaults ===================== */

  /**
   * 去掉函数参数里的默认值：`?loop:Bool = false` -> `?loop:Bool`。
   *
   * hscript 的语法不接受参数默认值（`Unexpected token: "="`）。Psych 1.0 的 HScript 支持，
   * 所以模组的 `.hx` 里很常见——Tubbyland 的 `scripts/VideoSprite.hx` 就因此整份文件解析失败，
   * 连带它注册的 `makeVideoSprite` 全都不存在。
   *
   * 只处理「`?名字 : 类型 = 值`」这种带问号的形参，避免误伤普通的 `var x = 1` 与比较运算。
   * 省略实参时该参数为 `null` 而不是原来的默认值——对这些脚本而言两者等价（默认都是
   * false / 0），而"整份不执行"要糟得多。
   */
  static function stripParamDefaults(source:String):String
  {
    var re:EReg = new EReg("([?]?[A-Za-z_][A-Za-z0-9_]*[ \\t]*:[ \\t]*[A-Za-z0-9_.]*)[ \\t]*=[ \\t]*[^,)]+", "g");
    return re.map(source, function(r:EReg):String {
      var head:String = r.matched(1);
      // 只对可选参数（带 `?`）动手：必填参数后面跟 `=` 一定不是默认值语法。
      if (head == null || head.indexOf('?') < 0) return r.matched(0);
      return head;
    });
  }

  /* ===================== pass 0b: `??=` ===================== */

  /**
   * `x ??= value;` -> `if (x == null) x = value;`
   *
   * hscript 的语法树里没有空合并赋值，遇到就是 `Unexpected token: "="`，整份脚本不执行。
   * 这是 Psych 1.0 常用写法（Tubbyland 的 `VideoSprite.hx` 用它给可选参数补默认值）。
   */
  static function rewriteNullAssign(source:String):String
  {
    var re:EReg = new EReg("([A-Za-z_][A-Za-z0-9_.]*)[ \\t]*\\?\\?=[ \\t]*([^;\\r\\n]+);", "g");
    return re.map(source, function(r:EReg):String {
      var lhs:String = r.matched(1);
      var rhs:String = r.matched(2);
      if (lhs == null || rhs == null) return r.matched(0);
      return 'if ($lhs == null) $lhs = $rhs;';
    });
  }

  /* ===================== pass 1: import / using / package ===================== */

  /**
   * Remove the declaration keywords hscript cannot parse, collecting `import x.y.Z` targets.
   *
   * `import a.b.C as D;` keeps `C` as the resolved path - the alias would need a per-script symbol
   * table, and no Codename script in the wild relies on it for engine classes.
   */
  static function stripDirectives(source:String, imports:Array<String>):String
  {
    var importRe:EReg = new EReg("[ \\t]*(?:import|using)[ \\t]+([A-Za-z0-9_.]+)(?:[ \\t]+as[ \\t]+[A-Za-z0-9_]+)?[ \\t]*;?[ \\t]*\\r?\\n?", "g");
    var body:String = importRe.map(source, function(re:EReg):String {
      var path:String = re.matched(1);
      if (path != null && path.length > 0 && !imports.contains(path)) imports.push(path);
      return '';
    });

    var packageRe:EReg = new EReg("[ \\t]*package[ \\t]+[A-Za-z0-9_.]*[ \\t]*;?[ \\t]*\\r?\\n?", "g");
    return packageRe.map(body, function(_:EReg):String return '');
  }

  /* ===================== pass 2: top-level var ===================== */

  /**
   * Replace `var name = value;` at brace depth 0 with `name = value;` and record `name`.
   *
   * A declaration carrying a top-level comma (`var a = 1, b = 2;`) is left alone: dropping the
   * keyword would produce `a = 1, b = 2;`, which hscript reads as a comma expression, not two
   * assignments. Those are rare enough that leaving them in the closure is the safer failure.
   */
  static function hoistTopLevelVars(code:String, globals:Array<String>):String
  {
    var out:StringBuf = new StringBuf();
    var depth:Int = 0;
    var i:Int = 0;
    var n:Int = code.length;

    while (i < n)
    {
      var c:String = code.charAt(i);

      // Comments and string literals are copied verbatim; braces and `var` inside them are text.
      var skipped:Int = skipComment(code, i);
      if (skipped > i)
      {
        out.add(code.substring(i, skipped));
        i = skipped;
        continue;
      }

      var stringEnd:Int = skipString(code, i);
      if (stringEnd > i)
      {
        out.add(code.substring(i, stringEnd));
        i = stringEnd;
        continue;
      }

      if (c == '{')
      {
        depth++;
        out.add(c);
        i++;
        continue;
      }

      if (c == '}')
      {
        if (depth > 0) depth--;
        out.add(c);
        i++;
        continue;
      }

      if (depth == 0 && isIdentifierStart(c))
      {
        var start:Int = i;
        while (i < n && isIdentifierPart(code.charAt(i)))
          i++;
        var word:String = code.substring(start, i);

        if (word == 'var' && !isFieldAccess(code, start))
        {
          var statementEnd:Int = findStatementEnd(code, i);
          if (statementEnd > i)
          {
            var declared:Null<VarDeclaration> = parseDeclaration(code.substring(i, statementEnd));
            if (declared != null)
            {
              globals.push(declared.name);
              // The semicolon is consumed below together with the declaration, so re-emit one.
              out.add(declared.name + ' = ' + (declared.value == null ? 'null' : declared.value) + ';');
              // Skip the original declaration including its semicolon.
              i = statementEnd + 1;
              continue;
            }
          }
        }

        out.add(word);
        continue;
      }

      out.add(c);
      i++;
    }

    return out.toString();
  }

  /**
   * Split ` name (:Type)? (= value)?` into its parts.
   *
   * @return `null` when the text is not a single-variable declaration this pass can rewrite.
   */
  static function parseDeclaration(text:String):Null<VarDeclaration>
  {
    var i:Int = 0;
    var n:Int = text.length;

    while (i < n && isSpace(text.charAt(i)))
      i++;
    if (i >= n || !isIdentifierStart(text.charAt(i))) return null;

    var nameStart:Int = i;
    while (i < n && isIdentifierPart(text.charAt(i)))
      i++;
    var name:String = text.substring(nameStart, i);

    // Skip an explicit type: `:Float` / `:Array<String>` / `:Map<String, Int>`.
    while (i < n && isSpace(text.charAt(i)))
      i++;
    if (i < n && text.charAt(i) == ':')
    {
      i++;
      var angle:Int = 0;
      while (i < n)
      {
        var c:String = text.charAt(i);
        if (c == '<') angle++;
        else if (c == '>') angle--;
        else if (angle <= 0 && (c == '=' || c == ';')) break;
        i++;
      }
    }

    while (i < n && isSpace(text.charAt(i)))
      i++;

    if (i >= n) return {name: name, value: null};

    if (text.charAt(i) != '=') return null;
    i++;

    var value:String = text.substring(i);
    if (hasTopLevelComma(value)) return null;

    return {name: name, value: StringTools.trim(value)};
  }

  /**
   * Whether a comma appears outside every bracket, string and comment - i.e. whether an expression
   * is really two declarations glued together.
   */
  static function hasTopLevelComma(value:String):Bool
  {
    var depth:Int = 0;
    var i:Int = 0;
    var n:Int = value.length;

    while (i < n)
    {
      var skipped:Int = skipComment(value, i);
      if (skipped > i)
      {
        i = skipped;
        continue;
      }

      var stringEnd:Int = skipString(value, i);
      if (stringEnd > i)
      {
        i = stringEnd;
        continue;
      }

      var c:String = value.charAt(i);
      if (c == '(' || c == '[' || c == '{' || c == '<')
      {
        depth++;
      }
      else if (c == ')' || c == ']' || c == '}' || c == '>')
      {
        if (depth > 0) depth--;
      }
      else if (c == ',' && depth == 0)
      {
        return true;
      }

      i++;
    }

    return false;
  }

  /**
   * The index of the `;` ending the statement which starts at `from`, or `-1`.
   */
  static function findStatementEnd(code:String, from:Int):Int
  {
    var depth:Int = 0;
    var i:Int = from;
    var n:Int = code.length;

    while (i < n)
    {
      var skipped:Int = skipComment(code, i);
      if (skipped > i)
      {
        i = skipped;
        continue;
      }

      var stringEnd:Int = skipString(code, i);
      if (stringEnd > i)
      {
        i = stringEnd;
        continue;
      }

      var c:String = code.charAt(i);
      if (c == '(' || c == '[' || c == '{') depth++;
      else if (c == ')' || c == ']' || c == '}')
      {
        if (depth > 0) depth--;
      }
      else if (c == ';' && depth == 0)
      {
        return i;
      }

      i++;
    }

    return -1;
  }

  /* ===================== lexer helpers ===================== */

  /**
   * End index (exclusive) of a comment starting at `i`, or `i` when there is none.
   */
  static function skipComment(code:String, i:Int):Int
  {
    if (code.charAt(i) != '/') return i;

    var next:String = i + 1 < code.length ? code.charAt(i + 1) : '';

    if (next == '/')
    {
      var end:Int = code.indexOf('\n', i + 2);
      return end < 0 ? code.length : end;
    }

    if (next == '*')
    {
      var end:Int = code.indexOf('*/', i + 2);
      return end < 0 ? code.length : end + 2;
    }

    return i;
  }

  /**
   * End index (exclusive) of a string literal starting at `i`, or `i` when there is none.
   */
  static function skipString(code:String, i:Int):Int
  {
    var quote:String = code.charAt(i);
    if (quote != '"' && quote != "'") return i;

    var j:Int = i + 1;
    var n:Int = code.length;

    while (j < n)
    {
      var c:String = code.charAt(j);
      if (c == '\\')
      {
        j += 2;
        continue;
      }
      if (c == quote) return j + 1;
      j++;
    }

    return n;
  }

  /** Whether the identifier at `at` is the field of `a.var` rather than a keyword. */
  static function isFieldAccess(code:String, at:Int):Bool
  {
    var j:Int = at - 1;
    while (j >= 0 && isSpace(code.charAt(j)))
      j--;
    return j >= 0 && code.charAt(j) == '.';
  }

  static inline function isSpace(c:String):Bool
  {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
  }

  static inline function isIdentifierStart(c:String):Bool
  {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
  }

  static inline function isIdentifierPart(c:String):Bool
  {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
  }
}

/**
 * A script after {@link HScriptPreprocess.prepare} has rewritten it.
 */
typedef PreparedScript =
{
  /** The rewritten source, ready for `hscript.Parser`. */
  var code:String;

  /** Full class paths the script imported, for the caller to seed under their short names. */
  var imports:Array<String>;

  /** Names of the top-level variables the pass turned into plain assignments. */
  var globals:Array<String>;
}

/**
 * The pieces of one `var name (:Type)? = value;` declaration.
 */
private typedef VarDeclaration =
{
  var name:String;
  var value:Null<String>;
}
