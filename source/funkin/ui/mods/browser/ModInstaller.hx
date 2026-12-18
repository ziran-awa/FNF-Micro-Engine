package funkin.ui.mods.browser;

import funkin.modding.PolymodHandler;
import haxe.io.Bytes;
import haxe.io.BytesInput;
import haxe.zip.Entry;
import haxe.zip.Reader;

/**
 * 把下载回来的 zip 装进 `mods/` 目录。
 *
 * **为什么不用 `ZipFileSystem` / lime 的 unzip**：这里只需要"一次性铺开到磁盘"，
 * `haxe.zip.Reader` 就在标准库里、纯 Haxe 实现，不额外依赖。
 *
 * 两个注意点：
 * - `Reader.readZip` 只读中央目录，条目数据仍是压缩态；**逐条 `unzip` 后立刻写盘并丢弃**，
 *   否则像 300MB 的包一次全解开会在内存里炸开（`FileUtil.readZIPFromBytes` 就是全解开，
 *   这里不能照抄）。
 * - 解压后的目录层级是不确定的：常见的三种是 `pack.json` 在根、`<ModName>/pack.json`、
 *   `mods/<ModName>/pack.json`。安装前先剥掉这层"包装目录"，让 `pack.json` 落在
 *   `mods/<我们建的名字>/` 的根上 —— 否则 Psych 找不到这个 mod。
 */
class ModInstaller
{
  /// 我们在 mod 目录里留的标记文件，用来判断"这个 mod 是从 GameBanana 装的、装的是哪个 id"。
  public static inline final META_FILE:String = '.gamebanana.json';

  /// 压缩包里这些条目不是 mod 内容。
  static final SKIP_PREFIXES:Array<String> = ['__MACOSX/'];
  static final SKIP_NAMES:Array<String> = ['.DS_Store', 'Thumbs.db', 'desktop.ini'];

  /**
   * `mods/` 的绝对路径。
   *
   * 用 `Sys.getCwd()` 而不是可执行文件所在目录：Polymod 的 `SysZipFileSystem` 是按
   * **当前工作目录**解析相对路径的，我们写盘的位置必须和它读的位置一致。
   */
  public static function modsRoot():String
  {
    #if sys
    var folder:String = PolymodHandler.getModFolder();
    // Android 的 mods 目录是绝对路径（见 `PolymodHandler.getModFolder`），不能再拼当前目录。
    var base:String = PolymodHandler.isModFolderAbsolute() ? folder : haxe.io.Path.join([Sys.getCwd(), folder]);
    // 顺序不能反：`normalize` 会把结尾的空段吃掉，尾斜杠要最后补。
    return haxe.io.Path.addTrailingSlash(haxe.io.Path.normalize(base));
    #else
    return '';
    #end
  }

  public static function isSupported():Bool
  {
    return #if sys true #else false #end;
  }

  /**
   * 扫描已安装的 GameBanana mod：`modId -> 目录名`。
   *
   * 只认我们自己写的标记文件，不去猜目录名 —— 改过名的 mod 目录不该因此被判定成"没装"。
   */
  public static function scanInstalled():Map<Int, String>
  {
    var result:Map<Int, String> = [];

    #if sys
    var root:String = modsRoot();
    if (!sys.FileSystem.exists(root) || !sys.FileSystem.isDirectory(root)) return result;

    for (name in sys.FileSystem.readDirectory(root))
    {
      var folder:String = haxe.io.Path.join([root, name]);
      if (!sys.FileSystem.isDirectory(folder)) continue;

      var metaPath:String = haxe.io.Path.join([folder, META_FILE]);
      if (!sys.FileSystem.exists(metaPath)) continue;

      try
      {
        var raw:Dynamic = haxe.Json.parse(sys.io.File.getContent(metaPath));
        var modId:Dynamic = Reflect.field(raw, 'modId');
        if (modId == null) continue;
        result.set(Std.int(cast modId), name);
      }
      catch (_:Dynamic)
      {
        // 标记文件坏了就当没装，不影响列表加载。
      }
    }
    #end

    return result;
  }

  /**
   * 解包并写入 `mods/<folderName>/`。
   *
   * 注意：**同步执行**，大包会卡住主线程若干秒，调用方应先更新界面再延迟一帧调用。
   */
  public static function install(zipBytes:Bytes, folderName:String, metaJson:String):InstallResult
  {
    #if sys
    if (zipBytes == null || zipBytes.length == 0) return {ok: false, folder: '', fileCount: 0, message: '下载内容为空'};

    var entries:Array<Entry> = [];
    try
    {
      // `readZip` 只解析中央目录，条目数据仍是压缩态 —— 正是我们要的：
      // 后面逐条 `unzip` 再写盘，峰值内存只有"最大的那个文件"。
      // 它返回的是 `haxe.ds.List`，这里转成数组，方便后面两趟遍历（挑前缀 / 写盘）。
      for (entry in Reader.readZip(new BytesInput(zipBytes))) entries.push(entry);
    }
    catch (error:Dynamic)
    {
      return {ok: false, folder: '', fileCount: 0, message: '不是有效的 zip（' + Std.string(error) + '）'};
    }

    // ---- 1. 先确定要剥掉几层"包装目录" ----
    var filePaths:Array<String> = [];
    for (entry in entries)
    {
      var path:String = normalizeEntryPath(entry.fileName);
      if (path == '') continue;
      if (isSkipped(path)) continue;
      filePaths.push(path);
    }

    if (filePaths.length == 0) return {ok: false, folder: '', fileCount: 0, message: '压缩包里没有文件'};

    var prefix:String = detectWrapperPrefix(filePaths);

    // ---- 2. 建目标目录（mods/ 本身可能还不存在）----
    var root:String = modsRoot();
    if (!sys.FileSystem.exists(root)) sys.FileSystem.createDirectory(root);

    var target:String = uniqueFolderPath(root, folderName);

    try
    {
      sys.FileSystem.createDirectory(target);
    }
    catch (error:Dynamic)
    {
      return {ok: false, folder: '', fileCount: 0, message: '创建目录失败：' + Std.string(error)};
    }

    // ---- 3. 逐条解压写盘 ----
    var written:Int = 0;
    for (entry in entries)
    {
      var path:String = normalizeEntryPath(entry.fileName);
      if (path == '') continue;
      if (isSkipped(path)) continue;

      if (prefix != '' && StringTools.startsWith(path, prefix))
      {
        path = path.substr(prefix.length);
      }
      if (path == '') continue;

      var destination:String = haxe.io.Path.join([target, path]);

      if (StringTools.endsWith(entry.fileName, '/'))
      {
        sys.FileSystem.createDirectory(destination);
        continue;
      }

      try
      {
        var data:Bytes = entry.compressed ? Reader.unzip(entry) : entry.data;
        var parent:String = haxe.io.Path.directory(destination);
        if (parent != '' && !sys.FileSystem.exists(parent)) sys.FileSystem.createDirectory(parent);
        sys.io.File.saveBytes(destination, data);
        written++;
      }
      catch (error:Dynamic)
      {
        // 单个文件坏掉不该让整包失败：跳过并继续。
        continue;
      }
    }

    if (written == 0)
    {
      return {ok: false, folder: '', fileCount: 0, message: '解压后没有任何文件写入'};
    }

    // ---- 4. 写标记 ----
    try
    {
      sys.io.File.saveContent(haxe.io.Path.join([target, META_FILE]), metaJson);
    }
    catch (_:Dynamic) {}

    return {ok: true, folder: haxe.io.Path.withoutDirectory(target), fileCount: written, message: ''};
    #else
    return {ok: false, folder: '', fileCount: 0, message: '当前平台不支持写文件'};
    #end
  }

  /// 目录名去非法字符，并裁到合理长度（Windows 路径上限不欢迎超长目录名）。
  public static function sanitizeFolderName(name:String):String
  {
    var cleaned:String = name;
    cleaned = StringTools.replace(cleaned, '\\', ' ');
    cleaned = StringTools.replace(cleaned, '/', ' ');
    cleaned = StringTools.replace(cleaned, ':', ' ');
    cleaned = StringTools.replace(cleaned, '*', ' ');
    cleaned = StringTools.replace(cleaned, '?', ' ');
    cleaned = StringTools.replace(cleaned, '"', ' ');
    cleaned = StringTools.replace(cleaned, '<', ' ');
    cleaned = StringTools.replace(cleaned, '>', ' ');
    cleaned = StringTools.replace(cleaned, '|', ' ');
    cleaned = StringTools.replace(cleaned, '\n', ' ');
    cleaned = StringTools.replace(cleaned, '\r', ' ');
    cleaned = StringTools.replace(cleaned, '\t', ' ');
    cleaned = StringTools.trim(cleaned);

    // 连续空格压成一个，避免出现 "Vs   Impostor" 这种目录名。
    while (StringTools.contains(cleaned, '  '))
    {
      cleaned = StringTools.replace(cleaned, '  ', ' ');
    }

    while (StringTools.endsWith(cleaned, '.')) cleaned = cleaned.substr(0, cleaned.length - 1);

    if (cleaned.length > 60) cleaned = StringTools.trim(cleaned.substr(0, 60));
    if (cleaned == '') cleaned = 'GameBanana Mod';

    return cleaned;
  }

  /**
   * zip 里的路径统一成 `a/b/c` 形式：反斜杠转正斜杠、去掉开头的 `./` 与 `/`、去掉 `..` 段。
   */
  static function normalizeEntryPath(raw:String):String
  {
    var path:String = StringTools.replace(raw ?? '', '\\', '/');

    while (StringTools.startsWith(path, './')) path = path.substr(2);
    while (StringTools.startsWith(path, '/')) path = path.substr(1);

    // `..` 段直接丢弃：这是防目录穿越，不是"还原原意"。
    var parts:Array<String> = path.split('/');
    var safe:Array<String> = [];
    for (part in parts)
    {
      if (part == '' || part == '.' || part == '..') continue;
      safe.push(part);
    }

    return safe.join('/');
  }

  static function isSkipped(path:String):Bool
  {
    for (prefix in SKIP_PREFIXES)
    {
      if (StringTools.startsWith(path, prefix)) return true;
    }

    var name:String = haxe.io.Path.withoutDirectory(path);
    return SKIP_NAMES.indexOf(name) >= 0;
  }

  /**
   * 找出"包装目录"前缀（含结尾斜杠）。
   *
   * 顺序很关键：先剥 `mods/`，再剥一个单层目录。反过来的话 `mods/MyMod/pack.json` 只会被
   * 剥成 `MyMod/pack.json`，PSych 就找不到 `pack.json` 了。
   */
  static function detectWrapperPrefix(paths:Array<String>):String
  {
    var prefix:String = '';

    var allUnderMods:Bool = true;
    for (path in paths)
    {
      if (!StringTools.startsWith(path, 'mods/')) allUnderMods = false;
    }
    if (allUnderMods) prefix = 'mods/';

    // 剥完 `mods/` 之后如果所有文件还都在同一个子目录里，就再剥一层。
    var single:String = commonFirstSegment(paths, prefix);
    if (single != null) prefix += single + '/';

    return prefix;
  }

  /**
   * 所有路径是否都在同一个首层目录下；是则返回该目录名。
   * 只要有一个文件直接位于根（例如根本不存在包装目录），就返回 `null`。
   */
  static function commonFirstSegment(paths:Array<String>, prefix:String):Null<String>
  {
    var segment:Null<String> = null;

    for (path in paths)
    {
      if (!StringTools.startsWith(path, prefix)) return null;

      var rest:String = path.substr(prefix.length);
      var slash:Int = rest.indexOf('/');
      if (slash <= 0) return null;

      var head:String = rest.substr(0, slash);
      if (segment == null) segment = head;
      else if (segment != head) return null;
    }

    return segment;
  }

  /**
   * 目标目录：`mods/<name>`；已存在则加 ` (2)`、` (3)`…，绝不覆盖别人的 mod。
   */
  static function uniqueFolderPath(root:String, folderName:String):String
  {
    var name:String = sanitizeFolderName(folderName);
    var candidate:String = haxe.io.Path.join([root, name]);

    var index:Int = 2;
    while (sys.FileSystem.exists(candidate))
    {
      candidate = haxe.io.Path.join([root, name + ' (' + index + ')']);
      index++;
      if (index > 99) break;
    }

    return candidate;
  }
}
