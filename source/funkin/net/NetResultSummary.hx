package funkin.net;

#if sys
/**
 * 结算界面的单方成绩摘要（`res` 消息体）。
 *
 * 只带「对手场景」需要的四个数：够显示一张对战成绩条，
 * 又不用把整个 `SaveScoreData` 塞进 JSON。
 */
typedef NetResultSummary =
{
  /** 玩家名（房主/客端的 `myName`）。 */
  var name:String;

  /** 总分。 */
  var score:Int;

  /** 完成度 0..1（`Scoring.tallyCompletion`，和结算界面右侧显示的是同一个值）。 */
  var accuracy:Float;

  /** 失误数。 */
  var missed:Int;

  /** 最大连击。 */
  var maxCombo:Int;
}
#end
