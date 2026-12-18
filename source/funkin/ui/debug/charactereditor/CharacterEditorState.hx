package funkin.ui.debug.charactereditor;

#if FEATURE_STAGE_EDITOR
import flixel.FlxSprite;
import flixel.addons.display.FlxGridOverlay;
import flixel.util.FlxColor;
import funkin.data.character.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.character.PsychCharacterIO;
import funkin.data.character.PsychCharacterIO.PsychCharacterEntry;
import funkin.input.Cursor;
import funkin.modding.PsychModHandler;
import funkin.play.character.BaseCharacter;
import funkin.ui.debug.stageeditor.StageEditorState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.util.FileUtil;
import funkin.util.WindowUtil;
import funkin.util.logging.CrashHandler;
import haxe.ui.backend.flixel.UIState;
import haxe.ui.components.Button;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.NumberStepper;
import haxe.ui.components.Slider;
import haxe.ui.components.TextField;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.containers.dialogs.Dialogs;
import haxe.ui.containers.dialogs.MessageBox.MessageBoxType;
import haxe.ui.containers.menus.MenuItem;
import haxe.ui.core.Component;
import haxe.ui.events.UIEvent;
import haxe.ui.focus.FocusManager;
import haxe.ui.notifications.NotificationManager;
import haxe.ui.notifications.NotificationType;

using StringTools;

/**
 * Psych 角色编辑器。
 *
 * 编辑 `mods/<mod>/characters/<name>.json` 的原始数据：位置、缩放、血条颜色、
 * 动画列表等全部按 Psych 的字段名写回，引擎不认识的字段原样保留。
 * 预览走 `PsychModHandler.buildPsychCharacterData()` + 正常的 `SparrowCharacter`，
 * 所以看到的就是游戏里会加载的那张图与那组动画。
 */
@:build(haxe.ui.ComponentBuilder.build("assets/exclude/data/ui/character-editor/main-view.xml"))
class CharacterEditorState extends UIState
{
  // ---------------------------------------------------------------- HaxeUI 字段（由 XML 注入）
  var menubar:haxe.ui.containers.menus.MenuBar;
  var menuFile:haxe.ui.containers.menus.Menu;
  var menuView:haxe.ui.containers.menus.Menu;
  var menuHelp:haxe.ui.containers.menus.Menu;
  var itemReload:MenuItem;
  var itemSave:MenuItem;
  var itemSaveAs:MenuItem;
  var itemExit:MenuItem;
  var itemResetZoom:MenuItem;
  var itemResetCamera:MenuItem;
  var itemHelp:MenuItem;

  var modDrop:DropDown;
  var charDrop:DropDown;
  var reloadButton:Button;
  var openFolderButton:Button;
  var newNameText:TextField;
  var newButton:Button;
  var statusLabel:Label;

  var imageText:TextField;
  var healthIconText:TextField;
  var vocalsText:TextField;
  var posXStepper:NumberStepper;
  var posYStepper:NumberStepper;
  var camXStepper:NumberStepper;
  var camYStepper:NumberStepper;
  var scaleStepper:NumberStepper;
  var iconScaleStepper:NumberStepper;
  var singStepper:NumberStepper;
  var danceStepper:NumberStepper;
  var healthRStepper:NumberStepper;
  var healthGStepper:NumberStepper;
  var healthBStepper:NumberStepper;
  var flipXCheck:CheckBox;
  var noAaCheck:CheckBox;
  var refreshButton:Button;
  var addAnimButton:Button;
  var removeAnimButton:Button;
  var animRows:VBox;
  var animDrop:DropDown;
  var playAnimButton:Button;
  var zoomSlider:Slider;

  // ---------------------------------------------------------------- 编辑器状态
  /** 当前打开的角色文件。 */
  var entry:Null<PsychCharacterEntry> = null;

  /** 磁盘上的原始 JSON（只修改用户编辑过的键）。 */
  var raw:Null<Dynamic> = null;

  /** 预览用的角色实例。 */
  var preview:Null<BaseCharacter> = null;

  /** 动画行对应的原始对象，用于删除选中项。 */
  var animSources:Array<Dynamic> = [];

  /** 当前选中的动画行（删除按钮用）。 */
  var selectedAnimIndex:Int = 0;

  /** 预览缩放倍率。 */
  var previewZoom:Float = 1.0;

  /** 是否有未保存的修改。 */
  var dirty:Bool = false;

  /** 字段刷新时抑制 onChange 回调，避免自己触发自己。 */
  var refreshing:Bool = false;

  /** 背景网格。 */
  var bg:FlxSprite;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    WindowUtil.setWindowTitle("周五夜放克' 角色编辑器");
    Cursor.show();

    FlxG.camera.zoom = 1;
    FlxG.camera.scroll.set();

    // 预览背景：深色棋盘格，方便看透明边缘。
    // 必须在 `super.create()`（它会把 HaxeUI 根节点加进 state）之前添加，
    // 否则背景会盖住整个编辑器面板。
    bg = FlxGridOverlay.create(40, 40, Std.int(FlxG.width / 40) + 1, Std.int(FlxG.height / 40) + 1, true, 0xFF3A3A3A, 0xFF2A2A2A);
    bg.scrollFactor.set();
    add(bg);

    super.create();

    root.scrollFactor.set();
    root.width = FlxG.width;
    root.height = FlxG.height;

    bindUI();
    refreshMods();

    var mods:Array<String> = PsychCharacterIO.listMods();
    if (mods.length > 0)
    {
      // 优先选中有角色的模组，没有角色时仍然允许新建。
      for (mod in mods)
      {
        if (PsychCharacterIO.listCharacters(mod).length > 0)
        {
          modDrop.selectedIndex = mods.indexOf(mod);
          break;
        }
      }
      refreshCharacters();
    }

    setStatus('选择一个角色开始编辑，或输入文件名新建。');

    FlxG.stage.window.onDropFile.add(onDropFile);
  }

  /**
   * 绑定所有控件。用代码绑定而不是在 XML 里写，方便统一处理「刷新时不触发 onChange」。
   */
  function bindUI():Void
  {
    menubar.height = 35;

    modDrop.onChange = function(_) refreshCharacters();
    charDrop.onChange = function(_) loadSelectedCharacter();

    reloadButton.onClick = function(_) loadSelectedCharacter();
    openFolderButton.onClick = function(_) openCharacterFolder();
    newButton.onClick = function(_) createCharacter();

    itemReload.onClick = function(_) loadSelectedCharacter();
    itemSave.onClick = function(_) saveCharacter();
    itemSaveAs.onClick = function(_) saveCharacterAs();
    itemExit.onClick = function(_) exitEditor();
    itemResetZoom.onClick = function(_) resetZoom();
    itemResetCamera.onClick = function(_) resetCamera();
    itemHelp.onClick = function(_) showHelp();

    imageText.onChange = function(_) setField('image', imageText.text);
    healthIconText.onChange = function(_) setField('healthicon', healthIconText.text);
    vocalsText.onChange = function(_) setField('vocals_file', vocalsText.text);

    posXStepper.onChange = function(_) setPair('position', posXStepper.pos, posYStepper.pos, true);
    posYStepper.onChange = function(_) setPair('position', posXStepper.pos, posYStepper.pos, true);
    camXStepper.onChange = function(_) setPair('camera_position', camXStepper.pos, camYStepper.pos, false);
    camYStepper.onChange = function(_) setPair('camera_position', camXStepper.pos, camYStepper.pos, false);

    scaleStepper.onChange = function(_) setNumber('scale', scaleStepper.pos, true);
    iconScaleStepper.onChange = function(_) setNumber('healthicon_scale', iconScaleStepper.pos, false);
    singStepper.onChange = function(_) setNumber('sing_duration', singStepper.pos, false);
    danceStepper.onChange = function(_) setNumber('dance_every', danceStepper.pos, true);

    healthRStepper.onChange = function(_) setHealthColor();
    healthGStepper.onChange = function(_) setHealthColor();
    healthBStepper.onChange = function(_) setHealthColor();

    flipXCheck.onChange = function(_) setBool('flip_x', flipXCheck.selected, true);
    noAaCheck.onChange = function(_) setBool('no_antialiasing', noAaCheck.selected, true);
    refreshButton.onClick = function(_) rebuildPreview();

    addAnimButton.onClick = function(_) addAnimation();
    removeAnimButton.onClick = function(_) removeSelectedAnimation();
    playAnimButton.onClick = function(_) playSelectedAnimation();
    animDrop.onChange = function(_) playSelectedAnimation();
    zoomSlider.onChange = function(_) applyPreviewScale();
  }

  // ---------------------------------------------------------------- 列表与加载

  function refreshMods():Void
  {
    refreshing = true;
    modDrop.dataSource.clear();

    var mods:Array<String> = PsychCharacterIO.listMods();
    for (mod in mods) modDrop.dataSource.add({text: mod});

    if (mods.length > 0 && modDrop.selectedIndex < 0) modDrop.selectedIndex = 0;
    refreshing = false;
  }

  function currentMod():Null<String>
  {
    var item = modDrop.selectedItem;
    return item == null ? null : item.text;
  }

  function refreshCharacters(loadSelection:Bool = true):Void
  {
    if (refreshing) return;

    refreshing = true;
    charDrop.dataSource.clear();

    var mod:String = currentMod() ?? '';
    var entries:Array<PsychCharacterEntry> = PsychCharacterIO.listCharacters(mod);
    entries.sort(function(a, b) return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : (a.name.toLowerCase() > b.name.toLowerCase() ? 1 : 0));

    for (e in entries) charDrop.dataSource.add({text: e.name});

    if (entries.length > 0 && charDrop.selectedIndex < 0) charDrop.selectedIndex = 0;
    refreshing = false;

    if (loadSelection && entries.length > 0) loadSelectedCharacter();
    else if (entries.length == 0)
    {
      entry = null;
      raw = null;
      destroyPreview();
      setStatus('这个模组还没有角色 JSON。输入文件名后点「新建并编辑」。');
    }
  }

  function findSelectedEntry():Null<PsychCharacterEntry>
  {
    var mod:String = currentMod() ?? '';
    var item = charDrop.selectedItem;
    if (item == null) return null;

    for (e in PsychCharacterIO.listCharacters(mod))
    {
      if (e.name == item.text) return e;
    }
    return null;
  }

  function loadSelectedCharacter():Void
  {
    if (refreshing) return;

    var selected:Null<PsychCharacterEntry> = findSelectedEntry();
    if (selected == null) return;

    var data:Dynamic = PsychCharacterIO.readRaw(selected);
    if (data == null)
    {
      setStatus('读不到 ${selected.name}.json。', true);
      return;
    }

    entry = selected;
    raw = data;
    dirty = false;
    refreshFields();
    rebuildPreview();
    setStatus('已打开 ${selected.modFolder}/${selected.name}.json');
  }

  function createCharacter():Void
  {
    var mod:String = currentMod();
    if (mod == null || mod.length == 0)
    {
      setStatus('先选择一个模组。', true);
      return;
    }

    var name:String = sanitizeName(newNameText.text);
    if (name.length == 0)
    {
      setStatus('请输入角色文件名。', true);
      return;
    }

    var path:Null<String> = PsychCharacterIO.pathFor(mod, name);
    if (path == null)
    {
      setStatus('找不到模组目录。', true);
      return;
    }

    if (FileUtil.fileExists(path))
    {
      Dialogs.messageBox('角色文件已存在：\n$path\n\n要覆盖它吗？', '新建角色', MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
      {
        if (btn == DialogButton.YES) startNewCharacter(mod, name);
      });
      return;
    }

    startNewCharacter(mod, name);
  }

  function startNewCharacter(mod:String, name:String):Void
  {
    entry = {modFolder: mod, name: name, key: '$mod/$name', path: PsychCharacterIO.pathFor(mod, name)};
    raw = PsychCharacterIO.makeDefault(name);
    dirty = true;

    refreshFields();
    rebuildPreview();
    setStatus('已新建 $mod/$name.json（尚未保存）');
  }

  function sanitizeName(value:Null<String>):String
  {
    if (value == null) return '';
    var name:String = StringTools.trim(value);
    name = name.split('/').join('_').split('\\').join('_');
    if (name.toLowerCase().endsWith('.json')) name = name.substr(0, name.length - 5);
    return name;
  }

  // ---------------------------------------------------------------- 字段读写

  function refreshFields():Void
  {
    if (raw == null)
    {
      clearFields();
      return;
    }

    refreshing = true;

    imageText.text = stringField('image', '');
    healthIconText.text = stringField('healthicon', entry?.name ?? '');
    vocalsText.text = stringField('vocals_file', '');

    var position:Array<Float> = floatArrayField('position');
    posXStepper.pos = position[0];
    posYStepper.pos = position[1];

    var camera:Array<Float> = floatArrayField('camera_position');
    camXStepper.pos = camera[0];
    camYStepper.pos = camera[1];

    scaleStepper.pos = floatField('scale', 1.0);
    iconScaleStepper.pos = floatField('healthicon_scale', 1.0);
    singStepper.pos = floatField('sing_duration', 4.0);
    danceStepper.pos = floatField('dance_every', 2.0);

    var colors:Array<Float> = intArrayField('healthbar_colors');
    healthRStepper.pos = colors.length > 0 ? colors[0] : 49;
    healthGStepper.pos = colors.length > 1 ? colors[1] : 176;
    healthBStepper.pos = colors.length > 2 ? colors[2] : 209;

    flipXCheck.selected = boolField('flip_x', false);
    noAaCheck.selected = boolField('no_antialiasing', false);

    refreshing = false;

    refreshAnimationRows();
  }

  function clearFields():Void
  {
    refreshing = true;
    imageText.text = '';
    healthIconText.text = '';
    vocalsText.text = '';
    posXStepper.pos = 0;
    posYStepper.pos = 0;
    camXStepper.pos = 0;
    camYStepper.pos = 0;
    scaleStepper.pos = 1;
    iconScaleStepper.pos = 1;
    singStepper.pos = 4;
    danceStepper.pos = 2;
    healthRStepper.pos = 49;
    healthGStepper.pos = 176;
    healthBStepper.pos = 209;
    flipXCheck.selected = false;
    noAaCheck.selected = false;
    animRows.removeAllComponents();
    animDrop.dataSource.clear();
    refreshing = false;
  }

  function setField(field:String, value:String):Void
  {
    if (refreshing || raw == null) return;
    Reflect.setField(raw, field, value);
    markDirty();
  }

  function setNumber(field:String, value:Float, preview: Bool):Void
  {
    if (refreshing || raw == null) return;
    Reflect.setField(raw, field, value);
    markDirty();
    if (preview) rebuildPreview();
  }

  function setBool(field:String, value:Bool, preview:Bool):Void
  {
    if (refreshing || raw == null) return;
    Reflect.setField(raw, field, value);
    markDirty();
    if (preview) rebuildPreview();
  }

  function setPair(field:String, x:Float, y:Float, preview:Bool):Void
  {
    if (refreshing || raw == null) return;
    Reflect.setField(raw, field, [x, y]);
    markDirty();
    if (preview) rebuildPreview();
  }

  function setHealthColor():Void
  {
    if (refreshing || raw == null) return;
    Reflect.setField(raw, 'healthbar_colors', [Std.int(healthRStepper.pos), Std.int(healthGStepper.pos), Std.int(healthBStepper.pos)]);
    markDirty();
  }

  function stringField(field:String, fallback:String):String
  {
    var value:Dynamic = Reflect.field(raw, field);
    return value == null ? fallback : Std.string(value);
  }

  function floatField(field:String, fallback:Float):Float
  {
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return parsed == null ? fallback : parsed;
  }

  function boolField(field:String, fallback:Bool):Bool
  {
    var value:Dynamic = Reflect.field(raw, field);
    return value == null ? fallback : (value == true || Std.string(value) == '1' || Std.string(value).toLowerCase() == 'true');
  }

  function floatArrayField(field:String):Array<Float>
  {
    var value:Dynamic = Reflect.field(raw, field);
    if (!Std.isOfType(value, Array)) return [0.0, 0.0];

    var result:Array<Float> = [];
    for (entry in (cast value : Array<Dynamic>))
    {
      var parsed:Null<Float> = Std.parseFloat(Std.string(entry));
      result.push(parsed == null ? 0.0 : parsed);
    }
    while (result.length < 2) result.push(0.0);
    return result;
  }

  function intArrayField(field:String):Array<Float>
  {
    return floatArrayField(field);
  }

  // ---------------------------------------------------------------- 动画列表

  function refreshAnimationRows():Void
  {
    refreshing = true;
    animRows.removeAllComponents();
    animDrop.dataSource.clear();
    animSources = PsychCharacterIO.getAnimations(raw);
    selectedAnimIndex = 0;

    for (i in 0...animSources.length)
    {
      var anim:Dynamic = animSources[i];
      var rowIndex:Int = i;

      var row:HBox = new HBox();
      row.percentWidth = 100;
      row.styleString = 'spacing:4px;';

      var nameField:TextField = new TextField();
      nameField.text = fieldString(anim, 'anim', '');
      nameField.tooltip = '动画名（游戏里 playAnim 用的名字）';
      nameField.percentWidth = 24;
      nameField.onChange = function(_)
      {
        if (refreshing) return;
        Reflect.setField(anim, 'anim', nameField.text);
        markDirty();
        refreshAnimDropdown();
      };

      var prefixField:TextField = new TextField();
      prefixField.text = fieldString(anim, 'name', '');
      prefixField.tooltip = '贴图帧前缀（XML 里的名字）';
      prefixField.percentWidth = 32;
      prefixField.onChange = function(_)
      {
        if (refreshing) return;
        Reflect.setField(anim, 'name', prefixField.text);
        markDirty();
        rebuildPreview();
      };

      var fpsStepper:NumberStepper = new NumberStepper();
      fpsStepper.pos = fieldFloat(anim, 'fps', 24);
      fpsStepper.min = 0;
      fpsStepper.max = 240;
      fpsStepper.step = 1;
      fpsStepper.percentWidth = 16;
      fpsStepper.onChange = function(_)
      {
        if (refreshing) return;
        Reflect.setField(anim, 'fps', fpsStepper.pos);
        markDirty();
        rebuildPreview();
      };

      var loopCheck:CheckBox = new CheckBox();
      loopCheck.text = '循环';
      loopCheck.selected = fieldBool(anim, 'loop', false);
      loopCheck.percentWidth = 16;
      loopCheck.onChange = function(_)
      {
        if (refreshing) return;
        Reflect.setField(anim, 'loop', loopCheck.selected);
        markDirty();
        rebuildPreview();
      };

      var selectButton:Button = new Button();
      selectButton.text = '选';
      selectButton.percentWidth = 12;
      selectButton.onClick = function(_)
      {
        selectedAnimIndex = rowIndex;
        animDrop.selectedIndex = rowIndex;
        playSelectedAnimation();
      };

      row.addComponent(nameField);
      row.addComponent(prefixField);
      row.addComponent(fpsStepper);
      row.addComponent(loopCheck);
      row.addComponent(selectButton);
      animRows.addComponent(row);

      animDrop.dataSource.add({text: nameField.text.length > 0 ? nameField.text : '(未命名 $i)'});
    }

    if (animSources.length > 0) animDrop.selectedIndex = 0;
    refreshing = false;
  }

  function refreshAnimDropdown():Void
  {
    var selected:Int = animDrop.selectedIndex;
    refreshing = true;
    animDrop.dataSource.clear();
    for (anim in animSources)
    {
      animDrop.dataSource.add({text: fieldString(anim, 'anim', '')});
    }
    refreshing = false;
    if (selected >= 0 && selected < animSources.length) animDrop.selectedIndex = selected;
  }

  function addAnimation():Void
  {
    if (raw == null) return;

    var anims:Array<Dynamic> = PsychCharacterIO.getAnimations(raw);
    anims.push({anim: 'newAnim', name: 'newAnim', fps: 24, loop: false, indices: []});
    Reflect.setField(raw, 'animations', anims);
    markDirty();
    refreshAnimationRows();
    rebuildPreview();
  }

  function removeSelectedAnimation():Void
  {
    if (raw == null || animSources.length == 0) return;
    if (selectedAnimIndex < 0 || selectedAnimIndex >= animSources.length) return;

    var anims:Array<Dynamic> = PsychCharacterIO.getAnimations(raw);
    anims.splice(selectedAnimIndex, 1);
    Reflect.setField(raw, 'animations', anims);
    selectedAnimIndex = 0;
    markDirty();
    refreshAnimationRows();
    rebuildPreview();
  }

  function playSelectedAnimation():Void
  {
    if (preview == null) return;
    var item = animDrop.selectedItem;
    if (item == null) return;
    if (preview.animation.getNameList().contains(item.text)) preview.playAnimation(item.text, true);
  }

  function fieldString(obj:Dynamic, field:String, fallback:String):String
  {
    var value:Dynamic = Reflect.field(obj, field);
    return value == null ? fallback : Std.string(value);
  }

  function fieldFloat(obj:Dynamic, field:String, fallback:Float):Float
  {
    var value:Dynamic = Reflect.field(obj, field);
    if (value == null) return fallback;
    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return parsed == null ? fallback : parsed;
  }

  function fieldBool(obj:Dynamic, field:String, fallback:Bool):Bool
  {
    var value:Dynamic = Reflect.field(obj, field);
    return value == null ? fallback : (value == true || Std.string(value) == '1');
  }

  // ---------------------------------------------------------------- 预览

  function rebuildPreview():Void
  {
    if (raw == null || entry == null) return;

    destroyPreview();

    var data:Null<CharacterData> = PsychModHandler.buildPsychCharacterData(raw, entry.modFolder, entry.name);
    if (data == null)
    {
      setStatus('这个角色还没有可用的动画（至少需要一条 animations）。', true);
      return;
    }

    var id:String = PsychCharacterIO.characterId(entry);
    CharacterDataParser.registerCharacterData(id, data);

    var char:Null<BaseCharacter> = null;
    try
    {
      char = CharacterDataParser.fetchCharacter(id);
    }
    catch (e:Dynamic)
    {
      setStatus('预览失败：$e', true);
      return;
    }

    if (char == null)
    {
      setStatus('预览失败：贴图或动画加载不了。检查 image 与动画前缀。', true);
      return;
    }

    preview = char;
    add(char);
    // HaxeUI 根节点在成员列表第 2 个（背景、根节点）；把角色插到根节点之前，
    // 否则角色会画在左右面板上面。
    remove(char);
    insert(1, char);

    applyPreviewScale();

    if (char.animation.getNameList().length > 0)
    {
      var item = animDrop.selectedItem;
      var animName:String = item != null ? item.text : char.animation.getNameList()[0];
      if (char.animation.getNameList().contains(animName)) char.playAnimation(animName, true);
      else char.playAnimation(char.animation.getNameList()[0], true);
    }

    setStatus(dirty ? '未保存的修改（预览已更新）' : '预览已更新');
  }

  function applyPreviewScale():Void
  {
    if (preview == null) return;

    previewZoom = zoomSlider.pos <= 0 ? 1.0 : zoomSlider.pos;
    preview.setScale(preview.getBaseScale() * previewZoom);
    preview.setPosition(FlxG.width * 0.42 - preview.width / 2, FlxG.height * 0.52 - preview.height / 2);
  }

  function destroyPreview():Void
  {
    if (preview == null) return;
    remove(preview, true);
    preview.destroy();
    preview = null;
  }

  function resetZoom():Void
  {
    zoomSlider.pos = 1;
    applyPreviewScale();
  }

  function resetCamera():Void
  {
    FlxG.camera.scroll.set();
    FlxG.camera.zoom = 1;
  }

  // ---------------------------------------------------------------- 保存

  function markDirty():Void
  {
    dirty = true;
    setStatus('未保存的修改', false);
  }

  function saveCharacter():Void
  {
    if (entry == null || raw == null)
    {
      setStatus('没有可保存的角色。', true);
      return;
    }

    var problem:Null<String> = PsychCharacterIO.writeRaw(entry, raw);
    if (problem != null)
    {
      setStatus(problem, true);
      return;
    }

    dirty = false;
    setStatus('已保存 ${entry.modFolder}/${entry.name}.json');
    refreshCharacters(false);
    selectCharacterByName(entry.name);
  }

  function saveCharacterAs():Void
  {
    if (raw == null)
    {
      setStatus('没有可保存的角色。', true);
      return;
    }

    var mod:String = currentMod() ?? '';
    var name:String = sanitizeName(newNameText.text);
    if (name.length == 0) name = entry?.name ?? '';

    if (mod.length == 0 || name.length == 0)
    {
      setStatus('另存为需要选择模组并填写文件名。', true);
      return;
    }

    var target:PsychCharacterEntry = {
      modFolder: mod,
      name: name,
      key: '$mod/$name',
      path: PsychCharacterIO.pathFor(mod, name)
    };

    var problem:Null<String> = PsychCharacterIO.writeRaw(target, raw);
    if (problem != null)
    {
      setStatus(problem, true);
      return;
    }

    entry = target;
    dirty = false;
    refreshCharacters(false);
    selectCharacterByName(name);
    setStatus('已另存为 $mod/$name.json');
  }

  function selectCharacterByName(name:String):Void
  {
    for (i in 0...charDrop.dataSource.size)
    {
      var item = charDrop.dataSource.get(i);
      if (item != null && item.text == name)
      {
        charDrop.selectedIndex = i;
        return;
      }
    }
  }

  function openCharacterFolder():Void
  {
    if (entry?.path == null) return;
    FileUtil.openFolder(haxe.io.Path.directory(entry.path));
  }

  // ---------------------------------------------------------------- 杂项

  function setStatus(message:String, isError:Bool = false):Void
  {
    if (statusLabel == null) return;
    statusLabel.text = message;
    statusLabel.styleString = isError ? 'color: #FF8080;' : '';
  }

  function onDropFile(path:String, state:String, x:Float, y:Float):Void
  {
    if (path == null || !path.toLowerCase().endsWith('.json')) return;

    var data:Dynamic = PsychCharacterIO.readRaw({modFolder: '', name: '', key: '', path: path});
    if (data == null)
    {
      setStatus('拖入的文件不是合法的 JSON。', true);
      return;
    }

    var file = new haxe.io.Path(path);
    var found:Null<PsychCharacterEntry> = null;
    for (candidate in PsychCharacterIO.listCharacters())
    {
      if (candidate.path == path)
      {
        found = candidate;
        break;
      }
    }

    entry = found != null ? found : {modFolder: currentMod() ?? '', name: file.file, key: '', path: path};
    raw = data;
    dirty = true;
    refreshFields();
    rebuildPreview();
    setStatus('已从文件打开 ${file.file}.json（保存前请确认模组与文件名）');
  }

  function showHelp():Void
  {
    Dialogs.messageBox(
      '1. 左侧选择模组与角色，或输入名称新建。\n'
      + '2. 右侧修改位置、缩放、血条颜色与动画；改完会立刻重建预览。\n'
      + '3. 动画的「动画名」是 playAnim 用的名字，「贴图帧前缀」是 XML 里的帧名前缀。\n'
      + '4. Ctrl+S 写回 mods/<模组>/characters/<角色>.json，并保留 .bak 备份。',
      '角色编辑器使用说明', MessageBoxType.TYPE_INFO, true, null);
  }

  function exitEditor():Void
  {
    if (dirty)
    {
      Dialogs.messageBox('还有未保存的修改。\n\n确定要退出吗？', '退出角色编辑器', MessageBoxType.TYPE_YESNO, true, function(btn:DialogButton)
      {
        if (btn == DialogButton.YES) doExit();
      });
      return;
    }

    doExit();
  }

  function doExit():Void
  {
    Cursor.hide();
    destroyPreview();
    FlxG.stage.window.onDropFile.remove(onDropFile);
    FlatWipe.leaveTo(() -> new MainMenuState());
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (FlxG.keys.justPressed.ESCAPE && FocusManager.instance.focus == null) exitEditor();

    if (FlxG.keys.pressed.CONTROL)
    {
      if (FlxG.keys.justPressed.S && FocusManager.instance.focus == null)
      {
        if (FlxG.keys.pressed.SHIFT) saveCharacterAs();
        else saveCharacter();
      }
      if (FlxG.keys.justPressed.R && FocusManager.instance.focus == null) loadSelectedCharacter();
    }
  }

  override function destroy():Void
  {
    destroyPreview();
    FlxG.stage.window.onDropFile.remove(onDropFile);
    super.destroy();
  }
}
#end
