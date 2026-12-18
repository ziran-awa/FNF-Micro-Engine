package funkin.ui.debug.charting.ui;

import flixel.FlxG;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxColor;
import funkin.Conductor;

/**
 * Codename 右上角那块「歌曲位置信息」面板。
 *
 * 六行，和 `source-codename/.../Charter.hx` 里 `songPosInfo` 的内容一一对应：
 *
 * ```
 * 00:12.34 / 01:40.00
 * 节拍: 12
 * 步进: 48
 * 小节: 3
 * BPM: 132
 * 拍号: 4/4
 * ```
 *
 * ## 和播放条（playbar）的分工
 *
 * 播放条在底部，是**操作区**（上一首/播放/快进…）；这块在右上角，是**读数区**。
 * Codename 就是这个分工，两处不重复显示同一批数字以外的信息。
 *
 * 读数区用等宽右对齐：数字每帧都在变，左对齐会让整块面板跟着抖。
 */
class ChartUiSongInfo extends ChartUiPanel
{
  /** 面板宽度。六行文本里最长的是时间行。 */
  public static inline final PANEL_W:Int = 168;

  /** 行数。 */
  static inline final ROWS:Int = 6;

  var rows:Array<ChartUiText> = [];

  /** 缓存上一次的文本，避免每帧给 FlxText 重设内容（那会触发重新排版）。 */
  var lastTexts:Array<String> = [];

  public function new(x:Float, y:Float)
  {
    final h:Int = ChartUiPanel.HEADER_H + ChartUiTheme.PAD * 2 + ROWS * ChartUiTheme.ROW_H;

    super(x, y, PANEL_W, h, '歌曲位置');

    for (i in 0...ROWS)
    {
      final row = new ChartUiText(contentX(), contentY() + i * ChartUiTheme.ROW_H, '', ChartUiTheme.FONT_SIZE, ChartUiTheme.TEXT);
      row.setFixedWidth(PANEL_W - ChartUiTheme.PAD * 2);
      row.setTextAlign(FlxTextAlign.RIGHT);
      addChild(row);

      rows.push(row);
      lastTexts.push('');
    }
  }

  /** 每帧刷新。数据源和播放条一致，避免两处显示不同步。 */
  public function refresh(conductor:Null<Conductor>, songLengthMs:Float, songPositionMs:Float):Void
  {
    if (conductor == null) return;

    final pos:Float = songPositionMs + conductor.instrumentalOffset;

    final texts:Array<String> = [
      '${_formatTime(pos)} / ${_formatTime(Math.max(songLengthMs, 0))}',
      '节拍: ${conductor.currentBeat}',
      '步进: ${conductor.currentStep}',
      '小节: ${conductor.currentMeasure}',
      'BPM: ${_formatBpm(conductor.bpm)}',
      '拍号: ${conductor.timeSignatureNumerator}/${conductor.timeSignatureDenominator}',
    ];

    for (i in 0...ROWS)
    {
      if (lastTexts[i] == texts[i]) continue;

      lastTexts[i] = texts[i];
      rows[i].setText(texts[i]);
    }
  }

  static function _formatTime(ms:Float):String
  {
    final totalMs:Float = Math.abs(ms);
    final minutes:Int = Std.int(totalMs / 60000);
    final seconds:Int = Std.int((totalMs / 1000) % 60);
    final hundredths:Int = Std.int((totalMs % 1000) / 10);

    final sign:String = ms < 0 ? '-' : '';

    return '$sign${_pad(minutes, 2)}:${_pad(seconds, 2)}.${_pad(hundredths, 2)}';
  }

  static inline function _pad(value:Int, width:Int):String
  {
    return StringTools.lpad(Std.string(value), '0', width);
  }

  static function _formatBpm(bpm:Null<Float>):String
  {
    if (bpm == null) return '--';

    // 整数 BPM 不显示小数点（132 而不是 132.0），小数保留一位。
    final rounded:Float = Math.round(bpm * 10) / 10;

    return rounded == Math.floor(rounded) ? Std.string(Std.int(rounded)) : Std.string(rounded);
  }
}
