package funkin.ui.announcement;

import funkin.util.L10n;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.FlxSubState;
import flixel.graphics.FlxGraphic;
import flixel.input.gamepad.FlxGamepad;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.data.announcement.Announcement;
import funkin.data.announcement.AnnouncementCenter;
import funkin.ui.freeplay.RoundRectArt;
import funkin.ui.notifications.NotificationKind;
#if mobile
import funkin.util.TouchUtil;
#end

/**
 * 一条公告在弹窗里的一页。
 *
 * 正文太长时会被切成多页（见 {@link buildPages}），所以一页不一定等于一条公告。
 */
typedef AnnouncementPage =
{
  var entry:Announcement;
  var heading:String;
  var body:String;
  var meta:String;
  var kind:NotificationKind;
}

/**
 * 公告弹窗 —— 居中的一块卡片，**只有一个**，内容在里面翻页。
 *
 * 样式照设置界面（`OptionsState`）那套扁平深色：底 `#1C1C24`、描边 `#2A2A33`、
 * 主色蓝 `#3B9EFF`、正文 `#D6D6E0`、次要文字 `#8A8A98`，圆角 18，
 * 按钮是 `#25252E` 的圆角块（和设置页里的按钮同一档灰）。
 *
 * 交互：底部「上一页 / 下一页」按钮翻页（最后一页变成「完成」），右上角 × 关闭，
 * 键盘 ←/→/Enter、ESC 或手柄 B 也能操作；点正文同样翻到下一页。
 *
 * **分类标签**排在标题上方一排（全部 / 版本更新 / BUG 修复 / 活动 / 其它），点一下就只在这个
 * 分类里翻页，键盘 `1`~`5` 也能切。分类只过滤内容，页码、翻页按钮不变 ——
 * 也就是说「只看 BUG 修复」与「全部里翻到第 3 页」用的是同一套翻页逻辑。
 *
 * 做成 `FlxSubState` 而不是挂在 `FlxG.stage` 上的 sprite：substate 会暂停底下那个 state 的
 * update，标题页不会在玩家读公告的时候偷偷接受确认键跳进主菜单。
 *
 * @see funkin.data.announcement.AnnouncementCenter
 */
class AnnouncementPopup extends FlxSubState
{
  /* ===================== 设置页配色（与 OptionsState 保持一致）===================== */

  static inline final UI_ACCENT:Int = 0xFF3B9EFF;
  static inline final UI_PANEL:Int = 0xFF1C1C24;
  static inline final UI_DIVIDER:Int = 0xFF2A2A33;
  static inline final UI_RAISED:Int = 0xFF25252E;
  /** 按钮悬停时的提亮档（图形整体乘色只能变暗，所以直接换一张更亮的底图）。 */
  static inline final UI_RAISED_HOT:Int = 0xFF32323E;
  static inline final UI_TEXT_DIM:Int = 0xFF8A8A98;
  static inline final UI_TEXT_BODY:Int = 0xFFD6D6E0;
  static inline final OVERLAY_COLOR:Int = 0xBF000000;

  /* ===================== 尺寸 ===================== */

  static inline final PAD:Float = 30.0;
  static inline final RADIUS:Int = 18;
  static inline final MAX_CARD_WIDTH:Float = 780.0;
  static inline final CLOSE_SIZE:Float = 34.0;
  static inline final BTN_W:Float = 112.0;
  static inline final BTN_H:Float = 40.0;
  static inline final BTN_GAP:Float = 10.0;

  /**
   * 一页正文最多多少个汉字。超过就拆页，避免卡片高到屏幕外面去。
   *
   * 从 240 收到 200：分类标签那一排占了 44px，原来 240 字在 450 高的手机上就会顶出卡片底边。
   */
  static inline final MAX_BODY_CHARS:Int = 200;

  /** 分类标签高度 / 标签之间的间隙。 */
  static inline final TAB_H:Float = 28.0;
  static inline final TAB_GAP:Float = 8.0;

  /** 空分类的标签底色与文字色（比正常态更暗一点，提示「这里没东西」）。 */
  static inline final UI_TAB_EMPTY:Int = 0xFF202028;
  static inline final UI_TEXT_EMPTY:Int = 0xFF5A5A66;

  /** 打开后的输入锁，防止"按下去开标题页的那一下"顺手把公告也翻过去。 */
  static inline final INPUT_LOCK:Float = 0.35;

  /** 当前分类下的页（`rebuildPages()` 算出来的；切分类 = 重算一遍）。 */
  var pages:Array<AnnouncementPage> = [];

  var index:Int = 0;

  /** 传进来的全部公告，切分类时从这里过滤。 */
  var entries:Array<Announcement> = [];

  /** 当前分类 id（`all` / `update` / `bugfix` / `event` / `other`）。 */
  var category:String = AnnouncementCenter.CATEGORY_ALL;

  /** 打开时定位到的那条公告（首条未读）；只在第一次分页时用一次。 */
  var focusId:Null<String> = null;

  /** 分类标签（底块 + 文字）。 */
  var tabs:Array<TabChip> = [];

  /** 标签栏高度（`layoutPage()` 里读，`buildPages()` 不关心）。 */
  var tabRowHeight:Float = 0;

  var onClose:Null<Void->Void> = null;

  var overlay:FlxSprite;

  /** 卡片底（深色圆角块，尺寸在 `layoutPage()` 里按当前页重画）。 */
  var card:FlxSprite;

  /** 卡片描边（与卡片同尺寸的 1px 圆角描边，画在卡片之上）。 */
  var cardBorder:FlxSprite;

  /** 卡片顶部那条主色细线：设置页没有，但公告需要一点"这是新东西"的提示。 */
  var accentLine:FlxSprite;

  var divider:FlxSprite;

  var kindText:FlxText;
  var titleText:FlxText;
  var metaText:FlxText;
  var bodyText:FlxText;
  var pageText:FlxText;
  var hintText:FlxText;

  /** 右上角关闭按钮：圆角块 + 两笔斜杠。 */
  var closeBg:FlxSprite;
  var closeBars:Array<FlxSprite> = [];

  /** 底部翻页按钮。 */
  var prevBg:FlxSprite;
  var prevLabel:FlxText;
  var nextBg:FlxSprite;
  var nextLabel:FlxText;

  /** 卡片宽度，`create()` 里按屏幕算一次。 */
  var cardWidth:Float = 0;

  /** 文字可用宽度（卡片宽度减去两侧内边距）。 */
  var innerWidth:Float = 0;

  /** 当前卡片高度（`layoutPage()` 算出来的）。 */
  var cardHeight:Float = 0;

  var elapsed:Float = 0;

  var inputCooldown:Float = 0;

  var closing:Bool = false;

  /** 每个按钮当前的「悬停」状态，避免每帧重复重画底图。 */
  var buttonHot:Map<FlxSprite, Bool> = new Map();

  /**
   * The state this popup was opened over, remembered so {@link destroy} can give it back its
   * `persistentUpdate` flag.
   */
  var parentState:Null<FlxState> = null;

  /**
   * `FlxState.persistentUpdate` of the parent before the popup forced it off.
   */
  var parentPersistentUpdate:Bool = false;

  public function new(entries:Array<Announcement>, ?onClose:Void->Void, ?focusId:Null<String>):Void
  {
    super();

    this.onClose = onClose;
    this.entries = entries == null ? [] : entries;
    this.focusId = focusId;

    // 初始页由 `create()` 里的 `selectCategory(全部, true)` 生成 —— 那时卡片宽度才算出来。
  }

  /**
   * 在当前 state 上打开公告弹窗。
   *
   * @param target 要盖住的 state；传 `null` 则用 `FlxG.state`。
   * @param entries 公告列表，空列表时什么也不做。
   * @param onClose 弹窗关掉之后回调。
   * @return 打开的弹窗，没打开则为 `null`。
   */
  public static function open(?target:Null<FlxState>, entries:Array<Announcement>, ?onClose:Void->Void,
      ?focusId:Null<String>):Null<AnnouncementPopup>
  {
    if (entries == null || entries.length == 0) return null;

    var state:Null<FlxState> = target != null ? target : FlxG.state;
    if (state == null) return null;

    var popup:AnnouncementPopup = new AnnouncementPopup(entries, onClose, focusId);
    popup.parentState = state;
    state.openSubState(popup);
    return popup;
  }

  override function create():Void
  {
    super.create();

    // 标题页在开场后把 `persistentUpdate` 打开了，那个标志会让它在弹窗还开着的时候继续
    // update —— 于是"翻一页"的那次按键同时会触发标题页的"按任意键进入菜单"。这里临时关掉，
    // 关窗时在 `destroy()` 里还原。
    //
    // 放在 create() 而不是 open()：`openSubState` 会被脚本事件取消，取消了就永远不会创建，
    // 那时若已经把父 state 锁上就再也解不开。
    if (parentState != null)
    {
      parentPersistentUpdate = parentState.persistentUpdate;
      parentState.persistentUpdate = false;
    }

    // 小屏幕上留出 120px 边距会让卡片窄到放不下两行正文，所以窄屏只留 48px。
    cardWidth = Math.min(MAX_CARD_WIDTH, FlxG.width - 120);
    if (cardWidth < 420) cardWidth = FlxG.width - 48;
    innerWidth = cardWidth - PAD * 2;

    var stageWidth:Float = FlxG.width;
    var stageHeight:Float = FlxG.height;

    overlay = new FlxSprite().makeGraphic(Std.int(stageWidth), Std.int(stageHeight), OVERLAY_COLOR);
    overlay.alpha = 0;
    overlay.scrollFactor.set(0, 0);
    add(overlay);

    // 卡片和描边的实际尺寸在 layoutPage() 里按当前页重画（每页高度不一样）。
    card = new FlxSprite();
    card.alpha = 0;
    add(card);

    cardBorder = new FlxSprite();
    cardBorder.alpha = 0;
    add(cardBorder);

    accentLine = new FlxSprite(0, 0, RoundRectArt.getFill(40, 3, 2, UI_ACCENT));
    accentLine.alpha = 0;
    add(accentLine);

    divider = new FlxSprite(0, 0, RoundRectArt.getFill(Std.int(innerWidth), 1, 0, UI_DIVIDER));
    divider.alpha = 0;
    add(divider);

    closeBg = new FlxSprite(0, 0, RoundRectArt.getFill(Std.int(CLOSE_SIZE), Std.int(CLOSE_SIZE), 8, UI_RAISED));
    closeBg.alpha = 0;
    add(closeBg);

    for (i in 0...2)
    {
      var bar:FlxSprite = new FlxSprite().makeGraphic(15, 2, UI_TEXT_DIM);
      bar.origin.set(7.5, 1);
      bar.angle = i == 0 ? 45 : -45;
      bar.alpha = 0;
      closeBars.push(bar);
      add(bar);
    }

    kindText = makeText(13, UI_ACCENT, 'left');
    titleText = makeText(28, 0xFFFFFFFF, 'left');
    metaText = makeText(13, UI_TEXT_DIM, 'left');
    bodyText = makeText(19, UI_TEXT_BODY, 'left');
    pageText = makeText(13, UI_TEXT_DIM, 'right');
    hintText = makeText(13, UI_TEXT_DIM, 'left');

    for (text in [kindText, titleText, metaText, bodyText, pageText, hintText])
    {
      text.alpha = 0;
      add(text);
    }

    prevBg = new FlxSprite(0, 0, RoundRectArt.getFill(Std.int(BTN_W), Std.int(BTN_H), 8, UI_RAISED));
    prevLabel = makeButtonLabel(L10n.t('announce.上一页_f4f853'));
    nextBg = new FlxSprite(0, 0, RoundRectArt.getFill(Std.int(BTN_W), Std.int(BTN_H), 8, UI_RAISED));
    nextLabel = makeButtonLabel(L10n.t('announce.下一页_b4e1b5'));

    for (spr in [prevBg, nextBg])
    {
      spr.alpha = 0;
      add(spr);
    }
    for (text in [prevLabel, nextLabel])
    {
      text.alpha = 0;
      add(text);
    }

    // 分类标签要在 `innerWidth` 算出来之后才建（等宽平铺用到它）。
    buildTabs();

    // 首次分页：默认「全部」，并定位到第一条未读那一页。
    selectCategory(AnnouncementCenter.CATEGORY_ALL, true);

    // 淡入：overlay 和卡片一起。
    FlxTween.tween(overlay, {alpha: 0.86}, 0.28, {ease: FlxEase.quadOut});

    var faders:Array<FlxSprite> = [card, cardBorder, accentLine, divider, closeBg, prevBg, nextBg, kindText, titleText, metaText, bodyText, pageText,
      hintText, prevLabel, nextLabel];
    for (bar in closeBars) faders.push(bar);
    for (chip in tabs) faders.push(chip.bg);
    for (chip in tabs) faders.push(chip.label);

    for (sprite in faders)
    {
      FlxTween.tween(sprite, {alpha: 1}, 0.34, {ease: FlxEase.quadOut});
    }
  }

  /* ===================== 分类 ===================== */

  /**
   * 建分类标签：固定 5 个、等宽平铺。
   *
   * 等宽而不是按文字宽度排：标签位置在每次打开之间不变，玩家第二次就知道「BUG 修复」在哪儿。
   * 空分类不隐藏（那会让后面的标签跟着移位），只是底色和文字变暗。
   */
  function buildTabs():Void
  {
    final ids:Array<String> = [AnnouncementCenter.CATEGORY_ALL];
    for (id in AnnouncementCenter.CATEGORY_ORDER)
      ids.push(id);

    final count:Int = ids.length;
    final chipW:Float = Math.max(56, (innerWidth - TAB_GAP * (count - 1)) / count);

    for (id in ids)
    {
      final bg:FlxSprite = new FlxSprite(0, 0, RoundRectArt.getFill(Std.int(chipW), Std.int(TAB_H), 7, UI_RAISED));
      bg.alpha = 0;
      add(bg);

      final label:FlxText = new FlxText(0, 0, chipW, AnnouncementCenter.categoryLabel(id), 13);
      label.setFormat(Paths.uiFont(), 13, UI_TEXT_DIM, 'center');
      label.scrollFactor.set(0, 0);
      label.fieldWidth = chipW;
      label.alpha = 0;
      add(label);

      tabs.push({id: id, bg: bg, label: label, width: chipW});
    }
  }

  /**
   * 切分类：重算页、重画标签、重排卡片。
   *
   * @param id        目标分类。
   * @param keepFocus `true` 时尽量停在 {@link focusId} 那条所在页（只在首次打开用）。
   */
  public function selectCategory(id:String, ?keepFocus:Bool = false):Void
  {
    category = id;
    rebuildPages(keepFocus == true);
    refreshTabs();
    applyPage();
  }

  /** 按当前分类重建 `pages`。 */
  function rebuildPages(keepFocus:Bool):Void
  {
    pages = buildPages(AnnouncementCenter.byCategory(category));

    var target:Int = 0;

    if (keepFocus && focusId != null)
    {
      for (i in 0...pages.length)
      {
        final page:AnnouncementPage = pages[i];
        if (page.entry != null && page.entry.id == focusId)
        {
          target = i;
          break;
        }
      }
    }

    if (pages.length == 0) target = 0;
    if (target > pages.length - 1) target = pages.length - 1;
    if (target < 0) target = 0;

    index = target;
  }

  /** 重画标签的选中态 / 空分类态。 */
  function refreshTabs():Void
  {
    for (chip in tabs)
    {
      final selected:Bool = chip.id == category;
      final hasContent:Bool = AnnouncementCenter.byCategory(chip.id).length > 0;

      final color:Int = selected ? UI_ACCENT : (hasContent ? UI_RAISED : UI_TAB_EMPTY);
      final art:Null<FlxGraphic> = RoundRectArt.getFill(Std.int(chip.width), Std.int(TAB_H), 7, color);
      if (art != null) chip.bg.loadGraphic(art);

      chip.label.color = selected ? 0xFFFFFFFF : (hasContent ? UI_TEXT_BODY : UI_TEXT_EMPTY);
      buttonHot.set(chip.bg, false);
    }
  }

  /** 键盘 `1`~`5` 切分类；返回按下的序号，没按返回 -1。 */
  function pressedCategoryKey():Int
  {
    if (FlxG.keys.justPressed.ONE) return 0;
    if (FlxG.keys.justPressed.TWO) return 1;
    if (FlxG.keys.justPressed.THREE) return 2;
    if (FlxG.keys.justPressed.FOUR) return 3;
    if (FlxG.keys.justPressed.FIVE) return 4;

    return -1;
  }

  /** 第 `slot` 个标签的分类 id（0 = 全部，1.. = {@link AnnouncementCenter.CATEGORY_ORDER}）。 */
  static function tabIdAt(slot:Int):String
  {
    if (slot <= 0) return AnnouncementCenter.CATEGORY_ALL;

    final order:Array<String> = AnnouncementCenter.CATEGORY_ORDER;
    final i:Int = slot - 1;
    return i >= 0 && i < order.length ? order[i] : AnnouncementCenter.CATEGORY_ALL;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (closing) return;

    this.elapsed += elapsed;
    if (this.elapsed < INPUT_LOCK) return;

    updateButtonHover();

    if (inputCooldown > 0)
    {
      inputCooldown -= elapsed;
      return;
    }

    var back:Bool = FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.BACKSPACE;

    var gamepad:FlxGamepad = FlxG.gamepads.lastActive;
    if (gamepad != null && (gamepad.justPressed.B || gamepad.justPressed.BACK || gamepad.justPressed.START)) back = true;

    if (back)
    {
      dismiss();
      return;
    }

    // 1~5 切分类（和鼠标点标签等价）。
    final slot:Int = pressedCategoryKey();
    if (slot >= 0)
    {
      final wanted:String = tabIdAt(slot);
      if (wanted != category) selectCategory(wanted);
      inputCooldown = 0.12;
      return;
    }

    if (FlxG.keys.justPressed.LEFT)
    {
      previous();
      return;
    }

    if (FlxG.keys.justPressed.RIGHT || FlxG.keys.justPressed.SPACE || FlxG.keys.justPressed.ENTER)
    {
      next();
      return;
    }

    if (gamepad != null && gamepad.justPressed.ACCEPT)
    {
      next();
      return;
    }

    // 点击：× 关闭 / 底部按钮翻页 / 点正文也翻到下一页。
    var pressX:Float = Math.NaN;
    var pressY:Float = Math.NaN;
    var pressed:Bool = false;

    #if mobile
    var touch = TouchUtil.touch;
    if (touch != null && touch.justPressed)
    {
      pressX = touch.x;
      pressY = touch.y;
      pressed = true;
    }
    #end

    if (!pressed && FlxG.mouse.justPressed)
    {
      pressX = FlxG.mouse.x;
      pressY = FlxG.mouse.y;
      pressed = true;
    }

    if (pressed) handleClick(pressX, pressY);
  }

  /** 鼠标悬停时把按钮提亮一档（图形整体乘色只能变暗，所以换一张更亮的底图）。 */
  function updateButtonHover():Void
  {
    var mx:Float = FlxG.mouse.x;
    var my:Float = FlxG.mouse.y;

    setButtonHot(prevBg, inRect(prevBg.x, prevBg.y, BTN_W, BTN_H, mx, my) && index > 0);
    setButtonHot(nextBg, inRect(nextBg.x, nextBg.y, BTN_W, BTN_H, mx, my));
    setButtonHot(closeBg, inRect(closeBg.x, closeBg.y, CLOSE_SIZE, CLOSE_SIZE, mx, my));

    // 标签：选中的那个不动（点了也没变化），其余悬停提亮。
    for (chip in tabs)
    {
      final hot:Bool = chip.id != category && AnnouncementCenter.byCategory(chip.id).length > 0
        && inRect(chip.bg.x, chip.bg.y, chip.width, TAB_H, mx, my);
      setTabHot(chip, hot);
    }
  }

  /** 标签悬停：换一张更亮的底图（选中的标签永远保持主色，不走这里）。 */
  function setTabHot(chip:TabChip, hot:Bool):Void
  {
    if (buttonHot.get(chip.bg) == hot) return;

    buttonHot.set(chip.bg, hot);

    final color:Int = hot ? UI_RAISED_HOT : UI_RAISED;
    final art:Null<FlxGraphic> = RoundRectArt.getFill(Std.int(chip.width), Std.int(TAB_H), 7, color);
    if (art != null) chip.bg.loadGraphic(art);
  }

  function setButtonHot(sprite:FlxSprite, hot:Bool):Void
  {
    if (sprite == null) return;
    if (buttonHot.get(sprite) == hot) return;

    buttonHot.set(sprite, hot);

    final boxW:Int = Std.int(sprite.frameWidth);
    final boxH:Int = Std.int(sprite.frameHeight);
    if (boxW <= 0 || boxH <= 0) return;

    final art:Null<FlxGraphic> = RoundRectArt.getFill(boxW, boxH, 8, hot ? UI_RAISED_HOT : UI_RAISED);
    if (art != null) sprite.loadGraphic(art);
  }

  /** 点击分流：× 关闭 / 翻页按钮 / 卡片正文翻页。 */
  function handleClick(x:Float, y:Float):Void
  {
    // 分类标签压在最上面一层，先判它，否则点标签会被当成「点正文翻页」。
    for (chip in tabs)
    {
      if (inRect(chip.bg.x, chip.bg.y, chip.width, TAB_H, x, y))
      {
        if (chip.id != category)
        {
          selectCategory(chip.id);
          inputCooldown = 0.12;
        }
        return;
      }
    }

    if (inRect(closeBg.x, closeBg.y, CLOSE_SIZE, CLOSE_SIZE, x, y))
    {
      dismiss();
      return;
    }

    if (inRect(nextBg.x, nextBg.y, BTN_W, BTN_H, x, y))
    {
      next();
      return;
    }

    if (inRect(prevBg.x, prevBg.y, BTN_W, BTN_H, x, y))
    {
      previous();
      return;
    }

    if (inRect(card.x, card.y, cardWidth, cardHeight, x, y))
    {
      next();
    }
  }

  static inline function inRect(rx:Float, ry:Float, rw:Float, rh:Float, x:Float, y:Float):Bool
  {
    return x >= rx && x <= rx + rw && y >= ry && y <= ry + rh;
  }

  /**
   * 下一页；已经是最后一页就关掉。
   */
  function next():Void
  {
    // 空分类时这个按钮就是「关闭」。
    if (pages.length == 0 || index >= pages.length - 1)
    {
      dismiss();
      return;
    }

    index++;
    inputCooldown = 0.12;
    applyPage();
  }

  function previous():Void
  {
    if (index <= 0) return;

    index--;
    inputCooldown = 0.12;
    applyPage();
  }

  /**
   * 把当前页的内容写进各个 text，并重新排版。
   */
  function applyPage():Void
  {
    if (pages.length == 0)
    {
      applyEmpty();
      return;
    }

    if (index < 0) index = 0;
    if (index >= pages.length) index = pages.length - 1;

    var page:AnnouncementPage = pages[index];

    // 标题上那行显示这一条自己的分类：在「全部」里翻页时，一眼能看出这条是更新还是修 BUG。
    kindText.text = L10n.t('announce.公告_4682bd') + AnnouncementCenter.categoryLabel(AnnouncementCenter.categoryOf(page.entry));
    // 手动断行：CJK 文本在部分平台上不会被 wordWrap 自动断开。
    titleText.text = wrap(page.heading, (innerWidth - CLOSE_SIZE - 16) / 28);
    metaText.text = page.meta;
    bodyText.text = wrap(page.body, innerWidth / 19);

    pageText.text = '${index + 1} / ${pages.length}';
    hintText.text = L10n.t('announce.可在设置偏好设置里关_d3e333');
    nextLabel.text = (index >= pages.length - 1) ? L10n.t('announce.完成_769d88') : L10n.t('announce.下一页_b4e1b5');

    nextBg.visible = true;
    nextLabel.visible = true;
    prevBg.visible = index > 0;
    prevLabel.visible = index > 0;

    layoutPage();
  }

  /**
   * 当前分类一条公告都没有。
   *
   * 卡片照样画出来（否则「点了标签什么都没发生」），只是正文换成一句提示，
   * 底部只留一个「关闭」——分类标签本身仍然可以点，直接换到别的分类。
   */
  function applyEmpty():Void
  {
    index = 0;

    kindText.text = L10n.t('announce.公告栏_3921b6');
    titleText.text = L10n.t('announce.这个分类下还没有内容_d06f44');
    metaText.text = '';
    bodyText.text = wrap(L10n.t('announce.换个分类看看或者等下_1f07cb'), innerWidth / 19);
    pageText.text = '';
    hintText.text = L10n.t('announce.ui_可在设置偏好设置里关_d3e333');
    nextLabel.text = L10n.t('announce.关闭_b15d91');

    nextBg.visible = true;
    nextLabel.visible = true;
    prevBg.visible = false;
    prevLabel.visible = false;

    layoutPage();
  }

  /** 把分类标签从 `x` 开始等宽铺开。 */
  function layoutTabs(x:Float, y:Float):Void
  {
    var cursor:Float = x;

    for (chip in tabs)
    {
      chip.bg.setPosition(cursor, y);
      chip.label.setPosition(cursor, y + (TAB_H - chip.label.height) * 0.5);
      cursor += chip.width + TAB_GAP;
    }
  }

  /**
   * 按内容高度重排卡片。
   */
  function layoutPage():Void
  {
    var footerHeight:Float = BTN_H;

    var block:Float = PAD
      + kindText.height
      + 10
      + TAB_H
      + 16
      + titleText.height
      + (metaText.text.length > 0 ? metaText.height + 10 : 4)
      + bodyText.height
      + 22
      + 1
      + 20
      + footerHeight;

    var height:Float = block + PAD;

    // 极端长的正文仍然可能超屏：允许它顶到屏幕边缘而不是跑到画面外。
    if (height > FlxG.height - 32) height = FlxG.height - 32;

    cardHeight = height;

    var cardX:Float = (FlxG.width - cardWidth) * 0.5;
    var cardY:Float = Math.max(16, (FlxG.height - cardHeight) * 0.5);

    // 卡片尺寸每页都可能变，所以两张圆角图都要重画（`RoundRectArt` 自己按尺寸做缓存）。
    final cardArt:Null<FlxGraphic> = RoundRectArt.getFill(Std.int(cardWidth), Std.int(cardHeight), RADIUS, UI_PANEL);
    if (cardArt != null) card.loadGraphic(cardArt);
    card.setPosition(cardX, cardY);

    final borderArt:Null<FlxGraphic> = RoundRectArt.getOutline(Std.int(cardWidth), Std.int(cardHeight), RADIUS, 1, UI_DIVIDER);
    if (borderArt != null) cardBorder.loadGraphic(borderArt);
    cardBorder.setPosition(cardX, cardY);

    var x:Float = cardX + PAD;
    var y:Float = cardY + PAD;

    // 「▬ 公告」：一小段主色短线 + 分类文字，和设置页的分区标题一个意思。
    accentLine.setPosition(x, y + 7);
    kindText.setPosition(x + 50, y);
    y += kindText.height + 10;

    // 分类标签：等宽平铺，位置固定（见 `buildTabs()`）。
    layoutTabs(x, y);
    y += TAB_H + 16;

    titleText.setPosition(x, y);
    y += titleText.height + 8;

    if (metaText.text.length > 0)
    {
      metaText.setPosition(x, y);
      y += metaText.height + 10;
    }
    else
    {
      y += 4;
    }

    bodyText.setPosition(x, y);
    y += bodyText.height + 22;

    divider.setPosition(x, y);
    y += 1 + 20;

    // 页脚：左提示、右页码 + 按钮（右对齐成一排）。
    var nextX:Float = cardX + cardWidth - PAD - BTN_W;
    var prevX:Float = nextX - BTN_GAP - BTN_W;

    nextBg.setPosition(nextX, y);
    prevBg.setPosition(prevX, y);

    nextLabel.setPosition(nextX + (BTN_W - nextLabel.width) * 0.5, y + (BTN_H - nextLabel.height) * 0.5);
    prevLabel.setPosition(prevX + (BTN_W - prevLabel.width) * 0.5, y + (BTN_H - prevLabel.height) * 0.5);

    pageText.setPosition((index > 0 ? prevX : nextX) - 12 - pageText.width, y + (BTN_H - pageText.height) * 0.5);
    hintText.setPosition(x, y + (BTN_H - hintText.height) * 0.5);

    // 关闭按钮贴在右上角（压在标题行右边）。
    var closeX:Float = cardX + cardWidth - PAD - CLOSE_SIZE + 8;
    var closeY:Float = cardY + PAD - 6;
    closeBg.setPosition(closeX, closeY);

    var closeCX:Float = closeX + CLOSE_SIZE * 0.5;
    var closeCY:Float = closeY + CLOSE_SIZE * 0.5;
    for (bar in closeBars)
    {
      bar.setPosition(closeCX - bar.frameWidth * 0.5, closeCY - bar.frameHeight * 0.5);
    }
  }

  /**
   * 淡出，然后关掉弹窗并回调。
   */
  function dismiss():Void
  {
    if (closing) return;
    closing = true;

    var faders:Array<FlxSprite> = [overlay, card, cardBorder, accentLine, divider, closeBg, prevBg, nextBg, kindText, titleText, metaText, bodyText,
      pageText, hintText, prevLabel, nextLabel];
    for (bar in closeBars) faders.push(bar);
    for (chip in tabs) faders.push(chip.bg);
    for (chip in tabs) faders.push(chip.label);

    for (target in faders)
    {
      FlxTween.cancelTweensOf(target);
      FlxTween.tween(target, {alpha: 0}, 0.2, {ease: FlxEase.quadIn});
    }

    // 用 card 的淡出当收尾：它和上面那批同时结束，等它完成再真正 close()。
    FlxTween.cancelTweensOf(card);
    FlxTween.tween(card, {alpha: 0}, 0.2, {
      ease: FlxEase.quadIn,
      onComplete: function(_:FlxTween):Void
      {
        var callback:Null<Void->Void> = onClose;
        onClose = null;

        close();

        if (callback != null) callback();
      }
    });
  }

  override function destroy():Void
  {
    var all:Array<FlxSprite> = [overlay, card, cardBorder, accentLine, divider, closeBg, prevBg, nextBg, kindText, titleText, metaText, bodyText,
      pageText, hintText, prevLabel, nextLabel];
    for (bar in closeBars) all.push(bar);
    for (chip in tabs) all.push(chip.bg);
    for (chip in tabs) all.push(chip.label);

    for (target in all)
    {
      if (target == null) continue;
      FlxTween.cancelTweensOf(target);
    }

    // 把 `persistentUpdate` 还给标题页（见 create()）。
    if (parentState != null)
    {
      parentState.persistentUpdate = parentPersistentUpdate;
      parentState = null;
    }

    super.destroy();
  }

  /* ===================== 文本工具 ===================== */

  function makeText(size:Int, color:Int, align:String):FlxText
  {
    var field:FlxText = new FlxText(0, 0, innerWidth, '', size);
    field.setFormat(Paths.uiFont(), size, color, align);
    // 断行由 wrap() 手工插入，交给引擎反而会和手工换行打架。
    field.wordWrap = false;
    field.scrollFactor.set(0, 0);
    field.fieldWidth = innerWidth;
    return field;
  }

  function makeButtonLabel(text:String):FlxText
  {
    var field:FlxText = new FlxText(0, 0, 0, text, 16);
    field.setFormat(Paths.uiFont(), 16, UI_TEXT_BODY, 'center');
    field.scrollFactor.set(0, 0);
    return field;
  }

  /**
   * 按"宽度单位"手工折行。
   *
   * `maxUnits` 是一行能放几个汉字；ASCII 字符按半个汉字宽计算，这样英文单词与中文混排时也
   * 不会撑出卡片。已有换行符保留（正文里用它分段）。
   */
  static function wrap(text:Null<String>, maxUnits:Float):String
  {
    if (text == null || text.length == 0) return '';

    var limit:Float = Math.max(8, maxUnits);
    var output:StringBuf = new StringBuf();
    var used:Float = 0;

    var lines:Array<String> = text.split('\n');
    for (lineIndex in 0...lines.length)
    {
      if (lineIndex > 0) output.add('\n');

      var line:String = lines[lineIndex];
      used = 0;

      for (i in 0...line.length)
      {
        var code:Int = StringTools.fastCodeAt(line, i);
        // ASCII 可见字符占半格，其余（汉字、全角标点）占一格。
        var unit:Float = (code >= 32 && code < 127) ? 0.5 : 1.0;

        if (used + unit > limit && used > 0)
        {
          output.add('\n');
          used = 0;
        }

        output.addChar(code);
        used += unit;
      }
    }

    return output.toString();
  }

  /* ===================== 页面切分 ===================== */

  static function buildPages(entries:Array<Announcement>):Array<AnnouncementPage>
  {
    var result:Array<AnnouncementPage> = [];
    if (entries == null) return result;

    for (entry in entries)
    {
      if (entry == null) continue;

      var kind:NotificationKind = AnnouncementCenter.kindOf(entry);
      var meta:String = metaOf(entry);
      var body:String = entry.body == null ? '' : StringTools.trim(entry.body);
      if (body.length == 0) body = L10n.t('announce.这条公告没有正文_22ca23');

      var chunks:Array<String> = splitBody(body);
      for (i in 0...chunks.length)
      {
        var heading:String = entry.title == null ? '' : entry.title;
        if (chunks.length > 1) heading += '（${i + 1}/${chunks.length}）';

        result.push({
          entry: entry,
          heading: heading,
          body: chunks[i],
          meta: meta,
          kind: kind
        });
      }
    }

    return result;
  }

  static function metaOf(entry:Announcement):String
  {
    var date:String = entry.date == null ? '' : StringTools.trim(entry.date);
    return date.length > 0 ? date : '';
  }

  /**
   * 按段落切分正文，累积到 {@link MAX_BODY_CHARS} 就另起一页。
   */
  static function splitBody(body:String):Array<String>
  {
    var result:Array<String> = [];

    if (body.length <= MAX_BODY_CHARS)
    {
      result.push(body);
      return result;
    }

    var current:StringBuf = new StringBuf();
    var length:Int = 0;

    for (paragraph in body.split('\n'))
    {
      // 单个段落自己就超长：按字数硬切。
      var lines:Array<String> = paragraph.length <= MAX_BODY_CHARS ? [paragraph] : hardSplit(paragraph);

      for (line in lines)
      {
        if (length > 0 && length + line.length > MAX_BODY_CHARS)
        {
          result.push(StringTools.trim(current.toString()));
          current = new StringBuf();
          length = 0;
        }

        if (length > 0)
        {
          current.add('\n');
          length += 1;
        }

        current.add(line);
        length += line.length;
      }
    }

    var tail:String = StringTools.trim(current.toString());
    if (tail.length > 0) result.push(tail);

    return result;
  }

  static function hardSplit(text:String):Array<String>
  {
    var result:Array<String> = [];
    var start:Int = 0;

    while (start < text.length)
    {
      var take:Int = Std.int(Math.min(MAX_BODY_CHARS, text.length - start));
      result.push(text.substr(start, take));
      start += take;
    }

    return result;
  }
}

/**
 * 一个分类标签：底块 + 文字。`width` 存下来，重画底图和命中判定都要用。
 */
private typedef TabChip =
{
  var id:String;
  var bg:FlxSprite;
  var label:FlxText;
  var width:Float;
}
