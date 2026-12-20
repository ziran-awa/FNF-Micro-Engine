package funkin.system;

import flixel.FlxG;
import flixel.FlxState;

/**
 * 在 source 前端里承载 Codename 原版 ModSwitchMenu 的宿主状态。
 *
 * CNE 的模组界面是一个子状态，需要 CNE 后端资源已激活；这里只负责打开它，
 * 关闭后通过 CneRuntime 恢复 source 前端资源并返回调用方指定的状态。
 */
class CneModsHostState extends FlxState
{
  var requestedOpen:Bool = false;
  var submittedOpened:Bool = false;

  override function create():Void
  {
    super.create();
    FlxG.cameras.bgColor = 0xFF17191F;
    FlxG.mouse.visible = true;
    #if MOD_SUPPORT
    subStateOpened.addOnce(function(_) submittedOpened = true);
    openSubState(new codename.funkin.menus.ModSwitchMenu());
    requestedOpen = true;
    #else
    CneRuntime.finishModsMenu();
    #end
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (requestedOpen && submittedOpened && subState == null)
    {
      requestedOpen = false;
      CneRuntime.finishModsMenu();
    }
  }
}
