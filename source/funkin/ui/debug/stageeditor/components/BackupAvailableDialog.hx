package funkin.ui.debug.stageeditor.components;

#if FEATURE_STAGE_EDITOR
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import funkin.util.FileUtil;
import haxe.io.Path;
import funkin.util.DateUtil;

using StringTools;

@:xml('
<dialog id="backupAvailableDialog" width="475" height="200" title="嘿！注意！">
	<vbox width="100%" height="100%">
		<label text="有一个舞台备份可用，是否加载？\n" width="100%" textAlign="center" />
		<spacer height="6" />
		<label id="backupTimeLabel" text="1970年1月1日 0:00" width="100%" textAlign="center" />
		<spacer height="100%" />
		<hbox width="100%">
			<button text="不了，谢谢" id="dialogCancel" />
			<spacer width="100%" />
			<button text="在文件夹中打开" id="buttonGoToFolder" />
			<spacer width="100%" />
			<button text="加载备份" id="buttonOpenBackup" />
		</hbox>
	</vbox>
</dialog>
')
class BackupAvailableDialog extends Dialog
{
  override public function new(state:StageEditorState, filePath:String)
  {
    super();

    if (!FileUtil.fileExists(filePath)) return;

    // 时间文本
    var file = Path.withoutExtension(Path.withoutDirectory(filePath));

    #if sys
    var stat = sys.FileSystem.stat(filePath);
    var sizeInMB = (stat.size / 1000000).round(3);

    backupTimeLabel.text = "完整名称：" + file + "\n最后修改时间：" + stat.mtime.toString() + "\n大小：" + sizeInMB + " MB";
    #end

    // 按钮回调
    dialogCancel.onClick = function(_) hideDialog(DialogButton.CANCEL);

    buttonGoToFolder.onClick = function(_)
    {
      // :[
      #if sys
      var absoluteBackupsPath:String = Path.join([Sys.getCwd(), StageEditorState.BACKUPS_PATH]);
      FileUtil.openFolder(absoluteBackupsPath);
      #end
    }

    buttonOpenBackup.onClick = function(_)
    {
      if (FileUtil.fileExists(filePath) && state.welcomeDialog != null) // 做个检查，以防有狡猾的家伙在对话框打开后删除了备份文件
      {
        state.welcomeDialog.loadFromFilePath(filePath, null, 0, 0);
      }
      hideDialog(DialogButton.APPLY);
    }

    // 呃……
    onDialogClosed = function(event)
    {
      if (event.button == DialogButton.APPLY)
      {
        if (state.welcomeDialog != null) state.welcomeDialog.hideDialog(DialogButton.APPLY);
      }
    };
  }
}
#end
