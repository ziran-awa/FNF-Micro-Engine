package funkin.net;

#if sys
import haxe.io.BytesBuffer;
import sys.net.Host;
import sys.net.Socket;
import sys.thread.Mutex;
import sys.thread.Thread;

/**
 * 一条 LAN TCP 连接的薄封装。
 *
 * 协议是**行协议**：每条消息是一行 UTF-8 JSON，以 `\n` 结尾。这样既不用自己写
 * 长度前缀/粘包处理，调试时也能直接看日志。
 *
 * hxcpp 的 `sys.net.Socket` 是阻塞的，所以**读取跑在独立线程**里：
 * 主线程只 `poll()` 已收完整行，永远不会因为等网络卡住渲染。
 *
 * 不用 WebSocket / 独立服务器：参考项目 `Funkin-Psych-Online` 走的是
 * `ws://` + 专用 Node 服务器 + 账号系统，对「局域网两人联机」太重。
 */
class NetLink
{
  /** 建好连接后读线程会一直读，直到对端关闭或 `close()` 被调用。 */
  final _socket:Socket;
  final _mutex:Mutex = new Mutex();
  final _lines:Array<String> = [];

  var _closed:Bool = false;

  public function new(socket:Socket)
  {
    _socket = socket;
    Thread.create(readLoop);
  }

  public var closed(get, never):Bool;

  function get_closed():Bool
  {
    _mutex.acquire();
    final value:Bool = _closed;
    _mutex.release();
    return value;
  }

  /**
   * 主动连接。失败返回 null，错误信息由调用方自己拼（这里不抛，联机失败不该炸游戏）。
   */
  public static function connect(address:String, port:Int, timeoutMs:Int = 4000):Null<NetLink>
  {
    if (address == null || address.length == 0) address = '127.0.0.1';

    try
    {
      final socket:Socket = new Socket();
      socket.setBlocking(true);
      socket.connect(new Host(address), port);
      return new NetLink(socket);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  /**
   * 写一整行（自动补 `\n`）。返回 false 表示连接已经断了。
   */
  public function sendLine(line:String):Bool
  {
    if (line == null) return false;

    _mutex.acquire();
    final isClosed:Bool = _closed;
    _mutex.release();
    if (isClosed) return false;

    try
    {
      _socket.output.writeString(line + '\n');
      _socket.output.flush();
      return true;
    }
    catch (e:Dynamic)
    {
      markClosed();
      return false;
    }
  }

  /**
   * 取走当前收齐的所有行。主线程每帧调一次。
   */
  public function poll():Array<String>
  {
    _mutex.acquire();
    final result:Array<String> = _lines.copy();
    _lines.resize(0);
    _mutex.release();
    return result;
  }

  /** 摘掉连接。读线程会在下一次 read 时失败并自行退出。 */
  public function close():Void
  {
    markClosed();
    try
    {
      _socket.close();
    }
    catch (e:Dynamic) {}
  }

  function markClosed():Void
  {
    _mutex.acquire();
    _closed = true;
    _mutex.release();
  }

  /**
   * 逐字节读到 `\n`。用 `BytesBuffer` 攒字节再 `toString()`，
   * 这样中文用户名（UTF-8 多字节）不会被拆坏。
   */
  function readLoop():Void
  {
    var buffer:BytesBuffer = new BytesBuffer();

    try
    {
      while (true)
      {
        final byte:Int = _socket.input.readByte();

        if (byte == 10) // '\n'
        {
          final line:String = buffer.getBytes().toString();
          buffer = new BytesBuffer();

          if (line.length > 0 && line.length < 65536)
          {
            _mutex.acquire();
            if (!_closed) _lines.push(line);
            _mutex.release();
          }
        }
        else if (byte != 13) // 忽略 '\r'
        {
          buffer.addByte(byte);
        }

        // 防恶意/异常对端把内存吃光。
        if (buffer.length > 65536) buffer = new BytesBuffer();
      }
    }
    catch (e:Dynamic)
    {
      // 对端关闭、socket 被 close() 都会走到这里，属正常。
    }

    markClosed();
  }

  // ---- 本机内网（LAN）IP：后台探测 + 缓存，主线程只立即读缓存 ----

  static var _localIp:String = '';
  static var _lanIps:Array<String> = [];
  static var _ipProbed:Bool = false;
  static var _ipProbing:Bool = false;

  /**
   * 立即返回缓存的「最可能的」内网 IP；首次调用才异步启动探测，没结果时返回 ''。
   *
   * ★ 以前这里**同步**做 `socket.connect(new Host('8.8.8.8'), 80)`，
   * 注释还误写成「UDP connect 不发包」——Haxe 的 `sys.net.Socket` 只有 TCP，
   * 这是真的 TCP connect，防火墙丢包时要等 SYN 超时（Windows 上 20 秒+）。
   * 菜单 refreshStatus 里调两次 ⇒ 打开界面/创建房间都卡死。现在放后台线程。
   *
   * ★★ 而且「连 8.8.8.8 看本端地址」在**纯内网**（没有默认路由 / 没有外网）时直接失败，
   * 于是房主拿不到自己的内网 IP，对面也就不知道要连哪儿。现在探测顺序改成
   * 「主机名解析 → ipconfig/ifconfig 逐字面量扫描」，全都不需要外网。
   */
  public static function localIp():String
  {
    if (!_ipProbed && !_ipProbing)
    {
      _ipProbing = true;
      Thread.create(probeLocalIp);
    }
    return _localIp;
  }

  /** 探测是否已有结果（UI 用来显示「检测中…」，而不是假装没有）。 */
  public static function localIpReady():Bool
  {
    return _ipProbed && _localIp.length > 0;
  }

  /**
   * 本机所有内网 IP，按「家用路由器常见程度」排序（192.168 → 172.16-31 → 10 → 其它）。
   *
   * 多网卡（VMware / WSL / Hyper-V 虚拟交换机）时第一个不一定可达，
   * 所以大厅会把前两个都显示出来，让房主自己挑一个报给对方。
   */
  public static function lanIps():Array<String>
  {
    if (!_ipProbed && !_ipProbing)
    {
      _ipProbing = true;
      Thread.create(probeLocalIp);
    }
    return _lanIps;
  }

  static function probeLocalIp():Void
  {
    final found:Array<String> = [];

    // ① 主机名解析：Windows 的 getaddrinfo 会直接返回本机网卡的地址，不需要 DNS。
    try
    {
      final byName:String = new Host(Host.localhost()).toString();
      if (isValidIp(byName)) found.push(byName);
    }
    catch (e:Dynamic) {}

    // ② 命令行兜底：ipconfig / ifconfig 的输出里全是 IP 字面量，不依赖任何解析库，
    //    也不需要外网。输出可能是 GBK 编码（中文系统），所以先过滤成纯 ASCII 再扫。
    for (cmd in ipCommands())
    {
      try
      {
        final proc:sys.io.Process = new sys.io.Process(cmd);
        final text:String = asciiOnly(proc.stdout.readAll());
        proc.close();
        collectIps(text, found);
      }
      catch (e:Dynamic) {}
    }

    // ③ 老办法（有外网时最快最准）：TCP 连一个公网地址，看本端出口地址。
    //    纯内网下会失败，所以放在最后，且只在还没有候选时试。
    if (found.length == 0)
    {
      try
      {
        final socket:Socket = new Socket();
        socket.setTimeout(1);
        socket.connect(new Host('8.8.8.8'), 80);
        final local:{port:Int, host:Host} = socket.host();
        final ip:String = local.host == null ? '' : local.host.toString();
        socket.close();
        if (isValidIp(ip)) found.push(ip);
      }
      catch (e:Dynamic) {}
    }

    final ranked:Array<String> = rankLanIps(found);
    _lanIps = ranked;
    _localIp = ranked.length > 0 ? ranked[0] : '';
    _ipProbed = true;
    _ipProbing = false;
  }

  /** 各平台的「列网卡」命令。按顺序试，失败就跳下一个。 */
  static function ipCommands():Array<String>
  {
    #if windows
    return ['ipconfig'];
    #elseif mac
    return ['ifconfig'];
    #else
    // Linux 两种都试：`ip addr` 输出形态稳定，`ifconfig` 有的发行版不装。
    return ['ip addr', 'ifconfig'];
    #end
  }

  /**
   * 把命令行输出压成纯 ASCII：非 ASCII 字节（中文标签的 GBK 编码等）一律换成空格。
   *
   * 目的只有一个 —— 让 `Reg` 能安稳地在里面扫 IP 字面量，所以不需要正确解码。
   */
  static function asciiOnly(input:haxe.io.Bytes):String
  {
    if (input == null) return '';
    final buf:StringBuf = new StringBuf();
    final len:Int = input.length;
    for (i in 0...len)
    {
      final b:Int = input.get(i);
      if (b >= 32 && b < 127) buf.addChar(b) else buf.add(' ');
    }
    return buf.toString();
  }

  /** 从一个文本里把所有「像内网 IP」的字面量收进 `out`（去重）。 */
  static function collectIps(text:String, out:Array<String>):Void
  {
    if (text == null || text.length == 0) return;

    final reg:EReg = new EReg('(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})', 'g');
    var scanned:Bool = reg.match(text);
    var guard:Int = 0;

    while (scanned && guard++ < 512)
    {
      final ip:String = reg.matched(0);
      if (isLocalCandidate(ip) && out.indexOf(ip) < 0) out.push(ip);

      final start:Int = reg.matchedPos().pos + reg.matchedPos().len;
      scanned = start < text.length && reg.matchSub(text, start);
    }
  }

  /**
   * 是否值得当作「本机内网 IP」：
   * 排除 127/8、0/8、255.*（子网掩码里那种）、169.254.*（自动配置地址，连不上），
   * 以及四段里出现 255 的（掩码 `255.255.255.0`）。
   */
  static function isLocalCandidate(ip:String):Bool
  {
    if (!isValidIp(ip)) return false;
    final parts:Array<String> = ip.split('.');
    if (parts[0] == '127' || parts[0] == '0' || parts[0] == '255') return false;
    if (parts[0] == '169' && parts[1] == '254') return false;
    for (p in parts)
      if (p == '255') return false;
    return true;
  }

  /**
   * 排序：家用路由器多半是 192.168.x.x，其次 172.16-31（Hyper-V/WSL 也用这段），再看 10.x。
   * 同一档内保持发现顺序（`ipconfig` 里物理网卡一般排在虚拟网卡前面）。
   */
  static function rankLanIps(list:Array<String>):Array<String>
  {
    final scores:Map<String, Int> = [];
    for (ip in list)
      scores.set(ip, lanIpScore(ip));

    final copy:Array<String> = list.copy();
    copy.sort(function(a:String, b:String):Int
    {
      final sa:Int = scores.get(a) ?? 9;
      final sb:Int = scores.get(b) ?? 9;
      if (sa != sb) return sa - sb;
      return list.indexOf(a) - list.indexOf(b);
    });
    return copy;
  }

  static function lanIpScore(ip:String):Int
  {
    final parts:Array<String> = ip.split('.');
    if (parts.length != 4) return 9;

    final a:Null<Int> = Std.parseInt(parts[0]);
    final b:Null<Int> = Std.parseInt(parts[1]);
    if (a == null || b == null) return 9;

    if (a == 192 && b == 168) return 0;
    if (a == 172 && b >= 16 && b <= 31) return 1;
    if (a == 10) return 2;
    return 3;
  }

  // ---- 公网 IP：后台 HTTP 查询 + 缓存 ----

  static var _publicIp:String = '';
  static var _publicProbed:Bool = false;
  static var _publicProbing:Bool = false;

  /** 公网 IP 候选服务（都是纯文本返回 IP，只取第一行）。 */
  static final IP_SERVICES:Array<String> = [
    'api.ipify.org',
    'icanhazip.com',
    'ipinfo.io/ip'
  ];

  /**
   * 立即返回缓存的公网 IP；首次调用后台线程查询。
   * 注意：查询要访问外网，防火墙/无网络时返回 ''（UI 显示「取不到」）。
   */
  public static function publicIp():String
  {
    if (!_publicProbed && !_publicProbing)
    {
      _publicProbing = true;
      Thread.create(probePublicIp);
    }
    return _publicIp;
  }

  public static function publicIpReady():Bool
  {
    return _publicProbed;
  }

  /**
   * 用原始 TCP socket 发一个 HTTP GET，避免引入额外库。
   * 在后台线程跑，卡住也不影响界面。
   */
  static function probePublicIp():Void
  {
    var found:String = '';

    for (hostName in IP_SERVICES)
    {
      try
      {
        final socket:Socket = new Socket();
        socket.setTimeout(3);
        socket.connect(new Host(hostName), 80);
        socket.output.writeString('GET / HTTP/1.0\r\nHost: $hostName\r\nConnection: close\r\n\r\n');
        socket.output.flush();

        // 读到空行（header 结束）后， body 第一行就是 IP。
        var line:String = '';
        var inBody:Bool = false;
        var guard:Int = 0;
        while (guard++ < 4096)
        {
          final ch:String = String.fromCharCode(socket.input.readByte());
          if (ch == '\n')
          {
            if (inBody)
            {
              final trimmed:String = StringTools.trim(line);
              if (isValidIp(trimmed))
              {
                found = trimmed;
                break;
              }
              line = '';
            }
            else if (line.length == 0 || line.charAt(0) == '\r')
            {
              inBody = true;
            }
            line = '';
          }
          else if (ch != '\r')
          {
            line += ch;
          }
        }
        socket.close();
      }
      catch (e:Dynamic) {}

      if (found.length > 0) break;
    }

    _publicIp = found;
    _publicProbed = true;
    _publicProbing = false;
  }

  /** 简单 IP 格式校验：四段点分十进制。 */
  static function isValidIp(s:String):Bool
  {
    if (s.length < 7 || s.length > 15) return false;
    final parts:Array<String> = s.split('.');
    if (parts.length != 4) return false;
    for (p in parts)
    {
      if (p.length == 0 || p.length > 3) return false;
      final n:Null<Int> = Std.parseInt(p);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }
}

#end
