package funkin.api.github;

import flixel.util.FlxTimer;
import funkin.util.Constants;
import haxe.Json;
import openfl.events.Event;
import openfl.events.HTTPStatusEvent;
import openfl.events.IOErrorEvent;
import openfl.events.SecurityErrorEvent;
import openfl.net.URLLoader;
import openfl.net.URLLoaderDataFormat;
import openfl.net.URLRequest;
import openfl.net.URLRequestHeader;

/**
 * GitHub Releases 的只读客户端：`GET /repos/{owner}/{repo}/releases/latest`。
 *
 * 仓库写在 {@link Constants.UPDATE_GITHUB_REPO}（`owner/repo`），留空时什么都不做。
 *
 * 为什么不照抄 source-nf 的 `haxe.Http` + `Thread`：桌面端确实能用，但 HTML5 没有线程，
 * 而且同步请求会把渲染帧卡住。这里用 `URLLoader`（全平台异步），和项目里
 * `GameBananaRequest` 同一套写法 —— 包括「必须自己持有 loader 的强引用，否则回调永远不来」。
 */
class GitHubReleases
{
  static inline final API_ROOT:String = 'https://api.github.com/repos/';

  /// 这是个很小的 JSON，15 秒足够；断网 / 被墙时靠它收尾。
  static inline final REQUEST_TIMEOUT:Float = 15.0;

  /// 在途 loader 的强引用。
  static var active:Array<URLLoader> = [];

  /**
   * 是否配置了仓库。没配置时调用方应该直接跳过，不走任何网络。
   */
  public static function isConfigured():Bool
  {
    final repo:String = Constants.UPDATE_GITHUB_REPO;
    return repo != null && StringTools.trim(repo).length > 0;
  }

  /**
   * 拉最新正式版（草稿与预发布版 GitHub 不会放进 `latest`）。
   *
   * 失败、未配置、仓库里还没有 Release 时都会回调 `onDone(null)`，调用方只判空即可。
   */
  public static function fetchLatest(onDone:Null<GitHubRelease>->Void, ?onFail:String->Void):Void
  {
    if (!isConfigured())
    {
      onDone(null);
      return;
    }

    final url:String = API_ROOT + StringTools.trim(Constants.UPDATE_GITHUB_REPO) + '/releases/latest';

    final loader:URLLoader = new URLLoader();
    loader.dataFormat = URLLoaderDataFormat.TEXT;

    final request:URLRequest = new URLRequest(url);
    // GitHub 的 API 要求带 User-Agent，空 UA 会直接 403。
    request.requestHeaders = [
      new URLRequestHeader('User-Agent', 'FunkinCN-UpdateChecker/1.0'),
      new URLRequestHeader('Accept', 'application/vnd.github+json'),
    ];

    var finished:Bool = false;
    active.push(loader);

    final timer:FlxTimer = new FlxTimer();

    function finish():Void
    {
      finished = true;
      timer.cancel();
      active.remove(loader);
    }

    function fail(message:String):Void
    {
      if (finished) return;
      finish();

      trace('[UpdateCheck] ' + message);
      if (onFail != null) onFail(message);
      onDone(null);
    }

    loader.addEventListener(Event.COMPLETE, function(_:Event)
    {
      if (finished) return;
      finish();
      onDone(parse(Std.string(loader.data)));
    });

    loader.addEventListener(IOErrorEvent.IO_ERROR, function(event:IOErrorEvent) fail('网络错误：' + event.text));
    loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function(event:SecurityErrorEvent) fail('安全错误：' + event.text));
    loader.addEventListener(HTTPStatusEvent.HTTP_STATUS, function(event:HTTPStatusEvent)
    {
      // 403/404 会先来 STATUS、再来 COMPLETE，所以这里必须把请求判死。
      if (event.status >= 400) fail('服务器返回 HTTP ' + event.status);
    });

    timer.start(REQUEST_TIMEOUT, function(_:FlxTimer) fail('请求超时'));

    try
    {
      loader.load(request);
    }
    catch (e:Dynamic)
    {
      fail('请求失败：' + Std.string(e));
    }
  }

  /**
   * 解析 GitHub 的返回。字段缺失 / 不是 JSON 时返回 `null`。
   *
   * 单独拆出来是为了能拿 curl 存下来的 JSON 直接验证解析，不用真联网。
   */
  public static function parse(jsonText:Null<String>):Null<GitHubRelease>
  {
    if (jsonText == null || jsonText.length == 0) return null;

    try
    {
      final root:Dynamic = Json.parse(jsonText);
      if (root == null) return null;

      final tag:Null<String> = readField(root, 'tag_name');
      if (tag == null || tag.length == 0) return null;

      final url:Null<String> = readField(root, 'html_url');
      if (url == null || url.length == 0) return null;

      return {
        tag: tag,
        name: readField(root, 'name') ?? '',
        url: url
      };
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function readField(root:Dynamic, name:String):Null<String>
  {
    final value:Dynamic = Reflect.field(root, name);
    return value == null ? null : Std.string(value);
  }
}
