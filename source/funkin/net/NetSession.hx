package funkin.net;

#if sys
import haxe.Json;
import sys.thread.Thread;
import funkin.data.song.SongRegistry;
import funkin.play.PlayStatePlaylist;
import funkin.play.song.Song;
import funkin.play.song.Song.SongDifficulty;
import funkin.ui.transition.LoadingState;

/**
 * LAN 联机会话（单例）。
 *
 * 玩法定位：**合作模式 v1** —— 两边都打谱面的玩家侧（bf），
 * 谁先打到某个音符，另一边就只播动画、不重复计分。
 * 这样不必改 PlayState 的对手侧输入/血量方向，任何谱面都能直接联机。
 *
 * 消息（每行一条 JSON）：
 * - `hello  {name,ready,char}`   握手，带用户名 / 准备状态 / 选好的角色
 * - `name   {v}`                 改昵称（大厅里按 N），对方立刻更新显示
 * - `host   {}`                  **房主移交**：发出去的那个人降为客端，收到的那个升为房主
 * - `ready  {v}`                 准备状态变化
 * - `char   {v}`                 大厅里选的角色（各自选自己那一侧）
 * - `pick   {song,diff,variation,inst}`  大厅里的**预选歌**（不重起计时，真正开局再发 `song`）
 * - `song   {song,diff,variation,inst,delay}`  房主定歌：**已解析**的难度/变体/instrumental + 开局预算
 * - `fp     {v}`                 谱面指纹（双方互发，对不上就中止开局）
 * - `songBad{reason}`            某一端载入不了这首歌，另一端一起停
 * - `start  {}`                  房主按下开始（双方都 ready 后）
 * - `key    {dir,down}`          P2 控制对手侧：按键按下/抬起
 * - `time   {v}`                 房主广播歌曲时间（客端补传输延迟后校正）
 * - `ping   {t0}` / `pong {t0}`  客端测 RTT（用于 time 的单程延迟补偿）
 * - `hp     {v}`                 房主广播血条（权威值，客端只显示）
 * - `pause  {}` / `resume {}`    共享暂停意图（只改 `paused`，由两端各自对齐）
 * - `chat   {msg}`               P2P 聊天
 * - `hit    {time,dir}`          玩家侧音符被击中（合作模式遗留，现用于对战计分展示）
 * - `score  {v}`                 本端总分（节流发送）
 * - `res    {name,score,acc,miss,combo}`  结算成绩（对手成绩条）
 * - `bye    {reason}`            断开
 *
 * 房间概念（仿 psych-online）：房主 IP:端口 就是房间码；房主建房后停在等待房间，
 * 客端 JOIN 输入房间码进来；双方在房间里 ready，房主按开始才进歌。
 *
 * 用法：任何有 `update()` 的界面都调一次 `NetSession.update()`；
 * 具体关心哪些事件就在 `on*` 上挂回调。
 */
class NetSession
{
  public static var isHost:Bool = false;

  /** 自己的用户名（去空白、限长 16）。 */
  public static var myName:String = 'Player';

  /** 对方的用户名，握手完成后有值。 */
  public static var peerName(get, never):String;

  static function get_peerName():String
  {
    return _peerName;
  }

  /** 是否已连上（房主端要等有人 accept 才算）。 */
  public static var connected(get, never):Bool;

  static function get_connected():Bool
  {
    return _link != null && !_link.closed;
  }

  /** 最近一次失败原因，给菜单直接显示。 */
  public static var lastError:String = '';

  /** 对方分数（由 `score` 消息更新）。 */
  public static var peerScore(get, never):Int;

  static function get_peerScore():Int
  {
    return _peerScore;
  }

  /**
   * 对手侧（P2）的成绩。**房主是本机统计并广播，客端只读收到的值。**
   *
   * ★ 为什么需要单独一条通道：客端控制的是对手侧，它自己的 `songScore` 恒为 0
   * （客端不做判定，判定全在房主那边跑）。以前结算/记分牌直接读 `songScore`，
   * 于是「控制对手的那一端永远 0 分」—— 这就是 score 失效。
   */
  public static var oppScore(get, never):Int;

  static function get_oppScore():Int
  {
    return _oppScore;
  }

  /** 对手侧有效命中数（sick+good，算完成度用）。 */
  public static var oppGoodHits(get, never):Int;

  static function get_oppGoodHits():Int
  {
    return _oppGoodHits;
  }

  /** 对手侧命中总数（含 bad/shit）。 */
  public static var oppHits(get, never):Int;

  static function get_oppHits():Int
  {
    return _oppHits;
  }

  /** 对手侧 miss 数。 */
  public static var oppMiss(get, never):Int;

  static function get_oppMiss():Int
  {
    return _oppMiss;
  }

  /** 对手侧当前连击 / 最大连击。 */
  public static var oppCombo(get, never):Int;

  static function get_oppCombo():Int
  {
    return _oppCombo;
  }

  public static var oppMaxCombo(get, never):Int;

  static function get_oppMaxCombo():Int
  {
    return _oppMaxCombo;
  }

  /**
   * 本端在大厅里给自己选的角色 id（空串＝用歌曲自带的那位）。
   *
   * 房主打玩家侧（bf 位），客端打对手侧（dad 位），所以「选角色」是各选各的一侧，
   * 不是两个人抢同一个位置。
   */
  public static var myCharacter:String = '';

  /** 对方选的角色 id。 */
  public static var peerCharacter(get, never):String;

  static function get_peerCharacter():String
  {
    return _peerCharacter;
  }

  /** 对方是否 ready（等待房间用）。 */
  public static var peerReady(get, never):Bool;

  static function get_peerReady():Bool
  {
    return _peerReady;
  }

  /** 本机是否 ready（等待房间用）。 */
  public static var myReady(get, never):Bool;

  static function get_myReady():Bool
  {
    return _myReady;
  }

  public static var onPeerJoined:Null<Void->Void> = null;
  public static var onDisconnect:Null<String->Void> = null;

  /** 对方改了昵称（或者刚握手时的名字）。 */
  public static var onPeerName:Null<String->Void> = null;

  /**
   * 房主身份变了（true = 本端现在是房主）。
   *
   * 触发来源两种：本端按 H 移交（本端会收到 false）、收到对方的 `host` 消息（true）。
   * 大厅用它刷新「谁是 ★ / 谁能选歌」。
   */
  public static var onHostChanged:Null<Bool->Void> = null;
  /**
   * 收到房主的选歌（载荷在 `pendingSong` 里）。
   *
   * ★ 以前回调带 `(songId, diff)` 两个参数，接收方自己去查难度；
   * 现在难度/变体/instrumental 都是房主解析好的，参数式回调只会诱导接收方
   * 再退一次难度，所以改成无参 + `pendingSong`。
   */
  public static var onSongRequest:Null<Void->Void> = null;
  /** 收到对方的谱面指纹（等候界面用来核对两边是不是同一份谱）。 */
  public static var onChartFp:Null<String->Void> = null;
  /** 大厅里对方预选了歌（还没开局，刷新显示用）。 */
  public static var onPeerPick:Null<Void->Void> = null;
  /** 对方改了角色。 */
  public static var onPeerCharacter:Null<String->Void> = null;
  /** 对方解析谱面失败（缺歌/缺难度/缺 instrumental），带原因。 */
  public static var onChartFail:Null<String->Void> = null;
  /** 收到对方的结算成绩（结算界面显示对手用）。 */
  public static var onPeerResult:Null<NetResultSummary->Void> = null;
  public static var onNoteHit:Null<Int->Int->Void> = null;
  public static var onPeerScore:Null<Int->Void> = null;
  /** 对手侧成绩刷新（客端收到 `p2s` 时触发，记分牌重画用）。 */
  public static var onOpponentScore:Null<Void->Void> = null;
  /** 对方准备状态变化（等待房间界面刷新）。 */
  public static var onPeerReady:Null<Bool->Void> = null;
  /** 房主按下开始，客端收到后进歌。 */
  public static var onStart:Null<Void->Void> = null;
  /** P2 的按键（对手侧）：dir 0-3，down=true 按下 / false 抬起。 */
  public static var onOpponentKey:Null<Int->Bool->Void> = null;
  /** 房主广播的歌曲时间（毫秒），客端用来同步。 */
  public static var onTimeSync:Null<Float->Void> = null;
  /** 房主广播的血条值（0..2），客端直接显示，不自己算。 */
  public static var onHealth:Null<Float->Void> = null;
  /** 对方请求暂停 / 恢复。 */
  public static var onPeerPause:Null<Void->Void> = null;
  public static var onPeerResume:Null<Void->Void> = null;
  /** P2P 聊天消息：`用户名: 内容`。 */
  public static var onChat:Null<String->String->Void> = null;

  static var _link:Null<NetLink> = null;
  static var _host:Null<NetHost> = null;

  /**
   * 共享的「暂停意图」。
   *
   * 规则只有一条：**本地操作和自己收到的最新消息都往这里写，两边每帧对齐它。**
   * - 本机按暂停 / 继续 → 写这里 + 广播；
   * - 收到 `pause` / `resume` → 只写这里，不回声（防回环）；
   * - 每帧检查：`paused && !isGamePaused` 就暂停，`!paused && isGamePaused` 就继续。
   *
   * 这样即使某条消息丢了、或在状态切换的缝隙里到达，下一帧也会重新收敛；
   * 以前是「收到消息就调一次 pause()/closeSubState()」，只要那次调用被
   * `justUnpaused` 之类的守卫吃掉，两边就永久错开。
   */
  public static var paused:Bool = false;

  /** 房主选定的歌曲载荷：房主本地写入，客端收到 `song` 时写入。 */
  public static var pendingSong:Null<NetSongPick> = null;

  /**
   * `pendingSong` 写入的时刻（`haxe.Timer.stamp()` 秒）。
   *
   * 客端收到 `song` 后还要过场（`FlatWipe` 0.2s）才真正创建等候界面，
   * 那段过场时间必须从开局预算里扣掉，否则客端永远比房主晚进 200ms。
   */
  public static var pendingSongAt:Float = 0;

  /** 从「拿到选歌」到现在过了多少秒。 */
  public static function pendingSongAge():Float
  {
    if (pendingSongAt <= 0) return 0;
    return Math.max(0, haxe.Timer.stamp() - pendingSongAt);
  }

  /** 往返延迟（毫秒）：客端 ping 房主测得，用于补偿 `time` 消息的单程延迟。 */
  public static var rttMs:Float = 0;

  /** 对方结算成绩；结算界面打开时若还没到，会显示「同步中」。 */
  public static var peerResult:Null<NetResultSummary> = null;

  /**
   * 「当前是在大厅里点 S 进的自由游玩」。
   *
   * 为 true 时 `FreeplayState` 的行为整体改道：
   * - 确认选歌不直接开局，而是 `stageSong()` 广播预选、然后**回到大厅**；
   * - 按返回也回大厅，而不是回主菜单；
   * - 退出时不会连带把联机会话关掉。
   *
   * 由 `LanRoomState` 置位、`FreeplayState` 消费并复位。
   */
  public static var lobbyPick:Bool = false;

  /** 正在后台连接：连接结果先攒在这里，主线程 update 再取，避免卡 UI。 */
  static var _pendingLink:Null<NetLink> = null;
  static var _connecting:Bool = false;

  static var _peerName:String = '';
  static var _peerCharacter:String = '';
  static var _peerReady:Bool = false;
  static var _myReady:Bool = false;
  static var _port:Int = DEFAULT_PORT;

  /** 默认端口（没存过偏好、或存的不是合法端口时用它）。 */
  public static inline var DEFAULT_PORT:Int = 5888;

  /** 端口偏好文件。放在游戏根目录，和 `online-name.txt` / `online-rooms.txt` 一起。 */
  static inline var PORT_FILE:String = 'online-port.txt';

  /** 从文件读到的偏好端口；0 = 还没读过。 */
  static var _preferredPort:Int = 0;

  static var _peerScore:Int = 0;

  /** 对手侧（P2）成绩：房主统计，客端由 `p2s` 消息写入。 */
  static var _oppScore:Int = 0;
  static var _oppGoodHits:Int = 0;
  static var _oppHits:Int = 0;
  static var _oppMiss:Int = 0;
  static var _oppCombo:Int = 0;
  static var _oppMaxCombo:Int = 0;
  static var _lastOppSig:String = '';
  static var _lastOppSentAt:Float = 0;
  static var _lastScoreSent:Int = -1;
  static var _lastScoreSentAt:Float = 0.0;

  /** ping 节奏与「最优 RTT」：只让最小的那几个样本影响补偿值，避免偶发卡顿把补偿拉大。 */
  static var _nextPingAt:Float = 0.0;
  static var _rttBest:Float = 0.0;
  static inline var PING_INTERVAL:Float = 0.5;
  static inline var RTT_DECAY_PER_PING:Float = 0.35;

  /** 从「拿到选歌」到「进 LoadingState」的等待预算（毫秒）。 */
  public static inline var SONG_START_DELAY_MS:Float = 2600;

  /** 开房。端口被占用 / 无权监听时返回 false，并把原因写进 `lastError`。 */
  public static function startHost(name:String, port:Int = DEFAULT_PORT):Bool
  {
    // silent=true：切换模式不该弹「对方断开了」——那会连锁触发菜单 refreshStatus。
    shutdown('切换联机模式', true);
    myName = normalizeName(name);
    isHost = true;
    lastError = '';
    // 端口非法（0 / 超范围 / 调用方没传）时退回用户偏好值，别直接 bind 抛异常。
    if (!isValidPort(port)) port = preferredPort();
    _port = port;

    _host = NetHost.start(port);
    if (_host == null)
    {
      lastError = '端口 $port 监听失败（被占用或被防火墙拦了）';
      isHost = false;
      return false;
    }

    return true;
  }

  /**
   * 加入。地址填房主的 LAN IP（同机测试填 127.0.0.1）。
   *
   * ★ TCP connect 是阻塞的（不可达 IP 要等 SYN 超时），所以放到后台线程：
   * 本函数立刻返回，界面不会卡；结果由 `update()` 里的 `_pendingLink` 取。
   */
  public static function join(name:String, address:String, port:Int = DEFAULT_PORT):Bool
  {
    shutdown('切换联机模式', true);
    myName = normalizeName(name);
    isHost = false;
    lastError = '';
    if (!isValidPort(port)) port = preferredPort();
    _port = port;

    if (address == null || address.length == 0)
    {
      lastError = '请填房主 IP';
      return false;
    }

    lastError = '正在连接 $address:$port…';
    _connecting = true;

    final target:String = address;
    Thread.create(function()
    {
      final link:Null<NetLink> = NetLink.connect(target, port);
      // 只有还在等这次连接时才写回（用户中途点了断开/改模式就丢弃）。
      if (_connecting) _pendingLink = link;
    });

    return true;
  }

  /** 是否正在后台连接（菜单显示「连接中…」）。 */
  public static var connecting(get, never):Bool;

  static function get_connecting():Bool
  {
    return _connecting;
  }

  /**
   * 每帧调一次。房主在这里取 accept 结果；两边都在这里分发收到的消息。
   */
  public static function update():Void
  {
    // 取后台线程的连接结果（不可达 IP 的 SYN 超时不再卡主线程）。
    if (_connecting && _pendingLink != null)
    {
      _connecting = false;
      final link:Null<NetLink> = _pendingLink;
      _pendingLink = null;

      if (link == null)
      {
        lastError = '连不上：检查 IP / 防火墙 / 端口';
      }
      else
      {
        _link = link;
        lastError = '';
        send('hello', {name: myName, ready: _myReady, char: myCharacter});
      }
    }

    // 房主：有人连上来才算连上。
    if (_link == null && _host != null)
    {
      final accepted:Null<NetLink> = _host.pollAccepted();
      if (accepted != null)
      {
        _link = accepted;
        send('hello', {name: myName, ready: _myReady, char: myCharacter});
      }
    }

    if (_link == null) return;

    if (_link.closed)
    {
      final reason:String = lastError.length > 0 ? lastError : '对方断开了连接';
      shutdown(reason);
      return;
    }

    // 客端定期 ping：拿往返延迟，房主广播的 `time` 才能补上单程传输时间。
    // 不补这一下，客端永远比房主慢「半个 RTT」（Wi-Fi 下能到 20~40ms）。
    if (!isHost)
    {
      final nowSec:Float = haxe.Timer.stamp();
      if (nowSec >= _nextPingAt)
      {
        _nextPingAt = nowSec + PING_INTERVAL;
        send('ping', {t0: Math.round(nowSec * 1000)});
      }
    }

    for (line in _link.poll())
    {
      final msg:Dynamic = try
      {
        Json.parse(line);
      }
      catch (e:Dynamic) null;

      if (msg == null) continue;

      final type:String = Std.string(Reflect.field(msg, 't') ?? '');

      switch (type)
      {
        case 'hello':
          _peerName = normalizeName(Std.string(Reflect.field(msg, 'name') ?? 'Player'));
          _peerReady = Reflect.field(msg, 'ready') == true;
          _peerCharacter = Std.string(Reflect.field(msg, 'char') ?? '');
          if (onPeerJoined != null) onPeerJoined();
          if (onPeerName != null) onPeerName(_peerName);
          if (onPeerReady != null) onPeerReady(_peerReady);
          if (onPeerCharacter != null) onPeerCharacter(_peerCharacter);

        case 'name':
          _peerName = normalizeName(Std.string(Reflect.field(msg, 'v') ?? 'Player'));
          if (onPeerName != null) onPeerName(_peerName);

        case 'host':
          // 对方把房主交给我们：升权威 + 关掉「发 ping」的客端职责。
          // 注意监听 socket 在原来那台机器上，新房主接不了**新**人（连接本身还在）。
          promoteHost();

        case 'char':
          _peerCharacter = Std.string(Reflect.field(msg, 'v') ?? '');
          if (onPeerCharacter != null) onPeerCharacter(_peerCharacter);

        case 'ready':
          _peerReady = Reflect.field(msg, 'v') == true;
          if (onPeerReady != null) onPeerReady(_peerReady);

        case 'start':
          if (onStart != null) onStart();

        case 'key':
          final dir:Int = Std.int(cast(Reflect.field(msg, 'dir') ?? 0, Float));
          final down:Bool = Reflect.field(msg, 'down') == true;
          if (onOpponentKey != null) onOpponentKey(dir, down);

        case 'time':
          final v:Float = cast(Reflect.field(msg, 'v') ?? 0, Float);
          if (onTimeSync != null) onTimeSync(v);

        case 'hp':
          final v:Float = cast(Reflect.field(msg, 'v') ?? 0, Float);
          if (onHealth != null) onHealth(v);

        case 'pause':
          // 只写共享意图，不在这里直接调 pause()：真正的暂停/恢复由 PlayState 每帧对齐，
          // 这样消息落在状态切换的缝隙里也不会丢。
          paused = true;
          if (onPeerPause != null) onPeerPause();

        case 'resume':
          paused = false;
          if (onPeerResume != null) onPeerResume();

        case 'chat':
          final who:String = Std.string(Reflect.field(msg, 'who') ?? '');
          final text:String = Std.string(Reflect.field(msg, 'msg') ?? '');
          if (onChat != null) onChat(who, text);

        case 'pick':
          // 大厅预选：只写 `pendingSong` 供双方显示，**不动** `pendingSongAt`。
          // 真正开局时房主会再发一次 `song` 把计时重新起头，两边的开局预算才对得上。
          final previewId:String = Std.string(Reflect.field(msg, 'song') ?? '');
          if (previewId.length > 0)
          {
            pendingSong = {
              song: previewId,
              diff: Std.string(Reflect.field(msg, 'diff') ?? 'normal'),
              variation: Std.string(Reflect.field(msg, 'variation') ?? 'default'),
              instrumental: Std.string(Reflect.field(msg, 'inst') ?? ''),
              delay: SONG_START_DELAY_MS
            };
            if (onPeerPick != null) onPeerPick();
          }

        case 'song':
          final songId:String = Std.string(Reflect.field(msg, 'song') ?? '');
          if (songId.length > 0)
          {
            final pickDelay:Float = cast(Reflect.field(msg, 'delay') ?? SONG_START_DELAY_MS, Float);
            final pick:NetSongPick = {
              song: songId,
              diff: Std.string(Reflect.field(msg, 'diff') ?? 'normal'),
              variation: Std.string(Reflect.field(msg, 'variation') ?? 'default'),
              instrumental: Std.string(Reflect.field(msg, 'inst') ?? ''),
              delay: pickDelay > 0 ? pickDelay : SONG_START_DELAY_MS
            };
            pendingSong = pick;
            pendingSongAt = haxe.Timer.stamp();
            if (onSongRequest != null) onSongRequest();
          }

        case 'fp':
          final fp:String = Std.string(Reflect.field(msg, 'v') ?? '');
          if (onChartFp != null) onChartFp(fp);

        case 'songBad':
          final why:String = Std.string(Reflect.field(msg, 'reason') ?? '对方无法载入这首歌');
          if (onChartFail != null) onChartFail(why);

        case 'ping':
          // 只有房主会收到 ping；原样带回 t0，客户端才能算 RTT。
          if (isHost) send('pong', {t0: Reflect.field(msg, 't0')});

        case 'pong':
          if (!isHost)
          {
            final t0:Float = cast(Reflect.field(msg, 't0') ?? 0, Float);
            final nowMs:Float = haxe.Timer.stamp() * 1000;
            final sample:Float = nowMs - t0;
            if (sample > 0 && sample < 2000)
            {
              // 取「近期最小样本」并让它缓慢回升：偶发的一次卡顿不该把补偿值抬高。
              if (_rttBest <= 0 || sample < _rttBest) _rttBest = sample;
              else _rttBest += RTT_DECAY_PER_PING;
              if (_rttBest > 2000) _rttBest = sample;
              rttMs = _rttBest;
            }
          }

        case 'res':
          final summary:NetResultSummary = {
            name: Std.string(Reflect.field(msg, 'name') ?? '对方'),
            score: Std.int(cast(Reflect.field(msg, 'score') ?? 0, Float)),
            accuracy: cast(Reflect.field(msg, 'acc') ?? 0, Float),
            missed: Std.int(cast(Reflect.field(msg, 'miss') ?? 0, Float)),
            maxCombo: Std.int(cast(Reflect.field(msg, 'combo') ?? 0, Float))
          };
          peerResult = summary;
          if (onPeerResult != null) onPeerResult(summary);

        case 'hit':
          final noteTime:Int = Std.int(cast(Reflect.field(msg, 'time'), Float));
          final direction:Int = Std.int(cast(Reflect.field(msg, 'dir'), Float));
          if (onNoteHit != null) onNoteHit(noteTime, direction);

        case 'score':
          _peerScore = Std.int(cast(Reflect.field(msg, 'v'), Float));
          if (onPeerScore != null) onPeerScore(_peerScore);

        case 'p2s':
          // 房主算好的对手侧成绩。客端只读，用来显示「我的分」和结算。
          _oppScore = Std.int(cast(Reflect.field(msg, 'score') ?? 0, Float));
          _oppGoodHits = Std.int(cast(Reflect.field(msg, 'good') ?? 0, Float));
          _oppHits = Std.int(cast(Reflect.field(msg, 'hits') ?? 0, Float));
          _oppMiss = Std.int(cast(Reflect.field(msg, 'miss') ?? 0, Float));
          _oppCombo = Std.int(cast(Reflect.field(msg, 'combo') ?? 0, Float));
          _oppMaxCombo = Std.int(cast(Reflect.field(msg, 'maxCombo') ?? 0, Float));
          if (onOpponentScore != null) onOpponentScore();

        case 'bye':
          final reason:String = Std.string(Reflect.field(msg, 'reason') ?? '对方退出');
          shutdown(reason);
      }
    }
  }

  /**
   * 房主「定歌」：写本地 `pendingSong` 并广播给客端。
   *
   * ★ 传进来的难度/变体/instrumental 必须是**已经按这首歌解析过**的值
   * （`FreeplayState.capsuleOnConfirmDefault` 里 `resolveDifficultyId` 的结果），
   * 不能是界面上下拉框记着的那个 —— 否则客端拿到的是一份不存在的难度。
   *
   * 两边随后都会进 `NetWaitState` 等候 `delay` 毫秒再载入，保证同时开局。
   */
  public static function beginSong(song:Song, difficulty:String, variation:String, ?instrumental:String):NetSongPick
  {
    final pick:NetSongPick = {
      song: song == null ? '' : song.id,
      diff: difficulty == null ? 'normal' : difficulty,
      variation: variation == null ? 'default' : variation,
      instrumental: instrumental == null ? '' : instrumental,
      delay: SONG_START_DELAY_MS
    };

    pendingSong = pick;
    pendingSongAt = haxe.Timer.stamp();

    if (isHost)
      send('song', {
        song: pick.song,
        diff: pick.diff,
        variation: pick.variation,
        inst: pick.instrumental,
        delay: pick.delay
      });

    return pick;
  }

  /**
   * 大厅里「预选」一首歌：写本地 `pendingSong` 并广播 `pick`，**不**开计时。
   *
   * 和 `beginSong()` 的区别就是这一点：大厅里选完歌往往还要等对方 ready / 聊天 / 换角色，
   * 那段等待时间不能算进开局预算里 —— 否则等到真正开始时 `pendingSongAge()` 早就超了，
   * 两端会拿着各自剩余的时间各开各的。开局那一刻再调 `beginSong()` 重新起头。
   */
  public static function stageSong(song:Song, difficulty:String, variation:String, ?instrumental:String):NetSongPick
  {
    final pick:NetSongPick = {
      song: song == null ? '' : song.id,
      diff: difficulty == null ? 'normal' : difficulty,
      variation: variation == null ? 'default' : variation,
      instrumental: instrumental == null ? '' : instrumental,
      delay: SONG_START_DELAY_MS
    };

    pendingSong = pick;
    pendingSongAt = 0;

    if (isHost)
      send('pick', {
        song: pick.song,
        diff: pick.diff,
        variation: pick.variation,
        inst: pick.instrumental
      });

    return pick;
  }

  /** 大厅里改自己的角色（空串＝回到歌曲自带）。 */
  public static function setCharacter(id:String):Void
  {
    myCharacter = id == null ? '' : id;
    send('char', {v: myCharacter});
  }

  /**
   * 某一侧该用哪个角色：`playerSlot=true` 是玩家侧（房主），`false` 是对手侧（客端）。
   *
   * @return 角色 id；本端没选（或对方没选）时返回空串，调用方继续走原来的逻辑。
   */
  public static function slotCharacter(playerSlot:Bool):String
  {
    if (!connected) return '';
    return (isHost == playerSlot) ? myCharacter : _peerCharacter;
  }

  /**
   * 广播本端的谱面指纹（`song|diff@variation|音符数|首尾时间`）。
   * 等候界面收到对方的指纹后逐字比对：不一致＝两边不是同一份谱，直接中止开局。
   */
  public static function sendChartFingerprint(fp:String):Void
  {
    send('fp', {v: fp == null ? '' : fp});
  }

  /** 本端解析谱面失败，告诉对方原因（对方会中止开局，而不是一个人先跑）。 */
  public static function sendChartFail(reason:String):Void
  {
    send('songBad', {reason: reason == null ? '无法载入谱面' : reason});
  }

  /** 结算界面：把自己的成绩发过去，对方结算界面显示「对手」一栏。 */
  public static function sendResult(summary:NetResultSummary):Void
  {
    if (summary == null) return;
    send('res', {
      name: summary.name,
      score: summary.score,
      acc: Math.round(summary.accuracy * 1000) / 1000,
      miss: summary.missed,
      combo: summary.maxCombo
    });
  }

  /** 传输单程延迟估计（毫秒）＝ RTT / 2，`time` 消息校正时补在目标值上。 */
  public static function oneWayMs():Float
  {
    if (rttMs <= 0) return 0;
    return Math.min(rttMs * 0.5, 150);
  }

  /**
   * 写共享暂停意图。
   * @param broadcast 本地操作传 true（通知对方）；收到对方消息时不要广播（防回环）。
   */
  public static function setPaused(v:Bool, broadcast:Bool = true):Void
  {
    final changed:Bool = paused != v;
    paused = v;
    // 值没变就不发包：对方要求继续 → 本端随之 closeSubState → 也会走到这里，
    // 再广播一次就成了「乒乓」（虽然幂等，但没必要）。
    if (!broadcast || !changed) return;
    if (v)
    {
      sendPause();
    }
    else
    {
      sendResume();
    }
  }

  /**
   * 房间码 = 本机 LAN IP:端口，客端 JOIN 时填这个。
   *
   * ★ 判据是「本端是否真的在监听」（`_host != null`），不是 `isHost`：
   * 房主移交之后，新房主虽然有权威、却**没有**监听 socket（TCP 监听在原来那台机器上），
   * 这时候再显示「IP:端口」会让人以为别人能连进来。
   */
  public static function roomCode():String
  {
    if (_host == null) return connected ? '已加入房间' : '';
    final ip:String = NetLink.localIp();
    return (ip.length > 0 ? ip : '127.0.0.1') + ':' + _port;
  }

  /** 本端是否在监听（能接受新的加入）。房主移交后原房主变 false，新房主也是 false。 */
  public static function canAccept():Bool
  {
    return _host != null;
  }

  /** 当前会话端口（UI 显示公网 IP:端口用）。 */
  public static function port():Int
  {
    return _port;
  }

  /** TCP 端口合法范围。 */
  public static function isValidPort(p:Int):Bool
  {
    return p > 0 && p <= 65535;
  }

  /**
   * 用户偏好的端口：读 `online-port.txt`，缺失或非法就回落到 `DEFAULT_PORT`。
   *
   * ★ 只影响「新开的房间」。已经 `startHost()` / `join()` 的会话端口存在 `_port` 里，
   * 中途改偏好既不会也不该改动当前连接——对面是按老端口连着的，改了就是两边说的不是同一个端口。
   */
  public static function preferredPort():Int
  {
    if (_preferredPort > 0) return _preferredPort;

    _preferredPort = DEFAULT_PORT;
    try
    {
      final raw:String = StringTools.trim(sys.io.File.getContent(PORT_FILE));
      final p:Null<Int> = Std.parseInt(raw);
      if (p != null && isValidPort(p)) _preferredPort = p;
    }
    catch (e:Dynamic) {}

    return _preferredPort;
  }

  /** 保存偏好端口。非法值返回 false 且不落盘。 */
  public static function setPreferredPort(p:Int):Bool
  {
    if (!isValidPort(p)) return false;

    _preferredPort = p;
    try
    {
      sys.io.File.saveContent(PORT_FILE, Std.string(p));
    }
    catch (e:Dynamic) {}

    return true;
  }

  /** 切换本机准备状态并同步给对方。 */
  public static function setReady(v:Bool):Void
  {
    _myReady = v;
    send('ready', {v: v});
  }

  /**
   * 房主按下开始。
   *
   * @param force 跳过「双方都 ready」的检查：房主在自由游玩里直接点歌开局时用，
   *              否则客端还停在大厅（不 ready）就收不到 `start`，永远卡在房间。
   */
  public static function sendStart(force:Bool = false):Bool
  {
    if (!isHost || !connected) return false;
    if (!force && (!_myReady || !_peerReady)) return false;
    send('start', {});
    return true;
  }

  /** 打到一个音符就广播一次。time 用 `Std.int(note.strumTime)`，两边谱面相同就能对上。 */
  public static function sendHit(noteTime:Int, direction:Int):Void
  {
    send('hit', {time: noteTime, dir: direction});
  }

  /** P2 按键（对手侧）。只有客端发；房主收到后喂给 opponentStrumline。 */
  public static function sendKey(dir:Int, down:Bool):Void
  {
    send('key', {dir: dir, down: down});
  }

  /** 房主广播歌曲时间；客端收到后平滑校正自己的 Conductor。 */
  public static function sendTime(ms:Float):Void
  {
    if (!isHost) return;
    send('time', {v: Std.int(ms)});
  }

  /** 房主广播血条权威值。 */
  public static function sendHealth(v:Float):Void
  {
    if (!isHost) return;
    send('hp', {v: Math.round(v * 1000) / 1000});
  }

  /** 暂停同步。`byHost` 只是留给人看的标记，接收方不关心。 */
  public static function sendPause():Void
  {
    send('pause', {who: myName});
  }

  public static function sendResume():Void
  {
    send('resume', {who: myName});
  }

  /** P2P 聊天。消息截断到 128 字，避免刷屏。 */
  public static function sendChat(text:String):Void
  {
    if (text == null) return;
    final trimmed:String = StringTools.trim(text);
    if (trimmed.length == 0) return;
    send('chat', {who: myName, msg: trimmed.length > 128 ? trimmed.substr(0, 128) : trimmed});
  }

  /**
   * 分数变化后广播。每 200ms 最多一次，避免每帧发 JSON。
   */
  public static function sendScore(score:Int, force:Bool = false):Void
  {
    if (!connected) return;

    final now:Float = haxe.Timer.stamp();
    if (!force && score == _lastScoreSent) return;
    if (!force && now - _lastScoreSentAt < 0.2) return;

    _lastScoreSent = score;
    _lastScoreSentAt = now;
    send('score', {v: score});
  }

  /**
   * 房主广播「对手侧」（P2）成绩。
   *
   * 客端自己不打玩家侧，所以它的 `songScore` 永远是 0；P2 的真实成绩只有房主
   * 在 `remoteOpponentHit` 里判定得出来。这里把那份统计发过去，客端的记分牌和
   * 结算都读它，否则「控制对手的那一端」看自己永远是 0 分。
   *
   * 值没变就只在 0.5s 后重发一次（保活/防丢），变了立刻发。
   */
  public static function sendOpponentScore(score:Int, goodHits:Int, hits:Int, missed:Int, combo:Int, maxCombo:Int):Void
  {
    if (!isHost || !connected) return;

    // 房主本地也写一份，记分牌两条路径读同一个值。
    _oppScore = score;
    _oppGoodHits = goodHits;
    _oppHits = hits;
    _oppMiss = missed;
    _oppCombo = combo;
    _oppMaxCombo = maxCombo;

    final now:Float = haxe.Timer.stamp();
    final sig:String = '$score:$goodHits:$hits:$missed:$combo:$maxCombo';
    if (sig == _lastOppSig && now - _lastOppSentAt < 0.5) return;

    _lastOppSig = sig;
    _lastOppSentAt = now;
    send('p2s', {
      score: score,
      good: goodHits,
      hits: hits,
      miss: missed,
      combo: combo,
      maxCombo: maxCombo
    });
  }

  static function send(type:String, data:Dynamic):Void
  {
    if (_link == null || _link.closed) return;

    Reflect.setField(data, 't', type);
    _link.sendLine(Json.stringify(data));
  }

  /**
   * 断开并清空状态。
   * @param silent 切换模式时传 true：不触发 `onDisconnect`，
   *               否则菜单回调会连锁 refreshStatus（以前那正是「创建房间卡住」的一环）。
   */
  public static function shutdown(?reason:String, silent:Bool = false):Void
  {
    final why:String = reason == null ? '已断开' : reason;

    // 取消尚未完成的后台连接：结果回来时会被丢弃。
    _connecting = false;
    _pendingLink = null;

    if (_link != null)
    {
      send('bye', {reason: why});
      _link.close();
      _link = null;
    }

    if (_host != null)
    {
      _host.close();
      _host = null;
    }

    _peerName = '';
    _peerCharacter = '';
    _peerScore = 0;
    _oppScore = 0;
    _oppGoodHits = 0;
    _oppHits = 0;
    _oppMiss = 0;
    _oppCombo = 0;
    _oppMaxCombo = 0;
    _lastOppSig = '';
    _lastOppSentAt = 0;
    _peerReady = false;
    _myReady = false;
    _lastScoreSent = -1;
    isHost = false;

    // ★ 断线后必须把「共享暂停意图」放回 false。
    // 否则对方在暂停时掉线，本端会永远认为「应该暂停」，恢复逻辑再也不会跑。
    paused = false;
    peerResult = null;
    pendingSong = null;
    pendingSongAt = 0;
    lobbyPick = false;
    rttMs = 0;
    _rttBest = 0;
    _nextPingAt = 0;

    if (!silent && onDisconnect != null) onDisconnect(why);
  }

  // ========================================================================
  // 房主移交 / 昵称
  // ========================================================================

  /**
   * 把房主身份交给对方（大厅里按 H）。
   *
   * 移交的是「权威」：谁发 `song` / `start` / `time` / `hp` / 判定对手侧命中。
   * **TCP 连接不动**：监听 socket 留在原来那台机器上（这里会关掉），所以
   * - 移交后仍然是一个房主 + 一个客端，消息照旧走同一条连接；
   * - 但「房间码」失效了 —— 别人没法再连进来，也没法把房主「还回去」给一个断线的人。
   *
   * 只在开局前（大厅 / 等候界面）有意义：进入 `PlayState` 以后两端已经按 `isHost`
   * 分好「谁打玩家侧」，这时候换人会让控制侧错位，所以 `LanRoomState` 里只在未开局时允许。
   */
  public static function transferHost():Bool
  {
    if (!isHost || !connected) return false;
    send('host', {});
    demoteHost();
    return true;
  }

  /** 升为房主（收到对方的 `host`）。 */
  static function promoteHost():Void
  {
    isHost = true;
    _nextPingAt = 0; // 房主不发 ping，清掉计划中的那一发
    if (onHostChanged != null) onHostChanged(true);
  }

  /**
   * 降为客端：关掉监听、保留连接。
   *
   * ★ 监听必须真的关：不关的话原房主还占着端口，玩家重开一次 HOST 会 bind 失败，
   * 而界面上又一直显示「能接受加入」——比直接关掉更容易让人误会。
   */
  static function demoteHost():Void
  {
    isHost = false;
    if (_host != null)
    {
      _host.close();
      _host = null;
    }
    _nextPingAt = 0;
    if (onHostChanged != null) onHostChanged(false);
  }

  /** 用户名存档（`online-name.txt`）。菜单和大厅共用同一份，改名在一处生效。 */
  public static inline var NAME_FILE:String = 'online-name.txt';

  public static function loadName():String
  {
    try
    {
      final t:String = StringTools.trim(sys.io.File.getContent(NAME_FILE));
      if (t.length > 0) return t.substr(0, 16);
    }
    catch (e:Dynamic) {}
    return 'Player';
  }

  public static function saveName(name:String):Void
  {
    try
    {
      sys.io.File.saveContent(NAME_FILE, normalizeName(name));
    }
    catch (e:Dynamic) {}
  }

  /**
   * 改自己的昵称：写本地 + 落盘 + 广播。
   *
   * @return 名字不合法（全空白）时返回 false，保持不变。
   */
  public static function setMyName(name:String):Bool
  {
    if (name == null || StringTools.trim(name).length == 0) return false;
    myName = normalizeName(name);
    saveName(myName);
    if (connected) send('name', {v: myName});
    return true;
  }

  static function normalizeName(name:String):String
  {
    if (name == null) return 'Player';
    final trimmed:String = StringTools.trim(name);
    if (trimmed.length == 0) return 'Player';
    return trimmed.length > 16 ? trimmed.substr(0, 16) : trimmed;
  }

  // ---- 开局辅助 ----

  /**
   * 把房主那份选歌载荷**严格**解析成本地谱面：难度 / 变体 / instrumental 一档都不许退。
   *
   * ★ 这里以前是「难度不存在就退到 `listDifficulties()[0]`」。看着友好，实际是
   * 「歌曲不一致」的根源：房主打 `hard`，客端悄悄退到 `easy`，两边音符对不上，
   * 分数、血量、命中全乱。现在退不了就返回 null + `lastError`，
   * 由 `NetWaitState` 广播 `songBad` 中止开局，让玩家先去统一模组。
   *
   * @return 解析好的谱面；失败返回 null（原因在 `lastError`）。
   */
  public static function resolvePickChart(pick:NetSongPick):Null<SongDifficulty>
  {
    if (pick == null)
    {
      lastError = '没有收到选歌信息';
      return null;
    }

    var song:Null<Song> = SongRegistry.instance.fetchEntry(pick.song, {variation: pick.variation});
    if (song != null && SongRegistry.instance.isPsychSongPending(song.id))
    {
      // Psych/Codename 歌可能还只是外壳（谱面要选中后异步加载）：开歌前同步补齐。
      final loadedSong:Null<Song> = SongRegistry.instance.ensurePsychSongLoaded(song.id);
      if (loadedSong != null) song = loadedSong;
    }
    if (song == null)
    {
      lastError = '本机没有歌曲 "${pick.song}"@${pick.variation}：双方要用同一套模组';
      return null;
    }

    song.cacheCharts(true);

    final chart:Null<SongDifficulty> = song.getDifficulty(pick.diff, pick.variation);
    if (chart == null)
    {
      lastError = '本机没有 "${pick.song}" 的难度 "${pick.diff}"@${pick.variation}';
      return null;
    }

    if (chart.notes == null)
    {
      lastError = '谱面 "${pick.song}"@"${pick.diff}" 读不出来（文件缺失或格式坏了）';
      return null;
    }

    return chart;
  }

  /**
   * 谱面指纹：`歌曲|难度@变体|音符数|首音符|末音符|顺序哈希`。
   *
   * 两边各自算一遍再逐字比对 —— 光比「歌名+难度」发现不了
   * 「同一个难度 id 但谱面文件不一样」（换过模组版本、各自改过谱）这种情况。
   * 顺序哈希取的是 `time + data` 的滚动值，改动一个音符的位置/方向就会变。
   */
  public static function chartFingerprint(chart:SongDifficulty):String
  {
    if (chart == null || chart.notes == null) return '';

    var count:Int = 0;
    var first:Float = 0;
    var last:Float = 0;
    var hash:Int = 17;

    for (note in chart.notes)
    {
      if (note == null) continue;
      if (count == 0)
      {
        first = note.time;
        last = note.time;
      }
      else
      {
        if (note.time < first) first = note.time;
        if (note.time > last) last = note.time;
      }
      count++;
      hash = (hash * 31 + Std.int(note.time) + note.data * 7) & 0x7FFFFFFF;
    }

    return chart.song.id + '|' + chart.difficulty + '@' + chart.variation
      + '|' + count + '|' + Std.int(first) + '|' + Std.int(last) + '|' + hash;
  }

  /**
   * 客端收到 `song` 后直接用这份载荷开歌（不经过等候界面时的兜底入口）。
   *
   * 和以前不同：难度 / 变体 / instrumental 全部照搬，解析不出来就返回 false，
   * 绝不自己换一档难度。
   */
  public static function startSongById(songId:String, difficulty:String, ?variation:String, ?instrumental:String):Bool
  {
    final pick:NetSongPick = {
      song: songId,
      diff: difficulty == null ? funkin.util.Constants.DEFAULT_DIFFICULTY : difficulty,
      variation: variation == null ? funkin.util.Constants.DEFAULT_VARIATION : variation,
      instrumental: instrumental == null ? '' : instrumental,
      delay: 0
    };

    final chart:Null<SongDifficulty> = resolvePickChart(pick);
    if (chart == null) return false;

    PlayStatePlaylist.isStoryMode = false;
    LoadingState.loadPlayState({
      targetSong: chart.song,
      targetDifficulty: chart.difficulty,
      targetVariation: chart.variation,
      targetInstrumental: pick.instrumental.length > 0 ? pick.instrumental : null,
      practiceMode: false,
      minimalMode: false
    }, true);

    return true;
  }
}
#end
