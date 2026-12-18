package funkin.ui;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxColor;
import funkin.ui.flat.FlatUI;
import funkin.ui.freeplay.RoundRectArt;

/**
 * Opens a yes/no dialog box as a substate over the current state.
 *
 * ## 它现在不是「弹窗」，是「覆盖板」
 *
 * 唯一的使用者是 `ControlsMenu`：它把 `Prompt` 当成**内嵌成员**用（`add(prompt)` +
 * `exists = false/true` 切换），不走 `openSubState()`。这个用法下它不能抢输入 ——
 * 「按任意键重新绑定」要求按键事件照常流到菜单上，而真正的弹窗
 * （{@link funkin.ui.flat.FlatDialog}）会开独立相机、锁住输入、只认自己的按钮。
 *
 * 所以视觉上对齐扁平风格（圆角 + `FlatUI` 配色 + 无描边），结构上**不要**改成 SubState。
 */
@:nullSafety
class Prompt extends flixel.FlxSubState
{
  inline static var MARGIN = 100;

  /** 板子的圆角半径。比 `FlatDialog` 的 18 大一档——这块板铺得很开，小圆角在大面积上显得方。 */
  inline static var RADIUS:Int = 22;

  /** 正文字号。原来的 42 配 4px 黑描边是街机字风格，扁平化后降到 30 并去掉描边。 */
  inline static var TEXT_SIZE:Int = 30;

  public var onYes:Null<Void->Void>;
  public var onNo:Null<Void->Void>;
  public var buttons:TextMenuList;
  public var field:FlxText;
  public var back:Null<FlxSprite>;

  var style:ButtonStyle;

  public function new(text:String, style:ButtonStyle = Ok)
  {
    this.style = style;
    super(0x80000000);

    buttons = new TextMenuList(Horizontal);

    // 板宽固定成屏幕的 7 成，`alignment = CENTER` 才有意义（`fieldWidth = 0` 时宽度等于文本
    // 宽度，居中等于没做）。多行文案由调用方用 `\n` 控制，太长的自动折行。
    field = new FlxText(0, 0, FlxG.width * 0.7, text, TEXT_SIZE);
    field.setFormat(Paths.uiFont(), TEXT_SIZE, FlatUI.TEXT, FlxTextAlign.CENTER);
    field.wordWrap = true;
    field.scrollFactor.set(0, 0);
  }

  override function create()
  {
    super.create();

    field.y = MARGIN;
    field.screenCenter(X);
    add(field);

    createButtons();
    add(buttons);
  }

  /**
   * 画底板。
   *
   * @param color 不传就跟随主题（`FlatUI.PANEL`）。**不要再传浅黄色**：原来的
   *              `0xFFfafd6d` 配白色 42px 描边字，白字压在浅黄上对比度极低，
   *              在亮色主题下基本看不清。
   */
  public function createBg(width:Int, height:Int, color:Int = -1):Void
  {
    final fill:Int = color == -1 ? FlatUI.PANEL : color;

    back = new FlxSprite(0, 0, RoundRectArt.getFill(width, height, RADIUS, opaque(fill)));
    back.screenCenter(XY);
    back.scrollFactor.set(0, 0);
    add(back);

    var backObj = members.pop();
    if (backObj != null) members.unshift(backObj); // bring to front

    // 板是后建的（调用方顺序是 `create()` → `createBg*()`），所以文字的垂直居中放在这里做，
    // 而不是靠调用方在一行一句话前面堆一串 `\n` 来「推」位置。
    field.screenCenter(X);
    field.y = back.y + (back.height - field.height) * 0.5;
  }

  public function createBgFromMargin(margin = MARGIN, color:Int = -1)
  {
    createBg(Std.int(FlxG.width - margin * 2), Std.int(FlxG.height - margin * 2), color);
  }

  public function setButtons(style:ButtonStyle)
  {
    if (this.style != style)
    {
      this.style = style;
      createButtons();
    }
  }

  function createButtons()
  {
    // destroy previous buttons
    while (buttons.members.length > 0)
    {
      buttons.remove(buttons.members[0], true).destroy();
    }

    switch (style)
    {
      case Yes_No:
        createButtonsHelper("确定", "取消");
      case Ok:
        createButtonsHelper("确定");
      case Custom(yes, no):
        createButtonsHelper(yes, no);
      case None:
        buttons.exists = false;
    };
  }

  function createButtonsHelper(yes:String, ?no:String)
  {
    buttons.exists = true;
    // pass anonymous functions rather than the current callbacks, in case they change later
    var yesButton = buttons.createItem(yes, function()
    {
      if (onYes != null) onYes();
      else
        FlxG.log.warn("onYes function was called without being set");
    });
    yesButton.screenCenter(X);
    yesButton.y = FlxG.height - yesButton.height - MARGIN;
    yesButton.scrollFactor.set(0, 0);
    if (no != null)
    {
      // place right
      yesButton.x = FlxG.width - yesButton.width - MARGIN;

      var noButton = buttons.createItem(no, function() if (onNo != null) onNo());
      noButton.x = MARGIN;
      noButton.y = FlxG.height - noButton.height - MARGIN;
      noButton.scrollFactor.set(0, 0);
    }
  }

  public function setText(text:String)
  {
    field.text = text;
    field.screenCenter(X);

    // 换了文案，行数可能变，垂直居中要跟着重算。
    if (back != null) field.y = back.y + (back.height - field.height) * 0.5;
  }

  static inline function opaque(color:Int):Int
  {
    return 0xFF000000 | (color & 0xFFFFFF);
  }
}

enum ButtonStyle
{
  Ok;
  Yes_No;
  Custom(yes:String, no:Null<String>); // Todo: more than 2
  None;
}
