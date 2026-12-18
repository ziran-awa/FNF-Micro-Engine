package funkin.ui.debug.charting.dialogs;

#if FEATURE_CHART_EDITOR
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.importer.FNFLegacyImporter;
import funkin.data.song.importer.FNFLegacyData.PsychChartEvent;
import funkin.data.song.importer.PsychChartIO;
import funkin.modding.PsychModHandler;
import funkin.ui.debug.charting.ChartEditorState;
import funkin.ui.debug.charting.dialogs.ChartEditorBaseDialog.DialogParams;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import haxe.io.Path;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.components.TextArea;
import haxe.ui.containers.dialogs.Dialog.DialogButton;

/**
 * 直接查看/编辑 Psych 的 `events.json`。
 *
 * ## 为什么需要这个
 *
 * source-p 的工具箱里有个「Save Events...」按钮，能把事件单独导出成 `events.json`。
 * 但很多时候作者要做的反方向的事：**这个文件已经存在，我想手改一条 value2，
 * 或者删掉一整条 modchart 事件**。在事件工具箱里逐个选中、改下拉、改输入框，
 * 比直接编辑 JSON 慢得多，尤其是事件有几十条的时候。
 *
 * ## 写回的安全措施
 *
 * 1. 写盘前先校验 JSON 能解析、事件段形状对（不会写进一个坏文件）；
 * 2. 写盘时保留原文件的 `.bak`（`FileWriteMode.Force` + 手动备份，和 `PsychChartIO` 一致）；
 * 3. 只有写成功才刷新时间轴 —— 解析失败时文本留在框里，作者的改动不丢。
 *
 * ## 注意：这是**共享** events.json
 *
 * Psych 的 `events.json` 是歌目录级的，所有难度共用。所以它和「当前难度」无关，
 * 改了以后四个难度的时间轴都会跟着变（和运行时行为一致）。
 */
@:build(haxe.ui.ComponentBuilder.build("assets/exclude/data/ui/chart-editor/dialogs/psych-events-json.xml"))
@:access(funkin.ui.debug.charting.ChartEditorState)
class ChartEditorPsychEventsJsonDialog extends ChartEditorBaseDialog
{
  var dialogJsonPath:Label;
  var dialogJsonHint:Label;
  var dialogJsonText:TextArea;
  var dialogJsonStatus:Label;
  var dialogJsonReload:Button;
  var dialogJsonCancel:Button;
  var dialogJsonApply:Button;

  /** 实际要读写的 `events.json` 绝对路径。 */
  var eventsPath:Null<String> = null;

  /** 谱面路径（找共享事件文件用）。 */
  var chartPath:Null<String> = null;

  /**
   * 参数名带 `2` 后缀是有意的：HaxeUI 的 `@:build(ComponentBuilder)` 会按构造函数
   * 参数名生成 `_constructorParam_<名字>` 字段，而基类的参数就叫 `state` / `params`。
   * 同名会在子类重复定义字段 —— 编译报 `Redefinition of variable _constructorParam_params`。
   * 本目录其它对话框（About / Welcome）也都是这么写的。
   */
  public function new(state2:ChartEditorState, params2:DialogParams)
  {
    super(state2, params2);

    resolvePaths();

    dialogJsonCancel.onClick = _ -> hideDialog(DialogButton.CANCEL);
    dialogJsonReload.onClick = _ -> loadFromDisk();
    dialogJsonApply.onClick = _ -> applyAndClose();

    loadFromDisk();
  }

  /**
   * 找到要编辑的文件。
   *
   * 优先用「已经存在的共享 events.json」（和运行时读的是同一份），
   * 没有就退到谱面同级的 `events.json` —— 让作者能从零创建一份共享事件文件。
   */
  function resolvePaths():Void
  {
    final source = chartEditorState.psychChartSource;

    if (source != null && source.charts != null && source.charts.length > 0 && source.charts[0] != null)
    {
      chartPath = source.charts[0].path;
      eventsPath = PsychChartIO.findSharedEventsFile(chartPath);

      if (eventsPath == null)
      {
        final songDir:String = Path.join([Path.directory(chartPath), '..']);
        eventsPath = Path.join([songDir, 'events.json']);
      }
    }
    else
    {
      eventsPath = null;
    }

    if (dialogJsonPath != null)
    {
      dialogJsonPath.text = eventsPath == null
        ? '当前不是从 Psych 模组打开的谱面 —— 没有可编辑的 events.json。'
        : '文件：$eventsPath';
    }

    if (dialogJsonApply != null) dialogJsonApply.disabled = (eventsPath == null);
    if (dialogJsonReload != null) dialogJsonReload.disabled = (eventsPath == null);
  }

  function loadFromDisk():Void
  {
    if (eventsPath == null) return;

    if (!FileUtil.fileExists(eventsPath))
    {
      // 还没有这份文件：给一个可直接改的模板，别让作者对着空框猜格式。
      dialogJsonText.text = '{\n  "song": "${chartEditorState.psychChartSource?.name ?? "song"}",\n  "events": [],\n  "format": "psych_v1"\n}';
      setStatus('文件还不存在，点「写入并重载」会新建它。', ChartUiThemeHint.NORMAL);
      return;
    }

    try
    {
      dialogJsonText.text = FileUtil.readStringFromPath(eventsPath);
      setStatus('已读取。', ChartUiThemeHint.NORMAL);
    }
    catch (e:Dynamic)
    {
      setStatus('读取失败：$e', ChartUiThemeHint.ERROR);
    }
  }

  function applyAndClose():Void
  {
    if (eventsPath == null) return;

    final raw:String = dialogJsonText.text;

    // ★ 先校验再写盘。JSON 坏了就什么都别动，作者的改动还留在框里。
    final parsed:Dynamic = try
    {
      haxe.Json.parse(raw);
    }
    catch (e:Dynamic)
    {
      setStatus('JSON 语法错误：$e', ChartUiThemeHint.ERROR);
      return;
    }

    // 和 `PsychModHandler.parseEventsFile()` 同一套形状规则：
    // 既认顶层 `{"events": [...]}`，也认 `{"song": {"events": [...]}}`（Psych 0.6+ 的包裹格式）。
    // 只认顶层的话，作者把一份包裹格式的文件粘进来就会被误判成「缺少 events 数组」。
    final songField:Dynamic = Reflect.field(parsed, 'song');
    final eventHolder:Dynamic = (songField != null && Reflect.isObject(songField) && !Std.isOfType(songField, String))
      ? songField
      : parsed;
    final rawEvents:Dynamic = Reflect.field(eventHolder, 'events');

    if (rawEvents == null || !Std.isOfType(rawEvents, Array))
    {
      setStatus('缺少 events 数组（顶层或 song 段里要有 "events": [...]）。', ChartUiThemeHint.ERROR);
      return;
    }

    // ★ 复用运行时的解析器：它同时认 Psych 标准形状、少包一层的手改写法、
    // V-Slice `{"t","e","v"}` 和 Codename `{"name","time","params"}`。
    //
    // 之前这里自己抄了一份只认 Psych 形状的转换，结果 V-Slice 文件会被误判成
    // 「形状错误」—— 两份逻辑一旦漂移，编辑器和运行时看到的就是两套事件。
    // 抽出来的 `parseEventArray()` 接收**数组**，所以能在写盘前先校验，
    // 不需要像 `parseEventsFile()` 那样先读文件。
    final parsedEvents:Array<PsychChartEvent> = PsychModHandler.parseEventArray(cast rawEvents);

    final events:Array<SongEventData> = FNFLegacyImporter.convertPsychEvents(parsedEvents);

    try
    {
      // 保留原文件的备份，和 PsychChartIO 的写盘路径一致。
      if (FileUtil.fileExists(eventsPath) && !FileUtil.fileExists(eventsPath + '.bak'))
      {
        FileUtil.writeStringToPath(eventsPath + '.bak', FileUtil.readStringFromPath(eventsPath), FileWriteMode.Force);
      }

      FileUtil.writeStringToPath(eventsPath, raw, FileWriteMode.Force);

      // 只替换事件，其它编辑状态（当前难度、播放头、撤销栈）一律不动。
      chartEditorState.currentSongChartData.events = events;
      chartEditorState.noteDisplayDirty = true;
      chartEditorState.notePreviewDirty = true;
      chartEditorState.saveDataDirty = true;

      chartEditorState.success('事件已更新', '已写入 $eventsPath，共 ${events.length} 条事件。');
      hideDialog(DialogButton.APPLY);
    }
    catch (e:Dynamic)
    {
      setStatus('写入失败：$e', ChartUiThemeHint.ERROR);
    }
  }

  /** 静态工厂，和本目录其它对话框一致。 */
  public static function build(chartEditorState:ChartEditorState, ?modal:Bool = true):ChartEditorPsychEventsJsonDialog
  {
    final dialog = new ChartEditorPsychEventsJsonDialog(chartEditorState, {closable: true, modal: modal});
    dialog.showDialog(modal ?? true);
    return dialog;
  }

  function setStatus(text:String, kind:Int):Void
  {
    dialogJsonStatus.text = text;
  }
}

/** 状态标签的配色提示（这里只用文字，颜色留给主题统一处理）。 */
private enum abstract ChartUiThemeHint(Int) from Int to Int
{
  var NORMAL = 0;
  var ERROR = 1;
}
#end
