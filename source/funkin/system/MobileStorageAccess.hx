package funkin.system;

/**
 * 安卓启动阶段的根目录存储权限引导。
 *
 * 目标 SDK 35 在分区存储下无法读写 `/storage/emulated/0/.Microengine`，玩家放在手机根目录的
 * Mod 与 Psych / Codename 资源会读不到。这里在游戏正式创建前弹一次原生提示：
 * - 去授权：打开本应用的「所有文件访问」系统页，授权返回后继续启动（后续路径直接使用根目录）；
 * - 暂不使用：继续使用 `Android/data/<包名>/files` 下的应用目录。
 */
class MobileStorageAccess
{
  public static function ensureRootAccessBlocking():Void
  {
    #if android
    try
    {
      if (funkin.modding.PolymodHandler.hasRootStorageAccess()) return;

      // Main.main 可能在 GameActivity.onCreate 设好 Extension.mainActivity 之前就运行，短暂等待它就绪。
      final isReady:Null<Dynamic> = funkin.external.android.JNIUtil.createStaticMethod('funkin/util/StorageAccessHelper', 'isActivityReady', '()Z');
      if (isReady != null)
      {
        var readyGuard:Int = 0;
        while (isReady() != true && readyGuard < 80)
        {
          readyGuard++;
          Sys.sleep(0.05);
        }
        if (isReady() != true) return;
      }

      final showPrompt:Null<Dynamic> = funkin.external.android.JNIUtil.createStaticMethod('funkin/util/StorageAccessHelper', 'showPrompt',
        '(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V');
      final pollResult:Null<Dynamic> = funkin.external.android.JNIUtil.createStaticMethod('funkin/util/StorageAccessHelper', 'pollResult', '()I');
      if (showPrompt == null || pollResult == null) return;

      showPrompt('授予文件访问权限',
        '为了读取手机根目录 .Microengine 下的 Mod 以及 Psych / Codename 资源，请授予本应用「所有文件访问」权限。授权后返回游戏即可生效。',
        '去授权', '暂不使用');

      // 原生对话框与系统设置运行在 Android UI 线程，这里等待玩家的选择；最多约 4 分钟后放弃。
      var guard:Int = 0;
      while (guard < 3000)
      {
        guard++;
        Sys.sleep(0.08);
        final result:Int = pollResult();
        if (result == 1)
        {
          trace('[MobileStorageAccess] Root storage access granted.');
          return;
        }
        if (result == 2)
        {
          trace('[MobileStorageAccess] Root storage access skipped; using app-specific storage.');
          return;
        }
      }
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[MobileStorageAccess] Could not request storage access: $e');
    }
    #else
    return;
    #end
  }
}
