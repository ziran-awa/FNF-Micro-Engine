package funkin.data.announcement;

import funkin.util.L10n;
import flixel.FlxState;
import openfl.Assets;
import funkin.Paths;
import funkin.ui.announcement.AnnouncementPopup;
import funkin.ui.notifications.NotificationKind;

/**
 * Reads `data/announcements.json` and shows it as a popup.
 *
 * The file lives in `assets/preload/data/announcements.json`, so a mod can override it the same
 * way it overrides any other asset. Edit it to post notices without rebuilding the game.
 *
 * 公告不是那种贴在角落、几秒后自己消失的通知：它是挡在屏幕中间、等玩家读完自己关掉的弹窗
 * （{@link AnnouncementPopup}），因为公告的内容值得读完，而不是"看一眼再说"。
 *
 * ## 公告栏 = 弹窗 + 分类 + 分页
 *
 * 弹窗（{@link AnnouncementPopup}）里是一整块卡片：顶部一排分类标签（全部 / 版本更新 /
 * BUG 修复 / 活动 / 其它），中间是可翻页的正文。**分类只决定「看哪一批」，翻页在批内进行**，
 * 所以「只看 BUG 修复」和「把 37 条公告从头翻到尾」是同一套翻页按钮。
 *
 * 打开时机：标题页开场后，**只有存在未读时**才弹；弹出的内容是**整块公告栏**（不是只弹未读），
 * 并自动定位到第一条未读那一页 —— 这样老公告也能靠分类标签翻回来，而平时不会每次启动都冒出来。
 * 标题页另外留了 `I` 键随时手动打开（{@link openBoard}），任何别的 State 想加入口也只是调一次它。
 *
 * `until` hides outdated entries instead of deleting them.
 */
class AnnouncementCenter
{
  /** 「全部」这个伪分类。 */
  public static inline final CATEGORY_ALL:String = 'all';

  /** 兜底分类：认不出来的 `category` 都归这里。 */
  public static inline final CATEGORY_OTHER:String = 'other';

  /**
   * 分类的固定顺序 —— 也是弹窗里标签的左右顺序。
   *
   * 写死而不是「按数据里出现的顺序排」：标签的位置在每次启动之间不会跳，
   * 玩家记住「BUG 修复在第二个」就一直是第二个；某个分类这次没有内容时标签仍然在，只是变暗。
   */
  public static final CATEGORY_ORDER:Array<String> = ['update', 'bugfix', 'event', 'other'];

  static var entries:Null<Array<Announcement>> = null;

  /** IDs already shown this session. */
  static var shown:Map<String, Bool> = [];

  /**
   * Every valid, not-yet-expired announcement, newest first.
   *
   * Never throws: a missing or malformed file just means "no announcements".
   */
  public static function all():Array<Announcement>
  {
    var cached:Null<Array<Announcement>> = entries;
    if (cached != null) return cached;

    var result:Array<Announcement> = [];

    try
    {
      var raw:String = Assets.getText(Paths.json('announcements'));
      if (raw != null && StringTools.trim(raw).length > 0)
      {
        var parsed:Null<AnnouncementFile> = haxe.Json.parse(raw);
        var list:Null<Array<Announcement>> = parsed == null ? null : parsed.announcements;

        if (list != null)
        {
          for (item in list)
          {
            if (item == null || item.id == null || item.id.length == 0) continue;
            if (item.title == null || item.title.length == 0) continue;
            if (isExpired(item)) continue;
            result.push(item);
          }
        }
      }
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[Announcements] Could not read announcements.json: $e');
      result = [];
    }

    result.sort(function(a:Announcement, b:Announcement):Int
    {
      var left:String = a.date == null ? '' : a.date;
      var right:String = b.date == null ? '' : b.date;
      // Newest first; entries without a date sink to the bottom.
      return left == right ? 0 : (left < right ? 1 : -1);
    });

    entries = result;
    return result;
  }

  /**
   * Open the announcement popup over `target` with the announcements not yet shown this session.
   *
   * Each entry is marked as shown when it is put into the popup, so returning to the title screen
   * does not repeat it. Entries also disappear from `all()` once `until` has passed, so an old
   * notice removes itself instead of needing a code change.
   *
   * @param target The state the popup is opened over; `null` uses `FlxG.state`.
   * @param onClose Called after the player closed the popup.
   * @return `true` when a popup was opened.
   */
  public static function showPopup(?target:Null<FlxState>, ?onClose:Void->Void):Bool
  {
    final focusId:Null<String> = firstUnreadId();
    if (focusId == null) return false;

    // 弹出的是整块公告栏，不是「未读三条」：分类标签要有东西可翻，老公告也要能回头看。
    // 定位交给 focusId，玩家第一眼仍然落在新公告上。
    return openBoard(target, onClose, focusId);
  }

  /**
   * 打开公告栏（不看有没有未读），可选定位到某一条。
   *
   * 这是给「手动查看公告」留的入口：在任何 State 里调一次 `openBoard(this)` 就行，
   * 弹窗是 substate，会替你暂停底下的界面。
   *
   * @param target   要盖住的 state，`null` 用 `FlxG.state`。
   * @param onClose  关闭后回调。
   * @param focusId  打开时翻到这条公告所在的那一页；`null` 从第一页开始。
   * @return 是否真的打开了（没有公告时返回 `false`）。
   */
  public static function openBoard(?target:Null<FlxState>, ?onClose:Void->Void, ?focusId:Null<String>):Bool
  {
    final list:Array<Announcement> = all();
    if (list.length == 0) return false;

    // 打开即视为已读：整块公告栏都摆在眼前了，没必要下次再弹一遍。
    for (item in list)
      markShown(item.id);

    return AnnouncementPopup.open(target, list, onClose, focusId) != null;
  }

  /** 第一条未读的 `id`；全都读过（或没有公告）返回 `null`。 */
  public static function firstUnreadId():Null<String>
  {
    for (item in all())
    {
      if (!shown.exists(item.id)) return item.id;
    }

    return null;
  }

  static function markShown(id:String):Void
  {
    if (id == null || id.length == 0) return;
    shown.set(id, true);
  }

  /**
   * 某个分类下的公告（`all` 取全部），顺序与 {@link all} 一致（新的在前）。
   */
  public static function byCategory(category:String):Array<Announcement>
  {
    final wanted:String = normalizeCategory(category);
    if (wanted == CATEGORY_ALL) return all();

    var result:Array<Announcement> = [];
    for (item in all())
    {
      if (categoryOf(item) == wanted) result.push(item);
    }

    return result;
  }

  /**
   * 一条公告属于哪个分类。认不出来的值（拼错、以后新加的分类）统一归 `other`。
   */
  public static function categoryOf(item:Null<Announcement>):String
  {
    if (item == null || item.category == null) return CATEGORY_OTHER;
    return normalizeCategory(item.category);
  }

  /** 分类 id 的中文标签。 */
  public static function categoryLabel(category:String):String
  {
    switch (normalizeCategory(category))
    {
      case CATEGORY_ALL:
        return L10n.t('announce.全部_a8b0c2');
      case 'update':
        return L10n.t('announce.版本更新_8193c6');
      case 'bugfix':
        return L10n.t('announce.BUG修复_0f105e');
      case 'event':
        return L10n.t('announce.活动_36c6f5');
      default:
        return L10n.t('announce.其它_5a0afc');
    }
  }

  static function normalizeCategory(category:Null<String>):String
  {
    if (category == null) return CATEGORY_OTHER;

    final value:String = StringTools.trim(category).toLowerCase();
    if (value.length == 0) return CATEGORY_OTHER;
    if (value == CATEGORY_ALL) return CATEGORY_ALL;
    if (CATEGORY_ORDER.indexOf(value) >= 0) return value;

    return CATEGORY_OTHER;
  }

  /**
   * Whether there is anything to show.
   */
  public static function hasUnread():Bool
  {
    for (item in all())
    {
      if (!shown.exists(item.id)) return true;
    }
    return false;
  }

  /**
   * Forget what was shown, so the next `showPopup()` shows everything again. Used by the title
   * screen shortcut.
   */
  public static function resetSession():Void
  {
    shown = [];
  }

  /**
   * Drop the parsed cache so an edited file is picked up without restarting.
   */
  public static function invalidateCache():Void
  {
    entries = null;
  }

  /**
   * The kind of one entry, with `info` as the default. Public because the popup renders the accent
   * colour and the label from it.
   */
  public static function kindOf(item:Null<Announcement>):NotificationKind
  {
    if (item == null || item.kind == null || item.kind.length == 0) return NotificationKind.INFO;

    // `NotificationKind` is a `from String` enum abstract, so the assignment does the parsing.
    var kind:NotificationKind = item.kind;
    return kind;
  }

  /**
   * `until` is a plain `YYYY-MM-DD` date. Anything unparsable is treated as "no expiry" rather
   * than hiding the announcement.
   */
  static function isExpired(item:Announcement):Bool
  {
    var until:Null<String> = item.until;
    if (until == null || until.length == 0) return false;

    // Parsed by hand instead of `Date.fromString`: that one throws on some targets and returns
    // null on others, and an unparsable value must not hide the announcement.
    var parts:Array<String> = until.split('-');
    if (parts.length < 3) return false;

    var year:Null<Int> = Std.parseInt(parts[0]);
    var month:Null<Int> = Std.parseInt(parts[1]);
    var day:Null<Int> = Std.parseInt(parts[2]);
    if (year == null || month == null || day == null) return false;

    // End of that day, so an entry can say "until today" and still show today.
    var expiry:Date = new Date(year, month - 1, day, 23, 59, 59);
    return Date.now().getTime() > expiry.getTime();
  }
}

/**
 * Shape of the JSON file. Kept private to this module.
 */
private typedef AnnouncementFile =
{
  var announcements:Array<Announcement>;
}
