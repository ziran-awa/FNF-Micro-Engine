package funkin.util.assets;

import funkin.modding.BaseGameHandler;

@:nullSafety
class DataAssets
{
  static function buildDataPath(path:String):String
  {
    return 'assets/data/${path}';
  }

  /**
   * 列出某个 `data/` 目录下的条目（去掉 `suffix` 的相对 id）。
   *
   * 两个来源合并：
   *
   * 1. `openfl.utils.Assets.list()` —— 编进可执行文件/随包资源里的文件（内置资源、普通模组）。
   * 2. `BaseGameHandler.listDataIds()` —— **基础内容包**里的文件。内容包是运行时才扫的目录，
   *    `Assets.list()` 看不到它（它只认构建期的资源清单），少了这一步，装了内容包也会是
   *    「周 / 曲目 / 角色 / 舞台一个都没枚举到」。
   *
   * 两边都返回完整资源 id，所以按 id 去重即可 —— 同一个文件既在清单里又在包里时不会重复。
   */
  public static function listDataFilesInPath(path:String, suffix:String = '.json'):Array<String>
  {
    var queryPath = buildDataPath(path);

    var results:Array<String> = [];
    var seen:Map<String, Bool> = [];

    function consider(textPath:String):Void
    {
      if (!textPath.startsWith(queryPath) || !textPath.endsWith(suffix)) return;

      var pathNoSuffix = textPath.substring(0, textPath.length - suffix.length);
      var pathNoPrefix = pathNoSuffix.substring(queryPath.length);

      // No duplicates! Why does this happen?
      if (seen.exists(pathNoPrefix)) return;
      seen.set(pathNoPrefix, true);
      results.push(pathNoPrefix);
    }

    for (textPath in openfl.utils.Assets.list(openfl.utils.AssetType.TEXT))
    {
      consider(textPath);
    }

    for (textPath in BaseGameHandler.listDataIds(path, suffix))
    {
      consider(textPath);
    }

    return results;
  }
}
