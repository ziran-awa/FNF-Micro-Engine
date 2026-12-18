package funkin.ui.debug.charting.dialogs;

#if FEATURE_CHART_EDITOR
import flixel.util.FlxTimer;
import funkin.data.character.PsychCharacterIO;
import funkin.data.song.importer.PsychChartIO;
import funkin.data.song.importer.PsychChartIO.PsychSongCreateResult;
import funkin.modding.PsychModHandler.PsychSong;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.TextField;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;

using StringTools;

/**
 * 新建 Psych 歌曲向导：选模组、填歌名/目录、勾难度，然后直接生成可编辑的谱面文件。
 */
@:build(haxe.ui.macros.ComponentMacros.build("assets/exclude/data/ui/chart-editor/dialogs/new-psych-song.xml"))
class ChartEditorNewPsychSongDialog extends Dialog
{
  var modDrop:DropDown;
  var nameText:TextField;
  var folderText:TextField;
  var easyCheck:CheckBox;
  var normalCheck:CheckBox;
  var hardCheck:CheckBox;
  var customDiffsText:TextField;
  var createWeekCheck:CheckBox;
  var hintLabel:Label;

  var onCreated:Null<PsychSong->Void>;

  var updatingFolder:Bool = false;
  var folderEdited:Bool = false;

  public function new(onCreated:PsychSong->Void)
  {
    super();

    this.onCreated = onCreated;

    buttons = DialogButton.CANCEL | "创建";
    defaultButton = "创建";
    destroyOnClose = true;

    populateMods();

    nameText.onChange = function(_)
    {
      if (!folderEdited)
      {
        updatingFolder = true;
        folderText.text = PsychChartIO.slugify(nameText.text);
        updatingFolder = false;
      }
    };

    folderText.onChange = function(_)
    {
      if (!updatingFolder) folderEdited = true;
    };
  }

  function populateMods():Void
  {
    modDrop.dataSource.clear();

    // 只列有 Psych 模组目录的项；`listMods` 已经过滤空名。
    final mods:Array<String> = PsychCharacterIO.listMods();
    for (mod in mods) modDrop.dataSource.add({text: mod});
    if (mods.length > 0) modDrop.selectedIndex = 0;
    else hintLabel.text = '没有已启用的 Psych 模组，先去模组管理里启用一个。';
  }

  override public function validateDialog(button:DialogButton, fn:Bool->Void):Void
  {
    if (button == DialogButton.CANCEL)
    {
      fn(true);
      return;
    }

    final modItem = modDrop.selectedItem;
    final mod:String = modItem == null ? '' : modItem.text;
    if (mod.length == 0)
    {
      hintLabel.text = '先选择一个模组。';
      fn(false);
      return;
    }

    final displayName:String = StringTools.trim(nameText.text ?? '');
    if (displayName.length == 0)
    {
      hintLabel.text = '歌曲名不能为空。';
      fn(false);
      return;
    }

    final folder:String = PsychChartIO.slugify(folderText.text ?? displayName);
    if (folder.length == 0)
    {
      hintLabel.text = '目录名里没有可用的字母或数字。';
      fn(false);
      return;
    }

    final difficulties:Array<String> = [];
    if (easyCheck.selected) difficulties.push('easy');
    if (normalCheck.selected) difficulties.push('normal');
    if (hardCheck.selected) difficulties.push('hard');

    final custom:String = StringTools.trim(customDiffsText.text ?? '');
    if (custom.length > 0)
    {
      for (part in custom.split(','))
      {
        final diff:String = StringTools.trim(part);
        if (diff.length > 0 && !difficulties.contains(diff)) difficulties.push(diff);
      }
    }

    if (difficulties.length == 0)
    {
      hintLabel.text = '至少勾选或填写一个难度。';
      fn(false);
      return;
    }

    final result:PsychSongCreateResult = PsychChartIO.createSong(mod, displayName, difficulties, createWeekCheck.selected, folder);
    if (result.error != null)
    {
      hintLabel.text = result.error;
      fn(false);
      return;
    }

    if (result.song != null && onCreated != null)
    {
      final song:PsychSong = result.song;
      FlxTimer.wait(0.05, function() onCreated(song));
    }
    fn(true);
  }
}
#end
