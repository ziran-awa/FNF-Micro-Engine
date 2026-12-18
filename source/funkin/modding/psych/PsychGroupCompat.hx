package funkin.modding.psych;

/**
 * Psych 兼容包装：Psych 的 `game.notes` / `game.playerStrums` / `game.opponentStrums` 是
 * FlxTypedGroup，mod 脚本（HScript `game.notes.members[N]`、Lua `getProperty('playerStrums.members[0].x')`）
 * 都按 `.members` 访问。V-Slice 的音符分属两个 Strumline、没有对应的合并组，这里按需拼一个只读视图。
 *
 * 只保证 `members`（和 `length`）可读；成员就是真实的 NoteSprite / StrumlineNote，脚本对成员的
 * 字段访问直接落在真实对象上。`iterator()` 让 `for (note in game.unspawnNotes)` 这类 Psych
 * HScript 写法可用 —— 没有它 hscript 会抛 `Invalid iterator: PsychGroupCompat`。
 */
@:nullSafety
class PsychGroupCompat
{
  public var members:Array<Dynamic>;

  public var length(get, never):Int;

  public function new(members:Null<Array<Dynamic>>)
  {
    this.members = members == null ? [] : members;
  }

  function get_length():Int
  {
    return members.length;
  }

  public function iterator():Iterator<Dynamic>
  {
    return members.iterator();
  }
}
