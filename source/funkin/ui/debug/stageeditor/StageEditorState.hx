package funkin.ui.debug.stageeditor;

#if FEATURE_STAGE_EDITOR
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import openfl.display.BitmapData;
import flixel.util.FlxTimer;
import flixel.FlxCamera;
import flixel.addons.display.shapes.FlxShapeCircle;
import flixel.graphics.FlxGraphic;
import flixel.FlxSprite;
import flixel.util.FlxColor;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.addons.display.FlxGridOverlay;
import funkin.play.character.BaseCharacter;
import funkin.play.character.BaseCharacter.CharacterType;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.save.Save;
import funkin.input.Cursor;
import haxe.ui.backend.flixel.UIState;
import haxe.ui.containers.menus.MenuItem;
import haxe.ui.containers.menus.Menu;
import haxe.ui.containers.menus.MenuBar;
import haxe.ui.containers.menus.MenuOptionBox;
import haxe.ui.containers.menus.MenuCheckBox;
import funkin.util.FileUtil;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.ui.debug.stageeditor.handlers.AssetDataHandler;
import funkin.ui.debug.stageeditor.handlers.AssetDataHandler.StageEditorObjectData;
import funkin.ui.debug.stageeditor.handlers.StageDataHandler;
import funkin.ui.debug.stageeditor.handlers.PsychStageIO;
import funkin.ui.debug.stageeditor.handlers.PsychStageIO.PsychStageEntry;
import funkin.ui.debug.stageeditor.handlers.UndoRedoHandler.UndoAction;
import funkin.ui.debug.stageeditor.toolboxes.*;
import funkin.ui.debug.stageeditor.components.*;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialogs;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.containers.dialogs.MessageBox.MessageBoxType;
import haxe.ui.components.Button;
import haxe.ui.containers.windows.WindowList;
import haxe.ui.containers.windows.WindowManager;
import flixel.FlxObject;
import haxe.ui.components.Label;
import funkin.ui.debug.GraphicCursorCross;
import haxe.ui.focus.FocusManager;
import haxe.ui.core.Screen;
import funkin.util.WindowUtil;
import funkin.audio.FunkinSound;
import haxe.ui.notifications.NotificationType;
import haxe.ui.notifications.NotificationManager;
import funkin.util.logging.CrashHandler;
import funkin.graphics.shaders.Grayscale;
import funkin.data.stage.StageRegistry;
import funkin.graphics.FunkinCamera;

/**
 * 舞台编辑器哇！！
 * 由 Kolo 制作，永不忘记
 */
@:build(haxe.ui.ComponentBuilder.build("assets/exclude/data/ui/stage-editor/main-view.xml"))
class StageEditorState extends UIState
{
  // 我不会全部文档化
  // 呃……常量
  public static final BACKUPS_PATH:String = "./backups/stages/";
  public static final LIGHT_MODE_COLORS:Array<FlxColor> = [0xFFE7E6E6, 0xFFF8F8F8];
  public static final DARK_MODE_COLORS:Array<FlxColor> = [0xFF181919, 0xFF202020];

  public static final DEFAULT_POSITIONS:Map<CharacterType,
    Array<Float>> = [CharacterType.BF => [989.5, 885], CharacterType.GF => [751.5, 787], CharacterType.DAD => [335, 885]];

  public static final DEFAULT_CAMERA_OFFSETS:Map<CharacterType,
    Array<Float>> = [CharacterType.BF => [-100, -100], CharacterType.GF => [0, 0], CharacterType.DAD => [150, -100]];

  public static final MAX_Z_INDEX:Int = 10000;
  public static final CHARACTER_COLORS:Array<FlxColor> = [FlxColor.RED, FlxColor.PURPLE, FlxColor.CYAN]; // 天哪我变成美国人了
  public static final TIME_BEFORE_ANIM_STOP:Float = 3.0;

  public static var instance:StageEditorState = null; // 未使用，哈哈

  // 其他东西:tm:
  var menubar:MenuBar;

  var menubarMenuFile:Menu;
  var menubarItemNewStage:MenuItem; // 新建
  var menubarItemOpenStage:MenuItem; // 打开
  var menubarItemOpenRecent:Menu; // 最近打开子菜单
  var menubarItemSaveStage:MenuItem; // 保存
  var menubarItemSaveStageAs:MenuItem; // 另存为
  var menubarItemClearAssets:MenuItem; // 清除资源
  var menubarItemExit:MenuItem; // 退出

  var menubarMenuPsych:Menu;
  var menubarItemOpenPsychStage:MenuItem;
  var menubarItemSavePsychStage:MenuItem;
  var menubarItemSavePsychStageAs:MenuItem;

  var menubarMenuEdit:Menu;
  var menubarItemUndo:MenuItem; // 撤销
  var menubarItemRedo:MenuItem; // 重做
  var menubarItemCopy:MenuItem; // 复制
  var menubarItemCut:MenuItem; // 剪切
  var menubarItemPaste:MenuItem; // 粘贴
  var menubarItemDelete:MenuItem; // 删除
  var menubarItemNewObj:MenuItem; // 新建
  var menubarItemFindObj:MenuItem; // 查找
  var menubarItemSelectNone:MenuItem; // 取消选择
  var menubarItemMoveStep:Menu; // 移动步进子菜单

  var menubarMenuView:Menu;
  var menubarItemThemeLight:MenuOptionBox; // 亮色模式选项
  var menubarItemThemeDark:MenuOptionBox; // 暗色模式选项
  var menubarItemViewChars:MenuCheckBox; // 显示角色复选框
  var menubarItemViewNameText:MenuCheckBox; // 显示名称文本复选框
  var menubarItemViewFloorLines:MenuCheckBox; // 显示地面线复选框
  var menubarItemViewPosMarkers:MenuCheckBox; // 显示位置标记复选框
  var menubarItemViewCamBounds:MenuCheckBox; // 显示相机边界复选框

  var menubarMenuWindow:Menu;
  var menubarItemWindowObjectGraphic:MenuCheckBox;
  var menubarItemWindowObjectAnims:MenuCheckBox;
  var menubarItemWindowObjectProps:MenuCheckBox;
  var menubarItemWindowCharacter:MenuCheckBox;
  var menubarItemWindowStage:MenuCheckBox;

  var menubarMenuHelp:Menu;
  var menubarItemUserGuide:MenuItem;
  var menubarItemGoToBackupsFolder:MenuItem;
  var menubarItemAbout:MenuItem;

  var menubarButtonText:Button; // 测试舞台按钮
  var windowList:WindowList;

  var bottomBarModeText:Label;
  var bottomBarSelectText:Label;
  var bottomBarMoveStepText:Label;
  var bottomBarAngleStepText:Label;

  var bg:FlxSprite;

  public var selectedSprite(default, set):StageEditorObject = null;

  function set_selectedSprite(value:StageEditorObject)
  {
    selectedSprite?.selectedShader.setAmount(0);
    this.selectedSprite = value;
    infoSelection = value?.name ?? "无";
    updateDialog(StageEditorDialogType.OBJECT_GRAPHIC);
    updateDialog(StageEditorDialogType.OBJECT_ANIMS);
    updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);

    if (selectedSprite != null)
    {
      // spriteMarker.setGraphicSize(Std.int(selectedSprite.width), Std.int(selectedSprite.height));
      // spriteMarker.updateHitbox();
    }

    selectedSprite?.selectedShader.setAmount(1);

    return selectedSprite;
  }

  public var selectedChar(default, set):BaseCharacter = null;

  function set_selectedChar(value:BaseCharacter)
  {
    this.selectedChar = value;
    infoSelection = Std.string(value?.characterType) ?? "无";
    updateDialog(StageEditorDialogType.CHARACTER);
    return selectedChar;
  }

  var isCursorOverHaxeUI(get, never):Bool;

  function get_isCursorOverHaxeUI():Bool
  {
    return Screen.instance.hasSolidComponentUnderPoint(Screen.instance.currentMouseX, Screen.instance.currentMouseY);
  }

  public var spriteMarker:FlxSprite;
  public var spriteArray:Array<StageEditorObject> = [];
  public var camMarker:FlxSprite;

  public var copiedSprite:StageEditorObjectData = null;

  public var stageZoom:Float = 1.0;
  public var stageName:String = "未命名";
  public var stageFolder:String = "shared";

  /** 当前打开的 Psych 舞台文件；非空时“保存舞台”会写回 Psych JSON。 */
  public var psychStageSource:Null<PsychStageEntry> = null;

  /** Psych 舞台的原始 JSON，保存时只改编辑器认识的字段。 */
  public var psychStageRaw:Null<Dynamic> = null;

  public var autoSaveTimer:FlxTimer = new FlxTimer();

  public var saved(default, set):Bool = true;
  public var currentFile(default, set):String = "";

  function set_saved(value:Bool):Bool
  {
    saved = value;

    updateWindowTitle();

    if (!autoSaveTimer.finished)
    {
      autoSaveTimer.cancel();
    }

    if (!saved)
    {
      autoSaveTimer.start(Constants.AUTOSAVE_TIMER_DELAY_SEC, function(tmr:FlxTimer)
      {
        saveBackup();
      });
    }

    return value;
  }

  function set_currentFile(value:String):String
  {
    currentFile = value;

    updateWindowTitle();

    if (currentFile != "") updateRecentFiles();

    reloadRecentFiles();

    return value;
  }

  public var undoArray:Array<UndoAction> = [];
  public var redoArray:Array<UndoAction> = [];

  public var nameTxt:FlxText;

  public var gf(get, never):BaseCharacter;
  public var bf(get, never):BaseCharacter;
  public var dad(get, never):BaseCharacter;

  function get_gf() return charGroups[CharacterType.GF].getFirst(StageDataHandler.checkForCharacter);

  function get_bf() return charGroups[CharacterType.BF].getFirst(StageDataHandler.checkForCharacter);

  function get_dad() return charGroups[CharacterType.DAD].getFirst(StageDataHandler.checkForCharacter);

  public var charGroups:Map<CharacterType, FlxTypedGroup<BaseCharacter>> = [];

  public var charCamOffsets:Map<CharacterType, Array<Float>> = DEFAULT_CAMERA_OFFSETS.copy();
  public var charPos:Map<CharacterType, Array<Float>> = DEFAULT_POSITIONS.copy();

  public var bitmaps:Map<String, BitmapData> = []; // 用于优化文件大小！！！

  var charDeselectShader:Grayscale = new Grayscale();
  var floorLines:Array<FlxSprite> = [];
  var posCircles:Array<FlxShapeCircle> = [];
  var camFields:FlxTypedGroup<FlxSprite>;
  var camHUD:FlxCamera;
  var camGame:FunkinCamera;

  public var camFollow:FlxObject;
  public var moveOffset:Array<Float> = [];
  public var moveStep:Int = 1;
  public var moveMode:String = "assets";
  public var infoSelection:String = "无";
  public var dialogs:Map<StageEditorDialogType, StageEditorDefaultToolbox> = [];

  var allowInput(get, never):Bool;

  function get_allowInput()
  {
    return FocusManager.instance.focus == null;
  }

  var testingMode:Bool = false;

  var showChars(default, set):Bool = true;

  function set_showChars(value:Bool):Bool
  {
    this.showChars = value;

    for (cooldude in getCharacters())
    {
      if (cooldude == null) continue;
      cooldude.visible = showChars;
    }

    return value;
  }

  /**
   * 初始化舞台编辑器时传入的参数。
   */
  var params:Null<StageEditorParams>;

  public function new(?params:StageEditorParams)
  {
    super();
    this.params = params;
  }

  override public function create():Void
  {
    WindowManager.instance.reset();
    instance = this;
    FlxG.sound.music?.stop();
    WindowUtil.setWindowTitle("周五夜放克\' 舞台编辑器");

    AssetDataHandler.init(this);

    camGame = new FunkinCamera();
    camHUD = new FlxCamera();
    camHUD.bgColor.alpha = 0;

    FlxG.cameras.reset(camGame);
    FlxG.cameras.add(camHUD, false);
    FlxG.cameras.setDefaultDrawTarget(camGame, true);

    persistentUpdate = false;

    bg = FlxGridOverlay.create(10, 10);
    bg.scrollFactor.set();
    add(bg);

    updateBGColors();

    super.create();
    root.scrollFactor.set();
    root.cameras = [camHUD];
    root.width = FlxG.width;
    root.height = FlxG.height;

    menubar.height = 35;
    WindowManager.instance.container = root;
    Screen.instance.addComponent(root);

    // 角色设置。Psych 舞台把选用的角色记在 `_editorMeta` 里，优先使用它。
    var psychRaw:Dynamic = null;
    var psychMod:String = '';
    if (params?.psychStageKey != null)
    {
      var psychEntry:Null<PsychStageEntry> = PsychStageIO.entryForKey(params.psychStageKey);
      if (psychEntry != null)
      {
        psychMod = psychEntry.modFolder;
        psychRaw = PsychStageIO.readRaw(psychEntry);
      }
    }

    var gfId:Null<String> = params?.targetGfChar;
    if (gfId == null) gfId = PsychStageIO.resolveCharacterId(psychMod, PsychStageIO.characterFromMeta(psychRaw, 'gf'));
    if (gfId == null) gfId = Save.instance.stageGirlfriendChar;

    var dadId:Null<String> = params?.targetDadChar;
    if (dadId == null) dadId = PsychStageIO.resolveCharacterId(psychMod, PsychStageIO.characterFromMeta(psychRaw, 'dad'));
    if (dadId == null) dadId = Save.instance.stageDadChar;

    var bfId:Null<String> = params?.targetBfChar;
    if (bfId == null) bfId = PsychStageIO.resolveCharacterId(psychMod, PsychStageIO.characterFromMeta(psychRaw, 'boyfriend'));
    if (bfId == null) bfId = Save.instance.stageBoyfriendChar;

    var gf = CharacterDataParser.fetchCharacter(gfId, true);
    if (gf != null) gf.characterType = CharacterType.GF;
    var dad = CharacterDataParser.fetchCharacter(dadId, true);
    if (dad != null) dad.characterType = CharacterType.DAD;
    var bf = CharacterDataParser.fetchCharacter(bfId, true);
    if (bf != null) bf.characterType = CharacterType.BF;

    if (bf != null) bf.flipX = !bf.getDataFlipX();
    if (gf != null) gf.flipX = gf.getDataFlipX();
    if (dad != null) dad.flipX = dad.getDataFlipX();

    gf?.updateHitbox();
    dad?.updateHitbox();
    bf?.updateHitbox();

    // 每组只允许一个角色。
    charGroups = [CharacterType.BF => new FlxTypedGroup<BaseCharacter>(1), CharacterType.GF => new FlxTypedGroup<BaseCharacter>(1), CharacterType.DAD => new FlxTypedGroup<BaseCharacter>(1)];

    if (gf != null)
    {
      gf.x = charPos[CharacterType.GF][0] - gf.characterOrigin.x + gf.globalOffsets[0];
      gf.y = charPos[CharacterType.GF][1] - gf.characterOrigin.y + gf.globalOffsets[1];
    }
    if (dad != null)
    {
      dad.x = charPos[CharacterType.DAD][0] - dad.characterOrigin.x + dad.globalOffsets[0];
      dad.y = charPos[CharacterType.DAD][1] - dad.characterOrigin.y + dad.globalOffsets[1];
    }
    if (bf != null)
    {
      bf.x = charPos[CharacterType.BF][0] - bf.characterOrigin.x + bf.globalOffsets[0];
      bf.y = charPos[CharacterType.BF][1] - bf.characterOrigin.y + bf.globalOffsets[1];
    }

    selectedChar = bf;

    charGroups[CharacterType.GF].add(gf);
    charGroups[CharacterType.DAD].add(dad);
    charGroups[CharacterType.BF].add(bf);

    add(charGroups[CharacterType.GF]);
    add(charGroups[CharacterType.DAD]);
    add(charGroups[CharacterType.BF]);

    // UI 精灵设置。
    camFields = new FlxTypedGroup<FlxSprite>();
    camFields.visible = false;
    camFields.zIndex = MAX_Z_INDEX + CHARACTER_COLORS.length + 1;

    for (i in 0...CHARACTER_COLORS.length)
    {
      var floorLine = new FlxSprite().makeGraphic(FlxG.width * 10, 15, CHARACTER_COLORS[i]);
      floorLine.screenCenter(X);

      var pointer = new FlxShapeCircle(0, 0, 30, cast {thickness: 2, color: CHARACTER_COLORS[i]}, CHARACTER_COLORS[i]);

      var field = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, CHARACTER_COLORS[i]);

      pointer.alpha = floorLine.alpha = field.alpha = 0.35;
      pointer.ID = floorLine.ID = field.ID = i;
      pointer.visible = floorLine.visible = false;
      pointer.zIndex = floorLine.zIndex = MAX_Z_INDEX + 1 + i;

      add(floorLine);
      add(pointer);

      floorLines.push(floorLine);
      posCircles.push(pointer);

      camFields.add(field);
    }

    camMarker = new FlxSprite().loadGraphic(FlxGraphic.fromClass(GraphicCursorCross));
    camMarker.setGraphicSize(80, 80);
    camMarker.updateHitbox();
    camMarker.zIndex = MAX_Z_INDEX + CHARACTER_COLORS.length + 2;
    camMarker.antialiasing = false;

    updateMarkerPos();

    add(camFields);
    add(camMarker);

    nameTxt = new FlxText(0, 0, 0, "", 24);
    nameTxt.setFormat(Paths.uiFont(), 24, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    nameTxt.cameras = [camHUD];
    add(nameTxt);

    camFollow = new FlxObject(0, 0, 2, 2);
    camFollow.screenCenter();
    add(camFollow);

    camGame.follow(camFollow);

    addUI();

    // 一些回调。
    findObjDialog = new FindObjDialog(this, selectedSprite == null ? "" : selectedSprite.name);

    FlxG.stage.window.onDropFile.add(function(path:String, state:String, x:Float, y:Float):Void
    {
      if (!allowInput || welcomeDialog != null) return;

      // 统一走 `readBitmapFromPath`（`fromBytes` 优先）：`BitmapData.fromFile` 在安卓上
      // 只会退化成纯 Haxe 的 PNG 解码器，拖进来的 JPEG 一律读不到。
      var data = FileUtil.readBitmapFromPath(path);

      if (data != null)
      {
        objNameDialog = new NewObjDialog(this, data);
        objNameDialog.bitmapName = new haxe.io.Path(path).file;
        objNameDialog.showDialog();

        objNameDialog.onDialogClosed = function(_)
        {
          objNameDialog = null;
        }

        return;
      }
    });

    if (params?.targetStageId != null && StageRegistry.instance.hasEntry(params?.targetStageId))
    {
      var stageData = StageRegistry.instance.parseEntryDataWithMigration(params.targetStageId, StageRegistry.instance.fetchEntryVersion(params.targetStageId));

      if (stageData != null)
      {
        // 加载舞台数据。
        currentFile = "";
        this.loadFromDataRaw(stageData);
      }
      else
      {
        // 通知错误并创建新舞台。
        notifyChange("加载舞台时出现问题", "无法加载舞台文件。", true);
        onMenuItemClick("new stage");
      }
    }
    else if (params?.psychStageKey != null)
    {
      if (!PsychStageIO.loadIntoEditor(this, params.psychStageKey))
      {
        notifyChange("加载舞台时出现问题", "无法加载 Psych 舞台文件。", true);
        onMenuItemClick("new stage");
      }
    }
    else if (params?.fnfsTargetPath != null)
    {
      var bytes = FileUtil.readBytesFromPath(params.fnfsTargetPath);

      if (bytes != null)
      {
        // 打开舞台文件。
        currentFile = params.fnfsTargetPath;
        this.unpackShitFromZip(bytes);
      }
      else
      {
        // 通知错误并创建新舞台。
        notifyChange("加载舞台时出现问题", "无法加载舞台文件。", true);
        onMenuItemClick("new stage");
      }
    }
    else
    {
      onMenuItemClick("new stage");
      welcomeDialog.closable = false;

      #if sys
      if (Save.instance.stageEditorHasBackup.value)
      {
        FileUtil.createDirIfNotExists(BACKUPS_PATH);

        var files = sys.FileSystem.readDirectory(BACKUPS_PATH);
        var filestats:Array<sys.FileStat> = [];
        if (files.length > 0)
        {
          while (!files[files.length - 1].endsWith(FileUtil.FILE_EXTENSION_INFO_FNFS.extension)
            || !files[files.length - 1].startsWith("stage-editor-"))
          {
            if (files.length == 0) break;
            files.pop();
          }
        }

        var latestBackupPath:Null<String> = files[0];

        for (file in files)
        {
          filestats.push(sys.FileSystem.stat(haxe.io.Path.join([BACKUPS_PATH, file])));
        }

        var latestFileIndex:Int = 0;
        for (index in 0...filestats.length)
        {
          if (filestats[latestFileIndex].mtime.getTime() < filestats[index].mtime.getTime())
          {
            latestFileIndex = index;
            latestBackupPath = files[index];
          }
        }

        if (latestBackupPath != null) new BackupAvailableDialog(this, haxe.io.Path.join([BACKUPS_PATH, latestBackupPath])).showDialog(true);
      }
      #end
    }

    WindowUtil.windowExit.add(windowClose);
    CrashHandler.errorSignal.add(autosavePerCrash);
    CrashHandler.criticalErrorSignal.add(autosavePerCrash);

    Save.instance.stageEditorHasBackup.value = false;

    Cursor.show();
    FunkinSound.playMusic('chartEditorLoop', {
      startingVolume: 0.0
    });
    FlxG.sound.music.fadeIn(10, 0, 1);
  }

  var curTestChar:Int = 0;

  override public function beatHit()
  {
    if (testingMode)
    {
      if (conductorInUse.currentBeat % 2 == 0)
      {
        for (char in getCharacters())
          char?.dance(true);
      }

      for (asset in spriteArray)
      {
        if (asset.danceEvery > 0 && conductorInUse.currentBeat % asset.danceEvery == 0) asset.dance(true);
      }

      if (conductorInUse.currentBeat % 8 == 0 && !FlxG.keys.pressed.SHIFT) curTestChar++;
    }

    return super.beatHit();
  }

  override public function update(elapsed:Float):Void
  {
    // 如果通过 F4 快捷键退出，则保存舞台，因为这会带你回到主菜单。
    if (FlxG.keys.justPressed.F4)
    {
      @:privateAccess
      if (!autoSaveTimer.finished) autoSaveTimer.onLoopFinished();
      resetWindowTitle();

      WindowUtil.windowExit.remove(windowClose);
      CrashHandler.errorSignal.remove(autosavePerCrash);
      CrashHandler.criticalErrorSignal.remove(autosavePerCrash);

      Cursor.hide();
      FlxG.sound.music.stop();
      return;
    }

    updateBGSize();
    conductorInUse.update();

    super.update(elapsed);

    if (FlxG.mouse.justPressed || FlxG.mouse.justPressedRight) FunkinSound.playOnce(Paths.sound("chartingSounds/ClickDown"));
    if (FlxG.mouse.justReleased || FlxG.mouse.justReleasedRight) FunkinSound.playOnce(Paths.sound("chartingSounds/ClickUp"));

    // 测试模式
    menubarMenuFile.disabled = menubarMenuEdit.disabled = bottomBarModeText.disabled = menubarMenuWindow.disabled = testingMode;

    if (testingMode)
    {
      for (char in getCharacters())
      {
        if (char == null) continue;
        char.shader = null;
      }

      // spriteMarker.visible = camMarker.visible = false;
      findObjDialog.hideDialog(DialogButton.CANCEL);

      // 相机
      camGame.follow(camFollow, LOCKON, 0.04);
      FlxG.camera.zoom = stageZoom;

      if (FlxG.keys.justPressed.TAB && !FlxG.keys.pressed.SHIFT) curTestChar++;

      if (curTestChar >= getCharacters().length) curTestChar = 0;
      else if (curTestChar < 0) curTestChar = getCharacters().length - 1;

      var text = Std.string(getCharacters()[curTestChar]?.characterType);
      bottomBarSelectText.text = (text == 'null') ? '无' : text;

      var char = getCharacters()[curTestChar];
      if (char != null)
      {
        // 用**现算**的焦点（当前 x/y + 当前尺寸 + `camera_position`），不是 `cameraFocusPoint`
        // 那个「加载时快照」：编辑器里角色是被鼠标拖来拖去的，快照只在 `set_x`/`set_y` 时平移，
        // 换过 anim/缩放之后中心就偏 `(旧尺寸−新尺寸)/2`，镜头预览会飘在角色旁边。
        // 舞台偏移只由 `charCamOffsets` 提供（`StageDataHandler` 不再预加进快照）。
        var focus:FlxPoint = char.cameraFocusPointLive();
        camFollow.x = focus.x + charCamOffsets.get(char.characterType)[0];
        camFollow.y = focus.y + charCamOffsets.get(char.characterType)[1];
      }

      // 退出
      if (FlxG.keys.justPressed.ENTER) // 以免不小心卡住（我遇到过，糟糕的体验）
        onMenuItemClick("test stage");

      return;
    }

    // 一些杂项
    nameTxt.text = "";
    bottomBarModeText.text = (moveMode == "assets" ? "对象" : "角色");

    camGame.follow(camFollow);
    // 相机移动

    if ((FlxG.mouse.wheel > 0 || (FlxG.mouse.wheel < 0 && camGame.zoom > 0.11)) && !isCursorOverHaxeUI) // 包括浮点误差
    {
      camGame.zoom += FlxG.mouse.wheel / 10;
      updateBGSize();
    }

    // 快捷键和输入
    if (pressingControl() && FlxG.keys.justPressed.Q) onMenuItemClick("exit");

    if (allowInput && welcomeDialog == null && userGuideDialog == null)
    {
      if (pressingControl())
      {
        if (FlxG.keys.justPressed.Z) onMenuItemClick("undo");
        if (FlxG.keys.justPressed.Y) onMenuItemClick("redo");
        if (FlxG.keys.justPressed.C) onMenuItemClick("copy object");
        if (FlxG.keys.justPressed.V) onMenuItemClick("paste object");
        if (FlxG.keys.justPressed.X) onMenuItemClick("cut object");
        if (FlxG.keys.justPressed.S) FlxG.keys.pressed.SHIFT ? onMenuItemClick("save stage as") : onMenuItemClick("save stage");
        if (FlxG.keys.justPressed.F) onMenuItemClick("find object");
        if (FlxG.keys.justPressed.D) onMenuItemClick("select none");
        if (FlxG.keys.justPressed.O) onMenuItemClick("open stage");
        if (FlxG.keys.justPressed.N) onMenuItemClick("new stage");
      }

      if (FlxG.keys.justPressed.TAB) onMenuItemClick("switch mode");
      if (FlxG.keys.justPressed.DELETE) onMenuItemClick("delete object");
      if (FlxG.keys.justPressed.ENTER) onMenuItemClick("test stage");
      if (FlxG.keys.justPressed.F1) onMenuItemClick("user guide");

      if (FlxG.keys.justPressed.T)
      {
        camFollow.screenCenter();
        FlxG.camera.zoom = 1;
      }

      if (!pressingControl() && (FlxG.keys.pressed.W || FlxG.keys.pressed.S || FlxG.keys.pressed.A || FlxG.keys.pressed.D))
      {
        if (FlxG.keys.pressed.W) camFollow.velocity.y = -90 * (2 / FlxG.camera.zoom);
        else if (FlxG.keys.pressed.S) camFollow.velocity.y = 90 * (2 / FlxG.camera.zoom);
        else
          camFollow.velocity.y = 0;

        if (FlxG.keys.pressed.A) camFollow.velocity.x = -90 * (2 / FlxG.camera.zoom);
        else if (FlxG.keys.pressed.D) camFollow.velocity.x = 90 * (2 / FlxG.camera.zoom);
        else
          camFollow.velocity.x = 0;
      }
      else
      {
        camFollow.velocity.set();
      }
    }
    else
    {
      camFollow.velocity.set();
    }

    // 移动处理
    if (FlxG.mouse.justReleased && moveOffset.length > 0) moveOffset = [];

    if (moveMode == "assets")
    {
      if (selectedSprite != null
        && (!FlxG.mouse.overlaps(selectedSprite) || (FlxG.mouse.overlaps(selectedSprite) && pressingControl()))
        && FlxG.mouse.justPressed
        && !isCursorOverHaxeUI)
      {
        selectedSprite = null;
      }

      if (!isCursorOverHaxeUI)
      {
        if (menubarItemViewNameText.selected) nameTxt.visible = true;
        for (spr in spriteArray)
        {
          if (!pressingControl() && FlxG.mouse.overlaps(spr))
          {
            if (spr.visible && !FlxG.keys.pressed.SHIFT) nameTxt.text = spr.name;

            if (FlxG.mouse.justPressed && allowInput && spr.visible && !FlxG.keys.pressed.SHIFT)
            {
              selectedSprite = spr;
            }
          }
        }
        if (selectedSprite != null && FlxG.keys.pressed.SHIFT) nameTxt.text = selectedSprite.name + " (锁定)";
      }
      else if (nameTxt.visible) nameTxt.visible = false;

      if (FlxG.mouse.pressed && allowInput && selectedSprite != null && FlxG.mouse.overlaps(selectedSprite) && FlxG.mouse.justMoved && !isCursorOverHaxeUI)
      {
        saved = false;
        updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);

        if (moveOffset.length == 0)
        {
          this.createAndPushAction(OBJECT_MOVED);

          moveOffset = [FlxG.mouse.getWorldPosition().x - selectedSprite.x, FlxG.mouse.getWorldPosition().y - selectedSprite.y];
        }

        var posBros = new FlxPoint(FlxG.mouse.getWorldPosition().x - moveOffset[0], FlxG.mouse.getWorldPosition().y - moveOffset[1]);
        selectedSprite.x = (Math.floor(posBros.x) - Math.floor(posBros.x) % moveStep);
        selectedSprite.y = (Math.floor(posBros.y) - Math.floor(posBros.y) % moveStep);
      }

      if (selectedSprite != null && FlxG.keys.pressed.R)
      {
        if (FlxG.keys.justPressed.LEFT || FlxG.keys.justPressed.RIGHT)
        {
          saved = false;
          this.createAndPushAction(OBJECT_ROTATED);
        }

        if (FlxG.keys.justPressed.LEFT) selectedSprite.angle -= Save.instance.stageEditorAngleStep.value;
        if (FlxG.keys.justPressed.RIGHT) selectedSprite.angle += Save.instance.stageEditorAngleStep.value;
      }

      arrowMovement(selectedSprite);

      for (char in getCharacters())
      {
        if (char == null) continue;
        char.shader = null;
      }
    }
    else
    {
      if (selectedChar != null) selectedChar.shader = null;
      if (!isCursorOverHaxeUI)
      {
        if (menubarItemViewNameText.selected) nameTxt.visible = true;
        for (char in getCharacters())
        {
          if (char == null) continue;
          if (char != selectedChar) char.shader = charDeselectShader;

          if (char != null && checkCharOverlaps(char)) // flxg.mouse.overlaps 会导致游戏崩溃
          {
            if (char.visible && !FlxG.keys.pressed.SHIFT) nameTxt.text = Std.string(char.characterType);

            if (FlxG.mouse.justPressed && allowInput && char.visible && !FlxG.keys.pressed.SHIFT && !isCursorOverHaxeUI)
            {
              selectedChar = char;
            }
          }
        }
        if (selectedChar != null && FlxG.keys.pressed.SHIFT) nameTxt.text = Std.string(selectedChar.characterType) + " (锁定)";
      }
      else if (nameTxt.visible) nameTxt.visible = false;

      if (FlxG.mouse.pressed && allowInput && checkCharOverlaps(selectedChar) && FlxG.mouse.justMoved && !isCursorOverHaxeUI)
      {
        saved = false;
        updateDialog(StageEditorDialogType.CHARACTER);

        if (moveOffset.length == 0)
        {
          this.createAndPushAction(CHARACTER_MOVED);

          moveOffset = [FlxG.mouse.getWorldPosition().x - selectedChar.x, FlxG.mouse.getWorldPosition().y - selectedChar.y];
        }

        var posBros:FlxPoint = FlxPoint.get(FlxG.mouse.getWorldPosition().x - moveOffset[0], FlxG.mouse.getWorldPosition().y - moveOffset[1]);

        selectedChar.x = Math.floor(posBros.x) - Math.floor(posBros.x) % moveStep;
        selectedChar.y = Math.floor(posBros.y) - Math.floor(posBros.y) % moveStep;
      }

      arrowMovement(selectedChar);
      updateMarkerPos();
    }
    bottomBarSelectText.text = infoSelection;

    // UI 东西
    nameTxt.x = FlxG.mouse.getViewPosition(camHUD).x;
    nameTxt.y = FlxG.mouse.getViewPosition(camHUD).y - nameTxt.height;

    camMarker.visible = moveMode == "chars";

    for (item in sprDependant)
      item.disabled = (moveMode != "assets" || selectedSprite == null);

    menubarItemPaste.disabled = copiedSprite == null;
    menubarItemFindObj.disabled = !(moveMode == "assets");

    if (moveMode == "chars") findObjDialog.hideDialog(DialogButton.CANCEL);

    menubarItemUndo.disabled = undoArray.length == 0;
    menubarItemRedo.disabled = redoArray.length == 0;
  }

  /**
   * MacOS 的小助手，“WINDOWS” 是键码 15，在 Mac 上映射为 “COMMAND”，比 “CONTROL” 更常用。
   * 其他平台则返回 `FlxG.keys.pressed.CONTROL`。
   * @return Bool
   */
  function pressingControl():Bool
  {
    #if mac
    return FlxG.keys.pressed.WINDOWS;
    #else
    return FlxG.keys.pressed.CONTROL;
    #end
  }

  public function getCharacters()
  {
    return [gf, dad, bf];
  }

  function autosavePerCrash(message:String)
  {
    trace("游戏崩溃，原因：" + message);

    if (!saved)
    {
      trace("您最近未保存，将创建备份。");
      saveBackup(true);
    }
  }

  function windowClose(exitCode:Int)
  {
    trace("正在关闭游戏窗口。");

    if (!saved)
    {
      trace("您最近未保存，将创建备份。");
      saveBackup(true);
    }
  }

  public function updateRecentFiles()
  {
    var files = Save.instance.stageEditorPreviousFiles.value;
    files.remove(currentFile);
    files.unshift(currentFile);

    while (files.length > Constants.MAX_PREVIOUS_WORKING_FILES)
      files.pop();

    Save.instance.stageEditorPreviousFiles.value = files;
    Save.system.flush();
  }

  public function updateMarkerPos()
  {
    for (i in 0...getCharacters().length)
    {
      var char = getCharacters()[i];
      if (char == null) continue;
      var type = char.characterType;

      charPos.set(type, [char.feetPosition.x - char.globalOffsets[0], char.feetPosition.y - char.globalOffsets[1]]);

      floorLines[i].y = charPos.get(type)[1] - floorLines[i].height / 2;

      posCircles[i].y = charPos.get(type)[1] - posCircles[i].height / 2;
      posCircles[i].x = charPos.get(type)[0] - posCircles[i].width / 2;

      camFields.members[i].scale.set(1 / stageZoom, 1 / stageZoom);
      camFields.members[i].updateHitbox();

      // 同 `camFollow`：现算焦点，标记才会跟着角色一起动。
      var camFocus:FlxPoint = char.cameraFocusPointLive();
      camFields.members[i].x = camFocus.x + charCamOffsets.get(type)[0] - camFields.members[i].width / 2;
      camFields.members[i].y = camFocus.y + charCamOffsets.get(type)[1] - camFields.members[i].height / 2;

      if (char == selectedChar)
      {
        camMarker.x = camFields.members[i].getMidpoint().x - camMarker.width / 2;
        camMarker.y = camFields.members[i].getMidpoint().y - camMarker.height / 2;
      }
    }
  }

  // 因为角色的碰撞箱很烂，经常导致游戏直接崩溃
  // 这似乎来自某个 flxobject/polymod 错误，我不知道为什么
  function checkCharOverlaps(char:BaseCharacter)
  {
    if (char == null) return false;
    var mouseX = FlxG.mouse.x >= char.x && FlxG.mouse.x <= char.x + char.width;
    var mouseY = FlxG.mouse.y >= char.y && FlxG.mouse.y <= char.y + char.height;

    return mouseX && mouseY && !isCursorOverHaxeUI;
  }

  var moveUndoed:Bool = false;

  // 我希望有更好的方法来做这个，这看起来像碍眼的东西
  // yanderedev 附体
  function arrowMovement(obj:FlxSprite)
  {
    if (obj == null) return;
    if (FlxG.keys.pressed.R) return; // 旋转

    if (allowInput && welcomeDialog == null)
    {
      if ((FlxG.keys.justPressed.UP || FlxG.keys.justPressed.DOWN || FlxG.keys.justPressed.LEFT || FlxG.keys.justPressed.RIGHT)
        && !moveUndoed)
      {
        saved = false;
        moveUndoed = true;
        this.createAndPushAction(moveMode == "assets" ? OBJECT_MOVED : CHARACTER_MOVED);
      }

      if ((FlxG.keys.justReleased.UP || FlxG.keys.justReleased.DOWN || FlxG.keys.justReleased.LEFT || FlxG.keys.justReleased.RIGHT)
        && moveUndoed)
      {
        moveUndoed = false;
      }

      if (FlxG.keys.pressed.SHIFT)
      {
        if (FlxG.keys.pressed.UP) obj.y--;
        if (FlxG.keys.pressed.DOWN) obj.y++;
        if (FlxG.keys.pressed.LEFT) obj.x--;
        if (FlxG.keys.pressed.RIGHT) obj.x++;
      }
      else
      {
        if (FlxG.keys.justPressed.UP) obj.y -= moveStep;
        if (FlxG.keys.justPressed.DOWN) obj.y += moveStep;
        if (FlxG.keys.justPressed.LEFT) obj.x -= moveStep;
        if (FlxG.keys.justPressed.RIGHT) obj.x += moveStep;
      }
    }
  }

  public function updateArray()
  {
    sortAssets();
    spriteArray = [];

    for (thing in members)
    {
      if (Std.isOfType(thing, StageEditorObject)) spriteArray.push(cast thing); // 角色不扩展 StageEditorObject，所以我们就这样做
    }

    findObjDialog.updateIndicator();
  }

  public function sortAssets()
  {
    sort(funkin.util.SortUtil.byZIndex, flixel.util.FlxSort.ASCENDING);
  }

  public function updateDialog(type:StageEditorDialogType)
  {
    if (!dialogs.exists(type)) return;

    dialogs[type].refresh();
  }

  public function toggleDialog(type:StageEditorDialogType, show:Bool = true)
  {
    if (!dialogs.exists(type)) return;

    dialogs[type].toggle(show);
  }

  public function updateWindowTitle()
  {
    var defaultTitle = "周五夜放克\' 舞台编辑器";

    if (currentFile == "") defaultTitle += " - 新文件"
    else
      defaultTitle += " - " + currentFile;

    if (!saved) defaultTitle += "*";

    WindowUtil.setWindowTitle(defaultTitle);
  }

  function resetWindowTitle():Void
  {
    WindowUtil.setWindowTitle('周五夜放克\'');
  }

  function updateBGColors():Void
  {
    var colArray = Save.instance.stageEditorTheme.value == StageEditorTheme.Dark ? DARK_MODE_COLORS : LIGHT_MODE_COLORS;

    var index = members.indexOf(bg);
    bg.kill();
    remove(bg);
    bg.destroy();

    bg = FlxGridOverlay.create(10, 10, -1, -1, true, colArray[0], colArray[1]);
    bg.scrollFactor.set();
    members.insert(index, bg);
  }

  function updateBGSize():Void
  {
    bg.scale.set(1 / FlxG.camera.zoom, 1 / FlxG.camera.zoom);
    bg.updateHitbox();
    bg.screenCenter();
  }

  var sprDependant:Array<MenuItem> = [];

  function addUI():Void
  {
    menubarItemNewStage.onClick = function(_) onMenuItemClick("new stage");
    menubarItemOpenStage.onClick = function(_) onMenuItemClick("open stage");
    menubarItemSaveStage.onClick = function(_) onMenuItemClick("save stage");
    menubarItemSaveStageAs.onClick = function(_) onMenuItemClick("save stage as");
    menubarItemOpenPsychStage.onClick = function(_) onMenuItemClick("open psych stage");
    menubarItemSavePsychStage.onClick = function(_) onMenuItemClick("save psych stage");
    menubarItemSavePsychStageAs.onClick = function(_) onMenuItemClick("save psych stage as");
    menubarItemClearAssets.onClick = function(_) onMenuItemClick("clear assets");
    menubarItemExit.onClick = function(_) onMenuItemClick("exit");
    menubarItemUndo.onClick = function(_) onMenuItemClick("undo");
    menubarItemRedo.onClick = function(_) onMenuItemClick("redo");
    menubarItemCopy.onClick = function(_) onMenuItemClick("copy object");
    menubarItemCut.onClick = function(_) onMenuItemClick("cut object");
    menubarItemPaste.onClick = function(_) onMenuItemClick("paste object");
    menubarItemDelete.onClick = function(_) onMenuItemClick("delete object");
    menubarItemNewObj.onClick = function(_) onMenuItemClick("new object");
    menubarItemFindObj.onClick = function(_) onMenuItemClick("find object");
    menubarItemSelectNone.onClick = function(_) onMenuItemClick("select none");
    menubarButtonText.onClick = function(_) onMenuItemClick("test stage");
    menubarItemUserGuide.onClick = function(_) onMenuItemClick("user guide");
    menubarItemGoToBackupsFolder.onClick = function(_) onMenuItemClick("open folder");
    menubarItemAbout.onClick = function(_) onMenuItemClick("about");

    bottomBarModeText.onClick = function(_) onMenuItemClick("switch mode");
    bottomBarModeText.onRightClick = function(_) onMenuItemClick("switch mode");

    function switchFocus(rightClick:Bool = false) if (testingMode)
    {
      (rightClick) ? curTestChar-- : curTestChar++;
    }
    else
    {
      if (moveMode == "chars")
      {
        var chars = getCharacters();
        var index = chars.indexOf(selectedChar);
        (rightClick) ? index-- : index++;

        if (index >= chars.length) index = 0;
        else if (index < 0) index = chars.length - 1;

        selectedChar = chars[index];
      }
      else
      {
        if (selectedSprite == null || FlxG.keys.pressed.SHIFT) return;

        var index = spriteArray.indexOf(selectedSprite);
        (rightClick) ? index-- : index++;

        if (index >= spriteArray.length) index = 0;
        else if (index < 0) index = spriteArray.length - 1;

        selectedSprite = spriteArray[index];
      }
    }

    bottomBarSelectText.onClick = function(_) switchFocus();
    bottomBarSelectText.onRightClick = function(_) switchFocus(true);

    var stepOptions = ["1px", "2px", "3px", "5px", "10px", "25px", "50px", "100px"];
    bottomBarMoveStepText.text = stepOptions.contains(Save.instance.stageEditorMoveStep.value) ? Save.instance.stageEditorMoveStep.value : "1px";

    var changeStep = function(change:Int = 0)
    {
      var id = stepOptions.indexOf(bottomBarMoveStepText.text);
      id += change;

      if (id >= stepOptions.length) id = stepOptions.length - 1;
      else if (id < 0) id = 0;

      bottomBarMoveStepText.text = Save.instance.stageEditorMoveStep.value = stepOptions[id];
      var shit = Std.parseInt(StringTools.replace(bottomBarMoveStepText.text, "px", ""));
      moveStep = shit;

      updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);
      updateDialog(StageEditorDialogType.CHARACTER);
      updateDialog(StageEditorDialogType.STAGE);
    }

    bottomBarMoveStepText.onClick = function(_) changeStep(1);
    bottomBarMoveStepText.onRightClick = function(_) changeStep(-1);

    changeStep(); // 更新

    var angleOptions = [0.5, 1, 2, 5, 10, 15, 45, 75, 90, 180];
    bottomBarAngleStepText.text = (angleOptions.contains(Save.instance.stageEditorAngleStep.value) ? Save.instance.stageEditorAngleStep.value : 5) + "°";

    var changeAngle = function(change:Int = 0)
    {
      var id = angleOptions.indexOf(Save.instance.stageEditorAngleStep.value);
      id += change;

      if (id >= angleOptions.length) id = angleOptions.length - 1;
      else if (id < 0) id = 0;

      Save.instance.stageEditorAngleStep.value = angleOptions[id];
      bottomBarAngleStepText.text = (angleOptions.contains(Save.instance.stageEditorAngleStep.value) ? Save.instance.stageEditorAngleStep.value : 5) + "°";

      updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);
    }

    bottomBarAngleStepText.onClick = function(_) changeAngle(1);
    bottomBarAngleStepText.onRightClick = function(_) changeAngle(-1);

    changeAngle(); // 更新

    dialogs.set(StageEditorDialogType.OBJECT_GRAPHIC, new StageEditorObjectGraphicToolbox(this));
    dialogs.set(StageEditorDialogType.OBJECT_ANIMS, new StageEditorObjectAnimsToolbox(this));
    dialogs.set(StageEditorDialogType.OBJECT_PROPERTIES, new StageEditorObjectPropertiesToolbox(this));
    dialogs.set(StageEditorDialogType.CHARACTER, new StageEditorCharacterToolbox(this));
    dialogs.set(StageEditorDialogType.STAGE, new StageEditorStageToolbox(this));

    menubarItemWindowObjectGraphic.onChange = function(_) toggleDialog(StageEditorDialogType.OBJECT_GRAPHIC, menubarItemWindowObjectGraphic.selected);
    menubarItemWindowObjectAnims.onChange = function(_) toggleDialog(StageEditorDialogType.OBJECT_ANIMS, menubarItemWindowObjectAnims.selected);
    menubarItemWindowObjectProps.onChange = function(_) toggleDialog(StageEditorDialogType.OBJECT_PROPERTIES, menubarItemWindowObjectProps.selected);
    menubarItemWindowCharacter.onChange = function(_) toggleDialog(StageEditorDialogType.CHARACTER, menubarItemWindowCharacter.selected);
    menubarItemWindowStage.onChange = function(_) toggleDialog(StageEditorDialogType.STAGE, menubarItemWindowStage.selected);

    menubarItemThemeLight.onClick = function(_)
    {
      Save.instance.stageEditorTheme.value = StageEditorTheme.Light;
      updateBGColors();
    }

    menubarItemThemeDark.onClick = function(_)
    {
      Save.instance.stageEditorTheme.value = StageEditorTheme.Dark;
      updateBGColors();
    }

    menubarItemThemeDark.selected = Save.instance.stageEditorTheme.value == StageEditorTheme.Dark;
    menubarItemThemeLight.selected = Save.instance.stageEditorTheme.value == StageEditorTheme.Light;

    menubarItemViewChars.onChange = function(_) showChars = menubarItemViewChars.selected;
    menubarItemViewNameText.onChange = function(_) nameTxt.visible = menubarItemViewNameText.selected;
    menubarItemViewNameText.selected = true; // TODO: 当这个 haxeUI 错误修复时移除此行（它最初在代码中为 false）？
    menubarItemViewCamBounds.onChange = function(_) camFields.visible = menubarItemViewCamBounds.selected;

    menubarItemViewFloorLines.onChange = function(_)
    {
      for (awesome in floorLines)
        awesome.visible = menubarItemViewFloorLines.selected;
    }

    menubarItemViewPosMarkers.onChange = function(_)
    {
      for (coolbeans in posCircles)
        coolbeans.visible = menubarItemViewPosMarkers.selected;
    }

    sprDependant = [menubarItemCopy, menubarItemCut, menubarItemDelete, menubarItemSelectNone];
    reloadRecentFiles();
  }

  function reloadRecentFiles():Void
  {
    for (a in menubarItemOpenRecent.childComponents)
      menubarItemOpenRecent.removeComponent(a);

    for (file in Save.instance.stageEditorPreviousFiles.value)
    {
      var filePath = new haxe.io.Path(file);
      var item = new MenuItem();
      item.text = filePath.file + "." + filePath.ext;
      item.disabled = !FileUtil.fileExists(file);

      var load = function(file:String)
      {
        currentFile = file;

        this.unpackShitFromZip(FileUtil.readBytesFromPath(file));

        reloadRecentFiles();
      }

      item.onClick = function(_)
      {
        if (!saved)
        {
          Dialogs.messageBox("开启一个新的舞台会重置你在此舞台的所有进度。\n\n你确认要继续吗？", "开启舞台", MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
          {
            if (btn == DialogButton.YES)
            {
              saved = true;
              load(file);
            }
          });
        }
        else
        {
          load(file);
        }
      }

      menubarItemOpenRecent.addComponent(item);
    }
  }

  public var objNameDialog:NewObjDialog;
  public var findObjDialog:FindObjDialog;
  public var welcomeDialog:WelcomeDialog;
  public var userGuideDialog:UserGuideDialog;
  public var aboutDialog:AboutDialog;
  public var loadUrlDialog:LoadFromUrlDialog;
  public var exitConfirmDialog:Dialog;

  function openPsychStageDialog():Void
  {
    if (!saved)
    {
      Dialogs.messageBox("打开 Psych 舞台会重置当前进度。\n\n你确认要继续吗？", "打开 Psych 舞台", MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
      {
        if (btn == DialogButton.YES)
        {
          saved = true;
          openPsychStageDialog();
        }
      });
      return;
    }

    new PsychStageDialog("open", function(entry:PsychStageEntry)
    {
      FlatWipe.leaveTo(() -> new StageEditorState({psychStageKey: entry.key}));
    }).showDialog(true);
  }

  function savePsychStage():Void
  {
    if (psychStageSource == null)
    {
      savePsychStageAs();
      return;
    }

    var problem:Null<String> = PsychStageIO.saveFromEditor(this, psychStageSource, psychStageRaw);
    if (problem != null)
    {
      notifyChange("保存 Psych 舞台", problem, true);
      return;
    }

    saved = true;
    notifyChange("保存 Psych 舞台", "已写入 ${psychStageSource.modFolder}/${psychStageSource.name}.json");
  }

  function savePsychStageAs():Void
  {
    new PsychStageDialog("save", null, function(mod:String, name:String)
    {
      stageName = name;
      var problem:Null<String> = PsychStageIO.saveAs(this, mod, name);
      if (problem != null)
      {
        notifyChange("Psych 舞台另存为", problem, true);
        return;
      }

      saved = true;
      notifyChange("Psych 舞台另存为", "已写入 $mod/$name.json");
    }).showDialog(true);
  }

  public function onMenuItemClick(item:String):Void
  {
    switch (item.toLowerCase())
    {
      case "undo" | "redo":
        this.performLastAction(item.toLowerCase() == "redo");

      case "save stage as":
        if (psychStageSource != null)
        {
          savePsychStageAs();
          return;
        }

        var bytes = this.packShitToZip();

        if (bytes == null)
        {
          notifyChange("保存舞台", "保存舞台时出现问题。请稍后再试。", true);
          return;
        }

        FileUtil.saveFile(bytes, [FileUtil.FILE_FILTER_FNFS], function(path:String)
        {
          saved = true;
          currentFile = path;
        }, null, stageName + "." + FileUtil.FILE_EXTENSION_INFO_FNFS.extension);

      case "save stage":
        if (psychStageSource != null)
        {
          savePsychStage();
          return;
        }

        if (currentFile == "")
        {
          onMenuItemClick("save stage as"); // 啊，我喜欢编码快捷方式
          return;
        }

        var bytes = this.packShitToZip();

        if (bytes == null)
        {
          notifyChange("保存舞台", "保存舞台时出现问题。请稍后再试。", true);
          return;
        }

        FileUtil.writeBytesToPath(currentFile, bytes, Force); // 嗯哼

        saved = true;

        reloadRecentFiles();

      case "open psych stage":
        openPsychStageDialog();

      case "save psych stage":
        savePsychStage();

      case "save psych stage as":
        savePsychStageAs();

      case "open stage":
        if (!saved)
        {
          Dialogs.messageBox("开启一个新的舞台会重置你在此舞台的所有进度。\n\n你确认要继续吗？", "开启舞台", MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
          {
            if (btn == DialogButton.YES)
            {
              saved = true;
              onMenuItemClick("open stage"); // 哎呀
            }
          });

          return;
        }

        FileUtil.browseForBinaryFile("打开舞台数据", [FileUtil.FILE_EXTENSION_INFO_FNFS], function(_)
        {
          if (_?.fullPath == null) return;

          clearAssets();

          currentFile = _.fullPath;
          this.unpackShitFromZip(FileUtil.readBytesFromPath(currentFile));

          reloadRecentFiles();
        }, function()
        {
          // 此函数不执行任何操作，仅用于防止崩溃。
        });

      case "exit":
        if (!saved)
        {
          if (exitConfirmDialog == null)
          {
            exitConfirmDialog = Dialogs.messageBox("你即将离开编辑器而未保存。\n\n确定吗？", "离开编辑器", MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
            {
              exitConfirmDialog = null;
              if (btn == DialogButton.YES)
              {
                saveBackup();
                onMenuItemClick("exit");
              }
            });
          }

          return;
        }

        resetWindowTitle();

        WindowUtil.windowExit.remove(windowClose);
        CrashHandler.errorSignal.remove(autosavePerCrash);
        CrashHandler.criticalErrorSignal.remove(autosavePerCrash);

        Cursor.hide();
        FlatWipe.leaveTo(() -> new MainMenuState());
        FlxG.sound.music.stop();

      case "switch mode":
        if (testingMode) return;
        moveMode = (moveMode == "assets" ? "chars" : "assets");

        infoSelection = (moveMode == "chars") ? (Std.string(selectedChar?.characterType) ?? "无") : (moveMode == "assets") ? (selectedSprite?.name ?? "无") : "什么";

        selectedSprite?.selectedShader.setAmount((moveMode == "assets" ? 1 : 0));

      case "switch focus":
        if (testingMode)
        {
          curTestChar++;
        }
        else
        {
          if (moveMode == "chars")
          {
            var chars = getCharacters();
            var index = chars.indexOf(selectedChar);
            index++;

            if (index >= chars.length) index = 0;
            selectedChar = chars[index];
          }
          else
          {
            if (selectedSprite == null) return;

            var index = spriteArray.indexOf(selectedSprite);
            index++;

            if (index >= spriteArray.length) index = 0;

            selectedSprite = spriteArray[index];
          }
        }

      case "new object":
        findObjDialog.hideDialog(DialogButton.CANCEL);

        trace("我们要创建新对象了宝贝");

        objNameDialog = new NewObjDialog(this);
        objNameDialog.showDialog();

        objNameDialog.onDialogClosed = function(_)
        {
          objNameDialog = null;
        }

      case "find object":
        findObjDialog.hideDialog(DialogButton.CANCEL);
        findObjDialog = new FindObjDialog(this, selectedSprite == null ? "" : selectedSprite.name);
        findObjDialog.showDialog(false);

      case "select none":
        if (menubarItemSelectNone.disabled == false)
        {
          selectedSprite = null;
        }

      case "about":
        aboutDialog = new AboutDialog();
        aboutDialog.showDialog();

      case "user guide":
        userGuideDialog = new UserGuideDialog();
        userGuideDialog.showDialog();

        userGuideDialog.onDialogClosed = function(_)
        {
          userGuideDialog = null;
        }

      case "open folder":
        #if sys
        var absoluteBackupsPath:String = haxe.io.Path.join([Sys.getCwd(), BACKUPS_PATH]);
        FileUtil.openFolder(absoluteBackupsPath);
        #end

      case "test stage":
        if (!allowInput) return;

        camFollow.velocity.set();

        for (a in spriteArray)
        {
          a.active = true;
          a.isDebugged = testingMode;
        }

        if (!testingMode)
        {
          menubarItemWindowObjectGraphic.selected = menubarItemWindowObjectAnims.selected = menubarItemWindowObjectProps.selected = menubarItemWindowCharacter.selected = menubarItemWindowStage.selected = false;
        }
        nameTxt.exists = testingMode;
        menubarButtonText.selected = !testingMode;

        selectedSprite?.selectedShader.setAmount((testingMode ? (moveMode == "assets" ? 1 : 0) : 0));
        testingMode = !testingMode;

      case "clear assets":
        Dialogs.messageBox("这将销毁此舞台中的所有对象。\n\n你确定吗？此操作无法撤销。", "清除资源", MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
        {
          if (btn == DialogButton.YES)
          {
            clearAssets();
            saved = false;

            updateDialog(StageEditorDialogType.OBJECT_GRAPHIC);
            updateDialog(StageEditorDialogType.OBJECT_ANIMS);
            updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);
          }
        });

      case "center on screen":
        if (selectedSprite != null && moveMode == "assets")
        {
          selectedSprite.screenCenter();
          updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);
          saved = false;
        }

        if (selectedChar != null && moveMode == "chars")
        {
          selectedChar.screenCenter();
          updateDialog(StageEditorDialogType.CHARACTER);
          saved = false;
        }

      case "delete object":
        if (selectedSprite == null) return;

        this.createAndPushAction(OBJECT_DELETED);

        spriteArray.remove(selectedSprite);

        selectedSprite.kill();
        remove(selectedSprite, true);
        selectedSprite.destroy();
        selectedSprite = null;
        updateArray();

      case "copy object":
        if (selectedSprite == null) return;

        copiedSprite = selectedSprite.toData(true);

      case "paste object":
        if (copiedSprite == null) return;

        saved = false;
        var spr = new StageEditorObject().fromData(copiedSprite);

        var objNames = [for (a in spriteArray) a.name];

        if (objNames.contains(spr.name))
        {
          var i = 1;
          while (objNames.contains(spr.name + " (" + i + ")"))
            i++;

          spr.name += " (" + i + ")";
        }

        add(spr);
        selectedSprite = spr;
        updateArray();

      case "cut object": // 哈哈
        onMenuItemClick("copy object");
        onMenuItemClick("delete object"); // 已经更改了 saved 变量

      case "new stage":
        if (menubarItemWindowObjectGraphic.selected) menubarItemWindowObjectGraphic.selected = false;
        if (menubarItemWindowObjectAnims.selected) menubarItemWindowObjectAnims.selected = false;
        if (menubarItemWindowObjectProps.selected) menubarItemWindowObjectProps.selected = false;
        if (menubarItemWindowCharacter.selected) menubarItemWindowCharacter.selected = false;
        if (menubarItemWindowStage.selected) menubarItemWindowStage.selected = false;

        welcomeDialog = new WelcomeDialog(this);
        welcomeDialog.showDialog();
        welcomeDialog.closable = true;
        welcomeDialog.onDialogClosed = function(_)
        {
          updateWindowTitle();
          welcomeDialog = null;

          updateDialog(StageEditorDialogType.OBJECT_GRAPHIC);
          updateDialog(StageEditorDialogType.OBJECT_ANIMS);
          updateDialog(StageEditorDialogType.OBJECT_PROPERTIES);
          updateDialog(StageEditorDialogType.CHARACTER);
          updateDialog(StageEditorDialogType.STAGE);
        }
    }
  }

  function saveBackup(isClose:Bool = false)
  {
    FileUtil.createDirIfNotExists(BACKUPS_PATH);

    var data = this.packShitToZip();
    var path = haxe.io.Path.join([BACKUPS_PATH, 'stage-editor-${stageName}-${funkin.util.DateUtil.generateTimestamp()}.${FileUtil.FILE_EXTENSION_INFO_FNFS.extension}']);

    FileUtil.writeBytesToPath(path, data);

    if (!isClose)
    {
      saved = true;

      notifyChange("自动保存", "已为此舞台创建备份。");
    }

    Save.instance.stageEditorHasBackup.value = true;
    Save.system.flush();
  }

  public function clearAssets()
  {
    selectedSprite = null;

    while (spriteArray.length > 0)
    {
      var spr = spriteArray.pop();
      spr.kill();
      remove(spr, true);
      spr.destroy();
      spr = null;
    }

    undoArray = [];
    redoArray = [];
    updateArray();
    removeUnusedBitmaps();
  }

  public function removeUnusedBitmaps()
  {
    var usedBitmaps:Array<String> = [];

    for (asset in spriteArray)
    {
      var data = asset.toData(false);
      if (data.assetPath.startsWith("#")) continue; // 简单图形

      usedBitmaps.push(data.assetPath);
    }

    for (name => bit in bitmaps)
    {
      if (usedBitmaps.contains(name)) continue;
      bitmaps.remove(name);
    }
  }

  public function addBitmap(newBitmap:BitmapData, ?name:String):String
  {
    // 首先检查现有位图，以免添加多余的
    for (name => bitmap in bitmaps)
    {
      if (bitmap == newBitmap) return name;
    }

    if (name != null && !bitmaps.exists(name))
    {
      bitmaps.set(name, newBitmap);
      return name;
    }

    var id:Int = 0;
    while (bitmaps.exists("image" + id))
      id++;

    bitmaps.set("image" + id, newBitmap);
    return "image" + id;
  }

  override function destroy():Void
  {
    super.destroy();

    // 重置某些可播放对象使用的音效。
    funkin.play.GameOverSubState.reset();
    funkin.play.PauseSubState.reset();
    funkin.play.Countdown.reset();
  }

  public function notifyChange(change:String, notif:String, isError:Bool = false)
  {
    NotificationManager.instance.addNotification({
      title: change,
      body: notif,
      type: isError ? NotificationType.Error : NotificationType.Info
    });
  }

  public function createURLDialog(onComplete:lime.utils.Bytes->Void = null, onFail:String->Void = null)
  {
    loadUrlDialog = new LoadFromUrlDialog(onComplete, onFail);
    loadUrlDialog.onDialogClosed = function(_)
    {
      loadUrlDialog = null;
    }

    loadUrlDialog.showDialog();
  }
}
#end

/**
 * 舞台编辑器的可用主题。
 */
enum abstract StageEditorTheme(String)
{
  /**
   * 舞台编辑器的默认主题。
   */
  var Light;

  /**
   * 引入舞台颜色的主题。
   */
  var Dark;
}

enum StageEditorDialogType
{
  /**
   * 舞台选项对话框。
   */
  STAGE;

  /**
   * 角色选项对话框。
   */
  CHARACTER;

  /**
   * 对象图形选项对话框。
   */
  OBJECT_GRAPHIC;

  /**
   * 对象动画选项对话框。
   */
  OBJECT_ANIMS;

  /**
   * 对象属性选项对话框。
   */
  OBJECT_PROPERTIES;
}

typedef StageEditorParams =
{
  /**
   * 如果非空，则立即加载此舞台，而不是欢迎屏幕。
   */
  var ?fnfsTargetPath:String;

  /**
   * 如果非空，则立即加载此舞台，而不是欢迎屏幕。
   */
  var ?targetStageId:String;

  /**
   * 如果非空，则立即加载此 Psych 舞台（`<mod>/<name>`）。
   */
  var ?psychStageKey:String;

  /**
   * 如果非空，则将此角色加载为 Boyfriend。
   */
  var ?targetBfChar:String;

  /**
   * 如果非空，则将此角色加载为 Girlfriend。
   */
  var ?targetGfChar:String;

  /**
   * 如果非空，则将此角色加载为 Dad。
   */
  var ?targetDadChar:String;
};
