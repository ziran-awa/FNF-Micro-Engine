package funkin.ui.freeplay;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import funkin.ui.MusicBeatSubState;
import funkin.util.HapticUtil;
import funkin.util.L10n;
import funkin.util.TouchUtil;

/**
 * 单曲设置弹窗（Freeplay 详情面板 →「设置」）。
 *
 * 仿 source-nf `GameplayChangersSubstate` 的极简菜单风格：
 * - 全屏 0.6 黑色遮罩，没有卡片底板/圆角面板/按钮；
 * - 一列大号选项文字，数值直接贴在文字右侧；选中行 alpha 1，其余 0.6；
 * - ↑/↓ 选择、←/→ 调节（浮点按住 0.5 秒后连续滑动）、确认 切换开关、
 *   RESET 重置本曲全部设置、BACK 保存并关闭；
 * - 鼠标：点击行选择并调节、滚轮上下选择、点击行外关闭。
 *
 * 数值按歌存（`Preferences.songScrollSpeedKey`），换一首歌就是另一套值。
 * 仍直接继承 {@link MusicBeatSubState}，并使用独立相机盖在 Freeplay 之上。
 */
class SongSettingsSubState extends MusicBeatSubState
{
  /** 按住 ←/→ 多久之后进入连续调节（同 source-nf 的 0.5s）。 */
  static inline final HOLD_DELAY:Float = 0.5;
  /** 打开瞬间的输入保护，防止开弹窗的那一下点击立刻关掉它。 */
  static inline final INPUT_DELAY:Float = 0.12;

  static inline final TEXT_MAIN:Int = 0xFFFFFFFF;
  static inline final TEXT_DIM:Int = 0xFF8A93A6;

  final songTitle:String;
  final songKey:String;
  final onChanged:Null<Void->Void>;

  var popupCam:Null<FlxCamera> = null;
  var canvas:FlxSpriteGroup;
  var overlay:FlxSprite;

  var headerText:Null<FlxText> = null;
  var subtitleText:Null<FlxText> = null;
  var hintText:Null<FlxText> = null;

  var options:Array<SongOptionDef> = [];
  var optionLabels:Array<FlxText> = [];
  var optionValues:Array<FlxText> = [];
  var rowY:Array<Float> = [];
  var rowLeft:Float = 0;
  var rowRight:Float = 0;
  var rowPitch:Float = 52;
  var curSelected:Int = 0;

  var holdDirection:Int = 0;
  var holdTime:Float = 0;
  var holdValue:Float = 1;
  var openTime:Float = 0;
  var closing:Bool = false;

  public function new(songTitle:String, songKey:String, ?onChanged:Null<Void->Void>)
  {
    super(FlxColor.TRANSPARENT);
    this.songTitle = songTitle != null ? songTitle : '';
    this.songKey = songKey;
    this.onChanged = onChanged;
  }

  override function create():Void
  {
    super.create();

    // 后加入相机列表 ⇒ 永远盖在 Freeplay 的 funnyCam 之上。
    popupCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
    popupCam.bgColor = FlxColor.TRANSPARENT;
    FlxG.cameras.add(popupCam, false);
    cameras = [popupCam];

    canvas = new FlxSpriteGroup();
    canvas.cameras = [popupCam];
    add(canvas);

    buildOptions();
    buildLayout();

    // source-nf 的菜单没有弹性缩放，只做非常轻的淡入。
    canvas.alpha = 0;
    FlxTween.tween(canvas, {alpha: 1}, 0.12, {ease: FlxEase.quadOut});

    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
  }

  // ------------------------------------------------------------------
  // 选项数据
  // ------------------------------------------------------------------

  function buildOptions():Void
  {
    final key:String = songKey;

    // 1. 滚动速度
    addFloatOption(L10n.t('freeplay.ui_滚动速度_f74e45'), Preferences.NOTE_SPEED_MIN, Preferences.NOTE_SPEED_MAX,
      Preferences.NOTE_SPEED_STEP, 2.0, 'X', 1.0, () -> Preferences.getSongScrollSpeed(key), v -> Preferences.setSongScrollSpeed(key, v, false));

    // 2. 游戏速度（音频/谱面播放倍率）
    addFloatOption(L10n.t('freeplay.ui_游戏速度_7c2a91'), Preferences.SONG_TIMESCALE_MIN, Preferences.SONG_TIMESCALE_MAX,
      Preferences.SONG_TIMESCALE_STEP, 1.0, 'X', 1.0, () -> Preferences.getSongPlaybackRate(key), v -> Preferences.setSongPlaybackRate(key, v, false));

    // 3. 滚动方向
    addEnumOption(L10n.t('freeplay.ui_滚动方向_9e3f10'), ['', 'down', 'up'], [
      L10n.t('freeplay.ui_跟随全局_0b71aa'),
      L10n.t('options.ui_下落式_260e1b'),
      L10n.t('freeplay.ui_上滚式_4f2bc8')
    ], '', () -> Preferences.getSongScrollMode(key), v -> Preferences.setSongScrollMode(key, Std.string(v), false));

    // 4. 生命回复倍率
    addFloatOption(L10n.t('freeplay.ui_生命回复倍率_8d1c42'), Preferences.SONG_HEALTH_MULT_MIN, Preferences.SONG_HEALTH_MULT_MAX,
      Preferences.SONG_HEALTH_MULT_STEP, 1.0, 'X', 1.0, () -> Preferences.getSongHealthGain(key), v -> Preferences.setSongHealthGain(key, v, false));

    // 5. 生命扣除倍率
    addFloatOption(L10n.t('freeplay.ui_生命扣除倍率_2ae6d0'), Preferences.SONG_HEALTH_MULT_MIN, Preferences.SONG_HEALTH_MULT_MAX,
      Preferences.SONG_HEALTH_MULT_STEP, 1.0, 'X', 1.0, () -> Preferences.getSongHealthLoss(key), v -> Preferences.setSongHealthLoss(key, v, false));

    // 6. 失误即死
    addBoolOption(L10n.t('freeplay.ui_失误即死_5c9b77'), false, () -> Preferences.getSongInstakill(key), v -> Preferences.setSongInstakill(key, v, false));

    // 7. 练习模式
    addBoolOption(L10n.t('freeplay.ui_练习模式_3d0f5e'), false, () -> Preferences.getSongPractice(key), v -> Preferences.setSongPractice(key, v, false));

    // 8. 自动游玩
    addBoolOption(L10n.t('freeplay.ui_自动游玩_6b8e21'), false, () -> Preferences.getSongBotplay(key), v -> Preferences.setSongBotplay(key, v, false));
  }

  function addFloatOption(label:String, minV:Float, maxV:Float, step:Float, holdSpeed:Float, suffix:String, defaultVal:Float,
    getter:Void->Dynamic, setter:Dynamic->Void):Void
  {
    options.push({
      label: label,
      kind: 'float',
      getValue: getter,
      setValue: setter,
      minV: minV,
      maxV: maxV,
      step: step,
      holdSpeed: holdSpeed,
      suffix: suffix,
      defaultValue: defaultVal,
      values: [],
      labels: []
    });
  }

  function addEnumOption(label:String, values:Array<String>, labels:Array<String>, defaultVal:String,
    getter:Void->Dynamic, setter:Dynamic->Void):Void
  {
    options.push({
      label: label,
      kind: 'enum',
      getValue: getter,
      setValue: setter,
      minV: 0,
      maxV: 0,
      step: 1,
      holdSpeed: 0,
      suffix: '',
      defaultValue: defaultVal,
      values: values,
      labels: labels
    });
  }

  function addBoolOption(label:String, defaultVal:Bool, getter:Void->Dynamic, setter:Dynamic->Void):Void
  {
    options.push({
      label: label,
      kind: 'bool',
      getValue: getter,
      setValue: setter,
      minV: 0,
      maxV: 0,
      step: 1,
      holdSpeed: 0,
      suffix: '',
      defaultValue: defaultVal,
      values: [],
      labels: []
    });
  }

  function formatOptionValue(opt:SongOptionDef):String
  {
    final value:Dynamic = opt.getValue();
    switch (opt.kind)
    {
      case 'float':
        return formatValue(cast(value, Float)) + opt.suffix;
      case 'enum':
        final idx:Int = opt.values.indexOf(Std.string(value));
        if (idx >= 0 && idx < opt.labels.length) return opt.labels[idx];
        return opt.labels.length > 0 ? opt.labels[0] : '';
      case 'bool':
        return cast(value, Bool) ? L10n.t('options.ui_开启_cc42dd') : L10n.t('options.ui_关闭_b15d91');
      default:
        return Std.string(value);
    }
  }

  inline function formatValue(value:Float):String
  {
    final text:String = Std.string(FlxMath.roundDecimal(value, 2));
    final dot:Int = text.indexOf('.');
    if (dot < 0) return text + '.00';
    final decimals:Int = text.length - dot - 1;
    if (decimals == 0) return text + '00';
    if (decimals == 1) return text + '0';
    return text;
  }

  // ------------------------------------------------------------------
  // 布局（仿 source-nf：一列大号文字 + 右侧紧贴的值）
  // ------------------------------------------------------------------

  function buildLayout():Void
  {
    // 全屏黑色 0.6 遮罩（source-nf: bg.alpha = 0.6）。
    overlay = new FlxSprite(0, 0);
    overlay.makeGraphic(FlxG.width + 4, FlxG.height + 4, 0x99000000);
    overlay.scrollFactor.set(0, 0);
    overlay.active = false;
    canvas.add(overlay);

    // 顶部：极轻的标题与曲名。
    headerText = makeText(0, 36, 30, TEXT_MAIN);
    headerText.text = L10n.t('freeplay.ui_歌曲设置_2a7f31');
    headerText.alpha = 0.92;
    canvas.add(headerText);
    headerText.x = Math.round((FlxG.width - measureText(headerText)) * 0.5);

    subtitleText = makeText(0, 76, 18, TEXT_DIM);
    subtitleText.text = songTitle;
    canvas.add(subtitleText);
    subtitleText.x = Math.round((FlxG.width - measureText(subtitleText)) * 0.5);

    final count:Int = options.length;
    final top:Float = 118;
    final bottom:Float = FlxG.height - 74;
    rowPitch = Math.max(34, Math.min(58, (bottom - top) / Math.max(1, count)));
    final fontSize:Int = Std.int(Math.max(20, Math.min(34, rowPitch * 0.56)));

    // 先建文字，量出最长标签与最长值，整块居中。
    optionLabels = [];
    optionValues = [];
    rowY = [];

    var maxLabelW:Float = 0;
    var maxValueW:Float = 0;
    for (i in 0...count)
    {
      final opt:SongOptionDef = options[i];
      final label:FlxText = makeText(0, 0, fontSize, TEXT_MAIN);
      label.text = opt.label;
      canvas.add(label);
      optionLabels.push(label);

      final value:FlxText = makeText(0, 0, fontSize, TEXT_MAIN);
      value.text = formatOptionValue(opt);
      canvas.add(value);
      optionValues.push(value);

      maxLabelW = Math.max(maxLabelW, measureText(label));
      maxValueW = Math.max(maxValueW, measureText(value));
    }

    final gap:Float = Math.round(fontSize * 1.1);
    final blockW:Float = maxLabelW + gap + maxValueW;
    final labelX:Float = Math.max(60, Math.round((FlxG.width - blockW) * 0.5));
    final valueX:Float = labelX + maxLabelW + gap;

    final totalH:Float = (count - 1) * rowPitch;
    final startY:Float = Math.round((top + bottom) * 0.5 - totalH * 0.5 - fontSize * 0.6);

    for (i in 0...count)
    {
      final y:Float = startY + i * rowPitch;
      rowY.push(y);
      optionLabels[i].setPosition(labelX, y);
      optionValues[i].setPosition(valueX, y);
    }

    rowLeft = labelX - 28;
    rowRight = Math.min(FlxG.width - 24, Math.max(valueX + maxValueW + 60, FlxG.width * 0.78));

    // 底部按键提示。
    hintText = makeText(0, FlxG.height - 46, 15, TEXT_DIM);
    hintText.text = L10n.t('freeplay.ui_上下选择左右调节确认切换_91a4c6');
    canvas.add(hintText);
    hintText.x = Math.round((FlxG.width - measureText(hintText)) * 0.5);

    applyValues();
  }

  function makeText(x:Float, y:Float, size:Int, color:Int):FlxText
  {
    final txt:FlxText = new FlxText(x, y, 0, '', size);
    txt.font = Paths.UI_FONT_PATH;
    txt.color = color;
    txt.scrollFactor.set(0, 0);
    txt.active = false;
    return txt;
  }

  function measureText(txt:FlxText):Float
  {
    if (txt == null) return 0;
    final field = txt.textField;
    if (field != null && field.textWidth > 0) return field.textWidth;
    return txt.width;
  }

  function applyValues():Void
  {
    for (i in 0...options.length)
    {
      if (i >= optionValues.length) continue;
      optionValues[i].text = formatOptionValue(options[i]);
    }
    refreshSelection();
  }

  function refreshSelection():Void
  {
    for (i in 0...optionLabels.length)
    {
      final selected:Bool = (i == curSelected);
      final alpha:Float = selected ? 1.0 : 0.6;
      if (optionLabels[i].alpha != alpha) optionLabels[i].alpha = alpha;
      if (optionValues[i].alpha != alpha) optionValues[i].alpha = alpha;
    }
  }

  // ------------------------------------------------------------------
  // 修改数值
  // ------------------------------------------------------------------

  function notifyChanged(playSound:Bool = true):Void
  {
    if (playSound) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
    HapticUtil.vibrate(0, 0.01, 0.35);
    if (onChanged != null) onChanged();
  }

  function setFloatValue(opt:SongOptionDef, value:Float, playSound:Bool = true):Bool
  {
    if (value < opt.minV) value = opt.minV;
    if (value > opt.maxV) value = opt.maxV;
    value = Math.round(value / opt.step) * opt.step;
    value = Math.round(value * 100) / 100;

    final before:Float = cast(opt.getValue(), Float);
    if (Math.abs(before - value) < 0.0001) return false;

    opt.setValue(value);
    applyValues();
    notifyChanged(playSound);
    return true;
  }

  function stepFloat(opt:SongOptionDef, dir:Int, playSound:Bool = true):Void
  {
    final before:Float = cast(opt.getValue(), Float);
    setFloatValue(opt, before + dir * opt.step, playSound);
    holdValue = cast(opt.getValue(), Float);
  }

  function cycleEnum(opt:SongOptionDef, dir:Int):Void
  {
    final len:Int = opt.values.length;
    if (len <= 0) return;

    var idx:Int = opt.values.indexOf(Std.string(opt.getValue()));
    if (idx < 0) idx = 0;
    idx = ((idx + dir) % len + len) % len;
    opt.setValue(opt.values[idx]);
    applyValues();
    notifyChanged(true);
  }

  function toggleBool(opt:SongOptionDef):Void
  {
    final before:Bool = cast(opt.getValue(), Bool);
    opt.setValue(!before);
    applyValues();
    notifyChanged(true);
  }

  function adjustOption(opt:SongOptionDef, dir:Int, playSound:Bool = true):Void
  {
    switch (opt.kind)
    {
      case 'float':
        stepFloat(opt, dir, playSound);
      case 'enum':
        cycleEnum(opt, dir);
      case 'bool':
        toggleBool(opt);
      default:
    }
  }

  function resetAll():Void
  {
    for (opt in options)
    {
      switch (opt.kind)
      {
        case 'float':
          opt.setValue(opt.defaultValue);
        case 'enum':
          opt.setValue(opt.defaultValue);
        case 'bool':
          opt.setValue(opt.defaultValue);
        default:
      }
    }
    holdDirection = 0;
    holdTime = 0;
    final current = options.length > 0 ? options[curSelected] : null;
    if (current != null && current.kind == 'float') holdValue = cast(current.getValue(), Float);

    applyValues();
    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.5);
    HapticUtil.vibrate(0, 0.02, 0.5);
    if (onChanged != null) onChanged();
  }

  // ------------------------------------------------------------------
  // 生命周期
  // ------------------------------------------------------------------

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    openTime += elapsed;
    if (openTime < INPUT_DELAY || closing) return;

    if (controls.BACK)
    {
      dismiss();
      return;
    }

    if (controls.RESET)
    {
      resetAll();
      return;
    }

    if (controls.ACCEPT_P)
    {
      final opt:SongOptionDef = options[curSelected];
      if (opt != null && opt.kind == 'bool') toggleBool(opt);
      return;
    }

    if (handleSelectionInput()) return;
    if (handleAdjustInput(elapsed)) return;
    handlePointer();
  }

  function changeSelection(change:Int):Void
  {
    if (options.length == 0) return;
    curSelected = ((curSelected + change) % options.length + options.length) % options.length;
    holdDirection = 0;
    holdTime = 0;
    final opt:SongOptionDef = options[curSelected];
    if (opt.kind == 'float') holdValue = cast(opt.getValue(), Float);
    refreshSelection();
    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
  }

  function handleSelectionInput():Bool
  {
    if (controls.UI_UP_P)
    {
      changeSelection(-1);
      return true;
    }
    if (controls.UI_DOWN_P)
    {
      changeSelection(1);
      return true;
    }
    return false;
  }

  /** 仿 source-nf：浮点按下立刻 ±step；按住超过 0.5s 后以若干单位/秒连续滑动并取整。 */
  function handleAdjustInput(elapsed:Float):Bool
  {
    final opt:SongOptionDef = options[curSelected];
    if (opt == null) return false;

    final leftHeld:Bool = controls.UI_LEFT;
    final rightHeld:Bool = controls.UI_RIGHT;
    final leftPressed:Bool = controls.UI_LEFT_P;
    final rightPressed:Bool = controls.UI_RIGHT_P;

    if (!leftHeld && !rightHeld)
    {
      if (holdDirection != 0)
      {
        if (opt.kind == 'float' && holdTime > HOLD_DELAY) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
        holdDirection = 0;
        holdTime = 0;
        if (opt.kind == 'float') holdValue = cast(opt.getValue(), Float);
      }
      return false;
    }

    final dir:Int = leftHeld ? -1 : 1;

    switch (opt.kind)
    {
      case 'float':
        if (leftPressed || rightPressed || holdDirection != dir)
        {
          holdDirection = dir;
          holdTime = 0;
          holdValue = cast(opt.getValue(), Float);
          stepFloat(opt, dir, true);
          return true;
        }

        holdTime += elapsed;
        if (holdTime > HOLD_DELAY)
        {
          holdValue += dir * opt.holdSpeed * elapsed;
          if (holdValue < opt.minV) holdValue = opt.minV;
          if (holdValue > opt.maxV) holdValue = opt.maxV;
          final quantized:Float = Math.round(Math.round(holdValue / opt.step) * opt.step * 100) / 100;
          setFloatValue(opt, quantized, false);
        }
        return true;

      case 'enum':
        if (leftPressed || rightPressed) cycleEnum(opt, dir);
        return true;

      case 'bool':
        if (leftPressed || rightPressed) toggleBool(opt);
        return true;

      default:
        return true;
    }
  }

  function pointerX():Float
  {
    return TouchUtil.touch != null ? TouchUtil.touch.x : FlxG.mouse.x;
  }

  function pointerY():Float
  {
    return TouchUtil.touch != null ? TouchUtil.touch.y : FlxG.mouse.y;
  }

  function rowAt(x:Float, y:Float):Int
  {
    if (x < rowLeft || x > rowRight) return -1;
    for (i in 0...rowY.length)
    {
      final top:Float = rowY[i] - rowPitch * 0.15;
      if (y >= top && y <= top + rowPitch) return i;
    }
    return -1;
  }

  function handlePointer():Void
  {
    if (popupCam == null) return;

    // 滚轮：上下切换选中行。
    if (FlxG.mouse.wheel != 0)
    {
      changeSelection(FlxG.mouse.wheel > 0 ? -1 : 1);
      return;
    }

    if (!TouchUtil.pressAction()) return;

    final x:Float = pointerX();
    final y:Float = pointerY();
    final hit:Int = rowAt(x, y);

    if (hit >= 0)
    {
      final changedRow:Bool = (hit != curSelected);
      if (changedRow)
      {
        curSelected = hit;
        holdDirection = 0;
        holdTime = 0;
        refreshSelection();
        FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
      }

      final opt:SongOptionDef = options[hit];
      switch (opt.kind)
      {
        case 'bool':
          toggleBool(opt);
        case 'enum':
          cycleEnum(opt, 1);
        case 'float':
          // 点行左半减、右半加（行本身很宽，取标签区/数值区中线偏右一点）。
          final mid:Float = (rowLeft + rowRight) * 0.5;
          final dir:Int = x < mid ? -1 : 1;
          stepFloat(opt, dir, true);
        default:
      }
      return;
    }

    // 点击行外关闭。
    dismiss();
  }

  function dismiss():Void
  {
    if (closing) return;
    closing = true;

    Preferences.flushSongSettings();
    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.4);

    FlxTween.tween(canvas, {alpha: 0}, 0.12, {
      ease: FlxEase.quadIn,
      onComplete: (_) -> close()
    });
  }

  override function close():Void
  {
    releaseCamera();
    super.close();
  }

  override function destroy():Void
  {
    releaseCamera();
    super.destroy();
  }

  function releaseCamera():Void
  {
    if (popupCam == null) return;
    FlxG.cameras.remove(popupCam);
    popupCam = null;
    cameras = null;
  }
}

typedef SongOptionDef =
{
  var label:String;
  /** `float` / `enum` / `bool` */
  var kind:String;
  var getValue:Void->Dynamic;
  var setValue:Dynamic->Void;
  var minV:Float;
  var maxV:Float;
  var step:Float;
  var holdSpeed:Float;
  var suffix:String;
  var defaultValue:Dynamic;
  var values:Array<String>;
  var labels:Array<String>;
}
