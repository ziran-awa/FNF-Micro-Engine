package funkin.play;

import flixel.FlxSprite;
import funkin.play.PlayState.PlayStateParams;
import funkin.graphics.FunkinSprite;
import funkin.ui.MusicBeatState;
import flixel.addons.transition.FlxTransitionableState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
#if mobile
import funkin.util.TouchUtil;
import funkin.util.SwipeUtil;
#end

class GitarooPause extends MusicBeatState
{
  /**
   * 离开暂停菜单时的帘幕时长。
   *
   * 「重开」会 new 一个全新的 `PlayState`（重建舞台、角色、整张谱面的音符），是这条链上最重
   * 的一下；「退出到菜单」要重建菜单列并预热歌单。两者原来都是硬切。
   */
  inline static var EXIT_COVER_DURATION:Float = 0.22;

  var replayButton:FlxSprite;
  var cancelButton:FlxSprite;

  var replaySelect:Bool = false;

  var previousParams:Null<PlayStateParams>;

  public function new(?previousParams:PlayStateParams):Void
  {
    super();

    this.previousParams = previousParams;
  }

  override function create():Void
  {
    if (FlxG.sound.music != null)
    {
      FlxG.sound.music.destroy();
      FlxG.sound.music = null;
    }

    var bg:FunkinSprite = FunkinSprite.create('pauseAlt/pauseBG');
    bg.setGraphicSize(Std.int(FlxG.width));
    bg.updateHitbox();
    bg.screenCenter();
    add(bg);

    var bf:FunkinSprite = FunkinSprite.createSparrow(0, 30, 'pauseAlt/bfLol');
    bf.animation.addByPrefix('lol', "funnyThing", 13);
    bf.animation.play('lol');
    bf.screenCenter(X);
    add(bf);

    replayButton = FunkinSprite.createSparrow(FlxG.width * 0.25, FlxG.height * 0.7, 'pauseAlt/pauseUI');
    replayButton.animation.addByPrefix('selected', 'bluereplay', 0, false);
    replayButton.animation.appendByPrefix('selected', 'yellowreplay');
    replayButton.animation.play('selected');
    add(replayButton);

    cancelButton = FunkinSprite.createSparrow(FlxG.width * 0.58, replayButton.y, 'pauseAlt/pauseUI');
    cancelButton.animation.addByPrefix('selected', 'bluecancel', 0, false);
    cancelButton.animation.appendByPrefix('selected', 'cancelyellow');
    cancelButton.animation.play('selected');
    add(cancelButton);

    changeThing();

    super.create();
  }

  #if mobile
  function checkSelectionPress():Bool
  {
    var buttonAcceptCheck:Bool = replaySelect ? TouchUtil.pressAction(replayButton) : TouchUtil.pressAction(cancelButton);
    return buttonAcceptCheck && !SwipeUtil.swipeAny;
  }
  #end

  override function update(elapsed:Float):Void
  {
    if (controls.UI_LEFT_P || controls.UI_RIGHT_P #if mobile || SwipeUtil.justSwipedLeft || SwipeUtil.justSwipedRight #end) changeThing();

    if (controls.ACCEPT_P #if mobile || checkSelectionPress() #end)
    {
      if (replaySelect)
      {
        // 这两行是**清除**别的路径漏下来的标记（`PlayState` 里以前有几处 `= true` 写在
        // 子状态切换前，那些标记不会被 `MusicBeatSubState` 消费）。保留着无害。
        FlxTransitionableState.skipNextTransIn = false;
        FlxTransitionableState.skipNextTransOut = false;
        if (funkin.ui.FullScreenScaleMode.instance != null) funkin.ui.FullScreenScaleMode.instance.onMeasurePostAwait();
        // 帘幕盖满之后才建新 `PlayState`：它的 `create()` 是整条链上最重的一下。
        FlatWipe.coverState(EXIT_COVER_DURATION, () -> FlxG.switchState(() -> new PlayState(previousParams)));
      }
      else
      {
        FlatWipe.coverState(EXIT_COVER_DURATION, () ->
        {
          // `MainMenuState` 是 `MusicBeatState`（→ `FlxTransitionableState`），它的
          // `transIn` 黑场会在帘幕**底下**一起淡入：帘子 0.22 秒扫走，黑场还没走完，
          // 看到的就是「帘子后面还是黑的」。这里必须跳过。
          FlxTransitionableState.skipNextTransIn = true;
          FlxG.switchState(() -> new MainMenuState());
        });
      }
    }

    super.update(elapsed);
  }

  function changeThing():Void
  {
    replaySelect = !replaySelect;

    if (replaySelect)
    {
      cancelButton.animation.curAnim.curFrame = 0;
      replayButton.animation.curAnim.curFrame = 1;
    }
    else
    {
      cancelButton.animation.curAnim.curFrame = 1;
      replayButton.animation.curAnim.curFrame = 0;
    }
  }
}
