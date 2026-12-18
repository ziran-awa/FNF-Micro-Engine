package funkin.net;

#if sys
/**
 * 房主「定歌」后广播出去的选歌载荷（`song` 消息体）。
 *
 * ★ 这里存的必须是**已经解析过**的难度 / 变体 / instrumental，
 * 而不是界面上"记着"的那几个值。以前客端收到 `diff` 后自己退难度
 * （`listDifficulties()[0]`），双方谱面就悄悄变成两首不同的歌 —— 音符对不上、
 * 结算分数也对不上。现在客端只认这份载荷，退不了就直接报错。
 */
typedef NetSongPick =
{
  /** `SongRegistry` 的歌曲 id。 */
  var song:String;

  /** 已解析的难度 id（`easy` / `normal` / `hard` …）。 */
  var diff:String;

  /** 已解析的变体 id（`default` / `erect` / `pico` …）。 */
  var variation:String;

  /** 已解析的 instrumental id；空串表示用谱面默认那一轨。 */
  var instrumental:String;

  /**
   * 两边各自的等待预算（毫秒）：从「本端拿到这份载荷」算起，等这么久再进 LoadingState。
   *
   * 用相对时间而不是绝对时间戳，是因为两台机器的系统时钟可能差几秒；
   * 局域网单程延迟只有 1~2ms，相对计时已经足够让两边同时开局。
   */
  var delay:Float;
}
#end
