package funkin.data.announcement;

/**
 * One entry of `assets/preload/data/announcements.json`.
 *
 * ```json
 * {
 *   "announcements": [
 *     {
 *       "id": "2026-10-hanhua",
 *       "title": "汉化版更新",
 *       "body": "触屏按键支持自定义了，去「设置 → 触屏按键」看看。",
 *       "date": "2026-10-29",
 *       "kind": "info",
 *       "category": "update"
 *     }
 *   ]
 * }
 * ```
 *
 * `category` 决定它出现在公告栏的哪个分类标签下（见 {@link AnnouncementCenter.categoryOf}）：
 * `update` 版本更新 / `bugfix` BUG 修复 / `event` 活动 / 其它一律归 `other`。省略即 `other`。
 */
typedef Announcement =
{
  /**
   * Stable identifier. Used to show each entry only once per session; never reuse one for a new
   * announcement or players will not see it.
   */
  var id:String;

  var title:String;

  var body:String;

  /**
   * `YYYY-MM-DD`. Only used for sorting (newest first); optional.
   */
  @:optional var date:String;

  /**
   * `YYYY-MM-DD`. The entry is hidden after this date; optional.
   */
  @:optional var until:String;

  /**
   * `info` (default) / `success` / `warning` / `error`; optional.
   */
  @:optional var kind:String;

  /**
   * 分类 id：`update` / `bugfix` / `event` / `other`；可选，默认 `other`。
   *
   * 认不出来的值也归到 `other`，不会让整份文件解析失败。
   */
  @:optional var category:String;
}
