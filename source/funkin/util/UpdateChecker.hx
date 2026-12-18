package funkin.util;

import funkin.api.github.GitHubRelease;
import funkin.api.github.GitHubReleases;
import funkin.ui.MusicBeatState;
import funkin.ui.flat.FlatDialog;

/**
 * 启动时的「检查更新」（仿 source-nf 的 `InitState` 版本检查 + `OutdatedState` 提示）。
 *
 * 流程：
 * 1. `InitState.create()` 调 {@link start}，异步查一次 GitHub Releases（不阻塞启动）；
 * 2. 标题页 / 主菜单在合适的时机调 {@link promptIfOutdated}，发现有新版本就弹一次提示；
 * 3. 玩家点「前往下载」打开 Release 页面，「以后再说」/ ESC / 点空白都只关窗。
 *
 * 与 source-nf 的差别只有三处，都是为了适配本项目的结构：
 * - 版本号比较对象是 `CN_VERSION`（汉化版自己的版本），不是上游 FNF 的版本；
 * - 更新源用 GitHub Releases API，而不是仓库里的 `gitVersion.txt`（见 `GitHubReleases`）；
 * - 提示用项目统一的 `FlatDialog`，而不是整屏黑底的 `OutdatedState`。
 *
 * 仓库没配置（`Constants.UPDATE_GITHUB_REPO` 为空）时整个流程直接跳过。
 */
@:nullSafety
class UpdateChecker
{
  /**
   * 最新正式版的信息；还没查完 / 查询失败 / 未配置时都是 `null`。
   */
  public static var latest(default, null):Null<GitHubRelease> = null;

  /// 查询是否已经有结果（成功、失败、未配置都算「有结果」）。UI 靠它决定要不要再等一会儿。
  public static var finished(default, null):Bool = false;

  /// 是否已经发起过请求（`start()` 只生效一次）。
  static var requested:Bool = false;

  /// 本次启动是否已经弹过提示，保证只打扰玩家一次。
  static var prompted:Bool = false;

  /**
   * 发起检查。重复调用无副作用。
   */
  public static function start():Void
  {
    if (requested) return;
    requested = true;

    if (!GitHubReleases.isConfigured())
    {
      finished = true;
      return;
    }

    GitHubReleases.fetchLatest(function(release:Null<GitHubRelease>):Void
    {
      latest = release;
      finished = true;

      if (release != null)
      {
        trace('[UpdateCheck] 最新版本 ' + release.tag + '，当前版本 v' + Constants.CN_VERSION + (isOutdated() ? '（可更新）' : '（已是最新）'));
      }
    });
  }

  /**
   * 远端版本是否比本地（`CN_VERSION`）新。
   *
   * 只比较 `major.minor.patch`：tag 里的 `v` 前缀、`-hotfix` / `+build` 这类后缀都忽略，
   * 毕竟这里只是「要不要提示玩家去看一眼」，不需要 semver 的完整语义。
   */
  public static function isOutdated():Bool
  {
    final release:Null<GitHubRelease> = latest;
    if (release == null) return false;

    final remote:Null<Array<Int>> = parseVersion(release.tag);
    final local:Null<Array<Int>> = parseVersion(Constants.CN_VERSION);
    if (remote == null || local == null) return false;

    for (i in 0...3)
    {
      if (remote[i] > local[i]) return true;
      if (remote[i] < local[i]) return false;
    }
    return false;
  }

  /**
   * 发现新版本时在 `state` 上弹一次提示。
   *
   * @param state 要挂弹窗的界面。
   * @param onDismiss 弹窗以任何方式关掉之后执行（用来接启动公告这类「排在更新提示后面」的弹窗）。
   * @return 是否弹了（没有更新 / 本会话已经弹过时为 `false`）。
   */
  public static function promptIfOutdated(state:MusicBeatState, ?onDismiss:Null<Void->Void>):Bool
  {
    if (prompted) return false;

    final release:Null<GitHubRelease> = latest;
    if (release == null || !isOutdated()) return false;

    // 闭包里用的是这个非空局部变量：`release` 本身是可空的，流程收窄不跨闭包。
    final info:GitHubRelease = release;
    prompted = true;

    final body:String = '当前版本：v' + Constants.CN_VERSION + '\n'
      + '最新版本：' + info.tag + '\n\n'
      + '点「前往下载」打开 GitHub Releases 页面获取新版本。';

    final dialog:FlatDialog = new FlatDialog('发现新版本', body, [
      {
        label: '以后再说',
        callback: onDismiss
      },
      {
        label: '前往下载',
        accent: true,
        callback: function():Void
        {
          WindowUtil.openURL(info.url);
          if (onDismiss != null) onDismiss();
        }
      }
    ]);

    state.openSubState(dialog);
    return true;
  }

  /**
   * 把一个版本字符串宽松地解析成 `[major, minor, patch]`。
   *
   * 容忍 `v1.2.0` / `1.2` / `1.2.0-hotfix.1` / `release-1.2.0` 这些写法；
   * 完全解析不出数字时返回 `null`（宁可不提示，也不要误报）。
   */
  static function parseVersion(raw:Null<String>):Null<Array<Int>>
  {
    if (raw == null) return null;

    var text:String = StringTools.trim(raw);

    // 跳过 `v` / `release-` 之类的前缀，从第一个数字开始。
    while (text.length > 0 && !isDigit(text.charAt(0))) text = text.substr(1);
    if (text.length == 0) return null;

    final result:Array<Int> = [];
    for (part in text.split('.'))
    {
      var digits:String = '';
      for (i in 0...part.length)
      {
        final c:String = part.charAt(i);
        if (!isDigit(c)) break;
        digits += c;
      }

      // `1.2.x` 这种解析中断的，后面的段也都不用看了。
      if (digits.length == 0) break;

      final value:Null<Int> = Std.parseInt(digits);
      if (value == null) break;

      result.push(value);
      if (result.length == 3) break;
    }

    if (result.length == 0) return null;
    while (result.length < 3) result.push(0);

    return result;
  }

  static inline function isDigit(c:String):Bool
  {
    if (c.length == 0) return false;
    final code:Int = StringTools.fastCodeAt(c, 0);
    return code >= 48 && code <= 57; // '0'..'9'
  }
}
