package funkin.ui.net;

#if sys
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxInputText;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;
import funkin.graphics.FunkinSprite;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.net.NetLink;
import funkin.net.NetSession;
import funkin.ui.MusicBeatState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.net.LanRoomState;
import funkin.ui.transition.FlatWipe;
import funkin.util.L10n;
import funkin.util.TouchUtil;

/**
 * LAN 联机主菜单 —— 仿 Psych Online 的 `OnlineState`，**纯 flixel 绘制，不用 haxeUI**。
 *
 * 交互和 psych-online 一致：
 * - 上下键 / 鼠标滚轮选菜单项，`> xxx <` 高亮当前项；
 * - 底部描述框显示当前项说明；
 * - JOIN 模式下出现输入框，输入房间码（房主 LAN IP:端口）回车加入；
 * - HOST 直接建房并进入等待房间；
 * - FIND 列出同一子网探测到的房间（这里退化为「历史房间码」列表，LAN 无服务器）。
 *
 * 用 haxeUI 的 TextField 在这个后端拿不到键盘输入（见 ModBrowserState 的注释），
 * 所以这里只用 flixel 的 `FlxInputText`。
 */
class OnlineMenuState extends MusicBeatState
{
  static inline var FONT_SIZE:Int = 40;
  static inline var ITEM_GAP:Float = 52;

  /**
   * 菜单项（内部 key，switch 用）。显示文本走 {@link label} / {@link desc}，
   * 每次读取都按当前语言取 —— 在设置页改完语言回联机菜单能立刻生效。
   */
  static final ITEMS:Array<String> = ['JOIN', 'HOST', 'FIND', 'PORT', 'OPTIONS'];

  static function label(id:Int):String
  {
    return switch (id)
    {
      case 0: L10n.t('online.menu.加入房间_6fe975');
      case 1: L10n.t('online.menu.创建房间_2867a6');
      case 2: L10n.t('online.menu.历史房间_10f28f');
      case 3: L10n.t('online.menu.端口设置_a0c4c1');
      case 4: L10n.t('online.menu.联机说明_f9899d');
      default: '';
    };
  }

  static function desc(id:Int):String
  {
    return switch (id)
    {
      case 0: L10n.t('online.menu.输入房主的内网IP会_898d79');
      case 1: L10n.t('online.menu.创建房间把这里显示的_9aeaae');
      case 2: L10n.t('online.menu.列出本机连过的房间码_b01e31');
      case 3: L10n.t('online.menu.改端口号房主监听用加_8c515b');
      case 4: L10n.t('online.menu.局域网联机说明与设置_550da3');
      default: '';
    };
  }

  var curSelected:Int = 0;
  var items:FlxTypedSpriteGroup<FlxText>;
  var itemTexts:Array<FlxText> = [];
  var selectLine:FlxSprite;
  var descBox:FlxSprite;
  var descText:FlxText;
  var headerText:FlxText;
  var statusText:FlxText;
  var tipText:FlxText;

  /** JOIN 输入框。 */
  var codeInput:FlxInputText;
  var codeBox:FlxSprite;
  var inputWait:Bool = false;

  /** 当前输入框是在填房间码（false）还是填端口（true）。 */
  var editingPort:Bool = false;

  /** 底部状态行的临时提示（保存端口之类），存活几秒后让位给 IP 显示。 */
  var hintText:String = '';
  var hintUntil:Float = 0;

  /** 输入框的回车同时会被 `ACCEPT_P` 读到，用它吞掉打开输入框的那一帧。 */
  var suppressAccept:Bool = false;

  /** FIND 列表。 */
  var findMode:Bool = false;
  var findList:Array<String> = [];
  var findTexts:Array<FlxText> = [];
  var findSelected:Int = 0;

  /** OPTIONS 面板。 */
  var optionsMode:Bool = false;
  var optionTexts:Array<FlxText> = [];

  var busy:Bool = false;

  override function create():Void
  {
    super.create();

    // 昵称在存档里改过（大厅里按 N）就先用那个，状态行不会显示成 "Player"。
    if (!NetSession.connected) NetSession.myName = NetSession.loadName();

    // 背景用主菜单那张 menuBG（和 MainMenu 一致），压一层暗色保证文字可读。
    final menuBG:FunkinSprite = FunkinSprite.create('menuBG');
    menuBG.setGraphicSize(Std.int(FlxG.width * 1.1));
    menuBG.updateHitbox();
    menuBG.screenCenter();
    menuBG.scrollFactor.set(0, 0);
    add(menuBG);

    final dim:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0x88000000);
    dim.scrollFactor.set(0, 0);
    add(dim);

    final glow:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, 2, 0xFF4DE1FF);
    glow.y = 120;
    glow.alpha = 0.4;
    glow.scrollFactor.set(0, 0);
    add(glow);

    headerText = new FlxText(0, 40, 0, L10n.t('online.menu.局域网联机_e22fd7'), 44);
    headerText.setFormat(Paths.uiFont(), 44, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    headerText.screenCenter(X);
    headerText.scrollFactor.set(0, 0);
    add(headerText);

    // 高亮横条（psych-online 的 selectLine）。
    selectLine = new FlxSprite().makeGraphic(FlxG.width, 42, 0xFF000000);
    selectLine.alpha = 0.35;
    selectLine.scrollFactor.set(0, 0);
    add(selectLine);

    // 菜单项。
    items = new FlxTypedSpriteGroup<FlxText>();
    items.scrollFactor.set(0, 0);
    for (i in 0...ITEMS.length)
    {
      final t:FlxText = new FlxText(0, i * ITEM_GAP, 0, ITEMS[i], FONT_SIZE);
      t.setFormat(Paths.uiFont(), FONT_SIZE, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.ID = i;
      itemTexts.push(t);
      items.add(t);
    }
    items.screenCenter(Y);
    items.y += 20;
    add(items);

    // 底部描述框。
    descBox = new FlxSprite().makeGraphic(FlxG.width - 200, 70, 0xFF000000);
    descBox.alpha = 0.5;
    descBox.scrollFactor.set(0, 0);
    add(descBox);

    descText = new FlxText(0, 0, FlxG.width - 220, desc(0), 20);
    descText.setFormat(Paths.uiFont(), 20, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    descText.scrollFactor.set(0, 0);
    add(descText);

    statusText = new FlxText(0, 0, FlxG.width - 100, '', 18);
    statusText.setFormat(Paths.uiFont(), 18, 0x4DE1FF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    statusText.scrollFactor.set(0, 0);
    add(statusText);

    tipText = new FlxText(0, FlxG.height - 34, 0, L10n.t('online.menu.选择ENTER确认E_7d4f2f'), 16);
    tipText.setFormat(Paths.uiFont(), 16, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    tipText.screenCenter(X);
    tipText.alpha = 0.7;
    tipText.scrollFactor.set(0, 0);
    add(tipText);

    // 房间码输入框（默认隐藏）。
    codeBox = new FlxSprite().makeGraphic(560, 52, 0xFF000000);
    codeBox.alpha = 0.7;
    codeBox.scrollFactor.set(0, 0);
    add(codeBox);

    codeInput = new FlxInputText(0, 0, 540, '', 22, 0xFFFFFF, 0x00000000);
    codeInput.font = Paths.uiFont();
    codeInput.borderStyle = FlxTextBorderStyle.NONE;
    codeInput.fieldBorderThickness = 0;
    codeInput.background = false;
    codeInput.maxChars = 64;
    codeInput.scrollFactor.set(0, 0);
    codeInput.onEnter.add(function(text:String)
    {
      if (editingPort) doSavePort(StringTools.trim(text));
      else doJoin(StringTools.trim(text));
    });
    add(codeInput);
    codeInput.visible = false;

    loadHistory();
    refreshLayout();
    refreshStatus();

    #if mobile
    // 手机上没有 ESC：左下放一个返回按钮，和键盘 ESC 走同一条 leave()。
    addBackButton(24, FlxG.height - 110, FlxColor.WHITE, leave, 0.3, true);
    #end
  }

  // ---- 布局 ----

  function refreshLayout():Void
  {
    for (t in itemTexts)
    {
      t.text = labelFor(t.ID);
      t.alpha = inputWait || findMode || optionsMode ? 0.4 : 0.85;
      if (t.ID == curSelected && !inputWait && !findMode && !optionsMode)
      {
        t.text = '> ' + t.text + ' <';
        t.alpha = 1;
      }
    }

    selectLine.y = items.y + curSelected * ITEM_GAP + 5;
    selectLine.visible = !inputWait && !findMode && !optionsMode;

    descText.text = (findMode
      ? L10n.t('online.menu.FIND选择历史房间_f3af63')
      : optionsMode
      ? L10n.t('online.menu.OPTIONSLAN_6de545')
      : desc(curSelected) + (ITEMS[curSelected] == 'PORT' ? L10n.t('online.menu.当前_fe67a9') + NetSession.preferredPort() + (L10n.isEn() ? ')' : '）') : ''));
    descText.screenCenter(X);
    descText.y = FlxG.height - 130;
    descBox.x = descText.x - 10;
    descBox.y = descText.y - 8;

    statusText.y = FlxG.height - 76;
    statusText.screenCenter(X);

    codeBox.visible = inputWait;
    codeInput.visible = inputWait;
    if (inputWait)
    {
      codeBox.screenCenter(X);
      codeBox.y = items.y + items.height + 30;
      codeInput.x = codeBox.x + 10;
      codeInput.y = codeBox.y + 8;
    }
  }

  /** 菜单项文字（全中文）。`端口设置` 直接把当前端口画出来，省得进说明页查。 */
  function labelFor(id:Int):String
  {
    final base:String = label(id);
    return ITEMS[id] == 'PORT' ? base + '  ' + NetSession.preferredPort() : base;
  }

  /**
   * 打开输入框。
   *
   * ★ 房间码和端口复用同一个 `FlxInputText`：这类控件抢的是全局键盘事件，
   *   多开一个就要多维护一套「谁在前台」的判定，反而容易两个框同时吃键。
   */
  function openInput(port:Bool, initial:String):Void
  {
    editingPort = port;
    inputWait = true;

    codeInput.filterMode = port ? flixel.text.FlxInputTextFilterMode.NUMERIC : flixel.text.FlxInputTextFilterMode.NONE;
    codeInput.maxChars = port ? 5 : 64;
    codeInput.text = initial;
    codeInput.startFocus();
    // 光标放到末尾：默认全选时按第一个数字就把旧值删了，改个末位都得重打。
    codeInput.caretIndex = initial.length;

    refreshLayout();
  }

  function closeInput():Void
  {
    inputWait = false;
    editingPort = false;
    codeInput.endFocus();
    codeInput.filterMode = flixel.text.FlxInputTextFilterMode.NONE;
    codeInput.maxChars = 64;
    refreshLayout();
  }

  /** 底部状态行的临时提示，几秒后自动让位给 IP 显示。 */
  function flash(msg:String):Void
  {
    hintText = msg;
    hintUntil = haxe.Timer.stamp() + 4.0;
  }

  // ---- 输入 ----

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 联机状态需要每帧泵：收 hello/ready/start/bye。
    NetSession.update();

    // 输入框的回车回调就发生在上面这行 super.update() 里。它把 inputWait 关掉之后，
    // 这一次回车还会被下面的 `ACCEPT_P` 再读一遍 —— 那会变成「保存端口」紧接着又打开输入框。
    if (suppressAccept)
    {
      suppressAccept = false;
      refreshStatus();
      return;
    }

    if (inputWait)
    {
      // 输入框自己处理键盘；点框外或 ESC 退出输入。
      final clickedOutside:Bool = (FlxG.mouse.justPressed && !FlxG.mouse.overlaps(codeInput))
        || (TouchUtil.justPressed && !TouchUtil.overlaps(codeInput));
      if (FlxG.keys.justPressed.ESCAPE || clickedOutside) closeInput();

      refreshStatus();
      return;
    }

    if (findMode)
    {
      updateFind();
      return;
    }

    if (optionsMode)
    {
      if (controls.BACK_P || FlxG.keys.justPressed.ESCAPE)
      {
        optionsMode = false;
        refreshLayout();
      }
      return;
    }

    // 上下选择（键盘 + 鼠标滚轮）。
    if (controls.UI_UP_P || FlxG.mouse.wheel > 0)
    {
      curSelected--;
      if (curSelected < 0) curSelected = ITEMS.length - 1;
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      refreshLayout();
    }
    else if (controls.UI_DOWN_P || FlxG.mouse.wheel < 0)
    {
      curSelected++;
      if (curSelected >= ITEMS.length) curSelected = 0;
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      refreshLayout();
    }

    // 鼠标 / 触摸点击菜单项（psych-online 也支持鼠标选）。
    // 手机上 `FlxG.mouse` 不一定跟着触摸走，必须同时问 TouchUtil。
    if (FlxG.mouse.justPressed || TouchUtil.justPressed)
    {
      for (t in itemTexts)
        if (FlxG.mouse.overlaps(t) || TouchUtil.overlaps(t))
        {
          curSelected = t.ID;
          refreshLayout();
          confirm();
          break;
        }
    }

    if (controls.ACCEPT_P) confirm();

    if (controls.BACK_P || FlxG.keys.justPressed.ESCAPE)
      leave();

    refreshStatus();
  }

  function confirm():Void
  {
    switch (ITEMS[curSelected])
    {
      case 'JOIN':
        openInput(false, loadLastCode());

      case 'HOST':
        if (busy) return;
        busy = true;
        FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
        // 用当前用户名 + 偏好端口开房，进等待房间；后台监听不阻塞 UI。
        if (NetSession.startHost(loadName(), NetSession.preferredPort()))
        {
          saveLastCode(NetSession.roomCode());
          FlatWipe.coverState(0.3, () -> FlxG.switchState(() -> new LanRoomState()));
        }
        else
        {
          busy = false;
          flash(NetSession.lastError + L10n.t('online.menu.可在端口设置里换一个_e8952c'));
        }

      case 'FIND':
        findMode = true;
        findSelected = 0;
        loadHistory();
        buildFindTexts();
        refreshLayout();

      case 'PORT':
        openInput(true, Std.string(NetSession.preferredPort()));

      case 'OPTIONS':
        optionsMode = true;
        buildOptions();
        refreshLayout();
    }
  }

  /** 保存端口。校验在写盘前做：`FlxInputText` 的 NUMERIC 只挡字母，挡不住 0 和 99999。 */
  function doSavePort(raw:String):Void
  {
    suppressAccept = true;
    closeInput();

    final p:Null<Int> = Std.parseInt(raw);
    if (p == null || !NetSession.isValidPort(p))
    {
      flash(L10n.t('online.menu.端口要在165535_87aebb'));
      return;
    }

    if (!NetSession.setPreferredPort(p))
    {
      flash(L10n.t('online.menu.端口保存失败_b47520'));
      return;
    }

    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
    // 菜单项上的 `PORT  xxxx` 与描述行都读偏好值，保存后要重画一次。
    refreshLayout();
    // 已经在房间里的话改的是「下次」，要说清楚，不然玩家会以为对面立刻能连新端口。
    flash(L10n.t('online.menu.端口已设为p_b0a149', [p]) + (NetSession.connected
        ? L10n.t('online.menu.当前房间仍用0退出重_be2365', [NetSession.port()])
        : L10n.t('online.menu.下次开房加入生效_f03702')));
  }

  /**
   * 把房间码拆成 host + port。
   *
   * 接受三种写法：`127.0.0.1`（用偏好端口补全）、`127.0.0.1:6000`、`myhost:6000`。
   * 端口部分解析不出来时就退回偏好端口，而不是把 null 传下去变成 0。
   */
  static function parseAddress(code:String):{host:String, port:Int}
  {
    final at:Int = code.lastIndexOf(':');
    if (at < 0) return {host: code, port: NetSession.preferredPort()};

    final host:String = StringTools.trim(code.substr(0, at));
    final p:Null<Int> = Std.parseInt(StringTools.trim(code.substr(at + 1)));
    return {host: host, port: (p != null && NetSession.isValidPort(p)) ? p : NetSession.preferredPort()};
  }

  function doJoin(code:String):Void
  {
    suppressAccept = true;
    closeInput();

    if (code.length == 0)
    {
      flash(L10n.t('online.menu.请输入房主的内网IP_5fbfad'));
      return;
    }

    final target:{host:String, port:Int} = parseAddress(code);
    if (target.host.length == 0)
    {
      flash(L10n.t('online.menu.房间码缺少IP_05722c'));
      return;
    }

    final addr:String = target.host + ':' + target.port;
    saveLastCode(addr);
    addHistory(addr);

    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
    if (NetSession.join(loadName(), target.host, target.port))
      FlatWipe.coverState(0.3, () -> FlxG.switchState(() -> new LanRoomState()));
    else
      flash(NetSession.lastError);
  }

  // ---- FIND 列表 ----

  function buildFindTexts():Void
  {
    for (t in findTexts) remove(t, true);
    findTexts = [];

    var y:Float = 200;
    for (i in 0...findList.length)
    {
      final t:FlxText = new FlxText(0, y, 0, findList[i], 26);
      t.setFormat(Paths.uiFont(), 26, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.screenCenter(X);
      t.scrollFactor.set(0, 0);
      add(t);
      findTexts.push(t);
      y += 40;
    }
    updateFindHighlight();
  }

  function updateFind():Void
  {
    if (findTexts.length == 0)
    {
      descText.text = L10n.t('online.menu.暂无历史房间码先用J_f93dae');
      if (controls.BACK_P || FlxG.keys.justPressed.ESCAPE)
      {
        findMode = false;
        refreshLayout();
      }
      return;
    }

    if (controls.UI_UP_P) findSelected = (findSelected - 1 + findList.length) % findList.length;
    if (controls.UI_DOWN_P) findSelected = (findSelected + 1) % findList.length;

    if (controls.ACCEPT_P)
    {
      // 先退出 FIND 再跳，否则 doJoin 里的 refreshLayout 会把描述行重新画成 FIND 的提示。
      findMode = false;
      doJoin(findList[findSelected]);
      return;
    }
    if (controls.BACK_P || FlxG.keys.justPressed.ESCAPE)
    {
      findMode = false;
      refreshLayout();
    }

    updateFindHighlight();
  }

  function updateFindHighlight():Void
  {
    for (i in 0...findTexts.length)
    {
      findTexts[i].text = (i == findSelected ? '> ' : '  ') + findList[i];
      findTexts[i].alpha = i == findSelected ? 1 : 0.6;
    }
  }

  // ---- OPTIONS 说明 ----

  function buildOptions():Void
  {
    for (t in optionTexts) remove(t, true);
    optionTexts = [];

    final port:Int = NetSession.preferredPort();
    final lines:Array<String> = [
      L10n.t('online.menu.help_title'),
      '',
      L10n.t('online.menu.help_lan'),
      L10n.t('online.menu.help_host'),
      L10n.t('online.menu.help_ips'),
      L10n.t('online.menu.help_firewall'),
      L10n.t('online.menu.help_port'),
      L10n.t('online.menu.help_forward', [port]),
      L10n.t('online.menu.help_mods'),
      L10n.t('online.menu.help_versus'),
      '',
      L10n.t('online.menu.help_esc')
    ];

    var y:Float = 190;
    for (line in lines)
    {
      final t:FlxText = new FlxText(0, y, 0, line, 20);
      t.setFormat(Paths.uiFont(), 20, 0xFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.screenCenter(X);
      t.scrollFactor.set(0, 0);
      add(t);
      optionTexts.push(t);
      y += 32;
    }
  }

  // ---- 状态 ----

  function refreshStatus():Void
  {
    // 临时提示优先：保存端口 / 报错这类信息只在状态行露一下，
    // 不抢优先于「正在连接」，但要在 4 秒内盖住 IP 行。
    if (hintText.length > 0 && haxe.Timer.stamp() < hintUntil)
    {
      statusText.text = hintText;
      return;
    }
    hintText = '';

    if (NetSession.connecting)
      statusText.text = L10n.t('online.menu.正在连接不卡界面_72d74e');
    else if (NetSession.lastError.length > 0)
      statusText.text = NetSession.lastError;
    else
    {
      // 内网 IP 可以有多个（物理网卡 + VMware/WSL/Hyper-V 虚拟网卡），
      // 全都列出来让房主自己挑一个报给对方，比只显示第一个靠谱。
      final lans:Array<String> = NetLink.lanIps();
      final lan:String = lans.length > 0
        ? (lans.length > 1 ? lans[0] + ' / ' + lans[1] : lans[0])
        : (NetLink.localIpReady() ? L10n.t('online.menu.未取到_2fc635') : L10n.t('online.menu.检测中_0a08b2'));
      final wan:String = NetLink.publicIp().length > 0
        ? NetLink.publicIp()
        : (NetLink.publicIpReady() ? L10n.t('online.menu.ui_未取到_2fc635') : L10n.t('online.menu.ui_检测中_0a08b2'));
      statusText.text = L10n.t('online.menu.名字0端口1内网IP_264295', [NetSession.myName, NetSession.preferredPort(), lan, wan]);
    }
  }

  function leave():Void
  {
    NetSession.shutdown('离开联机菜单', true);
    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.6);
    FlatWipe.coverState(0.3, () -> FlxG.switchState(() -> new MainMenuState()));
  }

  // ---- 本地小文件（用户名 / 房间码历史）----

  static inline var HISTORY_FILE:String = 'online-rooms.txt';

  /**
   * 名字这一份数据只有一处：`NetSession.NAME_FILE`。
   * 大厅里按 N 改名也写那里，所以这里只做转发（以前这里自己读文件，
   * 大厅改完名字进菜单会读到旧值）。
   */
  static function loadName():String
  {
    return NetSession.loadName();
  }

  static function loadLastCode():String
  {
    final h:Array<String> = loadHistory();
    return h.length > 0 ? h[0] : '127.0.0.1:' + NetSession.preferredPort();
  }

  static function saveLastCode(code:String):Void
  {
    if (code.length == 0) return;
    final h:Array<String> = loadHistory();
    if (h.length > 0 && h[0] == code) return;
    h.insert(0, code);
    while (h.length > 8) h.pop();
    try sys.io.File.saveContent(HISTORY_FILE, h.join('\n')) catch (e:Dynamic) {}
  }

  static function addHistory(code:String):Void
  {
    saveLastCode(code);
  }

  static function loadHistory():Array<String>
  {
    try
    {
      final t:String = sys.io.File.getContent(HISTORY_FILE);
      final out:Array<String> = [];
      for (line in t.split('\n'))
      {
        final trimmed:String = StringTools.trim(line);
        if (trimmed.length > 0) out.push(trimmed);
      }
      return out;
    }
    catch (e:Dynamic) {}
    return [];
  }
}
#end
