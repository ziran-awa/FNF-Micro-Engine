package funkin.ui.freeplay;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.input.FlxInput.FlxInputState;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;
import funkin.graphics.FunkinSprite;
import funkin.util.L10n;
import lime.ui.Window;

/**
 * The freeplay song search box.
 *
 * It is a self-contained overlay: open it, type, and it reports every change through
 * `onQueryChanged`. It does not know about songs or filters, so `FreeplayState` owns turning the
 * query into a filter and deciding where the keyboard goes.
 *
 * ### Where the characters come from
 *
 * Two sources, because neither one covers every case on its own:
 *
 * 1. `lime.ui.Window.onTextInput` — the OS forwards finished text, which is the only way an IME
 *    composition (typing Chinese) can ever reach us. `FlxG.keys` only sees Latin keycodes, so
 *    polling it would make the localised song names unsearchable.
 * 2. `FlxG.keys` — a fallback for the printable ASCII keys. Some Windows configurations never emit
 *    a text event for ordinary keystrokes (and any synthetic input, such as an automation tool
 *    driving the game, emits none at all), which would otherwise leave the box silently unable to
 *    accept a single letter.
 *
 * To keep the two from double-typing, the box remembers whether a text event has ever arrived
 * (`textInputSeen`): once it has, the key fallback stops running entirely. Before that, a
 * same-frame duplicate is dropped by comparing against the character the fallback just appended.
 *
 * The bar is only shown while searching, so it can safely be an opaque overlay across the top of
 * the screen; nothing underneath has to move out of its way.
 */
@:nullSafety
class FreeplaySearchBar extends FlxSpriteGroup
{
  /**
   * Chinese-capable font. `FlxText`'s default font has no CJK glyphs, so anything typed by an IME
   * would render as nothing at all.
   */
  static final FONT:String = Paths.UI_FONT_PATH;

  public static final BAR_HEIGHT:Float = 54;

  /** The longest query we bother accepting, so a stuck key cannot fill the screen. */
  static final MAX_QUERY_LENGTH:Int = 64;

  /**
   * Every key the `FlxG.keys` fallback will turn into a character.
   *
   * `FlxKey` values for `A`-`Z` and `0`-`9` happen to equal their ASCII codes, so the letters and
   * digits are generated rather than listed. `/`, `ENTER`, `ESC` and `BACKSPACE` are deliberately
   * absent: the box's own controls own those (`FreeplayState.handleSearchInput`).
   */
  static final TYPABLE_KEYS:Array<FlxKey> = buildTypableKeys();

  static function buildTypableKeys():Array<FlxKey>
  {
    var keys:Array<FlxKey> = [];

    var letter:Int = 'A'.code;
    while (letter <= 'Z'.code)
    {
      keys.push(cast letter);
      letter++;
    }

    var digit:Int = '0'.code;
    while (digit <= '9'.code)
    {
      keys.push(cast digit);
      digit++;
    }

    keys.push(FlxKey.SPACE);
    keys.push(FlxKey.MINUS);
    keys.push(FlxKey.PERIOD);

    return keys;
  }

  /**
   * The character a key produces, or `''` for anything not in `TYPABLE_KEYS`.
   *
   * Shift is ignored on purpose: the query is matched case-insensitively.
   */
  static function keyToChar(key:FlxKey):String
  {
    final code:Int = cast key;

    if (code >= 'A'.code && code <= 'Z'.code) return String.fromCharCode(code + 32);
    if (code >= '0'.code && code <= '9'.code) return String.fromCharCode(code);
    if (code == FlxKey.SPACE) return ' ';
    if (code == FlxKey.MINUS) return '-';
    if (code == FlxKey.PERIOD) return '.';

    return '';
  }

  var backdrop:FunkinSprite;
  var queryText:FlxText;
  var hintText:FlxText;
  var caret:FlxSprite;

  var caretTimer:Float = 0;

  /** Counts `update()` calls, so a key press and the text event it generates can be matched up. */
  var frameCounter:Int = 0;

  /** Set the first time a real text event arrives; disables the `FlxG.keys` fallback for good. */
  var textInputSeen:Bool = false;

  /** Frame in which the fallback last appended, and what it appended. */
  var keyCharFrame:Int = -1;
  var keyCharValue:String = '';

  /**
   * The current query. Empty means "no filter".
   */
  public var query(default, null):String = '';

  /**
   * Whether the box currently owns the keyboard.
   *
   * Deliberately *not* named `active`: `flixel.FlxBasic` already owns that field (it controls whether
   * the object's `update()` runs at all), and redefining an inherited field is a compile error.
   */
  public var isOpen(default, null):Bool = false;

  /**
   * Called whenever the query changes, including when it becomes empty.
   * `null` until `FreeplayState` wires it up.
   */
  public var onQueryChanged:Null<String->Void> = null;

  public function new()
  {
    super(0, 0);

    // ⚠ Order matters under null safety: `add()` is an instance method, and the checker refuses to
    // let us call one while any non-nullable field is still unassigned. So build all four children
    // and store them first, and only then attach them to the group.
    backdrop = new FunkinSprite(0, 0);
    backdrop.makeSolidColor(1, 1, FlxColor.BLACK);
    backdrop.alpha = 0.85;

    queryText = new FlxText(0, 0, 0, '', 28);
    queryText.setFormat(FONT, 28, FlxColor.WHITE, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);

    caret = new FlxSprite(0, 0);
    caret.makeGraphic(3, 30, FlxColor.WHITE);

    hintText = new FlxText(0, 0, 0, '', 18);
    hintText.setFormat(FONT, 18, 0xFFBDBDBD, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);

    add(backdrop);
    add(queryText);
    add(caret);
    add(hintText);

    // `FlxSpriteGroup.add()` copies the group's scroll factor onto every child, so setting it here
    // (not on the children) is what actually pins the bar to the screen.
    scrollFactor.set(0, 0);

    visible = false;
    refreshLayout();
  }

  /**
   * Open the box and take over text input. Does nothing when it is already open.
   */
  public function open():Void
  {
    if (isOpen) return;

    isOpen = true;
    visible = true;
    query = '';
    caretTimer = 0;
    textInputSeen = false;
    keyCharFrame = -1;
    keyCharValue = '';

    // Subscribing here is safe: `FreeplayState` handles the key that opened the box in `update()`,
    // which Flixel runs *after* lime has already delivered that key's text event, so the opening
    // character can never land in the query.
    listenForText(true);

    refreshLayout();
  }

  /**
   * Close the box and hand text input back. The query is kept so the caller can still read it,
   * but the next `open()` starts from an empty one.
   */
  public function close():Void
  {
    if (!isOpen) return;

    isOpen = false;
    visible = false;

    listenForText(false);
  }

  public function toggle():Void
  {
    if (isOpen) close() else open();
  }

  /**
   * Remove the last character. Safe to call when already empty (used to close the box).
   */
  public function backspace():Void
  {
    if (query.length == 0) return;

    setQuery(query.substr(0, query.length - 1));
  }

  /**
   * Drop the whole query. Named `clearQuery` rather than `clear` because
   * `flixel.group.FlxTypedSpriteGroup` already defines `clear()` (it removes every member).
   */
  public function clearQuery():Void
  {
    if (query.length == 0) return;

    setQuery('');
  }

  function setQuery(value:String):Void
  {
    if (value == query) return;

    query = value;
    refreshLayout();
    if (onQueryChanged != null) onQueryChanged(query);
  }

  function append(value:String):Void
  {
    if (value == null || value.length == 0) return;

    final combined:String = query + value;
    setQuery(combined.length > MAX_QUERY_LENGTH ? combined.substr(0, MAX_QUERY_LENGTH) : combined);
  }

  function listenForText(listen:Bool):Void
  {
    final window:Null<Window> = FlxG.stage?.window;

    if (window == null)
    {
      trace(' WARNING '.warning() + '[FreeplaySearchBar] No lime window, IME input will not reach the search box.');
      return;
    }

    // lime's Event does not guard against duplicate listeners, so only ever add once and always
    // remove on close; otherwise re-opening the box would append every character twice.
    window.onTextInput.remove(handleTextInput);
    if (listen) window.onTextInput.add(handleTextInput);
  }

  /**
   * Characters delivered by the OS as finished text (this is the IME path).
   */
  function handleTextInput(text:String):Void
  {
    if (!isOpen || text == null || text.length == 0) return;

    // The OS also delivers control characters here (Enter arrives as `\n`, Tab as `\t`). Only
    // printable characters belong in the query; the keys the box itself needs are read by
    // `FreeplayState` through Flixel's own key manager.
    var printable:StringBuf = new StringBuf();
    for (i in 0...text.length)
    {
      final code:Int = StringTools.fastCodeAt(text, i);
      if (code >= 32 && code != 127) printable.addChar(code);
    }

    if (printable.length == 0) return;

    final value:String = printable.toString();

    if (!textInputSeen)
    {
      textInputSeen = true;
      trace('[FreeplaySearchBar] Text input bridge is live, key fallback disabled.');
    }

    // The fallback may already have appended this exact character during this frame; the text
    // event for the same keystroke would duplicate it.
    if (frameCounter == keyCharFrame && value == keyCharValue) return;

    append(value);
  }

  /**
   * The `FlxG.keys` fallback, used only until a real text event proves the OS bridge works.
   */
  function handleKeyInput():Void
  {
    for (key in TYPABLE_KEYS)
    {
      if (!FlxG.keys.checkStatus(key, FlxInputState.JUST_PRESSED)) continue;

      final value:String = keyToChar(key);
      if (value.length == 0) continue;

      keyCharFrame = frameCounter;
      keyCharValue = value;
      append(value);

      // A human types one character per frame at most; taking the first match keeps the fallback
      // from appending a whole chord.
      return;
    }
  }

  function refreshLayout():Void
  {
    backdrop.setPosition(0, 0);
    backdrop.setGraphicSize(Std.int(FlxG.width), Std.int(BAR_HEIGHT));
    backdrop.updateHitbox();

    queryText.text = query;
    queryText.setPosition(26, (BAR_HEIGHT - queryText.height) * 0.5);

    caret.setPosition(queryText.x + queryText.width + 3, queryText.y + 4);

    hintText.text = L10n.t('freeplay.ui_搜索提示_6e2b4c');
    hintText.x = FlxG.width - hintText.width - 26;
    hintText.y = (BAR_HEIGHT - hintText.height) * 0.5;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    frameCounter++;

    if (!isOpen) return;

    if (!textInputSeen) handleKeyInput();

    caretTimer += elapsed;
    caret.visible = (caretTimer % 1.0) < 0.55;
  }
}
