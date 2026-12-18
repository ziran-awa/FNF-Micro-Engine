package funkin.api.github;

/**
 * 一个 GitHub Release 里「检查更新」用得到的字段。
 */
typedef GitHubRelease =
{
  /// 原始 tag，例如 `v1.1.0`。
  var tag:String;

  /// Release 标题，可能为空。
  var name:String;

  /// Release 页面地址（`html_url`），点「前往下载」就开这个。
  var url:String;
}
