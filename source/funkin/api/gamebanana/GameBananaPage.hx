package funkin.api.gamebanana;

/**
 * 一页列表 + 分页信息。
 */
typedef GameBananaPage =
{
  var mods:Array<GameBananaMod>;
  /// API 说后面还有页。
  var hasMore:Bool;
  /// 服务端返回的原始条数（含 Tool / Wip 等非 Mod 条目），只用于判断"这页是不是空的"。
  var rawCount:Int;
}
