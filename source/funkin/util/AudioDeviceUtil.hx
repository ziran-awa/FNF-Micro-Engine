package funkin.util;

#if lime_openal
import lime.media.openal.ALC;
#end

/**
 * 枚举系统的「音频输出设备」，并让游戏改用其中的一台。
 *
 * 为什么要绕这么一圈：
 *
 * 1. lime 只暴露了 `ALC.getString()`，而它在 hxcpp 侧会被 **在第一个 `'\0'` 处截断**
 *    （`lime.system.CFFI.stringValue` 在非 hl 目标上就是恒等函数，字符串由原生层按 C 字符串转）。
 *    于是 `ALC_ALL_DEVICES_SPECIFIER` 那条以 `'\0'` 分隔的设备列表**只能读到第 1 台**，
 *    拿它当设备列表是不可行的。
 * 2. 所以列表改为问 Windows 自己：`MMDevices\Audio\Render` 下 `DeviceState == 1`（ACTIVE）的端点。
 *    注意 **reg.exe 的输出是控制台代码页（本机 GBK）**，中文设备名会乱码，所以走 PowerShell
 *    并显式 `Out-File -Encoding utf8`。
 * 3. openal-soft 枚举出来的名字带 `"OpenAL Soft on "` 前缀（已在 `lime.ndll` 里验证过这个字面量），
 *    所以切换时「带前缀」和「裸名」两种写法都试一遍。
 *
 * ⚠ **切换设备只允许发生在任何声音被加载之前**：`openfl.media.Sound` 的 `ALBuffer` 绑定在
 *    当时的 OpenAL context 上，换掉 context 之后旧 buffer 就失效了。调用点见 `Preferences.init()`。
 *
 * ⚠ 枚举结果会缓存到内存和临时文件：进程启动时后台跑一次，之后（含下次启动）都是读缓存。
 *    所以「插上耳机后列表不会自动刷新」是预期行为 —— 重启游戏即可。
 */
@:nullSafety
class AudioDeviceUtil
{
  /**
   * 存档里表示「跟随系统默认设备」的值。
   */
  public static final DEFAULT_DEVICE:String = '';

  /**
   * 设备列表里那一项的显示名。
   */
  public static final DEFAULT_DEVICE_LABEL:String = '系统默认';

  /**
   * 与 openal-soft 枚举串配套的前缀。
   */
  static final OPENAL_DEVICE_PREFIX:String = 'OpenAL Soft on ';

  static final CACHE_FILE_NAME:String = 'funkin-audio-devices.txt';

  static var cachedDevices:Null<Array<String>> = null;

  static var loadStarted:Bool = false;

  /**
   * 取输出设备名列表（**不含**「系统默认」那一项）。
   * 顺序即枚举顺序，可能为空（枚举失败）。
   */
  public static function getDevices():Array<String>
  {
    final existing:Null<Array<String>> = cachedDevices;
    if (existing != null) return existing;

    final fromDisk:Null<Array<String>> = readCacheFile();
    if (fromDisk != null)
    {
      cachedDevices = fromDisk;
      return fromDisk;
    }

    final probed:Array<String> = probeDevices();
    cachedDevices = probed;
    if (probed.length > 0) writeCacheFile(probed);
    return probed;
  }

  /**
   * 供设置界面使用：拿设备列表，但**绝不在主线程上重复枚举**。
   *
   * 后台 `preload()` 正在跑的时候，枚举一次要起一个 PowerShell 进程（~0.5-1 秒），
   * 在菜单里同步等它会把「打开音频页」变成一个明显的卡顿。这种情况下先返回磁盘缓存
   * （可能为空），玩家重进一次页面就有了。
   */
  public static function getDevicesForMenu():Array<String>
  {
    final existing:Null<Array<String>> = cachedDevices;
    if (existing != null) return existing;

    if (loadStarted) return readCacheFile() ?? [];

    return getDevices();
  }

  /**
   * 在后台线程里预热设备列表。挂一次就够，重复调用会被忽略。
   * 目的是让玩家打开「音频」页时列表已经就绪，避免在菜单里同步跑 PowerShell。
   */
  public static function preload():Void
  {
    #if (sys && !mobile)
    if (loadStarted || cachedDevices != null) return;
    loadStarted = true;

    // 注意：这里只写 `cachedDevices` 这一个静态字段，不碰 UI，跨线程是安全的。
    sys.thread.Thread.create(function()
    {
      try
      {
        final devices:Array<String> = getDevices();
        if (devices.length > 0) trace('[AUDIO] 找到 ${devices.length} 个输出设备。');
      }
      catch (e:Dynamic)
      {
        trace('[AUDIO] 枚举输出设备失败：$e');
      }
    });
    #end
  }

  /**
   * 当前系统默认设备的名字（取自 openal-soft），拿不到就返回 `null`。
   */
  public static function getCurrentDefaultDeviceName():Null<String>
  {
    #if lime_openal
    try
    {
      final name:Null<String> = queryAlcString(null, ALC.DEFAULT_DEVICE_SPECIFIER);
      if (name == null || name.length == 0) return null;
      return StringTools.startsWith(name, OPENAL_DEVICE_PREFIX) ? name.substr(OPENAL_DEVICE_PREFIX.length) : name;
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }

  #if lime_openal
  /**
   * `ALC.getString` 的包装。
   *
   * 需要它有两个原因：
   * 1. `device` 允许传 `null`（OpenAL 用 NULL 表示「默认设备」），而 `ALC.getString` 的参数在
   *    `@:nullSafety` 下是非空的，直接传 `null` 编译不过；
   * 2. ⚠ 要用**静态的** `ALC.getString(device, param)`，别用 `context.openal.getString(...)`
   *    —— 后者是 `OpenALAudioContext` 的包装，参数顺序**反过来**（`param` 在前），而且 `device`
   *    传 null 时会退化成 AL（而不是 ALC）版本。
   */
  @:nullSafety(Off)
  static function queryAlcString(device:Null<lime.media.openal.ALDevice>, param:Int):Null<String>
  {
    return ALC.getString(device, param);
  }
  #end

  /**
   * 让游戏改用指定的输出设备。
   *
   * @param deviceName 设备名（`AudioDeviceUtil.DEFAULT_DEVICE` 或空串表示不动，继续用系统默认）。
   * @return 是否真的切换成功。失败时保持原样（系统默认设备），不会中断游戏。
   */
  public static function applyPreferredDevice(deviceName:Null<String>):Bool
  {
    if (deviceName == null || deviceName.length == 0) return false;

    #if (lime_openal && sys && !mobile)
    if (deviceName == currentDeviceName()) return false;

    var newContext:Null<lime.media.AudioContext> = null;

    try
    {
      newContext = new lime.media.AudioContext();
      if (newContext.type != lime.media.AudioContextType.OPENAL) return false;

      final alc = newContext.openal;

      // openal-soft 的枚举名带前缀，但有些后端（mojoal）不带，所以两种都试。
      var device = alc.openDevice(OPENAL_DEVICE_PREFIX + deviceName);
      if (device == null) device = alc.openDevice(deviceName);
      if (device == null)
      {
        trace('[AUDIO] 无法打开输出设备「$deviceName」，继续使用系统默认设备。');
        return false;
      }

      final alContext = alc.createContext(device);
      if (alContext == null)
      {
        alc.closeDevice(device);
        trace('[AUDIO] 无法为输出设备「$deviceName」创建音频上下文。');
        return false;
      }

      // 关掉旧的默认设备，再把新设备设为当前上下文。
      lime.media.AudioManager.shutdown();
      alc.makeContextCurrent(alContext);
      alc.processContext(alContext);
      lime.media.AudioManager.context = newContext;

      trace('[AUDIO] 已切换到输出设备「$deviceName」。');
      return true;
    }
    catch (e:Dynamic)
    {
      trace('[AUDIO] 切换到输出设备「$deviceName」时出错：$e');
      return false;
    }
    #else
    return false;
    #end
  }

  /**
   * 当前上下文正在用的设备名，拿不到就返回 `null`。
   */
  static function currentDeviceName():Null<String>
  {
    #if lime_openal
    try
    {
      final context = lime.media.AudioManager.context;
      if (context == null || context.type != lime.media.AudioContextType.OPENAL) return null;

      final alc = context.openal;
      final currentContext = alc.getCurrentContext();
      if (currentContext == null) return null;

      final device = alc.getContextsDevice(currentContext);
      if (device == null) return null;

      // ⚠ 用静态的 `ALC.getString(device, param)`，别用 `context.openal.getString(param, device)`
      //    —— 后者是 OpenALAudioContext 的包装，参数顺序**反过来**，而且 device 传 null 时会
      //    退化成 AL（而非 ALC）版本。
      final name:Null<String> = ALC.getString(device, ALC.DEVICE_SPECIFIER);
      if (name == null || name.length == 0) return null;
      return StringTools.startsWith(name, OPENAL_DEVICE_PREFIX) ? name.substr(OPENAL_DEVICE_PREFIX.length) : name;
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }

  // ---------- 枚举实现 ----------

  static function probeDevices():Array<String>
  {
    #if (sys && !mobile)
    return probeDevicesWithPowerShell();
    #else
    return [];
    #end
  }

  static function cacheFilePath():String
  {
    final dir:Null<String> = Sys.getEnv('TEMP');
    final base:String = (dir != null && dir.length > 0) ? dir : '.';
    return haxe.io.Path.addTrailingSlash(base) + CACHE_FILE_NAME;
  }

  static function readCacheFile():Null<Array<String>>
  {
    #if sys
    try
    {
      final path:String = cacheFilePath();
      if (!sys.FileSystem.exists(path)) return null;

      final devices:Array<String> = parseDeviceList(sys.io.File.getContent(path));
      return devices.length > 0 ? devices : null;
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }

  static function writeCacheFile(devices:Array<String>):Void
  {
    #if sys
    try
    {
      sys.io.File.saveContent(cacheFilePath(), devices.join('\n'));
    }
    catch (e:Dynamic) {}
    #end
  }

  static function parseDeviceList(raw:Null<String>):Array<String>
  {
    if (raw == null) return [];

    final result:Array<String> = [];
    for (line in raw.split('\n'))
    {
      // PowerShell 的 `Out-File -Encoding utf8` 会带 BOM（出现在首行），顺手清掉。
      final name:String = line.split('\uFEFF').join('').split('\r').join('').trim();
      if (name.length == 0) continue;
      if (result.contains(name)) continue;
      result.push(name);
    }
    return result;
  }

  static function probeDevicesWithPowerShell():Array<String>
  {
    final outFile:String = cacheFilePath();

    // ⚠ Haxe 的 `$` 插值**只在单引号串里**生效，双引号串是字面量 —— 这里的 PowerShell 脚本
    //   全是 `$变量`，所以整段拼在**双引号**里（与 JS / Shell 的直觉相反）。
    final command:String = "powershell -NoProfile -ExecutionPolicy Bypass -Command \""
      + "$ErrorActionPreference='SilentlyContinue';"
      + "$root='HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\MMDevices\\Audio\\Render';"
      + "$fk='{a45c254e-df1c-4efd-8020-67d146a850e0},2';"
      + "$names=@();"
      + "Get-ChildItem $root | ForEach-Object {"
      + "  $state=(Get-ItemProperty -Path $_.PSPath -Name DeviceState).DeviceState;"
      + "  if ($state -eq 1) {"
      + "    $props=Join-Path $_.PSPath 'Properties';"
      + "    $n=(Get-ItemProperty -Path $props -Name $fk).$fk;"
      + "    if ($n) { $names += $n }"
      + "  }"
      + "};"
      + "$names | Out-File -Encoding utf8 '" + outFile + "'\" 2>nul";

    try
    {
      Sys.command(command);
      return parseDeviceList(sys.io.File.getContent(outFile));
    }
    catch (e:Dynamic)
    {
      trace('[AUDIO] 枚举输出设备失败：$e');
      return [];
    }
  }
}
