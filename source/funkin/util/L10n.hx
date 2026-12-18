package funkin.util;

import funkin.Preferences;
import funkin.Paths;
import openfl.Assets;

/**
 * 界面文案本地化：中英两份 JSON 语言包在 `data/lang/zh.json` 与 `data/lang/en.json`。
 *
 * ```haxe
 * tipText.text = L10n.t('online.lobby.tip_ready');
 * statusText.text = L10n.t('online.wait.match_countdown', [Math.ceil(left * 1000)]);
 * ```
 *
 * JSON 里用 `{0}` `{1}` 当占位符，`t()` 的第二参数按顺序填进去。
 * 查不到 key 时先回退简体中文包，再查不到就原样返回 key —— 缺翻译不会让界面崩掉。
 *
 * 语种存在 `Preferences.language`（存档字段 `options.language`，默认 `zh`）。
 * 切语言不需要重启：`t()` 每次都比对当前语种，变了就重新读盘。
 *
 * 注意：这不是全量 i18n。老界面文案仍写死在代码里；只有接入了 `t()` 的界面
 * （联机 / 公告 / 每日一言）受语言包控制。
 */
class L10n
{
  /** 简体中文。 */
  public static inline final ZH:String = 'zh';

  /** English. */
  public static inline final EN:String = 'en';

  /** 共享的空表：`t()` / `active()` 永远返回非 null，避免 preloader 阶段空指针。 */
  static final EMPTY_PACK:Map<String, String> = new Map();

  /**
   * `default` 资源库还没注册。
   *
   * preloader 每帧都会调 `t()`（进度条文案），这时不能每帧都重试读盘。
   */
  static var libraryPending:Bool = false;

  /** 下次允许重试的 `haxe.Timer.stamp()` 时刻。 */
  static var nextRetryAt:Float = 0;

  static var loadedCode:String = '';
  static var activePack:Null<Map<String, String>> = null;
  static var zhPack:Null<Map<String, String>> = null;

  /** 当前是不是英文界面。 */
  public static inline function isEn():Bool
  {
    return Preferences.language == EN;
  }

  /**
   * 取一条文案。
   *
   * @param key  语言包里的 key。
   * @param vars 依次填进 `{0}` `{1}` … 的值（任意类型，按 `Std.string` 转）。
   * @return 当前语言的文本；缺 key 时回退中文包，仍缺就返回 key。
   */
  public static function t(key:String, ?vars:Array<Dynamic>):String
  {
    var text:Null<String> = active().get(key);

    if (text == null)
    {
      final fallback:Null<Map<String, String>> = zhPack;
      if (fallback != null) text = fallback.get(key);
    }

    // 语言包整个读不到时（preloader 阶段），至少给回中文，别把 key 甩到界面上。
    if (text == null) text = KEY_FALLBACK.get(key);
    if (text == null) text = fallbackFromKey(key);

    return vars == null ? text : fill(text, vars);
  }

  /**
   * 把 `{0}` `{1}` … 按顺序填成 `vars` 里的值。
   *
   * ★ 不能逐个 `StringTools.replace`：`{0}` 的值里若含 `{1}` 文本，下一轮会被二次替换。
   *   单次扫描模板，每个占位符只处理一次；填进去的内容不再参与替换。
   */
  static function fill(text:String, vars:Array<Dynamic>):String
  {
    final buffer:Array<String> = [];
    var cursor:Int = 0;

    while (cursor < text.length)
    {
      final open:Int = text.indexOf('{', cursor);
      if (open < 0)
      {
        buffer.push(text.substr(cursor));
        break;
      }

      final close:Int = text.indexOf('}', open + 1);
      if (close < 0)
      {
        buffer.push(text.substr(cursor));
        break;
      }

      buffer.push(text.substr(cursor, open - cursor));

      final token:String = text.substring(open + 1, close);
      // `Std.parseInt()` 在静态平台失败时返回 0，不能拿 null 判；先用 `EReg` 确认是纯数字。
      final isSlot:Bool = ~/^[0-9]+$/.match(token);
      final slot:Int = isSlot ? Std.parseInt(token) : -1;

      if (isSlot && slot >= 0 && slot < vars.length)
      {
        buffer.push(vars[slot] == null ? '' : Std.string(vars[slot]));
      }
      else
      {
        buffer.push(text.substring(open, close + 1));
      }

      cursor = close + 1;
    }

    return buffer.join('');
  }

  /**
   * 语言包读不到时的兜底：key 形如 `announce.上一页_f4f853`，
   * 取最后一段点号后的部分、去掉 `_哈希`，至少能把中文还原出来 —— 不会给玩家看一串 id。
   *
   * 只在键完全缺失时走这里；正常情况 JSON 里的文本优先。
   */
  static function fallbackFromKey(key:String):String
  {
    var tail:String = key;
    final dot:Int = key.lastIndexOf('.');
    if (dot >= 0) tail = key.substring(dot + 1);

    final underscore:Int = tail.lastIndexOf('_');
    if (underscore > 0) tail = tail.substring(0, underscore);

    return tail.length > 0 ? tail : key;
  }

  /**
   * 语义化 key（没有中文可还原）的兜底。只放这类 key，带中文的 key 走 {@link fallbackFromKey}。
   * 这样哪怕语言包一个字都读不到，界面也只是显示中文，不会露出 `announce.xxx` 这种 id。
   */
  static final KEY_FALLBACK:Map<String, String> = [
    'preload.ui_下载资源n1stepss_8067ac' => '下载资源 \n1/{0} {1}',
    'preload.ui_初始化脚本n3steps_76b1d1' => '初始化脚本 \n3/{0} {1}',
    'preload.ui_加载中n0stepssu_8bef12' => '加载中 \n0/{0} {1}',
    'preload.ui_加载存档_3e4afb' => '加载存档…',
    'preload.ui_加载模组_3d837a' => '加载模组…',
    'preload.ui_完成nstepsstep_92238a' => '完成 \n{0}/{1} {2}',
    'preload.ui_缓存图形n4stepss_a71b48' => '缓存图形 \n4/{0} {1}',
    'preload.ui_缓存数据n6stepss_b243db' => '缓存数据 \n6/{0} {1}',
    'preload.ui_缓存音频n5stepss_a7ebe3' => '缓存音频 \n5/{0} {1}',
    'preload.ui_解析关卡n8stepss_d92f52' => '解析关卡 \n8/{0} {1}',
    'preload.ui_解析样式与舞台数据_650a4b' => '解析样式与舞台数据…',
    'preload.ui_解析歌曲n10steps_53c143' => '解析歌曲 \n10/{0} {1}',
    'preload.ui_解析歌曲与关卡数据_06b88d' => '解析歌曲与关卡数据…',
    'preload.ui_解析精灵表n7steps_7b7988' => '解析精灵表 \n7/{0} {1}',
    'preload.ui_解析角色n9stepss_01279d' => '解析角色 \n9/{0} {1}',
    'preload.ui_解析角色与模块_044bbb' => '解析角色与模块…',
    'preload.ui_预加载资源n2steps_bbc724' => '预加载资源 \n2/{0} {1}',
    'online.lobby.hint_leave_key' => '再按一次 ESC 确认离开房间',
    'online.lobby.hint_leave_touch' => '再点一次「退出」确认离开房间',
    'online.lobby.hint_pick_key' => '按 S 选歌',
    'online.lobby.hint_pick_long_key' => '按 S 进自由游玩选歌',
    'online.lobby.hint_pick_long_touch' => '点「选歌」进自由游玩选歌',
    'online.lobby.hint_pick_touch' => '点「选歌」挑一首',
    'online.lobby.hint_ready_key' => '按 ENTER 准备',
    'online.lobby.hint_ready_touch' => '点左上「准备」',
    'online.lobby.hint_start_key' => '按 ENTER 进入歌曲。',
    'online.lobby.hint_start_touch' => '点「准备」进入歌曲。',
    'online.lobby.hint_transfer_key' => '（也可以让房主按 H 把房主交给你）',
    'online.lobby.hint_transfer_touch' => '（也可以让房主点「移交」把房主交给你）',
    'online.lobby.tip_ready' => '按 ENTER 准备',
    'online.menu.OPTIONSLAN_6de545' => 'OPTIONS · LAN 联机说明',
    'online.menu.help_esc' => 'ESC 返回',
    'online.menu.help_firewall' => '· Windows 防火墙第一次会弹窗，要允许「专用网络」访问，否则对面连不上',
    'online.menu.help_forward' => '· 公网联机还要在路由器上把 TCP {0} 转到房主本机',
    'online.menu.help_host' => '· 房主按 HOST，把「内网 IP:端口」报给对方，客端 JOIN 填进去',
    'online.menu.help_ips' => '· 状态行会列出本机所有内网 IP（多个网卡时挑一个能通的）',
    'online.menu.help_lan' => '· 同一内网（同一个路由器/交换机）就能联机，不需要外网',
    'online.menu.help_mods' => '· 两边要用同一套模组/歌曲，否则音符对不上',
    'online.menu.help_port' => '· 端口可改：菜单「端口设置」；两端要填同一个端口',
    'online.menu.help_title' => '局域网联机说明',
    'online.menu.help_versus' => '· 玩法为对战：客端控制对手侧，血条由房主（权威端）同步',
    'online.wait.match_countdown' => '双方谱面一致 · {0}ms 后开始',
    'quote.badge' => '你知道吗',
    'theme.switching' => '正在切换到{0}…',
  ];

  /**
   * 主动加载一次当前语种。
   *
   * 预加载器跑完 chunked boot 之后调一次：那时 OpenFL 的 `default` 库才真正注册好。
   * 之后首个界面（标题页、公告弹窗）用到 `t()` 就能直接命中，不必靠「第一次调用时撞运气」。
   */
  public static function preload():Void
  {
    // 预加载器跑完 chunked boot，资源库与 Polymod 合并池都已就绪：解除限流、强制重读。
    libraryPending = false;
    nextRetryAt = 0;
    loadedCode = '';
    activePack = null;
    zhPack = null;

    active();

    // 预加载器跑完还没读到，就真的是资源/打包问题了 —— 这里报一次，带路径方便排查。
    final pack:Map<String, String> = active();
    if (!pack.iterator().hasNext())
    {
      trace('[L10n] Language pack is still empty after preload: ${Paths.json('lang/${Preferences.language}')}');
    }
  }

  /** 丢掉缓存，下次 `t()` 重新读两份 JSON（改语言包后热重载用）。 */
  public static function reload():Void
  {
    loadedCode = '';
    activePack = null;
    zhPack = null;
    libraryPending = false;
    nextRetryAt = 0;
  }

  /**
   * 当前语种的包（语种变了就重读）。
   *
   * ★ 返回**一定非 null**：`t()` 直接 `.get()`，preloader 每帧都会调到这里
   *   （`FunkinPreloader.getProgressLeftText()`），null 会立刻变成 "Null Object Reference"。
   */
  static function active():Map<String, String>
  {
    final code:String = Preferences.language;

    // 已经读到内容、语种也没变：直接命中。
    if (loadedCode == code && !isEmpty(activePack)) return activePack;

    // ★ preloader 阶段 `default` 库还没注册，而它每帧都会调一次 `t()`。
    //   限流重试（200ms），避免每帧拼路径 + 查库；`preload()` 会提前解除。
    if (libraryPending && haxe.Timer.stamp() < nextRetryAt)
    {
      return emptyOr(activePack);
    }

    final current:Map<String, String> = loadPack(code);
    activePack = current;
    loadedCode = code;

    if (!isEmpty(current)) return current;

    // 当前语种没读到 → 用中文包兜底；中文也没有就返回空包（`t()` 会走 key 兜底）。
    if (code != ZH)
    {
      if (isEmpty(zhPack)) zhPack = loadPack(ZH);
      if (!isEmpty(zhPack)) return zhPack;
    }

    return emptyOr(current);
  }

  /** 空包 / null 统一成同一块只读空表，调用方永远拿到非 null。 */
  static inline function emptyOr(pack:Null<Map<String, String>>):Map<String, String>
  {
    return (pack == null || isEmpty(pack)) ? EMPTY_PACK : pack;
  }

  static inline function isEmpty(pack:Null<Map<String, String>>):Bool
  {
    return pack == null || !pack.iterator().hasNext();
  }

  /**
   * 读 `data/lang/<code>.json`。缺文件 / JSON 写坏都当空包处理 —— 装饰文案不值得让界面起不来。
   */
  static function loadPack(code:String):Map<String, String>
  {
    final result:Map<String, String> = new Map();

    final path:String = Paths.json('lang/$code');

    // ★ 启动早期（`Save` 是懒加载，`sys.io.File` 不依赖资源库）可能在 OpenFL 注册
    //   `default` 库之前就调到 `t()`。这时直接 `Assets.getText()` 会让 Lime 打一条
    //   `There is no asset library named "default"` —— 那是噪音，不是真的缺文件。
    //   先问 `hasLibrary()`：库还没就绪就返回空包（调用方会重试），不打日志。
    // 库没就绪是**启动早期可预期**的状态（Save 懒加载会早于资源库注册把界面链拉起来），
    // 静默返回空包、由 `active()` 限流重试；真正的失败交给 `preload()` 之后统一报一次。
    if (!Assets.hasLibrary('default'))
    {
      libraryPending = true;
      nextRetryAt = haxe.Timer.stamp() + 0.2;
      return result;
    }

    try
    {
      final raw:Null<String> = Assets.getText(path);
      if (raw == null)
      {
        // 文件缺失 / 读不出来：同样限流，否则每帧 `t()` 都会读一次盘。
        nextRetryAt = haxe.Timer.stamp() + 1.0;
        trace('[L10n] Language pack missing or unreadable: $code ($path)');
        return result;
      }

      // ★ 记事本存的 UTF-8 BOM 会让 haxe.Json.parse 直接失败，先剥掉。
      final text:String = (raw.length > 0 && raw.charCodeAt(0) == 0xFEFF) ? raw.substr(1) : raw;
      final parsed:Dynamic = haxe.Json.parse(text);
      final strings:Dynamic = Reflect.field(parsed, 'strings');

      if (strings != null)
      {
        for (key in Reflect.fields(strings))
        {
          final value:Dynamic = Reflect.field(strings, key);
          if (value != null) result.set(key, Std.string(value));
        }
      }

      if (result.iterator().hasNext()) trace('[L10n] Loaded ${code} (${result.count()} strings)');
    }
    catch (e:Dynamic)
    {
      nextRetryAt = haxe.Timer.stamp() + 1.0;
      trace('[L10n] Could not load language pack "$code" ($path): $e');
    }

    return result;
  }
}
