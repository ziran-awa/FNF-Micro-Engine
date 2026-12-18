package funkin.ui.options;

/**
 * A preference row which a mod registered through the legacy `PreferencesMenu` API.
 *
 * Mods still talk to the old `PreferencesMenu` (`createPrefItemCheckbox`, `createPrefItemEnum`,
 * ...) because that is the documented V-Slice extension point: a scripted module opens the
 * options state, grabs a page out of `optionsCodex` and appends items to it.
 *
 * That page is a flixel menu which the HaxeUI-based settings screen never renders, so the items
 * used to be invisible. Instead of building the native widgets, `PreferencesMenu` also records a
 * description of every item a mod adds, and `OptionsState` renders those descriptions as HaxeUI
 * rows. The callbacks are the ones the mod passed in, so toggling a mirrored row has exactly the
 * same effect as toggling the native one would have had.
 */
class ModPreferenceItem
{
  /**
   * The row label, as passed by the mod.
   */
  public var name:String;

  /**
   * The row description, as passed by the mod.
   */
  public var desc:String;

  /**
   * Whether the item is usable at all.
   *
   * `PreferencesMenu.createPrefItemCheckbox` takes an `available` flag; mods pass `false` to hide
   * an option that does not apply on this platform (Qt Rewired hides a mobile-only toggle that
   * way). The native menu keeps such an item in its list but disables it, which in HaxeUI would
   * look like a broken, unclickable row - so a mirrored item is simply left out.
   */
  public var available:Bool = true;

  /**
   * Whether this item is a checkbox (otherwise it is a drop down).
   */
  public var isCheckbox:Bool = false;

  /**
   * Whether this item is a slider (takes precedence over `isCheckbox`).
   */
  public var isNumber:Bool = false;

  // ---- checkbox ----

  /**
   * The value the checkbox starts at.
   */
  public var boolValue:Bool = false;

  /**
   * Called with the new value when the checkbox is toggled.
   */
  public var onChangeBool:Null<Bool->Void> = null;

  // ---- drop down ----

  /**
   * The option keys, in the order they were registered. The key doubles as the displayed label,
   * which is how V-Slice's `EnumPreferenceItem` renders them.
   */
  public var enumKeys:Array<String> = [];

  /**
   * The value passed back to `onChangeEnum` for each key.
   */
  public var enumValues:Map<String, Dynamic> = [];

  /**
   * The key selected when the row is created.
   */
  public var enumCurrentKey:String = '';

  /**
   * Called with the new key and its value when the option changes.
   */
  public var onChangeEnum:Null<String->Dynamic->Void> = null;

  // ---- slider ----

  public var numberValue:Float = 0;
  public var numberMin:Float = 0;
  public var numberMax:Float = 100;
  public var numberStep:Float = 1;
  public var numberPrecision:Int = 0;
  public var onChangeNumber:Null<Float->Void> = null;

  /**
   * How the value is displayed; defaults to the rounded number.
   */
  public var numberFormatter:Null<Float->String> = null;

  public function new(name:String, desc:String)
  {
    this.name = name ?? '';
    this.desc = desc ?? '';
  }

  /**
   * A stable signature of the item, so the settings screen can tell when a mod added something.
   */
  public function signature():String
  {
    return '$name|$desc|$isCheckbox|$isNumber|${enumKeys.length}|$numberValue';
  }
}
