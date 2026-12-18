package funkin.modding;

import funkin.data.story.level.LevelRegistry;

/**
 * 一段内容（一首歌 / 一个周）来自哪里：原版、Psych Engine 模组，还是 V-Slice 模组。
 *
 * Freeplay 与故事模式都用它做「来源分页」：玩家可以只看原版内容，也可以只看某个引擎的模组内容。
 * 分类**只看磁盘归属与引擎格式**，不看名字 —— 所以 `mods/` 里塞了什么都不会判错。
 */
enum abstract ContentSource(String) from String to String
{
  /** 不过滤（分页里的「全部」）。 */
  var ALL = 'all';

  /** 原版 / 基础内容包（`mods/basegame`）。 */
  var VANILLA = 'vanilla';

  /** Psych Engine 模组（`pack.json` 或 Codename 布局，最终翻译成 `PsychWeek`）。 */
  var PSYCH = 'psych';

  /** V-Slice 模组（`data/levels/*.json` + `data/songs/*.json`）。 */
  var VSLICE = 'vslice';
}
