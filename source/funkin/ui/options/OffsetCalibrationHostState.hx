package funkin.ui.options;

import flixel.FlxG;
import funkin.ui.transition.FlatWipe;
import flixel.FlxSprite;
import funkin.audio.FunkinSound;
import funkin.graphics.shaders.HSVShader;
import funkin.input.Cursor;
import funkin.ui.MusicBeatState;

/**
 * 延迟校准（OffsetMenu）的宿主 State。
 *
 * OffsetMenu 是重交互的校准小游戏（PreciseInputManager/Strumline），保留 FlxG 实现；
 * 本 State 提供它与旧版 OptionsState 相同的运行环境：
 * 鼓点背景音 `drumsBG`（校准期间与音乐对齐）、同款 HSV 背景，以及 onExit 出口。
 * 退出时恢复主菜单音乐并返回 HaxeUI 版设置界面。
 */
class OffsetCalibrationHostState extends MusicBeatState
{
  public static var instance:Null<OffsetCalibrationHostState> = null;

  // 鼓点背景音（OffsetMenu 校准时会 pause/对齐时间/fadeIn/fadeOut 它）。
  public var drumsBG:FunkinSound;

  public function new()
  {
    super();
    instance = this;
  }

  override function create():Void
  {
    super.create();

    Cursor.show();

    // 鼓点背景音（与旧版 OptionsState 一致：主音量 0，随节拍淡入）。
    drumsBG = FunkinSound.load(Paths.music('offsetsLoop/drumsLoop'), 0, true, false, false, false);

    // 背景（旧版同款 menuBG + HSV 偏色）。
    var menuBG:FlxSprite = new FlxSprite().loadGraphic(Paths.image('menuBG'));
    menuBG.shader = new HSVShader(-0.6, 0.9, 3.6);
    menuBG.scale.set(1.1, 1.1);
    menuBG.updateHitbox();
    menuBG.screenCenter();
    menuBG.scrollFactor.set();
    menuBG.zIndex = -100;
    add(menuBG);

    #if mobile
    addHitbox();
    hitbox.visible = false;
    #end

    var page:OffsetMenu = new OffsetMenu();
    add(page);
    page.onExit.add(exitToOptions);
  }

  function exitToOptions():Void
  {
    if (drumsBG != null && drumsBG.volume > 0)
    {
      drumsBG.fadeOut(0.5, 0);
    }
    FlxG.sound.music.fadeOut(0.5, 0, function(tw)
    {
      FunkinSound.playMusic('freakyMenu', {
        startingVolume: 0,
        overrideExisting: true,
        restartTrack: true,
        persist: true
      });
      FlxG.sound.music.fadeIn(0.5, 1);
    });
    // 校准页是设置页的子页：进来有帘幕，回去也要有。
    OptionsState.prepareMobileEntry();
    FlatWipe.leaveTo(() -> new OptionsState());
  }
}
