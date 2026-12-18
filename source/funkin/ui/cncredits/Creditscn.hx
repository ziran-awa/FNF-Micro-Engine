package funkin.ui.cncredits;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.util.FlxTimer;
import flixel.math.FlxMath;
import flixel.group.FlxGroup;
import funkin.ui.MusicBeatState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.audio.FunkinSound;
import funkin.util.Messages;
import funkin.util.SwipeUtil;
import funkin.ui.options.NumberCodeSubState;

class Creditscn extends MusicBeatState
{
  // UI 元素
  var bg:FlxSprite;
  var overlay:FlxSprite;
  var cardBg:FlxSprite;
  var titleText:FlxText;
  var titleUnderline:FlxSprite;
  var avatarContainer:FlxSprite;
  var creditsAvatar:FlxSprite;
  var avatarInitial:FlxText;
  var creditsName:FlxText;
  var creditsDesc:FlxText;
  var pageNum:FlxText;
  var dotGroup:FlxGroup;
  var arrowLeft:FlxText;
  var arrowRight:FlxText;
  var qqidText:FlxText;

  // 数据（增加 bilibiliUrl 字段）
  var flatMembers:Array<
    {
      line:String,
      role:String,
      avatarPath:String,
      bilibiliUrl:String,
      qqid:String
    }> = [];
  var curSelected:Int = 0;
  var isSwitching:Bool = false;

  // 固定坐标（便于重置）
  var nameY:Float = 0;
  var descY:Float = 0;

  override function create():Void
  {
    super.create();
    buildFlatMembers();

    // 背景
    bg = new FlxSprite().loadGraphic(Paths.image('menuBG'));
    bg.setGraphicSize(Std.int(FlxG.width * 1.2));
    bg.screenCenter();
    add(bg);

    overlay = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
    overlay.alpha = 0.3;
    add(overlay);

    // 标题
    titleText = new FlxText(0, 30, FlxG.width, "《周五夜放克》中文汉化组 - 致谢");
    titleText.setFormat(Paths.uiFont(), 36, FlxColor.CYAN, CENTER);
    titleText.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(titleText);
    titleUnderline = new FlxSprite().makeGraphic(200, 3, FlxColor.CYAN);
    titleUnderline.screenCenter(X);
    titleUnderline.y = titleText.y + titleText.height + 4;
    add(titleUnderline);

    // 卡片背景
    cardBg = new FlxSprite();
    cardBg.makeGraphic(Std.int(FlxG.width * 0.7), Std.int(FlxG.height * 0.65), FlxColor.fromRGB(20, 20, 30));
    cardBg.screenCenter();
    cardBg.y = FlxG.height * 0.18;
    cardBg.alpha = 0.85;
    add(cardBg);

    // 头像容器（仅用于定位）
    avatarContainer = new FlxSprite();
    avatarContainer.makeGraphic(160, 160, FlxColor.TRANSPARENT);
    avatarContainer.screenCenter(X);
    avatarContainer.x = cardBg.x + (cardBg.width - 160) / 2;
    avatarContainer.y = cardBg.y + 30;
    add(avatarContainer);

    // 头像 Sprite
    creditsAvatar = new FlxSprite(avatarContainer.x + 5, avatarContainer.y + 5);
    creditsAvatar.makeGraphic(150, 150, FlxColor.BLUE); // 默认占位
    creditsAvatar.updateHitbox();
    add(creditsAvatar);

    // 白色边框
    var borderSprite = new FlxSprite(avatarContainer.x - 2, avatarContainer.y - 2);
    borderSprite.makeGraphic(164, 164, FlxColor.WHITE);
    borderSprite.alpha = 0.3;
    add(borderSprite);

    // 首字母文字（覆盖在头像之上）
    avatarInitial = new FlxText(0, 0, 160, "", 60);
    avatarInitial.setFormat(Paths.uiFont(), 60, FlxColor.WHITE, CENTER);
    avatarInitial.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    avatarInitial.x = avatarContainer.x;
    avatarInitial.y = avatarContainer.y + 40;
    avatarInitial.visible = false;
    add(avatarInitial);

    // 姓名
    creditsName = new FlxText(0, 0, Std.int(cardBg.width - 40), "", 40);
    creditsName.setFormat(Paths.uiFont(), 40, FlxColor.WHITE, CENTER);
    creditsName.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    creditsName.x = cardBg.x + 20;
    creditsName.y = avatarContainer.y + 170;
    add(creditsName);

    // 角色
    creditsDesc = new FlxText(0, 0, Std.int(cardBg.width - 40), "", 28);
    creditsDesc.setFormat(Paths.uiFont(), 28, FlxColor.YELLOW, CENTER);
    creditsDesc.setBorderStyle(OUTLINE, FlxColor.BLACK, 1);
    creditsDesc.x = cardBg.x + 20;
    creditsDesc.y = creditsName.y + creditsName.height + 10;
    add(creditsDesc);

    // 记录基准 Y
    nameY = creditsName.y;
    descY = creditsDesc.y;

    // 页码
    pageNum = new FlxText(0, 0, 0, "", 22);
    pageNum.setFormat(Paths.uiFont(), 22, FlxColor.GRAY, CENTER);
    pageNum.x = cardBg.x + cardBg.width / 2 - 30;
    pageNum.y = cardBg.y + cardBg.height - 40;
    add(pageNum);

    // 圆点指示器
    dotGroup = new FlxGroup();
    var dotSpacing:Int = 20;
    var totalDots:Int = flatMembers.length;
    var startX:Float = cardBg.x + (cardBg.width - (totalDots - 1) * dotSpacing) / 2;
    for (i in 0...totalDots)
    {
      var dot = new FlxSprite();
      dot.makeGraphic(10, 10, (i == curSelected) ? FlxColor.CYAN : FlxColor.GRAY);
      dot.x = startX + i * dotSpacing;
      dot.y = cardBg.y + cardBg.height - 20;
      dotGroup.add(dot);
    }
    add(dotGroup);

    // 左右箭头
    arrowLeft = new FlxText(0, 0, 0, "◄", 50);
    arrowLeft.setFormat(Paths.uiFont(), 50, FlxColor.WHITE, CENTER);
    arrowLeft.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    arrowLeft.alpha = 0.4;
    arrowLeft.x = 40;
    arrowLeft.y = FlxG.height / 2 - 25;
    add(arrowLeft);

    arrowRight = new FlxText(0, 0, 0, "►", 50);
    arrowRight.setFormat(Paths.uiFont(), 50, FlxColor.WHITE, CENTER);
    arrowRight.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    arrowRight.alpha = 0.4;
    arrowRight.x = FlxG.width - 70;
    arrowRight.y = FlxG.height / 2 - 25;
    add(arrowRight);

    #if mobile
    addBackButton(FlxG.width - 230, FlxG.height - 200, FlxColor.WHITE, goBack, 0.7);
    #end

    // 底部提示
    var hint = new FlxText(0, FlxG.height - 30, FlxG.width, "← / → 切换   ENTER 打开B站主页   ESC / BACKSPACE 返回", 18);
    hint.setFormat(Paths.uiFont(), 18, FlxColor.WHITE, CENTER);
    hint.setBorderStyle(OUTLINE, FlxColor.BLACK, 1);
    add(hint);

    // 显示第一页
    if (flatMembers.length > 0) updatePage(0, false);
  }

  // ---------- 数据填充（加入 B 站链接） ----------
  function buildFlatMembers():Void
  {
    flatMembers = [{
      line: "@XD_ZIRAN_233333",
      role: "主创兼代码编写\n其实也画一点贴图",
      avatarPath: "credits/ziran",
      bilibiliUrl: "https://space.bilibili.com/3493082584582646",
      qqid: "2914392051"
    }, {
      line: "@B站芒果君_Mango",
      role: "主创兼贴图绘画\n厉害的入",
      avatarPath: "credits/mango",
      bilibiliUrl: "https://space.bilibili.com/1229994235",
      qqid: "2813579993"
    }, {
      line: "@Lv233_Hx",
      role: "代码指导\n?强强?",
      avatarPath: "credits/lv233",
      bilibiliUrl: "https://space.bilibili.com/1071593999",
      qqid: "3506095220"
    }, {
      line: "@VC_LSVoiid玄虚",
      role: "贴图指导",
      avatarPath: "credits/void",
      bilibiliUrl: "https://space.bilibili.com/1497180547",
      qqid: "1544297767"
    }, {
      line: "@恰饭星店长",
      role: "贴图制作",
      avatarPath: "credits/star",
      bilibiliUrl: "https://space.bilibili.com/554653389",
      qqid: "3550302461"
    }];
    if (flatMembers.length == 0) flatMembers.push({
      line: "暂无数据",
      role: "",
      avatarPath: "",
      bilibiliUrl: "",
      qqid: ""
    });
  }

  function updatePage(index:Int, animated:Bool = false):Void
  {
    var member = flatMembers[index];

    // 处理头像
    var hasAvatar = (member.avatarPath != null && member.avatarPath != "");
    if (hasAvatar)
    {
      try
      {
        var img = Paths.image(member.avatarPath);
        if (img != null)
        {
          creditsAvatar.loadGraphic(img);
          creditsAvatar.visible = true;
          avatarInitial.visible = false;
        }
        else
        {
          showInitialAvatar(member.line);
        }
      }
      catch (e:Dynamic)
      {
        showInitialAvatar(member.line);
      }
    }
    else
    {
      showInitialAvatar(member.line);
    }
    if (creditsAvatar.graphic == null) // 安全兜底
    {
      creditsAvatar.makeGraphic(150, 150, FlxColor.GRAY);
    }
    creditsAvatar.updateHitbox();

    // 更新文字
    creditsName.text = member.line;
    creditsDesc.text = member.role + " (QQ: " + member.qqid + ")";
    pageNum.text = '${index + 1} / ${flatMembers.length}';

    // 重置位置（防止动画干扰累积）
    creditsName.y = nameY;
    creditsDesc.y = descY;

    // 更新圆点
    for (i in 0...dotGroup.length)
    {
      var dot = cast(dotGroup.members[i], FlxSprite);
      dot.color = (i == index) ? FlxColor.CYAN : FlxColor.GRAY;
    }

    if (!animated)
    {
      creditsAvatar.alpha = 1;
      creditsName.alpha = 1;
      creditsDesc.alpha = 1;
      pageNum.alpha = 1;
      cardBg.alpha = 0.85;
    }
  }

  function showInitialAvatar(name:String):Void
  {
    avatarInitial.visible = true;
    var firstChar = (name.length > 0) ? name.charAt(0).toUpperCase() : "?";
    avatarInitial.text = firstChar;
    var color = FlxColor.fromHSL((name.length * 50) % 360, 0.8, 0.5);
    creditsAvatar.makeGraphic(150, 150, color);
    creditsAvatar.visible = true;
    avatarInitial.x = creditsAvatar.x + 10;
    avatarInitial.y = creditsAvatar.y + 30;
    avatarInitial.visible = true;
  }

  function switchPage(delta:Int):Void
  {
    if (flatMembers.length == 0 || isSwitching) return;
    var newIndex = curSelected + delta;
    newIndex = FlxMath.wrap(newIndex, 0, flatMembers.length - 1);
    if (newIndex == curSelected) return;

    isSwitching = true;

    // 只淡出透明度，不动位置
    FlxTween.tween(cardBg, {alpha: 0.3}, 0.2);
    FlxTween.tween(creditsAvatar, {alpha: 0}, 0.2);
    FlxTween.tween(creditsName, {alpha: 0}, 0.2);
    FlxTween.tween(creditsDesc, {alpha: 0}, 0.2);
    FlxTween.tween(pageNum, {alpha: 0}, 0.2);
    FlxTween.tween(arrowLeft, {alpha: 0}, 0.2);
    FlxTween.tween(arrowRight, {alpha: 0}, 0.2);

    new FlxTimer().start(0.25, function(_)
    {
      curSelected = newIndex;
      updatePage(curSelected, true);

      // 淡入
      FlxTween.tween(cardBg, {alpha: 0.85}, 0.2);
      FlxTween.tween(creditsAvatar, {alpha: 1}, 0.2);
      FlxTween.tween(creditsName, {alpha: 1}, 0.2);
      FlxTween.tween(creditsDesc, {alpha: 1}, 0.2);
      FlxTween.tween(pageNum, {alpha: 1}, 0.2);
      FlxTween.tween(arrowLeft, {alpha: 0.4}, 0.2);
      FlxTween.tween(arrowRight, {alpha: 0.4}, 0.2);
      isSwitching = false;
    });
  }

  function goBack():Void
  {
    FunkinSound.playOnce(Paths.sound('cancelMenu'));
    FlatWipe.leaveTo(() -> new MainMenuState());
  }

  function openCurrentMemberUrl():Void
  {
    var url = flatMembers[curSelected].bilibiliUrl;
    if (url != null && url != "")
    {
      FlxG.openURL(url);
    }
    else
    {
      trace("当前成员没有 B 站主页链接");
    }
  }

  function handleTouchInput():Void
  {
    if (isSwitching) return;

    if (SwipeUtil.justSwipedLeft)
    {
      switchPage(1);
      return;
    }

    if (SwipeUtil.justSwipedRight)
    {
      switchPage(-1);
      return;
    }

    for (touch in FlxG.touches.list)
    {
      if (touch == null || !touch.justPressed) continue;

      var leftEdge:Bool = touch.x < FlxG.width * 0.22;
      var rightEdge:Bool = touch.x > FlxG.width * 0.78;
      var insideCard:Bool = (touch.y >= cardBg.y && touch.y <= cardBg.y + cardBg.height && touch.x >= cardBg.x && touch.x <= cardBg.x + cardBg.width);

      if (leftEdge)
      {
        switchPage(-1);
        return;
      }

      if (rightEdge)
      {
        switchPage(1);
        return;
      }

      if (insideCard)
      {
        openCurrentMemberUrl();
        return;
      }
    }
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (!isSwitching)
    {
      if (FlxG.keys.justPressed.LEFT || FlxG.keys.justPressed.A) switchPage(-1);
      else if (FlxG.keys.justPressed.RIGHT || FlxG.keys.justPressed.D) switchPage(1);

      handleTouchInput();

      // 按下 ENTER 键打开当前成员的 B 站主页
      if (FlxG.keys.justPressed.ENTER)
      {
        openCurrentMemberUrl();
      }
    }

    if (controls.BACK_P || FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.BACKSPACE #if android || FlxG.android.justReleased.BACK #end)
    {
      goBack();
    }
  }
}
