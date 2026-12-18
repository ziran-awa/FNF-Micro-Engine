package funkin.modding.psych;

#if sys
import haxe.io.Bytes;
import llua.Lua;
import llua.LuaL;
import llua.State as LuaState;

/**
 * Lua 源码的静态检查与行数统计，供两个编辑器（`PsychLuaEditorState` 全局版、
 * `SongLuaEditorState` 歌曲版）共用。
 *
 * 抽出来的理由只有一个：语法检查必须**只解析、不执行**，且必须按**字节**长度传给
 * `luaL_loadbuffer`（中文注释按字符数传会把尾部截断，误报成语法错误）。这条规则写在两个
 * 地方就一定会有一处写错，所以放这里。
 */
@:nullSafety
class PsychLuaSyntax
{
  /**
   * 编译一遍，不执行。返回 `null` 表示语法通过，否则是 Lua 的报错文本（带 `name:line:` 前缀）。
   *
   * `luaL_loadbuffer` 只做解析与代码生成，脚本里的 `makeLuaSprite()` 之类一个都不会跑；
   * 用它做语法检查不会对运行中的游戏产生副作用。用独立的 state，跑完就关。
   */
  public static function check(source:String, chunkName:String):Null<String>
  {
    var state:Null<LuaState> = null;
    var result:Null<String> = null;

    try
    {
      state = LuaL.newstate();
      if (state == null) return '无法创建 Lua 状态。';

      // 故意不调 openlibs：语法检查只需要 parse，加载标准库既无用，又会在
      // 从未走过 PsychLuaScript 原生回调桥的裸 state 上平白扩大风险面。

      // 字节数不是字符数：中文注释按 `source.length` 传会把尾部截断，误报成语法错误。
      final byteLength:Int = Bytes.ofString(source).length;
      final status:Int = LuaL.loadbuffer(state, source, byteLength, '@$chunkName');

      if (status != Lua.LUA_OK)
      {
        result = Lua.tostring(state, -1);
        Lua.pop(state, 1);
      }
    }
    catch (e:Dynamic)
    {
      result = '检查失败：$e';
    }

    if (state != null)
    {
      try
      {
        Lua.close(state);
      }
      catch (e:Dynamic) {}
    }

    return result;
  }

  /** 行数（末尾没有换行时不多算一行）。 */
  public static function countLines(value:String):Int
  {
    if (value == null || value.length == 0) return 0;
    return value.split('\n').length;
  }
}
#end
