package funkin.api.gamebanana;

/**
 * 一个可下载文件。
 */
typedef GameBananaFile =
{
  var id:Int;
  var fileName:String;
  var sizeBytes:Float;
  var url:String;
  var version:String;
  var note:String;
  var downloadCount:Int;
  var addedAt:Float;
}
