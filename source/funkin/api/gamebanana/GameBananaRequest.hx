package funkin.api.gamebanana;

import flixel.util.FlxTimer;
import lime.utils.Bytes;
import openfl.events.Event;
import openfl.events.HTTPStatusEvent;
import openfl.events.IOErrorEvent;
import openfl.events.ProgressEvent;
import openfl.events.SecurityErrorEvent;
import openfl.net.URLLoader;
import openfl.net.URLLoaderDataFormat;
import openfl.net.URLRequest;
import openfl.net.URLRequestHeader;

/**
 * GameBanana 的网络层：`openfl.net.URLLoader` 的薄封装。
 *
 * **为什么是 URLLoader**：项目里已经有一条走通的 HTTPS 通路（舞台编辑器的
 * `LoadFromUrlDialog` 就是它），底层是 lime 自带的 libcurl。`sys.Http` 在 cpp 上要
 * `sys.ssl.Socket`，得额外链接 OpenSSL，没必要在这里重新趟一遍。
 *
 * 回调都在主线程的游戏循环里派发，不涉及线程同步。唯一的坑是**必须自己持有 loader 的
 * 强引用**：`URLLoader` 一旦被 GC，回调就再也不会来，请求会静默消失。
 *
 * ## 两条重要的平台事实（都踩过）
 *
 * 1. **进度事件有，但只能用来"续命"，不能当精确进度源。** lime 的 cURLMulti 路径靠
 *    `multiProgressTimer`（8ms 轮询）比较 `bytesLoaded` 变化后才派发 `ProgressEvent`；
 *    而 `curl_onProgress` 里直接 `promise.progress(...)` 那行是注释掉的（"Wrong thread"）。
 *    也就是说：传数据时事件会来（可以给超时续命），但粒度取决于轮询。
 * 2. **超时必须按体积估。** 慢节点下 4MB 要一两分钟。之前这里是个固定的 25 秒总超时，
 *    而且从不 reset —— 大文件必然在 25 秒被砍断，这就是"能下载但固定 25 秒超时"的原因。
 *    现在：`timeoutForBytes()` 按体积估算 + 每次有新字节就 `timer.reset()`。
 */
class GameBananaRequest
{
  /// 站方不校验 UA，但 Cloudflare 对空 UA 的请求更容易拦，给个明确标识。
  static inline final USER_AGENT:String = 'FunkinCN-ModBrowser/1.0';

  /// JSON 这类小请求的超时（秒）。
  static inline final REQUEST_TIMEOUT:Float = 30.0;

  /// 分段下载：每段多少字节。段越小进度越细、单段超时越短，但握手次数也越多。
  static inline final CHUNK_BYTES:Float = 4 * 1024 * 1024;

  /// 单段超时的固定部分（秒）：覆盖 DNS + 两跳重定向 + TLS 握手。
  static inline final CHUNK_TIMEOUT_BASE:Float = 60.0;

  /// 估算超时时假设的最低速度。比实测单连接（~75KB/s）再慢一半多，慢节点也不会被误杀。
  static inline final MIN_BYTES_PER_SEC:Float = 30 * 1024;

  /**
   * 并发连接数上限。
   *
   * 实测（同一个 4.7MB 的包，单连接 vs 2/4/6 连接，多轮重复）：
   * - 单连接：**64.2s**（约 75KB/s，被限得很死）
   * - 2 连接：10.8 / 36.1 / 25.9 s
   * - 4 连接：9.6 / 9.9 / 15.2 / 32.5 s
   * - 6 连接：8.3 / 20.5 / 23.9 / 28.5 s
   *
   * 并行是刚需（比单连接快 2~7 倍），但具体几条很看运气 —— 每条连接会被负载均衡分到
   * 不同的 `filecacheNN` 节点，节点快慢的差异比连接数本身影响更大。开够就行。
   */
  public static inline final MAX_CONNECTIONS:Int = 6;

  /// 小于这个体积不值得分段：握手与两跳重定向的开销会吃掉并行收益。
  static inline final MIN_PARALLEL_BYTES:Float = 2 * 1024 * 1024;

  /// 请求进行中的 loader，见类注释。
  static var active:Array<URLLoader> = [];

  //************************************************************************************************
  // 公开 API
  //************************************************************************************************

  /**
   * 拉一段文本（JSON）。
   */
  public static function fetchText(url:String, onDone:String->Void, onFail:String->Void):Void
  {
    var loader:URLLoader = new URLLoader();
    loader.dataFormat = URLLoaderDataFormat.TEXT;

    var headers:Array<URLRequestHeader> = [new URLRequestHeader('User-Agent', USER_AGENT)];

    send(loader, url, headers, null, function()
    {
      onDone(Std.string(loader.data));
    }, onFail, REQUEST_TIMEOUT);
  }

  /**
   * 拉一段二进制（图片这类小文件）。单连接。
   */
  public static function fetchBytes(url:String, onProgress:Null<Float->Void>, onDone:Bytes->Void, onFail:String->Void,
      timeout:Float = REQUEST_TIMEOUT):Void
  {
    var headers:Array<URLRequestHeader> = [new URLRequestHeader('User-Agent', USER_AGENT)];

    var forward:Null<Float->Float->Void> = onProgress == null ? null : function(loaded:Float, total:Float)
    {
      onProgress(total > 0 ? loaded / total : 0);
    };

    download(url, headers, forward, onDone, onFail, timeout);
  }

  /**
   * 多连接分段下载。见 `ParallelDownload`。
   */
  public static function fetchBytesParallel(url:String, totalSize:Float, onProgress:Null<Float->Void>, onDone:Bytes->Void,
      onFail:String->Void):Void
  {
    var total:Int = Std.int(totalSize);

    if (!(total > MIN_PARALLEL_BYTES))
    {
      // 体积未知（API 没给 `_nFilesize`）时不能按体积估超时 —— 那种情况下 30 秒会把
      // 大文件砍掉，给一个明显宽松的兜底值（仍然能在真卡死时退出）。
      var timeout:Float = total > 0 ? timeoutForBytes(total) : CHUNK_TIMEOUT_BASE * 5;
      fetchBytes(url, onProgress, onDone, onFail, timeout);
      return;
    }

    new ParallelDownload(url, total, onProgress, onDone, onFail).start();
  }

  /**
   * 按体积估算一个够用的超时时长（秒）。
   */
  public static function timeoutForBytes(bytes:Float):Float
  {
    if (!(bytes > 0)) return REQUEST_TIMEOUT;

    // 一次性请求没有分段：整包按最低速度算，但夹在"一段的量"为上限 ——
    // 否则 500MB 的包会算出两小时超时，真卡死时永远等不到。
    var estimated:Float = CHUNK_TIMEOUT_BASE + (bytes / MIN_BYTES_PER_SEC);
    return Math.min(estimated, CHUNK_TIMEOUT_BASE + (CHUNK_BYTES / MIN_BYTES_PER_SEC));
  }

  /**
   * 界面用来显示"本次开几条连接"。实际调度由 `ParallelDownload` 的滑动窗口决定。
   */
  public static function suggestConnections(totalSize:Float):Int
  {
    if (!(totalSize > MIN_PARALLEL_BYTES)) return 1;

    var wanted:Int = Std.int(Math.ceil(totalSize / CHUNK_BYTES));
    if (wanted < 2) return 2;
    if (wanted > MAX_CONNECTIONS) return MAX_CONNECTIONS;
    return wanted;
  }

  /**
   * 取消所有在途请求（切 State 时调用）。
   */
  public static function cancelAll():Void
  {
    var pending:Array<URLLoader> = active;
    active = [];

    for (loader in pending)
    {
      try
      {
        loader.close();
      }
      catch (_:Dynamic)
      {
        // 已经结束的 loader 关掉会抛，忽略即可。
      }
      @:privateAccess loader.__removeAllListeners();
    }
  }

  //************************************************************************************************
  // 内部
  //************************************************************************************************

  /**
   * 单连接下载：建 loader、注册回调、返回 loader（调用方要拿它来取消）。
   *
   * `onProgress` 收到 `(已下载字节, 该请求的总字节)`；下载过程中大概率只会来一次（见类注释）。
   */
  static function download(url:String, headers:Array<URLRequestHeader>, onProgress:Null<Float->Float->Void>, onDone:Bytes->Void,
      onFail:String->Void, timeout:Float):URLLoader
  {
    var loader:URLLoader = new URLLoader();
    loader.dataFormat = URLLoaderDataFormat.BINARY;

    send(loader, url, headers, onProgress, function()
    {
      onDone(cast loader.data);
    }, onFail, timeout);

    return loader;
  }

  /**
   * 真正发起请求。结束路径保证只回调**一次**（libcurl 常常先报 HTTP 状态，再报 IO_ERROR）。
   */
  static function send(loader:URLLoader, url:String, headers:Array<URLRequestHeader>, onProgress:Null<Float->Float->Void>, onDone:Void->Void,
      onFail:String->Void, timeout:Float):Void
  {
    var finished:Bool = false;

    var request:URLRequest = new URLRequest(url);
    request.requestHeaders = headers;

    active.push(loader);

    var timer:FlxTimer = new FlxTimer();
    /// 上一次看到的已下载字节数：有进度就续一下超时（下载时通常只变一次，聊胜于无）。
    var lastLoaded:Float = -1;

    function finish():Void
    {
      finished = true;
      timer.cancel();
      active.remove(loader);
      @:privateAccess loader.__removeAllListeners();
    }

    function fail(message:String):Void
    {
      if (finished) return;
      finish();
      onFail(message);
    }

    loader.addEventListener(Event.COMPLETE, function(_:Event)
    {
      if (finished) return;
      finish();
      onDone();
    });

    loader.addEventListener(IOErrorEvent.IO_ERROR, function(event:IOErrorEvent)
    {
      fail('网络错误：' + event.text);
    });

    loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function(event:SecurityErrorEvent)
    {
      fail('安全错误：' + event.text);
    });

    loader.addEventListener(HTTPStatusEvent.HTTP_STATUS, function(event:HTTPStatusEvent)
    {
      // 206 是分段下载的正常返回，不能当错误。
      if (event.status >= 400) fail('服务器返回 HTTP ' + event.status);
    });

    loader.addEventListener(ProgressEvent.PROGRESS, function(event:ProgressEvent)
    {
      if (finished) return;

      if (event.bytesLoaded > lastLoaded)
      {
        lastLoaded = event.bytesLoaded;
        timer.reset(timeout);
      }

      if (onProgress != null) onProgress(event.bytesLoaded, event.bytesTotal);
    });

    timer.start(timeout, function(_:FlxTimer)
    {
      if (finished) return;
      try
      {
        loader.close();
      }
      catch (_:Dynamic) {}

      fail('请求超时（${Std.int(timeout)} 秒）');
    });

    try
    {
      loader.load(request);
    }
    catch (error:Dynamic)
    {
      fail('无法发起请求：' + Std.string(error));
    }
  }
}

/**
 * 分段下载的状态机。
 *
 * 固定 `CHUNK_BYTES` 一段，`MAX_CONNECTIONS` 当滑动窗口：一段完成立刻补下一段。
 * 相比"总长 / 连接数 均分"：
 * - 进度由「各段已收字节之和 / 总长」算出，是平滑的（不靠"段完成才跳一格"）；
 * - 单段超时按段体积估（60 秒 + 4MB/30KBps ≈ 196 秒），不受整包大小影响 ——
 *   之前那个固定 25 秒的总超时就是这么砍掉大文件的；
 * - 某个节点慢只拖住它自己那一段，窗口会继续派新段。
 *
 * 内存：先按总长度 `Bytes.alloc` 一块，每段下完 `blit` 进偏移后立刻丢引用。
 * 不能"各段各攒一个 Bytes 最后拼接" —— 那样峰值会翻倍（300MB 的包变 600MB）。
 */
@:access(funkin.api.gamebanana.GameBananaRequest)
private class ParallelDownload
{
  static inline final MAX_RETRIES:Int = 1;

  final url:String;
  final total:Int;
  final chunkSize:Int;
  final chunkCount:Int;

  final result:Bytes;
  final loaders:Array<URLLoader> = [];
  final attempts:Array<Int> = [];

  /// 每段已经收到的字节数。lime 在传输中会派发进度事件（见类注释），拿它做平滑进度，
  /// 否则小文件只有两三段、进度条会 0% → 50% → 100% 地跳。
  final chunkLoaded:Array<Float> = [];
  /// `chunkLoaded` 的总和，维护成增量避免每次求和。
  var loadedBytes:Float = 0;

  var completed:Int = 0;
  var nextIndex:Int = 0;
  var activeCount:Int = 0;
  var settled:Bool = false;

  final onProgress:Null<Float->Void>;
  final onDone:Bytes->Void;
  final onFail:String->Void;

  public function new(url:String, total:Int, onProgress:Null<Float->Void>, onDone:Bytes->Void, onFail:String->Void)
  {
    this.url = url;
    this.total = total;
    this.chunkSize = Std.int(GameBananaRequest.CHUNK_BYTES);
    this.chunkCount = Std.int(Math.ceil(total / chunkSize));
    this.result = Bytes.alloc(total);
    this.onProgress = onProgress;
    this.onDone = onDone;
    this.onFail = onFail;

    for (_ in 0...chunkCount)
    {
      attempts.push(0);
      chunkLoaded.push(0);
    }
  }

  /// 该段的预期长度。
  inline function chunkExpected(index:Int):Int
  {
    var start:Int = index * chunkSize;
    var end:Int = Std.int(Math.min(total, start + chunkSize)) - 1;
    return end - start + 1;
  }

  /**
   * 更新某段已收到的字节数。用增量维护总和：进度事件会被 lime 的 8ms 轮询触发得很频繁，
   * 每次都遍历 `chunkLoaded` 没必要。
   */
  function setChunkLoaded(index:Int, loaded:Float):Void
  {
    var clamped:Float = Math.max(0, Math.min(loaded, chunkExpected(index)));
    loadedBytes += clamped - chunkLoaded[index];
    chunkLoaded[index] = clamped;
  }

  public function start():Void
  {
    reportProgress();
    launchNext();
  }

  /**
   * 把并发窗口填满：只要还有空闲额度且还有没派的段，就继续发。
   */
  function launchNext():Void
  {
    while (!settled && activeCount < GameBananaRequest.MAX_CONNECTIONS && nextIndex < chunkCount)
    {
      var index:Int = nextIndex++;
      activeCount++;
      startChunk(index);
    }
  }

  function startChunk(index:Int):Void
  {
    if (settled) return;

    var start:Int = index * chunkSize;
    var end:Int = Std.int(Math.min(total, start + chunkSize)) - 1;
    if (start > end) return;

    var expected:Int = end - start + 1;

    var headers:Array<URLRequestHeader> = [
      new URLRequestHeader('User-Agent', GameBananaRequest.USER_AGENT),
      new URLRequestHeader('Range', 'bytes=$start-$end')
    ];

    var timeout:Float = GameBananaRequest.CHUNK_TIMEOUT_BASE + (expected / GameBananaRequest.MIN_BYTES_PER_SEC);

    var onChunkProgress:Float->Float->Void = function(loaded:Float, _total:Float)
    {
      if (settled) return;
      setChunkLoaded(index, loaded);
      reportProgress();
    };

    var loader:URLLoader = GameBananaRequest.download(url, headers, onChunkProgress, function(chunk:Bytes)
    {
      if (settled) return;
      activeCount--;

      // 服务端不支持分段：这一段拿到的是整个文件。别拼了，退回单连接。
      if (chunk.length != expected)
      {
        settled = true;
        abort();
        GameBananaRequest.fetchBytes(url, onProgress, onDone, onFail, GameBananaRequest.timeoutForBytes(total));
        return;
      }

      result.blit(start, chunk, 0, expected);
      setChunkLoaded(index, expected);
      completed++;
      reportProgress();

      if (completed >= chunkCount)
      {
        settled = true;
        onDone(result);
        return;
      }

      launchNext();
    }, function(message:String)
    {
      if (settled) return;
      activeCount--;

      // 这段要重试/放弃，已经收到的字节数不能算进总进度。
      setChunkLoaded(index, 0);

      if (attempts[index] < MAX_RETRIES)
      {
        attempts[index]++;
        activeCount++;
        // 原地重试这一段，不经过窗口（否则会挤掉一个本该新派的段）。
        startChunk(index);
        return;
      }

      settled = true;
      abort();
      onFail(message);
    }, timeout);

    loaders.push(loader);
  }

  /// 放弃这次并行尝试：关掉还没完成的连接，避免它们继续占带宽。
  function abort():Void
  {
    for (loader in loaders)
    {
      try
      {
        loader.close();
      }
      catch (_:Dynamic) {}
      @:privateAccess loader.__removeAllListeners();
      GameBananaRequest.active.remove(loader);
    }
    loaders.resize(0);
  }

  function reportProgress():Void
  {
    if (onProgress == null) return;

    var ratio:Float = total > 0 ? loadedBytes / total : 0;
    if (ratio > 1) ratio = 1;
    onProgress(ratio);
  }
}
