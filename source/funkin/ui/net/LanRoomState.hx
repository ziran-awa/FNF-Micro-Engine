package funkin.ui.net;

#if sys
import funkin.util.L10n;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxInputText;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import funkin.Conductor;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.song.SongRegistry;
import funkin.net.NetLink;
import funkin.net.NetSession;
import funkin.net.NetSongPick;
import funkin.play.song.Song;
import funkin.play.stage.Stage;
import funkin.ui.MusicBeatState;
import funkin.ui.net.OnlineMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.util.Constants;

/**
 * LAN 联机「大厅」（仿 Psych Online 的 `RoomState`），**纯 flixel 绘制**。
 *
 * 一条界面里解决所有开局面的事：
 * - **等待 ready**：左右两张玩家条，ENTER 切换自己的准备状态；
 * - **选角色**：C 打开角色选单，各自选自己那一侧（房主＝玩家侧，客端＝对手侧）；
 * - **选歌**：房主按 S 直接进**自由游玩**（`FreeplayState`），选完自动回到大厅并广播；
 * - **聊天**：T 聚焦输入框，回车发送（游戏内暂停界面也能聊）；
 * - **改昵称**：N 就地改，写盘并同步给对方；
 * - **移交房主**：H 把「权威 / 选歌权 / 开始权」交给对方（连接不断）；
 * - **开局**：双方 ready 且歌已定时，房主再按 ENTER ⇒ 见 {@link startGame()}。
 *
 * ## 移动端
 * 上面这些全是键盘热键，手机上按不到，所以 `#if mobile` 时左上角多一列触屏按钮
 * （准备 / 聊天 / 角色 / 选歌 / 改名 / 移交 / 退出），聊天框右侧再加一个「发送」。
 * 触屏聚焦输入框时 `chatFocus` 不会被 `T` 键置起来 —— 打字态一律以
 * `FlxInputText.globalManager.isTyping` 为准（见 {@link isTextEditing}），
 * 否则打一个 "c" 会弹角色选单、回车会被当成「准备」。
 *
 * ## 为什么开局要过 `NetWaitState`
 * 大厅只负责「定歌」，真正对齐开局时刻的是 `NetWaitState`：两边各自严格解析谱面、
 * 互发指纹核对、扣掉过场时间后到点一起载入。大厅里定歌（`pick`）**不**开始计时，
 * 否则玩家在大厅聊上十几秒，那段等待就会被算进开局预算，两端各开各的。
 */
class LanRoomState extends MusicBeatState
{

  static inline var MODE_NONE:Int = 0;
  static inline var MODE_CHARS:Int = 2;

  /** 底部那个输入框当前在干什么：聊天 / 改昵称。两者复用同一个 `FlxInputText`。 */
  static inline var INPUT_NONE:Int = 0;
  static inline var INPUT_CHAT:Int = 1;
  static inline var INPUT_NAME:Int = 2;

  /** 选单同时显示几行。 */
  static inline var ROWS:Int = 9;

  // ---- 提示文案：桌面说热键，手机说按钮；两种文案都在 data/lang/*.json 里 ----
  #if mobile
  static inline final HINT_READY_KEY:String = 'online.lobby.hint_ready_touch';
  static inline final HINT_START_KEY:String = 'online.lobby.hint_start_touch';
  static inline final HINT_PICK_KEY:String = 'online.lobby.hint_pick_touch';
  static inline final HINT_PICK_LONG_KEY:String = 'online.lobby.hint_pick_long_touch';
  static inline final HINT_LEAVE_KEY:String = 'online.lobby.hint_leave_touch';
  static inline final HINT_TRANSFER_KEY:String = 'online.lobby.hint_transfer_touch';
  #else
  static inline final HINT_READY_KEY:String = 'online.lobby.hint_ready_key';
  static inline final HINT_START_KEY:String = 'online.lobby.hint_start_key';
  static inline final HINT_PICK_KEY:String = 'online.lobby.hint_pick_key';
  static inline final HINT_PICK_LONG_KEY:String = 'online.lobby.hint_pick_long_key';
  static inline final HINT_LEAVE_KEY:String = 'online.lobby.hint_leave_key';
  static inline final HINT_TRANSFER_KEY:String = 'online.lobby.hint_transfer_key';
  #end

  static inline function hintReady():String return L10n.t(HINT_READY_KEY);
  static inline function hintStart():String return L10n.t(HINT_START_KEY);
  static inline function hintPick():String return L10n.t(HINT_PICK_KEY);
  static inline function hintPickLong():String return L10n.t(HINT_PICK_LONG_KEY);
  static inline function hintLeave():String return L10n.t(HINT_LEAVE_KEY);
  static inline function hintTransfer():String return L10n.t(HINT_TRANSFER_KEY);

  // ---- 常驻界面 ----
  /** HUD 相机：舞台会被 zoom 缩，HUD 不能跟着缩。 */
  var camHUD:FlxCamera;

  /**
   * 舞台 + 双方角色。
   *
   * 仿 Psych Online 的 `RoomState`：大厅直接站在真实舞台上，
   * 两侧各站自己的角色，不摆对阵的谱面/血条 —— 那些开局后才有。
   */
  var lobby:LobbyStageView = new LobbyStageView();
  var stageSprite:Null<Stage> = null;

  /** 大厅没有歌曲音频，节拍自己数（角色 idle 靠它摆动）。 */
  var beatAccum:Float = 0;

  var topBar:FlxSprite;
  var chatPanel:FlxSprite;
  var titleText:FlxText;
  var roomCodeText:FlxText;
  var hostCard:FlxSprite;
  var guestCard:FlxSprite;
  var hostName:FlxText;
  var guestName:FlxText;
  var hostChar:FlxText;
  var guestChar:FlxText;
  var hostReady:FlxText;
  var guestReady:FlxText;
  var songText:FlxText;
  var statusText:FlxText;
  var tipText:FlxText;

  // ---- 聊天 / 昵称 ----
  var chatLog:FlxText;
  var chatInput:FlxInputText;
  var chatLines:Array<String> = [];
  var chatFocus:Bool = false;

  /**
   * 输入框当前的用途。聊天和改昵称**复用同一个** `FlxInputText`：
   * 同一时刻多开一个输入框，两个都会抢全局键盘（聊天/房间码时期踩过）。
   */
  var inputKind:Int = INPUT_NONE;

  /** 回车刚发完聊天：吞掉这一帧的输入，避免同一次按键又被当成 ACCEPT。 */
  var suppressInput:Bool = false;
  static inline var CHAT_LINES:Int = 6;

  // ---- 选单覆盖层 ----
  var mode:Int = MODE_NONE;
  var pickerDim:FlxSprite;
  var pickerTitle:FlxText;
  var pickerRows:Array<FlxText> = [];
  var pickerHint:FlxText;

  // ---- 选角色数据 ----
  var charIds:Array<String> = [''];
  var charLabels:Array<String> = [L10n.t('online.lobby.ui_默认歌曲自带_a88b7d')];
  var charBuilt:Bool = false;
  var charIndex:Int = 0;
  var charScroll:Int = 0;

  var leaveConfirm:Bool = false;

  /** 临时提示（断线 / 操作不合法），下一次操作就清掉，避免像状态文本一样一直挂着。 */
  var noticeText:String = '';

  /** 上一帧算出来的文本签名：一样就不重写文本，省掉每帧的字符串分配。 */
  var lastSig:String = '';

  // ---- 移动端触屏按钮 ----
  // 手机上 T / C / S / N / H / ENTER / ESC 这些热键一个都按不到，
  // 所以每个动作都要有一个能点的出口（见 buildTouchButtons）。
  #if mobile
  static inline var TOUCH_BTN_X:Int = 12;
  static inline var TOUCH_BTN_Y:Int = 96;
  static inline var TOUCH_BTN_W:Int = 104;
  static inline var TOUCH_BTN_H:Int = 44;
  static inline var TOUCH_BTN_GAP:Int = 8;

  var touchButtons:Array<LanTouchButton> = [];
  #end

  override function create():Void
  {
    super.create();

    // 舞台用默认相机；HUD 单独一台 —— 舞台要 zoom，UI 不能跟着缩。
    camHUD = new FlxCamera();
    camHUD.bgColor.alpha = 0;
    FlxG.cameras.add(camHUD, false);

    // ---- 顶部信息条 ----
    topBar = new FlxSprite(0, 0).makeGraphic(FlxG.width, 72, 0x99000000);
    topBar.scrollFactor.set(0, 0);
    topBar.cameras = [camHUD];
    add(topBar);

    titleText = new FlxText(18, 8, 0, L10n.t('online.lobby.联机大厅_c84bf7'), 30);
    titleText.setFormat(Paths.uiFont(), 30, 0xFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    titleText.scrollFactor.set(0, 0);
    titleText.cameras = [camHUD];
    add(titleText);

    roomCodeText = new FlxText(18, 44, FlxG.width * 0.55, '', 16);
    roomCodeText.setFormat(Paths.uiFont(), 16, 0x4DE1FF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    roomCodeText.scrollFactor.set(0, 0);
    roomCodeText.cameras = [camHUD];
    add(roomCodeText);

    songText = new FlxText(FlxG.width * 0.42, 10, FlxG.width * 0.56, '', 20);
    songText.setFormat(Paths.uiFont(), 20, 0xFFF0A0, RIGHT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    songText.scrollFactor.set(0, 0);
    songText.cameras = [camHUD];
    add(songText);

    statusText = new FlxText(FlxG.width * 0.42, 40, FlxG.width * 0.56, '', 16);
    statusText.setFormat(Paths.uiFont(), 16, 0xFFFFFF, RIGHT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    statusText.scrollFactor.set(0, 0);
    statusText.cameras = [camHUD];
    add(statusText);

    // ---- 底部两张玩家条（对齐 PlayState 血条的位置，但只显示名字/角色/准备）----
    final cardW:Float = 452;
    final cardH:Float = 82;
    final cardY:Float = FlxG.height - cardH - 36;

    hostCard = new FlxSprite(16, cardY).makeGraphic(Std.int(cardW), Std.int(cardH), 0x99000000);
    hostCard.scrollFactor.set(0, 0);
    hostCard.cameras = [camHUD];
    add(hostCard);

    guestCard = new FlxSprite(FlxG.width - cardW - 16, cardY).makeGraphic(Std.int(cardW), Std.int(cardH), 0x99000000);
    guestCard.scrollFactor.set(0, 0);
    guestCard.cameras = [camHUD];
    add(guestCard);

    hostName = new FlxText(hostCard.x + 12, hostCard.y + 6, cardW - 140, '', 20);
    hostName.setFormat(Paths.uiFont(), 20, 0xFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    hostName.scrollFactor.set(0, 0);
    hostName.cameras = [camHUD];
    add(hostName);

    guestName = new FlxText(guestCard.x + 12, guestCard.y + 6, cardW - 140, '', 20);
    guestName.setFormat(Paths.uiFont(), 20, 0xFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    guestName.scrollFactor.set(0, 0);
    guestName.cameras = [camHUD];
    add(guestName);

    hostChar = new FlxText(hostCard.x + 12, hostCard.y + 36, cardW - 130, '', 14);
    hostChar.setFormat(Paths.uiFont(), 14, 0xBFE9FF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    hostChar.scrollFactor.set(0, 0);
    hostChar.cameras = [camHUD];
    add(hostChar);

    guestChar = new FlxText(guestCard.x + 12, guestCard.y + 36, cardW - 130, '', 14);
    guestChar.setFormat(Paths.uiFont(), 14, 0xBFE9FF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    guestChar.scrollFactor.set(0, 0);
    guestChar.cameras = [camHUD];
    add(guestChar);

    hostReady = new FlxText(hostCard.x + cardW - 124, hostCard.y + 12, 112, '', 18);
    hostReady.setFormat(Paths.uiFont(), 18, 0xFFF0A0, RIGHT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    hostReady.scrollFactor.set(0, 0);
    hostReady.cameras = [camHUD];
    add(hostReady);

    guestReady = new FlxText(guestCard.x + cardW - 124, guestCard.y + 12, 112, '', 18);
    guestReady.setFormat(Paths.uiFont(), 18, 0xFFF0A0, RIGHT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    guestReady.scrollFactor.set(0, 0);
    guestReady.cameras = [camHUD];
    add(guestReady);

    // ---- 聊天面板（右下，避开玩家条）----
    // 手机上软键盘会盖住屏幕下半部分（它只是叠在游戏画面上，不会改变 FlxG.height），
    // 所以整块聊天面板要抬到上半屏，否则输入框和「发送」按钮都在键盘后面。
    #if mobile
    final chatPanelY:Float = FlxG.height - 500;
    #else
    final chatPanelY:Float = FlxG.height - 336;
    #end

    chatPanel = new FlxSprite(FlxG.width - 410, chatPanelY).makeGraphic(394, 192, 0x88000000);
    chatPanel.scrollFactor.set(0, 0);
    chatPanel.cameras = [camHUD];
    add(chatPanel);

    chatLog = new FlxText(chatPanel.x + 10, chatPanel.y + 8, 374, '', 14);
    chatLog.setFormat(Paths.uiFont(), 14, 0xE0E0E0, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    chatLog.scrollFactor.set(0, 0);
    chatLog.cameras = [camHUD];
    add(chatLog);

    // 移动端在输入框右侧放一个「发送」按钮，所以输入框要短一点。
    #if mobile
    final inputW:Float = 300;
    #else
    final inputW:Float = 374;
    #end

    chatInput = new FlxInputText(chatPanel.x + 10, chatPanel.y + 152, inputW, '', 15, 0xFFFFFF, 0xAA000000);
    chatInput.font = Paths.uiFont();
    chatInput.borderStyle = FlxTextBorderStyle.NONE;
    chatInput.fieldBorderThickness = 0;
    chatInput.maxChars = 128;
    chatInput.scrollFactor.set(0, 0);
    chatInput.cameras = [camHUD];
    // 回车 / 软键盘的「发送」都走同一条提交路径（提交逻辑见 submitInput）。
    chatInput.onEnter.add(submitInput);

    /*
     * ★ 手指直接点输入框也算「进入打字」。
     *
     * 只靠 T 键打开时才会置 `chatFocus`，而触屏上玩家是点输入框的 —— 那时
     * `chatFocus` / `inputKind` 都还是「空闲」，于是：打一个 "c" 弹角色选单、
     * 按回车不但没发消息，还被 `controls.ACCEPT_P` 当成「准备」。
     * 这里把真实焦点同步成我们的状态，热键才让得干净。
     */
    chatInput.onFocusChange.add(function(focused:Bool)
    {
      if (focused)
      {
        if (inputKind == INPUT_NONE)
        {
          inputKind = INPUT_CHAT;
          chatInput.maxChars = 128;
          chatInput.text = '';
        }
        chatFocus = true;
      }
      else
      {
        chatFocus = false;
        inputKind = INPUT_NONE;
      }
      refreshCards();
    });
    add(chatInput);

    tipText = new FlxText(0, FlxG.height - 26, FlxG.width, '', 16);
    tipText.setFormat(Paths.uiFont(), 16, 0xCFCFCF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    tipText.scrollFactor.set(0, 0);
    tipText.cameras = [camHUD];
    add(tipText);

    // 触屏按钮要在选单覆盖层之前加：覆盖层的黑底是后加的，天然把它们压住。
    #if mobile
    buildTouchButtons();
    #end

    buildPicker();

    // ---- 会话回调（切 State / 销毁时必须撤掉，否则指向已死的文本） ----
    NetSession.onPeerJoined = function()
    {
      // 对方后到：房主把「已经选好的歌」补发一次，否则新来的客端要等到开局才知道是什么歌。
      if (NetSession.isHost) resendPick();
      refreshCards();
    };
    NetSession.onPeerName = function(_n:String) refreshCards();
    NetSession.onHostChanged = function(nowHost:Bool)
    {
      // 房主＝玩家侧（左），所以移交不只是「谁能选歌」，两人的控制侧也会跟着换。
      noticeText = nowHost
        ? L10n.t('online.lobby.ui_你成为房主由你选歌开_65cda2')
        : L10n.t('online.lobby.ui_房主已移交对方选歌开_84d80c');
      refreshCards();
    };
    NetSession.onPeerReady = function(_v:Bool) refreshCards();
    NetSession.onPeerCharacter = function(_id:String) refreshCards();
    // 大厅里收到「预选歌」只刷新显示：真正开局由 `start` 触发。
    NetSession.onPeerPick = function() refreshCards();
    NetSession.onChat = function(who:String, text:String) appendChatLine('$who: $text');
    NetSession.onDisconnect = function(reason:String)
    {
      noticeText = L10n.t('online.lobby.ui_对方断开reason离_992400', [reason]);
      refreshCards();
    };
    // 对方（房主）定歌：进歌前会先 `song` 再 `start`，这里只提示，跳转只认 `start`。
    NetSession.onSongRequest = function()
    {
      noticeText = L10n.t('online.lobby.ui_房主已定歌等房主按开_397147');
      refreshCards();
    };
    NetSession.onStart = function()
    {
      // `song`（已重新计时）一定先于 `start` 到达（同一条 TCP 流、同序）。
      FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
      FlatWipe.coverState(0.2, () -> FlxG.switchState(() -> new NetWaitState()));
    };

    #if mobile
    appendChatLine(L10n.t('online.lobby.ui_聊天点输入框打字点发_b3b1ed'));
    #else
    appendChatLine(L10n.t('online.lobby.ui_聊天按T输入回车发送_941492'));
    #end
    refreshCards();
  }

  // ========================================================================
  // 每帧
  // ========================================================================

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    NetSession.update();

    // 舞台 / 角色跟着「选的歌 + 双方选的角色」走，按签名变化在
    // `refreshCards()` 里重建（它本来就有文本签名缓存），这里只负责喂节拍。
    tickBeat(elapsed);

    if (mode != MODE_NONE)
    {
      updatePicker();
      return;
    }

    if (suppressInput)
    {
      suppressInput = false;
      refreshCards();
      return;
    }

    #if mobile
    // 触屏按钮放在热键之前：手机上 ENTER / ESC 这类热键根本按不到。
    final tapped:Null<String> = pollTouchButton();
    if (tapped != null)
    {
      handleTouchAction(tapped);
      return;
    }

    // 「发送」按钮的明暗跟着焦点走，而焦点变化不一定改变文本签名。
    syncTouchButtons();
    #end

    // ★ 「正在打字」= 我们自己开的标记 **或** 输入框真的持有焦点。
    //   手指点进输入框时 `chatFocus` 还是 false，只认它的话热键会全部生效：
    //   打一个 "c" 就弹角色选单，回车既不发消息、又顺手把准备状态切了。
    if (isTextEditing())
    {
      if (FlxG.keys.justPressed.ESCAPE || controls.BACK_P)
      {
        // 改昵称时 ESC ＝ 放弃这次修改（输入框里清空，名字保持原样）。
        cancelInput();
        return;
      }

      // 兜底：有的平台（安卓软键盘）回车只送 TEXT_INPUT/键位、不派发 `NEW_LINE`，
      // 输入框的 `onEnter` 就不会触发。这里补一条，保证「打字时的回车」永远只发消息。
      if (FlxG.keys.justPressed.ENTER)
      {
        submitInput(chatInput.text);
        return;
      }
      return;
    }

    if (FlxG.keys.justPressed.T)
    {
      beginChatInput();
      return;
    }

    if (FlxG.keys.justPressed.N)
    {
      leaveConfirm = false;
      beginNameInput();
      return;
    }

    if (FlxG.keys.justPressed.ESCAPE || controls.BACK_P)
    {
      leavePressed();
      return;
    }

    if (controls.ACCEPT_P)
    {
      leaveConfirm = false;
      toggleReady();
    }
    else if (FlxG.keys.justPressed.C)
    {
      leaveConfirm = false;
      openCharPicker();
    }
    else if (FlxG.keys.justPressed.S)
    {
      leaveConfirm = false;
      openSongPicker();
    }
    else if (FlxG.keys.justPressed.H)
    {
      leaveConfirm = false;
      giveHost();
    }

    refreshCards();
  }

  /** 输入框是否持有焦点（`chatFocus` 只是我们自己开的标记，触屏点进去时它是 false）。 */
  inline function isTextEditing():Bool
  {
    return chatFocus || FlxInputText.globalManager.isTyping;
  }

  /**
   * 提交输入框（回车 / 软键盘发送 / 移动端「发送」按钮都走这里）。
   *
   * 聊天与改昵称共用同一条收尾路径 —— 以前这段写在 `onEnter` 的闭包里，
   * 焦点又是靠 `T` 键打开的，触屏一聚焦就绕过了它，于是「回车 → 什么都没发」。
   */
  function submitInput(text:String):Void
  {
    final kind:Int = inputKind;
    final body:String = (text == null) ? '' : StringTools.trim(text);

    inputKind = INPUT_NONE;
    chatFocus = false;
    chatInput.endFocus();
    chatInput.text = '';

    if (kind == INPUT_NAME)
    {
      if (body.length == 0)
        noticeText = L10n.t('online.lobby.ui_昵称不能为空保持_d498e1') + NetSession.myName;
      else if (NetSession.setMyName(body))
        noticeText = L10n.t('online.lobby.ui_昵称已改为_1f4704') + NetSession.myName;
      else
        noticeText = L10n.t('online.lobby.ui_昵称不合法_dd2c8c');
    }
    else if (body.length > 0)
    {
      // 空回车什么都不做（以前会往聊天栏塞一行 "名字: "）。
      NetSession.sendChat(body);
      appendChatLine(NetSession.myName + ': ' + body);
    }

    // 回车也会被当成 ACCEPT：吞掉这一帧，免得「发消息/改名」顺手把准备状态也切了。
    suppressInput = true;
    refreshCards();
  }

  /** 放弃这次输入（ESC / 点了别处）：清空输入框，名字和消息都不动。 */
  function cancelInput():Void
  {
    chatFocus = false;
    inputKind = INPUT_NONE;
    chatInput.text = '';
    chatInput.endFocus();
    noticeText = '';
    refreshCards();
  }

  // ========================================================================
  // 移动端触屏按钮
  // ========================================================================

  #if mobile
  /**
   * 左上角竖排的触屏按钮 + 聊天框右侧的「发送」。
   *
   * 手机上键盘热键一个都按不到，所以每个动作都要有自己的按钮：
   * 准备 / 聊天 / 角色 / 选歌 / 改名 / 移交 / 退出。
   * 「选歌」「移交」在客端会变暗（点了也只会提示「只有房主能…」），
   * 比按钮凭空消失更好理解。
   */
  function buildTouchButtons():Void
  {
    final specs:Array<Array<String>> = [
      ['ready', L10n.t('online.lobby.准备_424a2a')],
      ['chat', L10n.t('online.lobby.聊天_c0abbf')],
      ['chars', L10n.t('online.lobby.角色_464f3d')],
      ['song', L10n.t('online.lobby.选歌_a49b4b')],
      ['name', L10n.t('online.lobby.改名_d23937')],
      ['host', L10n.t('online.lobby.移交_6a4522')],
      ['exit', L10n.t('online.lobby.退出_c39922')]
    ];

    var y:Float = TOUCH_BTN_Y;
    for (spec in specs)
    {
      final id:String = spec[0];
      final color:Int = (id == 'exit') ? 0x6E1A1A : 0x1E1E1E;
      final btn:LanTouchButton = new LanTouchButton(TOUCH_BTN_X, y, TOUCH_BTN_W, TOUCH_BTN_H, id, spec[1], 17, color);
      addTouchButton(btn);
      y += TOUCH_BTN_H + TOUCH_BTN_GAP;
    }

    // 发送：贴在聊天输入框右侧。软键盘的回车在各家输入法上并不可靠
    // （有的只送 TEXT_INPUT、有的干脆不派发键位），给一个明确的出口最稳。
    final send:LanTouchButton = new LanTouchButton(chatPanel.x + 316, chatPanel.y + 151, 62, 28, 'send', L10n.t('online.lobby.发送_1535fc'), 15, 0x1E1E1E);
    send.setDimmed(true);
    addTouchButton(send);
  }

  function addTouchButton(btn:LanTouchButton):Void
  {
    btn.bg.cameras = [camHUD];
    btn.label.cameras = [camHUD];
    add(btn.bg);
    add(btn.label);
    touchButtons.push(btn);
  }

  /**
   * 这一帧点到了哪个按钮（没有则 null）。
   *
   * 用 `camHUD` 的视口坐标比较：主相机带了 0.72 的 zoom，
   * `FlxG.mouse.x` / `touch.viewX` 都是按主相机换算的，拿来点 UI 会整体偏。
   */
  function pollTouchButton():Null<String>
  {
    #if FLX_POINTER_INPUT
    for (touch in FlxG.touches.list)
    {
      if (!touch.justPressed) continue;
      final pos = touch.getViewPosition(camHUD);
      final hit:Null<String> = touchButtonAt(pos.x, pos.y);
      pos.put();
      if (hit != null) return hit;
    }
    #end
    return null;
  }

  function touchButtonAt(px:Float, py:Float):Null<String>
  {
    for (b in touchButtons)
    {
      if (b.bg.visible && b.contains(px, py)) return b.id;
    }
    return null;
  }

  /** 触屏按钮按下：先收掉软键盘，再执行对应动作。 */
  function handleTouchAction(id:String):Void
  {
    // ★ 先把框里的字抄下来再收键盘：`cancelInput()` 会把输入框清空，
    //   等进到 'send' 分支再读就只能读到空串（「点发送没反应」就是这么来的）。
    final pendingText:String = chatInput.text;

    if (isTextEditing() || inputKind != INPUT_NONE) cancelInput();

    if (id != 'exit') leaveConfirm = false;

    switch (id)
    {
      case 'ready':
        toggleReady();
      case 'chat':
        beginChatInput();
      case 'chars':
        openCharPicker();
      case 'song':
        openSongPicker();
      case 'name':
        beginNameInput();
      case 'host':
        giveHost();
      case 'send':
        // 点「发送」时输入框已经被（它自己的触摸判定 + 上面的 cancelInput）收回焦点，
        // 所以只看焦点会永远判成「还没开始打字」——必须用抄下来的文本。
        final body:String = StringTools.trim(pendingText == null ? '' : pendingText);
        if (body.length == 0) beginChatInput();
        else submitInput(body);
      case 'exit':
        leavePressed();
    }

    refreshCards();
  }

  /** 按钮文案 / 配色跟着会话状态走（只在 `refreshCards()` 的签名变化时才调用）。 */
  function syncTouchButtons():Void
  {
    final isHost:Bool = NetSession.isHost;
    final canStart:Bool = isHost && NetSession.myReady && NetSession.peerReady;

    for (b in touchButtons)
    {
      if (b.id == 'ready')
      {
        b.setLabel(canStart ? L10n.t('online.lobby.开始_a3e3b8') : (NetSession.myReady ? L10n.t('online.lobby.取消准备_867778') : L10n.t('online.lobby.准备_424a2a')));
        b.setColor(NetSession.myReady ? 0x2E7D32 : 0x1E1E1E);
      }
      else if (b.id == 'song' || b.id == 'host')
      {
        b.setDimmed(!isHost);
      }
      else if (b.id == 'send')
      {
        b.setDimmed(!isTextEditing());
      }
    }
  }
  #end


  /** 聚焦输入框开始聊天。 */
  function beginChatInput():Void
  {
    noticeText = '';
    inputKind = INPUT_CHAT;
    chatFocus = true;
    chatInput.text = '';
    chatInput.maxChars = 128;
    chatInput.startFocus();
    refreshCards();
  }

  /**
   * 就地改昵称。
   *
   * ★ 复用聊天那个输入框而不是新开一个：两个 `FlxInputText` 同时在场时都会处理
   * 全局键盘，输入会串到另一个框里（房间码/端口时期踩过一次）。
   */
  function beginNameInput():Void
  {
    noticeText = L10n.t('online.lobby.ui_输入新昵称回车确认E_9bb8f9');
    inputKind = INPUT_NAME;
    chatFocus = true;
    chatInput.maxChars = 16;
    chatInput.text = NetSession.myName;
    chatInput.startFocus();
    chatInput.caretIndex = chatInput.text.length;
    refreshCards();
  }

  /**
   * 移交房主（H）。只在「已连接 + 自己是房主」时有效。
   *
   * 进歌之后不能再移交：`PlayState` 里两端是按 `isHost` 分好的「谁打玩家侧」，
   * 中途换人会让控制侧错位。
   */
  function giveHost():Void
  {
    if (!NetSession.connected)
    {
      noticeText = L10n.t('online.lobby.ui_还没连上对方没法移交_986ff2');
      refreshCards();
      return;
    }

    if (!NetSession.isHost)
    {
      noticeText = L10n.t('online.lobby.ui_你不是房主_d7a14a');
      refreshCards();
      return;
    }

    if (NetSession.transferHost())
    {
      FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
    }
    else
    {
      noticeText = L10n.t('online.lobby.ui_移交失败_5406df') + NetSession.lastError;
    }
    refreshCards();
  }

  // ========================================================================
  // 舞台 / 角色（PlayState 样式的大厅）
  // ========================================================================

  /**
   * 把舞台切到「当前选歌的舞台 + 双方角色」。
   *
   * 舞台取的是选歌里那份难度的 `stage`；还没选歌（或本机没这首歌）时用
   * `Constants.DEFAULT_STAGE`，至少能让人看见两个角色站在一个真实的舞台上。
   */
  function refreshStage():Void
  {
    final stageId:String = resolveStageId();
    final playerId:String = resolvePlayerChar();
    final opponentId:String = resolveOpponentChar();

    if (lobby.matches(stageId, playerId, opponentId)) return;

    if (stageSprite != null)
    {
      remove(stageSprite, true);
      stageSprite = null;
    }

    lobby.apply(stageId, playerId, opponentId);

    if (lobby.stage != null)
    {
      stageSprite = lobby.stage;
      add(stageSprite);
      fitCamera();
    }
  }

  /** 舞台 id：跟随房主定下的歌；没选歌/没这首时回默认舞台。 */
  function resolveStageId():String
  {
    final pick:Null<NetSongPick> = NetSession.pendingSong;
    if (pick == null) return Constants.DEFAULT_STAGE;

    final song:Null<Song> = fetchPickSong(pick);
    if (song == null) return Constants.DEFAULT_STAGE;

    final diff = song.getDifficulty(pick.diff, pick.variation);
    if (diff == null || diff.stage == null || diff.stage.length == 0) return Constants.DEFAULT_STAGE;
    return diff.stage;
  }

  /** 玩家侧（BF 位）角色：房主选的角色；没选就用歌曲自带的那位。 */
  function resolvePlayerChar():String
  {
    final own:String = NetSession.isHost ? NetSession.myCharacter : NetSession.peerCharacter;
    if (own != null && own.length > 0) return own;
    return songCharacter(true, 'bf');
  }

  /** 对手侧（DAD 位）角色：客端选的角色；没选就用歌曲自带的那位。 */
  function resolveOpponentChar():String
  {
    final own:String = NetSession.isHost ? NetSession.peerCharacter : NetSession.myCharacter;
    if (own != null && own.length > 0) return own;
    return songCharacter(false, 'dad');
  }

  function songCharacter(playerSide:Bool, fallback:String):String
  {
    final pick:Null<NetSongPick> = NetSession.pendingSong;
    if (pick == null) return fallback;

    final song:Null<Song> = fetchPickSong(pick);
    if (song == null) return fallback;

    final diff = song.getDifficulty(pick.diff, pick.variation);
    if (diff == null || diff.characters == null) return fallback;

    final id:String = playerSide ? diff.characters.player : diff.characters.opponent;
    return (id == null || id.length == 0) ? fallback : id;
  }

  /** 大厅里只按 id + 变体取歌，取不到就当没选。 */
  static function fetchPickSong(pick:NetSongPick):Null<Song>
  {
    try
    {
      return SongRegistry.instance.fetchEntry(pick.song, {variation: pick.variation});
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  /**
   * 相机取景：两侧角色中点 + 脚底。
   *
   * 舞台数据里的角色坐标是「脚底」，所以 y 用 `y + height`。
   * 0.72 的 zoom 让 1280 宽的画面能看到整块舞台（和 psych-online 的 lobby 接近）。
   */
  function fitCamera():Void
  {
    final focus = lobby.focus();
    final ZOOM:Float = 0.72;

    FlxG.camera.zoom = ZOOM;
    final viewW:Float = FlxG.width / ZOOM;
    final viewH:Float = FlxG.height / ZOOM;

    FlxG.camera.scroll.set(focus.x - viewW * 0.5, focus.y - viewH * 0.86);
  }

  /**
   * 大厅没有歌曲音频，`Conductor` 不会前进 —— 角色 idle 只能自己数拍。
   * bpm 读全局（默认 102），不影响实际歌曲。
   */
  function tickBeat(elapsed:Float):Void
  {
    final bpm:Float = Conductor.instance.bpm > 0 ? Conductor.instance.bpm : 102;
    beatAccum += elapsed * (bpm / 60.0);

    if (beatAccum >= 1.0)
    {
      // 别让掉帧攒出一串补拍：只走一拍，余下的丢掉。
      beatAccum = beatAccum - 1.0;
      if (beatAccum > 1.0) beatAccum = 0;
      lobby.beat();
    }
  }

  // ========================================================================
  // ready / 开局
  // ========================================================================

  function toggleReady():Void
  {
    noticeText = '';

    if (!NetSession.connected)
    {
      noticeText = NetSession.isHost ? L10n.t('online.lobby.ui_等待对方加入_085980') : L10n.t('online.lobby.ui_连接中_5e8eb2');
      refreshCards();
      return;
    }

    // 房主：双方都 ready 且歌已定 ⇒ 直接开局。
    if (NetSession.isHost && NetSession.myReady && NetSession.peerReady)
    {
      if (NetSession.pendingSong == null)
      {
        noticeText = L10n.t('online.lobby.ui_先_f9a03f') + hintPick();
        refreshCards();
        return;
      }
      startGame();
      return;
    }

    final next:Bool = !NetSession.myReady;
    NetSession.setReady(next);
    FunkinSound.playOnce(Paths.sound(next ? 'confirmMenu' : 'cancelMenu'), 0.6);
    refreshCards();
  }

  /**
   * 房主确认开局：把预选的歌重新「定」一遍（`beginSong` 会重发 `song` 并把开局计时归零），
   * 再发 `start`，两边一起进 `NetWaitState` 对齐时刻。
   */
  function startGame():Void
  {
    final pick:Null<NetSongPick> = NetSession.pendingSong;
    if (pick == null) return;

    final song:Null<Song> = SongRegistry.instance.fetchEntry(pick.song, {variation: pick.variation});
    if (song == null)
    {
      noticeText = L10n.t('online.lobby.ui_本机没有这首歌_274fda') + pick.song;
      refreshCards();
      return;
    }

    NetSession.beginSong(song, pick.diff, pick.variation, pick.instrumental.length > 0 ? pick.instrumental : null);
    NetSession.sendStart();

    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
    FlatWipe.coverState(0.2, () -> FlxG.switchState(() -> new NetWaitState()));
  }

  // ========================================================================
  // 选歌：直接进自由游玩
  // ========================================================================

  /**
   * 房主选歌 ⇒ 直接进 `FreeplayState`（真界面：搜索、难度、变体、试听都在）。
   *
   * `NetSession.lobbyPick` 告诉自由游玩「这次是从大厅进来的」：
   * 确认歌曲时不直接开局，而是 `stageSong()` 广播预选 → 回到本大厅；
   * 按返回也是回大厅，而不是回主菜单。
   */
  function openSongPicker():Void
  {
    if (!NetSession.isHost)
    {
      noticeText = L10n.t('online.lobby.ui_只有房主能选歌_7efbdd') + hintTransfer();
      refreshCards();
      return;
    }

    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
    NetSession.lobbyPick = true;

    // 光标停在「当前预选的歌」上，别每次都从第一首开始翻。
    final pick:Null<NetSongPick> = NetSession.pendingSong;
    if (pick != null)
    {
      funkin.ui.freeplay.FreeplayState.rememberedSongId = pick.song;
      funkin.ui.freeplay.FreeplayState.rememberedDifficulty = pick.diff;
    }

    // 大厅的舞台是注册表缓存实例、HUD 是独立相机，`destroy()` 里会 teardown / 摘相机，
    // 所以直接 switchState 就能干净交接。
    FlxG.switchState(() -> new funkin.ui.freeplay.FreeplayState());
  }

  /**
   * 房主重复广播一次当前的预选歌。
   *
   * 用在后进房间的客端身上：对方加入之前房主就选好了歌，`pick` 那条消息早就发完了，
   * 不补这一发，新来的客端要等到开局才知道是哪首歌。
   */
  function resendPick():Void
  {
    final pick:Null<NetSongPick> = NetSession.pendingSong;
    if (pick == null) return;

    final song:Null<Song> = fetchPickSong(pick);
    if (song == null) return;

    NetSession.stageSong(song, pick.diff, pick.variation, pick.instrumental.length > 0 ? pick.instrumental : null);
  }


  // ========================================================================
  // 选角色
  // ========================================================================

  function openCharPicker():Void
  {
    ensureCharBuilt();

    if (charIds.indexOf(NetSession.myCharacter) >= 0)
      charIndex = charIds.indexOf(NetSession.myCharacter);
    else
      charIndex = 0;

    charScroll = 0;

    mode = MODE_CHARS;
    ensureScroll();
    layoutPicker();
  }

  /**
   * 角色候选：默认 + 注册表里所有能真载入的角色。
   *
   * `listCharacterIds()` 返回的是启动时 `loadCharacterCache()` 填好的缓存，
   * 基础角色和已启用模组（Psych / Codename）的角色都在里面。
   * `-dead`（死亡姿势）这种明显不能唱歌的条目踢掉，否则选中就会「站着不动」。
   */
  function ensureCharBuilt():Void
  {
    if (charBuilt) return;
    charBuilt = true;

    charIds = [''];
    charLabels = [L10n.t('online.lobby.ui_默认歌曲自带_a88b7d')];

    final all:Array<String> = CharacterDataParser.listCharacterIds();
    all.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));

    for (id in all)
    {
      if (id == null || id.length == 0) continue;
      if (id == 'UNKNOWN') continue;
      if (id.toLowerCase().indexOf('dead') >= 0) continue;
      if (CharacterDataParser.fetchCharacterData(id) == null) continue;

      charIds.push(id);
      charLabels.push(id);
    }
  }

  function confirmChar():Void
  {
    NetSession.setCharacter(charIds[charIndex]);
    noticeText = '';
    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.6);
    closePicker();
  }

  // ========================================================================
  // 选单覆盖层
  // ========================================================================

  function buildPicker():Void
  {
    // 选单覆盖层全部挂 HUD 相机：舞台在默认相机上（会被 zoom 缩），
    // 混在一起的话后加进来的舞台会盖住选单。
    pickerDim = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF000000);
    pickerDim.alpha = 0.88;
    pickerDim.scrollFactor.set(0, 0);
    pickerDim.cameras = [camHUD];
    pickerDim.visible = false;
    add(pickerDim);

    pickerTitle = new FlxText(0, 60, 0, '', 30);
    pickerTitle.setFormat(Paths.uiFont(), 30, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    pickerTitle.screenCenter(X);
    pickerTitle.scrollFactor.set(0, 0);
    pickerTitle.cameras = [camHUD];
    pickerTitle.visible = false;
    add(pickerTitle);

    for (i in 0...ROWS)
    {
      final t:FlxText = new FlxText(0, 130 + i * 38, 0, '', 22);
      t.setFormat(Paths.uiFont(), 22, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.screenCenter(X);
      t.scrollFactor.set(0, 0);
      t.cameras = [camHUD];
      t.visible = false;
      add(t);
      pickerRows.push(t);
    }

    pickerHint = new FlxText(0, 130 + ROWS * 38 + 24, 0, '', 17);
    pickerHint.setFormat(Paths.uiFont(), 17, 0xCFCFCF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    pickerHint.screenCenter(X);
    pickerHint.scrollFactor.set(0, 0);
    pickerHint.cameras = [camHUD];
    pickerHint.visible = false;
    add(pickerHint);
  }

  function layoutPicker():Void
  {
    final on:Bool = mode != MODE_NONE;

    pickerDim.visible = on;
    pickerTitle.visible = on;
    pickerHint.visible = on;

    pickerTitle.text = L10n.t('online.lobby.选择角色自己那一侧_73fcd8');

    for (t in pickerRows)
      t.visible = on;

    // 选单盖住整屏时把触屏按钮一并藏掉：它们只是视觉上被压住，
    // 触摸判定不看遮挡，不藏的话闭着眼点也能点到。
    #if mobile
    for (b in touchButtons)
      b.setVisible(!on);
    #end

    refreshPickerRows();
  }

  function refreshPickerRows():Void
  {
    for (i in 0...ROWS)
    {
      final at:Int = charScroll + i;
      if (at >= charIds.length)
      {
        pickerRows[i].text = '';
        continue;
      }
      final sel:Bool = at == charIndex;
      pickerRows[i].text = (sel ? '> ' : '   ') + charLabels[at];
      pickerRows[i].color = sel ? 0xFFF0A0 : 0xFFFFFF;
    }

    pickerHint.text = L10n.t('online.lobby.选择ENTER确定E_fa3026');
  }

  function updatePicker():Void
  {
    if (FlxG.keys.justPressed.ESCAPE || controls.BACK_P)
    {
      closePicker();
      return;
    }

    if (controls.UI_UP_P) moveSelection(-1);
    else if (controls.UI_DOWN_P) moveSelection(1);

    if (controls.ACCEPT_P)
    {
      confirmChar();
      return;
    }

    refreshPickerRows();
  }

  function moveSelection(step:Int):Void
  {
    if (charIds.length == 0) return;
    charIndex = (charIndex + step + charIds.length) % charIds.length;

    ensureScroll();
    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
  }

  /** 让当前选中项始终留在可见窗口里。 */
  function ensureScroll():Void
  {
    if (charIndex < charScroll) charScroll = charIndex;
    if (charIndex >= charScroll + ROWS) charScroll = charIndex - ROWS + 1;
  }

  function closePicker():Void
  {
    mode = MODE_NONE;
    // 走统一的布局函数：它会把触屏按钮重新放出来（选单期间是被藏掉的）。
    layoutPicker();
    refreshCards();
  }

  // ========================================================================
  // 文本刷新
  // ========================================================================

  function refreshCards():Void
  {
    final waiting:String = L10n.t('online.lobby.等待加入_5cbcd3');
    final hostLabel:String = NetSession.isHost ? NetSession.myName : (NetSession.peerName.length > 0 ? NetSession.peerName : waiting);
    final guestLabel:String = NetSession.isHost ? (NetSession.peerName.length > 0 ? NetSession.peerName : waiting) : NetSession.myName;

    final hostReadyBool:Bool = NetSession.isHost ? NetSession.myReady : NetSession.peerReady;
    final guestReadyBool:Bool = NetSession.isHost ? NetSession.peerReady : NetSession.myReady;

    // 自己那一侧直接读本地值：还没连上时也能看到自己选的角色。
    final hostCharId:String = NetSession.isHost ? NetSession.myCharacter : NetSession.peerCharacter;
    final guestCharId:String = NetSession.isHost ? NetSession.peerCharacter : NetSession.myCharacter;

    final pick:Null<NetSongPick> = NetSession.pendingSong;

    final sig:String = [
      hostLabel, guestLabel, '$hostReadyBool', '$guestReadyBool',
      '$hostCharId', '$guestCharId', NetSession.connected ? '1' : '0',
      // 房主身份与「能不能接受加入」都会改变顶部的房间码文案，必须进签名。
      '${NetSession.isHost}', NetSession.canAccept() ? '1' : '0',
      NetLink.localIp(), NetLink.publicIp(),
      pick == null ? '' : '${pick.song}/${pick.diff}@${pick.variation}',
      inputKind == INPUT_NAME ? 'n' : '',
      noticeText, '$leaveConfirm'
    ].join('|');

    if (sig == lastSig) return;
    lastSig = sig;

    hostName.text = (NetSession.isHost ? '★ ' : '  ') + hostLabel;
    guestName.text = (NetSession.isHost ? '  ' : '★ ') + guestLabel;

    hostChar.text = L10n.t('online.lobby.角色_20f32e') + charLabel(hostCharId);
    guestChar.text = L10n.t('online.lobby.角色_20f32e') + charLabel(guestCharId);

    hostReady.text = hostReadyBool ? 'READY' : 'NOT READY';
    hostReady.color = hostReadyBool ? 0x8DFF8D : 0xFF8D8D;

    guestReady.text = (!NetSession.connected && NetSession.isHost) ? '——' : (guestReadyBool ? 'READY' : 'NOT READY');
    guestReady.color = guestReadyBool ? 0x8DFF8D : 0xFF8D8D;

    // 顶部房间码：内网 IP 是主要通道（同一路由器内直接连），公网只在真有公网时补上。
    // 可以在「内网」联机的关键就在这一行 —— 房主把这里的内网 IP 报给对面即可。
    final lans:Array<String> = NetLink.lanIps();
    final lanText:String = lans.length == 0
      ? (NetLink.localIpReady() ? L10n.t('online.lobby.ui_未取到内网IP_c5a833') : L10n.t('online.lobby.ui_内网IP检测中_16a947'))
      : lans.slice(0, 2).join(' / ') + ':' + NetSession.port();
    final wan:String = NetLink.publicIp();

    if (NetSession.canAccept())
      roomCodeText.text = L10n.t('online.lobby.ui_内网房间码_fcb5c2') + lanText
        + (wan.length > 0 ? L10n.t('online.lobby.ui_公网_17f175') + wan + ':' + NetSession.port() : '');
    else if (NetSession.connected)
      roomCodeText.text = L10n.t('online.lobby.ui_已加入房间_0c995b') + (NetSession.isHost ? L10n.t('online.lobby.ui_本端是房主移交来的不_15bc7b') : L10n.t('online.lobby.ui_房主_0558f3') + (NetSession.peerName.length > 0 ? NetSession.peerName : '…'));
    else
      roomCodeText.text = L10n.t('online.lobby.ui_内网IP检测中房主才_8aefaf');

    songText.text = pick == null
      ? (NetSession.isHost ? L10n.t('online.lobby.ui_尚未选歌_189654') + hintPickLong() : L10n.t('online.lobby.ui_等待房主选歌_135989'))
      : L10n.t('online.lobby.ui_本局歌曲_db8618') + songLabel(pick.song) + '   [' + pick.diff + ']';

    // 状态 / 提示
    if (noticeText.length > 0)
    {
      statusText.text = noticeText;
      tipText.text = tipFor(L10n.t('online.lobby.ui_ENTER准备C选角_55d322'));
    }
    else if (!NetSession.connected)
    {
      statusText.text = NetSession.canAccept() ? L10n.t('online.lobby.等待对方输入内网IP_dd584b') : L10n.t('online.lobby.连接中_5e8eb2');
      tipText.text = tipFor(L10n.t('online.lobby.ui_ENTER准备C选角_d48ba7'));
    }
    else if (leaveConfirm)
    {
      statusText.text = hintLeave();
      tipText.text = tipFor(L10n.t('online.lobby.ui_ESC离开_4d6ee8'));
    }
    else if (NetSession.isHost && NetSession.myReady && NetSession.peerReady)
    {
      statusText.text = pick == null
        ? L10n.t('online.lobby.ui_双方已准备还差一首歌_dcfaeb') + hintPick()
        : L10n.t('online.lobby.ui_可以开始了_eddd87') + hintStart();
      tipText.text = tipFor(L10n.t('online.lobby.ui_ENTER开始S换歌_e02b40'));
    }
    else if (!NetSession.isHost)
    {
      // 客端：不显示「按 ENTER 准备」以外的房主操作，但要说清房主是谁。
      statusText.text = (NetSession.myReady ? L10n.t('online.lobby.ui_你已准备等待房主开始_5644c7') : hintReady())
        + (pick == null ? L10n.t('online.lobby.ui_房主还没选歌_d48fed') : '');
      tipText.text = tipFor(L10n.t('online.lobby.ui_ENTER切换准备C_e73a52'));
    }
    else
    {
      statusText.text = NetSession.myReady ? L10n.t('online.lobby.你已准备等待对方_db1135') : hintReady();
      tipText.text = tipFor(L10n.t('online.lobby.ui_ENTER切换准备C_d8483a'));
    }

    #if mobile
    syncTouchButtons();
    #end

    // 文本签名变了才走到这里，正好用来决定要不要重建舞台/角色。
    refreshStage();
  }

  /**
   * 底部提示行。移动端只讲触屏按钮 —— 那里写的 `ENTER` / `ESC` 在手机上按不到，
   * 照着念只会让人以为界面坏了。
   */
  static function tipFor(keys:String):String
  {
    #if mobile
    return L10n.t('online.lobby.左上按钮准备聊天角色_3acb46');
    #else
    return keys;
    #end
  }

  /** 角色 id → 显示名（`psych:mod/name` 只留后半段，太长的一行放不下）。 */
  static function charLabel(id:String):String
  {
    if (id == null || id.length == 0) return L10n.t('online.lobby.歌曲自带_d63358');

    var short:String = id;
    final slash:Int = short.lastIndexOf('/');
    if (slash >= 0 && slash < short.length - 1) short = short.substr(slash + 1);
    if (short.length > 22) short = short.substr(0, 20) + '…';
    return short;
  }

  /** 歌曲 id → 可读歌名（查不到就用 id 本身）。 */
  static function songLabel(id:String):String
  {
    final song:Null<Song> = SongRegistry.instance.fetchEntry(id);
    return song == null ? id : song.songName;
  }

  // ========================================================================
  // 聊天 / 离开
  // ========================================================================

  function appendChatLine(line:String):Void
  {
    if (line == null || line.length == 0) return;
    chatLines.push(line);
    while (chatLines.length > CHAT_LINES) chatLines.shift();
    chatLog.text = chatLines.join('\n');
  }

  function leavePressed():Void
  {
    if (!leaveConfirm)
    {
      leaveConfirm = true;
      refreshCards();
      return;
    }
    leaveRoom();
  }

  function leaveRoom():Void
  {
    NetSession.shutdown('离开房间');
    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.6);
    FlatWipe.coverState(0.3, () -> FlxG.switchState(() -> new OnlineMenuState()));
  }

  override function destroy():Void
  {
    // 回调指向本 State 的文本，销毁后必须撤掉。
    NetSession.onPeerJoined = null;
    NetSession.onPeerName = null;
    NetSession.onHostChanged = null;
    NetSession.onPeerReady = null;
    NetSession.onPeerCharacter = null;
    NetSession.onPeerPick = null;
    NetSession.onChat = null;
    NetSession.onDisconnect = null;
    NetSession.onStart = null;
    NetSession.onSongRequest = null;

    // 舞台是注册表里的缓存实例：先摘出 State，再让它清理 props/角色，
    // 否则下一次 PlayState（或再进大厅）重建时会叠第二层背景。
    if (stageSprite != null) remove(stageSprite, true);
    stageSprite = null;
    lobby.teardown();

    if (camHUD != null) FlxG.cameras.remove(camHUD);

    super.destroy();
  }
}

#if mobile
/**
 * 大厅用的触屏按钮（底板 + 居中文字）。
 *
 * 不是一个 `FlxSprite` 子类：`FlxSprite` 挂不了子对象，而把文字单独作为 State 成员
 * 反而更好排（两块都挂 HUD 相机）。命中检测统一在 `LanRoomState.pollTouchButton()` 做，
 * 一次触摸只会命中一个按钮 —— 不会出现「按准备顺手把退出也按了」。
 */
private class LanTouchButton
{
  public final id:String;

  /** 底板：`makeGraphic` 出纯白图再染色，改状态只写 `color`，不重建位图。 */
  public final bg:FlxSprite;

  /** 居中文字。 */
  public final label:FlxText;

  final w:Float;
  final h:Float;
  var dimmed:Bool = false;

  public function new(x:Float, y:Float, w:Float, h:Float, id:String, text:String, fontSize:Int, color:Int)
  {
    this.id = id;
    this.w = w;
    this.h = h;

    bg = new FlxSprite(x, y).makeGraphic(Std.int(w), Std.int(h), 0xFFFFFFFF);
    bg.color = color;
    bg.alpha = 0.8;
    bg.scrollFactor.set(0, 0);

    label = new FlxText(x, y + Math.max(0, (h - fontSize * 1.2) * 0.5), w, text, fontSize);
    label.setFormat(Paths.uiFont(), fontSize, 0xFFFFFF, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
    label.scrollFactor.set(0, 0);
  }

  public inline function contains(px:Float, py:Float):Bool
  {
    return px >= bg.x && px <= bg.x + w && py >= bg.y && py <= bg.y + h;
  }

  public function setLabel(value:String):Void
  {
    if (label.text != value) label.text = value;
  }

  public function setColor(value:Int):Void
  {
    if (bg.color == value) return;
    bg.color = value;
  }

  /** 变暗表示「本端没有这个权限」，但仍然可以点（点了会给出原因）。 */
  public function setDimmed(dim:Bool):Void
  {
    if (dimmed == dim) return;
    dimmed = dim;
    bg.alpha = dim ? 0.42 : 0.8;
    label.alpha = dim ? 0.55 : 1;
  }

  public function setVisible(value:Bool):Void
  {
    bg.visible = value;
    label.visible = value;
  }
}
#end
#end
