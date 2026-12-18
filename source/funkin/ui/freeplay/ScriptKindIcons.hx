package funkin.ui.freeplay;

import haxe.ui.components.Image;
import haxe.ui.components.Label;
import haxe.ui.core.Component;
import funkin.ui.flat.FlatUI;

/**
 * 「脚本种类」的图标 / 颜色 / 单字母，`SongScriptSelectState` 与 `SongLuaEditorState` 共用。
 *
 * 两个界面列的是同一批文件（`.lua` / `.hxc` / `.frag` / 谱面 JSON），种类的视觉标记只有一套，
 * 各写一份迟早会对不上 —— 其中一个加了新种类、另一个忘了跟上，玩家看到的就是两套语言。
 *
 * 素材在 `assets/preload/images/microui/freeplay/`：
 *
 * | 种类 | 素材 | 图形 |
 * | --- | --- | --- |
 * | Lua | `lua_colored` | Lua 徽标（蓝圆） |
 * | HScript | `hscript_colored` | 灰色文件稿（「脚本」那张有色版） |
 * | Shader | `shader_colored` | 红绿蓝分条 + 蜘蛛 |
 * | 谱面 | 无 | 没有合适的彩色图，退回同色单字母 `C` |
 *
 * 图标缺失（模组把素材删了 / 构建没打进包）时 `icon()` 返回 `null`，{@link badge} 自动退回 {@link letter}。
 */
class ScriptKindIcons
{
  /// 相对 `microui/` 的目录。
  static inline final DIR:String = 'freeplay/';

  /**
   * 取某种类的图标。
   *
   * @param size 显示边长（正方形像素）。
   */
  public static function icon(kind:String, size:Int):Null<Image>
  {
    final key:Null<String> = assetKey(kind);
    if (key == null) return null;
    return FlatUI.icon(DIR + key, size);
  }

  /** 素材名（不含 `.png`）；没有专用素材的种类返回 `null`。 */
  static function assetKey(kind:String):Null<String>
  {
    if (kind == SongLuaScope.KIND_LUA) return 'lua_colored';
    if (kind == SongLuaScope.KIND_HSCRIPT) return 'hscript_colored';
    if (kind == SongLuaScope.KIND_SHADER) return 'shader_colored';
    // 谱面（`*.json`）没有彩色版：`notes.png` 其实是个上箭头，拿来当谱面图标只会误导，
    // 所以这一类走 {@link letter} 的单字母。以后有素材了在这里加一行就行。
    return null;
  }

  /** 图标缺失时的兜底：单字母（`L` / `H` / `S` / `C`）。 */
  public static function letter(kind:String):String
  {
    if (kind == SongLuaScope.KIND_HSCRIPT) return 'H';
    if (kind == SongLuaScope.KIND_SHADER) return 'S';
    if (kind == SongLuaScope.KIND_CHART) return 'C';
    return 'L';
  }

  /** 同一套标记在只有文字的地方（状态行、提示）用的颜色。 */
  public static function color(kind:String):Int
  {
    if (kind == SongLuaScope.KIND_HSCRIPT) return 0xFF60A5FA;
    if (kind == SongLuaScope.KIND_SHADER) return 0xFFC084FC;
    if (kind == SongLuaScope.KIND_CHART) return 0xFFFBBF24;
    return 0xFF34D399;
  }

  /**
   * 行里用的种类标记：有图就用图，没有就是一颗着色单字母。
   *
   * 返回 `Component` 是为了让两个界面的 `HBox` 都能直接 `addComponent`，不用各写一遍判空。
   */
  public static function badge(kind:String, size:Int):Component
  {
    final image:Null<Image> = icon(kind, size);
    if (image != null) return image;

    final label:Label = FlatUI.caption(letter(kind), 11, color(kind));
    label.verticalAlign = 'center';
    return label;
  }
}
