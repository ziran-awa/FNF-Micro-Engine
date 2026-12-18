package funkin.api.gamebanana;

import haxe.Json;

/**
 * GameBanana API v11 的只读客户端：拉列表、拉文件清单、拼图片地址。
 *
 * 这里只负责「拼 URL + 解析 JSON」，不做任何网络 IO —— 请求在 `GameBananaRequest` 里，
 * 这样解析逻辑可以脱离游戏单独验证（拿 curl 存下来的 json 直接 parse）。
 *
 * 几个实测出来的坑：
 * - `_nPerpage` 传 50 也只会返回 15 条，**每页固定 15**；
 * - 列表接口不区分条目类型，Tool / Wip / Question / Request 都会混进来，必须按
 *   `_sModelName == 'Mod'` 自己过滤（`_csvModelNames=Mod` 参数无效）；
 * - 没有「下载量」字段，只有 `_nLikeCount`（点赞数），文件级的 `_nDownloadCount` 在
 *   DownloadPage 里才有；
 * - 搜索走 `Util/Search/Results`，同样混类型，且不认 `_nPerpage`。
 */
class GameBanana
{
  /// Friday Night Funkin' 在 GameBanana 上的游戏 id。
  public static inline final GAME_ID:Int = 8694;

  static inline final BASE:String = 'https://gamebanana.com/apiv11';

  /// 服务端写死的每页条数（请求更大的值也无效）。
  public static inline final PER_PAGE:Int = 15;

  /// 预览图缩略档位：530 宽已经够铺满详情面板，再大只是浪费流量。
  static inline final PREVIEW_SIZE:String = '_sFile530';

  public static final SORTS:Array<GameBananaSort> = [
    {id: 'default', label: '推荐'},
    {id: 'new', label: '最新'},
    {id: 'updated', label: '最近更新'},
  ];

  /**
   * 列表 / 搜索接口地址。`search` 非空时走搜索接口。
   */
  public static function listUrl(page:Int, sort:String, search:String):String
  {
    if (page < 1) page = 1;
    var keyword:String = (search ?? '').trim();

    if (keyword != '')
    {
      // 搜索接口不认 `_sSort`，只认页码与关键词。
      return BASE + '/Util/Search/Results?_sSearchString=' + urlEncode(keyword) + '&_idGameRow=' + GAME_ID + '&_nPage=' + page
        + '&_nPerpage=' + PER_PAGE;
    }

    return BASE + '/Game/' + GAME_ID + '/Subfeed?_nPage=' + page + '&_nPerpage=' + PER_PAGE + '&_sSort=' + urlEncode(sort);
  }

  /**
   * 某个 mod 的文件清单。
   */
  public static function filesUrl(modId:Int):String
  {
    return BASE + '/Mod/' + modId + '/DownloadPage';
  }

  /**
   * 解析列表 / 搜索的返回。非 Mod 条目会被丢掉。
   */
  public static function parseList(jsonText:String):GameBananaPage
  {
    var root:Dynamic = Json.parse(jsonText);
    var records:Array<Dynamic> = asArray(field(root, '_aRecords'));
    var meta:Dynamic = field(root, '_aMetadata');

    var mods:Array<GameBananaMod> = [];
    for (record in records)
    {
      if (record == null) continue;
      // Tool / Wip / Blog 的字段结构与 Mod 不同，混进来会读到一堆 null。
      if (str(record, '_sModelName') != 'Mod') continue;
      mods.push(parseMod(record));
    }

    var complete:Bool = bool(meta, '_bIsComplete', true);
    return {
      mods: mods,
      hasMore: !complete,
      rawCount: records.length
    };
  }

  /**
   * 解析 DownloadPage。`_aFiles` 是当前文件，`_aArchivedFiles` 是历史版本；
   * 两个字段不一定都存在（有的 mod 只有其一）。
   */
  public static function parseFiles(jsonText:String):GameBananaFileList
  {
    var root:Dynamic = Json.parse(jsonText);

    var files:Array<GameBananaFile> = [];
    for (record in asArray(field(root, '_aFiles')))
    {
      if (record == null) continue;
      files.push(parseFile(record));
    }
    for (record in asArray(field(root, '_aArchivedFiles')))
    {
      if (record == null) continue;
      files.push(parseFile(record));
    }

    // 新提交的排前面：`_aFiles` 本身就是"当前"，但历史版本要按时间倒序。
    files.sort(function(a, b) return a.addedAt > b.addedAt ? -1 : (a.addedAt < b.addedAt ? 1 : 0));

    return {
      files: files,
      instructions: str(root, '_sSubmitterInstructions')
    };
  }

  static function parseMod(record:Dynamic):GameBananaMod
  {
    var previews:Array<String> = [];
    var media:Dynamic = field(record, '_aPreviewMedia');
    for (image in asArray(field(media, '_aImages')))
    {
      if (image == null) continue;
      var url:String = previewUrl(image);
      if (url != '') previews.push(url);
    }

    var category:String = cleanCategory(str(field(record, '_aRootCategory'), '_sName'));
    var subCategory:String = cleanCategory(str(field(record, '_aSubCategory'), '_sName'));
    if (subCategory != '') category = category == '' ? subCategory : category + ' / ' + subCategory;

    return {
      id: int(record, '_idRow'),
      name: str(record, '_sName', '(未命名)'),
      author: str(field(record, '_aSubmitter'), '_sName', '未知作者'),
      category: category,
      version: str(record, '_sVersion'),
      likeCount: int(record, '_nLikeCount'),
      addedAt: num(record, '_tsDateAdded'),
      updatedAt: num(record, '_tsDateUpdated', num(record, '_tsDateAdded')),
      profileUrl: str(record, '_sProfileUrl'),
      previews: previews,
      hasFiles: bool(record, '_bHasFiles', true)
    };
  }

  /**
   * 分类名清洗：GameBanana 有一批以下划线开头的"历史分类占位"（
   * `_(DON'T UPLOAD) Legacy Categories`），直接显示会占掉半行，去掉这些层级。
   */
  static function cleanCategory(raw:String):String
  {
    if (raw == '') return '';

    var parts:Array<String> = raw.split('/');
    var kept:Array<String> = [];

    for (part in parts)
    {
      var name:String = StringTools.trim(part);
      if (name == '') continue;
      if (StringTools.startsWith(name, '_')) continue;
      if (StringTools.contains(name.toUpperCase(), "DON'T UPLOAD")) continue;
      kept.push(name);
    }

    return kept.join(' / ');
  }

  /**
   * 一张预览图的地址。优先 530 宽的档位，没有就退回原图。
   */
  static function previewUrl(image:Dynamic):String
  {
    var base:String = str(image, '_sBaseUrl');
    if (base == '') return '';

    var file:String = str(image, PREVIEW_SIZE);
    if (file == '') file = str(image, '_sFile220');
    if (file == '') file = str(image, '_sFile');
    if (file == '') return '';

    return base + '/' + file;
  }

  static function parseFile(record:Dynamic):GameBananaFile
  {
    return {
      id: int(record, '_idRow'),
      fileName: str(record, '_sFile', 'download.zip'),
      sizeBytes: num(record, '_nFilesize'),
      url: str(record, '_sDownloadUrl'),
      version: str(record, '_sVersion'),
      note: str(record, '_sDescription'),
      downloadCount: int(record, '_nDownloadCount'),
      addedAt: num(record, '_tsDateAdded')
    };
  }

  // ---- 小工具 ----

  /// `1.2 MB` 这种人类可读的大小。
  public static function formatSize(bytes:Float):String
  {
    if (!(bytes > 0)) return '未知大小';
    if (bytes < 1024) return '${Std.int(bytes)} B';
    if (bytes < 1024 * 1024) return '${round1(bytes / 1024)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${round1(bytes / (1024 * 1024))} MB';
    return '${round1(bytes / (1024 * 1024 * 1024))} GB';
  }

  static function round1(value:Float):String
  {
    var rounded:Float = Math.round(value * 10) / 10;
    return Std.string(rounded);
  }

  /// 相对时间：`3 天前` / `2024-05-01`。
  public static function formatDate(seconds:Float):String
  {
    if (!(seconds > 0)) return '';

    // 个别老条目带的是坏时间戳（0 或明显越界），夹到 2000~2100 之间，
    // 免得格式化出一个 1970 年或者让 `Date` 拿到非法值。
    if (seconds < 946684800) seconds = 946684800;
    if (seconds > 4102444800) seconds = 4102444800;

    var minutes:Float = (Date.now().getTime() / 1000 - seconds) / 60;
    if (minutes < 0) minutes = 0;

    if (minutes < 2) return '刚刚';
    if (minutes < 60) return '${Std.int(minutes)} 分钟前';

    var hours:Float = minutes / 60;
    if (hours < 24) return '${Std.int(hours)} 小时前';

    var days:Float = hours / 24;
    if (days < 30) return '${Std.int(days)} 天前';

    var date:Date = Date.fromTime(seconds * 1000);
    return '${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}';
  }

  static function pad2(value:Int):String
  {
    return value < 10 ? '0' + value : Std.string(value);
  }

  /// 点赞数：`1234` → `1.2k`。
  public static function formatCount(value:Int):String
  {
    if (value < 1000) return Std.string(value);
    return '${round1(value / 1000)}k';
  }

  static function urlEncode(value:String):String
  {
    return StringTools.urlEncode(value);
  }

  static function field(source:Dynamic, name:String):Dynamic
  {
    if (source == null) return null;
    return Reflect.field(source, name);
  }

  static function asArray(value:Dynamic):Array<Dynamic>
  {
    if (value == null) return [];
    return Std.isOfType(value, Array) ? cast value : [];
  }

  static function str(source:Dynamic, name:String, fallback:String = ''):String
  {
    var value:Dynamic = field(source, name);
    if (value == null) return fallback;
    var text:String = Std.string(value);
    return text == '' ? fallback : text;
  }

  static function int(source:Dynamic, name:String, fallback:Int = 0):Int
  {
    var value:Dynamic = field(source, name);
    if (value == null) return fallback;
    return Std.int(num(source, name, fallback));
  }

  static function num(source:Dynamic, name:String, fallback:Float = 0):Float
  {
    var value:Dynamic = field(source, name);
    if (value == null) return fallback;
    if (!Std.isOfType(value, Int) && !Std.isOfType(value, Float)) return fallback;
    return cast value;
  }

  static function bool(source:Dynamic, name:String, fallback:Bool = false):Bool
  {
    var value:Dynamic = field(source, name);
    if (value == null) return fallback;
    return value == true;
  }
}
