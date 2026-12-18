package funkin.ui.freeplay;

import funkin.util.L10n;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;
import openfl.Assets;
import openfl.events.Event;
import openfl.events.HTTPStatusEvent;
import openfl.events.IOErrorEvent;
import openfl.events.SecurityErrorEvent;
import openfl.net.URLLoader;
import openfl.net.URLLoaderDataFormat;
import openfl.net.URLRequest;
import openfl.net.URLRequestHeader;

/**
 * 一句「你知道吗」。
 *
 * `from` 是出处（作品名），`who` 是作者；两个都可能是空串 —— 一言社区里大量条目不填作者。
 */
typedef DailyQuoteData =
{
  var text:String;
  var from:String;
  var who:String;
};

/**
 * `data/daily_quotes.json` 里的一条文案。
 *
 * 只有 `text` 是必填；`who`（署名）与 `from`（出处/作品）留空就不显示。
 */
typedef DailyQuoteLine =
{
  var text:String;

  @:optional var who:Null<String>;

  @:optional var from:Null<String>;
}

/**
 * 条的位置与宽度，全部可选。
 *
 * 缺省（或整个 `position` 不写）时用 `FreeplayState.NOVA_PANEL_X / 24 / NOVA_PANEL_WIDTH`，
 * 也就是现在这条「详情面板头顶、和右侧来源分页同一行」的位置。
 */
typedef DailyQuotePosition =
{
  @:optional var x:Null<Float>;

  @:optional var y:Null<Float>;

  @:optional var width:Null<Float>;
}

/**
 * `data/daily_quotes.json` 的整份结构 —— **所有字段都可选**，文件不存在也照常工作。
 *
 * ```json
 * {
 *   "enabled": true,
 *   "source": "local",
 *   "badge": "你知道吗",
 *   "separator": "  ——  ",
 *   "position": {"x": 26, "y": 24, "width": 536},
 *   "lines": [{"text": "别急，拍子会等你。", "who": "Boyfriend"}]
 * }
 * ```
 *
 * - `enabled`：`false` 时 Freeplay 完全不建这条（连读都不读）；
 * - `source`：`local`（默认，本地池按天轮换）/ `online`（走 `v1.hitokoto.cn`）；
 * - `badge`：条首那个标签，写空串 `""` 就整条只剩正文；
 * - `separator`：正文与署名之间的连接符；
 * - `lines`：**已弃用**。现在文案走 `data/daily_quotes.txt`（见 {@link DailyQuoteApi.pool}）；
 *   这里留着只作兼容兜底 —— txt 缺失时才回退到它，仍空就回落到内置池。
 */
typedef DailyQuoteConfig =
{
  @:optional var enabled:Null<Bool>;

  @:optional var source:Null<String>;

  @:optional var badge:Null<String>;

  @:optional var separator:Null<String>;

  @:optional var position:Null<DailyQuotePosition>;

  /**
   * 旧版的文案池。现在优先读 `data/daily_quotes.txt`，这里只在 txt 缺失/为空时兜底。
   */
  @:optional var lines:Null<Array<DailyQuoteLine>>;
}

/**
 * 一言数据层。
 *
 * ## 默认走本地文案池
 *
 * Freeplay 是断网也能玩的界面，让顶栏挂一条「获取失败（网络不可用），点这里重试」很掉价。
 * 所以默认从 {@link LOCAL_QUOTES} 里按天取一条：同一天恒定、跨天必换，不依赖任何外部服务，
 * 也不写盘。
 *
 * ## 两个文件，各管一件事
 *
 * - **文案**：`data/daily_quotes.txt` —— 和 `introText.txt` 一样，一行一条，`正文--署名`
 *   （第三段可选，当出处）。空行、以 `#` 开头的行都跳过，Windows 的 CRLF 与 UTF-8 BOM 都能吃。
 * - **外观**：`data/daily_quotes.json` —— 开关 / 取哪里的内容 / 条首标签 / 连接符 / 摆放位置
 *   （见 {@link DailyQuoteConfig}）。
 *
 * 两个文件都不存在时用内置 {@link LOCAL_QUOTES} + 默认位置，所以删了也不会崩。
 * 想换回在线一言（`v1.hitokoto.cn`）把配置里的 `"source"` 写成 `"online"` —— 下面那一整套
 * 网络逻辑是完整可用的，只是默认不启用。
 *
 * ## 远端模式的三个坑（把配置 `source` 改成 `online` 前先读一遍）
 *
 * 1. **强引用**：`URLLoader` 一旦被 GC，回调永远不会来，请求就这么静默消失。这里用一个
 *    静态字段钉住进行中的那条。
 * 2. **没有内置超时**：断网/DNS 卡住时 `load()` 不会报错也不会回来，必须自己上 `FlxTimer`。
 * 3. **并发**：`fetch()` 在已经有请求在路上时只排队，不重复发 —— 界面重进、点重试都不会
 *    同时压出好几条连接。
 *
 * ## 缓存
 *
 * 按「年月日」缓存在内存里：同一天内再次进 Freeplay 直接用缓存；跨天自动作废。
 * **不写盘** —— 这是一条可有可无的装饰性内容，不值得为它在存档目录里增加一个可能损坏的文件。
 */
class DailyQuoteApi
{
  /**
   * 默认文案池为空时兜底用的「你知道吗」标签与分隔符（配置里可以覆盖）。
   */
  static inline final DEFAULT_BADGE:String = '你知道吗';

  static inline final DEFAULT_SEPARATOR:String = '  ——  ';

  /**
   * 已经解析过的 `data/daily_quotes.json`。
   *
   * 只解析一次：Freeplay 每次进出都会重新建条，重复读盘 + 解析没有意义；
   * 想热改就用 {@link reloadConfig}。
   */
  static var loadedConfig:Null<DailyQuoteConfig> = null;

  /**
   * 本地文案池。
   *
   * 按「自 1970 年起的第几天」取模轮换（见 {@link pickLocal}），所以顺序稳定、不会因为重启
   * 游戏而在同一天换一句。`who` 是署名（可以留空），显示成 `正文  ——  署名`。
   *
   * 加句子直接往这里追加就行，长度不要求是质数 —— 取模轮换对任何长度都成立，只是长度越短
   * 重复得越勤。
   */
  static final LOCAL_QUOTES:Array<
    {text:String, who:String}> = [{text: '别急，拍子会等你。', who: 'Boyfriend'}, {text: '今天也来一首？', who: 'Boyfriend'}, {text: '手别抖，稳住那一下。',
    who: 'Pico'}, {text: '谱面再难，也是一颗一颗按出来的。', who: ''}, {text: '漏了也没关系，下一颗还在。', who: 'Girlfriend'}, {text: '节奏不是速度，是呼吸。', who: ''}, {text: '先把音量调小一点，再听一遍。',
      who: ''}, {text: '失败只是重开的另一种说法。', who: 'Boyfriend'}, {text: '你在等的那首歌，也在等你。', who: 'Girlfriend'}, {text: '一首歌的时间，够把心情换个调。',
      who: ''}, {text: '别只盯着判定线，看看画面。', who: 'Girlfriend'}, {text: '今天的随机，可能藏着你的本命曲。', who: ''}, {text: '慢一点也是往前。', who: ''}, {text: '手指累了就歇一会儿，歌单不会跑。',
      who: ''}, {text: '有些段子要练一百遍才顺，那不是天赋的问题。', who: ''}, {text: '能把 Easy 打好的人，才打得好 Hard。', who: 'Daddy Dearest'}, {text: '不要和节拍器赌气。',
      who: ''}, {text: '觉得难听，多半是因为还不够熟。', who: ''}, {text: '每一次重开，都比上一次多认识一小节。', who: ''}, {text: '通关不是目的，顺手才是。', who: 'Pico'}, {text: '今天想听什么，你自己知道。',
      who: ''}, {text: '放过自己一次，也算进步。', who: ''}, {text: '「再来一次」是这个游戏里最勇敢的按钮。', who: ''}, {text: '你已经比刚打开游戏时强了。', who: ''}, {text: '有些歌要闭眼听一遍才会。',
      who: ''}, {text: '节奏游戏的第一课：别抢拍。', who: ''}, {text: '手速是练出来的，审美是养出来的。', who: ''}, {text: '选一首你喜欢的，比选一首简单的更长久。', who: ''}, {text: '卡住的时候，换一首歌再来。',
      who: ''}, {text: '谱面会骗人，节拍不会。', who: ''}, {text: '打不过就换难度，这不丢人。', who: ''}, {text: '你听见贝斯了吗？那才是骨架。', who: 'Girlfriend'}, {text: '一局失误三次，也比一局不玩强。',
      who: ''}, {text: '音乐里没有「来不及」。', who: ''}, {text: '今天状态不好，明天再来也一样。', who: ''}, {text: '完美的全连，往往发生在你不再数拍子的时候。', who: ''}, {text: '别忘了开声音。',
      who: ''}, {text: '手指记住的东西，脑子会忘。', who: ''}, {text: '每首歌都有自己的呼吸，跟着它。', who: ''}, {text: '你喜欢的曲子，值得多听几遍前奏。', who: ''}, {text: '随机抽到的歌，往往是最好的安排。',
      who: ''}, {text: '输给一首歌不叫输。', who: 'Boyfriend'}, {text: '休息一下，耳朵会变灵。', who: ''}, {text: '别把判定当成绩，把它当反馈。', who: ''}, {text: '今天不适合冲分，适合听歌。',
      who: ''}, {text: '把最拿手的那首留到最后。', who: ''}, {text: '你按下第一个音符时，就已经开始了。', who: 'Girlfriend'},];

  /**
   * 一言 API（v1）。`encode=json` 拿 JSON，`charset=utf-8` 保证中文按 UTF-8 回来
   * （不然 cpp 端会因为 GBK 误解码出一串乱码）。
   */
  static inline final ENDPOINT:String = 'https://v1.hitokoto.cn/?encode=json&charset=utf-8';

  /// 站方不校验 UA，但 CDN 对空 UA 更容易拦。
  static inline final USER_AGENT:String = 'FunkinCN-Freeplay/1.0';

  /// 请求超时（秒）。一言是纯文本小接口，8 秒已经非常宽松。
  public static inline final TIMEOUT:Float = 8.0;

  static var cachedDay:String = '';
  static var cachedQuote:Null<DailyQuoteData> = null;

  /// 进行中的 loader（见类注释第 1 条）。
  static var inFlight:Null<URLLoader> = null;
  static var timeoutTimer:Null<FlxTimer> = null;

  /**
   * 本次请求是否已经有结论。
   *
   * 一次失败可能同时来好几个事件（`HTTP_STATUS 404` → `IO_ERROR` → `COMPLETE` 带一页 HTML），
   * 没有这个闸门就会把同一次失败报三遍、甚至先报「失败」再报「空数据」。
   */
  static var settled:Bool = false;

  /// 排队等结果的回调：同一个请求可能有多个界面在等。
  static var waiters:Array<Null<DailyQuoteData>->Void> = [];
  static var failWaiters:Array<String->Void> = [];

  /** 今天的 key（`2026-11-29`），缓存按它判断是否跨天。 */
  public static function dayKey():String
  {
    final now:Date = Date.now();
    return '${now.getFullYear()}-${now.getMonth() + 1}-${now.getDate()}';
  }

  /** 今天已经取到的内容；没有（或已跨天）返回 `null`。 */
  public static function cached():Null<DailyQuoteData>
  {
    if (cachedQuote == null) return null;
    if (cachedDay != dayKey()) return null;
    return cachedQuote;
  }

  /**
   * 取今日一言。
   *
   * 默认从本地文案池按天取一条（配置 `source: "local"`），同步回调 —— 顶栏不会出现
   * 「正在获取」再闪成结果的过场，因为本地取值本来就是瞬时的。
   *
   * @param onDone 成功：拿到一句（`text` 一定非空）。
   * @param onFail 失败：参数是给人看的原因（超时 / 断网 / 解析失败 / 本地池为空…）。
   */
  public static function fetch(onDone:Null<DailyQuoteData>->Void, onFail:String->Void):Void
  {
    final hit:Null<DailyQuoteData> = cached();
    if (hit != null)
    {
      onDone(hit);
      return;
    }

    if (!useRemote())
    {
      final quote:Null<DailyQuoteData> = pickLocal();
      if (quote == null)
      {
        onFail(L10n.t('quote.本地文案为空_56f327'));
        return;
      }

      cachedDay = dayKey();
      cachedQuote = quote;
      onDone(quote);
      return;
    }

    waiters.push(onDone);
    failWaiters.push(onFail);

    // 已经有一条在路上：等它回来时一起派发，不重复发请求。
    if (inFlight != null) return;

    start();
  }

  /**
   * 按「自 1970 年起的第几天」从 {@link LOCAL_QUOTES} 里取一条。
   *
   * 用天数取模而不是 `FlxG.random`：同一天进几次都是同一句（「每日」一言，不是「每次」一言），
   * 跨天必然换一句，而且重启游戏也不会打乱顺序。负数取模也折回来，别让时区把下标搞成负数。
   */
  static function pickLocal():Null<DailyQuoteData>
  {
    // 注意别把局部变量取名叫 `pool` —— 会遮住同名函数，读起来也容易误会。
    final lines:Array<
      {text:String, who:String, from:String}> = pool();
    final count:Int = lines.length;
    if (count == 0) return null;

    final days:Int = Std.int(Date.now().getTime() / 86400000);
    final entry = lines[((days % count) + count) % count];

    return {text: entry.text, from: entry.from, who: entry.who};
  }

  /**
   * 当前生效的文案池，优先级：`data/daily_quotes.txt` → 配置里的 `lines` → 内置 {@link LOCAL_QUOTES}。
   *
   * 返回值统一成 `{text, who, from}` 三字段，`pickLocal()` 不用再区分来源。
   */
  static function pool():Array<
    {text:String, who:String, from:String}>
  {
    final fromTxt:Null<Array<
      {text:String, who:String, from:String}>> = txtPool();
    if (fromTxt != null && fromTxt.length > 0) return fromTxt;

    final result:Array<
      {text:String, who:String, from:String}> = [];
    final configured:Null<Array<DailyQuoteLine>> = config().lines;

    if (configured != null && configured.length > 0)
    {
      for (line in configured)
      {
        if (line == null || line.text == null) continue;
        final text:String = StringTools.trim(line.text);
        if (text.length == 0) continue;

        result.push({
          text: text,
          who: line.who == null ? '' : StringTools.trim(line.who),
          from: line.from == null ? '' : StringTools.trim(line.from)
        });
      }

      if (result.length > 0) return result;
    }

    for (entry in LOCAL_QUOTES)
    {
      result.push({text: entry.text, who: entry.who, from: ''});
    }

    return result;
  }

  /* ===================== txt 文案池 ===================== */
  /** 文案文件名（`data/<这个名字>.txt`，和 `introText.txt` 同一套 `Paths.txt`）。 */
  static inline final QUOTE_TXT_KEY:String = 'daily_quotes';

  /**
   * `data/daily_quotes.txt` 解析结果。`null` = 读过但没内容（走下一档兜底）。
   *
   * 和 {@link loadedConfig} 一样只解析一次：Freeplay 每次进出都会重建这条，重复读盘没有意义。
   */
  static var loadedTxtPool:Null<Array<
    {text:String, who:String, from:String}>> = null;

  static var txtPoolLoaded:Bool = false;

  /**
    * 读 `data/daily_quotes.txt`（mod 可以覆盖）。
    *
    * 格式对齐 `introText.txt`：一行一条，`正文--署名`（第三段 `--出处` 可选）。
    *
    * ```
    * # 井号开头的行是注释，不会被当成文案
    * 别急，拍子会等你。--Boyfriend
    * 谱面会骗人，节拍不会。
    * 手别抖，稳住那一下。--Pico--周五放克原声
    * ```
    *
    * 规则：剥 UTF-8 BOM、去掉 `
    `、trim、跳过空行与注释行；`--` 切两刀就够，
    * 多余的 `--` 留在最后一段里（文案里本来就可能出现连字符）。
   */
  static function txtPool():Null<Array<
    {text:String, who:String, from:String}>>
  {
    if (txtPoolLoaded) return loadedTxtPool;
    txtPoolLoaded = true;

    var raw:Null<String> = null;

    // 缺文件 / 读失败都不该让 Freeplay 起不来，静默退回下一档。
    try
    {
      raw = Assets.getText(Paths.txt(QUOTE_TXT_KEY));
    }
    catch (e:Dynamic)
    {
      raw = null;
    }

    if (raw == null || StringTools.trim(raw).length == 0)
    {
      loadedTxtPool = null;
      return null;
    }

    // ★ 记事本 / VS Code 存「UTF-8 BOM」会在文件头写 EF BB BF，`charCodeAt(0)` 会是 0xFEFF。
    if (raw.length > 0 && raw.charCodeAt(0) == 0xFEFF) raw = raw.substr(1);

    final parsed:Array<
      {text:String, who:String, from:String}> = [];

    for (line in raw.split('\n'))
    {
      // Windows 的 CRLF 会把 `\r` 粘在行尾，不剥的话署名后面会带一个看不见的字符。
      var trimmed:String = StringTools.trim(StringTools.replace(line, '\r', ''));
      if (trimmed.length == 0) continue;
      if (trimmed.charAt(0) == '#') continue;

      // `split('--')` 在 Haxe 上按字面切全部，够用；不足三段就补空串。
      final parts:Array<String> = trimmed.split('--');
      final text:String = StringTools.trim(parts[0]);
      if (text.length == 0) continue;

      parsed.push({
        text: text,
        who: parts.length > 1 ? StringTools.trim(parts[1]) : '',
        from: parts.length > 2 ? StringTools.trim(parts[2]) : ''
      });
    }

    loadedTxtPool = parsed.length > 0 ? parsed : null;
    return loadedTxtPool;
  }

  /* ===================== 配置 ===================== */
  /**
   * 读 `data/daily_quotes.json`（mod 可以覆盖，和 `announcements.json` 一样）。
   *
   * 任何异常都当作「没配置」：文件缺失、JSON 写坏、字段类型不对，全部退回默认值 ——
   * 一条装饰性的顶栏文案不值得让 Freeplay 起不来。
   */
  public static function config():DailyQuoteConfig
  {
    final cached:Null<DailyQuoteConfig> = loadedConfig;
    if (cached != null) return cached;

    final parsed:DailyQuoteConfig = loadConfig();
    loadedConfig = parsed;
    return parsed;
  }

  /** 丢掉缓存，下一次 `config()` / `pool()` 重新读盘（热改配置、热改 txt 用）。 */
  public static function reloadConfig():Void
  {
    loadedConfig = null;
    loadedTxtPool = null;
    txtPoolLoaded = false;
  }

  static function loadConfig():DailyQuoteConfig
  {
    try
    {
      final raw:Null<String> = Assets.getText(Paths.json('daily_quotes'));
      if (raw == null || StringTools.trim(raw).length == 0) return
      {
      };

      final parsed:Null<DailyQuoteConfig> = haxe.Json.parse(raw);
      return parsed == null ? {
      } : parsed;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[DailyQuote] 读不到 data/daily_quotes.json，改用内置文案：$e');
      return
      {
      };
    }
  }

  /** 是否走在线一言接口（配置 `source: "online"`）。 */
  public static function useRemote():Bool
  {
    final source:Null<String> = config().source;
    return source != null && StringTools.trim(source).toLowerCase() == 'online';
  }

  /** 条首标签；配置里写空串表示「不要标签」。 */
  public static function badgeText():String
  {
    final badge:Null<String> = config().badge;
    return badge == null ? L10n.t('quote.badge') : badge;
  }

  /** 正文与署名之间的连接符。 */
  public static function separator():String
  {
    final sep:Null<String> = config().separator;
    return sep == null ? DEFAULT_SEPARATOR : sep;
  }

  /** 配置里显式关掉这条时返回 `false`。 */
  public static function enabled():Bool
  {
    final value:Null<Bool> = config().enabled;
    return value == null || value;
  }

  static function start():Void
  {
    final loader:URLLoader = new URLLoader();
    loader.dataFormat = URLLoaderDataFormat.TEXT;
    inFlight = loader;
    settled = false;

    loader.addEventListener(Event.COMPLETE, onComplete);
    loader.addEventListener(IOErrorEvent.IO_ERROR, onNetworkError);
    loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, onNetworkError);
    // 404 / 500 在 cpp 上不一定走 IO_ERROR，可能只是「COMPLETE 一页 HTML」；
    // 有这条才报得出「服务返回 HTTP 404」而不是含糊的「内容解析失败」。
    loader.addEventListener(HTTPStatusEvent.HTTP_STATUS, onHttpStatus);

    // 超时必须自己兜（`URLLoader` 没有内置超时）。注意这里**先 cleanup 再 fail**：
    // 不 cleanup 的话 `inFlight` 会一直挂着这条已经死掉的连接，之后每次 `fetch()` 都
    // 只往 `waiters` 里排队、再也不发新请求 —— 「点重试」从此永远没反应。
    timeoutTimer = new FlxTimer().start(TIMEOUT, _ ->
    {
      timeoutTimer = null; // 自己已经烧完了，别让 `cleanup()` 再 cancel 一次
      cleanup();
      fail(L10n.t('quote.请求超时_bdf53f'));
    });

    try
    {
      final request:URLRequest = new URLRequest(ENDPOINT);
      request.requestHeaders = [new URLRequestHeader('User-Agent', USER_AGENT)];
      loader.load(request);
    }
    catch (e:Dynamic)
    {
      // 同样要先 cleanup：`load()` 当场抛出时不会有任何事件回来，连接就永远挂在那儿了。
      cleanup();
      fail(L10n.t('quote.请求发不出去_9c915d'));
    }
  }

  static function onComplete(event:Event):Void
  {
    final loader:Null<URLLoader> = Std.isOfType(event.target, URLLoader) ? cast event.target : null;
    final raw:String = loader == null || loader.data == null ? '' : Std.string(loader.data);

    cleanup();

    if (raw.length == 0)
    {
      fail(L10n.t('quote.返回为空_9a1b8d'));
      return;
    }

    final quote:Null<DailyQuoteData> = parse(raw);
    if (quote == null)
    {
      // 「拿到了 JSON 但没有内容」和「拿回来的根本不是 JSON」是两回事：
      // 前者是**空数据**（界面显示「今天没有内容」），后者才是解析失败。
      if (looksLikeJson(raw)) publish(null)
      else
        fail(L10n.t('quote.内容解析失败_163fe6'));
      return;
    }

    cachedDay = dayKey();
    cachedQuote = quote;
    publish(quote);
  }

  static function onNetworkError(event:Event):Void
  {
    cleanup();
    fail(L10n.t('quote.网络不可用_37056d'));
  }

  /** 4xx / 5xx：直接把状态码报给玩家，比「解析失败」有用得多。 */
  static function onHttpStatus(event:HTTPStatusEvent):Void
  {
    if (event.status < 400) return;

    cleanup();
    fail(L10n.t('quote.服务返回HTTP0_66d29e', [event.status]));
  }

  /** 把 JSON 洗成 `DailyQuoteData`；字段名各家不一样，都试一遍。 */
  static function parse(raw:String):Null<DailyQuoteData>
  {
    try
    {
      final json:Dynamic = haxe.Json.parse(raw);
      if (json == null) return null;

      var text:String = field(json, ['hitokoto', 'content', 'text', 'sentence']);

      // 有些镜像把内容塞在 `data.content` 里。
      if (text == null)
      {
        final nested:Dynamic = fld(json, 'data');
        if (nested != null) text = field(nested, ['content', 'hitokoto', 'text', 'sentence']);
      }

      if (text == null) return null;

      text = StringTools.trim(text);
      if (text.length == 0) return null;

      final from:String = field(json, ['from', 'source', 'origin']) ?? '';
      final who:String = field(json, ['from_who', 'author', 'creator']) ?? '';

      return {text: text, from: StringTools.trim(from), who: StringTools.trim(who)};
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  /** 响应体看起来是不是一个 JSON 对象/数组（用来区分「空数据」和「解析失败」）。 */
  static function looksLikeJson(raw:String):Bool
  {
    final trimmed:String = StringTools.trim(raw);
    if (trimmed.length == 0) return false;
    final head:String = trimmed.charAt(0);
    return head == '{' || head == '[';
  }

  /// 依次尝试若干字段名，返回第一个非空字符串。
  static function field(source:Dynamic, names:Array<String>):Null<String>
  {
    if (source == null) return null;

    for (name in names)
    {
      final value:Dynamic = fld(source, name);
      if (value == null) continue;
      final text:String = Std.string(value);
      if (text.length > 0 && text != 'null') return text;
    }

    return null;
  }

  static function fld(source:Dynamic, name:String):Dynamic
  {
    try
    {
      return Reflect.field(source, name);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function publish(quote:Null<DailyQuoteData>):Void
  {
    if (settled) return;
    settled = true;

    final cbs:Array<Null<DailyQuoteData>->Void> = waiters;
    waiters = [];
    failWaiters = [];

    for (cb in cbs)
    {
      if (cb != null) cb(quote);
    }
  }

  static function fail(reason:String):Void
  {
    if (settled) return;
    settled = true;

    final cbs:Array<String->Void> = failWaiters;
    waiters = [];
    failWaiters = [];

    for (cb in cbs)
    {
      if (cb != null) cb(reason);
    }
  }

  /**
   * 收尾：摘监听、关连接、停超时计时器。
   *
   * `close()` 在「已经完成」的连接上会抛，所以整段包在 try 里 —— 这里本来就是在收垃圾。
   */
  static function cleanup():Void
  {
    final loader:Null<URLLoader> = inFlight;
    inFlight = null;

    if (timeoutTimer != null)
    {
      timeoutTimer.cancel();
      timeoutTimer = null;
    }

    if (loader == null) return;

    loader.removeEventListener(Event.COMPLETE, onComplete);
    loader.removeEventListener(IOErrorEvent.IO_ERROR, onNetworkError);
    loader.removeEventListener(SecurityErrorEvent.SECURITY_ERROR, onNetworkError);
    loader.removeEventListener(HTTPStatusEvent.HTTP_STATUS, onHttpStatus);

    try
    {
      loader.close();
    }
    catch (e:Dynamic)
    {
    }
  }
}

/**
 * Freeplay 顶部的「你知道吗」条。
 *
 * 摆在左侧详情面板的上方、和右侧「来源分页」同一条水平线上（y = 24，高 30），
 * 这样整块顶栏看起来是一条完整的横条：左边是一句话，右边是分页。
 *
 * ## 四种状态（都要能看）
 *
 * | 状态 | 显示 | 颜色 |
 * | --- | --- | --- |
 * | 加载中 | `正在获取今日一言` + 循环的点 | 暗蓝 |
 * | 有内容 | `正文 —— 出处` | 亮白 |
 * | 请求失败 | `获取失败（原因），点这里重试` | 琥珀 |
 * | 空数据 | `今天没有内容，点这里重试` | 暗蓝 |
 *
 * 默认走本地文案池（见 `DailyQuoteApi`），正常只会出现「有内容」；另外三态是远端模式
 * 与「本地池被清空」的兜底。失败 / 空状态下点一下这条就会重新请求（`tryClick()`），
 * 不用退出重进。
 * 文字超宽时按测量宽度二分裁剪并补一个 `…` —— 中文硬裁一半比直接溢出面板难看。
 */
class DailyQuoteBar extends FlxSpriteGroup
{
  static inline final BAR_H:Int = 30;
  static inline final RADIUS:Int = 8;
  static inline final PAD_X:Float = 12;

  /// 加载中那几个点的刷新间隔（秒）。
  static inline final DOT_INTERVAL:Float = 0.4;

  static inline final COLOR_BADGE:Int = 0xFF8FB4FF;
  static inline final COLOR_TEXT:Int = 0xFFD7E3F7;
  static inline final COLOR_DIM:Int = 0xFF8FA3C8;
  static inline final COLOR_WARN:Int = 0xFFFFB454;

  var bg:FlxSprite;
  var border:FlxSprite;
  var badge:FlxText;
  var quoteText:FlxText;

  var barWidth:Float;
  var textLeft:Float;
  var textMaxWidth:Float;

  var state:QuoteState = QuoteState.Loading;
  var reason:String = '';

  /// 已经在等结果了：别让「点重试」把请求叠起来。
  var requesting:Bool = false;

  var dotTimer:Float = 0;
  var dotStage:Int = 0;

  public function new(x:Float, y:Float, width:Float)
  {
    super(x, y);

    barWidth = width;
    scrollFactor.set(0, 0);

    bg = new FlxSprite(0, 0, RoundRectArt.getFill(Std.int(width), BAR_H, RADIUS, 0x2E071018));
    bg.active = false;
    bg.scrollFactor.set(0, 0);
    add(bg);

    border = new FlxSprite(0, 0, RoundRectArt.getOutline(Std.int(width), BAR_H, RADIUS, 1, 0x1FFFFFFF));
    border.active = false;
    border.scrollFactor.set(0, 0);
    add(border);

    // 标签文字来自配置（`data/daily_quotes.json` 的 `badge`）；写空串就是「不要标签」，
    // 正文从最左边起。
    final badgeLabel:String = DailyQuoteApi.badgeText();

    badge = new FlxText(PAD_X, 6, 0, badgeLabel, 14);
    badge.font = Paths.UI_FONT_PATH;
    badge.color = COLOR_BADGE;
    badge.active = false;
    badge.scrollFactor.set(0, 0);
    badge.visible = badgeLabel.length > 0;
    add(badge);

    // 徽标宽度是量出来的（"你知道吗"四个汉字），正文从它右边起。
    // 注意不能读 `badge.width`：`FlxText` 的 `width` 要等下一次 `regenGraphic()` 才更新，
    // 构造函数里读到的还是 0（正文会压在徽标上）。
    textLeft = badgeLabel.length > 0 ? PAD_X + Math.max(56, measure(badge)) + 10 : PAD_X;
    textMaxWidth = Math.max(40, width - textLeft - PAD_X);

    quoteText = new FlxText(textLeft, 6, 0, '', 14);
    quoteText.font = Paths.UI_FONT_PATH;
    quoteText.color = COLOR_TEXT;
    quoteText.active = false;
    quoteText.scrollFactor.set(0, 0);
    add(quoteText);

    // 进界面先摆加载态，`request()` 再按结果覆盖。
    showLoading();
  }

  // ------------------------------------------------------------------
  // 状态
  // ------------------------------------------------------------------

  public function showLoading():Void
  {
    state = QuoteState.Loading;
    reason = '';
    dotTimer = 0;
    dotStage = 0;
    applyText();
  }

  public function showQuote(quote:Null<DailyQuoteData>):Void
  {
    if (quote == null || quote.text.length == 0)
    {
      showEmpty();
      return;
    }

    state = QuoteState.Ready;
    reason = '';

    var line:String = quote.text;

    // 出处优先写作品，没有作品再写作者；连接符来自配置（默认 `  ——  `）。
    final source:String = quote.from.length > 0 ? quote.from : quote.who;
    if (source.length > 0) line += DailyQuoteApi.separator() + source;

    setText(line, COLOR_TEXT);
  }

  public function showEmpty():Void
  {
    state = QuoteState.Empty;
    reason = '';
    setText(L10n.t('quote.今天没有内容点这里重_bd6860'), COLOR_DIM);
  }

  public function showFailure(why:String):Void
  {
    state = QuoteState.Failed;
    reason = why == null ? '' : why;
    setText(L10n.t('quote.获取失败0点这里重试_528129', [reason.length > 0 ? reason : '未知原因']), COLOR_WARN);
  }

  /** 当前状态（调试 / 外部判断用）。 */
  public function getState():QuoteState
  {
    return state;
  }

  // ------------------------------------------------------------------
  // 请求
  // ------------------------------------------------------------------

  /** 拉一次（有当日缓存就先显示缓存，不再发请求）。 */
  public function request():Void
  {
    if (requesting) return;

    final hit:Null<DailyQuoteData> = DailyQuoteApi.cached();
    if (hit != null)
    {
      showQuote(hit);
      return;
    }

    showLoading();
    requesting = true;
    // 回调可能在界面已经销毁之后才回来（退出 Freeplay / 换布局），`exists` 一关就别再摸子对象。
    DailyQuoteApi.fetch(function(quote)
    {
      requesting = false;
      if (!exists) return;
      showQuote(quote);
    }, function(why)
    {
      requesting = false;
      if (!exists) return;
      showFailure(why);
    });
  }

  /**
   * 指针点在条上时调一次：只有「失败 / 空」这两种状态才会重新请求。
   *
   * 命中判定直接用 `FlxG.mouse.x/y`：这条是 HUD（`scrollFactor = 0`、相机 zoom 恒为 1），
   * 屏幕坐标就是它的世界坐标；换成 `getScreenPosition(cam)` 反而要减掉相机那几千 px 的
   * `scroll.y`，一滚列表就会点不中。
   *
   * @return 是否吃掉了这次点击（`true` 时调用方可以不再把它当成别的操作）。
   */
  public function tryClick():Bool
  {
    if (state != QuoteState.Failed && state != QuoteState.Empty) return false;
    if (!FlxG.mouse.justPressed) return false;

    if (FlxG.mouse.x < x || FlxG.mouse.x > x + barWidth) return false;
    if (FlxG.mouse.y < y || FlxG.mouse.y > y + BAR_H) return false;

    request();
    return true;
  }

  /** 入场的淡入（行卡片 / 面板一起进场时用，稍晚一点起跑）。 */
  public function playIntro(?delay:Float = 0.0):Void
  {
    alpha = 0;
    FlxTween.cancelTweensOf(this);
    FlxTween.tween(this, {alpha: 1}, 0.4, {ease: FlxEase.quadOut, startDelay: delay});
  }

  /**
   * 退场时要先把挂在 `this` 上的补间掐掉。
   *
   * 淡入 / 淡出都写 `alpha`，而 `FlxSpriteGroup.set_alpha` 是遍历 `members` 刷给孩子的；
   * 组一 `destroy()`，`members` 就空了 —— 还在跑的补间再写一次 alpha 就是空引用。
   * 0.4 秒内退出 Freeplay 是个真实存在的操作（按返回键），所以这里不是洁癖。
   */
  override function destroy():Void
  {
    FlxTween.cancelTweensOf(this);
    super.destroy();
  }

  // ------------------------------------------------------------------
  // 内部
  // ------------------------------------------------------------------

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (state != QuoteState.Loading) return;

    // 加载中的点：`.` → `..` → `...` 循环，纯视觉，告诉玩家「还在等」。
    dotTimer += elapsed;
    if (dotTimer < DOT_INTERVAL) return;

    dotTimer -= DOT_INTERVAL;
    dotStage = (dotStage + 1) % 3;
    applyText();
  }

  function applyText():Void
  {
    if (state != QuoteState.Loading) return;

    var dots:String = '';
    for (i in 0...dotStage)
      dots += '.';
    setText(L10n.t('quote.正在获取今日一言_307efe') + dots, COLOR_DIM);
  }

  function setText(value:String, color:Int):Void
  {
    quoteText.color = color;
    quoteText.text = value;

    // 超宽就裁 + 省略号。`FlxText.width` 要等下一帧才更新，量宽度得用 textField。
    if (measure(quoteText) <= textMaxWidth) return;

    // 二分找「还能塞下的最长前缀」。逐字往前退也能写，但每次改 `text` 都会
    // `regenGraphic()` 重新生成一张贴图 —— 上百字的句子就是上百次纹理重生成，
    // 二分只要 log2(n) 次（≈8 次）。
    var lo:Int = 1;
    var hi:Int = value.length - 1;
    var best:String = '…';

    while (lo <= hi)
    {
      final mid:Int = (lo + hi) >> 1;
      final candidate:String = value.substr(0, mid) + '…';
      quoteText.text = candidate;

      if (measure(quoteText) <= textMaxWidth)
      {
        best = candidate;
        lo = mid + 1;
      }
      else
      {
        hi = mid - 1;
      }
    }

    quoteText.text = best;
  }

  static function measure(txt:FlxText):Float
  {
    if (txt == null) return 0;
    final field = txt.textField;
    if (field != null && field.textWidth > 0) return field.textWidth;
    return txt.width;
  }
}

/** 「你知道吗」条的四种状态。 */
enum abstract QuoteState(Int) from Int to Int
{
  var Loading = 0;
  var Ready = 1;
  var Failed = 2;
  var Empty = 3;
}
