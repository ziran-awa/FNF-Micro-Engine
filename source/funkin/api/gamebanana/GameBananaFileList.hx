package funkin.api.gamebanana;

/**
 * `Mod/<id>/DownloadPage` 的结果。
 */
typedef GameBananaFileList =
{
  /// 最新的在最前面。
  var files:Array<GameBananaFile>;
  /// 作者写的安装说明（纯文本，可为空）。
  var instructions:String;
}
