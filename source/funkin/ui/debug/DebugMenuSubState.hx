package funkin.ui.debug;

import flixel.math.FlxPoint;
import flixel.FlxObject;
import flixel.FlxSprite;
import funkin.ui.MusicBeatSubState;
import funkin.ui.FullScreenScaleMode;
import funkin.audio.FunkinSound;
import funkin.ui.TextMenuList;
import funkin.ui.debug.charting.ChartEditorState;
import funkin.util.logging.CrashHandler;
import flixel.addons.transition.FlxTransitionableState;
import funkin.util.FileUtil;

class DebugMenuSubState extends MusicBeatSubState
{
  var items:TextMenuList;

  /**
   * Camera focus point
   */
  var camFocusPoint:FlxObject;

  override function create():Void
  {
    FlxTransitionableState.skipNextTransIn = true;
    super.create();

    bgColor = 0x00000000;

    // Create an object for the camera to track.
    camFocusPoint = new FlxObject(0, 0);
    add(camFocusPoint);

    // Follow the camera focus as we scroll.
    FlxG.camera.follow(camFocusPoint, null, 0.06);

    // Create the green background.
    var menuBG = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
    menuBG.color = 0xFF4CAF50;
    menuBG.setGraphicSize(Std.int(menuBG.width * 1.1 * FullScreenScaleMode.wideScale.x));
    menuBG.updateHitbox();
    menuBG.screenCenter();
    menuBG.scrollFactor.set(0, 0);
    add(menuBG);

    // Create the list for menu items.
    items = new TextMenuList();
    // Move the camera when the menu is scrolled.
    items.onChange.add(onMenuChange);
    add(items);

    FlxTransitionableState.skipNextTransIn = true;

    // Create each menu item.
    // Call onMenuChange when the first item is created to move the camera .
    #if FEATURE_CHART_EDITOR
    createItem("铺面编辑器", openChartEditor);
    #end
    #if FEATURE_ANIMATION_EDITOR
    createItem("动画编辑器", openAnimationEditor);
    #end
    #if FEATURE_STAGE_EDITOR
    createItem("舞台编辑器", openStageEditor);
    createItem("角色编辑器", openCharacterEditor);
    #end
    #if sys
    // Psych 模组的内容基本都是 Lua 脚本，改一行不用退出游戏去开记事本。
    createItem("Lua 脚本编辑器", openLuaEditor);
    #end
    #if FEATURE_RESULTS_DEBUG
    createItem("结果画面测试", openTestResultsScreen);
    #end
    #if sys
    createItem("打开日志文件夹", openLogFolder);
    #end
    // 所有条目都被 `#if` 编译掉了的话 `members[0]` 是 null —— 直接读 `.x` 会在建界面的
    // 第一步就崩（而且崩得毫无提示）。
    if (items.length > 0) onMenuChange(items.members[0]);
    FlxG.camera.focusOn(new FlxPoint(camFocusPoint.x, camFocusPoint.y + 500));

    #if FEATURE_HAXEUI
    // Remove the "user" stylesheet to prevent components using incorrect style data when entering an editor.
    haxe.ui.Toolkit.styleSheet.clear("user");
    #end
  }

  function onMenuChange(selected:TextMenuItem)
  {
    camFocusPoint.setPosition(selected.x + selected.width / 2, selected.y + selected.height / 2);
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (controls.BACK_P)
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      exitDebugMenu();
    }
  }

  function createItem(name:String, callback:Void->Void, fireInstantly = false):TextMenuItem
  {
    var item = items.createItem(0, 100 + items.length * 100, name, BOLD, callback);
    item.fireInstantly = fireInstantly;
    item.screenCenter(X);
    return item;
  }

  #if FEATURE_CHART_EDITOR
  function openChartEditor():Void
  {
    // 背后那个 State 若为当背景开了 `persistentDraw`，由 `FlatWipe.leaveTo()` 在帘子
    // 盖满后统一复位（提前清会让转场左半边露黑）。
    //
    // 原来手动设 `skipNextTransIn`，但调试菜单本身是个 SubState：这个静态标记会先被
    // 它自己之后的某个界面吃掉，编辑器那次切换反而不一定跳过黑场。交给 `leaveTo()`
    // 按目标的真实类型决定（`ChartEditorState` 是 `MusicBeatState` 系，会正常消费）。
    funkin.ui.transition.FlatWipe.leaveTo(() -> new ChartEditorState());
  }
  #end

  function openCharSelect():Void
  {
    FlxG.switchState(() -> new funkin.ui.charSelect.CharSelectSubState());
  }

  #if FEATURE_ANIMATION_EDITOR
  function openAnimationEditor():Void
  {
    FlxG.switchState(() -> new funkin.ui.debug.anim.DebugBoundingState());
    trace('Animation Editor');
  }
  #end

  function testStickers():Void
  {
    openSubState(new funkin.ui.transition.stickers.StickerSubState({
    }));
    trace('opened stickers');
  }

  #if FEATURE_STAGE_EDITOR
  function openStageEditor():Void
  {
    trace('Stage Editor');
    FlxG.switchState(() -> new funkin.ui.debug.stageeditor.StageEditorState());
  }

  function openCharacterEditor():Void
  {
    trace('Character Editor');
    funkin.ui.transition.FlatWipe.leaveTo(() -> new funkin.ui.debug.charactereditor.CharacterEditorState());
  }
  #end

  #if sys
  function openLuaEditor():Void
  {
    FlxTransitionableState.skipNextTransIn = true;
    FlxG.switchState(() -> new funkin.ui.debug.lua.PsychLuaEditorState());
  }
  #end

  #if FEATURE_RESULTS_DEBUG
  function openTestResultsScreen():Void
  {
    FlxG.switchState(() -> new funkin.ui.debug.results.ResultsDebugSubState());
  }
  #end

  #if sys
  function openLogFolder()
  {
    FileUtil.openFolder(CrashHandler.LOG_FOLDER);
  }
  #end

  function exitDebugMenu()
  {
    // TODO: Add a transition?
    this.close();
  }
}
