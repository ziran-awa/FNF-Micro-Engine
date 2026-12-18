package funkin.ui;

import flixel.text.FlxText;
import funkin.ui.MenuList;
import flixel.util.FlxColor;

@:nullSafety
class TextMenuList extends MenuTypedList<TextMenuItem>
{
  public function new(navControls:NavControls = Vertical, ?wrapMode)
  {
    super(navControls, wrapMode);
  }

  public function createItem(x = 0.0, y = 0.0, name:String, font:String = 'Atlas', ?callback:Void->Void, fireInstantly = false,
      available:Bool = true):TextMenuItem
  {
    var item = new TextMenuItem(x, y, name, font, callback, available);
    item.fireInstantly = fireInstantly;
    return addItem(name, item);
  }
}

@:nullSafety
class TextMenuItem extends TextTypedMenuItem<FlxText>
{
  public var atlasText:FlxText;

  public function new(x = 0.0, y = 0.0, name:String, font:String = Paths.UI_FONT_FILE, ?callback:Void->Void, available:Bool = true)
  {
    var label = new FlxText(0, 0, 0, name, 42);
    label.setFormat(Paths.uiFont(), 42, 0xFFFFFFFF, "center", 0xFF000000);
    label.setBorderStyle(OUTLINE, FlxColor.BLACK, 3);
    atlasText = label;
    super(x, y, label, name, callback, available);

    setEmptyBackground();
  }
}

@:nullSafety
class TextTypedMenuItem<T:FlxText> extends MenuTypedItem<T> // 约束改为 FlxText
{
  public function new(x = 0.0, y = 0.0, label:T, name:String, ?callback:Void->Void, available:Bool = true)
  {
    super(x, y, label, name, callback, available);
  }

  override function setItem(name:String, ?callback:Void->Void)
  {
    if (label != null)
    {
      label.text = name;
      label.alpha = alpha;
      width = label.width;
      height = label.height;
    }
    super.setItem(name, callback);
  }

  override function set_label(value:T):T
  {
    super.set_label(value);
    setItem(name, callback);
    return value;
  }
}
