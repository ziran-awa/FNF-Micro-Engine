package funkin.ui.net;

#if sys
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.net.NetSession;
import funkin.net.NetSongPick;
import funkin.play.song.Song.SongDifficulty;
import funkin.ui.MusicBeatState;
import funkin.ui.transition.FlatWipe;
import funkin.ui.transition.LoadingState;
import funkin.util.L10n;

/**
 * 联机「等候」State —— 选歌定下来之后、真正进歌之前的同步闸门。
 *
 * ## 为什么需要它
 * 以前房主选完歌直接 `LoadingState.loadPlayState()`，客端收到 `song` 也自己直接载入：
 * 两边**各载各的、各倒数各的**，载入耗时差多少，歌就错开多少；难度再各自退一档，
 * 就变成两首不同的歌。
 *
 * ## 状态流转
 * **进入**：
 * 1. 房主：在大厅里按开始（`LanRoomState.startGame()`）⇒ `NetSession.beginSong()` 把 `song`
 *    重发一遍（开局计时归零）后切到本 State；
 * 2. 客端：收到 `start`（`song` 已在同一条 TCP 流上先到）⇒ 切到本 State。
 *    也兼容老路径：`FreeplayState` 里房主确认选歌后直接 `beginSong` + 切过来。
 *
 * **退出**：
 * 1. 正常：等候计时到点（两边同一个 `delay`，见 `NetSongPick.delay`）⇒
 *    `LoadingState.loadPlayState()` ⇒ `PlayState`；
 * 2. 异常：本端解析不了谱面 / 对方 `songBad` / 双方谱面指纹不一致 ⇒
 *    停在原地显示原因，不再自动进歌，ESC 退出房间；
 * 3. 主动：ESC ⇒ `NetSession.shutdown()` ⇒ `OnlineMenuState`；
 * 4. 被动：对方断开（`onDisconnect`）⇒ 显示提示，ESC 退出。
 *
 * ## 期间做的事
 * - 严格解析房主给的 歌/难度/变体/instrumental（`NetSession.resolvePickChart`）；
 * - 算本端谱面指纹并广播（`fp`），同时比对对方的指纹 —— 这是「保证双方是同一份谱」
 *   的最后一道闸；歌名难度一样但谱面文件不同，也能在这里拦下来。
 */
class NetWaitState extends MusicBeatState
{
  static inline var FONT:Int = 22;
  /** 到点后最多再等多久对方的指纹（毫秒）：等不到就自己先开，别把整局卡死。 */
  static inline var FP_GRACE_MS:Float = 4000;

  var pick:Null<NetSongPick> = null;
  var chart:Null<SongDifficulty> = null;

  /** 本端/对方谱面指纹。 */
  var myFp:String = '';
  var peerFp:String = '';
  var fpChecked:Bool = false;

  /** 非空＝这局不开了，界面显示原因。 */
  var errorMsg:String = '';

  /** 到点开局的本地时刻（`haxe.Timer.stamp()` 秒）。 */
  var startAtSec:Float = 0;
  /** 本界面实际等的总时长（秒），进度条按它算。 */
  var waitTotal:Float = 1;
  var launched:Bool = false;

  var titleText:FlxText;
  var songText:FlxText;
  var playerText:FlxText;
  var statusText:FlxText;
  var tipText:FlxText;
  var barBg:FlxSprite;
  var barFill:FlxSprite;

  override function create():Void
  {
    super.create();

    pick = NetSession.pendingSong;

    final bg:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF141428);
    bg.scrollFactor.set(0, 0);
    add(bg);

    titleText = new FlxText(0, 52, 0, L10n.t('online.wait.等候开局_25dfc2'), 40);
    titleText.setFormat(Paths.uiFont(), 40, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    titleText.screenCenter(X);
    titleText.scrollFactor.set(0, 0);
    add(titleText);

    songText = new FlxText(0, 132, FlxG.width - 120, '', 26);
    songText.setFormat(Paths.uiFont(), 26, 0x4DE1FF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    songText.screenCenter(X);
    songText.scrollFactor.set(0, 0);
    add(songText);

    playerText = new FlxText(0, 196, FlxG.width - 120, '', FONT);
    playerText.setFormat(Paths.uiFont(), FONT, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    playerText.screenCenter(X);
    playerText.scrollFactor.set(0, 0);
    add(playerText);

    barBg = new FlxSprite().makeGraphic(560, 14, 0xFF000000);
    barBg.alpha = 0.6;
    barBg.screenCenter(X);
    barBg.y = 260;
    barBg.scrollFactor.set(0, 0);
    add(barBg);

    barFill = new FlxSprite().makeGraphic(560, 14, 0xFF4DE1FF);
    barFill.x = barBg.x;
    barFill.y = barBg.y;
    barFill.scrollFactor.set(0, 0);
    add(barFill);

    statusText = new FlxText(0, 300, FlxG.width - 100, '', FONT);
    statusText.setFormat(Paths.uiFont(), FONT, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    statusText.screenCenter(X);
    statusText.scrollFactor.set(0, 0);
    add(statusText);

    tipText = new FlxText(0, FlxG.height - 80, 0, L10n.t('online.wait.ESC离开房间_cfec4a'), 18);
    tipText.setFormat(Paths.uiFont(), 18, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    tipText.screenCenter(X);
    tipText.scrollFactor.set(0, 0);
    add(tipText);

    #if mobile
    // 手机上没有 ESC：左下给一个可见的退出按钮（回调和 ESC 走同一条 leave()）。
    addBackButton(24, FlxG.height - 132, FlxColor.WHITE, leave, 0.3, true);
    #end

    // 回调：对方的指纹 / 失败原因 / 掉线。切 State 时在 destroy 里撤掉。
    NetSession.onChartFp = function(fp:String)
    {
      peerFp = fp;
      compareFingerprints();
    };
    NetSession.onChartFail = function(reason:String)
    {
      if (errorMsg.length > 0) return;
      errorMsg = L10n.t('online.wait.对方无法载入这首歌_27b090') + reason;
      tipText.text = L10n.t('online.wait.ESC离开房间先统一_feca83');
    };
    NetSession.onDisconnect = function(reason:String)
    {
      if (errorMsg.length > 0) return;
      errorMsg = L10n.t('online.wait.对方断开_eabd04') + reason;
      tipText.text = L10n.t('online.wait.ESC离开房间_cfec4a');
    };

    if (pick == null)
    {
      errorMsg = L10n.t('online.wait.没有收到选歌信息会话_c6ac69');
      startAtSec = haxe.Timer.stamp();
      tipText.text = L10n.t('online.wait.ESC返回联机菜单_d85871');
      refreshTexts();
      return;
    }

    // 开局时刻按「收到选歌」那一瞬间算：客端收到消息后还要过 0.2s 的 FlatWipe 才来到这里，
    // 不把这段扣掉，客端就永远比房主晚进 200ms。
    final budget:Float = pick.delay / 1000.0;
    final spent:Float = NetSession.pendingSongAge();
    final remain:Float = Math.max(budget - spent, 0.15);
    waitTotal = Math.max(remain, 0.001);
    startAtSec = haxe.Timer.stamp() + remain;

    chart = NetSession.resolvePickChart(pick);
    if (chart == null)
    {
      errorMsg = NetSession.lastError;
      // 让房主也别干等：直接把自己的失败原因发过去，对方会一起停下。
      NetSession.sendChartFail(errorMsg);
      refreshTexts();
      return;
    }

    myFp = NetSession.chartFingerprint(chart);
    NetSession.sendChartFingerprint(myFp);
    compareFingerprints();

    refreshTexts();
  }

  /**
   * 指纹比对。空指纹（对方还没算完 / 老版本）不算不一致，保持「等待」。
   */
  function compareFingerprints():Void
  {
    if (myFp.length == 0 || peerFp.length == 0) return;
    if (myFp == peerFp)
    {
      fpChecked = true;
      return;
    }
    if (errorMsg.length > 0) return;
    errorMsg = L10n.t('online.wait.双方谱面不一致同一首_c32c57');
    tipText.text = L10n.t('online.wait.ui_ESC离开房间_cfec4a');
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    NetSession.update();

    if (launched) return;

    final now:Float = haxe.Timer.stamp();
    final left:Float = startAtSec - now;

    if (barFill != null)
    {
      final ratio:Float = waitTotal <= 0 ? 1 : (1.0 - left / waitTotal).clamp(0, 1);
      barFill.scale.x = ratio;
      barFill.updateHitbox();
    }

    if (errorMsg.length == 0)
    {
      if (fpChecked)
        statusText.text = left > 0
          ? L10n.t('online.wait.双方谱面一致0ms后_57e909', [Math.ceil(left * 1000)])
          : L10n.t('online.wait.双方谱面一致正在进入_54ffc5');
      else if (peerFp.length == 0)
        statusText.text = L10n.t('online.wait.已载入谱面等待对方确_f9221f');
      else
        statusText.text = L10n.t('online.wait.正在核对谱面_fbedbd');
    }

    if (FlxG.keys.justPressed.ESCAPE || controls.BACK_P)
    {
      leave();
      return;
    }

    if (errorMsg.length > 0) return;

    // 到点：房主等对方的指纹（最多再等 FP_GRACE_MS），客端到点就走。
    final canStart:Bool = now >= startAtSec && (!NetSession.isHost || fpChecked || now >= startAtSec + FP_GRACE_MS / 1000.0);
    if (canStart) launch();
  }

  function refreshTexts():Void
  {
    if (pick != null)
    {
      songText.text = '${pick.song}   [${pick.diff}@${pick.variation}]'
        + (pick.instrumental.length > 0 ? '   inst: ${pick.instrumental}' : '');
    }
    else
    {
      songText.text = '';
    }

    final me:String = NetSession.myName;
    final peer:String = NetSession.peerName.length > 0 ? NetSession.peerName : L10n.t('online.wait.对方_a41d57');
    playerText.text = '${NetSession.isHost ? "★ " : ""}$me   VS   $peer';

    if (errorMsg.length > 0) statusText.text = errorMsg;
  }

  function launch():Void
  {
    if (launched || chart == null) return;
    launched = true;

    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);

    // 记牢这一局的选歌信息：PlayState 结算/重开都要用到同一份难度与变体。
    funkin.play.PlayStatePlaylist.isStoryMode = false;

    LoadingState.loadPlayState({
      targetSong: chart.song,
      targetDifficulty: chart.difficulty,
      targetVariation: chart.variation,
      targetInstrumental: pick != null && pick.instrumental.length > 0 ? pick.instrumental : null,
      practiceMode: false,
      minimalMode: false
    }, true);
  }

  function leave():Void
  {
    // 先摘掉自己的断线回调，免得 shutdown 里那条 onDisconnect 又去改已经要销毁的文本。
    NetSession.onChartFp = null;
    NetSession.onChartFail = null;
    NetSession.onDisconnect = null;
    NetSession.shutdown('离开等候界面');
    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.6);
    FlatWipe.coverState(0.3, () -> FlxG.switchState(() -> new OnlineMenuState()));
  }

  override function destroy():Void
  {
    NetSession.onChartFp = null;
    NetSession.onChartFail = null;
    NetSession.onDisconnect = null;
    super.destroy();
  }
}
#end
