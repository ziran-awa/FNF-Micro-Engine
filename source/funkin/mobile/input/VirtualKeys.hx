package funkin.mobile.input;

import flixel.FlxG;
import flixel.input.keyboard.FlxKey;
import flixel.util.FlxColor;
import funkin.play.notes.NoteDirection;
import openfl.events.KeyboardEvent;

/**
 * 键盘映射网格里的一格。
 *
 * `key` 是 `FlxKey` 的常量名（`FlxKey.fromString` 能认的名字）；`null` 表示这一格是空隙，
 * 只占宽度、不可点。`width` 是相对宽度单位，默认 1 —— 和真实键盘一样，退格、Shift、空格更宽。
 */
typedef VirtualKeyCell =
{
  ?key:String,
  ?label:String,
  ?width:Float
}

/**
 * 触屏自定义按键的「映射」。
 *
 * 一个自定义按键可以映射成两种东西：
 * - `note:left/down/up/right` —— 走游戏自己的 `Controls`（玩家改键后依然生效），和内置按键一样；
 * - `key:<FlxKey 名字>` —— 合成一次真实键盘事件，让任何读键盘的代码都能收到：`FlxG.keys`、
 *   `Controls` 里的键盘绑定、Psych Lua 的 `keyPressed` 回调都算在内。
 *
 * 为什么合成键盘事件而不是直接改 `FlxG.keys` 的状态：Flixel 的键盘状态只有 `FlxKeyManager`
 * 自己写（它监听 `FlxG.stage` 的 KEY_DOWN/KEY_UP），派发同样的事件是唯一能同时喂饱
 * "每帧轮询 justPressed" 和 "事件回调" 两套用法的做法。
 */
class VirtualKeys
{
  public static final NOTE_PREFIX:String = 'note:';
  public static final KEY_PREFIX:String = 'key:';

  /**
   * 四个方向在自定义按键里的默认颜色，与内置 `FunkinHitbox` 的方案配色一致（左/下/上/右）。
   */
  public static final DIRECTION_COLORS:Array<FlxColor> = [0xFFC34B9A, 0xFF00FFFF, 0xFF12FB06, 0xFFF9393F];

  /**
   * 键盘映射用的颜色（紫色），和四个方向区分开。
   */
  public static final KEY_COLOR:FlxColor = 0xFF8A7BFF;

  /**
   * 方向 → 它在 `DIRECTION_COLORS` 里的序号。
   */
  public static function directionIndex(direction:NoteDirection):Int
  {
    return switch (direction)
    {
      case NoteDirection.DOWN: 1;
      case NoteDirection.UP: 2;
      case NoteDirection.RIGHT: 3;
      default: 0;
    };
  }

  public static function noteMap(direction:NoteDirection):String
  {
    final name:String = switch (direction)
    {
      case NoteDirection.DOWN: 'down';
      case NoteDirection.UP: 'up';
      case NoteDirection.RIGHT: 'right';
      default: 'left';
    };

    return NOTE_PREFIX + name;
  }

  public static function keyMap(key:FlxKey):String
  {
    if (key == FlxKey.NONE) return keyMap(FlxKey.SPACE);
    return KEY_PREFIX + FlxKey.toStringMap.get(key);
  }

  public static function isNoteMap(map:String):Bool
  {
    return map != null && map.startsWith(NOTE_PREFIX);
  }

  public static function directionOf(map:String):NoteDirection
  {
    if (map == null) return NoteDirection.LEFT;

    return switch (map.substr(NOTE_PREFIX.length).toLowerCase())
    {
      case 'down': NoteDirection.DOWN;
      case 'up': NoteDirection.UP;
      case 'right': NoteDirection.RIGHT;
      default: NoteDirection.LEFT;
    };
  }

  public static function keyOf(map:String):FlxKey
  {
    if (map == null || !map.startsWith(KEY_PREFIX)) return FlxKey.NONE;

    final name:String = map.substr(KEY_PREFIX.length);
    return name.length == 0 ? FlxKey.NONE : FlxKey.fromString(name);
  }

  /**
   * 按键配色：方向按键按方向取色，键盘映射用紫色。
   */
  public static function colorOf(map:String):FlxColor
  {
    if (map != null && map.startsWith(KEY_PREFIX)) return KEY_COLOR;
    return DIRECTION_COLORS[directionIndex(directionOf(map))];
  }

  /**
   * 界面上显示的名字：`←` / `空格` / `A`。
   */
  public static function describe(map:String):String
  {
    if (map == null || map.length == 0) return '未设置';

    if (isNoteMap(map))
    {
      return switch (directionOf(map))
      {
        case NoteDirection.DOWN: '↓';
        case NoteDirection.UP: '↑';
        case NoteDirection.RIGHT: '→';
        default: '←';
      };
    }

    final key:FlxKey = keyOf(map);
    return key == FlxKey.NONE ? '未设置' : keyLabel(key);
  }

  static final KEY_LABELS:Map<String, String> = [
    'SPACE' => '空格',
    'ENTER' => '回车',
    'ESCAPE' => 'Esc',
    'TAB' => 'Tab',
    'BACKSPACE' => '退格',
    'SHIFT' => 'Shift',
    'CONTROL' => 'Ctrl',
    'ALT' => 'Alt',
    'LEFT' => '←',
    'RIGHT' => '→',
    'UP' => '↑',
    'DOWN' => '↓',
    'COMMA' => ',',
    'PERIOD' => '.',
    'SLASH' => '/',
    'SEMICOLON' => ';',
    'QUOTE' => "'",
    'BRACKETLEFT' => '[',
    'BRACKETRIGHT' => ']',
    'BACKSLASH' => '\\',
    'MINUS' => '-',
    'PLUS' => '+',
  ];

  public static function keyLabel(key:FlxKey):String
  {
    final name:Null<String> = FlxKey.toStringMap.get(key);
    if (name == null) return '?';

    final mapped:Null<String> = KEY_LABELS.get(name);
    if (mapped != null) return mapped;

    // 数字键在 FlxKey 里叫 ZERO..NINE，显示成 0..9。
    final digitIndex:Int = DIGIT_NAMES.indexOf(name);
    if (digitIndex >= 0) return Std.string(digitIndex);

    if (name.startsWith('NUMBER_')) return name.substr('NUMBER_'.length);
    if (name.startsWith('NUMPAD')) return '小键盘' + name.substr('NUMPAD'.length);

    return name;
  }

  static final DIGIT_NAMES:Array<String> = ['ZERO', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT', 'NINE'];

  /**
   * 键盘页里的可选键，按顺序排成网格。
   */
  public static function keyChoices():Array<FlxKey>
  {
    var result:Array<FlxKey> = [
      FlxKey.SPACE, FlxKey.ENTER, FlxKey.ESCAPE, FlxKey.TAB, FlxKey.BACKSPACE, FlxKey.SHIFT, FlxKey.CONTROL, FlxKey.ALT
    ];

    for (code in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
    {
      result.push(FlxKey.fromString(code));
    }

    // 数字键在 FlxKey 里的名字是 ZERO..NINE，不是 NUMBER_0。
    for (name in DIGIT_NAMES)
    {
      result.push(FlxKey.fromString(name));
    }

    // 同一批按键可能因为别名重复，去掉后再用。
    var unique:Array<FlxKey> = [];
    for (key in result)
    {
      if (key != FlxKey.NONE && !unique.contains(key)) unique.push(key);
    }
    return unique;
  }

  /**
   * 键盘映射面板的布局，按真实键盘的排法来：功能键 / 数字 / QWERTY / ASDF / ZXCV / 底部修饰键。
   *
   * 每格的 `width` 是相对宽度单位（空格最宽、字母最窄），画的时候乘同一个 unit 就能保持
   * 「键帽比例像键盘」，换屏幕宽度也不会散架。
   */
  public static final KEY_LAYOUT:Array<Array<VirtualKeyCell>> = [
    [
      {key: 'ESCAPE', label: 'Esc', width: 1.3},
      {key: 'F1'}, {key: 'F2'}, {key: 'F3'}, {key: 'F4'},
      {key: 'F5'}, {key: 'F6'}, {key: 'F7'}, {key: 'F8'},
      {key: 'F9'}, {key: 'F10'}, {key: 'F11'}, {key: 'F12'},
    ],
    [
      {key: 'GRAVEACCENT', label: '`'},
      {key: 'ZERO', label: '0'}, {key: 'ONE', label: '1'}, {key: 'TWO', label: '2'}, {key: 'THREE', label: '3'},
      {key: 'FOUR', label: '4'}, {key: 'FIVE', label: '5'}, {key: 'SIX', label: '6'}, {key: 'SEVEN', label: '7'},
      {key: 'EIGHT', label: '8'}, {key: 'NINE', label: '9'},
      {key: 'MINUS', label: '-'}, {key: 'PLUS', label: '='},
      {key: 'BACKSPACE', label: '退格', width: 1.9},
    ],
    [
      {key: 'TAB', label: 'Tab', width: 1.5},
      {key: 'Q'}, {key: 'W'}, {key: 'E'}, {key: 'R'}, {key: 'T'}, {key: 'Y'}, {key: 'U'}, {key: 'I'}, {key: 'O'}, {key: 'P'},
      {key: 'BRACKETLEFT', label: '['}, {key: 'BRACKETRIGHT', label: ']'},
      {key: 'BACKSLASH', label: '\\', width: 1.4},
    ],
    [
      {key: 'CAPSLOCK', label: 'Caps', width: 1.7},
      {key: 'A'}, {key: 'S'}, {key: 'D'}, {key: 'F'}, {key: 'G'}, {key: 'H'}, {key: 'J'}, {key: 'K'}, {key: 'L'},
      {key: 'SEMICOLON', label: ';'}, {key: 'QUOTE', label: '\''},
      {key: 'ENTER', label: '回车', width: 2.1},
    ],
    [
      {key: 'SHIFT', label: 'Shift', width: 2.1},
      {key: 'Z'}, {key: 'X'}, {key: 'C'}, {key: 'V'}, {key: 'B'}, {key: 'N'}, {key: 'M'},
      {key: 'COMMA', label: ','}, {key: 'PERIOD', label: '.'}, {key: 'SLASH', label: '/'},
      {key: 'SHIFT', label: 'Shift', width: 1.7},
    ],
    [
      {key: 'CONTROL', label: 'Ctrl', width: 1.3},
      {key: 'ALT', label: 'Alt', width: 1.3},
      {key: 'SPACE', label: '空格', width: 5.2},
      {key: 'ALT', label: 'Alt', width: 1.3},
      {key: 'CONTROL', label: 'Ctrl', width: 1.3},
      {key: 'DELETE', label: 'Del'},
      {key: 'LEFT', label: '←'}, {key: 'DOWN', label: '↓'}, {key: 'UP', label: '↑'}, {key: 'RIGHT', label: '→'},
    ],
  ];

  /**
   * 一格布局 → 真正要画的键（占位格返回 `null`）。
   */
  public static function cellKey(cell:VirtualKeyCell):FlxKey
  {
    if (cell == null || cell.key == null) return FlxKey.NONE;
    return FlxKey.fromString(cell.key);
  }

  public static function cellLabel(cell:VirtualKeyCell):String
  {
    if (cell == null) return '';
    if (cell.label != null) return cell.label;
    final key:FlxKey = cellKey(cell);
    return key == FlxKey.NONE ? '' : keyLabel(key);
  }

  /**
   * 同一个键被多个自定义按键同时按住时，只在 0→1 时派发按下、1→0 时派发松开。
   */
  static var pressCounts:Map<Int, Int> = [];

  public static function press(key:FlxKey):Void
  {
    if (key == FlxKey.NONE) return;

    final code:Int = cast key;
    final count:Int = pressCounts.get(code) ?? 0;
    pressCounts.set(code, count + 1);

    if (count == 0) dispatch(key, true);
  }

  public static function release(key:FlxKey):Void
  {
    if (key == FlxKey.NONE) return;

    final code:Int = cast key;
    final count:Int = pressCounts.get(code) ?? 0;
    if (count <= 1)
    {
      pressCounts.remove(code);
      if (count == 1) dispatch(key, false);
      return;
    }

    pressCounts.set(code, count - 1);
  }

  /**
   * 松开全部合成键（切场景时调用，免得某个键永远卡在按下状态）。
   */
  public static function releaseAll():Void
  {
    final codes:Array<Int> = [for (code in pressCounts.keys()) code];
    for (code in codes)
    {
      pressCounts.remove(code);
      dispatch(cast code, false);
    }
  }

  static function dispatch(key:FlxKey, down:Bool):Void
  {
    final stage:Null<openfl.display.Stage> = FlxG.stage;
    if (stage == null) return;

    final code:Int = cast key;
    final event:KeyboardEvent = new KeyboardEvent(down ? KeyboardEvent.KEY_DOWN : KeyboardEvent.KEY_UP, true, false, 0, code);
    stage.dispatchEvent(event);
  }
}
