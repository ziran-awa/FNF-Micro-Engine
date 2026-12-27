package funkin.system;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import funkin.modding.ModRegistry;

/**
 * 移动端 Psych / Codename 源码引擎资源的释放与定位。
 *
 * 桌面端这两个引擎的资源与 `mods/` 同级放在游戏根目录；Android 的 APK 资源是只读的，
 * 而 Psych / Codename 运行时全程用文件系统读取 `assets/...`。所以首次启动时把 APK 里打包好的
 * `Psych/assets`、`CodeName/assets` 释放到 **mods 所在目录的同一级**（与桌面布局一致）：
 * ```
 * <mods 父目录>/
 *   mods/
 *   Psych/assets/
 *   CodeName/assets/
 * ```
 * 通过版本标记文件避免每次启动重复拷贝。
 */
class MobileSourceAssets
{
  public static inline var MARKER:String = '.micro_assets_version';

  /**
   * 资源内容修订号。挪动/新增打包进 APK 的资源后递增，旧安装会忽略旧标记并重新释放。
   * - `CodeName` 3：补上 CNE 移动端触控板资源，并确保修复根目录授权后重新释放完整资源。
   * - `Psych` 2：重新释放一次，确保根目录 .Microengine/Psych/assets 完整可用。
   */
  public static inline var ASSET_REVISION_CODENAME:String = '3';
  public static inline var ASSET_REVISION_DEFAULT:String = '2';

  static function revisionFor(folderName:String):String
  {
    return folderName == 'CodeName' ? ASSET_REVISION_CODENAME : ASSET_REVISION_DEFAULT;
  }

  /** 解析标记文件（`版本号|修订号`）；没有修订号按 1 处理，兼容旧安装。 */
  static function markerMatches(markerText:String, folderName:String):Bool
  {
    if (markerText == null) return false;
    final trimmed:String = StringTools.trim(markerText);
    final parts:Array<String> = trimmed.split('|');
    final markerVersion:String = parts.length > 0 ? parts[0] : '';
    final markerRevision:String = parts.length > 1 ? parts[1] : '1';
    return markerVersion == funkin.util.Constants.ENGINE_VERSION && markerRevision == revisionFor(folderName);
  }

  /** 所有 mod 所在的目录（Android 上是可写的绝对路径，桌面端是 `<游戏根目录>/mods`）。 */
  public static function modsRoot():Null<String>
  {
    #if android
    // 已授予「所有文件访问」时优先使用手机根目录 .Microengine/mods：
    // 即使前端轮廓缓存了 fallback 路径，Psych / Codename 源码运行时也能读到玩家放在根目录的 mod。
    try
    {
      if (funkin.modding.PolymodHandler.hasRootStorageAccess())
      {
        final shared:String = funkin.modding.PolymodHandler.androidRootModFolder();
        if (shared != null && shared.length > 0)
        {
          if (ensureDirectoryTree(shared)) return shared;
        }
      }
    }
    catch (e:Dynamic) {}
    #end
    try
    {
      final root:Null<String> = ModRegistry.modsRoot();
      if (root != null && root.length > 0) return root;
    }
    catch (e:Dynamic) {}
    try
    {
      final folder:String = funkin.modding.PolymodHandler.getModFolder();
      if (folder != null && folder.length > 0) return folder;
    }
    catch (e:Dynamic) {}
    return null;
  }

  /** Android 共享存储根目录（通常是 `/storage/emulated/0`），非 Android 返回空串。 */
  public static function externalStorageRoot():String
  {
    #if android
    try
    {
      var storage:String = extension.androidtools.os.Environment.getExternalStorageDirectory();
      if (storage != null && storage.length > 0)
      {
        storage = StringTools.replace(storage, '\\', '/');
        while (storage.length > 1 && storage.endsWith('/')) storage = storage.substr(0, storage.length - 1);
        return storage;
      }
    }
    catch (e:Dynamic) {}
    #end
    return '';
  }

  /** 候选的 `<folderName>` 资源根目录：mods 同级优先，其次手机根目录的常见位置。 */
  public static function candidateRoots(folderName:String):Array<String>
  {
    final result:Array<String> = [];
    function push(path:Null<String>):Void
    {
      if (path == null || path.length == 0) return;
      final normalized:String = StringTools.replace(path, '\\', '/');
      if (!result.contains(normalized)) result.push(normalized);
    }

    push(targetRoot(folderName));
    final storage:String = externalStorageRoot();
    if (storage.length > 0)
    {
      // 玩家手动放在手机根目录 .Microengine/<Psych|CodeName> 或根目录本身的情况也兼容。
      push(storage + '/.Microengine/' + folderName);
      push(storage + '/' + folderName);
    }
    return result;
  }

  /** `mods` 的父目录：Psych / CodeName 资源要放在这里，与 `mods/` 同级。 */
  public static function modsParent():Null<String>
  {
    final root:Null<String> = modsRoot();
    if (root == null) return null;
    final parent:String = Path.directory(StringTools.replace(root, '\\', '/'));
    return (parent != null && parent.length > 0) ? parent : null;
  }

  public static function targetRoot(folderName:String):Null<String>
  {
    final parent:Null<String> = modsParent();
    return parent == null ? null : Path.join([parent, folderName]);
  }

  /** 逐级创建目录（haxe 的 FileSystem.createDirectory 不会自动建父目录）。 */
  public static function ensureDirectoryTree(path:String):Bool
  {
    if (path == null || path.length == 0) return false;
    try
    {
      if (FileSystem.exists(path)) return FileSystem.isDirectory(path);
      final parent:String = Path.directory(path);
      if (parent != null && parent.length > 0 && parent != path && !FileSystem.exists(parent))
        ensureDirectoryTree(parent);
      FileSystem.createDirectory(path);
      return FileSystem.exists(path) && FileSystem.isDirectory(path);
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  public static function hasAssets(root:String):Bool
  {
    if (root == null || root.length == 0) return false;
    try
    {
      final assets:String = Path.join([root, 'assets']);
      return FileSystem.exists(assets) && FileSystem.isDirectory(assets);
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  /** 查找（必要时在 Android 上释放）`Psych` / `CodeName` 根目录；找不到返回 null。 */
  public static function findRoot(folderName:String):Null<String>
  {
    #if android
    ensure(folderName);
    #end
    for (root in candidateRoots(folderName))
    {
      if (hasAssets(root)) return root;
    }
    return null;
  }

  public static function ensureAll():Void
  {
    #if android
    ensure('Psych');
    ensure('CodeName');
    #end
  }

  /** Android 上把 APK 内的 `<folderName>/assets` 释放到 `<mods 父目录>/<folderName>/assets`。 */
  public static function ensure(folderName:String):Bool
  {
    #if android
    final root:Null<String> = targetRoot(folderName);
    if (root == null) return false;

    final version:String = funkin.util.Constants.ENGINE_VERSION + '|' + revisionFor(folderName);
    final marker:String = Path.join([root, MARKER]);
    if (hasAssets(root))
    {
      try
      {
        if (FileSystem.exists(marker) && markerMatches(File.getContent(marker), folderName)) return true;
      }
      catch (e:Dynamic) {}
    }

    ensureDirectoryTree(root);

    final destAssets:String = Path.join([root, 'assets']);
    final ok:Bool = copyAssetTree(folderName + '/assets', destAssets);
    if (ok && hasAssets(root))
    {
      try
      {
        File.saveContent(marker, version);
      }
      catch (e:Dynamic) {}
      trace('[MobileSourceAssets] Provisioned $folderName assets at "$root"');
      return true;
    }
    trace(' WARNING '.warning() + '[MobileSourceAssets] Could not provision $folderName assets at "$root"');
    return hasAssets(root);
    #else
    return false;
    #end
  }

  #if android
  static function copyAssetTree(assetPath:String, destPath:String):Bool
  {
    try
    {
      final fn:Null<Dynamic> = funkin.external.android.JNIUtil.createStaticMethod('funkin/util/AssetProvisioner', 'copyAssetTree',
        '(Ljava/lang/String;Ljava/lang/String;)Z');
      if (fn == null) return false;
      return fn(assetPath, destPath) == true;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[MobileSourceAssets] copyAssetTree failed: $e');
      return false;
    }
  }
  #end
}
