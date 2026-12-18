package funkin.ui.theme;

/**
 * 主题色预设与派生规则。
 *
 * 全项目的「主题色」只有一个真源：`Preferences.accentColor`（落盘在 `Save.options.accentColor`）。
 * 写入时它顺带把 `Constants.COLOR_ACCENT`（游戏内 HUD）和 `FlatUI.ACCENT`（设置 / Mod 菜单等
 * 扁平界面）一起换掉，所以这里**不需要**再维护第二份状态 —— 本类只负责「有哪些可选颜色」
 * 和「这些颜色怎么用到别的地方」。
 *
 * 派生规则只服务选歌底栏那排色块：底栏原本是 7 个写死的颜色（蓝 / 青 / 绿 / 红 / 赭 / 紫 / 草绿），
 * 如果主题色一换而底栏不变，玩家会觉得「主题没生效」。所以这里按主题色的色相旋转出一组
 * 同饱和度、同亮度的协调色 —— 单色（灰）主题旋转出来还是灰，也是对的。
 */
@:nullSafety
class ThemePresets
{
  /**
   * 引擎默认强调色（`Constants.COLOR_ACCENT` 的初值）。
   *
   * 「恢复默认」按钮回到这个值，而不是回到 `ThemePresets.ALL[0]` —— 以后调预设顺序也不会
   * 悄悄改掉默认观感。
   */
  public static final DEFAULT_COLOR:Int = 0x3B9EFF;

  /**
   * 可选颜色。`label` 是给玩家看的名字，`id` 只用于日志 / 未来的存档迁移。
   */
  public static final ALL:Array<ThemePreset> = [
    {id: 'azure', label: '蔚蓝', color: 0x3B9EFF},
    {id: 'mint', label: '薄荷', color: 0x2FD08A},
    {id: 'amber', label: '琥珀', color: 0xF0A22E},
    {id: 'coral', label: '珊瑚', color: 0xF2603F},
    {id: 'sakura', label: '樱粉', color: 0xF06AA8},
    {id: 'violet', label: '紫罗兰', color: 0x9B6BFF},
    {id: 'lime', label: '青柠', color: 0xA6D62B},
    {id: 'crimson', label: '绯红', color: 0xE23B4E},
    {id: 'slate', label: '极简', color: 0x8A93A6},
  ];

  /**
   * 这个颜色在预设表里的下标；不在表里（玩家自定义 / 旧存档）返回 `-1`。
   */
  public static function indexOf(color:Int):Int
  {
    for (i in 0...ALL.length)
    {
      if ((ALL[i].color & 0xFFFFFF) == (color & 0xFFFFFF)) return i;
    }
    return -1;
  }

  /**
   * 给状态行显示的名字。不在预设表里就写成 `自定义 #RRGGBB`。
   */
  public static function labelFor(color:Int):String
  {
    final index:Int = indexOf(color);
    if (index >= 0) return ALL[index].label;
    return '自定义 #${hex(color)}';
  }

  /** `0xRRGGBB` → `RRGGBB`（大写）。 */
  public static function hex(color:Int):String
  {
    final value:String = StringTools.hex(color & 0xFFFFFF, 6);
    return value.toUpperCase();
  }

  /**
   * 选歌底栏那排色块（8 个）。
   *
   * 第一颗就是主题色本身（返回），后面按色相均匀铺开。饱和度太低（灰）时提到 0.55，
   * 否则一排灰块看起来像「按钮全禁用了」。
   */
  public static function barPalette(?color:Null<Int> = null):Array<Int>
  {
    final base:Int = color ?? DEFAULT_COLOR;
    // 9 个偏移对应选歌底栏的 9 颗按钮（`FreeplayBottomBar.BUTTON_COUNT`）。
    // 少一个的话最后一颗会退回写死的紫色，整排看起来像掉了色。
    final offsets:Array<Float> = [0, 26, 52, 78, 116, 154, 196, 232, 262];

    final result:Array<Int> = [];
    for (offset in offsets)
    {
      result.push(shiftHue(base, offset, 0.55, 0.58));
    }
    return result;
  }

  /**
   * 在 `color` 上旋转 `degrees` 度色相，饱和度 / 亮度抬到下限以上。
   *
   * 自己算 HSV 而不是调 `FlxColor.getHSB`：那个 API 的色相单位（0..360 vs 0..1）在不同
   * flixel 版本之间不统一，直接用会出现「旋转 26 度结果完全没变」的静默错误。
   */
  public static function shiftHue(color:Int, degrees:Float, satFloor:Float, valFloor:Float):Int
  {
    final r:Float = ((color >> 16) & 0xFF) / 255;
    final g:Float = ((color >> 8) & 0xFF) / 255;
    final b:Float = (color & 0xFF) / 255;

    final max:Float = Math.max(r, Math.max(g, b));
    final min:Float = Math.min(r, Math.min(g, b));
    final delta:Float = max - min;

    var v:Float = max;
    var s:Float = max <= 0 ? 0 : delta / max;
    var h:Float = 0;

    if (delta > 0)
    {
      if (max == r) h = ((g - b) / delta) % 6;
      else if (max == g) h = (b - r) / delta + 2;
      else h = (r - g) / delta + 4;
      h /= 6;
      if (h < 0) h += 1;
    }

    h = (h + degrees / 360) % 1;
    if (h < 0) h += 1;

    s = Math.max(s, satFloor);
    v = Math.min(0.88, Math.max(v, valFloor));

    return hsvToInt(h, s, v);
  }

  static function hsvToInt(h:Float, s:Float, v:Float):Int
  {
    final i:Int = Std.int(h * 6) % 6;
    final f:Float = h * 6 - Math.floor(h * 6);
    final p:Float = v * (1 - s);
    final q:Float = v * (1 - f * s);
    final t:Float = v * (1 - (1 - f) * s);

    final r:Float = switch (i)
    {
      case 0: v;
      case 1: q;
      case 2: p;
      case 3: p;
      case 4: t;
      default: v;
    };
    final g:Float = switch (i)
    {
      case 0: t;
      case 1: v;
      case 2: v;
      case 3: q;
      case 4: p;
      default: p;
    };
    final b:Float = switch (i)
    {
      case 0: p;
      case 1: p;
      case 2: t;
      case 3: v;
      case 4: v;
      default: q;
    };

    final ri:Int = Std.int(Math.max(0, Math.min(255, Math.round(r * 255))));
    final gi:Int = Std.int(Math.max(0, Math.min(255, Math.round(g * 255))));
    final bi:Int = Std.int(Math.max(0, Math.min(255, Math.round(b * 255))));
    return (ri << 16) | (gi << 8) | bi;
  }

  /**
   * 这个底色上该用深字还是浅字（按感知亮度）。主题色当背景时（选中的色卡）用它决定
   * 勾选标记的颜色，避免「亮黄底上画白勾」。
   */
  public static function contrastText(color:Int):Int
  {
    final r:Int = (color >> 16) & 0xFF;
    final g:Int = (color >> 8) & 0xFF;
    final b:Int = color & 0xFF;
    final luminance:Float = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
    return luminance > 0.62 ? 0xFF14161C : 0xFFFFFFFF;
  }
}

typedef ThemePreset =
{
  var id:String;
  var label:String;
  var color:Int;
}
