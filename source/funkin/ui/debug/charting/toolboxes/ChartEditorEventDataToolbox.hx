package funkin.ui.debug.charting.toolboxes;

#if FEATURE_CHART_EDITOR
import funkin.play.event.SongEventHelper;
import funkin.data.event.SongEventSchema;
import funkin.data.song.SongData.SongEventData;
import funkin.ui.debug.charting.commands.SetItemSelectionCommand;
import funkin.ui.debug.charting.util.ChartEditorDropdowns;
import haxe.ui.components.Button;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.NumberStepper;
import haxe.ui.core.Component;
import funkin.data.event.SongEventRegistry;
import funkin.modding.psych.PsychEventCatalog;
import haxe.ui.components.TextField;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.containers.Frame;
import haxe.ui.events.UIEvent;
import haxe.ui.focus.FocusManager;
import haxe.ui.data.ArrayDataSource;
import haxe.ui.containers.Grid;
import haxe.ui.components.Image;
import haxe.ui.backend.ImageData;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.geom.Rectangle;
import openfl.geom.Point;
import flixel.util.FlxTimer;
import flixel.tweens.FlxEase;
import flixel.FlxG;

/**
 * The toolbox which allows modifying information like Song Title, Scroll Speed, Characters/Stages, and starting BPM.
 */
@:access(funkin.ui.debug.charting.ChartEditorState)
@:build(haxe.ui.ComponentBuilder.build("assets/exclude/data/ui/chart-editor/toolboxes/event-data.xml"))
class ChartEditorEventDataToolbox extends ChartEditorBaseToolbox
{
  var toolboxEventsEventKind:DropDown;
  var toolboxEventsDataFrame:Frame;
  var toolboxEventsDataBox:VBox;

  /** 事件说明（内置简述 / 模组 `custom_events/<名字>.txt`）。见 `updateEventDescription()`。 */
  var toolboxEventsDescription:Label;

  /**
   * Psych 事件的快速编辑一行（值 1 / 值 2 + 同点事件切换 + 写入所选）。
   * 对应 `source-p` 事件列表的 `+` / `-` 与 `<>`。只在编辑 Psych 谱面时显示。
   */
  var toolboxEventsQuickBox:VBox;
  var toolboxEventsQuickValue1:TextField;
  var toolboxEventsQuickValue2:TextField;
  var toolboxEventsQuickPrev:Button;
  var toolboxEventsQuickNext:Button;
  var toolboxEventsQuickApply:Button;

  var easeGraphImage:Image;
  var easeDotImage:Image;

  var _easeGraphSprite:Null<flixel.FlxSprite> = null;
  var _easeDotSprites:Array<flixel.FlxSprite> = [];
  var _dotTimer:Null<FlxTimer> = null;
  var _pauseTimer:Null<FlxTimer> = null;
  var _dotIndex:Int = 0;

  static var _dotInterval:Float = 1.0 / 30.0;
  static var _loopPause:Float = 0.15;

  var _initializing:Bool = true;

  /**
   * 上一次刷新时是不是在编辑 Psych 谱面。
   *
   * Psych 谱面和 V-Slice 谱面的事件表是两套完全不相干的名字，所以下拉的来源要跟着切换：
   * 打开 Psych 谱面时只能列 Psych 官方事件（`source-p` 的 `ChartingState.defaultEvents`），
   * 不能列 `SongEventRegistry` 里那批 V-Slice id —— 后者写进 Psych 谱面不会有任何效果。
   * 用这个字段发现"换了谱面"，从而在 `refresh()` 里重建一次下拉。
   */
  var lastPsychMode:Bool = false;

  /**
   * If `true`, changing the value of the Event Kind dropdown will trigger the `onEventKindChanged` callback,
   * modifying the event kind of all selected events.
   * Set to `false` to safety modify the dropdown directly, without modifying placed events.
   */
  var shouldTriggerOnEventKindChanged(default, set):Bool = true;

  function set_shouldTriggerOnEventKindChanged(value:Bool):Bool
  {
    shouldTriggerOnEventKindChanged = value;

    if (!shouldTriggerOnEventKindChanged)
    {
      toolboxEventsEventKind.pauseEvent(UIEvent.CHANGE, true);
    }
    else
    {
      toolboxEventsEventKind.resumeEvent(UIEvent.CHANGE, true, true);
    }

    return shouldTriggerOnEventKindChanged;
  }

  public function new(chartEditorState2:ChartEditorState)
  {
    super(chartEditorState2);

    initialize();

    this.onDialogClosed = onClose;

    this._initializing = false;
  }

  function onClose(event:UIEvent)
  {
    chartEditorState.menubarItemToggleToolboxEventData.selected = false;
  }

  function initialize():Void
  {
    toolboxEventsEventKind.onChange = onEventKindChanged;
    shouldTriggerOnEventKindChanged = false;

    lastPsychMode = isPsychMode();

    final startingEventValue:String = populateEventKindDropdown();
    trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Building Event toolbox with kind "${startingEventValue}"');
    toolboxEventsEventKind.value = startingEventValue;

    // Psych 谱面：默认要放的事件也必须是 Psych 认得的名字。V-Slice 的默认值（`FocusCamera`）
    // 在 Psych 里没有对应实现，留着它等于"一新建事件就是废的"。
    if (lastPsychMode) chartEditorState.eventKindToPlace = startingEventValue;

    updateEventDescription();

    if (toolboxEventsQuickApply != null)
    {
      toolboxEventsQuickApply.onClick = _ -> applyQuickValuesToSelection();
    }
    if (toolboxEventsQuickPrev != null)
    {
      toolboxEventsQuickPrev.onClick = _ -> cycleEventSelection(-1);
    }
    if (toolboxEventsQuickNext != null)
    {
      toolboxEventsQuickNext.onClick = _ -> cycleEventSelection(1);
    }

    shouldTriggerOnEventKindChanged = true;
  }

  /**
   * 当前是不是在编辑从 Psych 模组打开的谱面。
   */
  function isPsychMode():Bool
  {
    return chartEditorState.psychChartSource != null;
  }

  /**
   * 按当前模式填事件下拉，返回应当选中的 kind。
   *
   * - **Psych 谱面**：只有 Psych 官方事件 + 模组 `custom_events/` 里的自定义事件 + 谱面里
   *   已经在用的 kind（最后这类是兼容兜底，否则旧谱面里的事件在面板上找不到对应项会报错）。
   * - **V-Slice 谱面**：维持原样 —— `SongEventRegistry` 的全部事件，再补上 Psych 的名字，
   *   这样把 Psych 谱面当参考打开时不会丢事件。
   */
  function populateEventKindDropdown():String
  {
    if (isPsychMode())
    {
      // `includeRegistered = true`：Psych 模式下拉里没有注册表那批，谱面里已有的 V-Slice id
      // 必须靠这里补进来，否则 `refresh()` 会走"未知 kind"兜底、把它重新塞回列表里。
      final psychNames:Array<String> = PsychEventCatalog.extraNames(chartEditorState.currentSongChartEventData, true);
      return ChartEditorDropdowns.populateDropdownWithPsychEvents(toolboxEventsEventKind, chartEditorState.eventKindToPlace, psychNames).id;
    }

    final extraNames:Array<String> = PsychEventCatalog.extraNames(chartEditorState.currentSongChartEventData);
    return ChartEditorDropdowns.populateDropdownWithSongEvents(toolboxEventsEventKind, chartEditorState.eventKindToPlace, extraNames).id;
  }

  /**
   * 刷新「事件说明」那一行。
   *
   * 对齐 `source-nf` 的谱面编辑器：事件下拉下面直接显示这个事件在做什么。
   * 内容优先取模组自己的 `custom_events/<名字>.txt`（Psych 的「脚本 + 同名文档」约定），
   * 没有就取 `PsychEventCatalog.BUILTIN_DESCRIPTIONS` 里的简述。
   */
  function updateEventDescription():Void
  {
    if (toolboxEventsDescription == null) return;

    final text:Null<String> = PsychEventCatalog.describe(chartEditorState.eventKindToPlace);

    if (text == null || text.length == 0)
    {
      // 没说明就别留一个空 Label 参与布局，也别每帧重复赋值（HaxeUI 的 setter 会 invalidate 布局）。
      if (toolboxEventsDescription.hidden) return;
      toolboxEventsDescription.text = '';
      toolboxEventsDescription.hidden = true;
      return;
    }

    if (!toolboxEventsDescription.hidden && toolboxEventsDescription.text == text) return;

    toolboxEventsDescription.hidden = false;
    toolboxEventsDescription.text = text;
  }

  function onEventKindChanged(event:UIEvent):Void
  {
    if (event.data == null)
    {
      trace(' WARNING '.bg_yellow().bold() + ' CHART EDITOR '.bold().bg_bright_yellow() + 'Event toolbox received an invalid UI event.');
      return;
    }

    var eventKind:String = event.data.id;
    var sameEvent:Bool = (eventKind == chartEditorState.eventKindToPlace);

    trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event toolbox changed kind to "$eventKind"');

    // Edit the event data to place.
    chartEditorState.eventKindToPlace = eventKind;

    updateEventDescription();

    final schema:Null<SongEventSchema> = resolveSchema(eventKind);

    if (schema == null)
    {
      trace(' WARNING '.bold().bg_yellow() + ' Event toolbox attempted to use unknown event kind "$eventKind"');
      return;
    }

    if (!sameEvent) chartEditorState.eventDataToPlace = {};
    buildEventDataFormFromSchema(toolboxEventsDataBox, schema, chartEditorState.eventKindToPlace);

    if (!_initializing && chartEditorState.currentEventSelection.length > 0)
    {
      // Edit the event data of any selected events.
      trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event toolbox MODIFYING events to kind "${chartEditorState.eventKindToPlace}"');
      for (event in chartEditorState.currentEventSelection)
      {
        event.eventKind = chartEditorState.eventKindToPlace;
        event.value = chartEditorState.eventDataToPlace;
      }
      chartEditorState.saveDataDirty = true;
      chartEditorState.noteDisplayDirty = true;
      chartEditorState.notePreviewDirty = true;
    }
  }

  public override function refresh():Void
  {
    super.refresh();

    shouldTriggerOnEventKindChanged = false;

    // 切换了谱面（V-Slice ↔ Psych）就重建下拉：Psych 谱面里只能选 Psych 官方事件，
    // 反过来 V-Slice 谱面也不该因为上一次开着 Psych 谱面就只剩 Psych 的名字。
    final psychMode:Bool = isPsychMode();
    if (psychMode != lastPsychMode)
    {
      lastPsychMode = psychMode;

      final startingId:String = populateEventKindDropdown();

      if (startingId != chartEditorState.eventKindToPlace)
      {
        chartEditorState.eventKindToPlace = startingId;
        // 换了 kind 就是另一个事件了，上一份值（V-Slice 的 `char` / Psych 的 `value1`）不能带过去。
        chartEditorState.eventDataToPlace = {};
      }

      // 强制下面重建表单。
      lastEventKind = 'unknown';
    }

    var newDropdownElement = ChartEditorDropdowns.findDropdownElement(chartEditorState.eventKindToPlace, toolboxEventsEventKind);

    if (newDropdownElement == null)
    {
      // 谱面里可能有目录里没有的 kind：模组拼错的名字、从别处粘贴过来的事件、或者刚刚才
      // 新增的自定义事件脚本。补一条进下拉，而不是抛异常 —— 抛出去以后整个事件面板都刷不出来。
      trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event kind "${chartEditorState.eventKindToPlace}" missing from dropdown, appending.');
      newDropdownElement = ChartEditorDropdowns.appendSongEventEntry(toolboxEventsEventKind, chartEditorState.eventKindToPlace);
    }

    // 判据是「表单画的还是不是这个 kind」，不是「下拉的选中项变没变」。
    //
    // 旧代码只在 `toolboxEventsEventKind.value != newDropdownElement` 时重建表单，漏掉了
    // 「下拉里本来就有这一项，但表单是上一个 kind 画的」这一种 —— 而 Psych 模组的事件名
    // （`Camera Follow Pos` 之类）恰恰是**目录里已有、schema 是通用两字段**的那一类。
    // 表单对不上以后，下面按 `eventDataToPlace` 的键找控件会拿到 null；旧代码在判空**之前**
    // 就调了 `field.pauseEvent()`，于是空引用崩溃（见 logs/crash-2026-12-06-09-21-13.log）。
    final selectedId:Null<String> = toolboxEventsEventKind.value?.id;

    if (selectedId != chartEditorState.eventKindToPlace || lastEventKind != chartEditorState.eventKindToPlace)
    {
      toolboxEventsEventKind.value = newDropdownElement;

      final schema:Null<SongEventSchema> = resolveSchema(chartEditorState.eventKindToPlace);
      if (schema == null)
      {
        trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event kind "${chartEditorState.eventKindToPlace}" has no schema for Event toolbox!');
        // 记住这次失败，否则每帧刷新都会重试一遍重建。
        lastEventKind = chartEditorState.eventKindToPlace ?? 'unknown';
      }
      else
      {
        trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event Toolbox: Kind changed to "${chartEditorState.eventKindToPlace}", rebuilding form...');
        buildEventDataFormFromSchema(toolboxEventsDataBox, schema, chartEditorState.eventKindToPlace);
      }
    }
    // kind 没变时什么也不做。以前这里还有一条 `trace`，而 `refresh()` 在拖动/选中音符时
    // 每帧都会被调用 —— 每帧往控制台打一行，debug 构建下就是实打实的掉帧。
    // （见 `ChartEditorBaseToolbox.refresh()` 的调用方）

    // 清掉表单里不存在的键。
    //
    // `eventDataToPlace` 会被上一轮选中事件 / 上一个 kind 的默认值填上键（V-Slice 事件是
    // `char`/`side`/`ease`，Psych 事件是 `value1`/`value2`）。不清的话，找控件必然拿到 null，
    // 而且这些键最后会被原样写回事件 —— 导出的 Psych 事件里就会多出引擎不认识的字段。
    final keys:Array<String> = [for (key in chartEditorState.eventDataToPlace.keys()) key];
    for (fieldId in keys)
    {
      if (toolboxEventsDataBox.findComponent(fieldId) == null) chartEditorState.eventDataToPlace.remove(fieldId);
    }

    for (fieldId in keys)
    {
      var value:Null<Dynamic> = chartEditorState.eventDataToPlace.get(fieldId);

      var field:Component = toolboxEventsDataBox.findComponent(fieldId);

      // 上面的清理已经保证找不到的键被移走了；这里仍然留一层保险 —— 事件面板崩掉的代价
      // 远大于少刷一个字段（崩了以后整块面板都用不了，事件也就"读不到"了）。
      if (field == null) continue;

      field.pauseEvent(UIEvent.CHANGE, true);

      switch (field)
      {
        case Std.isOfType(_, NumberStepper) => true:
          var numberStepper:NumberStepper = cast field;
          numberStepper.value = value;
        case Std.isOfType(_, CheckBox) => true:
          var checkBox:CheckBox = cast field;
          checkBox.selected = value;
        case Std.isOfType(_, DropDown) => true:
          var dropDown:DropDown = cast field;
          dropDown.value = value;
        case Std.isOfType(_, TextField) => true:
          var textField:TextField = cast field;
          textField.text = value;
        default:
          throw 'ChartEditorEventDataToolbox - Field "${fieldId}" is of unknown type "${Type.getClassName(Type.getClass(field))}".';
      }
      field.resumeEvent(UIEvent.CHANGE, true, true);
    }

    shouldTriggerOnEventKindChanged = true;
    updateEasePreview();

    // 选中一条事件 / 换了 kind 都会走到这里，说明文字跟着走。
    updateEventDescription();

    // Psych 事件的快速编辑行（值 1 / 值 2 / 同点切换）。
    updateQuickEditRow();
  }

  /**
   * 快速编辑一行只在编辑 Psych 谱面时出现；有选中事件时把它的 value1 / value2 填进输入框。
   *
   * 输入框正在被编辑时不回填，否则每帧刷新都会把作者刚敲的字冲掉。
   */
  function updateQuickEditRow():Void
  {
    if (toolboxEventsQuickBox == null) return;

    final psychMode:Bool = isPsychMode();
    toolboxEventsQuickBox.hidden = !psychMode;
    if (!psychMode) return;

    final selection:Array<SongEventData> = chartEditorState.currentEventSelection;
    if (selection.length == 0) return;

    final value:Dynamic = selection[0].value;

    if (toolboxEventsQuickValue1 != null && FocusManager.instance.focus != cast toolboxEventsQuickValue1)
    {
      final text:String = Reflect.field(value, 'value1') ?? '';
      if (toolboxEventsQuickValue1.text != text) toolboxEventsQuickValue1.text = text;
    }

    if (toolboxEventsQuickValue2 != null && FocusManager.instance.focus != cast toolboxEventsQuickValue2)
    {
      final text:String = Reflect.field(value, 'value2') ?? '';
      if (toolboxEventsQuickValue2.text != text) toolboxEventsQuickValue2.text = text;
    }
  }

  /**
   * 把快速编辑框里的值 1 / 值 2 写到所有选中的事件上。
   *
   * 只动 `value1` / `value2` 这两个键 —— 导回 Psych 的 `events` 数组时形状不变。
   */
  function applyQuickValuesToSelection():Void
  {
    final selection:Array<SongEventData> = chartEditorState.currentEventSelection;
    if (selection.length == 0)
    {
      chartEditorState.warning('没有选中事件', '先选中要修改的事件。');
      return;
    }

    final value1:String = toolboxEventsQuickValue1?.text ?? '';
    final value2:String = toolboxEventsQuickValue2?.text ?? '';

    for (event in selection)
    {
      var value:Dynamic = event.value;
      if (value == null || !Reflect.isObject(value)) value = {};
      Reflect.setField(value, 'value1', value1);
      Reflect.setField(value, 'value2', value2);
      event.value = value;
    }

    chartEditorState.saveDataDirty = true;
    chartEditorState.noteDisplayDirty = true;
    chartEditorState.notePreviewDirty = true;
    chartEditorState.noteTooltipsDirty = true;

    chartEditorState.success('已写入事件值', '${selection.length} 条事件：值 1 = "$value1"，值 2 = "$value2"。');
  }

  /**
   * 在「同一时间点的多条事件」之间切换选中项（`source-p` 事件列表的 `<>`）。
   *
   * 同一时间点常常堆着好几条事件（换镜头 + 播放动画 + 变速），Psych 用 `<>` 在它们之间翻，
   * 这里直接改选中项，事件面板就会跟着刷成那一条的数据。
   */
  function cycleEventSelection(direction:Int):Void
  {
    final selection:Array<SongEventData> = chartEditorState.currentEventSelection;
    if (selection.length == 0) return;

    final anchor:SongEventData = selection[selection.length - 1];

    final sameTime:Array<SongEventData> = [];
    for (event in chartEditorState.currentSongChartEventData)
    {
      if (event == null) continue;
      if (Math.abs(event.time - anchor.time) < 1.0) sameTime.push(event);
    }

    if (sameTime.length <= 1) return;

    var index:Int = sameTime.indexOf(anchor);
    if (index == -1) index = 0;
    index = (index + direction % sameTime.length + sameTime.length) % sameTime.length;

    chartEditorState.performCommand(new SetItemSelectionCommand([], [sameTime[index]]));
  }

  var lastEventKind:String = 'unknown';

  /**
   * 事件 kind → 表单 schema。
   *
   * V-Slice 的事件都有自己的 `SongEvent` 类（`SongEventRegistry` 里注册过），schema 来自类本身；
   * Psych 的事件只是一串名字 + `value1`/`value2` 两个字符串，注册表里查不到 —— 对它们返回
   * 一份通用的两字段 schema，就能像普通事件一样编辑。
   *
   * 这样「读出来 → 改 → 写回去」的形状和导入时一致（`{value1, value2}`），
   * 导回 Psych 的 `events` 数组时也不会多出它不认识的键。
   */
  function resolveSchema(kind:String):Null<SongEventSchema>
  {
    final known:Null<SongEventSchema> = SongEventRegistry.getEventSchema(kind);
    if (known != null) return known;

    final trimmed:String = kind == null ? '' : StringTools.trim(kind);
    if (trimmed.length == 0) return null;

    // Psych 事件没有自己的 `SongEvent` 类，表单由 `PsychEventCatalog.schemaFor()` 按事件名给出
    // （字段标题、角色/机位下拉、开关），不认识的 kind 会退回通用两字段 schema。
    return PsychEventCatalog.schemaFor(trimmed);
  }

  function buildEventDataFormFromSchema(target:Box, schema:SongEventSchema, eventKind:String):Void
  {
    trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event Toolbox: Building form from schema ("${eventKind}")...');

    _initializing = true;

    lastEventKind = eventKind ?? 'unknown';

    // Clear the frame.
    target.removeAllComponents();

    recursiveChildAdd(target, schema);

    _initializing = false;
  }

  function recursiveChildAdd(parent:Component, schema:SongEventSchema)
  {
    // Ensure we have a cleared preview reference for rebuilt form
    easeGraphImage = null;
    easeDotImage = null;
    var _needEasePreview:Bool = false;

    for (field in schema)
    {
      if (field == null) continue;

      var hbox:HBox = new HBox();
      hbox.percentWidth = 100;
      parent.addComponent(hbox);

      // Add a label for the data field.
      var label:Label = new Label();
      label.text = field.title;
      label.verticalAlign = "center";
      label.percentWidth = 50;
      hbox.addComponent(label);

      // Add an input field for the data field.
      var input:Component;
      switch (field.type)
      {
        case INTEGER:
          var numberStepper:NumberStepper = new NumberStepper();
          numberStepper.id = field.name;
          numberStepper.step = field.step ?? 1.0;
          if (field.min != null) numberStepper.min = field.min;
          if (field.max != null) numberStepper.max = field.max;
          if (field.defaultValue != null) numberStepper.value = field.defaultValue;
          input = numberStepper;
        case FLOAT:
          var numberStepper:NumberStepper = new NumberStepper();
          numberStepper.id = field.name;
          numberStepper.step = field.step ?? 0.1;
          if (field.min != null) numberStepper.min = field.min;
          if (field.max != null) numberStepper.max = field.max;
          if (field.defaultValue != null) numberStepper.value = field.defaultValue;
          input = numberStepper;
        case BOOL:
          var checkBox:CheckBox = new CheckBox();
          checkBox.id = field.name;
          if (field.defaultValue != null) checkBox.selected = field.defaultValue;
          input = checkBox;
        case ENUM:
          var dropDown:DropDown = new DropDown();
          dropDown.id = field.name;
          dropDown.width = 150.0;
          dropDown.dropdownSize = 10;
          dropDown.dropdownWidth = 157;
          dropDown.searchable = true;
          dropDown.dataSource = new ArrayDataSource();

          if (field.keys == null) throw 'Field "${field.name}" is of Enum type but has no keys.';

          // Add entries to the dropdown.

          for (optionName in field.keys.keys())
          {
            var optionValue:Null<Dynamic> = field.keys.get(optionName);
            dropDown.dataSource.add({value: optionValue, text: optionName});
          }

          dropDown.value = field.defaultValue;

          // TODO: Add an option to customize sort.
          dropDown.dataSource.sort('text', ASCENDING);

          input = dropDown;
        case STRING:
          input = new TextField();
          input.id = field.name;
          if (field.defaultValue != null) input.text = field.defaultValue;
        case FRAME:
          hbox.removeComponent(label, true);

          input = new Frame();
          input.id = field.name;
          input.text = field.title;
          input.percentWidth = 100;
          if (field.collapsible != null)
          {
            var targetFrame:Frame = cast(input, Frame);
            if (targetFrame != null) targetFrame.collapsible = field.collapsible;
          }

          var frameVBox:VBox = new VBox();
          frameVBox.percentWidth = 100;
          input.addComponent(frameVBox);

          if (field.children != null) recursiveChildAdd(frameVBox, new SongEventSchema(field.children));

        default:
          // Unknown type. Display a label that proclaims the type so we can debug it.
          input = new Label();
          input.id = field.name;
          input.text = field.type;
      }

      // Putting in a box so we can add a unit label easily if there is one.
      var inputBox:HBox = new HBox();
      inputBox.percentWidth = 50;
      if (field.type != FRAME) inputBox.addComponent(input);

      if (field.type == ENUM && (field.name == "ease" || field.name == "easeDir"))
      {
        _needEasePreview = true;
      }

      // Add a unit label if applicable.
      if (field.units != null && field.units != "")
      {
        var units:Label = new Label();
        units.text = field.units;
        units.verticalAlign = "center";
        inputBox.addComponent(units);
      }

      hbox.addComponent(field.type == FRAME ? input : inputBox);

      // Ensure chartEditorState.eventDataToPlace reflects default UI values so preview is correct on first open
      if (field.defaultValue != null)
      {
        // Only set if not already present (don't overwrite existing selection data)
        if (chartEditorState.eventDataToPlace.get(field.name) == null)
        {
          chartEditorState.eventDataToPlace.set(field.name, field.defaultValue);
        }
      }

      // Update the value of the event data without modifying
      input.pauseEvent(UIEvent.CHANGE, true);
      input.onChange = function(event:UIEvent)
      {
        if (field.type == FRAME) return;

        var value:Any = event.target.value;
        if (field.type == ENUM)
        {
          var drp:DropDown = cast event.target;
          value = drp.selectedItem?.value ?? field.defaultValue;
          updateEasePreview();
        }
        else if (field.type == BOOL)
        {
          var chk:CheckBox = cast event.target;
          value = cast(chk.selected, Null<Bool>); // Need to cast to nullable bool or the compiler will get mad.
        }

        trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event Toolbox Form: ${event.target.id} = ${value}');

        // Edit the event data to place.
        if (value == null)
        {
          chartEditorState.eventDataToPlace.remove(event.target.id);
        }
        else
        {
          chartEditorState.eventDataToPlace.set(event.target.id, value);
        }

        // Edit the event data of any existing events.
        if (!_initializing && chartEditorState.currentEventSelection.length > 0)
        {
          trace(' CHART EDITOR '.bold().bg_bright_yellow() + 'Event Toolbox MODIFYING all selected events...');
          for (songEvent in chartEditorState.currentEventSelection)
          {
            songEvent.eventKind = chartEditorState.eventKindToPlace;
            songEvent.value = Reflect.copy(chartEditorState.eventDataToPlace);
          }
          chartEditorState.saveDataDirty = true;
          chartEditorState.noteDisplayDirty = true;
          chartEditorState.notePreviewDirty = true;
          chartEditorState.noteTooltipsDirty = true;
        }
        updateEasePreview();
      }

      input.resumeEvent(UIEvent.CHANGE, true, true);
    }

    if (_needEasePreview)
    {
      if (easeGraphImage == null)
      {
        easeGraphImage = new Image();
        easeGraphImage.id = "easeGraph";
        easeGraphImage.width = 100;
        easeGraphImage.height = 100;
        easeGraphImage.hidden = true;
        easeGraphImage.verticalAlign = "bottom";
      }
      if (easeDotImage == null)
      {
        easeDotImage = new Image();
        easeDotImage.id = "easeDot";
        easeDotImage.width = 16;
        easeDotImage.height = 100;
        easeDotImage.hidden = true;
        easeDotImage.verticalAlign = "bottom";
      }

      var easeHBox = new HBox();
      easeHBox.percentWidth = 100;
      easeHBox.height = 100;
      easeHBox.verticalAlign = "bottom";

      easeHBox.addComponent(easeGraphImage);
      easeHBox.addComponent(easeDotImage);

      currentEaseHBox = easeHBox;
      currentEaseHBox.hidden = true;
      parent.addComponent(easeHBox);

      updateEasePreview();
    }
  }

  var currentEaseHBox:HBox = null;

  function updateEasePreview():Void
  {
    if (easeGraphImage == null || easeDotImage == null) return;

    final easeVal:Null<String> = chartEditorState.eventDataToPlace.get("ease");
    final easeDirVal:Null<String> = chartEditorState.eventDataToPlace.get("easeDir");
    final easeStr:String = easeVal == null ? "linear" : easeVal;
    final easeDirStr:String = easeDirVal == null ? "In" : easeDirVal;
    final key:String = easeStr + (easeDirStr == "" ? "" : easeDirStr);

    // Hide preview when easing indicates a non-visual/legacy type such as "classic"
    if (easeStr != null && easeStr.toLowerCase().indexOf("classic") != -1)
    {
      _dotTimer?.cancel();
      _pauseTimer?.cancel();
      _dotTimer = null;
      _pauseTimer = null;
      _easeDotSprites = [];
      _dotIndex = 0;

      easeGraphImage.resource = null;
      easeDotImage.resource = null;
      easeGraphImage.hidden = true;
      easeDotImage.hidden = true;
      if (currentEaseHBox != null) currentEaseHBox.hidden = true;
      return;
    }

    // Reset any previous timers/sprites
    _dotTimer?.cancel();
    _pauseTimer?.cancel();
    _dotTimer = null;
    _pauseTimer = null;
    _easeDotSprites = [];
    _dotIndex = 0;

    final _graphBd:BitmapData = SongEventHelper.getEaseBitmap(key);
    _easeGraphSprite = SongEventHelper.createSpriteFromKey(key, 100, 100);
    easeGraphImage.resource = _easeGraphSprite?.frame;
    if (_graphBd == null || easeGraphImage.resource == null)
    {
      easeDotImage.resource = null;
      easeGraphImage.hidden = true;
      easeDotImage.hidden = true;
      if (currentEaseHBox != null) currentEaseHBox.hidden = true;
      return;
    }

    // show preview and start dot animation
    easeGraphImage.hidden = false;
    easeDotImage.hidden = false;
    if (currentEaseHBox != null) currentEaseHBox.hidden = false;

    var dotSprites:Array<flixel.FlxSprite> = SongEventHelper.getOrCreateEaseDotSprites(key, 30, 3, 16);
    if (dotSprites == null || dotSprites.length == 0)
    {
      // if no dot sprites, still show graph but keep dot empty
      easeDotImage.resource = null;
      return;
    }
    _easeDotSprites = dotSprites;
    easeDotImage.resource = _easeDotSprites[0].frame;

    var frameCallback:Dynamic = null;
    frameCallback = (tmr:FlxTimer) ->
    {
      _dotIndex++;
      if (_dotIndex >= _easeDotSprites.length)
      {
        _dotTimer?.cancel();
        _pauseTimer ??= new FlxTimer();
        _pauseTimer.start(_loopPause, function(p:FlxTimer):Void
        {
          if (easeDotImage != null && !_initializing)
          {
            _dotIndex = 0;
            if (_easeDotSprites[0].frame != null) easeDotImage.resource = _easeDotSprites[0].frame;
            _dotTimer ??= new FlxTimer();
            _dotTimer.start(_dotInterval, frameCallback, 0);
          }
        }, 1);
      }
      else if (easeDotImage != null
        && !_initializing
        && _easeDotSprites[_dotIndex].frame != null) easeDotImage.resource = _easeDotSprites[_dotIndex].frame;
    };

    _dotTimer ??= new FlxTimer();
    _dotTimer.start(_dotInterval, frameCallback, 0);
  }

  /**
   * Constructs a new Event toolbox for the given Chart Editor.
   * @param chartEditorState The Chart Editor state to build the toolbox for.
   * @return The newly constructed toolbox.
   */
  public static function build(chartEditorState:ChartEditorState):ChartEditorEventDataToolbox
  {
    return new ChartEditorEventDataToolbox(chartEditorState);
  }
}
#end
