package funkin.ui.mods.dialogs;

import flixel.util.FlxTimer;
import funkin.modding.psych.PsychModWizard;
import funkin.modding.psych.PsychModWizard.PsychModCreateResult;
import haxe.ui.components.CheckBox;
import haxe.ui.components.Label;
import haxe.ui.components.TextField;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;

using StringTools;

/**
 * 「新建 Psych 模组」向导。
 *
 * 只负责收集信息并调用 {@link PsychModWizard}；创建完成后由模组菜单刷新列表并启用新模组。
 */
@:build(haxe.ui.macros.ComponentMacros.build("assets/exclude/data/ui/mods/psych-mod-wizard.xml"))
class PsychModWizardDialog extends Dialog
{
  var folderText:TextField;
  var nameText:TextField;
  var authorText:TextField;
  var descText:TextField;
  var samplesCheck:CheckBox;
  var hintLabel:Label;

  var onCreated:Null<String->Void>;

  var updatingFolder:Bool = false;
  var folderEdited:Bool = false;

  public function new(?onCreated:String->Void)
  {
    super();

    this.onCreated = onCreated;

    buttons = DialogButton.CANCEL | "创建";
    defaultButton = "创建";
    destroyOnClose = true;

    nameText.onChange = function(_)
    {
      if (folderEdited) return;
      updatingFolder = true;
      folderText.text = PsychModWizard.sanitizeFolder(nameText.text);
      updatingFolder = false;
    };

    folderText.onChange = function(_)
    {
      if (!updatingFolder) folderEdited = true;
    };
  }

  override public function validateDialog(button:DialogButton, fn:Bool->Void):Void
  {
    if (button == DialogButton.CANCEL)
    {
      fn(true);
      return;
    }

    final folder:String = PsychModWizard.sanitizeFolder(folderText.text);
    if (folder.length == 0)
    {
      hintLabel.text = '请填写文件夹名。';
      fn(false);
      return;
    }

    final result:PsychModCreateResult = PsychModWizard.createMod(folder, nameText.text, authorText.text, descText.text, samplesCheck.selected);
    if (result.error != null)
    {
      hintLabel.text = result.error;
      fn(false);
      return;
    }

    if (result.dir != null && onCreated != null)
    {
      final folder:String = haxe.io.Path.withoutDirectory(result.dir);
      FlxTimer.wait(0.05, function() onCreated(folder));
    }
    fn(true);
  }
}
