package funkin.net;

#if sys
import sys.net.Host;
import sys.net.Socket;
import sys.thread.Mutex;
import sys.thread.Thread;

/**
 * 房主侧的监听端：`start(port)` 之后在后台 accept，主线程用 `pollAccepted()` 取。
 *
 * 分开成两个类，是为了让「还没人加入」的等待态不会污染连接本身——
 * `NetSession` 只有在拿到 `NetLink` 之后才认为「已连接」。
 */
class NetHost
{
  final _server:Socket;
  final _mutex:Mutex = new Mutex();
  final _pending:Array<NetLink> = [];

  var _closed:Bool = false;

  function new(server:Socket)
  {
    _server = server;
    Thread.create(acceptLoop);
  }

  public static function start(port:Int):Null<NetHost>
  {
    try
    {
      final server:Socket = new Socket();
      server.bind(new Host('0.0.0.0'), port);
      server.listen(4);
      return new NetHost(server);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  function acceptLoop():Void
  {
    while (!getClosed())
    {
      try
      {
        final client:Socket = _server.accept();
        final link:NetLink = new NetLink(client);

        _mutex.acquire();
        _pending.push(link);
        _mutex.release();
      }
      catch (e:Dynamic)
      {
        break;
      }
    }
  }

  function getClosed():Bool
  {
    _mutex.acquire();
    final value:Bool = _closed;
    _mutex.release();
    return value;
  }

  /** 有人连上来就返回一条连接，否则 null。 */
  public function pollAccepted():Null<NetLink>
  {
    _mutex.acquire();
    final link:Null<NetLink> = _pending.length > 0 ? _pending.shift() : null;
    _mutex.release();
    return link;
  }

  public function close():Void
  {
    _mutex.acquire();
    _closed = true;
    _mutex.release();

    try
    {
      _server.close();
    }
    catch (e:Dynamic) {}
  }
}
#end
