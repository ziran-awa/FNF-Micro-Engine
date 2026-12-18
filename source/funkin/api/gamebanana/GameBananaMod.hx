package funkin.api.gamebanana;

/**
 * GameBanana（香蕉社）的条目：只用浏览列表里出现的字段。
 *
 * 字段名保留 `GameBanana` 的语义，但去掉 API 的 `_s`/`_n`/`_a` 前缀 —— 写业务代码时
 * 不该被这些历史前缀干扰。
 */
typedef GameBananaMod =
{
  var id:Int;
  var name:String;
  var author:String;
  /// `_aRootCategory` 的名字，例如「Skinnable Characters」。可能为空。
  var category:String;
  var version:String;
  var likeCount:Int;
  /// 提交 / 最后更新时间（Unix 秒）。
  var addedAt:Float;
  var updatedAt:Float;
  var profileUrl:String;
  /// 预览图 URL，按 API 给的顺序，第一张一般是封面。可能为空数组。
  var previews:Array<String>;
  var hasFiles:Bool;
}
