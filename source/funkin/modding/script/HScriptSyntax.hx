package funkin.modding.script;

#if sys
import hscript.Parser;
import modformat.HScriptPreprocess;

/**
 * HScript（Codename 风格 `.hx` / `.hxs`）源码的静态检查。
 *
 * 和 `PsychLuaSyntax` 一样只做「解析、不执行」：`Parser.parseString` 只产出 AST，
 * 脚本里的 `add(bar)` / `Paths.image(...)` 一个都不会跑，所以拿它做语法检查对正在运行的游戏
 * 没有副作用。
 *
 * 两个必须注意的点：
 *
 * - 解析前要先过 {@link HScriptPreprocess.prepare}：Codename 的脚本语法不在裸 hscript 的
 *   语法里（`import` 行、顶层 `var`），直接喂给 `Parser` 会把**正常脚本**报成语法错误。
 * - `allowTypes` / `allowJSON` 必须和 {@link HScriptScript} 的加载路径一致，否则
 *   「编辑器说没问题、进歌就炸」。
 */
@:nullSafety
class HScriptSyntax
{
  /**
   * 解析一遍，不执行。返回 `null` 表示语法通过，否则是报错文本（带 `文件名:行:` 前缀）。
   */
  public static function check(source:String, name:String):Null<String>
  {
    if (source == null) return null;

    try
    {
      final prepared:PreparedScript = HScriptPreprocess.prepare(source);

      final parser:Parser = new Parser();
      parser.allowTypes = true;
      parser.allowJSON = true;

      final ast:Null<hscript.Expr> = parser.parseString(prepared.code, name);
      if (ast == null) return '解析结果为空（脚本没有任何内容）。';
    }
    catch (e:Dynamic)
    {
      return Std.string(e);
    }

    return null;
  }
}
#end
