package funkin.ui.debug.charting.handlers;

#if FEATURE_CHART_EDITOR
import flixel.util.FlxTimer;
import funkin.data.song.importer.FNFLegacyData;
import funkin.data.song.importer.FNFLegacyImporter;
import funkin.data.song.importer.OsuManiaData;
import funkin.data.song.importer.OsuManiaImporter;
import funkin.data.song.importer.StepManiaData;
import funkin.data.song.importer.StepManiaImporter;
import funkin.data.song.SongData.SongCharacterData;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongData.SongTimeChange;
import funkin.data.song.SongRegistry;
import funkin.input.Cursor;
import funkin.play.character.BaseCharacter.CharacterType;
import funkin.ui.debug.charting.dialogs.ChartEditorAboutDialog;
import funkin.ui.debug.charting.dialogs.ChartEditorBaseDialog.DialogDropTarget;
import funkin.ui.debug.charting.dialogs.ChartEditorCharacterIconSelectorMenu;
import funkin.ui.debug.charting.dialogs.ChartEditorUploadChartDialog;
import funkin.ui.debug.charting.dialogs.ChartEditorWelcomeDialog;
import funkin.ui.debug.charting.dialogs.ChartEditorUploadVocalsDialog;
import funkin.ui.debug.charting.util.ChartEditorDropdowns;
import funkin.util.Constants;
import funkin.util.DateUtil;
import funkin.util.FileUtil;
import funkin.util.VersionUtil;
import haxe.io.Path;
import haxe.ui.components.Button;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.NumberStepper;
import haxe.ui.components.Slider;
import haxe.ui.components.TextField;
import haxe.ui.containers.Box;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.containers.dialogs.Dialogs;
import haxe.ui.containers.dialogs.MessageBox.MessageBoxType;
import haxe.ui.containers.Form;
import haxe.ui.containers.menus.Menu;
import haxe.ui.core.Component;
import haxe.ui.events.UIEvent;
import haxe.ui.RuntimeComponentBuilder;
import thx.semver.Version;

using Lambda;

/**
 * 处理新铺面编辑器的对话框。
 */
@:nullSafety
@:access(funkin.ui.debug.charting.ChartEditorState)
class ChartEditorDialogHandler
{
  // 每个对话框的 HaxeUI 布局文件路径。
  static final CHART_EDITOR_DIALOG_UPLOAD_INST_LAYOUT:String = Paths.ui('chart-editor/dialogs/upload-inst');
  static final CHART_EDITOR_DIALOG_SONG_METADATA_LAYOUT:String = Paths.ui('chart-editor/dialogs/song-metadata');
  static final CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_LAYOUT:String = Paths.ui('chart-editor/dialogs/open-chart-parts');
  static final CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_ENTRY_LAYOUT:String = Paths.ui('chart-editor/dialogs/open-chart-parts-entry');
  static final CHART_EDITOR_DIALOG_IMPORT_CHART_LAYOUT:String = Paths.ui('chart-editor/dialogs/import-chart');
  static final CHART_EDITOR_DIALOG_USER_GUIDE_LAYOUT:String = Paths.ui('chart-editor/dialogs/user-guide');
  static final CHART_EDITOR_DIALOG_ADD_VARIATION_LAYOUT:String = Paths.ui('chart-editor/dialogs/add-variation');
  static final CHART_EDITOR_DIALOG_ADD_DIFFICULTY_LAYOUT:String = Paths.ui('chart-editor/dialogs/add-difficulty');
  static final CHART_EDITOR_DIALOG_CLONE_DIFFICULTY_LAYOUT:String = Paths.ui('chart-editor/dialogs/clone-difficulty');
  static final CHART_EDITOR_DIALOG_MOVE_DIFFICULTY_LAYOUT:String = Paths.ui('chart-editor/dialogs/move-difficulty');
  static final CHART_EDITOR_DIALOG_BACKUP_AVAILABLE_LAYOUT:String = Paths.ui('chart-editor/dialogs/backup-available');

  /**
   * 构建并打开一个显示铺面编辑器简短致谢的对话框。
   * @param state 当前铺面编辑器状态。
   * @return 已打开的对话框。
   */
  public static function openAboutDialog(state:ChartEditorState):Null<Dialog>
  {
    var dialog = ChartEditorAboutDialog.build(state);

    dialog.zIndex = 1000;
    state.isHaxeUIDialogOpen = true;

    return dialog;
  }

  /**
   * 构建并打开一个对话框，让用户创建新铺面、打开最近铺面或从模板加载。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  public static function openWelcomeDialog(state:ChartEditorState, closable:Bool = true):Null<Dialog>
  {
    var dialog = ChartEditorWelcomeDialog.build(state, closable);

    dialog.zIndex = 1000;
    state.isHaxeUIDialogOpen = true;

    state.stopAudioPlayback();
    if (state.welcomeMusic != null && !state.welcomeMusic.isPlaying) state.fadeInWelcomeMusic();

    return dialog;
  }

  /**
   * 构建并打开一个对话框，让用户浏览并打开铺面文件。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  public static function openBrowseFNFC(state:ChartEditorState, closable:Bool):Null<Dialog>
  {
    var dialog = ChartEditorUploadChartDialog.build(state, closable);

    dialog.zIndex = 1000;
    state.isHaxeUIDialogOpen = true;

    return dialog;
  }

  /**
   * 构建并打开一个对话框，用户为当前歌曲上传人声。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  public static function openUploadVocalsDialog(state:ChartEditorState, closable:Bool = true):Dialog
  {
    var charData:SongCharacterData = state.currentSongMetadata.playData.characters;

    var hasClearedVocals:Bool = false;

    var charIdsForVocals:Array<String> = [charData.player, charData.opponent];

    var dialog = ChartEditorUploadVocalsDialog.build(state, charIdsForVocals, closable);

    dialog.zIndex = 1000;
    state.isHaxeUIDialogOpen = true;

    return dialog;
  }

  /**
   * 构建并打开选择角色的对话框。
   */
  public static function openCharacterDropdown(state:ChartEditorState, charType:CharacterType, lockPosition:Bool = false):Null<Menu>
  {
    var menu = ChartEditorCharacterIconSelectorMenu.build(state, charType, lockPosition);

    menu.zIndex = 1000;

    return menu;
  }

  /**
   * 构建并打开一个对话框，告知用户有备份可用，并提示是否加载。
   */
  public static function openBackupAvailableDialog(state:ChartEditorState, welcomeDialog:Null<Dialog>):Null<Dialog>
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_BACKUP_AVAILABLE_LAYOUT, true, true);
    if (dialog == null) throw '找不到“备份可用”对话框';
    dialog.onDialogClosed = function(event)
    {
      state.isHaxeUIDialogOpen = false;
      if (event.button == DialogButton.APPLY)
      {
        // 用户已加载备份！关闭后面的欢迎对话框。
        if (welcomeDialog != null) welcomeDialog.hideDialog(DialogButton.APPLY);
      }
      else
      {
        // 用户取消对话框，不关闭欢迎对话框以免处于损坏状态。
      }
    };

    state.isHaxeUIDialogOpen = true;

    var backupTimeLabel:Null<Label> = dialog.findComponent('backupTimeLabel', Label);
    if (backupTimeLabel == null) throw '在“备份可用”对话框中找不到 backupTimeLabel 标签';

    var latestBackupInfo:Null<String> = ChartEditorImportExportHandler.getLatestBackupInfo();
    if (latestBackupInfo != null)
    {
      backupTimeLabel.text = latestBackupInfo;
    }

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“备份可用”对话框中找不到 dialogCancel 按钮';
    buttonCancel.onClick = function(_)
    {
      // 不隐藏背后的欢迎对话框。
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var buttonGoToFolder:Null<Button> = dialog.findComponent('buttonGoToFolder', Button);
    if (buttonGoToFolder == null) throw '在“备份可用”对话框中找不到 buttonGoToFolder 按钮';
    buttonGoToFolder.onClick = function(_)
    {
      state.openBackupsFolder();
      // 不隐藏背后的欢迎对话框。
      // 不关闭此对话框。
    }

    var buttonOpenBackup:Null<Button> = dialog.findComponent('buttonOpenBackup', Button);
    if (buttonOpenBackup == null) throw '在“备份可用”对话框中找不到 buttonOpenBackup 按钮';
    buttonOpenBackup.onClick = function(_)
    {
      var latestBackupPath:Null<String> = ChartEditorImportExportHandler.getLatestBackupPath();

      var result:Null<Array<String>> = (latestBackupPath != null) ? state.loadFromFNFCPath(latestBackupPath) : null;
      if (result != null)
      {
        if (result.length == 0)
        {
          // 无警告。
          state.success('加载铺面', '加载铺面 (${latestBackupPath})');
        }
        else
        {
          // 一个或多个警告。
          state.warning('加载铺面', '加载铺面 (${latestBackupPath})\n${result.join("\n")}');
        }

        // 关闭背后的欢迎对话框。
        dialog.hideDialog(DialogButton.APPLY);
      }
      else
      {
        state.error('加载铺面失败', '加载铺面失败 (${latestBackupPath})');

        // 歌曲加载失败，不关闭欢迎对话框以免处于损坏状态。
        dialog.hideDialog(DialogButton.CANCEL);
      }
    }

    return dialog;
  }

  /**
   * 打开从单个文件打开现有铺面的向导。
   * @param state
   * @param closable
   */
  public static function openBrowseWizard(state:ChartEditorState, closable:Bool):Void
  {
    // 打开“打开铺面”向导
    // 步骤 1. 打开铺面
    var openChartDialog:Dialog = openChartDialog(state);
    openChartDialog.onDialogClosed = function(event)
    {
      state.isHaxeUIDialogOpen = false;
      if (event.button == DialogButton.APPLY)
      {
        // 步骤 2. 上传伴奏
        var uploadInstDialog:Dialog = openUploadInstDialog(state, closable);
        uploadInstDialog.onDialogClosed = function(event)
        {
          state.isHaxeUIDialogOpen = false;
          if (event.button == DialogButton.APPLY)
          {
            // 步骤 3. 上传人声
            // 注意：上传人声是可选的，因此无需检查用户是否取消了向导。
            var uploadVocalsDialog:Dialog = openUploadVocalsDialog(state, closable); // var uploadVocalsDialog:Dialog
            uploadVocalsDialog.onDialogClosed = function(event)
            {
              state.isHaxeUIDialogOpen = false;
              state.currentWorkingFilePath = null; // 由各部分构建，因此没有可保存的 .fnfc。
              state.switchToCurrentInstrumental();
              state.postLoadInstrumental();
            }
          }
          else
          {
            // 用户在步骤 2 取消了向导！返回欢迎对话框。
            state.openWelcomeDialog(closable);
          }
        };
      }
      else
      {
        // 用户取消了向导！返回欢迎对话框。
        state.openWelcomeDialog(closable);
      }
    };
  }

  public static function openImportChartWizard(state:ChartEditorState, format:String, closable:Bool):Void
  {
    // 打开“打开铺面”向导
    // 步骤 1. 打开铺面
    var openChartDialog:Null<Dialog> = openImportChartDialog(state, format);
    if (openChartDialog == null) throw '找不到“导入铺面”对话框';
    openChartDialog.onDialogClosed = function(event)
    {
      state.isHaxeUIDialogOpen = false;
      if (event.button == DialogButton.APPLY)
      {
        // 步骤 2. 上传伴奏
        var uploadInstDialog:Dialog = openUploadInstDialog(state, closable);
        uploadInstDialog.onDialogClosed = function(event)
        {
          state.isHaxeUIDialogOpen = false;
          if (event.button == DialogButton.APPLY)
          {
            // 步骤 3. 上传人声
            // 注意：上传人声是可选的，因此无需检查用户是否取消了向导。
            var uploadVocalsDialog:Dialog = openUploadVocalsDialog(state, closable); // var uploadVocalsDialog:Dialog
            uploadVocalsDialog.onDialogClosed = function(_)
            {
              state.isHaxeUIDialogOpen = false;
              state.currentWorkingFilePath = null; // 新文件，无路径。
              state.switchToCurrentInstrumental();
              state.postLoadInstrumental();
            }
          }
          else
          {
            // 用户在步骤 2 取消了向导！返回欢迎对话框。
            state.openWelcomeDialog(closable);
          }
        };
      }
      else
      {
        // 用户取消了向导！返回欢迎对话框。
        state.openWelcomeDialog(closable);
      }
    };
  }

  public static function openCreateSongWizardBasicOnly(state:ChartEditorState, closable:Bool):Void
  {
    // 步骤 1. 歌曲元数据
    var songMetadataDialog:Dialog = openSongMetadataDialog(state, false, Constants.DEFAULT_VARIATION, true);
    songMetadataDialog.onDialogClosed = function(event)
    {
      state.isHaxeUIDialogOpen = false;
      if (event.button == DialogButton.APPLY)
      {
        // 步骤 2. 上传伴奏
        var uploadInstDialog:Dialog = openUploadInstDialog(state, closable);
        uploadInstDialog.onDialogClosed = function(event)
        {
          state.isHaxeUIDialogOpen = false;
          if (event.button == DialogButton.APPLY)
          {
            // 步骤 3. 上传人声
            // 注意：上传人声是可选的，因此无需检查用户是否取消了向导。
            var uploadVocalsDialog:Dialog = openUploadVocalsDialog(state, closable); // var uploadVocalsDialog:Dialog
            uploadVocalsDialog.onDialogClosed = function(_)
            {
              state.isHaxeUIDialogOpen = false;
              state.currentWorkingFilePath = null; // 新文件，无路径。
              state.switchToCurrentInstrumental();
              state.postLoadInstrumental();
            }
          }
          else
          {
            // 用户在步骤 2 取消了向导！返回欢迎对话框。
            state.openWelcomeDialog(closable);
          }
        };
      }
      else
      {
        // 用户在步骤 1 取消了向导！返回欢迎对话框。
        state.openWelcomeDialog(closable);
      }
    };
  }

  public static function openCreateSongWizardErectOnly(state:ChartEditorState, closable:Bool):Void
  {
    // 步骤 1. 歌曲元数据
    var songMetadataDialog:Dialog = openSongMetadataDialog(state, true, Constants.DEFAULT_VARIATION, true);
    songMetadataDialog.onDialogClosed = function(event)
    {
      state.isHaxeUIDialogOpen = false;
      if (event.button == DialogButton.APPLY)
      {
        // 步骤 2. 上传伴奏
        var uploadInstDialog:Dialog = openUploadInstDialog(state, closable);
        uploadInstDialog.onDialogClosed = function(event)
        {
          state.isHaxeUIDialogOpen = false;
          if (event.button == DialogButton.APPLY)
          {
            // 步骤 3. 上传人声
            // 注意：上传人声是可选的，因此无需检查用户是否取消了向导。
            var uploadVocalsDialog:Dialog = openUploadVocalsDialog(state, closable); // var uploadVocalsDialog:Dialog
            uploadVocalsDialog.onDialogClosed = function(_)
            {
              state.isHaxeUIDialogOpen = false;
              state.currentWorkingFilePath = null; // 新文件，无路径。
              state.switchToCurrentInstrumental();
              state.postLoadInstrumental();
            }
          }
          else
          {
            // 用户在步骤 2 取消了向导！返回欢迎对话框。
            state.openWelcomeDialog(closable);
          }
        };
      }
      else
      {
        // 用户在步骤 1 取消了向导！返回欢迎对话框。
        state.openWelcomeDialog(closable);
      }
    };
  }

  public static function openCreateSongWizardBasicErect(state:ChartEditorState, closable:Bool):Void
  {
    // 步骤 1. 歌曲元数据
    var songMetadataDialog:Dialog = openSongMetadataDialog(state, false, Constants.DEFAULT_VARIATION, true);
    songMetadataDialog.onDialogClosed = function(event)
    {
      state.isHaxeUIDialogOpen = false;
      if (event.button == DialogButton.APPLY)
      {
        // 步骤 2. 上传伴奏
        var uploadInstDialog:Dialog = openUploadInstDialog(state, closable);
        uploadInstDialog.onDialogClosed = function(event)
        {
          state.isHaxeUIDialogOpen = false;
          if (event.button == DialogButton.APPLY)
          {
            // 步骤 3. 上传人声
            // 注意：上传人声是可选的，因此无需检查用户是否取消了向导。
            var uploadVocalsDialog:Dialog = openUploadVocalsDialog(state, closable); // var uploadVocalsDialog:Dialog
            uploadVocalsDialog.onDialogClosed = function(_)
            {
              state.switchToCurrentInstrumental();
              // 步骤 4. 歌曲元数据 (Erect)
              var songMetadataDialogErect:Dialog = openSongMetadataDialog(state, true, 'erect', false);
              songMetadataDialogErect.onDialogClosed = function(event)
              {
                state.isHaxeUIDialogOpen = false;
                if (event.button == DialogButton.APPLY)
                {
                  // 切换到 Erect 变体，以便上传伴奏正确应用。
                  state.selectedVariation = 'erect';

                  // 步骤 5. 上传伴奏 (Erect)
                  var uploadInstDialogErect:Dialog = openUploadInstDialog(state, closable);
                  uploadInstDialogErect.onDialogClosed = function(event)
                  {
                    state.isHaxeUIDialogOpen = false;
                    if (event.button == DialogButton.APPLY)
                    {
                      // 步骤 6. 上传人声 (Erect)
                      // 注意：上传人声是可选的，因此无需检查用户是否取消了向导。
                      var uploadVocalsDialogErect:Dialog = openUploadVocalsDialog(state, closable); // var uploadVocalsDialog:Dialog
                      uploadVocalsDialogErect.onDialogClosed = function(_)
                      {
                        state.isHaxeUIDialogOpen = false;
                        state.currentWorkingFilePath = null; // 新文件，无路径。
                        state.switchToCurrentInstrumental();
                        state.postLoadInstrumental();
                      }
                    }
                    else
                    {
                      // 用户在步骤 5 取消了向导！返回欢迎对话框。
                      state.openWelcomeDialog(closable);
                    }
                  };
                }
                else
                {
                  // 用户在步骤 4 取消了向导！返回欢迎对话框。
                  state.openWelcomeDialog(closable);
                }
              }
            }
          }
          else
          {
            // 用户在步骤 2 取消了向导！返回欢迎对话框。
            state.openWelcomeDialog(closable);
          }
        };
      }
      else
      {
        // 用户在步骤 1 取消了向导！返回欢迎对话框。
        state.openWelcomeDialog(closable);
      }
    };
  }

  /**
   * 构建并打开一个对话框，用户为当前歌曲上传伴奏。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  @:haxe.warning("-WVarInit") // 隐藏关于 onDropFile 处理程序的警告。
  public static function openUploadInstDialog(state:ChartEditorState, closable:Bool = true):Dialog
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_UPLOAD_INST_LAYOUT, true, closable);
    if (dialog == null) throw '找不到“上传伴奏”对话框';

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“上传伴奏”对话框中找不到 dialogCancel 按钮';

    buttonCancel.onClick = function(_)
    {
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var instrumentalBox:Null<Box> = dialog.findComponent('instrumentalBox', Box);
    if (instrumentalBox == null) throw '在“上传伴奏”对话框中找不到 instrumentalBox';

    instrumentalBox.onMouseOver = function(_)
    {
      instrumentalBox.swapClass('upload-bg', 'upload-bg-hover');
      Cursor.cursorMode = Pointer;
    }

    instrumentalBox.onMouseOut = function(_)
    {
      instrumentalBox.swapClass('upload-bg-hover', 'upload-bg');
      Cursor.cursorMode = Default;
    }

    var instId:String = state.currentInstrumentalId;

    var dropHandler:DialogDropTarget = {component: instrumentalBox, handler: null};

    instrumentalBox.onClick = function(_)
    {
      Dialogs.openBinaryFile('打开伴奏', [{label: '音频文件 (.ogg)', extension: 'ogg'}], function(selectedFile:SelectedFileInfo)
      {
        if (selectedFile != null && selectedFile.bytes != null)
        {
          if (state.loadInstFromBytes(selectedFile.bytes, instId))
          {
            state.success('已加载伴奏', '已加载伴奏轨道 (${selectedFile.name})，变体 (${state.selectedVariation})');

            state.switchToCurrentInstrumental();
            dialog.hideDialog(DialogButton.APPLY);
            state.removeDropHandler(dropHandler);
          }
          else
          {
            state.error('加载伴奏失败', '加载伴奏轨道 (${selectedFile.name}) 失败，变体 (${state.selectedVariation})');
          }
        }
      });
    }

    var onDropFile:String->Void = function(pathStr:String)
    {
      var path:Path = new Path(pathStr);
      trace('拖放文件 (${path})');
      if (state.loadInstFromPath(path, instId))
      {
        // 告知用户加载成功。
        state.success('已加载伴奏', '已加载伴奏轨道 (${path.file}.${path.ext})，变体 (${state.selectedVariation})');

        state.switchToCurrentInstrumental();
        dialog.hideDialog(DialogButton.APPLY);
        state.removeDropHandler(dropHandler);
      }
      else
      {
        var message:String = if (!ChartEditorState.SUPPORTED_MUSIC_FORMATS.contains(path.ext ?? ''))
        {
          '文件格式 (${path.ext}) 不被支持，用于伴奏轨道 (${path.file}.${path.ext})';
        }
        else
        {
          '加载伴奏轨道 (${path.file}.${path.ext}) 失败，变体 (${state.selectedVariation})';
        }

        // 告知用户加载失败。
        state.error('加载伴奏失败', message);
      }
    };

    dropHandler.handler = onDropFile;

    state.addDropHandler(dropHandler);

    return dialog;
  }

  /**
   * 在向导中打开对话框，用户可设置歌曲元数据，如名称、作者和 BPM。
   * @param state ChartEditorState 实例。
   * @param erect 是否创建 erect 难度还是普通难度。
   * @param targetVariation 要创建难度的变体。
   * @param clearExistingMetadata 确认时是否清除现有元数据。
   * @return 要打开的对话框。
   */
  @:haxe.warning("-WVarInit")
  public static function openSongMetadataDialog(state:ChartEditorState, erect:Bool, targetVariation:String, clearExistingMetadata:Bool):Dialog
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_SONG_METADATA_LAYOUT, true, false);
    if (dialog == null) throw '找不到“歌曲元数据”对话框';

    if (targetVariation != Constants.DEFAULT_VARIATION)
    {
      dialog.title = '新铺面 - 提供歌曲元数据 (${targetVariation.toTitleCase()})';
    }

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“歌曲元数据”对话框中找不到 dialogCancel 按钮';
    state.isHaxeUIDialogOpen = true;
    buttonCancel.onClick = function(_)
    {
      state.isHaxeUIDialogOpen = false;
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var newSongMetadata:SongMetadata = new SongMetadata('', '', '', Constants.DEFAULT_VARIATION);

    newSongMetadata.variation = targetVariation;
    newSongMetadata.playData.difficulties = (erect) ? ['erect', 'nightmare'] : ['easy', 'normal', 'hard'];

    var inputSongName:Null<TextField> = dialog.findComponent('inputSongName', TextField);
    if (inputSongName == null) throw '在“歌曲元数据”对话框中找不到 inputSongName 文本字段';
    inputSongName.onChange = function(event:UIEvent)
    {
      var valid:Bool = event.target.text != null && event.target.text != '';

      if (valid)
      {
        inputSongName.removeClass('invalid-value');
        newSongMetadata.songName = event.target.text;
      }
      else
      {
        newSongMetadata.songName = "";
      }
    };
    inputSongName.text = "";

    var inputSongArtist:Null<TextField> = dialog.findComponent('inputSongArtist', TextField);
    if (inputSongArtist == null) throw '在“歌曲元数据”对话框中找不到 inputSongArtist 文本字段';
    inputSongArtist.onChange = function(event:UIEvent)
    {
      var valid:Bool = event.target.text != null && event.target.text != '';

      if (valid)
      {
        inputSongArtist.removeClass('invalid-value');
        newSongMetadata.artist = event.target.text;
      }
      else
      {
        newSongMetadata.artist = "";
      }
    };
    inputSongArtist.text = "";

    var inputSongCharter:Null<TextField> = dialog.findComponent('inputSongCharter', TextField);
    if (inputSongCharter == null) throw '在“歌曲元数据”对话框中找不到 inputSongCharter 文本字段';
    inputSongCharter.onChange = function(event:UIEvent)
    {
      var valid:Bool = event.target.text != null && event.target.text != '';

      if (valid)
      {
        inputSongCharter.removeClass('invalid-value');
        newSongMetadata.charter = event.target.text;
      }
      else
      {
        newSongMetadata.charter = "";
      }
    };
    inputSongCharter.text = "";

    var inputStage:Null<DropDown> = dialog.findComponent('inputStage', DropDown);
    if (inputStage == null) throw '在“歌曲元数据”对话框中找不到 inputStage 下拉框';
    inputStage.onChange = function(event:UIEvent)
    {
      if (event.data == null || event.data?.id == null) return;
      newSongMetadata.playData.stage = event.data.id;
    };
    var startingValueStage = ChartEditorDropdowns.populateDropdownWithStages(inputStage, newSongMetadata.playData.stage);
    inputStage.value = startingValueStage;

    var inputNoteStyle:Null<DropDown> = dialog.findComponent('inputNoteStyle', DropDown);
    if (inputNoteStyle == null) throw '在“歌曲元数据”对话框中找不到 inputNoteStyle 下拉框';
    inputNoteStyle.onChange = function(event:UIEvent)
    {
      if (event.data?.id == null) return;
      newSongMetadata.playData.noteStyle = event.data.id;
    };
    var startingValueNoteStyle = ChartEditorDropdowns.populateDropdownWithNoteStyles(inputNoteStyle, newSongMetadata.playData.noteStyle);
    inputNoteStyle.value = startingValueNoteStyle;

    var inputCharacterPlayer:Null<DropDown> = dialog.findComponent('inputCharacterPlayer', DropDown);
    if (inputCharacterPlayer == null) throw 'ChartEditorToolboxHandler.buildToolboxMetadataLayout() - 找不到 inputCharacterPlayer 组件。';
    inputCharacterPlayer.onChange = function(event:UIEvent)
    {
      if (event.data?.id == null) return;
      newSongMetadata.playData.characters.player = event.data.id;
    };
    var startingValuePlayer = ChartEditorDropdowns.populateDropdownWithCharacters(inputCharacterPlayer, CharacterType.BF,
      newSongMetadata.playData.characters.player);
    inputCharacterPlayer.value = startingValuePlayer;

    var inputCharacterOpponent:Null<DropDown> = dialog.findComponent('inputCharacterOpponent', DropDown);
    if (inputCharacterOpponent == null) throw 'ChartEditorToolboxHandler.buildToolboxMetadataLayout() - 找不到 inputCharacterOpponent 组件。';
    inputCharacterOpponent.onChange = function(event:UIEvent)
    {
      if (event.data?.id == null) return;
      newSongMetadata.playData.characters.opponent = event.data.id;
    };
    var startingValueOpponent = ChartEditorDropdowns.populateDropdownWithCharacters(inputCharacterOpponent, CharacterType.DAD,
      newSongMetadata.playData.characters.opponent);
    inputCharacterOpponent.value = startingValueOpponent;

    var inputCharacterGirlfriend:Null<DropDown> = dialog.findComponent('inputCharacterGirlfriend', DropDown);
    if (inputCharacterGirlfriend == null) throw 'ChartEditorToolboxHandler.buildToolboxMetadataLayout() - 找不到 inputCharacterGirlfriend 组件。';
    inputCharacterGirlfriend.onChange = function(event:UIEvent)
    {
      if (event.data?.id == null) return;
      newSongMetadata.playData.characters.girlfriend = event.data.id == "none" ? "" : event.data.id;
    };
    var startingValueGirlfriend = ChartEditorDropdowns.populateDropdownWithCharacters(inputCharacterGirlfriend, CharacterType.GF,
      newSongMetadata.playData.characters.girlfriend);
    inputCharacterGirlfriend.value = startingValueGirlfriend;

    var dialogBPM:Null<NumberStepper> = dialog.findComponent('dialogBPM', NumberStepper);
    if (dialogBPM == null) throw '在“歌曲元数据”对话框中找不到 dialogBPM 数字步进器';
    dialogBPM.onChange = function(event:UIEvent)
    {
      if (event.value == null || event.value <= 0) return;

      var timeChanges:Array<SongTimeChange> = newSongMetadata.timeChanges;
      if (timeChanges == null || timeChanges.length == 0)
      {
        timeChanges = [new SongTimeChange(0, event.value)];
      }
      else
      {
        timeChanges[0].bpm = event.value;
      }

      newSongMetadata.timeChanges = timeChanges;
    };

    var dialogContinue:Null<Button> = dialog.findComponent('dialogContinue', Button);
    if (dialogContinue == null) throw '在“歌曲元数据”对话框中找不到 dialogContinue 按钮';
    dialogContinue.onClick = (_) ->
    {
      if (clearExistingMetadata)
      {
        state.songMetadata.clear();
        state.songChartData.clear();
        state._songManifestData = null;
      }

      state.songMetadata.set(targetVariation, newSongMetadata);

      Conductor.instance.instrumentalOffset = state.currentInstrumentalOffset; // 从元数据加载。
      Conductor.instance.mapTimeChanges(state.currentSongMetadata.timeChanges);
      state.updateTimeSignature();

      state.selectedVariation = Constants.DEFAULT_VARIATION;
      state.selectedDifficulty = state.availableDifficulties[0];

      state.difficultySelectDirty = true;

      dialog.hideDialog(DialogButton.APPLY);
    }

    return dialog;
  }

  /**
   * 构建并打开一个对话框，用户上传歌曲的 JSON 文件。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  @:haxe.warning('-WVarInit')
  public static function openChartDialog(state:ChartEditorState, closable:Bool = true):Dialog
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_LAYOUT, true, closable);
    if (dialog == null) throw '找不到“打开铺面”对话框';

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“打开铺面”对话框中找不到 dialogCancel 按钮';
    buttonCancel.onClick = function(_)
    {
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var chartContainerA:Null<Component> = dialog.findComponent('chartContainerA');
    if (chartContainerA == null) throw '在“打开铺面”对话框中找不到 chartContainerA';
    var chartContainerB:Null<Component> = dialog.findComponent('chartContainerB');
    if (chartContainerB == null) throw '在“打开铺面”对话框中找不到 chartContainerB';

    var songMetadata:Map<String, SongMetadata> = [];
    var songChartData:Map<String, SongChartData> = [];

    var buttonContinue:Null<Button> = dialog.findComponent('dialogContinue', Button);
    if (buttonContinue == null) throw '在“打开铺面”对话框中找不到 dialogContinue 按钮';
    buttonContinue.onClick = function(_)
    {
      state.loadSong(songMetadata, songChartData);

      dialog.hideDialog(DialogButton.APPLY);
    }

    var onDropFileMetadataVariation:String->Label->String->Void;
    var onClickMetadataVariation:String->Label->UIEvent->Void;
    var onDropFileChartDataVariation:String->Label->String->Void;
    var onClickChartDataVariation:String->Label->UIEvent->Void;

    var constructVariationEntries:Array<String>->Void = function(variations:Array<String>)
    {
      // 清空铺面容器。
      while (chartContainerB.getComponentAt(0) != null)
      {
        chartContainerB.removeComponent(chartContainerB.getComponentAt(0));
      }

      // 构建 -chart.json 条目。
      var songDefaultChartDataEntry:Component = RuntimeComponentBuilder.fromAsset(CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_ENTRY_LAYOUT);
      var songDefaultChartDataEntryLabel:Null<Label> = songDefaultChartDataEntry.findComponent('chartEntryLabel', Label);
      if (songDefaultChartDataEntryLabel == null) throw '在“打开铺面”对话框中找不到 chartEntryLabel';
      #if FEATURE_FILE_DROP
      songDefaultChartDataEntryLabel.text = '拖放 <song>-chart.json 文件，或点击浏览。';
      #else
      songDefaultChartDataEntryLabel.text = '点击浏览以选择 <song>-chart.json 文件。';
      #end

      songDefaultChartDataEntry.onClick = onClickChartDataVariation.bind(Constants.DEFAULT_VARIATION).bind(songDefaultChartDataEntryLabel);
      state.addDropHandler({
        component: songDefaultChartDataEntry,
        handler: onDropFileChartDataVariation.bind(Constants.DEFAULT_VARIATION).bind(songDefaultChartDataEntryLabel)
      });
      chartContainerB.addComponent(songDefaultChartDataEntry);

      for (variation in variations)
      {
        // 构建 -metadata-<variation>.json 条目。
        var songVariationMetadataEntry:Component = RuntimeComponentBuilder.fromAsset(CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_ENTRY_LAYOUT);
        var songVariationMetadataEntryLabel:Null<Label> = songVariationMetadataEntry.findComponent('chartEntryLabel', Label);
        if (songVariationMetadataEntryLabel == null) throw '在“打开铺面”对话框中找不到 chartEntryLabel';
        #if FEATURE_FILE_DROP
        songVariationMetadataEntryLabel.text = '拖放 <song>-metadata-${variation}.json 文件，或点击浏览。';
        #else
        songVariationMetadataEntryLabel.text = '点击浏览以选择 <song>-metadata-${variation}.json 文件。';
        #end

        songVariationMetadataEntry.onMouseOver = function(_)
        {
          songVariationMetadataEntry.swapClass('upload-bg', 'upload-bg-hover');
          Cursor.cursorMode = Pointer;
        }
        songVariationMetadataEntry.onMouseOut = function(_)
        {
          songVariationMetadataEntry.swapClass('upload-bg-hover', 'upload-bg');
          Cursor.cursorMode = Default;
        }
        songVariationMetadataEntry.onClick = onClickMetadataVariation.bind(variation).bind(songVariationMetadataEntryLabel);
        #if FEATURE_FILE_DROP
        state.addDropHandler({
          component: songVariationMetadataEntry,
          handler: onDropFileMetadataVariation.bind(variation).bind(songVariationMetadataEntryLabel)
        });
        #end
        chartContainerB.addComponent(songVariationMetadataEntry);

        // 构建 -chart-<variation>.json 条目。
        var songVariationChartDataEntry:Component = RuntimeComponentBuilder.fromAsset(CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_ENTRY_LAYOUT);
        var songVariationChartDataEntryLabel:Null<Label> = songVariationChartDataEntry.findComponent('chartEntryLabel', Label);
        if (songVariationChartDataEntryLabel == null) throw '在“打开铺面”对话框中找不到 chartEntryLabel';
        #if FEATURE_FILE_DROP
        songVariationChartDataEntryLabel.text = '拖放 <song>-chart-${variation}.json 文件，或点击浏览。';
        #else
        songVariationChartDataEntryLabel.text = '点击浏览以选择 <song>-chart-${variation}.json 文件。';
        #end

        songVariationChartDataEntry.onMouseOver = function(_)
        {
          songVariationChartDataEntry.swapClass('upload-bg', 'upload-bg-hover');
          Cursor.cursorMode = Pointer;
        }
        songVariationChartDataEntry.onMouseOut = function(_)
        {
          songVariationChartDataEntry.swapClass('upload-bg-hover', 'upload-bg');
          Cursor.cursorMode = Default;
        }
        songVariationChartDataEntry.onClick = onClickChartDataVariation.bind(variation).bind(songVariationChartDataEntryLabel);
        #if FEATURE_FILE_DROP
        state.addDropHandler({
          component: songVariationChartDataEntry,
          handler: onDropFileChartDataVariation.bind(variation).bind(songVariationChartDataEntryLabel)
        });
        #end
        chartContainerB.addComponent(songVariationChartDataEntry);
      }
    }

    onDropFileMetadataVariation = function(variation:String, label:Label, pathStr:String)
    {
      var path:Path = new Path(pathStr);
      trace('拖放 JSON 文件 (${path})');

      var songMetadataTxt:String = FileUtil.readStringFromPath(path.toString());

      var songMetadataVersion:Null<Version> = VersionUtil.getVersionFromJSON(songMetadataTxt);
      if (songMetadataVersion == null)
      {
        // 告知用户加载未成功。
        state.error('失败', '无法解析元数据文件版本 (${path.file}.${path.ext})');
        return;
      }

      var songMetadataVariation:Null<SongMetadata> = SongRegistry.instance.parseEntryMetadataRawWithMigration(songMetadataTxt, path.toString(),
        songMetadataVersion);

      if (songMetadataVariation == null)
      {
        // 告知用户加载未成功。
        state.error('失败', '无法加载元数据文件 (${path.file}.${path.ext})');
        return;
      }

      songMetadata.set(variation, songMetadataVariation);

      // 告知用户加载成功。
      state.success('已加载元数据', '已加载元数据文件 (${path.file}.${path.ext})');

      #if FEATURE_FILE_DROP
      label.text = '元数据文件（拖放或点击浏览）\n已选文件：${path.file}.${path.ext}';
      #else
      label.text = '元数据文件（点击浏览）\n${path.file}.${path.ext}';
      #end

      if (variation == Constants.DEFAULT_VARIATION) constructVariationEntries(songMetadataVariation.playData.songVariations);
    };

    onClickMetadataVariation = function(variation:String, label:Label, _:UIEvent)
    {
      Dialogs.openBinaryFile('打开铺面 ($variation) 元数据', [{label: 'JSON 文件 (.json)', extension: 'json'}], function(selectedFile)
      {
        if (selectedFile != null && selectedFile.bytes != null)
        {
          trace('已选文件：' + selectedFile.name);

          var songMetadataTxt:String = selectedFile.bytes.toString();

          var songMetadataVersion:Null<Version> = VersionUtil.getVersionFromJSON(songMetadataTxt);
          if (songMetadataVersion == null)
          {
            // 告知用户加载未成功。
            state.error('失败', '无法解析元数据文件版本 (${selectedFile.name})');
            return;
          }

          var songMetadataVariation:Null<SongMetadata> = SongRegistry.instance.parseEntryMetadataRawWithMigration(songMetadataTxt, selectedFile.name,
            songMetadataVersion);

          if (songMetadataVariation != null)
          {
            songMetadata.set(variation, songMetadataVariation);

            // 告知用户加载成功。
            state.success('已加载元数据', '已加载元数据文件 (${selectedFile.name})');

            #if FEATURE_FILE_DROP
            label.text = '元数据文件（拖放或点击浏览）\n已选文件：${selectedFile.name}';
            #else
            label.text = '元数据文件（点击浏览）\n${selectedFile.name}';
            #end

            if (variation == Constants.DEFAULT_VARIATION) constructVariationEntries(songMetadataVariation.playData.songVariations);
          }
          else
          {
            // 告知用户加载未成功。
            state.error('失败', '加载元数据文件失败 (${selectedFile.name})');
          }
        }
      });
    }

    onDropFileChartDataVariation = function(variation:String, label:Label, pathStr:String)
    {
      var path:Path = new Path(pathStr);
      trace('拖放 JSON 文件 (${path})');

      var songChartDataTxt:String = FileUtil.readStringFromPath(path.toString());

      var songChartDataVersion:Null<Version> = VersionUtil.getVersionFromJSON(songChartDataTxt);
      if (songChartDataVersion == null)
      {
        // 告知用户加载未成功。
        state.error('失败', '无法解析铺面数据文件版本 (${path.file}.${path.ext})');
        return;
      }

      var songChartDataVariation:Null<SongChartData> = SongRegistry.instance.parseEntryChartDataRawWithMigration(songChartDataTxt, path.toString(),
        songChartDataVersion);

      if (songChartDataVariation != null)
      {
        songChartData.set(variation, songChartDataVariation);
        state.notePreviewDirty = true;
        state.notePreviewViewportBoundsDirty = true;
        state.noteDisplayDirty = true;

        // 告知用户加载成功。
        state.success('已加载铺面数据', '已加载铺面数据文件 (${path.file}.${path.ext})');

        #if FEATURE_FILE_DROP
        label.text = '铺面数据文件（拖放或点击浏览）\n已选文件：${path.file}.${path.ext}';
        #else
        label.text = '铺面数据文件（点击浏览）\n${path.file}.${path.ext}';
        #end
      }
      else
      {
        // 告知用户加载未成功。
        state.error('失败', '加载铺面数据文件失败 (${path.file}.${path.ext})');
      }
    };

    onClickChartDataVariation = function(variation:String, label:Label, _:UIEvent)
    {
      Dialogs.openBinaryFile('打开铺面 ($variation) 数据', [{label: 'JSON 文件 (.json)', extension: 'json'}], function(selectedFile)
      {
        if (selectedFile != null && selectedFile.bytes != null)
        {
          trace('已选文件：' + selectedFile.name);

          var songChartDataTxt:String = selectedFile.bytes.toString();

          var songChartDataVersion:Null<Version> = VersionUtil.getVersionFromJSON(songChartDataTxt);
          if (songChartDataVersion == null)
          {
            // 告知用户加载未成功。
            state.error('失败', '无法解析铺面数据文件版本 (${selectedFile.name})');
            return;
          }

          var songChartDataVariation:Null<SongChartData> = SongRegistry.instance.parseEntryChartDataRawWithMigration(songChartDataTxt, selectedFile.name,
            songChartDataVersion);

          if (songChartDataVariation != null)
          {
            songChartData.set(variation, songChartDataVariation);
            state.notePreviewDirty = true;
            state.notePreviewViewportBoundsDirty = true;
            state.noteDisplayDirty = true;

            // 告知用户加载成功。
            state.success('已加载铺面数据', '已加载铺面数据文件 (${selectedFile.name})');

            #if FEATURE_FILE_DROP
            label.text = '铺面数据文件（拖放或点击浏览）\n已选文件：${selectedFile.name}';
            #else
            label.text = '铺面数据文件（点击浏览）\n${selectedFile.name}';
            #end
          }
        }
      });
    }

    var metadataEntry:Component = RuntimeComponentBuilder.fromAsset(CHART_EDITOR_DIALOG_OPEN_CHART_PARTS_ENTRY_LAYOUT);
    var metadataEntryLabel:Null<Label> = metadataEntry.findComponent('chartEntryLabel', Label);
    if (metadataEntryLabel == null) throw '在“打开铺面”对话框中找不到 chartEntryLabel';

    #if FEATURE_FILE_DROP
    metadataEntryLabel.text = '拖放 <song>-metadata.json 文件，或点击浏览。';
    #else
    metadataEntryLabel.text = '点击浏览以选择 <song>-metadata.json 文件。';
    #end

    metadataEntry.onClick = onClickMetadataVariation.bind(Constants.DEFAULT_VARIATION).bind(metadataEntryLabel);
    state.addDropHandler({component: metadataEntry, handler: onDropFileMetadataVariation.bind(Constants.DEFAULT_VARIATION).bind(metadataEntryLabel)});
    metadataEntry.onMouseOver = function(_event)
    {
      metadataEntry.swapClass('upload-bg', 'upload-bg-hover');
      Cursor.cursorMode = Pointer;
    }
    metadataEntry.onMouseOut = function(_)
    {
      metadataEntry.swapClass('upload-bg-hover', 'upload-bg');
      Cursor.cursorMode = Default;
    }

    chartContainerA.addComponent(metadataEntry);

    return dialog;
  }

  /**
   * 构建并打开一个对话框，用户可以从现有文件格式导入铺面。
   * @param state 当前铺面编辑器状态。
   * @param format 要导入的格式。
   * @param closable
   * @return Dialog
   */
  public static function openImportChartDialog(state:ChartEditorState, format:String, closable:Bool = true):Null<Dialog>
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_IMPORT_CHART_LAYOUT, true, closable);
    if (dialog == null) return null;

    var prettyFormat:String = switch (format)
    {
      case 'legacy': 'FNF 旧版';
      case 'stepmania': 'StepMania';
      case 'osumania': 'osu!Mania';
      default: '未知';
    }

    var fileFilter = switch (format)
    {
      case 'legacy':
        [{label: 'JSON 数据文件 (.json)', extension: 'json'}];
      case 'stepmania':
        [{label: 'StepMania 文件 (.sm)', extension: 'sm'}];
      case 'osumania':
        [{label: 'OSU! 谱面文件 (.osu)', extension: 'osu'}];
      default: null;
    }

    var fileExt:String = switch (format)
    {
      case 'osumania':
        "osu";
      case 'stepmania':
        "sm";
      default: "json";
    }

    var fileFilterLabel:String = switch (fileExt)
    {
      case 'json':
        'JSON 数据文件';
      case 'sm':
        'StepMania 文件';
      case 'osu':
        'osu! 谱面文件';
      default: "未知文件类型";
    };
    fileFilterLabel += ' (.$fileExt)';

    dialog.title = '导入铺面 - ${prettyFormat}';

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“导入铺面”对话框中找不到 dialogCancel 按钮';

    var importExtLabel:Null<Label> = dialog.findComponent('importLabel', Label);

    if (importExtLabel != null)
    {
      #if FEATURE_FILE_DROP
      importExtLabel.text = '拖放 chart.$fileExt 文件，或点击浏览。';
      #else
      importExtLabel.text = '点击浏览以选择 chart.$fileExt 文件。';
      #end
    }

    state.isHaxeUIDialogOpen = true;
    buttonCancel.onClick = function(_)
    {
      state.isHaxeUIDialogOpen = false;
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var importBox:Null<Box> = dialog.findComponent('importBox', Box);
    if (importBox == null) throw '在“导入铺面”对话框中找不到 importBox';

    importBox.onMouseOver = function(_)
    {
      importBox.swapClass('upload-bg', 'upload-bg-hover');
      Cursor.cursorMode = Pointer;
    }
    importBox.onMouseOut = function(_)
    {
      importBox.swapClass('upload-bg-hover', 'upload-bg');
      Cursor.cursorMode = Default;
    }

    var onDropFile:String->Void;

    var onFileSelected:String->String->Void = (pathStr:String, content:String) ->
    {
      var path:Path = new Path(pathStr ?? "");
      trace('已选文件：' + path.toString());

      var songMetadata:Null<SongMetadata> = null;
      var songChartData:Null<SongChartData> = null;

      if (path.ext != fileExt)
      {
        state.error('失败', '给定文件扩展名 ".${path.ext}" 不是请求的扩展名 ".$fileExt"');
        return;
      }

      var loadedText = '';
      switch (format)
      {
        case 'legacy':
          var fnfLegacyData:Null<FNFLegacyData> = FNFLegacyImporter.parseLegacyDataRaw(content, path.toString());

          if (fnfLegacyData == null)
          {
            state.error('失败', '解析 FNF 铺面文件失败 (${path.file}.${path.ext})');
            return;
          }

          songMetadata = FNFLegacyImporter.migrateMetadata(fnfLegacyData);
          songChartData = FNFLegacyImporter.migrateChartData(fnfLegacyData);

          loadedText = '已加载铺面文件';
        case 'stepmania':
          var stepmaniaData:Null<StepManiaData> = StepManiaImporter.parseStepManiaFile(content);

          if (stepmaniaData == null)
          {
            state.error('失败', '解析 StepMania 步进文件失败 (${path.file}.${path.ext})');
            return;
          }

          songMetadata = StepManiaImporter.migrateChartMetadata(stepmaniaData);
          songChartData = StepManiaImporter.migrateChartData(stepmaniaData);

          loadedText = '已加载步进文件';

        case 'osumania':
          var osuManiaData:Null<OsuManiaData> = OsuManiaImporter.parseOsuFile(content);

          if (osuManiaData == null)
          {
            state.error('失败', '解析 osu!Mania 谱面文件失败 (${path.file}.${path.ext})');
            return;
          }
          else if (osuManiaData.General.Mode != 3)
          {
            var modes = ["osu!", "osu!taiko", "osu!catch"];
            state.error('失败', '这不是 osu!mania 谱面！\n给定谱面似乎是 ${modes[osuManiaData.General.Mode]} 谱面 (${path.file}.${path.ext})');
            return;
          }

          songMetadata = OsuManiaImporter.migrateMetadata(osuManiaData);
          songChartData = OsuManiaImporter.migrateChartData(osuManiaData);

          loadedText = '已加载谱面文件';
      }

      if (songMetadata == null || songMetadata == null)
      {
        state.error('失败', '加载歌曲失败 (${path.file}.${path.ext})');
        return;
      }
      state.loadSong([Constants.DEFAULT_VARIATION => songMetadata], [Constants.DEFAULT_VARIATION => songChartData]);

      dialog.hideDialog(DialogButton.APPLY);
      state.success('成功', '$loadedText (${path.file}.${path.ext})');
    };

    importBox.onClick = function(_)
    {
      // TODO / BUG: Mac finder 对话框的文件过滤不起作用，因此我们暂时不使用。
      Dialogs.openBinaryFile('导入铺面 - ${prettyFormat}', fileFilter ?? [], function(selectedFile:SelectedFileInfo)
      {
        if (selectedFile != null && selectedFile.bytes != null)
        {
          @:nullSafety(Off)
          onFileSelected(selectedFile.fullPath, selectedFile.bytes.toString());
        }
      });
    }

    onDropFile = function(pathStr:String)
    {
      var selectedFileText:String = FileUtil.readStringFromPath(pathStr);
      onFileSelected(pathStr, selectedFileText);
    };

    state.addDropHandler({component: importBox, handler: onDropFile});

    return dialog;
  }

  /**
   * 构建并打开一个显示用户指南的对话框，提供如何使用铺面编辑器的指导和帮助。
   *
   * @param state 当前铺面编辑器状态。
   * @return 已打开的对话框。
   */
  public static function openUserGuideDialog(state:ChartEditorState):Null<Dialog>
  {
    return openDialog(state, CHART_EDITOR_DIALOG_USER_GUIDE_LAYOUT, true, true);
  }

  /**
   * 构建并打开一个对话框，用户可以为歌曲添加新变体。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  public static function openAddVariationDialog(state:ChartEditorState, closable:Bool = true):Dialog
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_ADD_VARIATION_LAYOUT, true, false);
    if (dialog == null) throw '找不到“添加变体”对话框';

    var variationForm:Null<Form> = dialog.findComponent('variationForm', Form);
    if (variationForm == null) throw '在“添加变体”对话框中找不到 variationForm 表单';

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“添加变体”对话框中找不到 dialogCancel 按钮';
    buttonCancel.onClick = function(_)
    {
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var buttonAdd:Null<Button> = dialog.findComponent('dialogAdd', Button);
    if (buttonAdd == null) throw '在“添加变体”对话框中找不到 dialogAdd 按钮';
    buttonAdd.onClick = function(_)
    {
      // 在调用 onSubmit 回调之前进行验证。
      variationForm.submit();
    }

    var dialogSongName:Null<TextField> = dialog.findComponent('dialogSongName', TextField);
    if (dialogSongName == null) throw '在“添加变体”对话框中找不到 dialogSongName 文本字段';
    dialogSongName.value = state.currentSongMetadata.songName;

    var dialogSongArtist:Null<TextField> = dialog.findComponent('dialogSongArtist', TextField);
    if (dialogSongArtist == null) throw '在“添加变体”对话框中找不到 dialogSongArtist 文本字段';
    dialogSongArtist.value = state.currentSongMetadata.artist;

    var dialogSongCharter:Null<TextField> = dialog.findComponent('dialogSongCharter', TextField);
    if (dialogSongCharter == null) throw '在“添加变体”对话框中找不到 dialogSongCharter 文本字段';
    dialogSongCharter.value = state.currentSongMetadata.charter;

    var dialogStage:Null<DropDown> = dialog.findComponent('dialogStage', DropDown);
    if (dialogStage == null) throw '在“添加变体”对话框中找不到 dialogStage 下拉框';
    var startingValueStage = ChartEditorDropdowns.populateDropdownWithStages(dialogStage, state.currentSongMetadata.playData.stage);
    dialogStage.value = startingValueStage;

    var dialogNoteStyle:Null<DropDown> = dialog.findComponent('dialogNoteStyle', DropDown);
    if (dialogNoteStyle == null) throw '在“添加变体”对话框中找不到 dialogNoteStyle 下拉框';
    var startingValueNoteStyle = ChartEditorDropdowns.populateDropdownWithNoteStyles(dialogNoteStyle, state.currentSongMetadata.playData.noteStyle);
    dialogNoteStyle.value = startingValueNoteStyle;

    var dialogCharacterPlayer:Null<DropDown> = dialog.findComponent('dialogCharacterPlayer', DropDown);
    if (dialogCharacterPlayer == null) throw '在“添加变体”对话框中找不到 dialogCharacterPlayer 下拉框';
    dialogCharacterPlayer.value = ChartEditorDropdowns.populateDropdownWithCharacters(dialogCharacterPlayer, CharacterType.BF,
      state.currentSongMetadata.playData.characters.player);

    var dialogCharacterOpponent:Null<DropDown> = dialog.findComponent('dialogCharacterOpponent', DropDown);
    if (dialogCharacterOpponent == null) throw '在“添加变体”对话框中找不到 dialogCharacterOpponent 下拉框';
    dialogCharacterOpponent.value = ChartEditorDropdowns.populateDropdownWithCharacters(dialogCharacterOpponent, CharacterType.DAD,
      state.currentSongMetadata.playData.characters.opponent);

    var dialogCharacterGirlfriend:Null<DropDown> = dialog.findComponent('dialogCharacterGirlfriend', DropDown);
    if (dialogCharacterGirlfriend == null) throw '在“添加变体”对话框中找不到 dialogCharacterGirlfriend 下拉框';
    dialogCharacterGirlfriend.value = ChartEditorDropdowns.populateDropdownWithCharacters(dialogCharacterGirlfriend, CharacterType.GF,
      state.currentSongMetadata.playData.characters.girlfriend);

    var dialogBPM:Null<NumberStepper> = dialog.findComponent('dialogBPM', NumberStepper);
    if (dialogBPM == null) throw '在“添加变体”对话框中找不到 dialogBPM 数字步进器';
    var currentStartingBPM:Float = state.currentSongMetadata.timeChanges[0].bpm;
    dialogBPM.value = currentStartingBPM;

    // 如果所有验证器都通过，则调用此回调。

    state.isHaxeUIDialogOpen = true;
    variationForm.onSubmit = function(_)
    {
      state.isHaxeUIDialogOpen = false;
      trace('“添加变体”对话框已提交，验证成功！');

      var dialogVariationName:Null<TextField> = dialog.findComponent('dialogVariationName', TextField);
      if (dialogVariationName == null) throw '在“添加变体”对话框中找不到 dialogVariationName 文本字段';

      var pendingVariation:SongMetadata = new SongMetadata(dialogSongName.text, dialogSongArtist.text, dialogSongCharter.text,
        dialogVariationName.text.toLowerCase());

      pendingVariation.playData.stage = dialogStage.value.id;
      pendingVariation.playData.noteStyle = dialogNoteStyle.value.id;
      pendingVariation.timeChanges[0].bpm = dialogBPM.value;

      state.songMetadata.set(pendingVariation.variation, pendingVariation);
      state.refreshPlayDataVariations();
      state.difficultySelectDirty = true; // 强制难度工具箱更新。

      // 由于尚未切换到新变体，不更新指挥。

      state.success('添加变体', '已添加新变体 "${pendingVariation.variation}"');

      dialog.hideDialog(DialogButton.APPLY);
    }

    return dialog;
  }

  /**
   * 构建并打开一个对话框，用户可以为歌曲添加新难度。
   * @param state 当前铺面编辑器状态。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  public static function openAddDifficultyDialog(state:ChartEditorState, closable:Bool = true):Dialog
  {
    var dialog:Null<Dialog> = openDialog(state, CHART_EDITOR_DIALOG_ADD_DIFFICULTY_LAYOUT, true, false);
    if (dialog == null) throw '找不到“添加难度”对话框';

    var difficultyForm:Null<Form> = dialog.findComponent('difficultyForm', Form);
    if (difficultyForm == null) throw '在“添加难度”对话框中找不到 difficultyForm 表单';

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“添加难度”对话框中找不到 dialogCancel 按钮';
    buttonCancel.onClick = function(_)
    {
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var buttonAdd:Null<Button> = dialog.findComponent('dialogAdd', Button);
    if (buttonAdd == null) throw '在“添加难度”对话框中找不到 dialogAdd 按钮';
    buttonAdd.onClick = function(_)
    {
      // 在调用 onSubmit 回调之前进行验证。
      difficultyForm.submit();
    }

    var dialogVariation:Null<DropDown> = dialog.findComponent('dialogVariation', DropDown);
    if (dialogVariation == null) throw '在“添加变体”对话框中找不到 dialogVariation 下拉框';
    dialogVariation.value = ChartEditorDropdowns.populateDropdownWithVariations(dialogVariation, state, true);

    var labelScrollSpeed:Null<Label> = dialog.findComponent('labelScrollSpeed', Label);
    if (labelScrollSpeed == null) throw '找不到 labelScrollSpeed 组件。';

    var inputScrollSpeed:Null<Slider> = dialog.findComponent('inputScrollSpeed', Slider);
    if (inputScrollSpeed == null) throw '找不到 inputScrollSpeed 组件。';
    inputScrollSpeed.onChange = function(event:UIEvent)
    {
      labelScrollSpeed.text = '滚动速度：${inputScrollSpeed.value}x';
    };
    inputScrollSpeed.value = state.currentSongChartScrollSpeed;
    labelScrollSpeed.text = '滚动速度：${inputScrollSpeed.value}x';

    difficultyForm.onSubmit = function(_)
    {
      trace('“添加难度”对话框已提交，验证成功！');

      var dialogDifficultyName:Null<TextField> = dialog.findComponent('dialogDifficultyName', TextField);
      if (dialogDifficultyName == null) throw '在“添加难度”对话框中找不到 dialogDifficultyName 文本字段';

      state.createDifficulty(dialogVariation.value.id, dialogDifficultyName.text.toLowerCase(), inputScrollSpeed.value ?? 1.0);

      state.success('添加难度', '已添加新难度 "${dialogDifficultyName.text.toLowerCase()}"');

      dialog.hideDialog(DialogButton.APPLY);
    }

    return dialog;
  }

  /**
   * 构建并打开一个对话框，用户可以为歌曲复制现有难度。
   * @param state 当前铺面编辑器状态。
   * @param deleteOriginal 是否在复制后删除原始难度。
   *                       这实际上将复制转变为移动。
   * @param closable 用户是否可以关闭该对话框。
   * @return 已打开的对话框。
   */
  public static function openCloneDifficultyDialog(state:ChartEditorState, deleteOriginal:Bool, closable:Bool = true):Dialog
  {
    var layout = deleteOriginal ? CHART_EDITOR_DIALOG_MOVE_DIFFICULTY_LAYOUT : CHART_EDITOR_DIALOG_CLONE_DIFFICULTY_LAYOUT;
    var dialog:Null<Dialog> = openDialog(state, layout, true, false);
    if (dialog == null) throw '找不到“克隆/移动难度”对话框';

    var difficultyForm:Null<Form> = dialog.findComponent('difficultyForm', Form);
    if (difficultyForm == null) throw '在“克隆难度”对话框中找不到 difficultyForm 表单';

    var buttonCancel:Null<Button> = dialog.findComponent('dialogCancel', Button);
    if (buttonCancel == null) throw '在“克隆难度”对话框中找不到 dialogCancel 按钮';
    buttonCancel.onClick = function(_)
    {
      dialog.hideDialog(DialogButton.CANCEL);
    }

    var dialogClone:Null<Button> = dialog.findComponent('dialogClone', Button);
    if (dialogClone == null) throw '在“克隆难度”对话框中找不到 dialogClone 按钮';
    dialogClone.onClick = function(_)
    {
      // 在调用 onSubmit 回调之前进行验证。
      difficultyForm.submit();
    }

    var dialogVariation:Null<DropDown> = dialog.findComponent('dialogVariation', DropDown);
    if (dialogVariation == null) throw '在“克隆变体”对话框中找不到 dialogVariation 下拉框';
    dialogVariation.value = ChartEditorDropdowns.populateDropdownWithVariations(dialogVariation, state, true);

    var labelScrollSpeed:Null<Label> = dialog.findComponent('labelScrollSpeed', Label);
    if (labelScrollSpeed == null) throw '找不到 labelScrollSpeed 组件。';

    var inputScrollSpeed:Null<Slider> = dialog.findComponent('inputScrollSpeed', Slider);
    if (inputScrollSpeed == null) throw '找不到 inputScrollSpeed 组件。';
    inputScrollSpeed.onChange = function(event:UIEvent)
    {
      labelScrollSpeed.text = '滚动速度：${inputScrollSpeed.value}x';
    };
    inputScrollSpeed.value = state.currentSongChartScrollSpeed;
    labelScrollSpeed.text = '滚动速度：${inputScrollSpeed.value}x';

    difficultyForm.onSubmit = function(_)
    {
      trace('“克隆难度”对话框已提交，验证成功！');

      var dialogDifficultyName:Null<TextField> = dialog.findComponent('dialogDifficultyName', TextField);
      if (dialogDifficultyName == null) throw '在“添加难度”对话框中找不到 dialogDifficultyName 文本字段';

      var variationToClone:String = state.selectedVariation;
      var difficultyToClone:String = state.selectedDifficulty;
      var targetVariation:String = dialogVariation.value.id;
      var targetDifficulty:String = dialogDifficultyName.text.toLowerCase();

      state.cloneDifficulty(variationToClone, difficultyToClone, targetVariation, targetDifficulty, inputScrollSpeed.value ?? 1.0);

      if (deleteOriginal)
      {
        state.removeDifficulty(variationToClone, difficultyToClone);
        state.selectedDifficulty = targetDifficulty;
        state.selectedVariation = targetVariation;

        state.refreshToolbox(ChartEditorState.CHART_EDITOR_TOOLBOX_METADATA_LAYOUT);
        state.refreshToolbox(ChartEditorState.CHART_EDITOR_TOOLBOX_DIFFICULTY_LAYOUT);

        state.success('移动难度', '已将难度 "$difficultyToClone" 移动到 "${dialogDifficultyName.text.toLowerCase()}"');
      }
      else
      {
        state.success('克隆难度', '已将难度 "$difficultyToClone" 克隆到 "${dialogDifficultyName.text.toLowerCase()}"');
      }

      dialog.hideDialog(DialogButton.APPLY);
    }

    return dialog;
  }

  /**
   * 构建并打开一个对话框，让用户确认是否在未保存更改的情况下离开铺面编辑器。
   * @param state 当前铺面编辑器状态。
   * @return 已打开的对话框。
   */
  public static function openLeaveConfirmationDialog(state:ChartEditorState):Dialog
  {
    var dialog:Null<Dialog> = Dialogs.messageBox("你要在不保存的情况下离开编辑器吗？\n\n你确认吗", "退出编辑器", MessageBoxType.TYPE_YESNO, true, function(button:DialogButton)
    {
      state.isHaxeUIDialogOpen = false;
      if (button == DialogButton.YES)
      {
        state.quitChartEditor();
      }
    });

    dialog.destroyOnClose = true;
    state.isHaxeUIDialogOpen = true;

    dialog.onDialogClosed = function(event:UIEvent)
    {
      state.isHaxeUIDialogOpen = false;
    };

    dialog.zIndex = 1000;

    return dialog;
  }

  /**
   * 从给定布局路径构建并打开一个对话框。
   * @param modal 使背景在对话框打开时不可交互。
   * @param closable 隐藏对话框的关闭按钮，防止用户在不与对话框交互的情况下关闭它。
   */
  static function openDialog(state:ChartEditorState, key:String, modal:Bool = true, closable:Bool = true):Null<Dialog>
  {
    var dialog:Null<Dialog> = cast RuntimeComponentBuilder.fromAsset(key);
    if (dialog == null) return null;

    dialog.destroyOnClose = true;
    dialog.closable = closable;
    dialog.showDialog(modal);

    state.isHaxeUIDialogOpen = true;
    dialog.onDialogClosed = function(event:UIEvent)
    {
      state.isHaxeUIDialogOpen = false;
    };

    dialog.zIndex = 1000;

    return dialog;
  }

  // ===============
  //  拖放处理程序
  // ===============
  static var dropHandlers:Array<DialogDropTarget> = [];

  /**
   * 为组件添加文件拖放回调。
   *
   * 在 OS X 上，不能拖放到应用程序窗口，只能拖放到应用图标（运行时的 Dock 中或硬盘上的图标），
   * 因此必须禁用此功能并相应更新 UI。
   */
  public static function addDropHandler(state:ChartEditorState, dropTarget:DialogDropTarget):Void
  {
    #if desktop
    if (!FlxG.stage.window.onDropFile.has(onDropFile)) FlxG.stage.window.onDropFile.add(onDropFile);

    dropHandlers.push(dropTarget);
    #else
    trace('此平台未实现 addDropHandler');
    #end
  }

  /**
   * 移除组件上的文件拖放回调。
   */
  public static function removeDropHandler(state:ChartEditorState, dropTarget:DialogDropTarget):Void
  {
    #if desktop
    dropHandlers.remove(dropTarget);
    #end
  }

  /**
   * 清除所有拖放处理程序，包括核心处理程序。
   * 仅在完全离开铺面编辑器时调用。
   */
  public static function clearDropHandlers(state:ChartEditorState):Void
  {
    #if desktop
    dropHandlers = [];
    FlxG.stage.window.onDropFile.remove(onDropFile);
    #end
  }

  static final EPSILON:Float = 0.01;

  static function onDropFile(path:String, state:String, x:Float, y:Float):Void
  {
    // 极短计时器等待鼠标位置更新
    new FlxTimer().start(EPSILON, function(_)
    {
      for (handler in dropHandlers)
      {
        if (handler.component.hitTest(FlxG.mouse.viewX, FlxG.mouse.viewY))
        {
          handler.handler(path);
          return;
        }
      }
    });
  }
}
#end
