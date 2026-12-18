package funkin.util;

/**
 * 提取当前系统用户名，并按本地时间生成问候语。
 *
 * 主菜单进来的第一条 toast 用它；别的地方想显示称呼也调这里，
 * 不要在别处再自己读一遍环境变量（桌面/安卓/网页的可用来源不一样）。
 *
 * 安卓与网页没有「登录用户」这个概念：应用沙箱里的 `USER` 往往是 `u0_a123`
 * 这类 uid，`USERPROFILE` / `HOME` 也可能指向系统目录，所以统一清洗并过滤，
 * 取不到就退回「玩家」，保证问候语永远是一句正常的话。
 */
@:nullSafety
class UserGreeting
{
  /** 取不到有效用户名时的兜底称呼。 */
  public static inline final FALLBACK_NAME:String = '玩家';

  /** 问候 toast 停留秒数。 */
  public static inline final GREETING_DURATION:Float = 6.0;

  /** 这些不是人名，是系统账号 / 占位值。 */
  static final SYSTEM_NAMES:Array<String> = [
    'root', 'shell', 'system', 'default', 'public', 'guest', 'unknown', 'none', 'n/a'
  ];

  static var cachedName:Null<String> = null;

  /**
   * 系统用户名（已清洗）。只解析一次并缓存，永不返回 null / 空串。
   */
  public static function userName():String
  {
    if (cachedName != null) return cachedName;

    var name:String = FALLBACK_NAME;

    #if sys
    try
    {
      // Windows 是 USERNAME，Linux/macOS 是 USER / LOGNAME。
      for (key in ['USERNAME', 'USER', 'LOGNAME'])
      {
        final cleaned:Null<String> = cleanName(Sys.getEnv(key));
        if (cleaned != null)
        {
          name = cleaned;
          break;
        }
      }

      // 某些精简环境没有上面三个变量，但用户目录最后一段通常就是用户名。
      if (name == FALLBACK_NAME)
      {
        for (key in ['USERPROFILE', 'HOME'])
        {
          final cleaned:Null<String> = cleanName(lastPathSegment(Sys.getEnv(key)));
          if (cleaned != null)
          {
            name = cleaned;
            break;
          }
        }
      }
    }
    catch (e:Dynamic)
    {
      // 读环境变量失败不影响启动，直接用兜底称呼。
    }
    #end

    cachedName = name;
    return name;
  }

  /**
   * 按本地小时返回问候词。三段覆盖全天：
   * 05:00–10:59 早上好，11:00–17:59 中午好（含下午），18:00–04:59 晚上好。
   * 只按「早上/中午/晚上」三档，是主菜单问候 toast 的既定口径。
   */
  public static function greetingForHour(hour:Int):String
  {
    if (hour >= 5 && hour < 11) return '早上好';
    if (hour >= 11 && hour < 18) return '中午好';
    return '晚上好';
  }

  /**
   * 完整问候语，例如「早上好，heq11」。
   * 传 `now` 主要是方便调试某个时间点的文案，正常调用不用传。
   */
  public static function greeting(?now:Null<Date>):String
  {
    final date:Date = now ?? Date.now();
    return '${greetingForHour(date.getHours())}，${userName()}';
  }

  /**
   * 清洗一个候选用户名：去空白 / 去掉 `DOMAIN\user` 前缀 / 去掉路径尾段之外的内容，
   * 过滤系统账号与安卓沙箱 uid，长度也夹一下免得把 toast 撑爆。
   */
  static function cleanName(raw:Null<String>):Null<String>
  {
    if (raw == null) return null;

    var value:String = StringTools.trim(raw);
    if (value.length == 0) return null;

    // Windows 域账号常写成 `DOMAIN\user`，只留最后一段。
    final backslash:Int = value.lastIndexOf('\\');
    final slash:Int = value.lastIndexOf('/');
    final sep:Int = Std.int(Math.max(backslash, slash));
    if (sep >= 0) value = value.substr(sep + 1);

    value = StringTools.trim(value);
    if (value.length == 0 || value.length > 32) return null;

    final lower:String = value.toLowerCase();
    if (SYSTEM_NAMES.indexOf(lower) >= 0) return null;
    // 安卓应用沙箱的 linux uid，例如 u0_a512 / u10_a233。
    if (~/^u\d+_a\d+$/i.match(value)) return null;
    // 纯 ASCII 数字/标点不像人名。**不能用 `\W` 判**：PCRE 默认把汉字算作非单词字符，
    // 「小明」会被整段匹配掉。这里显式要求至少一个字母或非 ASCII 字符。
    var hasNameChar:Bool = false;
    for (i in 0...value.length)
    {
      final code:Int = value.charCodeAt(i) ?? 0;
      if ((code >= 65 && code <= 90) || (code >= 97 && code <= 122) || code > 127)
      {
        hasNameChar = true;
        break;
      }
    }
    if (!hasNameChar) return null;

    return value;
  }

  /** 取路径的最后一段（兼容 `\` 与 `/`），空路径返回 null。 */
  static function lastPathSegment(path:Null<String>):Null<String>
  {
    if (path == null) return null;

    final normalized:String = StringTools.replace(path, '\\', '/');
    final parts:Array<String> = normalized.split('/');

    var index:Int = parts.length - 1;
    while (index >= 0 && StringTools.trim(parts[index]).length == 0) index--;

    return index >= 0 ? parts[index] : null;
  }
}
