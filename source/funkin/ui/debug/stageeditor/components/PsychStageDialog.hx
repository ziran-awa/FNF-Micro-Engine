package funkin.ui.debug.stageeditor.components;

#if FEATURE_STAGE_EDITOR
import flixel.util.FlxTimer;
import funkin.ui.debug.stageeditor.handlers.PsychStageIO;
import funkin.ui.debug.stageeditor.handlers.PsychStageIO.PsychStageEntry;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.TextField;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;

using StringTools;

/**
 * Psych 舞台文件选择 / 另存为对话框。
 */
@:build(haxe.ui.macros.ComponentMacros.build("assets/exclude/data/ui/stage-editor/dialogs/psych-stage.xml"))
class PsychStageDialog extends Dialog
{
  var modDrop:DropDown;
  var stageDrop:DropDown;
  var nameText:TextField;
  var hintLabel:Label;

  /** `open` 或 `save`。 */
  var mode:String;

  var onOpen:Null<PsychStageEntry->Void>;
  var onSave:Null<(String, String) -> Void>;

  var stages:Array<PsychStageEntry> = [];

  public function new(mode:String, ?onOpen:PsychStageEntry->Void, ?onSave:(String, String) -> Void)
  {
    super();

    this.mode = mode;
    this.onOpen = onOpen;
    this.onSave = onSave;

    title = mode == 'open' ? '打开 Psych 舞台' : 'Psych 舞台另存为';
    buttons = DialogButton.CANCEL | (mode == 'open' ? DialogButton.OK : "保存");
    defaultButton = mode == 'open' ? "OK" : "保存";
    destroyOnClose = true;

    if (mode == 'open')
    {
      nameText.hidden = true;
      hintLabel.text = '从 mods/<模组>/stages/ 里选择一个 JSON。';
    }
    else
    {
      stageDrop.hidden = true;
      hintLabel.text = '会写到 mods/<模组>/stages/<文件名>.json，并在首次保存时留一份 .bak。';
    }

    modDrop.onChange = function(_) refreshStages();
    stageDrop.onChange = function(_)
    {
      var item = stageDrop.selectedItem;
      if (item != null) nameText.text = item.text;
    };

    populateMods();
  }

  function populateMods():Void
  {
    modDrop.dataSource.clear();
    var mods:Array<String> = PsychStageIO.listMods();
    for (mod in mods) modDrop.dataSource.add({text: mod});

    if (mods.length > 0)
    {
      modDrop.selectedIndex = 0;
      refreshStages();
    }
    else
    {
      hintLabel.text = '没有已启用的 Psych 模组。';
    }
  }

  function refreshStages():Void
  {
    var item = modDrop.selectedItem;
    var mod:String = item == null ? '' : item.text;

    stageDrop.dataSource.clear();
    stages = PsychStageIO.listStages(mod);

    for (stage in stages) stageDrop.dataSource.add({text: stage.name});
    if (stages.length > 0)
    {
      if (mode == 'open') stageDrop.selectedIndex = 0;
      nameText.text = stages[0].name;
    }
    else if (mode == 'open')
    {
      hintLabel.text = '这个模组没有 Psych 舞台 JSON。';
    }
  }

  override public function validateDialog(button:DialogButton, fn:Bool->Void):Void
  {
    if (button == DialogButton.CANCEL)
    {
      fn(true);
      return;
    }

    var modItem = modDrop.selectedItem;
    var mod:String = modItem == null ? '' : modItem.text;
    if (mod.length == 0)
    {
      hintLabel.text = '先选择一个模组。';
      fn(false);
      return;
    }

    if (mode == 'open')
    {
      var stageItem = stageDrop.selectedItem;
      if (stageItem == null)
      {
        hintLabel.text = '先选择一个舞台。';
        fn(false);
        return;
      }

      var selected:Null<PsychStageEntry> = null;
      for (stage in stages)
      {
        if (stage.name == stageItem.text)
        {
          selected = stage;
          break;
        }
      }

      if (selected == null)
      {
        hintLabel.text = '找不到这个舞台。';
        fn(false);
        return;
      }

      if (onOpen != null)
      {
        var entry:PsychStageEntry = selected;
        FlxTimer.wait(0.05, function() onOpen(entry));
      }
      fn(true);
      return;
    }

    var name:String = sanitizeName(nameText.text);
    if (name.length == 0)
    {
      hintLabel.text = '请输入文件名。';
      fn(false);
      return;
    }

    if (onSave != null) onSave(mod, name);
    fn(true);
  }

  function sanitizeName(value:Null<String>):String
  {
    if (value == null) return '';
    var name:String = StringTools.trim(value);
    name = name.split('/').join('_').split('\\').join('_');
    if (name.toLowerCase().endsWith('.json')) name = name.substr(0, name.length - 5);
    return name;
  }
}
#end
