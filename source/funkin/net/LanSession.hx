package funkin.net;

import haxe.Json;
import sys.net.Host;
import sys.net.Socket;
import sys.thread.Mutex;
import sys.thread.Thread;

/**
 * 连接状态。
 */
enum LanState
{
  /** 没连。 */
  Idle;
  /** 主机已开监听，等对手进来。 */
  Hosting;
  /** 正在拨号。 */
  Connecting;
  /** 握手完成，可以发消息。 */
  Connected;
  /** 出错了，`lastError` 里有原因。 */
  Failed;
}

/**
 * 局域网联机会话（一端一套，2 人对战）。
 *
 * ## 为什么是 TCP 直连
 *
 * Psych Online 那套用的是 Colyseus（Node 独立服务器 + 房间匹配 + 中继），
 * 好处是「不用端口映射」，代价是必须有公网服务器。局域网里不需要 NAT 穿透，
 * 两个人直连最省事：一方当主机（listen/accept），另一方拨号（connect），
 * 之后就是对等的两条消息流。
 *
 * ## 协议
 *
 * 一行一条 JSON（`\n` 分隔），字段 `t` 是类型、其余是负载：
 *
 * | `t` | 方向 | 说明 |
 * | --- | --- | --- |
 * | `hello` | 双向，连上即发 | `{name, ver}`：用户名 + 协议版本 |
 * | `ping` / `pong` | 双向 | 心跳，1 秒一次；15 秒没收到任何消息就判掉线 |
 * | `chat` | 双向 | `{text}` |
 * | `bye` | 双向 | `{reason}` |
 *
 * ## 线程模型
 *
 * `sys.net.Socket` 的读是阻塞的，必须放线程里，否则一帧卡到死。所以：
 * 读线程只做「`readLine` → 塞进 `_inbox`」，**所有状态变更和回调都在主线程**
 * （{@link pump}）里发生。这样 Lua / Flixel 那边不用考虑并发。
 *
 * 写不走线程：局域网一次几十字节，阻塞写可以接受。
 */
class LanSession
{
  /** 协议版本。两端不一致直接拒绝，免得字段对不上时出现难查的怪现象。 */
  public static inline var PROTOCOL_VERSION:Int = 1;

  /** 心跳间隔（毫秒）。 */
  static inline var PING_INTERVAL:Int = 1000;

  /** 超过这么久没收到对方任何消息，就认定掉线。 */
  static inline var TIMEOUT:Int = 15000;

  public static var state(get, never):LanState;
  public static var localName(get, never):String;
  public static var remoteName(get, never):String;
  public static var lastError(get, never):String;

  static var _state:LanState = Idle;
  static var _localName:String = '';
  static var _remoteName:String = '';
  static var _lastError:String = '';

  static var _socket:Null<Socket> = null;
  static var _server:Null<Socket> = null;
  static var _running:Bool = false;

  static var _mutex:Mutex = new Mutex();
  static var _inbox:Array<Dynamic> = [];
  static var _lastRecvMs:Float = 0;
  static var _lastPingMs:Float = 0;

  static var _onState:Array<LanState->String->Void> = [];
  static var _onMessage:Array<String->Dynamic->Void> = [];

  static function get_state():LanState return _state;

  static function get_localName():String return _localName;

  static function get_remoteName():String return _remoteName;

  static function get_lastError():String return _lastError;

  /** 注册状态回调。连上 / 掉线 / 失败都会走这里。 */
  public static function onStateChanged(cb:LanState->String->Void):Void
  {
    if (cb != null) _onState.push(cb);
  }

  /** 注册消息回调：`(type, payload)`，不包括协议内部的 hello/ping/pong。 */
  public static function onMessage(cb:String->Dynamic->Void):Void
  {
    if (cb != null) _onMessage.push(cb);
  }

  /** 清掉回调（换界面时调，避免旧界面继续收消息）。 */
  public static function clearListeners():Void
  {
    _onState = [];
    _onMessage = [];
  }

  /**
   * 开主机，监听 `port`，等一个对手进来。
   *
   * @return 立即返回 `false` 表示端口占用之类的即时错误；`true` 只代表「开始等了」，
   *         真正的连上要等 {@link LanState.Connected} 回调。
   */
  public static function host(username:String, port:Int = 7777):Bool
  {
    reset();

    _localName = normaliseName(username);
    _lastError = '';

    try
    {
      final server:Socket = new Socket();
      server.setBlocking(true);
      server.bind(new Host('0.0.0.0'), port);
      server.listen(1);
      _server = server;
    }
    catch (e:Dynamic)
    {
      _lastError = '端口 $port 监听失败：$e';
      _state = Failed;
      notifyState();
      return false;
    }

    _running = true;
    _state = Hosting;
    notifyState();

    Thread.create(function()
    {
      try
      {
        final peer:Socket = _server.accept();
        if (!_running || peer == null) return;

        peer.setBlocking(true);
        _socket = peer;
        startReader();
        // 主机先报名字。
        sendRaw('hello', {name: _localName, ver: PROTOCOL_VERSION});
        _lastRecvMs = nowMs();
      }
      catch (e:Dynamic)
      {
        pushInbox({kind: 'error', text: '接受连接失败：$e'});
      }
    });

    return true;
  }

  /**
   * 作为客户端连到主机。
   *
   * 拨号在线程里做（超时可能几秒），结果通过状态回调回来。
   */
  public static function join(username:String, address:String, port:Int = 7777):Bool
  {
    reset();

    _localName = normaliseName(username);
    _lastError = '';
    _state = Connecting;
    notifyState();

    _running = true;

    Thread.create(function()
    {
      try
      {
        final socket:Socket = new Socket();
        socket.setBlocking(true);
        socket.connect(new Host(address), port);

        if (!_running)
        {
          try
          {
            socket.close();
          }
          catch (e:Dynamic) {}
          return;
        }

        _socket = socket;
        startReader();
        sendRaw('hello', {name: _localName, ver: PROTOCOL_VERSION});
        _lastRecvMs = nowMs();
      }
      catch (e:Dynamic)
      {
        pushInbox({kind: 'error', text: '连不上 $address:$port —— $e'});
      }
    });

    return true;
  }

  /** 主动断开。会尽量先给对方发一条 `bye`。 */
  public static function disconnect(?reason:String = '本地断开'):Void
  {
    if (_state == Connected) sendRaw('bye', {reason: reason});

    _running = false;

    closeSockets();

    if (_state != Idle)
    {
      _state = Idle;
      notifyState();
    }
  }

  /** 发一条业务消息（`hello` / `ping` / `pong` / `bye` 是保留类型，这里会拒绝）。 */
  public static function send(type:String, payload:Dynamic = null):Bool
  {
    if (_state != Connected)
    {
      return false;
    }
    return sendRaw(type, payload);
  }

  /**
   * 主线程每帧调一次：把读线程收到的行派发出去、发心跳、查超时。
   *
   * 不在 `LanSession` 内部起 `FlxTimer` 是为了让调用方决定生命周期
   * （大厅、游戏中、暂停界面都可以各自驱动）。
   */
  public static function pump():Void
  {
    if (!_running) return;

    final lines:Array<Dynamic> = [];
    _mutex.acquire();
    if (_inbox.length > 0)
    {
      for (item in _inbox)
        lines.push(item);
      _inbox = [];
    }
    _mutex.release();

    for (item in lines)
    {
      if (item == null) continue;

      if (Reflect.hasField(item, 'kind'))
      {
        // 读线程报的错 / EOF。
        final kind:String = Reflect.field(item, 'kind');
        if (kind == 'error')
        {
          _lastError = Std.string(Reflect.field(item, 'text'));
          _running = false;
          closeSockets();
          _state = Failed;
          notifyState();
          return;
        }
        if (kind == 'closed')
        {
          _running = false;
          closeSockets();
          _state = Idle;
          notifyState();
          return;
        }
        continue;
      }

      handleLine(Std.string(item));
      if (!_running) return;
    }

    if (_state == Connected)
    {
      final now:Float = nowMs();

      if (now - _lastRecvMs > TIMEOUT)
      {
        _lastError = '和对方失联 ${Std.int((now - _lastRecvMs) / 1000)} 秒了。';
        disconnect('超时');
        _state = Failed;
        notifyState();
        return;
      }

      if (now - _lastPingMs > PING_INTERVAL)
      {
        _lastPingMs = now;
        sendRaw('ping', {at: Std.int(now)});
      }
    }
  }

  // ---- 内部 ----

  static function handleLine(line:String):Void
  {
    final trimmed:String = StringTools.trim(line);
    if (trimmed.length == 0) return;

    var msg:Dynamic = null;
    try
    {
      msg = Json.parse(trimmed);
    }
    catch (e:Dynamic)
    {
      return;
    }

    if (msg == null || !Reflect.hasField(msg, 't')) return;

    final type:String = Std.string(Reflect.field(msg, 't'));
    _lastRecvMs = nowMs();

    switch (type)
    {
      case 'hello':
        final ver:Int = Reflect.hasField(msg, 'ver') ? Std.int(Reflect.field(msg, 'ver')) : 0;
        final name:String = Reflect.hasField(msg, 'name') ? Std.string(Reflect.field(msg, 'name')) : '对手';

        if (ver != PROTOCOL_VERSION)
        {
          _lastError = '对方协议版本 $ver，本机 $PROTOCOL_VERSION，不兼容。';
          disconnect('版本不兼容');
          _state = Failed;
          notifyState();
          return;
        }

        _remoteName = normaliseName(name);
        _state = Connected;
        notifyState();

      case 'ping':
        sendRaw('pong', {at: Reflect.hasField(msg, 'at') ? Reflect.field(msg, 'at') : 0});

      case 'pong':
      // 只用来刷新 `_lastRecvMs`，上面已经刷过了。

      case 'bye':
        _lastError = Reflect.hasField(msg, 'reason') ? Std.string(Reflect.field(msg, 'reason')) : '对方离开了';
        _running = false;
        closeSockets();
        _state = Idle;
        notifyState();

      default:
        for (cb in _onMessage)
          cb(type, msg);
    }
  }

  static function startReader():Void
  {
    Thread.create(function()
    {
      final socket:Socket = _socket;
      if (socket == null) return;

      while (_running && socket == _socket)
      {
        var line:Null<String> = null;
        try
        {
          line = socket.input.readLine();
        }
        catch (e:Dynamic)
        {
          break;
        }

        if (line == null) break;

        _mutex.acquire();
        _inbox.push(line);
        _mutex.release();
      }

      pushInbox({kind: 'closed', text: '对方断开'});
    });
  }

  static function pushInbox(item:Dynamic):Void
  {
    _mutex.acquire();
    _inbox.push(item);
    _mutex.release();
  }

  static function sendRaw(type:String, payload:Dynamic):Bool
  {
    final socket:Socket = _socket;
    if (socket == null) return false;

    final message:Dynamic = payload == null ? {} : payload;
    Reflect.setField(message, 't', type);

    try
    {
      socket.output.writeString(Json.stringify(message) + '\n');
      socket.output.flush();
      return true;
    }
    catch (e:Dynamic)
    {
      _lastError = '发送失败：$e';
      return false;
    }
  }

  static function reset():Void
  {
    _running = false;
    closeSockets();

    _mutex.acquire();
    _inbox = [];
    _mutex.release();

    _remoteName = '';
    _lastError = '';
    _state = Idle;
    _lastRecvMs = 0;
    _lastPingMs = 0;
  }

  static function closeSockets():Void
  {
    final socket:Socket = _socket;
    _socket = null;
    if (socket != null)
    {
      try
      {
        socket.close();
      }
      catch (e:Dynamic) {}
    }

    final server:Socket = _server;
    _server = null;
    if (server != null)
    {
      try
      {
        server.close();
      }
      catch (e:Dynamic) {}
    }
  }

  static function notifyState():Void
  {
    // 复制一份再遍历：回调里常常会改监听器（比如界面切走时 `clearListeners()`）。
    final list:Array<LanState->String->Void> = _onState.copy();
    for (cb in list)
      cb(_state, _lastError);
  }

  /** 用户名收一下：去空白、限长 16、空的给个默认值。 */
  static function normaliseName(name:String):String
  {
    var trimmed:String = name == null ? '' : StringTools.trim(name);
    if (trimmed.length > 16) trimmed = trimmed.substr(0, 16);
    return trimmed.length == 0 ? '玩家' : trimmed;
  }

  static function nowMs():Float
  {
    return haxe.Timer.stamp() * 1000;
  }
}
