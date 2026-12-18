package funkin.ui.options.items;

import funkin.ui.TextMenuList.TextMenuItem;
import funkin.ui.AtlasText;
import flixel.text.FlxText;
import funkin.input.Controls;
#if mobile
import funkin.util.SwipeUtil;
#end

/**
 * Preference item that allows the player to pick a value from an enum (list of values)
 */
class EnumPreferenceItem<T> extends TextMenuItem
{
  function controls():Controls
  {
    return PlayerSettings.player1.controls;
  }

  public var lefthandText:FlxText;

  public var currentKey:String;
  public var onChangeCallback:Null<String->T->Void>;
  public var map:Map<String, T>;
  public var keys:Array<String> = [];

  var index = 0;

  public function new(x:Float, y:Float, name:String, map:Map<String, T>, defaultKey:String, ?callback:String->T->Void)
  {
    super(x, y, name, function()
    {
      var value = map.get(this.currentKey);
      callback(this.currentKey, value);
    });

    updateHitbox();

    this.map = map;
    this.currentKey = defaultKey;
    this.onChangeCallback = callback;

    var i:Int = 0;
    for (key in map.keys())
    {
      var value:T = map[key];

      this.keys.push(key);
      if (this.currentKey == key) index = i;
      i += 1;
    }

    lefthandText = new FlxText(x + 15, y, 0, formatted(defaultKey), 36);
    lefthandText.setFormat(Paths.uiFont(), 36, 0xFF000000, "center", 0xFF000000);

    this.fireInstantly = true;
  }

  /**
   * 显式指定备选项的循环顺序。
   *
   * 备选列表是从 `map.keys()` 建的，而 `Map<String, T>` 在 hxcpp 上是哈希表 —— 遍历顺序跟代码里
   * 写的顺序无关（比如 `["关闭" => .., "开启" => .., "自适应" => ..]` 不保证按这个顺序循环）。
   * 想让下/右键按自然顺序走，就在构造之后调一次这个方法。
   *
   * @param orderedKeys 期望顺序；不在 `keys` 里的项会被忽略。
   */
  public function setKeyOrder(orderedKeys:Array<String>):Void
  {
    var ordered:Array<String> = [];
    for (key in orderedKeys)
    {
      if (this.keys.contains(key) && !ordered.contains(key)) ordered.push(key);
    }

    // 没被列到的项追加在后面，免得真的丢选项。
    for (key in this.keys)
    {
      if (!ordered.contains(key)) ordered.push(key);
    }

    this.keys = ordered;

    var foundIndex:Int = ordered.indexOf(this.currentKey);
    this.index = (foundIndex >= 0) ? foundIndex : 0;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // var fancyTextFancyColor:Color;
    if (selected)
    {
      var shouldDecrease:Bool = controls().UI_LEFT_P #if mobile || SwipeUtil.justSwipedLeft #end;
      var shouldIncrease:Bool = controls().UI_RIGHT_P #if mobile || SwipeUtil.justSwipedRight #end;

      if (shouldDecrease) index -= 1;
      if (shouldIncrease) index += 1;

      if (index > keys.length - 1) index = 0;
      if (index < 0) index = keys.length - 1;

      currentKey = keys[index];
      if (onChangeCallback != null && (shouldIncrease || shouldDecrease))
      {
        var value = map.get(currentKey);
        onChangeCallback(currentKey, value);
      }
    }

    lefthandText.text = formatted(currentKey);
  }

  function formatted(key:String):String
  {
    // FIXME: Can't add arrows around the text because the font doesn't support < >
    // var leftArrow:String = selected ? '<' : '';
    // var rightArrow:String = selected ? '>' : '';
    return '${key}';
  }
}
