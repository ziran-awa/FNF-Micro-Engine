package funkin.ui.freeplay;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.Paths;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import funkin.ui.flat.FlatDialog;
import funkin.ui.flat.FlatTheme;
import funkin.util.HapticUtil;
import funkin.util.TouchUtil;

/**
 * 单曲设置弹窗（Freeplay 详情面板 →「设置」）。
 *
 * 外壳直接用 {@link FlatDialog}：跟主菜单的缺内容提示、设置页（HaxeUI + `FlatUI`）是同一套
 * 扁平视觉 —— 纯色圆角面板、一档强调色、没有渐变与描边。这里只负责往内容区里塞「滚动速度」
 * 这一行，以及它自己的键盘 / 触摸交互。
 *
 * 这些值**按歌存**（`Preferences.songScrollSpeedKey`），改 A 歌不影响 B 歌 —— 这正是
 * 「歌曲的独立设置」的意思。以后加判定窗口 / 音符颜色，只需要往内容区里再堆一行，
 * 面板高度由 {@link contentHeight} 统一给。
 */
class SongSettingsSubState extends FlatDialog
{
  // ---- 内容区 ----
  static inline final DIALOG_WIDTH:Int = 520;
  static inline final STEP_BUTTON_SIZE:Int = 36;
  static inline final RESET_W:Int = 132;
  static inline final RESET_H:Int = 34;
  /** 数值框在「−」「+」之间的预留宽度。 */
  static inline final VALUE_GAP:Float = 76;

  /** 内容区总高：按钮行 36 + 说明 22 + 重置按钮 34 + 间隙。 */
  static inline final CONTENT_H:Float = 100;

  /** 按住 ←/→ 多久之后开始连发。 */
  static inline final HOLD_DELAY:Float = 0.42;

  /** 连发间隔。 */
  static inline final HOLD_REPEAT:Float = 0.07;

  final songKey:String;

  /** 值变了就通知外面刷新详情面板上的显示。 */
  final onChanged:Null<Void->Void>;

  var valueText:Null<FlxText> = null;
  var minusBtn:Null<FlxSprite> = null;
  var plusBtn:Null<FlxSprite> = null;
  var minusText:Null<FlxText> = null;
  var plusText:Null<FlxText> = null;

  var resetBtn:Null<FlxSprite> = null;
  var resetText:Null<FlxText> = null;

  var holdTimer:Float = 0;
  var holdDirection:Int = 0;

  /**
   * @param songTitle 弹窗副标题显示的曲名。
   * @param songKey   `Preferences.songScrollSpeedKey()` 生成的存储键。
   * @param onChanged 数值变化时的回调（外面用来刷详情面板）。
   */
  public function new(songTitle:String, songKey:String, ?onChanged:Null<Void->Void>)
  {
    super('歌曲设置', songTitle, [{label: '完成', accent: true}], DIALOG_WIDTH);

    this.songKey = songKey;
    this.onChanged = onChanged;
  }

  // ------------------------------------------------------------------
  // 内容区
  // ------------------------------------------------------------------

  override function contentHeight():Float
  {
    return CONTENT_H;
  }

  override function buildContent(x:Float, y:Float, width:Float):Void
  {
    final rowY:Float = y;

    final label:FlxText = makeText(16, FlatTheme.TEXT);
    label.text = '滚动速度';
    label.setPosition(x, rowY + 8);
    addRise(label);

    final right:Float = x + width;

    plusBtn = makeStepButton(right - STEP_BUTTON_SIZE, rowY);
    plusText = makeStepLabel(cast plusBtn, '+');

    minusBtn = makeStepButton(right - STEP_BUTTON_SIZE * 2 - VALUE_GAP, rowY);
    minusText = makeStepLabel(cast minusBtn, '−');

    // 数值夹在两个按钮中间。
    valueText = makeText(20, FlatTheme.ACCENT);
    valueText.text = '×1.00';
    addRise(valueText);
    layoutValueText();

    final note:FlxText = makeText(12, FlatTheme.TEXT_DIM);
    note.text = '只影响这一首歌，进游戏时乘在谱面速度上';
    note.setPosition(x, rowY + 46);
    addRise(note);

    resetBtn = makePlate(RESET_W, RESET_H, 8, FlatDialog.opaque(FlatTheme.RAISED));
    resetBtn.setPosition(x, rowY + CONTENT_H - RESET_H);
    addRise(resetBtn);

    resetText = makeText(14, FlatTheme.TEXT_BODY);
    resetText.text = '恢复默认速度';
    addRise(resetText);
    resetText.x = resetBtn.x + (RESET_W - measureText(resetText)) * 0.5;
    resetText.y = resetBtn.y + 7;

    applyValue();
  }

  function makeStepButton(x:Float, y:Float):FlxSprite
  {
    final btn:FlxSprite = makePlate(STEP_BUTTON_SIZE, STEP_BUTTON_SIZE, 8, FlatDialog.opaque(FlatTheme.RAISED));
    btn.setPosition(x, y);
    addRise(btn);
    return btn;
  }

  function makeStepLabel(btn:FlxSprite, glyph:String):FlxText
  {
    final txt:FlxText = makeText(18, FlatTheme.TEXT);
    txt.text = glyph;
    addRise(txt);

    txt.x = btn.x + (btn.width - measureText(txt)) * 0.5;
    txt.y = btn.y + 4;
    return txt;
  }

  /** `FlxText.width` 要等 `regenGraphic()`，量宽一律走 `textField.textWidth`。 */
  function measureText(txt:FlxText):Float
  {
    return txt.textField.textWidth;
  }

  // ------------------------------------------------------------------
  // 数据
  // ------------------------------------------------------------------

  function currentValue():Float
  {
    return Preferences.getSongScrollSpeed(songKey);
  }

  /** 把当前值画到控件上（不叫 refresh，会跟 MusicBeatSubState.refresh 撞名）。 */
  function applyValue():Void
  {
    if (valueText == null || minusBtn == null || plusBtn == null || resetBtn == null) return;

    final value:Float = currentValue();

    valueText.text = '×' + formatValue(value);
    layoutValueText();

    final canDown:Bool = value > Preferences.NOTE_SPEED_MIN + 0.001;
    final canUp:Bool = value < Preferences.NOTE_SPEED_MAX - 0.001;

    if (minusText != null) minusText.color = canDown ? FlatTheme.TEXT : FlatTheme.TEXT_DIM;
    if (plusText != null) plusText.color = canUp ? FlatTheme.TEXT : FlatTheme.TEXT_DIM;

    // 到顶/到底时把按钮压暗一档，比换底图省事（底图是缓存位图，换色等于再画一张）。
    minusBtn.alpha = canDown ? 1.0 : 0.45;
    plusBtn.alpha = canUp ? 1.0 : 0.45;

    final isDefault:Bool = Math.abs(value - 1.0) < 0.0001;
    resetBtn.alpha = isDefault ? 0.45 : 1.0;
    if (resetText != null) resetText.color = isDefault ? FlatTheme.TEXT_DIM : FlatTheme.TEXT_BODY;
  }

  function layoutValueText():Void
  {
    if (valueText == null || minusBtn == null || plusBtn == null) return;

    final left:Float = minusBtn.x + STEP_BUTTON_SIZE + 6;
    final right:Float = plusBtn.x - 6;

    valueText.x = left + (right - left - measureText(valueText)) * 0.5;
    valueText.y = minusBtn.y + 6;
  }

  inline function formatValue(value:Float):String
  {
    final rounded:Float = Math.round(value * 100) / 100;
    final text:String = Std.string(rounded);

    // 1 → "1.00"，1.2 → "1.20"，保持宽度稳定，按钮不会因为位数变化左右抖。
    final dot:Int = text.indexOf('.');
    if (dot < 0) return text + '.00';

    final decimals:Int = text.length - dot - 1;
    if (decimals == 0) return text + '00';
    if (decimals == 1) return text + '0';
    return text;
  }

  /**
   * 改一档。
   *
   * `persist = false`：连点的时候不写盘，等关掉弹窗再 flush 一次。
   */
  function step(delta:Float):Void
  {
    final before:Float = currentValue();
    final after:Float = Preferences.setSongScrollSpeed(songKey, before + delta, false);

    // 已经顶到上下限：不写盘、不弹音效，免得连点时一直「咔咔」响。
    if (Math.abs(after - before) < 0.0001) return;

    applyValue();

    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.35);
    HapticUtil.vibrate(0, 0.01, 0.35);

    if (onChanged != null) onChanged();
  }

  function resetToDefault():Void
  {
    if (Math.abs(currentValue() - 1.0) < 0.0001) return;

    Preferences.setSongScrollSpeed(songKey, 1.0, false);
    applyValue();

    FunkinSound.playOnce(Paths.sound('cancelMenu'), 0.5);
    HapticUtil.vibrate(0, 0.02, 0.5);

    if (onChanged != null) onChanged();
  }

  override function close():Void
  {
    Preferences.flushSongScrollSpeeds();
    super.close();
  }

  // ------------------------------------------------------------------
  // 输入
  // ------------------------------------------------------------------

  override function handleCustomKeyboard():Bool
  {
    final leftPressed:Bool = controls.UI_LEFT_P;
    final rightPressed:Bool = controls.UI_RIGHT_P;

    if (leftPressed || rightPressed)
    {
      holdDirection = leftPressed ? -1 : 1;
      holdTimer = 0;
      step(holdDirection * Preferences.NOTE_SPEED_STEP);
      return true;
    }

    final leftHeld:Bool = controls.UI_LEFT && holdDirection == -1;
    final rightHeld:Bool = controls.UI_RIGHT && holdDirection == 1;

    if (!leftHeld && !rightHeld)
    {
      holdDirection = 0;
      holdTimer = 0;
      return false;
    }

    holdTimer += FlxG.elapsed;
    if (holdTimer < HOLD_DELAY) return true;

    // 按住后每 `HOLD_REPEAT` 秒走一档；用取余而不是累减，掉帧时也不会连跳好几档。
    if (holdTimer - HOLD_DELAY >= HOLD_REPEAT) holdTimer = HOLD_DELAY;
    step(holdDirection * Preferences.NOTE_SPEED_STEP);
    return true;
  }

  override function handleCustomPointer():Bool
  {
    if (!TouchUtil.pressAction()) return false;

    // 三个按钮只画在弹窗相机上，判定也必须用同一台相机 —— 传 `FlxG.camera` 会差着
    // 一个相机的位置和缩放，基本点不中。
    if (minusBtn != null && TouchUtil.overlaps(minusBtn, dialogCamera()))
    {
      step(-Preferences.NOTE_SPEED_STEP);
      return true;
    }

    if (plusBtn != null && TouchUtil.overlaps(plusBtn, dialogCamera()))
    {
      step(Preferences.NOTE_SPEED_STEP);
      return true;
    }

    if (resetBtn != null && TouchUtil.overlaps(resetBtn, dialogCamera()))
    {
      resetToDefault();
      return true;
    }

    return false;
  }
}
