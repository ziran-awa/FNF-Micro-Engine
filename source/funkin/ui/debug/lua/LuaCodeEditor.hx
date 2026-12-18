package funkin.ui.debug.lua;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.input.FlxInput.FlxInputState;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxRect;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.Paths;
import lime.ui.Window;

/**
 * 一个能真的打字的多行文本框，给 Lua 编辑器用。
 *
 * 为什么不用 HaxeUI 的 `TextArea`：flixel 后端的 HaxeUI 拿不到键盘输入
 * （`OptionsState` 里那条「TextInput 不是 Component，无法参与布局」的注释就是这件事），
 * 打开一个 `TextArea` 只能看不能改。所以这里自己做一份最小实现。
 *
 * ### 输入来源
 *
 * 和 `FreeplaySearchBar` 同一套策略，理由也一样：
 *
 * 1. `lime.ui.Window.onTextInput` —— 操作系统转发过来的**成品文字**，这是输入法
 *    （中文、日文）唯一能把结果送进来的通道，`FlxG.keys` 只认拉丁键码。
 * 2. `FlxG.keys` —— 可打印 ASCII 的兜底。某些 Windows 配置下普通按键不会产生 text 事件，
 *    自动化工具驱动的输入更是一个都不产生，没有这一层就会出现「这个框一个字都打不进去」。
 *
 * 为避免两条通道各打一个字，`textInputSeen` 记录是否收到过 text 事件：收到过之后
 * 键盘兜底就整个停用；在那之前，同帧重复的字符会被丢掉。
 *
 * ### 编辑能力
 *
 * 插入 / 换行 / Backspace / Delete / 四个方向键 / Home / End / PageUp / PageDown / Tab，
 * 以及鼠标点击定位、滚轮滚动。**没有选区**——按选区替换要实现的东西（拖选、复制粘贴、
 * 高亮绘制）比编辑器本身还多，等有人真的需要再说。
 *
 * 每次编辑都会触发 {@link onChange}，由调用方决定要不要标记「未保存」。
 */
class LuaCodeEditor extends FlxGroup
{
  /// 一行的像素高度。固定在 `LINE_HEIGHT`，行号与光标都按它对齐。
  public static final LINE_HEIGHT:Float = 22;

  /// 行号列的宽度。
  static final GUTTER_WIDTH:Float = 56;

  /// 代码区左右上下的内边距。
  static final PADDING:Float = 10;

  static final FONT_SIZE:Int = 16;

  /// 制表符插入的空格串。Psych 脚本普遍用 2 空格缩进。
  static final TAB_STRING:String = '  ';

  /// 光标闪烁周期（秒）。
  static final CARET_BLINK:Float = 0.53;

  public var onChange:Null<Void->Void> = null;

  /**
   * 光标是否在这个控件里。
   *
   * 只有获得焦点时才处理键盘——否则在 Lua 编辑器里按 `Q` 会同时被上层菜单吃掉。
   */
  public var focused(default, null):Bool = false;

  /// 编辑区的几何（绝对屏幕坐标）。
  var _x:Float = 0;
  var _y:Float = 0;
  var _width:Float = 400;
  var _height:Float = 300;

  /// 全文。这是唯一的状态来源，`_lines` 只是它的派生缓存。
  var _text:String = '';

  /// 按 `\n` 切开的行，每次文本变化重算。
  var _lines:Array<String> = [''];

  /// 每行第一个字符在 `_text` 里的偏移，用来做「偏移 ⇄ 行列」换算。
  var _lineStarts:Array<Int> = [0];

  /// 光标的字符偏移。用它而不是「行列」当主状态，插入时不用来回换算。
  var _caret:Int = 0;

  /// 视口第一行的行号。
  var _firstLine:Int = 0;

  /// 光标闪烁计时。
  var _blinkTimer:Float = 0;

  /// 复用的可见行文本池，避免每帧 new。
  var _lineTexts:Array<FlxText> = [];

  /// 与 `_lineTexts` 一一对应的行号文本。
  var _gutterTexts:Array<FlxText> = [];

  var _caretBar:FlxSprite;

  /// 只用来量文本宽度的隐藏 `FlxText`。
  var _measure:FlxText;

  /// 上一次 `onTextInput` 塞进来的字符，用来丢掉同帧键盘兜底重复打的那一个。
  var _lastTextInput:String = '';

  var _textInputSeen:Bool = false;

  var _window:Null<Window> = null;

  /// 内容或滚动位置变化后置位，下一次 `update` 重排可见行。
  var _layoutDirty:Bool = true;

  public function new(x:Float, y:Float, width:Float, height:Float)
  {
    super();

    _x = x;
    _y = y;
    _width = Math.max(120, width);
    _height = Math.max(LINE_HEIGHT * 3, height);

    _measure = new FlxText(0, 0, 4000, '', FONT_SIZE);
    _measure.setFormat(Paths.font('Atlas.ttf'), FONT_SIZE, 0xFFD8D8E2, LEFT);
    _measure.wordWrap = false;
    _measure.visible = false;
    add(_measure);

    _caretBar = new FlxSprite().makeGraphic(2, Std.int(LINE_HEIGHT - 4), 0xFF6CB6FF);
    _caretBar.scrollFactor.set(0, 0);
    add(_caretBar);

    ensureLinePool();
    rebuildLineCache();
  }

  // ---- 对外接口 ----

  /**
   * 装载一段文本并把光标移到开头。
   *
   * 装载本身**不**触发 {@link onChange}：打开文件不该被算成一次编辑，否则标题栏一进来
   * 就显示「未保存」。
   */
  public function setText(value:String):Void
  {
    _text = normalizeNewlines(value ?? '');
    _caret = 0;
    _firstLine = 0;
    _blinkTimer = 0;
    rebuildLineCache();
    _layoutDirty = true;
    updateCaret(true);
  }

  public var text(get, never):String;

  inline function get_text():String
  {
    return _text;
  }

  /**
   * 当前光标所在行（从 1 开始），状态栏显示用。
   */
  public var caretLine(get, never):Int;

  function get_caretLine():Int
  {
    return lineOfOffset(_caret) + 1;
  }

  /**
   * 当前光标所在列（从 1 开始）。
   */
  public var caretColumn(get, never):Int;

  function get_caretColumn():Int
  {
    var line:Int = lineOfOffset(_caret);
    return _caret - _lineStarts[line] + 1;
  }

  public function setBounds(x:Float, y:Float, width:Float, height:Float):Void
  {
    _x = x;
    _y = y;
    _width = Math.max(120, width);
    _height = Math.max(LINE_HEIGHT * 3, height);
    _layoutDirty = true;
  }

  /**
   * 拿焦点：开始接收键盘，并挂上窗口的文字输入回调。
   */
  public function grabFocus():Void
  {
    if (focused) return;

    focused = true;
    _blinkTimer = 0;
    updateCaret(true);

    #if sys
    _window = FlxG.stage.window;
    if (_window != null && !_window.onTextInput.has(handleTextInput))
    {
      _window.onTextInput.add(handleTextInput);
    }
    #end
  }

  /**
   * 放掉焦点。`destroy()` 也会调，保证回调一定被摘掉。
   */
  public function releaseFocus():Void
  {
    focused = false;

    #if sys
    if (_window != null)
    {
      _window.onTextInput.remove(handleTextInput);
      _window = null;
    }
    #end

    if (_caretBar != null) _caretBar.visible = false;
  }

  override function destroy():Void
  {
    releaseFocus();
    super.destroy();
  }

  // ---- 每帧 ----

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (_layoutDirty)
    {
      renderVisibleLines();
      _layoutDirty = false;
    }

    handleMouse();
    if (focused) handleKeyboard(elapsed);
    else if (_caretBar != null)
    {
      _caretBar.visible = false;
    }
  }

  // ---- 输入 ----

  function handleTextInput(text:String):Void
  {
    if (!focused || text == null || text.length == 0) return;

    _textInputSeen = true;
    _lastTextInput = text;

    // 控制字符（`\r`、`\t` 之类）不直接插入：`\t` 走自己的 Tab 逻辑，
    // `\r` 由换行处理，其余丢掉，免得文件里混进看不见的字节。
    var cleaned:StringBuf = new StringBuf();
    for (i in 0...text.length)
    {
      var ch:String = text.charAt(i);
      var code:Int = text.charCodeAt(i);
      if (code == 13) cleaned.add('\n');
      else if (code == 9) cleaned.add('  ');
      else if (code >= 32) cleaned.add(ch);
    }

    var result:String = cleaned.toString();
    if (result.length > 0) insertText(result);
  }

  function handleKeyboard(elapsed:Float):Void
  {
    final keys = FlxG.keys;

    if (keys.justPressed.ENTER) insertText('\n');
    else if (keys.justPressed.TAB) insertText(TAB_STRING);
    else if (keys.justPressed.BACKSPACE) backspace();
    else if (keys.justPressed.DELETE) deleteForward();

    if (keys.justPressed.LEFT) moveCaret(-1, 0);
    if (keys.justPressed.RIGHT) moveCaret(1, 0);
    if (keys.justPressed.UP) moveCaret(0, -1);
    if (keys.justPressed.DOWN) moveCaret(0, 1);

    if (keys.justPressed.HOME) moveToLineEdge(false, keys.pressed.CONTROL);
    if (keys.justPressed.END) moveToLineEdge(true, keys.pressed.CONTROL);

    if (keys.justPressed.PAGEUP) scrollBy(-1);
    if (keys.justPressed.PAGEDOWN) scrollBy(1);

    // 键盘兜底只在「从来没收到过 text 事件」时跑。一旦输入法送过东西，
    // 说明这条通道是通的，再叠一层键盘就会打出双份字符。
    if (!_textInputSeen) handlePrintableKeys();

    _blinkTimer += elapsed;
    if (_blinkTimer >= CARET_BLINK)
    {
      _blinkTimer = 0;
      if (_caretBar != null) _caretBar.visible = !_caretBar.visible;
    }
  }

  /**
   * 可打印 ASCII 的兜底输入。
   *
   * `FlxKey` 里字母和数字的值就等于 ASCII 码，所以这两段是生成的；标点单独列一张表
   * （含 shift 版本），够覆盖写 Lua 用到的符号。
   */
  function handlePrintableKeys():Void
  {
    final shift:Bool = FlxG.keys.pressed.SHIFT;
    final ctrl:Bool = FlxG.keys.pressed.CONTROL;
    final alt:Bool = FlxG.keys.pressed.ALT;
    if (ctrl || alt) return;

    var typed:Null<String> = null;

    for (code in 'A'.code...('Z'.code + 1))
    {
      if (FlxG.keys.checkStatus(cast code, FlxInputState.JUST_PRESSED))
      {
        var ch:String = String.fromCharCode(code);
        typed = shift ? ch : ch.toLowerCase();
        break;
      }
    }

    if (typed == null)
    {
      for (code in '0'.code...('9'.code + 1))
      {
        if (FlxG.keys.checkStatus(cast code, FlxInputState.JUST_PRESSED))
        {
          var digit:String = String.fromCharCode(code);
          typed = shift ? (SHIFTED_DIGITS.get(digit) ?? digit) : digit;
          break;
        }
      }
    }

    if (typed == null)
    {
      for (entry in PUNCTUATION)
      {
        if (FlxG.keys.checkStatus(entry.key, FlxInputState.JUST_PRESSED))
        {
          typed = shift ? entry.shifted : entry.plain;
          break;
        }
      }
    }

    if (typed == null) return;

    // 同一次按键已经被 `onTextInput` 打进去了。
    if (_lastTextInput == typed || (typed.length == 1 && _lastTextInput.length > 0 && _lastTextInput.indexOf(typed) >= 0))
    {
      _lastTextInput = '';
      return;
    }

    insertText(typed);
  }

  function handleMouse():Void
  {
    final mx:Float = FlxG.mouse.x;
    final my:Float = FlxG.mouse.y;

    final inside:Bool = mx >= _x && mx <= _x + _width && my >= _y && my <= _y + _height;

    if (inside && FlxG.mouse.wheel != 0)
    {
      scrollBy(-FlxG.mouse.wheel);
    }

    if (!FlxG.mouse.justPressed) return;

    if (!inside)
    {
      releaseFocus();
      return;
    }

    grabFocus();
    placeCaretAt(mx, my);
  }

  /**
   * 点击定位光标。行直接按 `LINE_HEIGHT` 算，列靠「逐字符量宽度找最近的边界」，
   * 这样中英混排的行也能落到看着差不多的位置。
   */
  function placeCaretAt(mx:Float, my:Float):Void
  {
    var row:Int = Std.int((my - (_y + PADDING)) / LINE_HEIGHT) + _firstLine;
    if (row < 0) row = 0;
    if (row >= _lines.length) row = _lines.length - 1;

    var line:String = _lines[row];
    var codeLeft:Float = _x + GUTTER_WIDTH + PADDING;
    var col:Int = 0;
    var best:Int = -1;

    while (col <= line.length)
    {
      var width:Float = measureWidth(line.substr(0, col));
      if (codeLeft + width <= mx) best = col;
      else break;
      col++;
    }

    if (best < 0) best = 0;
    _caret = _lineStarts[row] + best;
    _blinkTimer = 0;
    ensureCaretVisible();
    updateCaret(true);
  }

  // ---- 编辑操作 ----

  function insertText(value:String):Void
  {
    if (value == null || value.length == 0) return;

    _text = _text.substring(0, _caret) + value + _text.substring(_caret);
    _caret += value.length;
    afterEdit();
  }

  function backspace():Void
  {
    if (_caret <= 0) return;
    _text = _text.substring(0, _caret - 1) + _text.substring(_caret);
    _caret--;
    afterEdit();
  }

  function deleteForward():Void
  {
    if (_caret >= _text.length) return;
    _text = _text.substring(0, _caret) + _text.substring(_caret + 1);
    afterEdit();
  }

  function moveCaret(dx:Int, dy:Int):Void
  {
    if (dx != 0)
    {
      var target:Int = _caret + dx;
      if (target < 0) target = 0;
      if (target > _text.length) target = _text.length;
      // 不跨越换行：左右键在行尾应该停住，而不是跳到下一行首。
      var line:Int = lineOfOffset(_caret);
      var start:Int = _lineStarts[line];
      var end:Int = start + _lines[line].length;
      if (target < start) target = start;
      if (target > end) target = end;
      _caret = target;
    }
    else if (dy != 0)
    {
      var line:Int = lineOfOffset(_caret);
      var col:Int = _caret - _lineStarts[line];
      var targetLine:Int = line + dy;
      if (targetLine < 0) targetLine = 0;
      if (targetLine >= _lines.length) targetLine = _lines.length - 1;
      var targetCol:Int = Std.int(Math.min(col, _lines[targetLine].length));
      _caret = _lineStarts[targetLine] + targetCol;
    }

    _blinkTimer = 0;
    ensureCaretVisible();
    updateCaret(true);
  }

  function moveToLineEdge(toEnd:Bool, wholeFile:Bool):Void
  {
    if (wholeFile)
    {
      _caret = toEnd ? _text.length : 0;
    }
    else
    {
      var line:Int = lineOfOffset(_caret);
      _caret = toEnd ? _lineStarts[line] + _lines[line].length : _lineStarts[line];
    }

    _blinkTimer = 0;
    ensureCaretVisible();
    updateCaret(true);
  }

  function scrollBy(direction:Int):Void
  {
    _firstLine += direction;
    clampFirstLine();
    _layoutDirty = true;
  }

  function afterEdit():Void
  {
    rebuildLineCache();
    _blinkTimer = 0;
    ensureCaretVisible();
    _layoutDirty = true;
    updateCaret(true);
    if (onChange != null) onChange();
  }

  // ---- 布局 ----

  function ensureLinePool():Void
  {
    var count:Int = Std.int((_height - PADDING * 2) / LINE_HEIGHT) + 1;
    if (count < 1) count = 1;

    while (_lineTexts.length < count)
    {
      var code:FlxText = new FlxText(0, 0, 200, '', FONT_SIZE);
      code.setFormat(Paths.font('Atlas.ttf'), FONT_SIZE, 0xFFE4E4EE, LEFT);
      code.wordWrap = false;
      code.scrollFactor.set(0, 0);
      // 长行溢出会盖到右边的面板上，所以每行单独裁一下。
      code.clipRect = new FlxRect(0, 0, Math.max(1, _width - GUTTER_WIDTH - PADDING * 2), LINE_HEIGHT);
      add(code);
      _lineTexts.push(code);

      var gutter:FlxText = new FlxText(0, 0, GUTTER_WIDTH - 8, '', FONT_SIZE - 2);
      gutter.setFormat(Paths.font('Atlas.ttf'), FONT_SIZE - 2, 0xFF6B6B7A, RIGHT);
      gutter.scrollFactor.set(0, 0);
      add(gutter);
      _gutterTexts.push(gutter);
    }

    // 尺寸可能在 `setBounds()` 里改过，裁切矩形跟着走。
    for (code in _lineTexts)
    {
      code.clipRect = new FlxRect(0, 0, Math.max(1, _width - GUTTER_WIDTH - PADDING * 2), LINE_HEIGHT);
    }
  }

  function renderVisibleLines():Void
  {
    ensureLinePool();
    clampFirstLine();

    var codeLeft:Float = _x + GUTTER_WIDTH + PADDING;

    for (i in 0..._lineTexts.length)
    {
      var lineIndex:Int = _firstLine + i;
      var code:FlxText = _lineTexts[i];
      var gutter:FlxText = _gutterTexts[i];

      if (lineIndex >= _lines.length)
      {
        code.visible = false;
        gutter.visible = false;
        continue;
      }

      code.visible = true;
      gutter.visible = true;

      var content:String = _lines[lineIndex];
      if (code.text != content) code.text = content;

      code.x = codeLeft;
      code.y = _y + PADDING + i * LINE_HEIGHT;

      var label:String = Std.string(lineIndex + 1);
      if (gutter.text != label) gutter.text = label;
      gutter.x = _x + 4;
      gutter.y = code.y;
    }

    updateCaret(false);
  }

  function updateCaret(force:Bool):Void
  {
    if (_caretBar == null) return;

    var line:Int = lineOfOffset(_caret);
    var col:Int = _caret - _lineStarts[line];

    // 光标滚出视口时不画，免得停在边缘上一动不动。
    if (line < _firstLine || line >= _firstLine + _lineTexts.length)
    {
      _caretBar.visible = false;
      return;
    }

    var row:Int = line - _firstLine;
    var prefixWidth:Float = measureWidth(_lines[line].substr(0, col));

    _caretBar.x = _x + GUTTER_WIDTH + PADDING + prefixWidth;
    _caretBar.y = _y + PADDING + row * LINE_HEIGHT + 2;
    _caretBar.visible = focused && (force || _caretBar.visible);
  }

  function ensureCaretVisible():Void
  {
    var visibleRows:Int = _lineTexts.length > 0 ? _lineTexts.length : 1;
    var line:Int = lineOfOffset(_caret);

    if (line < _firstLine) _firstLine = line;
    else if (line >= _firstLine + visibleRows) _firstLine = line - visibleRows + 1;
  }

  function clampFirstLine():Void
  {
    var visibleRows:Int = _lineTexts.length > 0 ? _lineTexts.length : 1;
    var maxFirst:Int = _lines.length - visibleRows;
    if (maxFirst < 0) maxFirst = 0;
    if (_firstLine > maxFirst) _firstLine = maxFirst;
    if (_firstLine < 0) _firstLine = 0;
  }

  // ---- 文本工具 ----

  function rebuildLineCache():Void
  {
    _lines = _text.split('\n');
    if (_lines.length == 0) _lines = [''];

    _lineStarts = [0];
    var offset:Int = 0;
    for (i in 0..._lines.length - 1)
    {
      offset += _lines[i].length + 1;
      _lineStarts.push(offset);
    }

    if (_caret > _text.length) _caret = _text.length;
    if (_caret < 0) _caret = 0;
  }

  /**
   * 字符偏移 → 行号。二分找到最后一个 `start <= offset`。
   */
  function lineOfOffset(offset:Int):Int
  {
    var low:Int = 0;
    var high:Int = _lineStarts.length - 1;

    while (low < high)
    {
      var mid:Int = (low + high + 1) >> 1;
      if (_lineStarts[mid] <= offset) low = mid;
      else high = mid - 1;
    }

    return low;
  }

  function measureWidth(value:String):Float
  {
    if (value.length == 0) return 0;
    _measure.text = value;
    return _measure.textField.textWidth;
  }

  static function normalizeNewlines(value:String):String
  {
    return StringTools.replace(StringTools.replace(value, '\r\n', '\n'), '\r', '\n');
  }

  // ---- 键盘兜底的键位表 ----

  static final PUNCTUATION:Array<{key:FlxKey, plain:String, shifted:String}> = [
    {key: SPACE, plain: ' ', shifted: ' '},
    {key: PERIOD, plain: '.', shifted: '>'},
    {key: COMMA, plain: ',', shifted: '<'},
    {key: SEMICOLON, plain: ';', shifted: ':'},
    {key: QUOTE, plain: "'", shifted: '"'},
    {key: SLASH, plain: '/', shifted: '?'},
    {key: BACKSLASH, plain: '\\', shifted: '|'},
    {key: LBRACKET, plain: '[', shifted: '{'},
    {key: RBRACKET, plain: ']', shifted: '}'},
    {key: MINUS, plain: '-', shifted: '_'},
    {key: PLUS, plain: '=', shifted: '+'},
    {key: GRAVEACCENT, plain: '`', shifted: '~'},
    {key: NUMPADMULTIPLY, plain: '*', shifted: '*'},
    {key: NUMPADPLUS, plain: '+', shifted: '+'},
    {key: NUMPADMINUS, plain: '-', shifted: '-'},
    {key: NUMPADSLASH, plain: '/', shifted: '/'},
    {key: NUMPADPERIOD, plain: '.', shifted: '.'}
  ];

  static final SHIFTED_DIGITS:Map<String, String> = [
    '1' => '!',
    '2' => '@',
    '3' => '#',
    '4' => '$',
    '5' => '%',
    '6' => '^',
    '7' => '&',
    '8' => '*',
    '9' => '(',
    '0' => ')'
  ];
}
