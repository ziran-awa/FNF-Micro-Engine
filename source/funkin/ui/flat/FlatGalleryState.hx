package funkin.ui.flat;

import flixel.FlxG;
import haxe.ui.components.DropDown;
import haxe.ui.components.HorizontalSlider;
import haxe.ui.components.Label;
import haxe.ui.components.Slider;
import haxe.ui.containers.Box;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.events.UIEvent;
import funkin.ui.options.OptionsState;
import funkin.ui.transition.FlatWipe;

/**
 * 平面化 UI 预览页：把这套零件全部摆一遍，同时充当「别的 State 怎么用」的参考实现。
 *
 * 其它界面要复用，有两种方式：
 * 1. 继承 `FlatUIState`，然后照着这里的 `create()` 搭骨架；
 * 2. 已经是别的基类，就直接调 `FlatUI.*` 静态工厂 + `new FlatScroll()`，再在 `update()`
 *    里把滚轮喂给它（见 `FlatUIState.update`）。
 *
 * 入口：设置 → 开发人员 → 平面 UI 预览。
 */
class FlatGalleryState extends FlatUIState
{
  var navItems:Array<FlatNavItem> = [];
  var currentSection:Int = 0;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    var body:HBox = flatScaffold('平面 UI 预览', '返回 (ESC)', function() {
      // 回去也要有帘幕：进来的时候有，回去没有，玩家只会觉得「这个页面出得去回不来」。
      OptionsState.prepareMobileEntry();
      FlatWipe.leaveTo(() -> new OptionsState());
    }, 250);

    var panel:Box = FlatUI.panel();
    panel.paddingLeft = 14;
    panel.paddingRight = 14;
    panel.paddingTop = 14;
    panel.paddingBottom = 14;
    body.addComponent(panel);

    flatScroll = flatCreateScrollList(panel);

    flatAddNavItem('控件', function() selectSection(0));
    flatAddNavItem('列表与滚动', function() selectSection(1));
    flatAddNavItem('配色说明', function() selectSection(2));

    // navItems 与侧栏子项一一对应（侧栏只有这三项）。
    for (child in flatSidebar.childComponents)
    {
      if (Std.isOfType(child, FlatNavItem)) navItems.push(cast child);
    }

    selectSection(0);
  }

  function selectSection(index:Int):Void
  {
    currentSection = index;
    for (i in 0...navItems.length)
    {
      navItems[i].selected = (i == index);
    }

    flatScroll.clearRows();

    switch (index)
    {
      case 1:
        buildListSection();
      case 2:
        buildColorSection();
      default:
        buildControlSection();
    }
  }

  function buildControlSection():Void
  {
    flatScroll.addRow(FlatUI.sectionTitle('布尔 / 开关'));

    var toggle:FlatSwitch = new FlatSwitch(true);
    flatScroll.addRow(FlatUI.settingRow('自动演奏', '演示用的开关控件', toggle));

    var toggle2:FlatSwitch = new FlatSwitch(false);
    flatScroll.addRow(FlatUI.settingRow('垂直同步', '关闭状态的样子', toggle2));

    flatScroll.addRow(FlatUI.sectionTitle('数值 / 滑块'));

    var valueLabel:Label = FlatUI.caption('70%', 16, FlatUI.TEXT_BODY);
    valueLabel.width = 56;

    var slider:Slider = new HorizontalSlider();
    slider.min = 0;
    slider.max = 100;
    slider.step = 1;
    slider.pos = 70;
    slider.percentWidth = 100;
    slider.onChange = function(_:UIEvent)
    {
      valueLabel.text = '${Std.int(slider.pos)}%';
    };

    var sliderRow:HBox = new HBox();
    sliderRow.percentWidth = 100;
    sliderRow.percentHeight = 100;
    sliderRow.horizontalSpacing = 12;
    sliderRow.addComponent(valueLabel);
    sliderRow.addComponent(slider);

    flatScroll.addRow(FlatUI.settingRow('主音量', '滑块 + 数值标签', sliderRow));

    flatScroll.addRow(FlatUI.sectionTitle('枚举 / 下拉'));

    var dropDown:DropDown = new DropDown();
    dropDown.dataSource.add({text: '关闭'});
    dropDown.dataSource.add({text: '简单'});
    dropDown.dataSource.add({text: '详细'});
    dropDown.selectedIndex = 1;
    dropDown.width = 180;

    flatScroll.addRow(FlatUI.settingRow('帧率显示', 'DropDown 控件', dropDown));

    flatScroll.addRow(FlatUI.sectionTitle('按钮'));

    var actions:HBox = new HBox();
    actions.percentWidth = 100;
    actions.percentHeight = 100;
    actions.horizontalSpacing = 10;
    actions.verticalAlign = 'center';

    actions.addComponent(FlatUI.button('普通按钮'));
    actions.addComponent(FlatUI.button('主要操作', true));
    flatScroll.addRow(FlatUI.settingRow('操作', '两种按钮层级', actions));
  }

  function buildListSection():Void
  {
    flatScroll.addRow(FlatUI.sectionTitle('等槽滚动（超出一屏自动出现滚动条）'));

    // 一屏大约 7~9 行，这里放 24 行演示滚动与滚动条。
    for (i in 0...24)
    {
      var toggle:FlatSwitch = new FlatSwitch(i % 2 == 0);
      flatScroll.addRow(FlatUI.settingRow('示例选项 ${i + 1}', '第 ${i + 1} 行', toggle));
    }
  }

  function buildColorSection():Void
  {
    flatScroll.addRow(FlatUI.sectionTitle('配色'));

    var colors:Array<Array<Dynamic>> = [
      ['强调色 ACCENT', FlatUI.ACCENT],
      ['选中底 ACCENT_SOFT', FlatUI.ACCENT_SOFT],
      ['行底色 ROW', FlatUI.ROW],
      ['悬停 ROW_HOVER', FlatUI.ROW_HOVER],
      ['按钮 RAISED', FlatUI.RAISED],
      ['面板 PANEL', FlatUI.PANEL],
    ];

    for (entry in colors)
    {
      var swatch:Box = FlatUI.solid(cast entry[1], 8, 120, 28);
      var label:Label = FlatUI.caption(cast entry[0], 15, FlatUI.TEXT_BODY);
      label.percentWidth = 100;

      var line:HBox = new HBox();
      line.percentWidth = 100;
      line.percentHeight = 100;
      line.horizontalSpacing = 16;
      line.verticalAlign = 'center';
      line.addComponent(swatch);
      line.addComponent(label);

      var card:Box = FlatUI.row();
      card.paddingLeft = 18;
      card.paddingRight = 14;
      card.addComponent(line);

      flatScroll.addRow(card);
    }
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (FlxG.keys.justPressed.ESCAPE)
    {
      OptionsState.prepareMobileEntry();
      FlatWipe.leaveTo(() -> new OptionsState());
    }
  }
}
